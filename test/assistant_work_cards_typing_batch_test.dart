import 'dart:io';
import 'dart:typed_data';

import 'package:aram_tv/presentation/assistant/assistant_typing.dart';
import 'package:aram_tv/presentation/assistant/assistant_work_card.dart';
import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/assistant/assistant_cinema_finder.dart';
import 'package:aram_tv/services/assistant/assistant_work_research.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

CinemaWork work(
  String title, {
  CinemaCategory category = CinemaCategory.movie,
  String? posterUrl,
  double? rating,
  int? year,
  String description = '',
  List<String> genres = const <String>[],
}) =>
    CinemaWork(
      title: title,
      url: 'https://x.test/${title.hashCode}',
      category: category,
      providerId: 'test',
      posterUrl: posterUrl,
      rating: rating,
      year: year,
      description: description,
      genres: genres,
    );

AssistantCinemaFinder finder({
  List<CinemaWork> searchResults = const <CinemaWork>[],
  List<CinemaWork> browseResults = const <CinemaWork>[],
}) =>
    AssistantCinemaFinder(
      search: (_, __) async => searchResults,
      browse: (_) async => browseResults,
      verify: (_, __, ___) async => true,
    );

AramAssistantService service({
  AssistantCinemaFinder? cinemaFinder,
  GeminiKeyPool? pool,
}) =>
    AramAssistantService(
      pool: pool,
      workResearch: AssistantWorkResearch(
        pool: pool,
        httpGet: (_) async => '',
        cache: InMemoryWorkResearchCache(),
      ),
      cinemaFinder: cinemaFinder ?? finder(),
      streamProbe: (_) async => true,
      channelCatalog: () => const [],
    );

void main() {
  group('item 6: spoiler-free short synopsis', () {
    test('strips html/prefix and drops explicit spoiler sentences', () {
      final synopsis = assistantWorkSynopsis(
        '<p>قصة: بطل شاب يطلع برحلة يدور على أخوه. '
        'وفي النهاية يموت البطل وتتكشف الحقيقة الصادمة.</p>',
      );
      expect(synopsis, contains('بطل شاب'));
      expect(synopsis, isNot(contains('يموت')));
      expect(synopsis, isNot(contains('النهاية')));
      expect(synopsis, isNot(contains('<p>')));
    });

    test('long description truncates at a word boundary, empty stays empty',
        () {
      final long = List<String>.filled(80, 'كلمة').join(' ');
      final synopsis = assistantWorkSynopsis('$long. جملة ثانية هنا.');
      expect(synopsis.length, lessThanOrEqualTo(245));
      expect(synopsis, endsWith('…'));
      expect(assistantWorkSynopsis('   '), isEmpty);
      expect(
        assistantWorkSynopsis('في النهاية يموت الجميع.'),
        isEmpty,
        reason: 'spoiler-only description yields no invented synopsis',
      );
    });
  });

  group('items 4+6: recommendation/display work card', () {
    test('recommendation carries poster, rating, year, synopsis, open action',
        () async {
      var geminiCalls = 0;
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async {
          geminiCalls++;
          return const GeminiReply('نبذة مخترعة');
        },
      );
      final s = service(
        pool: pool,
        cinemaFinder: finder(browseResults: <CinemaWork>[
          work(
            'Action Works',
            posterUrl: 'https://img.test/poster.jpg',
            rating: 8.1,
            year: 2023,
            genres: const <String>['Action'],
            description: 'جندي متقاعد يرجع للميدان حتى ينقذ صديقه القديم. '
                'وفي النهاية يموت الشرير.',
          ),
        ]),
      );
      final reply = await s.ask('رشح لي فلم أكشن');
      final card = reply.workCards.single;
      expect(card.badge, 'ترشيح Aram');
      expect(card.title, 'Action Works');
      expect(card.posterUrl, 'https://img.test/poster.jpg');
      expect(card.ratingLabel, contains('8.1'));
      expect(card.releaseLabel, contains('2023'));
      expect(card.synopsis, contains('جندي متقاعد'));
      expect(card.synopsis, isNot(contains('يموت')));
      expect(card.synopsisSource, AssistantSynopsisSource.library);
      expect(card.openLabel, contains('Action Works'));
      expect(reply.actions.single.cinemaWork?.displayTitle, 'Action Works');
      expect(geminiCalls, 0,
          reason: 'library synopsis present: Gemini quota untouched');
    });

    test('no library description: Gemini synopsis, no-spoiler prompt, cached',
        () async {
      final prompts = <String>[];
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async => const GeminiReply(''),
        groundedTransport: (key, prompt) async {
          prompts.add(prompt);
          return const GeminiGroundedReply(
            '{"found":true,"title":"Quiet Knight","year":2021,'
            '"synopsis":"فارس وحيد يحمي قرية صغيرة من عصابة تخوف أهلها.",'
            '"rating":null}',
            <String>[],
          );
        },
      );
      final s = service(
        pool: pool,
        cinemaFinder: finder(browseResults: <CinemaWork>[
          work('Quiet Knight', rating: 7.4, year: 2021),
          work('Second Knight', rating: 7.0, year: 2020),
        ]),
      );
      final reply = await s.ask('رشح لي فلم');
      final card = reply.workCards.single;
      expect(card.synopsis, contains('فارس وحيد'));
      expect(card.synopsisSource, AssistantSynopsisSource.researched);
      expect(prompts.single, contains('دون حرق النهاية'));
      expect(prompts.single, contains('لا تخمّن'));
      expect(prompts.single, contains('Quiet Knight'));
    });

    test('Gemini unsure: honest empty synopsis, nothing fabricated', () async {
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async => const GeminiReply(''),
        groundedTransport: (key, prompt) async =>
            const GeminiGroundedReply('{"found":false}', <String>[]),
      );
      final s = service(
        pool: pool,
        cinemaFinder: finder(browseResults: <CinemaWork>[
          work('Obscure Film'),
        ]),
      );
      final reply = await s.ask('رشح لي فلم');
      final card = reply.workCards.single;
      expect(card.synopsis, isEmpty);
      expect(card.synopsisSource, AssistantSynopsisSource.unavailable);
      expect(card.ratingLabel, contains('غير متوفر'));
      expect(card.releaseLabel, contains('غير متوفرة'));
      expect(card.posterUrl, isNull);
    });

    test('exact requested anime gets its card; alternatives are labelled',
        () async {
      final exact = service(
        cinemaFinder: finder(searchResults: <CinemaWork>[
          work(
            'Detective Conan',
            category: CinemaCategory.anime,
            posterUrl: 'https://img.test/conan.jpg',
            rating: 8.5,
            year: 1996,
            description: 'محقق صغير يحل قضايا غامضة ويا أصدقائه.',
          ),
        ]),
      );
      final found = await exact.ask('ارسل لي انمي كونان');
      expect(found.workCards.single.badge, 'العمل المطلوب');
      expect(found.workCards.single.categoryLabel, 'أنمي');
      expect(found.workCards.single.posterUrl, 'https://img.test/conan.jpg');

      final sequelOnly = service(
        cinemaFinder: finder(searchResults: <CinemaWork>[
          work('Avatar 2', rating: 7.6, year: 2022),
        ]),
      );
      final alternative = await sequelOnly.ask('ارسل لي فلم افتار');
      final card = alternative.workCards.single;
      expect(card.isAlternative, isTrue);
      expect(card.badge, contains('بديل قريب'));
      expect(card.badge, contains('مو نفس العمل'));
      expect(card.openLabel, startsWith('فتح البديل'));
    });
  });

  group('item 6: story of a specific work, from its data or Gemini', () {
    test('library story drops the spoiler ending and carries the card',
        () async {
      final s = service(
        cinemaFinder: finder(searchResults: <CinemaWork>[
          work(
            'Avatar',
            posterUrl: 'https://img.test/avatar.jpg',
            rating: 7.9,
            year: 2009,
            description: 'جندي يسافر لكوكب بعيد ويتعرف على أهله الأصليين. '
                'وفي النهاية يموت القائد الشرير.',
          ),
        ]),
      );
      await s.ask('ارسل لي فلم افتار');
      final story = await s.ask('اشرح قصته');
      expect(story.text, contains('جندي يسافر'));
      expect(story.text, isNot(contains('يموت')));
      expect(story.workCards.single.badge, 'قصة العمل');
      expect(story.workCards.single.posterUrl, 'https://img.test/avatar.jpg');
      expect(story.workCards.single.synopsis, isNot(contains('يموت')));
    });

    test('Gemini story only for that work; unsure means honest, no invention',
        () async {
      final prompts = <String>[];
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async {
          prompts.add(prompt);
          return const GeminiReply('ما أعرف هذا العمل بيقين.');
        },
      );
      final s = service(
        pool: pool,
        cinemaFinder: finder(searchResults: <CinemaWork>[
          work('Mystery Work', year: 2018),
        ]),
      );
      await s.ask('ارسل لي فلم Mystery Work');
      prompts.clear();
      final story = await s.ask('اشرح قصته');
      expect(prompts.single, contains('Mystery Work'));
      expect(prompts.single, contains('دون ما تحرق النهاية'));
      expect(story.text, contains('ما راح أخترع'));
      expect(story.workCards.single.synopsis, isEmpty);
    });
  });

  group('item 5: cinematic typing + generated typing sound', () {
    test('generated WAV is a short, audible, non-clipping typing loop', () {
      final wav = buildAssistantTypingWav();
      expect(String.fromCharCodes(wav.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(wav.sublist(8, 12)), 'WAVE');
      final data = ByteData.sublistView(wav);
      expect(data.getUint32(24, Endian.little), 22050);
      final sampleCount = (wav.length - 44) ~/ 2;
      final seconds = sampleCount / 22050;
      expect(seconds, inInclusiveRange(2.0, 3.5));
      var peak = 0;
      var energy = 0.0;
      for (var i = 0; i < sampleCount; i++) {
        final value = data.getInt16(44 + i * 2, Endian.little).abs();
        if (value > peak) peak = value;
        energy += value;
      }
      expect(peak, greaterThan(3000), reason: 'audible taps');
      expect(peak, lessThan(30000), reason: 'not clipping/annoying');
      expect(energy / sampleCount, greaterThan(50),
          reason: 'real taps, not silence');
      expect(buildAssistantTypingWav(), wav, reason: 'deterministic');
    });

    test('typing sound respects device mute and stops with the reply', () {
      final typing = File(
        'lib/presentation/assistant/assistant_typing.dart',
      ).readAsStringSync();
      expect(typing, contains('AndroidAudioUsage.assistanceSonification'));
      expect(typing, contains('handleAudioSessionActivation: false'));
      expect(typing, contains('maxPlay'));
      final screen = File(
        'lib/presentation/assistant/aram_assistant_screen.dart',
      ).readAsStringSync();
      expect(screen, contains('CinematicTypingIndicator'));
      expect(screen, isNot(contains('CircularProgressIndicator')));
      expect(screen, contains('_typingSound.start()'));
      expect(screen, contains('_typingSound.stop()'));
      expect(screen, contains('AssistantWorkCard'));
    });

    testWidgets('typing indicator is a wave + typed text, no spinner',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: CinematicTypingIndicator()),
        ),
      );
      await tester.pump(const Duration(milliseconds: 900));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        find.byKey(const ValueKey<String>('cinematic-typing-wave')),
        findsOneWidget,
      );
      expect(find.textContaining('دا يكتب'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('work card shows poster fallback, meta, synopsis, open tap',
        (tester) async {
      var opened = 0;
      final card = AssistantWorkCardData(
        work: work(
          'Quiet Knight',
          rating: 7.4,
          year: 2021,
          genres: const <String>['Drama'],
        ),
        badge: 'ترشيح Aram',
        synopsis: 'فارس وحيد يحمي قرية صغيرة من عصابة تخوف أهلها.',
        synopsisSource: AssistantSynopsisSource.library,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AssistantWorkCard(card: card, onOpen: () => opened++),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('Quiet Knight'), findsWidgets);
      expect(find.text('ترشيح Aram'), findsOneWidget);
      expect(find.text('7.4'), findsOneWidget);
      expect(find.text('2021'), findsOneWidget);
      expect(find.textContaining('فارس وحيد'), findsOneWidget);
      expect(find.textContaining('نبذة دون حرق'), findsOneWidget);
      expect(find.text('فتح «Quiet Knight»'), findsOneWidget);
      await tester.tap(find.text('فتح «Quiet Knight»'));
      expect(opened, 1);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('missing rating/year are honest, never invented',
        (tester) async {
      final card = AssistantWorkCardData(
        work: work('Obscure Film'),
        badge: 'العمل المطلوب',
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AssistantWorkCard(card: card, onOpen: () {}),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.text('التقييم غير متوفر'), findsOneWidget);
      expect(find.text('سنة الصدور غير متوفرة'), findsOneWidget);
      expect(find.textContaining('مو متوفرة ببيانات المكتبة'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
