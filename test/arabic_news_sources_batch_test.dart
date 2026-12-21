import 'dart:io';

import 'package:aram_tv/services/news/football_news_service.dart';
import 'package:aram_tv/services/news/news_arabic_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// بند الأخبار العربية: مصادر عربية مثبتة فقط، خبر عربي جاهز بلا
/// ترجمة، صورة إلزامية، اسم وشعار معاً، قلب إعجاب، قارئ داخلي.
void main() {
  const arabicFeed = '''
<rss version="2.0"><channel>
<item>
<title>ريال مدريد يحسم صفقة جديدة قبل انطلاق الدوري الإسباني</title>
<description><![CDATA[هاي كورة : أكد المدرب أن ريال مدريد جاهز تماماً لمباراة الدوري الإسباني المقبلة بعد الفوز الكبير الذي حققه الفريق في الجولة الماضية.]]></description>
<link>https://hihi2.com/2026/12/21/p1.html</link>
<guid>https://hihi2.com/?p=1</guid>
<pubDate>Mon, 21 Dec 2026 04:00:00 +0000</pubDate>
<content:encoded><![CDATA[<p><img src="https://sc1.hihi2.com/wp-content/uploads/2026/12/real.jpg" /></p><p>الموجز:</p><p>حسم ريال مدريد صفقة جديدة لتدعيم صفوفه قبل انطلاق منافسات الدوري الإسباني، في خطوة أكدها النادي رسمياً صباح اليوم أمام وسائل الإعلام.</p><p>التفاصيل:</p><p>وينتظر أن يلتحق اللاعب الجديد بتدريبات الفريق الملكي خلال الأيام المقبلة استعداداً للمواجهة القادمة في الليغا أمام منافس قوي على ملعب سانتياغو برنابيو.</p>]]></content:encoded>
</item>
<item>
<title>برشلونة يستعد لمواجهة قوية في دوري أبطال أوروبا</title>
<description><![CDATA[يستعد برشلونة لمواجهة قوية في دوري أبطال أوروبا هذا الأسبوع وسط غيابات مؤثرة في صفوف الفريق الكتالوني قبل المباراة المرتقبة.]]></description>
<link>https://www.kooora.com/news/barca</link>
<guid>kooora-2</guid>
<pubDate>Mon, 21 Dec 2026 03:00:00 +0000</pubDate>
</item>
<item>
<title>Real Madrid win again in La Liga</title>
<description>Another victory for the team in the Spanish league tonight.</description>
<link>https://example.com/real</link>
<guid>foreign-3</guid>
<pubDate>Mon, 21 Dec 2026 02:00:00 +0000</pubDate>
</item>
<item>
<title>برشلونة يخسر في كرة السلة أمام ريال مدريد</title>
<description><![CDATA[خسر فريق برشلونة لكرة السلة أمام ريال مدريد في مباراة قوية ضمن منافسات الدوري الإسباني لكرة السلة مساء أمس الأحد.]]></description>
<link>https://hihi2.com/basket</link>
<guid>basket-4</guid>
<pubDate>Mon, 21 Dec 2026 01:00:00 +0000</pubDate>
</item>
<item>
<title>جدول الترتيب والقنوات الناقلة لمباريات ريال مدريد</title>
<description><![CDATA[تعرف على جدول ترتيب الدوري الإسباني والقنوات الناقلة لمباريات ريال مدريد وبرشلونة في الجولة المقبلة من الليغا.]]></description>
<link>https://www.kooora.com/table</link>
<guid>table-5</guid>
<pubDate>Mon, 21 Dec 2026 00:30:00 +0000</pubDate>
</item>
</channel></rss>''';

  group('arabic news sources batch', () {
    test('sources are verified Arabic only with name and logo domain', () {
      expect(FootballNewsService.sources.length, greaterThanOrEqualTo(2));
      final names = FootballNewsService.sources.map((s) => s.name).toSet();
      expect(names, containsAll(<String>['كووورة', 'هاي كورة']));
      for (final source in FootballNewsService.sources) {
        expect(source.feedUrl, startsWith('https://'));
        expect(source.domain, isNotEmpty);
        expect(FootballNewsService.logoDomainFor(source.name), source.domain);
      }
      expect(FootballNewsService.logoDomainFor('كووورة'), 'kooora.com');
      expect(FootballNewsService.logoDomainFor('هاي كورة'), 'hihi2.com');
      final joined = FootballNewsService.sources
          .map((s) => '${s.name} ${s.feedUrl} ${s.domain}')
          .join(' ')
          .toLowerCase();
      for (final foreign in const <String>[
        'marca',
        'mundodeportivo',
        'sport.es',
        'skysports',
        'theguardian',
        'bbci',
        'espn',
      ]) {
        expect(joined, isNot(contains(foreign)), reason: foreign);
      }
    });

    test('arabic feed item is ready instantly with image and summary', () {
      final items = FootballNewsService.parseFeed(arabicFeed, 'هاي كورة');
      final real = items.first;
      expect(real.displayTitle, contains('ريال مدريد'));
      expect(real.displayTitle, isNot(contains('جارٍ ترجمة')));
      expect(real.displaySummary, contains('ريال مدريد'));
      expect(real.displaySummary, isNot(startsWith('هاي كورة')));
      expect(real.imageUrl, startsWith('https://sc1.hihi2.com/'));
      expect(real.isRealMadrid, isTrue);
      expect(real.isArabicReady, isTrue);
      expect(real.isTranslated, isTrue); // توافق المساعد: عربي جاهز
      expect(FootballNewsFilter.isDisplayable(real), isTrue);
      // متن القارئ نظيف محدود بلا عناوين أقسام ولا كود.
      expect(real.displayReaderBody, contains('حسم ريال مدريد'));
      expect(real.displayReaderBody, isNot(contains('الموجز')));
      expect(real.displayReaderBody.length, lessThanOrEqualTo(3200));
    });

    test('image is mandatory and foreign/other-sport/non-news rejected', () {
      final items = FootballNewsService.parseFeed(arabicFeed, 'هاي كورة');
      final barcaNoImage = items[1];
      expect(barcaNoImage.isBarcelona, isTrue);
      expect(FootballNewsFilter.isRelevant(barcaNoImage), isTrue);
      expect(FootballNewsFilter.isDisplayable(barcaNoImage), isFalse);

      final foreign = items[2];
      expect(foreign.displayTitle, isEmpty);
      expect(foreign.isArabicReady, isFalse);
      expect(FootballNewsFilter.isDisplayable(foreign), isFalse);

      final basketball = items[3];
      expect(FootballNewsFilter.isOtherSport(basketball), isTrue);
      expect(FootballNewsFilter.isRelevant(basketball), isFalse);

      final table = items[4];
      expect(FootballNewsFilter.isRelevant(table), isFalse);
      expect(FootballNewsFilter.isDisplayable(table), isFalse);
    });

    test('code or site chrome body never passes cleanliness gate', () {
      const polluted = 'function load(){ document.querySelector(".menu"); } '
          'اشترك الآن تسجيل الدخول الأكثر قراءة سياسة الخصوصية';
      expect(NewsArabicText.isCleanArticleText(polluted), isFalse);
      expect(FootballNewsService.cleanArticleBody(polluted), isEmpty);
      expect(NewsArabicText.passesArabicGate(polluted), isFalse);
      expect(
        NewsArabicText.passesArabicGate(
            'فاز ريال مدريد بالمباراة الكبيرة في الدوري الإسباني مساء أمس.'),
        isTrue,
      );
      expect(NewsArabicText.isArabic('خبر عربي عن برشلونة'), isTrue);
      expect(NewsArabicText.isArabic('Barcelona win the match'), isFalse);
    });

    test('notification prefs scopes still work', () {
      final items = FootballNewsService.parseFeed(arabicFeed, 'هاي كورة');
      final real = items.first;
      final barca = items[1].copyWith(
        imageUrl: 'https://www.kooora.com/barca.jpg',
        imageUrls: const <String>['https://www.kooora.com/barca.jpg'],
      );
      // إشعارات الأخبار مفعّلة افتراضياً عن ريال مدريد وبرشلونة.
      expect(const FootballNewsPrefs().accepts(real), isTrue);
      expect(
        const FootballNewsPrefs(notificationsEnabled: true, scope: 'real')
            .accepts(real),
        isTrue,
      );
      expect(
        const FootballNewsPrefs(notificationsEnabled: true, scope: 'real')
            .accepts(barca),
        isFalse,
      );
      expect(
        const FootballNewsPrefs(notificationsEnabled: true, scope: 'barca')
            .accepts(barca),
        isTrue,
      );
      expect(
        const FootballNewsPrefs(notificationsEnabled: true, scope: 'all')
            .accepts(barca),
        isTrue,
      );
    });

    test('arabic cache roundtrip keeps only displayable arabic items', () {
      final real = FootballNewsService.parseFeed(arabicFeed, 'هاي كورة').first;
      final entry = FootballNewsService.encodeCacheEntry(real);
      final restored = FootballNewsService.decodeCacheEntry(entry);
      expect(restored, isNotNull);
      expect(restored!.displayTitle, real.displayTitle);
      expect(restored.source, 'هاي كورة');
      expect((entry['body'] as String).length, lessThanOrEqualTo(1600));

      final foreignEntry = Map<String, dynamic>.from(entry)
        ..['source'] = 'صحيفة أجنبية';
      expect(FootballNewsService.decodeCacheEntry(foreignEntry), isNull);
      final noImageEntry = Map<String, dynamic>.from(entry)
        ..['imageUrl'] = null
        ..['imageUrls'] = <String>[];
      expect(FootballNewsService.decodeCacheEntry(noImageEntry), isNull);
      expect(FootballNewsService.decodeCacheEntry('junk'), isNull);
    });

    test('news path has no translation dependency or foreign sources', () {
      final files = <String>[
        'lib/services/news/football_news_service.dart',
        'lib/services/news/news_arabic_text.dart',
        'lib/presentation/news/football_news_screen.dart',
        'lib/presentation/news/news_reader_screen.dart',
      ];
      final joined = files.map((f) => File(f).readAsStringSync()).join('\n');
      for (final banned in const <String>[
        'GeminiKeyPool',
        'google_mlkit_translation',
        'NewsTranslator',
        'جارٍ ترجمة الخبر',
        'translateBody',
        'translatedTitle',
        'marca.com',
        'mundodeportivo.com',
        'sport.es',
        'skysports.com',
        'theguardian.com',
        'bbc.com',
        'espn.com',
        'Icons.share',
      ]) {
        expect(joined, isNot(contains(banned)), reason: banned);
      }
      expect(
          File('lib/services/news/news_translator.dart').existsSync(), isFalse);
      // قلب الإعجاب والقارئ الداخلي وشعار+اسم المصدر معاً.
      expect(joined, contains('Icons.favorite_rounded'));
      expect(joined, contains('NewsSourceLogo(source: item.source)'));
      expect(joined, contains('logoDomainFor'));
      expect(joined, contains('loadReaderBody'));
      expect(joined, contains('arabicCacheKey'));
    });
  });
}
