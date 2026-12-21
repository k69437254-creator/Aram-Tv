import 'dart:io';

import 'package:aram_tv/services/news/football_news_service.dart';
import 'package:aram_tv/services/news/news_arabic_text.dart';
import 'package:flutter_test/flutter_test.dart';

const _realParagraph1 =
    'Real Madrid beat Deportivo 3-0 on Sunday night as Kylian Mbappe scored '
    'twice in a commanding performance that delighted the home supporters '
    'and kept the pressure on Barcelona at the top of the league table.';
const _realParagraph2 =
    'The coach praised his players after the final whistle and said the '
    'team had controlled the match from the first minute, creating clear '
    'chances and defending with discipline whenever the visitors attacked.';

void main() {
  group('news article extraction batch (items 7-9)', () {
    test('script/nav/menus stripped, only real article paragraphs kept', () {
      const html = '''
<html><head><style>.menu { display: flex; margin: 0; }</style>
<script>window.dataLayer = []; function track(){ return document.querySelector('.x'); }</script>
</head><body>
<header><p>Subscribe now for unlimited access to every story today</p></header>
<nav><ul><li>Weather forecast</li><li>Lottery results</li><li>Real Madrid</li>
<li>Barcelona</li><li>Sign in</li></ul>
<p>Main menu subscriptions weather lottery teams and competitions list</p></nav>
<aside><p>Most read stories and related articles from across the site today</p></aside>
<main><article>
<p>$_realParagraph1</p>
<script>const config = { apiKey: "x" }; console.log(config);</script>
<p>$_realParagraph2</p>
<ul><li>Subscribe</li><li>Weather</li><li>Lottery</li></ul>
<form><p>Newsletter sign up form for daily football headlines and offers</p></form>
</article></main>
<footer><p>Privacy policy terms of use cookie settings all rights reserved</p></footer>
</body></html>''';
      final body = FootballNewsService.extractArticleBody(html);
      expect(body, contains('Real Madrid beat Deportivo 3-0'));
      expect(body, contains('controlled the match'));
      for (final polluted in const [
        'Subscribe',
        'Weather',
        'Lottery',
        'dataLayer',
        'function',
        'querySelector',
        'Privacy policy',
        'Newsletter',
        'Main menu',
        'Most read',
      ]) {
        expect(body, isNot(contains(polluted)), reason: polluted);
      }
    });

    test('JSON-LD articleBody wins over page paragraphs', () {
      const html = '''
<html><head>
<script type="application/ld+json">
{"@context":"https://schema.org","@type":"NewsArticle",
 "isAccessibleForFree":true,
 "articleBody":"$_realParagraph1\\n\\n$_realParagraph2"}
</script></head><body>
<nav><p>Subscribe weather lottery sign in menu for the whole website</p></nav>
<article><p>A completely different teaser paragraph that is long enough '
'to pass the paragraph filter but must not replace the structured body.</p></article>
</body></html>''';
      final body = FootballNewsService.extractArticleBody(html);
      expect(body, contains('Real Madrid beat Deportivo 3-0'));
      expect(body, isNot(contains('teaser paragraph')));
      expect(body, isNot(contains('Subscribe')));
    });

    test('paywalled JSON-LD is not extracted or bypassed', () {
      const html = '''
<html><head>
<script type="application/ld+json">
{"@type":"NewsArticle","isAccessibleForFree":false,
 "articleBody":"$_realParagraph1\\n\\n$_realParagraph2"}
</script></head><body><article><p>$_realParagraph1</p></article></body></html>''';
      expect(FootballNewsService.extractArticleBody(html), isEmpty);
    });

    test('polluted body is rejected, clean RSS snippet is the fallback', () {
      const polluted = 'function init(){ window.dataLayer.push({event:"x"}); '
          'return document.querySelectorAll(".menu"); } Subscribe | Weather | '
          'Lottery | Sign in | Real Madrid | Barcelona | Teams';
      expect(NewsArabicText.isCleanArticleText(polluted), isFalse);
      expect(FootballNewsService.cleanArticleBody(polluted), isEmpty);
      expect(
        FootballNewsService.cleanSnippet(
            'Real Madrid won 3-0 against Deportivo on Sunday.'),
        contains('3-0'),
      );

      final item = FootballNewsItem(
        id: 'x',
        source: 'الغارديان',
        title: 'Real Madrid win',
        summary: 'ملخص نظيف من الخلاصة عن فوز ريال مدريد.',
        link: 'https://example.com/a',
        publishedAt: DateTime(2026, 12, 21),
        body: polluted,
        translatedBody: 'function init() { return document.title; } اشترك',
      );
      // المتن الملوث لا يُعرض؛ القارئ يقع على مقتطف الخلاصة النظيف.
      expect(item.displayBody, isEmpty);
      expect(item.displayReaderBody, contains('ملخص نظيف'));
    });

    test('content:encoded script and menus removed before extraction', () {
      const xml = '''
<rss><channel><item>
<title>Real Madrid win in LaLiga</title>
<description>Real Madrid won the match on Sunday night.</description>
<link>https://example.com/rm</link>
<content:encoded><![CDATA[
<script>window.dataLayer=[]; function x(){ return 1; }</script>
<nav><p>Subscribe weather lottery sign in to the newspaper website</p></nav>
<p>$_realParagraph1</p>
<ul><li>Weather</li><li>Lottery</li><li>Teams</li></ul>
<p>$_realParagraph2</p>
]]></content:encoded>
</item></channel></rss>''';
      final item = FootballNewsService.parseFeed(xml, 'ماركا').first;
      expect(item.body, contains('Real Madrid beat Deportivo 3-0'));
      expect(item.body, isNot(contains('dataLayer')));
      expect(item.body, isNot(contains('Subscribe')));
      expect(item.body, isNot(contains('Lottery')));
    });

    test('fully polluted content:encoded yields empty body', () {
      const xml = '''
<rss><channel><item>
<title>Real Madrid win in LaLiga</title>
<description>Real Madrid won the match on Sunday night.</description>
<link>https://example.com/rm</link>
<content:encoded><![CDATA[<script>const a={x:1}; console.log(a);</script>
<p>Subscribe | Weather | Lottery | Sign in | Privacy policy</p>]]>
</item></channel></rss>''';
      final item = FootballNewsService.parseFeed(xml, 'ماركا').first;
      expect(item.body, isEmpty);
      expect(item.summary, contains('Real Madrid won'));
    });

    test('real snippet mentioning subscription once and trailing URL kept', () {
      const xml = '''
<rss><channel><item>
<title>Premier League television deal agreed</title>
<description>The Premier League agreed a new subscription television
deal worth billions over the next four seasons for clubs.
https://example.com/story</description>
<link>https://example.com/story</link>
</item></channel></rss>''';
      final item = FootballNewsService.parseFeed(xml, 'الغارديان').first;
      expect(item.summary, contains('subscription television'));
      expect(item.summary, isNot(contains('https://')));
    });

    test('old polluted translation cache key is ignored', () {
      expect(FootballNewsService.translationCacheKey,
          'football_news_translations_v3');
      final service = File('lib/services/news/football_news_service.dart')
          .readAsStringSync();
      expect(service, isNot(contains("'football_news_translations_v2'")));
      expect(service, contains('football_news_translations_v3'));
    });

    test(
        'translation gate rejects code, foreign bulk, changed score, '
        'feminine address to a male', () {
      expect(
        NewsArabicText.passesTranslationGate(
            'فاز ريال مدريد على ديبورتيفو 3-0 وسجل مبابي هدفين في المباراة.',
            source: 'Real Madrid beat Deportivo 3-0 as he scored twice.'),
        isTrue,
      );
      // نتيجة مغيّرة.
      expect(
        NewsArabicText.passesTranslationGate(
            'فاز ريال مدريد على ديبورتيفو 2-0 وسجل مبابي هدفين في المباراة.',
            source: 'Real Madrid beat Deportivo 3-0 as he scored twice.'),
        isFalse,
      );
      // كود متسرب.
      expect(
        NewsArabicText.passesTranslationGate(
            'فاز ريال مدريد function init() { return document.title; }'),
        isFalse,
      );
      // كلمات أجنبية كثيفة.
      expect(
        NewsArabicText.passesTranslationGate(
            'Real Madrid won the match against Deportivo on Sunday night.'),
        isFalse,
      );
      // مذكر لا يُخاطب بصيغة المؤنث.
      expect(
        NewsArabicText.passesTranslationGate(
            'قال المدرب للاعب: أنتِ قدمت مباراة كبيرة وسجلت هدفين اليوم.',
            source: 'The coach told him he had played a great match.'),
        isFalse,
      );
    });

    test(
        'gemini prompt demands journalistic arabic, numbers, gender; '
        'ml kit shares the gate', () {
      final service = File('lib/services/news/football_news_service.dart')
          .readAsStringSync();
      expect(service, contains('صياغة صحفية عربية دقيقة'));
      expect(service, contains('لا ترجمة حرفية مشوهة'));
      expect(service, contains('الأرقام والنتائج'));
      expect(service, contains('بصيغة المذكر'));
      expect(service, contains('cleanIfPasses'));
      final translator =
          File('lib/services/news/news_translator.dart').readAsStringSync();
      expect(translator, contains('isCleanArticleText'));
      expect(translator, contains('polluted source text'));
    });

    test(
        'preserved: football only, mandatory image, like, reader, '
        'merge, notifications', () {
      final service = File('lib/services/news/football_news_service.dart')
          .readAsStringSync();
      expect(service, contains('أخبار بلا صورة تُتجاهل'));
      expect(service, contains('toggleLike'));
      expect(service, contains('storyKey'));
      expect(service, contains('showNewsNotification'));
      expect(service, contains('isOtherSport'));
      final reader = File('lib/presentation/news/news_reader_screen.dart')
          .readAsStringSync();
      expect(reader, contains('NewsReaderScreen'));
      expect(reader, isNot(contains('launchUrl')));
    });
  });
}
