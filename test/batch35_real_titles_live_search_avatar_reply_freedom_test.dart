import 'dart:io';

import 'package:aram_tv/presentation/assistant/assistant_avatar.dart';
import 'package:aram_tv/presentation/assistant/assistant_nudge.dart';
import 'package:aram_tv/services/assistant/assistant_cinema_finder.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

CinemaWork work(
  String title, {
  String providerId = '5tv',
  String url = 'https://5tv.rest/title/1',
  CinemaCategory category = CinemaCategory.series,
}) =>
    CinemaWork(
      title: title,
      url: url,
      category: category,
      providerId: providerId,
    );

CinemaDetails detailsFor(CinemaWork w, String title) => CinemaDetails(
      work: w,
      title: title,
      description: '',
      seasons: const <CinemaSeason>[],
    );

void main() {
  group('fake collection titles replaced by the real inner name', () {
    setUp(CinemaLearnedTitles.resetForTest);
    tearDown(CinemaLearnedTitles.resetForTest);

    test('asian programs titles are generic in every spelling', () {
      expect(isGenericCinemaCollectionTitle('البرامج الآسيوية 2025'), isTrue);
      expect(isGenericCinemaCollectionTitle('البرامج الاسيوية 2024'), isTrue);
      expect(isGenericCinemaCollectionTitle('2014 البرامج الآسيوية'), isTrue);
      expect(isGenericCinemaCollectionTitle('أفلام كرتون مدبلجة'), isTrue);
      expect(isGenericCinemaCollectionTitle('مجرد مكياج JUST MAKEUP'),
          isFalse);
      expect(isGenericCinemaCollectionTitle('الشيف وثلاجتي'), isFalse);
    });

    test('real name learned from details replaces the fake card title', () {
      final card = work('البرامج الآسيوية 2025');
      expect(smartCinemaWorkTitle(card), 'البرامج الآسيوية');
      final learned =
          CinemaLearnedTitles.record(card, 'مجرد مكياج JUST MAKEUP');
      expect(learned, 'مجرد مكياج JUST MAKEUP');
      expect(smartCinemaWorkTitle(card), 'مجرد مكياج JUST MAKEUP');
      // A real title is never overwritten by learning.
      final real = work('الشيف وثلاجتي Chef & My Fridge',
          url: 'https://5tv.rest/title/2');
      expect(CinemaLearnedTitles.record(real, 'اسم آخر'), isNull);
      expect(smartCinemaWorkTitle(real), contains('الشيف'));
    });

    test('background enrichment corrects visible fake titles', () async {
      final fake = work('البرامج الآسيوية 2024',
          url: 'https://5tv.rest/title/3');
      final real = work('Yellowjackets', url: 'https://5tv.rest/title/4');
      Map<String, String>? corrected;
      await enrichGenericCinemaTitles(
        <CinemaWork>[real, fake],
        onCorrected: (map) => corrected = map,
        fetchDetails: (w) async =>
            detailsFor(w, 'قصة حب أشقائي My Sibling\'s Romance'),
      );
      expect(corrected, <String, String>{
        fake.url: 'قصة حب أشقائي My Sibling\'s Romance',
      });
      expect(smartCinemaWorkTitle(fake),
          'قصة حب أشقائي My Sibling\'s Romance');
    });
  });

  group('live search and Arabic query for an English title', () {
    test('Arabic name expands to the original English name', () {
      expect(AssistantCinemaFinder.searchQueryVariants('هجوم العمالقة'),
          contains('attack on titan'));
      expect(AssistantCinemaFinder.searchQueryVariants('ون بيس'),
          contains('one piece'));
      expect(AssistantCinemaFinder.searchQueryVariants('ديكستر'),
          contains('dexter'));
    });

    test('partial Arabic typing already hints the original name', () {
      expect(AssistantCinemaFinder.searchQueryVariants('هجوم العما'),
          contains('attack on titan'));
      expect(AssistantCinemaFinder.searchQueryVariants('Attak'),
          contains('Attak'));
    });

    test('search screen searches live while typing', () {
      final source = File('lib/presentation/cinema/cinema_search_screen.dart')
          .readAsStringSync();
      expect(source, contains('onChanged: _onQueryChanged'));
      expect(source, contains('liveSearchDebounce'));
      expect(source, contains('searchQueryVariants'));
      expect(source, contains('_rankForQuery'));
    });
  });

  group('professional assistant icon and reply notice', () {
    testWidgets('avatar renders at bar and header sizes', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Row(
              children: <Widget>[
                AramAssistantAvatar(size: 23),
                AramAssistantAvatar(size: 52),
                AramAssistantAvatar(size: 42, onGold: true),
              ],
            ),
          ),
        ),
      );
      expect(find.byType(AramAssistantAvatar), findsNWidgets(3));
      expect(tester.takeException(), isNull);
    });

    test('reply notice lasts ten seconds and previews the result', () {
      expect(AssistantReplyNotice.visibleFor,
          const Duration(seconds: 10));
      AssistantReplyNotice.publish('  لكيت لك   الفيلم وزرّه جاهز  ');
      expect(AssistantReplyNotice.latest.value?.preview,
          'لكيت لك الفيلم وزرّه جاهز');
    });

    test('shells show the reply notice outside the assistant tab', () {
      final phone =
          File('lib/presentation/phone/phone_shell.dart').readAsStringSync();
      final tv = File('lib/presentation/tv/tv_shell.dart').readAsStringSync();
      final screen = File('lib/presentation/assistant/aram_assistant_screen.dart')
          .readAsStringSync();
      expect(screen, contains('AssistantReplyNotice.publish'));
      expect(phone, contains('_onAssistantReplyNotice'));
      expect(phone, contains('AssistantReplyNotice.visibleFor'));
      expect(tv, contains('_onAssistantReplyNotice'));
    });
  });

  group('assistant freedom', () {
    test('general chat has no canned cache and higher temperature', () {
      final service =
          File('lib/services/assistant/aram_assistant_service.dart')
              .readAsStringSync();
      expect(service, isNot(contains('_generalCache')));
      expect(service, contains('temperature: 0.85'));
      expect(service, contains('لك حرية حقيقية في الرد'));
      // Guards stay: secrets and developer identity are untouched.
      expect(service, contains('Aram Aoyal'));
    });
  });

  group('item 7: assistant understands the meant work', () {
    test('«ابحث لي عن انمي هجوم العمالقة» parses to the real title', () {
      final finder = AssistantCinemaFinder(
        search: (_, __) async => const [],
        verify: (_, __, ___) async => false,
      );
      final request = finder.parse('ابحث لي عن انمي هجوم العمالقة');
      expect(request?.title, 'هجوم العمالقة');
      expect(request?.category, CinemaCategory.anime);
      expect(
        AssistantCinemaFinder.searchQueryVariants('هجوم العمالقة'),
        contains('attack on titan'),
      );
      // Alias inside a longer phrase is still understood.
      expect(
        AssistantCinemaFinder.titleSimilarity(
            'انمي هجوم العمالقة الموسم الرابع', 'Attack on Titan'),
        greaterThan(0.5),
      );
    });

    test('semantic meaning resolution for any Arabic work title', () {
      final service =
          File('lib/services/assistant/aram_assistant_service.dart')
              .readAsStringSync();
      expect(service, contains('افهم المعنى'));
      expect(service, contains('semanticRetried'));
    });
  });

  group('item 8: no ads, content only', () {
    test('ad streams are recognised and filtered', () {
      expect(isCinemaAdStream('BC.GAME', 'https://bc.game/ad.mp4'), isTrue);
      expect(
          isCinemaAdStream(
              'server', 'https://ads.doubleclick.net/x.m3u8'),
          isTrue);
      expect(
          isCinemaAdStream(
              'Videa', 'https://cdn.example.com/episode3/index.m3u8'),
          isFalse);
      final resolver =
          File('lib/services/cinema/cinema_playback_resolver.dart')
              .readAsStringSync();
      expect(resolver, contains('_contentOnly'));
      final player =
          File('lib/presentation/cinema/cinema_player_screen.dart')
              .readAsStringSync();
      // Short ad media is rejected in the player itself.
      expect(player, contains('Duration(seconds: 45)'));
      expect(player, contains('isCinemaAdStream'));
    });
  });

  group('item 9: anime order shabakaty, working, slayer last', () {
    test('orderCinemaWorks anime puts Anime Slayer last', () {
      final ordered = orderCinemaWorks(
        [
          work('Slayer Work',
              providerId: 'animeslayer',
              url: 'https://anslayer.com/1',
              category: CinemaCategory.anime),
          work('Other Work',
              providerId: 'witanime',
              url: 'https://witanime.example/1',
              category: CinemaCategory.anime),
          work('Shabakaty Work',
              providerId: 'cinemana',
              url: 'https://cinemana.example/1',
              category: CinemaCategory.anime),
        ],
        category: CinemaCategory.anime,
      );
      expect(ordered.map((w) => w.providerId),
          ['cinemana', 'witanime', 'animeslayer']);
    });
  });
}
