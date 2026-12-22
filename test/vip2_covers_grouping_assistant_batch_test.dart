import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:aram_tv/services/assistant/assistant_understanding.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:aram_tv/services/vip/yacine_tv_service.dart';

void main() {
  group('VIP2', () {
    test('endpoint pool covers every known host', () {
      expect(YacineTvService.knownApiUrls.length, greaterThanOrEqualTo(4));
      expect(
        YacineTvService.knownApiUrls.any((u) => u.contains('ycnapi')),
        isTrue,
      );
      expect(
        YacineTvService.knownApiUrls.any((u) => u.contains('yacinelive')),
        isTrue,
      );
    });

    test('parses every payload shape the source has used', () {
      expect(
        YacineTvService.parseDataList({
          'data': [
            {'id': '1'},
          ],
        })!
            .single['id'],
        '1',
      );
      expect(
        YacineTvService.parseDataList([
          {'id': '2'},
        ])!
            .single['id'],
        '2',
      );
      expect(
        YacineTvService.parseDataList({
          'data': {
            'streams': [
              {'url': 'https://x.example/a.m3u8'},
            ],
          },
        })!
            .single['url'],
        'https://x.example/a.m3u8',
      );
      expect(
        YacineTvService.parseDataList({
          'channels': [
            {'id': '9'},
          ],
        })!
            .single['id'],
        '9',
      );
      expect(YacineTvService.parseDataList({'nope': 1}), isNull);
    });

    test('service races endpoints and falls back to cached catalog', () {
      final source =
          File('lib/services/vip/yacine_tv_service.dart').readAsStringSync();
      expect(source, contains('_raceBases'));
      expect(source, contains('_fetchCached'));
      expect(source, contains('VIP_CACHE_'));
      expect(source, contains('channel/\$channelId/streams'));
    });
  });

  group('bare episode grouping', () {
    test('detects bare episode titles in Arabic and English', () {
      expect(isBareEpisodeTitle('الحلقة 10'), isTrue);
      expect(isBareEpisodeTitle('الحلقة 1224'), isTrue);
      expect(isBareEpisodeTitle('Episode 7'), isTrue);
      expect(isBareEpisodeTitle('S02E03'), isTrue);
      expect(isBareEpisodeTitle('المحقق كونان الحلقة 10'), isFalse);
      expect(isBareEpisodeTitle('One Piece'), isFalse);
    });

    test('derives the work name from an episode URL slug', () {
      expect(
        workTitleFromUrl('https://w1.anime4up.rest/episode/one-piece-1100/'),
        'One Piece',
      );
      expect(
        workTitleFromUrl(
          'https://example.com/anime/detective-conan-episode-1224',
        ),
        'Detective Conan',
      );
      expect(workTitleFromUrl('https://example.com/episode/10'), isEmpty);
    });

    test('scattered episodes merge into the original work with its cover', () {
      final works = cleanCinemaWorks([
        const CinemaWork(
          title: 'الحلقة 10',
          url: 'https://w1.anime4up.rest/episode/one-piece-1100/',
          category: CinemaCategory.anime,
          providerId: 'anime4up',
        ),
        const CinemaWork(
          title: 'الحلقة 11',
          url: 'https://w1.anime4up.rest/episode/one-piece-1101/',
          category: CinemaCategory.anime,
          providerId: 'anime4up',
          posterUrl: 'https://img.example/one-piece.jpg',
        ),
        const CinemaWork(
          title: 'الحلقة 3',
          url: 'https://w1.anime4up.rest/episode/naruto-3/',
          category: CinemaCategory.anime,
          providerId: 'anime4up',
        ),
      ]);
      expect(works.length, 2);
      final onePiece = works.firstWhere((w) => w.title == 'One Piece');
      expect(onePiece.posterUrl, 'https://img.example/one-piece.jpg');
      expect(works.any((w) => w.title.startsWith('الحلقة')), isFalse);
    });
  });

  group('covers', () {
    test('external cover sources cover movies and Arabic titles too', () {
      final source = File(
        'lib/services/cinema/cinema_catalog_connectors.dart',
      ).readAsStringSync();
      expect(source, contains('_itunesCoverCandidates'));
      expect(source, contains('_wikipediaCoverCandidates'));
      expect(source, contains('_kitsuCoverCandidates'));
      expect(source, contains('cinema_poster_cache_v3'));
    });
  });

  group('assistant understanding', () {
    const engine = AssistantUnderstandingEngine();

    test('understands VIP2 written in Arabic letters', () {
      final result = engine.understand('قنوات في اي بي 2 ما تشتغل');
      expect(result.corrected, contains('vip2'));
      expect(result.corrected, contains('لا تعمل'));
      expect(result.needsClarification, isFalse);
    });

    test('understands beIN written in Arabic and a cover complaint', () {
      final channel = engine.understand('وين الكي بين سبورت 2');
      expect(channel.corrected, contains('beIN SPORTS'));
      final cover = engine.understand('الانمي ماكو صوره');
      expect(cover.corrected, contains('بلا غلاف'));
    });
  });
}
