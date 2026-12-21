import 'dart:io';

import 'package:aram_tv/presentation/assistant/assistant_comparison_card.dart';
import 'package:aram_tv/services/assistant/assistant_cards.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _pumpCard(
  WidgetTester tester,
  AssistantComparisonCardData card, {
  required double width,
}) async {
  tester.view.physicalSize = Size(width, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Directionality(
          textDirection: TextDirection.rtl,
          child: SingleChildScrollView(
            // حشوة تقارب هامش فقاعة المساعد على الهاتف.
            padding: const EdgeInsets.all(14),
            child: AssistantComparisonCard(card: card),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  group('assistant comparison card', () {
    testWidgets(
        'player card shows both sides, rows and conclusion '
        'without overflow on a phone width', (tester) async {
      const card = AssistantComparisonCardData(
        kind: AssistantComparisonKind.player,
        title: 'مقارنة هدّافي الموسم',
        subtitle: 'أرقام كل المسابقات حتى آخر تحديث',
        firstName: 'كيليان مبابي',
        secondName: 'إرلينغ هالاند',
        firstSubtitle: 'ريال مدريد — مهاجم',
        secondSubtitle: 'مانشستر سيتي — مهاجم',
        firstImageUrl: 'https://upload.wikimedia.org/mbappe.jpg',
        secondImageUrl: 'https://upload.wikimedia.org/haaland.jpg',
        rows: <AssistantComparisonRow>[
          AssistantComparisonRow(
            label: 'الأهداف في كل المسابقات هذا الموسم',
            firstValue: '27 هدفاً',
            secondValue: '24 هدفاً',
            winner: AssistantComparisonWinner.first,
          ),
          AssistantComparisonRow(
            label: 'التمريرات الحاسمة',
            firstValue: '6 تمريرات حاسمة لزملائه',
            secondValue: '9 تمريرات حاسمة لزملائه',
            winner: AssistantComparisonWinner.second,
          ),
          AssistantComparisonRow(
            label: 'المباريات',
            firstValue: '30 مباراة',
            secondValue: '30 مباراة',
            winner: AssistantComparisonWinner.tie,
          ),
          AssistantComparisonRow(
            label: 'المركز الأساسي',
            firstValue: 'مهاجم صريح يميل لليسار',
            secondValue: 'مهاجم صندوق كلاسيكي',
          ),
        ],
        conclusion: 'مبابي متفوق تهديفياً هالموسم، وهالاند أوضح '
            'بصناعة الفرص لزملائه، فالأفضلية تعتمد على أسلوب فريقك.',
        footnote: 'أرقام هذا الموسم حتى آخر تحديث متوفر.',
      );

      await _pumpCard(tester, card, width: 360);

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('assistant-comparison-card-player')),
        findsOneWidget,
      );
      expect(find.text('مقارنة هدّافي الموسم'), findsOneWidget);
      expect(find.text('مقارنة'), findsOneWidget);
      expect(find.text('VS'), findsOneWidget);
      expect(find.text('كيليان مبابي'), findsOneWidget);
      expect(find.text('إرلينغ هالاند'), findsOneWidget);
      expect(find.text('ريال مدريد — مهاجم'), findsOneWidget);
      expect(find.text('مانشستر سيتي — مهاجم'), findsOneWidget);
      final firstImage = tester.widget<Image>(
        find.byKey(const ValueKey('comparison-image-first')),
      );
      final secondImage = tester.widget<Image>(
        find.byKey(const ValueKey('comparison-image-second')),
      );
      expect(firstImage.width, 62);
      expect(firstImage.height, 62);
      expect(firstImage.fit, BoxFit.cover);
      expect(secondImage.fit, BoxFit.cover);
      expect(
        (firstImage.image as ResizeImage).width,
        62,
        reason: 'player thumbnail is memory-downscaled',
      );

      // الطرف الأول يميناً والثاني يساراً في اتجاه RTL.
      expect(
        tester.getCenter(find.text('كيليان مبابي')).dx,
        greaterThan(tester.getCenter(find.text('إرلينغ هالاند')).dx),
      );
      expect(
        tester.getCenter(find.text('27 هدفاً')).dx,
        greaterThan(tester.getCenter(find.text('24 هدفاً')).dx),
      );

      for (final row in card.rows) {
        expect(find.text(row.label), findsOneWidget);
        // قيمة التعادل قد تتطابق بين الطرفين فتظهر مرتين.
        expect(find.text(row.firstValue), findsWidgets);
        expect(find.text(row.secondValue), findsWidgets);
      }

      expect(find.text('30 مباراة'), findsNWidgets(2));

      // نقطة التفوق تظهر للمتفوق فقط، لا للتعادل ولا للصف الوصفي.
      expect(
        find.byKey(const ValueKey('comparison-winner-first-0')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('comparison-winner-second-1')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('comparison-winner-first-2')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('comparison-winner-second-2')),
        findsNothing,
      );

      expect(find.text('خلاصة التحليل'), findsOneWidget);
      expect(find.text(card.conclusion), findsOneWidget);
      expect(find.text(card.footnote!), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'club card shows both clubs, rows and conclusion '
        'without overflow on a narrow phone width', (tester) async {
      const card = AssistantComparisonCardData(
        kind: AssistantComparisonKind.club,
        title: 'ريال مدريد × برشلونة',
        firstName: 'ريال مدريد',
        secondName: 'برشلونة',
        firstSubtitle: 'الدوري الإسباني',
        secondSubtitle: 'الدوري الإسباني',
        firstImageUrl: 'https://example.com/real-madrid.png',
        secondImageUrl: 'https://example.com/barcelona.png',
        rows: <AssistantComparisonRow>[
          AssistantComparisonRow(
            label: 'النقاط',
            firstValue: '45 نقطة من 18 مباراة',
            secondValue: '42 نقطة من 18 مباراة',
            winner: AssistantComparisonWinner.first,
          ),
          AssistantComparisonRow(
            label: 'الأهداف المسجلة',
            firstValue: '38 هدفاً',
            secondValue: '47 هدفاً في الدوري وحده',
            winner: AssistantComparisonWinner.second,
          ),
          AssistantComparisonRow(
            label: 'المركز الحالي في جدول الترتيب',
            firstValue: 'الأول',
            secondValue: 'الثاني',
            winner: AssistantComparisonWinner.first,
          ),
        ],
        conclusion: 'الريال متقدم بالنقاط والصدارة، وبرشلونة أقوى '
            'هجومياً، فالسباق بعده مفتوح على مصراعيه.',
      );

      await _pumpCard(tester, card, width: 320);

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('assistant-comparison-card-club')),
        findsOneWidget,
      );
      expect(find.text('ريال مدريد × برشلونة'), findsOneWidget);
      expect(find.text('مقارنة'), findsOneWidget);
      expect(find.text('VS'), findsOneWidget);
      expect(find.text('ريال مدريد'), findsOneWidget);
      expect(find.text('برشلونة'), findsOneWidget);
      final firstCrest = tester.widget<Image>(
        find.byKey(const ValueKey('comparison-image-first')),
      );
      final secondCrest = tester.widget<Image>(
        find.byKey(const ValueKey('comparison-image-second')),
      );
      expect(firstCrest.width, 62);
      expect(firstCrest.fit, BoxFit.contain);
      expect(secondCrest.fit, BoxFit.contain);
      expect(
        tester.getCenter(find.text('ريال مدريد')).dx,
        greaterThan(tester.getCenter(find.text('برشلونة')).dx),
      );

      for (final row in card.rows) {
        expect(find.text(row.label), findsOneWidget);
        // قيمة التعادل قد تتطابق بين الطرفين فتظهر مرتين.
        expect(find.text(row.firstValue), findsWidgets);
        expect(find.text(row.secondValue), findsWidgets);
      }

      expect(find.text('خلاصة التحليل'), findsOneWidget);
      expect(find.text(card.conclusion), findsOneWidget);
      // بلا footnote لا تظهر ملحوظة فارغة.
      expect(find.byIcon(Icons.info_outline_rounded), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('missing thumbnails keep an elegant fixed-size fallback',
        (tester) async {
      const card = AssistantComparisonCardData(
        kind: AssistantComparisonKind.player,
        title: 'مقارنة لاعبين',
        firstName: 'لاعب أول',
        secondName: 'لاعب ثانٍ',
        rows: <AssistantComparisonRow>[
          AssistantComparisonRow(
            label: 'الأهداف',
            firstValue: '10',
            secondValue: '9',
            winner: AssistantComparisonWinner.first,
          ),
        ],
        conclusion: 'خلاصة قصيرة.',
      );

      await _pumpCard(tester, card, width: 320);

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('comparison-image-fallback-first')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('comparison-image-fallback-second')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.person_rounded), findsNWidgets(2));
    });

    test(
        'assistant screen carries and renders comparisonCard '
        'inside the bubble after the text', () {
      final screen = File(
        'lib/presentation/assistant/aram_assistant_screen.dart',
      ).readAsStringSync();

      expect(
        screen.contains("import 'assistant_comparison_card.dart';"),
        isTrue,
      );
      expect(screen.contains('this.comparisonCard'), isTrue);
      expect(
        screen.contains('final AssistantComparisonCardData? comparisonCard;'),
        isTrue,
      );
      expect(
        screen.contains('comparisonCard: reply.comparisonCard'),
        isTrue,
      );
      expect(screen.contains('message.comparisonCard'), isTrue);
      expect(
        screen.contains(
          'AssistantComparisonCard(card: message.comparisonCard!)',
        ),
        isTrue,
      );

      final textIndex = screen.indexOf('message.text,');
      final cardIndex = screen.indexOf('AssistantComparisonCard(');
      expect(textIndex, greaterThanOrEqualTo(0));
      expect(cardIndex, greaterThan(textIndex));
    });
  });
}
