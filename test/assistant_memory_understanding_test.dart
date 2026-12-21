import 'dart:io';

import 'package:aram_tv/services/assistant/assistant_intent.dart';
import 'package:aram_tv/services/assistant/assistant_memory.dart';
import 'package:aram_tv/services/assistant/assistant_understanding.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

void main() {
  group('AssistantMemory', () {
    late Directory dir;
    late Box<dynamic> box;
    var now = DateTime(2026, 12, 21, 12);

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('assistant_memory_test');
      Hive.init(dir.path);
      box = await Hive.openBox<dynamic>('app_settings');
      now = DateTime(2026, 12, 21, 12);
    });

    tearDown(() async {
      await Hive.close();
      if (await dir.exists()) await dir.delete(recursive: true);
    });

    AssistantMemory memory({int maxTurns = 24}) =>
        AssistantMemory(box: box, now: () => now, maxTurns: maxTurns);

    test('يحفظ الأدوار وآخر المواضيع ويسترجعها بعد إعادة الإنشاء', () async {
      final first = memory();
      await first.rememberUser(
        'شوكت يلعب ريال مدريد؟',
        subjectKind: AssistantMemorySubjectKind.team,
        subjectLabel: 'ريال مدريد',
        subjectKey: 'real madrid',
      );
      await first.rememberAssistant('يلعب باجر بالليل.');
      await first.rememberSubject(
        AssistantMemorySubjectKind.channel,
        'بين سبورت 1',
      );

      final second = memory();
      await second.load();
      expect(second.turns, hasLength(2));
      expect(second.turns.first.role, AssistantMemoryRole.user);
      expect(second.turns.last.role, AssistantMemoryRole.assistant);
      expect(second.lastTeam?.label, 'ريال مدريد');
      expect(second.lastTeam?.key, 'real madrid');
      expect(second.lastChannel?.label, 'بين سبورت 1');
      expect(second.lastSubject?.kind, AssistantMemorySubjectKind.channel);

      final context = second.promptContext();
      expect(context, contains('آخر فريق: ريال مدريد'));
      expect(context, contains('المستخدم: شوكت يلعب ريال مدريد؟'));
      expect(context, contains('Aram: يلعب باجر بالليل.'));
    });

    test('يستخرج التفضيلات الصريحة فقط ويبقيها في السياق', () async {
      final m = memory();
      await m.rememberUser('فريقي المفضل هو ريال مدريد');
      await m.rememberUser('أشجع برشلونة بس أحب أفلام أكشن');
      await m.rememberUser('اسمي آرام');
      expect(m.favoriteTeam, 'برشلونة');
      expect(m.preference(AssistantPreferenceKeys.favoriteGenre), 'أكشن');
      expect(m.preference(AssistantPreferenceKeys.userName), 'آرام');
      expect(m.promptContext(), contains('فريقه المفضل: برشلونة'));

      await m.setPreference(AssistantPreferenceKeys.favoriteTeam, null);
      expect(m.favoriteTeam, isNull);
    });

    test('ينقّي الأسرار والروابط والمفاتيح قبل الحفظ', () async {
      final m = memory();
      await m.rememberUser(
        'مفتاحي AIzaSyA1234567890abcdefghij ورابطي '
        'https://example.com/stream.m3u8 وكلمة السر: hunter2 وبريدي a@b.com',
      );
      final saved = m.turns.single.text;
      expect(saved, isNot(contains('AIza')));
      expect(saved, isNot(contains('http')));
      expect(saved, isNot(contains('m3u8')));
      expect(saved, isNot(contains('hunter2')));
      expect(saved, isNot(contains('a@b.com')));
      expect(
        AssistantMemory.sanitizeForMemory('token: abcdefghijklmnop'),
        isNot(contains('abcdefghijklmnop')),
      );
    });

    test('يحدّ عدد الأدوار ولا يكرر نفس الدور متتالياً', () async {
      final m = memory(maxTurns: 4);
      for (var i = 0; i < 6; i++) {
        await m.rememberUser('سؤال $i');
      }
      await m.rememberUser('سؤال 5');
      expect(m.turns, hasLength(4));
      expect(m.turns.first.text, 'سؤال 2');
      expect(m.turns.last.text, 'سؤال 5');
    });

    test('الأدوار والمواضيع تنتهي، والتفضيلات تبقى حتى المسح', () async {
      final m = memory();
      await m.rememberUser(
        'فريقي المفضل ريال مدريد',
        subjectKind: AssistantMemorySubjectKind.team,
        subjectLabel: 'ريال مدريد',
      );
      now = now.add(const Duration(days: 4));
      expect(m.lastTeam, isNull, reason: 'الموضوع ينتهي بعد ٣ أيام');
      now = now.add(const Duration(days: 4));
      await m.rememberAssistant('هلا بيك');
      expect(
        m.turns.map((t) => t.text),
        isNot(contains('فريقي المفضل ريال مدريد')),
        reason: 'الدور ينتهي بعد ٧ أيام',
      );
      expect(m.favoriteTeam, 'ريال مدريد');

      await m.clear(keepPreferences: true);
      expect(m.turns, isEmpty);
      expect(m.favoriteTeam, 'ريال مدريد');
      await m.clear();
      expect(m.favoriteTeam, isNull);
      expect(m.promptContext(), isEmpty);
    });

    test('سياق الموجّه مضغوط ضمن الحد المطلوب', () async {
      final m = memory();
      for (var i = 0; i < 10; i++) {
        await m.rememberUser('سؤال طويل رقم $i ${'كلمة ' * 40}');
      }
      final context = m.promptContext(maxTurns: 4, maxChars: 400);
      expect(context.length, lessThanOrEqualTo(401));
      expect(context, contains('سؤال طويل رقم 9'));
      expect(context, isNot(contains('سؤال طويل رقم 0')));
    });
  });

  group('AssistantUnderstandingEngine', () {
    const engine = AssistantUnderstandingEngine();
    const classifier = AssistantIntentClassifier();

    test('يوسّع الاختصارات والعراقي ويستنتج المباراة القادمة', () {
      final result = engine.understand('شوكت يلعب البرشا؟');
      expect(result.corrected, 'متى يلعب برشلونه');
      expect(result.intent, AssistantIntent.nextMatch);
      expect(result.team?.arabicName, contains('برشلونة'));
      expect(result.confidence, greaterThan(0.8));
      expect(result.needsClarification, isFalse);
      expect(result.corrections, isNotEmpty);
    });

    test('«وين قناة الريال» مباراة وقناتها لا بحث قناة باسم الفريق', () {
      final result = engine.understand('وين قناة الريال');
      expect(result.corrected, 'اين قناه ريال مدريد');
      expect(result.intent, AssistantIntent.nextMatch);
      expect(
        result.alternatives.map((a) => a.intent),
        contains(AssistantIntent.channel),
      );
    });

    test('يصحح الأخطاء الشائعة: فلم/قنات/رشحلي', () {
      expect(engine.understand('رشحلي فلم').intent, AssistantIntent.recommend);
      expect(
          engine.understand('قنات بين سبورت').intent, AssistantIntent.channel);
      expect(engine.understand('اخبار الريال').intent, AssistantIntent.news);
    });

    test('ضمير بلا سياق يستحيل حسمه فيسأل سؤالاً عراقياً واحداً', () {
      final result = engine.understand('ترتيبه؟');
      expect(result.needsClarification, isTrue);
      expect(result.clarificationQuestion, contains('تقصد منو'));
    });

    test('الضمير نفسه يُحسم بسياق الفريق دون سؤال', () {
      final team = classifier.findTeam('ريال مدريد');
      final result = engine.understand('ترتيبه؟', contextTeam: team);
      expect(result.intent, AssistantIntent.statistics);
      expect(result.isFollowUp, isTrue);
      expect(result.needsClarification, isFalse);
      expect(result.confidence, greaterThanOrEqualTo(0.8));
    });

    test('جملة ناقصة وكلام مبعثر يسألان، والتحية والدردشة لا', () {
      expect(engine.understand('احكيلي عن').needsClarification, isTrue);
      final gibberish = engine.understand('ااااا؟؟؟');
      expect(gibberish.needsClarification, isTrue);
      expect(gibberish.intent, isNull);
      expect(gibberish.confidence, 0);

      final greeting = engine.understand('شلونك حبيبي');
      expect(greeting.intent, AssistantIntent.chat);
      expect(greeting.needsClarification, isFalse);

      final chat = engine.understand('شنو عاصمة العراق');
      expect(chat.intent, AssistantIntent.chat);
      expect(chat.needsClarification, isFalse);
    });

    test('التطبيع العراقي: چ/گ وأرقام مشرقية وحروف مكررة', () {
      expect(
        AssistantUnderstandingEngine.normalizeIraqi('چان يلعب گول ٣'),
        'جان يلعب كول 3',
      );
      expect(
        AssistantUnderstandingEngine.normalizeIraqi('رياااال مدريد'),
        'ريال مدريد',
      );
    });
  });
}
