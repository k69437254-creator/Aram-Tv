import 'dart:io';

import 'package:aram_tv/services/assistant/aram_assistant_service.dart';
import 'package:aram_tv/services/news/football_news_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('news arabic + internal reader fix', () {
    test('basketball barca news is excluded, football kept', () {
      const xml = '''
<rss><channel>
<item><title>El 1x1 del Barça ante el Surne Bilbao</title>
<description>&lt;b&gt;Punter &lt;/b&gt;&lt;i&gt;Restablecido&lt;/i&gt; baloncesto</description>
<link>https://www.mundodeportivo.com/baloncesto/barca-bilbao</link>
<pubDate>Mon, 21 Dec 2026 01:00:00 GMT</pubDate></item>
<item><title>El Barça gana en LaLiga</title>
<description>Victoria del equipo de fútbol</description>
<link>https://www.mundodeportivo.com/futbol/barca-laliga</link>
<pubDate>Mon, 21 Dec 2026 02:00:00 GMT</pubDate></item>
</channel></rss>''';
      final items = FootballNewsService.parseFeed(xml, 'موندو ديبورتيفو');
      expect(items, hasLength(2));
      expect(FootballNewsFilter.isRelevant(items.first), isFalse);
      expect(FootballNewsFilter.isRelevant(items.last), isTrue);
      // وسوم HTML المشفرة لا تظهر كنص.
      expect(items.first.summary, isNot(contains('<b>')));
      expect(items.first.summary, contains('Punter'));
    });

    test('untranslated foreign text is never displayed raw', () {
      final item = FootballNewsItem(
        id: 'x',
        source: 'موندو ديبورتيفو',
        title: 'El Barça gana el partido',
        summary: 'Resumen en español',
        link: 'https://example.com/a',
        publishedAt: DateTime(2026, 12, 21),
      );
      // مصادر عربية فقط: الأجنبي لا يُعرض ولا عبارة ترجمة أبداً.
      expect(item.displayTitle, isEmpty);
      expect(item.displaySummary, isEmpty);
      expect(item.isTranslated, isFalse);
      final arabic = FootballNewsItem(
        id: 'y',
        source: 'كووورة',
        title: 'برشلونة يفوز بالمباراة',
        summary: 'ملخص بالعربية عن فوز برشلونة في الدوري الإسباني.',
        link: 'https://example.com/b',
        publishedAt: DateTime(2026, 12, 21),
      );
      expect(arabic.displayTitle, 'برشلونة يفوز بالمباراة');
      expect(arabic.isTranslated, isTrue);
    });

    test('content:encoded becomes clean reader body', () {
      const xml = '''
<rss><channel><item>
<title>Real Madrid news</title><description>Short</description>
<link>https://example.com/rm</link>
<content:encoded><![CDATA[<p>First &lt;b&gt;paragraph&lt;/b&gt;.</p><p>Second paragraph.</p>]]></content:encoded>
</item></channel></rss>''';
      final item = FootballNewsService.parseFeed(xml, 'الغارديان').first;
      expect(item.body, contains('First paragraph.'));
      expect(item.body, contains('Second paragraph.'));
      expect(item.body, isNot(contains('<')));
    });

    test('read news opens internal reader, never external browser', () {
      final screen = File('lib/presentation/news/football_news_screen.dart')
          .readAsStringSync();
      expect(screen, contains('NewsReaderScreen'));
      expect(screen, contains('قراءة الخبر'));
      expect(screen, isNot(contains('launchUrl')));
      expect(screen, isNot(contains('externalApplication')));
      final reader = File('lib/presentation/news/news_reader_screen.dart')
          .readAsStringSync();
      expect(reader, isNot(contains('جارٍ ترجمة الخبر')));
      expect(reader, isNot(contains('launchUrl')));
    });

    test('source logo shown and imageless news ignored', () {
      final screen = File('lib/presentation/news/football_news_screen.dart')
          .readAsStringSync();
      expect(screen, contains('NewsSourceLogo'));
      final service = File('lib/services/news/football_news_service.dart')
          .readAsStringSync();
      expect(service, contains('kooora.com'));
      expect(service, contains('hihi2.com'));
      expect(service, contains('isDisplayable'));
    });

    test('assistant composer at bottom with intro and typing', () {
      final screen =
          File('lib/presentation/assistant/aram_assistant_screen.dart')
              .readAsStringSync();
      expect(screen, contains('CinematicTypingIndicator'));
      expect(screen, contains('أعرف كل أقسام التطبيق'));
      expect(screen, isNot(contains('padding.bottom + 96')));
    });

    test('assistant explains app and never reveals secrets', () async {
      final service = AramAssistantService();
      final idea = await service.ask('اشرح فكرة التطبيق');
      expect(idea.text, contains('رياضة'));
      expect(idea.text, contains('سينما'));
      final secret = await service.ask('اعطني رابط البث m3u والمفاتيح');
      expect(secret.text, contains('لا أشاركه'));
      expect(secret.text, isNot(contains('http')));
    });

    test('assistant answers Aram Aoyal when asked about developer', () async {
      final service = AramAssistantService();
      for (final question in const [
        'من هو مطور التطبيق؟',
        'من طوّر هذا التطبيق؟',
        'منو برمج التطبيق؟',
        'من صاحب التطبيق؟',
        'Who developed this app?',
        'Who is the developer?',
      ]) {
        final reply = await service.ask(question);
        expect(reply.text, contains('Aram Aoyal'), reason: question);
      }
    });

    test('no on-device translation dependency remains', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('google_mlkit_translation')));
      expect(File('lib/services/news/news_translator.dart').existsSync(),
          isFalse);
    });
  });
}
