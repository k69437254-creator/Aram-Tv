import 'dart:io';

import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:aram_tv/services/cinema/cinema_playback_resolver.dart';
import 'package:flutter_test/flutter_test.dart';

CinemaWork work(
  String title, {
  String providerId = 'akwam',
  String url = 'https://example.com/title/1',
  String? posterUrl,
  String description = '',
}) =>
    CinemaWork(
      title: title,
      url: url,
      category: CinemaCategory.movie,
      providerId: providerId,
      posterUrl: posterUrl,
      description: description,
    );

void main() {
  group('illegal percent encoding never drops the library', () {
    test('safe decode repairs stray percent', () {
      expect(safeDecodeUriComponent('100% فيلم'), '100% فيلم');
      expect(safeDecodeUriComponent('%D9%81%D9%8A%D9%84%D9%85'), 'فيلم');
      expect(repairCinemaUrl('https://x.com/a% b'), 'https://x.com/a%25%20b');
    });

    test('bare episode with stray percent in url does not throw', () {
      final works = cleanCinemaWorks(<CinemaWork>[
        const CinemaWork(
          title: 'الحلقة 10',
          url: 'https://example.com/anime/one-piece-100%/episode-10',
          category: CinemaCategory.anime,
          providerId: 'anime4up',
        ),
      ], category: CinemaCategory.anime);
      expect(works, isNotEmpty);
    });
  });

  group('smart work title from poster/description/url', () {
    test('generic collection title replaced from description', () {
      final w = work('الأفلام اليابانية 2026',
          description: 'قصة فيلم Never After Dark 2026 حول فتاة...');
      expect(smartCinemaWorkTitle(w), 'Never After Dark');
    });

    test('generic title replaced from poster filename', () {
      final w = work('الأفلام الأجنبية 2026',
          posterUrl: 'https://img.example.com/zero-a-d.jpg');
      expect(smartCinemaWorkTitle(w), 'Zero A D');
    });

    test('real title untouched', () {
      expect(smartCinemaWorkTitle(work('يوم سيئ')), 'يوم سيئ');
      expect(isGenericCinemaCollectionTitle('الدراما الأجنبية 2026'), isTrue);
      expect(isGenericCinemaCollectionTitle('ملك تولسا'), isFalse);
    });
  });

  group('health ranking: working first, broken last', () {
    setUp(CinemaHealthRegistry.resetForTest);
    tearDown(CinemaHealthRegistry.resetForTest);

    test('verified work first and broken work at the very end', () {
      final good = work('Good', url: 'https://example.com/good');
      final unknown = work('Unknown', url: 'https://example.com/unknown');
      final bad = work('Bad', url: 'https://example.com/bad');
      CinemaHealthRegistry.recordWork(good, success: true);
      CinemaHealthRegistry.recordWork(bad, success: false);
      final ordered = orderCinemaWorks([bad, unknown, good],
          category: CinemaCategory.movie);
      expect(ordered.map((w) => w.title), ['Good', 'Unknown', 'Bad']);
    });

    test('repeated provider failure sinks its content', () {
      final dead = work('Dead',
          providerId: 'deadsrc', url: 'https://example.com/dead');
      final alive = work('Alive', url: 'https://example.com/alive');
      for (var i = 0; i < 3; i++) {
        CinemaHealthRegistry.recordProvider('deadsrc', success: false);
      }
      final ordered = orderCinemaWorks([dead, alive],
          category: CinemaCategory.movie);
      expect(ordered.last.title, 'Dead');
    });
  });

  group('playback extraction races in parallel', () {
    test('fast connector wins without waiting for slow cloudstream',
        () async {
      final stopwatch = Stopwatch()..start();
      final sources = await CinemaPlaybackResolver.resolve(
        providerId: 'akwam',
        cloudStream: () async {
          await Future<void>.delayed(const Duration(seconds: 5));
          return const <CinemaStreamSource>[];
        },
        sourceConnector: () async => const <CinemaStreamSource>[
          CinemaStreamSource(
            name: 'fast',
            url: 'https://example.com/v.mp4',
            format: CinemaStreamFormat.progressive,
            headers: <String, String>{},
          ),
        ],
        concealedWebView: () async => const <CinemaStreamSource>[],
      );
      expect(sources.single.name, 'fast');
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 3)));
    });
  });

  group('VIP2 locked like Aram channels', () {
    test('hub locks vip with the same maintenance message', () {
      final hub = File('lib/presentation/broadcast/live_broadcast_screen.dart')
          .readAsStringSync();
      expect(hub, contains('_BroadcastDestination.vip'));
      expect(
        hub,
        contains(
            'section.destination == _BroadcastDestination.aramChannels ||'),
      );
      expect(
        hub,
        contains(
            'تم قفل هذا القسم مؤقتًا من قبل المطور لغرض الصيانة، يُفتح لاحقًا'),
      );
      // المحتوى محفوظ: شاشة VIP نفسها لم تُحذف.
      expect(File('lib/presentation/phone/screens/vip_screen.dart').existsSync(),
          isTrue);
    });
  });
}
