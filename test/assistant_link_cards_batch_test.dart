import 'dart:io';

import 'package:aram_tv/presentation/assistant/assistant_link_card.dart';
import 'package:aram_tv/presentation/assistant/assistant_typing.dart';
import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/assistant/assistant_cinema_finder.dart';
import 'package:aram_tv/services/assistant/assistant_work_research.dart';
import 'package:aram_tv/services/assistant/gemini_key_pool.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

AramAssistantService service() => AramAssistantService(
      cinemaFinder: AssistantCinemaFinder(
        search: (_, __) async => const [],
        browse: (_) async => const [],
        verify: (_, __, ___) async => true,
      ),
      streamProbe: (_) async => true,
      channelCatalog: () => const [],
    );

void main() {
  group('item 1: compact typing, no header typing label', () {
    testWidgets('typing indicator is a small pill', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: CinematicTypingIndicator()),
        ),
      );
      final pill = find.byKey(const ValueKey('compact-typing-indicator'));
      expect(pill, findsOneWidget);
      expect(tester.getSize(pill).height, lessThan(48));
      expect(find.textContaining('دا يكتب'), findsOneWidget);
    });

    test('header never shows typing label', () {
      final screen = File(
        'lib/presentation/assistant/aram_assistant_screen.dart',
      ).readAsStringSync();
      expect(screen.contains("'دا يكتب…'"), isFalse);
      expect(screen.contains("'متصل'"), isTrue);
    });
  });

  group('item 3: developer luxury card embedded in message', () {
    test('developer question returns card, link not in text', () async {
      final reply = await service().ask('من هو المطور');
      expect(reply.text, contains('Aram Aoyal'));
      expect(reply.text, isNot(contains('t.me')));
      expect(reply.linkCard, isNotNull);
      expect(reply.linkCard!.kind, AssistantLinkCardKind.developer);
      expect(reply.linkCard!.url, 'https://t.me/ro_gy');
      expect(reply.linkCard!.buttonLabel, contains('تيليغرام'));
    });

    testWidgets('developer card renders button without visible link',
        (tester) async {
      var opened = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AssistantLinkCard(
              card: const AssistantLinkCardData(
                kind: AssistantLinkCardKind.developer,
                title: 'Aram Aoyal',
                subtitle: 'مطوّر Aram TV وصاحب التطبيق',
                buttonLabel: 'التواصل على تيليغرام',
                url: 'https://t.me/ro_gy',
              ),
              onOpen: () => opened = true,
            ),
          ),
        ),
      );
      expect(find.text('Aram Aoyal'), findsOneWidget);
      expect(find.textContaining('t.me'), findsNothing);
      await tester.tap(find.text('التواصل على تيليغرام'));
      expect(opened, isTrue);
    });
  });

  group('item 8: app download luxury card', () {
    test('download request returns portal card with steps, no link text',
        () async {
      final reply = await service().ask('اريد تحميل التطبيق');
      expect(reply.linkCard, isNotNull);
      expect(reply.linkCard!.kind, AssistantLinkCardKind.download);
      expect(
        reply.linkCard!.url,
        'https://k69437254-creator.github.io/aram-tv-download-portal/',
      );
      expect(reply.text, isNot(contains('github.io')));
      expect(reply.linkCard!.steps.join(' '), contains('Downloader'));
      expect(reply.linkCard!.steps.join(' '), contains('التلفاز'));
      expect(reply.linkCard!.steps.join(' '), contains('الهاتف'));
    });

    test('latest update request returns download card', () async {
      final reply = await service().ask('شنو آخر تحديث للتطبيق');
      expect(reply.linkCard?.kind, AssistantLinkCardKind.download);
    });

    test('film download is not hijacked by app download card', () async {
      final reply = await service().ask('اريد انزل فيلم باتمان');
      expect(reply.linkCard?.kind, isNot(AssistantLinkCardKind.download));
    });
  });

  group('item 9: arabic/misspelled titles and story description', () {
    CinemaWork dexter() => const CinemaWork(
          title: 'Dexter',
          url: 'https://x.test/dexter',
          category: CinemaCategory.series,
          providerId: 'test',
          year: 2006,
        );

    AssistantCinemaFinder dexterFinder() => AssistantCinemaFinder(
          search: (query, category) async =>
              query.toLowerCase().contains('dexter')
                  ? <CinemaWork>[dexter()]
                  : const <CinemaWork>[],
          browse: (_) async => const <CinemaWork>[],
          verify: (_, __, ___) async => true,
        );

    test('مسلسل ديكستر بالعربي يُفهم ويُبحث بالإنجليزي', () async {
      final svc = AramAssistantService(
        workResearch: AssistantWorkResearch(
          pool: GeminiKeyPool.forTest(
            const <String>[],
            transport: (_, __) async => const GeminiReply(''),
          ),
          httpGet: (_) async => '',
          cache: InMemoryWorkResearchCache(),
        ),
        cinemaFinder: dexterFinder(),
        streamProbe: (_) async => true,
        channelCatalog: () => const [],
      );
      final reply = await svc.ask('مسلسل ديكستر');
      expect(reply.workCards, isNotEmpty);
      expect(reply.workCards.first.title, contains('Dexter'));
    });

    test('أخطاء إملائية عربية وإنجليزية تُفهم', () {
      expect(
        AssistantCinemaFinder.isStrictTitleMatch('ديكستر', 'Dexter'),
        isTrue,
      );
      expect(
        AssistantCinemaFinder.isStrictTitleMatch('دكستر', 'Dexter'),
        isTrue,
      );
      expect(
        AssistantCinemaFinder.isStrictTitleMatch('dekster', 'Dexter'),
        isTrue,
      );
      expect(
        AssistantCinemaFinder.phoneticForms('ديكستر'),
        contains('dexter'),
      );
      expect(
        AssistantCinemaFinder.isStrictTitleMatch('بريكنغ باد', 'Breaking Bad'),
        isTrue,
      );
    });

    test('وصف قصة: بحث إنترنت يحدد العمل ثم يُرسل من المكتبة', () async {
      final pool = GeminiKeyPool.forTest(
        const <String>['test-key'],
        transport: (_, __) async => const GeminiReply(''),
        groundedTransport: (_, __) async => const GeminiGroundedReply(
          'TITLE_EN: Dexter\nTITLE_AR: ديكستر\nYEAR: 2006',
          <String>[],
        ),
      );
      final svc = AramAssistantService(
        pool: pool,
        workResearch: AssistantWorkResearch(
          pool: GeminiKeyPool.forTest(
            const <String>[],
            transport: (_, __) async => const GeminiReply(''),
          ),
          httpGet: (_) async => '',
          cache: InMemoryWorkResearchCache(),
        ),
        cinemaFinder: dexterFinder(),
        streamProbe: (_) async => true,
        channelCatalog: () => const [],
      );
      final reply = await svc.ask(
        'مسلسل عن محقق شرعي يشتغل ويا الشرطة ويقتل المجرمين بالليل',
      );
      expect(reply.text, contains('Dexter'));
      expect(reply.workCards, isNotEmpty);
      expect(reply.workCards.first.isAlternative, isFalse);
    });

    test('وصف قصة لعمل غير متوفر: صدق باسمه المفهوم', () async {
      final pool = GeminiKeyPool.forTest(
        const <String>['test-key'],
        transport: (_, __) async => const GeminiReply(''),
        groundedTransport: (_, __) async => const GeminiGroundedReply(
          'TITLE_EN: Some Missing Show\nTITLE_AR: عمل مفقود\nYEAR: 2020',
          <String>[],
        ),
      );
      final svc = AramAssistantService(
        pool: pool,
        workResearch: AssistantWorkResearch(
          pool: GeminiKeyPool.forTest(
            const <String>[],
            transport: (_, __) async => const GeminiReply(''),
          ),
          httpGet: (_) async => '',
          cache: InMemoryWorkResearchCache(),
        ),
        cinemaFinder: dexterFinder(),
        streamProbe: (_) async => true,
        channelCatalog: () => const [],
      );
      final reply = await svc.ask('مسلسل قصته عن رجل يسافر عبر الزمن كل يوم');
      expect(reply.text, contains('Some Missing Show'));
      expect(reply.text, contains('ما لكيته'));
      expect(reply.workCards, isEmpty);
    });
  });
}
