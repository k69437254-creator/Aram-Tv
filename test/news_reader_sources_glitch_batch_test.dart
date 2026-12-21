import 'dart:io';

import 'package:aram_tv/presentation/news/news_reader_screen.dart';
import 'package:aram_tv/services/news/football_news_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// بندا الأخبار 1 و4: قارئ داخلي فخم، إصلاح غليتش التمرير/التكرار/
/// الفراغ، وعشرة مصادر عربية مثبتة حياً في 2026-12-21.
void main() {
  FootballNewsItem make(
    String source,
    String title, {
    String id = '',
    String link = '',
    String summary =
        'ملخص عربي واضح عن مباراة كبيرة في الدوري الإسباني هذا الأسبوع.',
    String body = '',
    DateTime? at,
  }) =>
      FootballNewsItem(
        id: id.isEmpty ? '$source|$title' : id,
        source: source,
        title: title,
        summary: summary,
        link: link.isEmpty ? 'https://example.com/${title.hashCode}' : link,
        publishedAt: at ?? DateTime(2026, 12, 21, 8),
        imageUrl: 'https://example.com/img.jpg',
        imageUrls: const <String>['https://example.com/img.jpg'],
        body: body,
      );

  group('ten verified arabic sources', () {
    test('exactly ten unique arabic sources with logo domains', () {
      expect(FootballNewsService.sources, hasLength(10));
      final names = FootballNewsService.sources.map((s) => s.name).toList();
      expect(names.toSet(), hasLength(10));
      expect(
        names,
        containsAll(<String>[
          'كووورة',
          'هاي كورة',
          'سكاي نيوز عربية',
          'الجزيرة',
          'وين وين',
          'الرياضية',
          'المنتخب',
          'CNN بالعربية',
          'الشروق',
          'الشروق أونلاين',
        ]),
      );
      for (final source in FootballNewsService.sources) {
        expect(source.feedUrl, startsWith('https://'), reason: source.name);
        expect(source.domain, contains('.'), reason: source.name);
        expect(FootballNewsService.logoDomainFor(source.name), source.domain);
      }
    });

    test('arriyadiyah main_image and created_date parse', () {
      const xml = '''
<rss><channel><item>
<title><![CDATA[الريال يعود بنقاط ديبورتيفو لاكورونيا في الدوري الإسباني]]></title>
<main_image>https://arriyadiyah.com//media/thumb/real.png</main_image>
<created_date>2026-12-21 01:25:28</created_date>
<link>https://arriyadiyah.com/907591</link>
<description><![CDATA[<p>عاد ريال مدريد بنقاط مباراته أمام ديبورتيفو لاكورونيا في الدوري الإسباني بعد فوز مهم خارج ملعبه مساء الأحد.</p>]]></description>
</item></channel></rss>''';
      final item = FootballNewsService.parseFeed(xml, 'الرياضية').single;
      expect(item.imageUrl, 'https://arriyadiyah.com//media/thumb/real.png');
      expect(item.publishedAt, DateTime(2026, 12, 21, 1, 25, 28));
      expect(FootballNewsFilter.isDisplayable(item), isTrue);
    });

    test('arabic written date and source tail parse', () {
      const xml = '''
<rss><channel><item>
<title><![CDATA[ريال مدريد يستعد لمواجهة قوية في دوري أبطال أوروبا]]></title>
<link>https://www.youm7.com/story/1</link>
<description><![CDATA[يستعد ريال مدريد لمواجهة قوية في دوري أبطال أوروبا هذا الأسبوع وسط ترقب جماهيري كبير للمباراة المرتقبة.. المصدر:اليوم السابع]]></description>
<pubDate>الإثنين، 21 ديسمبر 2026 07:30 م</pubDate>
<enclosure url="https://img.youm7.com/large/real.jpg" type="image/jpeg"/>
</item></channel></rss>''';
      final item = FootballNewsService.parseFeed(xml, 'اليوم السابع').single;
      expect(item.publishedAt, DateTime(2026, 12, 21, 19, 30));
      expect(item.displaySummary, isNot(contains('المصدر')));
      expect(item.imageUrl, contains('img.youm7.com'));
    });

    test('generic logo og:image rejected for real article image', () {
      const html = '''
<meta property="og:image" content="https://www.shorouknews.com/app_themes/images/logo-share.jpg">
<img src='/App_Themes/Images/mobile/logo.jpg'>
<img src='https://www.shorouknews.com/uploadedimages/Sections/Sports/original/bellingham-real-2026.jpg'>''';
      expect(
        FootballNewsService.articleImageFromHtml(
            html, 'https://www.shorouknews.com/news/view.aspx?id=1'),
        'https://www.shorouknews.com/uploadedimages/Sections/Sports/original/bellingham-real-2026.jpg',
      );
      const realOg =
          '<meta property="og:image" content="https://cdn.example.com/uploads/real.jpg">';
      expect(
        FootballNewsService.articleImageFromHtml(
            realOg, 'https://example.com/a'),
        'https://cdn.example.com/uploads/real.jpg',
      );
    });

    test('short arabic substrings do not create false relevance', () {
      final palace = make(
          'سكاي نيوز عربية', 'بريطانيا تحقق في تسريب يستهدف الملك',
          summary:
              'تصعيد للخلاف بين الحكومة والقصر الملكي بشأن خطط إصلاح المجلس وإلغائه في بريطانيا.');
      expect(FootballNewsFilter.isRelevant(palace), isFalse);
      final church = make('الجزيرة', 'كاردينال من غزة يدعو إلى السلام',
          summary:
              'دعا الكاردينال إلى المصالحة والسلام مؤكداً استمرار الكنيسة في تقديم الدعم والأمل للسكان.');
      expect(FootballNewsFilter.isRelevant(church), isFalse);
    });
  });

  group('duplicate stories merge, different stories stay', () {
    test('same story from two papers merges to one richer item', () {
      final a = make(
          'هاي كورة', 'ريال مدريد يفوز على ديبورتيفو لاكورونيا في الليغا',
          link: 'https://hihi2.com/1?utm_source=feed');
      final b = make('الشروق',
          'ريال مدريد يفوز على ديبورتيفو لاكورونيا ويواصل مطاردة برشلونة',
          link: 'https://www.shorouknews.com/news/2',
          body: 'متن أغنى عن فوز ريال مدريد على ديبورتيفو لاكورونيا في '
              'الدوري الإسباني ومواصلته مطاردة برشلونة على صدارة الترتيب '
              'بعد مباراة قوية حسمها الفريق الملكي في الشوط الثاني.');
      final merged =
          FootballNewsService.mergeDuplicateStories(<FootballNewsItem>[a, b]);
      expect(merged, hasLength(1));
      expect(merged.single.displayBody, contains('متن أغنى'));
    });

    test('different real madrid stories same day are not swallowed', () {
      final a = make('هاي كورة', 'فينيسيوس يخذل مورينيو في تدريبات ريال مدريد');
      final b =
          make('كووورة', 'مبابي يحقق إنجازاً نادراً مع ريال مدريد في الليغا');
      final c =
          make('CNN بالعربية', 'إصابة جديدة تقلق ريال مدريد قبل مباراة الكأس');
      final merged = FootballNewsService.mergeDuplicateStories(
          <FootballNewsItem>[a, b, c]);
      expect(merged, hasLength(3));
    });

    test('same link with tracking params is one story', () {
      final a = make(
          'الجزيرة', 'أرسنال يفوز على مانشستر يونايتد في الدوري الإنجليزي',
          link: 'https://www.aljazeera.net/sport/1?traffic_source=rss');
      final b = make('الجزيرة', 'عنوان مختلف تماماً عن مباراة أخرى في إنجلترا',
          link: 'https://www.aljazeera.net/sport/1?utm_medium=feed');
      expect(FootballNewsService.canonicalLink(a.link),
          FootballNewsService.canonicalLink(b.link));
      expect(
          FootballNewsService.mergeDuplicateStories(<FootballNewsItem>[a, b]),
          hasLength(1));
    });
  });

  group('reader paragraphs', () {
    test('original paragraph breaks are preserved', () {
      final paragraphs = newsReaderParagraphs(
          'فقرة أولى عن ريال مدريد وفوزه الكبير في المباراة.\n\nفقرة ثانية عن برشلونة واستعداده للمواجهة المقبلة في الليغا.');
      expect(paragraphs, hasLength(2));
      expect(paragraphs.first, contains('فقرة أولى'));
    });

    test('long single block is grouped into readable paragraphs', () {
      // جمل متمايزة: المكررة حرفياً تُدمج الآن كفقرات متتالية مكررة.
      final block = List<String>.generate(
        12,
        (i) => 'واصل ريال مدريد ضغطه الهجومي في الدقيقة ${i + 1} من '
            'الشوط الثاني على مرمى المنافس في المباراة الكبيرة. ',
      ).join();
      final paragraphs = newsReaderParagraphs(block);
      expect(paragraphs.length, greaterThan(1));
      expect(paragraphs.every((p) => p.trim().isNotEmpty), isTrue);
    });

    testWidgets('reader shows source, time, title, body and heart',
        (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final body = List<String>.generate(
        4,
        (i) => 'فقرة رقم ${i + 1} عن فوز ريال مدريد الكبير في الدوري '
            'الإسباني ومواصلته مطاردة برشلونة على صدارة الترتيب العام '
            'بعد أداء قوي من لاعبي الفريق الملكي في المباراة.',
      ).join('\n\n');
      final item = make(
        'هاي كورة',
        'ريال مدريد يفوز ويواصل مطاردة برشلونة في الدوري الإسباني',
        body: body,
      );
      await tester.pumpWidget(
        MaterialApp(home: NewsReaderScreen(item: item)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('هاي كورة'), findsWidgets);
      expect(find.textContaining('21 ديسمبر 2026'), findsOneWidget);
      expect(find.textContaining('ريال مدريد يفوز'), findsOneWidget);
      // لا قلب في أعلى القارئ؛ القلب أسفل القارئ فقط.
      expect(find.byIcon(Icons.favorite_border_rounded), findsNothing);
      await tester.scrollUntilVisible(
        find.textContaining('فقرة رقم 1'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('فقرة رقم 1'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('المصدر: هاي كورة'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('المصدر: هاي كورة'), findsOneWidget);
      expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
    });
  });

  group('scroll glitch contracts', () {
    test('list uses stable keys, no per-card entrance animation', () {
      final screen = File('lib/presentation/news/football_news_screen.dart')
          .readAsStringSync();
      expect(screen, contains('ValueKey<String>(item.uniqueKey)'));
      expect(screen, contains('RepaintBoundary'));
      expect(screen, contains('cacheExtent: 720'));
      expect(screen, contains('أخبار جديدة'));
      expect(screen, contains('_pendingItems'));
      expect(screen, isNot(contains('TweenAnimationBuilder')));
      // ارتفاع الصورة محجوز دائماً؛ لا انهيار بطاقة عند فشل الصورة.
      expect(screen, contains('AspectRatio'));
      expect(screen, isNot(contains('SizedBox.shrink')));
      expect(screen, contains('didUpdateWidget'));
    });

    test('service coalesces refresh, isolates parsing, skips no-change', () {
      final service = File('lib/services/news/football_news_service.dart')
          .readAsStringSync();
      expect(service, contains('_refreshInFlight'));
      expect(service, contains('compute(_processFeedPayloads, feeds)'));
      expect(service, contains('mergeDuplicateStories'));
      expect(service, contains('listSignature'));
      expect(service, contains('_enrichFailedAt'));
      // إشعارات الأخبار القائمة باقية كما هي.
      expect(service, contains('showNewsNotification'));
      expect(service, contains('Timer.periodic(const Duration(minutes: 1)'));
    });

    test('reader is luxurious internal reader with heart, no browser', () {
      final reader = File('lib/presentation/news/news_reader_screen.dart')
          .readAsStringSync();
      expect(reader, contains('NewsSourceLogo(source: _item.source'));
      expect(reader, contains('newsAbsoluteTime'));
      expect(reader, contains('newsReaderParagraphs'));
      expect(reader, contains('LinearProgressIndicator'));
      expect(reader, contains('NewsLikeButton(item: _item)'));
      expect(reader, isNot(contains('launchUrl')));
      expect(reader, isNot(contains('WebView')));
    });
  });
}
