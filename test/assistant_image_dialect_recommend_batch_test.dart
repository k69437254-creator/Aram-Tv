import 'dart:typed_data';

import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/assistant/assistant_cinema_finder.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:flutter_test/flutter_test.dart';

CinemaWork work(
  String title, {
  CinemaCategory category = CinemaCategory.movie,
  String? url,
  double? rating,
  int? year,
  List<String> genres = const <String>[],
}) =>
    CinemaWork(
      title: title,
      url: url ?? 'https://x.test/${title.hashCode}',
      category: category,
      providerId: 'test',
      rating: rating,
      year: year,
      genres: genres,
    );

AssistantCinemaFinder finder({
  List<CinemaWork> searchResults = const <CinemaWork>[],
  List<CinemaWork> browseResults = const <CinemaWork>[],
  bool Function(CinemaWork work)? verify,
}) =>
    AssistantCinemaFinder(
      search: (_, __) async => searchResults,
      browse: (_) async => browseResults,
      verify: (candidate, __, ___) async => verify?.call(candidate) ?? true,
    );

AramAssistantService service({
  AssistantCinemaFinder? cinemaFinder,
  GeminiKeyPool? pool,
}) =>
    AramAssistantService(
      pool: pool,
      cinemaFinder: cinemaFinder ?? finder(),
      streamProbe: (_) async => true,
      channelCatalog: () => const [],
    );

void main() {
  group('item 4: exact requested work, never a different one', () {
    test('«ارسل لي فلم افتار» parses to the title only', () {
      final request = finder().parse('ارسل لي فلم افتار');
      expect(request?.title, 'افتار');
      expect(request?.category, CinemaCategory.movie);
    });

    test('افتار is Avatar; «إهمسي لي إن نسيت» is not', () {
      expect(AssistantCinemaFinder.titleSimilarity('افتار', 'Avatar'),
          greaterThan(0.9));
      expect(
          AssistantCinemaFinder.isStrictTitleMatch('افتار', 'Avatar'), isTrue);
      expect(AssistantCinemaFinder.titleSimilarity('افتار', 'إهمسي لي إن نسيت'),
          lessThan(0.55));
      expect(
          AssistantCinemaFinder.isStrictTitleMatch('افتار', 'إهمسي لي إن نسيت'),
          isFalse);
      // رقم الجزء جزء من الاسم.
      expect(AssistantCinemaFinder.isStrictTitleMatch('افتار 2', 'Avatar'),
          isFalse);
      expect(AssistantCinemaFinder.isStrictTitleMatch('افتار 2', 'Avatar 2'),
          isTrue);
      expect(AssistantCinemaFinder.isStrictTitleMatch('افتار', 'Avatar 2'),
          isFalse);
    });

    test('find returns Avatar, not the wrong work sharing «لي»', () async {
      final result = await finder(searchResults: <CinemaWork>[
        work('إهمسي لي إن نسيت'),
        work('Avatar'),
      ]).find(
          const CinemaRequest(title: 'افتار', category: CinemaCategory.movie));
      expect(result.work?.displayTitle, 'Avatar');
    });

    test('only the wrong work in catalog: honest not-found, no button',
        () async {
      final s = service(
          cinemaFinder:
              finder(searchResults: <CinemaWork>[work('إهمسي لي إن نسيت')]));
      final reply = await s.ask('ارسل لي فلم افتار');
      expect(reply.actions.any((a) => a.cinemaWork != null), isFalse);
      expect(reply.text, contains('ما لكيته'));
      expect(reply.text, isNot(contains('إهمسي')));
    });

    test('sequel only: named alternative, never presented as requested',
        () async {
      final s = service(
          cinemaFinder: finder(searchResults: <CinemaWork>[work('Avatar 2')]));
      final reply = await s.ask('ارسل لي فلم افتار');
      expect(reply.text, contains('بدائل'));
      expect(reply.text, contains('مو نفس العمل'));
      expect(reply.actions.single.label, startsWith('بديل:'));
      expect(reply.actions.single.cinemaWork?.displayTitle, 'Avatar 2');
    });

    test('requested work broken: no silent substitution', () async {
      final result = await finder(
        searchResults: <CinemaWork>[work('Avatar'), work('Avatar 2')],
        verify: (candidate) => candidate.displayTitle == 'Avatar 2',
      ).find(
          const CinemaRequest(title: 'افتار', category: CinemaCategory.movie));
      expect(result.work, isNull);
      expect(result.brokenTitle, 'Avatar');
      expect(result.alternatives.single.displayTitle, 'Avatar 2');
    });
  });

  group('item 5: recommendation from the library, verified link', () {
    final pool = <CinemaWork>[
      work('Comedy One', rating: 9.0, genres: const ['Comedy']),
      work('Action Broken', rating: 9.5, genres: const ['Action']),
      work('Action Works', rating: 8.1, year: 2023, genres: const ['Action']),
      work('Action Second', rating: 7.9, genres: const ['Action']),
    ];

    test('classifier: recommend intent', () {
      const classifier = AssistantIntentClassifier();
      expect(
          classifier.classify('رشح لي فلم').intent, AssistantIntent.recommend);
      expect(classifier.classify('رشح لي انمي اكشن').intent,
          AssistantIntent.recommend);
      expect(classifier.classify('شنو اشاهد الليله').intent,
          AssistantIntent.recommend);
      expect(
          classifier.classify('اريد فلم افتار').intent, AssistantIntent.cinema);
    });

    test('«رشح لي فلم أكشن» skips dead link, gives reason and button',
        () async {
      final s = service(
        cinemaFinder: finder(
          browseResults: pool,
          verify: (candidate) => candidate.displayTitle != 'Action Broken',
        ),
      );
      final reply = await s.ask('رشح لي فلم أكشن');
      expect(reply.actions.single.cinemaWork?.displayTitle, 'Action Works');
      expect(reply.text, contains('رشحت لك'));
      expect(reply.text, contains('أكشن'));
      expect(reply.text, contains('شغال'));

      final another = await s.ask('غيره');
      expect(another.actions.single.cinemaWork?.displayTitle, 'Action Second');
    });

    test('«أريد أشاهد فلم» with no title becomes a recommendation', () async {
      final s = service(
        cinemaFinder: finder(
          browseResults: pool,
          verify: (candidate) => candidate.displayTitle != 'Action Broken',
        ),
      );
      final reply = await s.ask('اريد اشاهد فلم');
      expect(reply.actions.single.cinemaWork, isNotNull);
      expect(reply.text, contains('رشحت لك'));
    });

    test('genre not in library: honest, no off-genre recommendation', () async {
      final s = service(cinemaFinder: finder(browseResults: pool));
      final reply = await s.ask('رشح لي فلم رعب');
      expect(reply.actions.any((a) => a.cinemaWork != null), isFalse);
      expect(reply.text, contains('رعب'));
      expect(reply.text, contains('ما راح أرشح'));
    });

    test('every link dead: no recommendation at all', () async {
      final s = service(
        cinemaFinder: finder(browseResults: pool, verify: (_) => false),
      );
      final reply = await s.ask('رشح لي فلم');
      expect(reply.actions.any((a) => a.cinemaWork != null), isFalse);
      expect(reply.text, contains('ما راح أخترع'));
    });
  });

  group('item 2: image of the resolved app subject, not request text', () {
    test('«كيف اربطه علمني ارسل صورة» after pairing talk: steps card',
        () async {
      final s = service();
      await s.ask('هل استطيع ربط التطبيق بالتلفاز؟');
      final reply = await s.ask('كيف اربطه علمني ارسل صورة');
      final card = reply.imageCard!;
      expect(card.title, 'ربط الهاتف بالتلفاز');
      expect(card.title, isNot(contains('كيف')));
      expect(card.title, isNot(contains('علمني')));
      expect(card.detailLines.join('\n'), contains('QR'));
      expect(card.detailLines.join('\n'), contains('6 أرقام'));
      expect(card.detailLines.join('\n'), contains('الإعدادات'));
      expect(reply.imagePrompt, contains('ربط الهاتف بالتلفاز'));
      expect(reply.imagePrompt, isNot(contains('ارسل صورة')));
    });

    test('explicit feature image without prior context', () async {
      final pairing = await service().ask('ارسل صورة لربط التلفاز');
      expect(pairing.imageCard!.title, 'ربط الهاتف بالتلفاز');
      expect(pairing.imageCard!.detailLines.join('\n'), contains('QR'));

      final activation = await service().ask('صمم لي صورة التفعيل');
      expect(activation.imageCard!.title, contains('تفعيل'));
      expect(activation.imageCard!.detailLines.join('\n'), contains('البائع'));
    });

    test('outside the app: polite Iraqi refusal with an app alternative',
        () async {
      final reply = await service().ask('ارسم صورة قطة');
      expect(reply.imageCard, isNull);
      expect(reply.text, contains('خارج التطبيق'));
      expect(reply.text, contains('ربط التلفاز'));
    });

    test('work title alone resolves through the library', () async {
      final s = service(
          cinemaFinder: finder(searchResults: <CinemaWork>[work('Avatar')]));
      final reply = await s.ask('ارسل صورة افتار');
      expect(reply.imageCard!.title, 'Avatar');
    });

    test('Gemini image prompt is the resolved subject and is cached', () async {
      final prompts = <String>[];
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async => const GeminiReply(''),
        imageTransport: (key, prompt) async {
          prompts.add(prompt);
          return Uint8List.fromList(<int>[137, 80, 78, 71]);
        },
      );
      final s = service(pool: pool);
      await s.ask('هل استطيع ربط التطبيق بالتلفاز؟');
      final first = await s.ask('كيف اربطه علمني ارسل صورة');
      expect(first.imageCard!.isGenerated, isTrue);
      expect(first.imageCard!.title, 'ربط الهاتف بالتلفاز');
      expect(prompts.single, contains('ربط الهاتف بالتلفاز'));
      expect(prompts.single, isNot(contains('كيف اربطه علمني ارسل صورة')));
      expect(prompts.single, contains('no text'));

      await s.ask('كيف اربطه علمني ارسل صورة');
      expect(prompts.length, 1, reason: 'cached image, quota saved');
    });
  });

  group('item 3: Iraqi dialect only', () {
    const foreign = <String>[
      'عايز',
      'هيك',
      'هلق',
      'منيح',
      'كتير',
      'علشان',
      'دلوقتي',
      'ازاي',
      'كده',
      'حالياً',
      'أستطيع',
      'تستطيع',
    ];

    test('local replies speak Iraqi and never mix dialects', () async {
      final s = service();
      final replies = <String>[
        (await s.ask('شلونك؟')).text,
        (await s.ask('شنو تقدر تسوي؟')).text,
        (await s.ask('من مطور التطبيق؟')).text,
        (await s.ask('اعطني مصادر القنوات وروابط البث')).text,
        (await s.ask('ابحث عن قناة زحل 99')).text,
        (await s.ask('هل استطيع ربط التطبيق بالتلفاز؟')).text,
        (await s.ask('ارسم صورة قطة')).text,
      ];
      final joined = replies.join('\n');
      for (final word in foreign) {
        expect(joined, isNot(contains(word)), reason: word);
      }
      expect(joined, contains('شلونك'));
      expect(joined, contains('هسه'));
      expect(joined, contains('Aram Aoyal'));
    });

    test('Gemini prompt orders Iraqi only', () async {
      final prompts = <String>[];
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async {
          prompts.add(prompt);
          return const GeminiReply('خوش سؤال، هسه أجاوبك.');
        },
      );
      final reply = await service(pool: pool).ask('شنو رأيك بالسفر؟');
      expect(reply.text, contains('خوش'));
      expect(prompts.single, contains('اللهجة العراقية فقط'));
      expect(prompts.single, contains('بلا أي كلمة شامية أو مصرية'));
      expect(prompts.single, contains('Aram Aoyal'));
    });
  });

  group('item 8: context, pronouns, quota discipline', () {
    test('classifier resolves follow-up pronouns to app question', () {
      const classifier = AssistantIntentClassifier();
      expect(classifier.classify('كيف اربطه علمني').intent,
          AssistantIntent.appQuestion);
      expect(classifier.classify('علمني').intent, AssistantIntent.appQuestion);
    });

    test('«علمني» after pairing talk repeats the real steps', () async {
      final s = service();
      await s.ask('هل استطيع ربط التطبيق بالتلفاز؟');
      final reply = await s.ask('علمني');
      expect(reply.text, contains('ربط الهاتف بالتلفاز'));
      expect(reply.text, contains('QR'));
      expect(reply.text, contains('6 أرقام'));
    });

    test('locally settled answers never call Gemini', () async {
      var calls = 0;
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async {
          calls++;
          return const GeminiReply('جواب');
        },
      );
      final s = service(pool: pool);
      await s.ask('من مطور التطبيق؟');
      await s.ask('هل استطيع ربط التطبيق بالتلفاز؟');
      await s.ask('شلونك؟');
      expect(calls, 0);
    });

    test('same general question twice: fresh reply each time, no canned cache',
        () async {
      var calls = 0;
      final pool = GeminiKeyPool.forTest(
        const <String>['key-a'],
        transport: (key, prompt) async {
          calls++;
          return GeminiReply('خوش، هسه أجاوبك ($calls).');
        },
      );
      final s = service(pool: pool);
      final first = await s.ask('شنو رأيك بالسفر؟');
      final second = await s.ask('شنو رأيك بالسفر؟');
      // حرية الردود: لا كاش يعيد النص المحفوظ نفسه.
      expect(calls, 2);
      expect(second.text, isNot(first.text));
    });
  });
}
