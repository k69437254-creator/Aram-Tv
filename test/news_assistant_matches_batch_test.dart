import 'dart:io';

import 'package:aram_tv/services/news/football_news_service.dart';
import 'package:aram_tv/services/news/news_arabic_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('batch: assistant nav, news arabic/like/images, matches table', () {
    test('bottom menus hidden inside assistant, back restores', () {
      final shell =
          File('lib/presentation/phone/phone_shell.dart').readAsStringSync();
      expect(shell, contains('_index == 3'));
      expect(shell, contains('bottomNavigationBar: _index == 3'));
      final tv = File('lib/presentation/tv/tv_shell.dart').readAsStringSync();
      expect(tv, contains('if (_index != 3 && railVisible)'));
    });

    test('team and person names arabic, stray latin removed', () {
      expect(
        NewsArabicText.clean(
            'el real madrid ينتهي 2026 الفوز في Deportivo kept to'),
        isNot(contains('real')),
      );
      expect(NewsArabicText.clean('MBappé مرتين'), contains('مبابي'));
      expect(NewsArabicText.clean('Thibaut Courtois من كل يوم'),
          contains('تيبو كورتوا'));
      expect(NewsArabicText.clean('الضغط على Allegri'), contains('أليغري'));
      expect(NewsArabicText.hasLatin(NewsArabicText.clean('Mourinho مدرب')),
          isFalse);
    });

    test('heart like replaces share in card and reader', () {
      final screen =
          File('lib/presentation/news/football_news_screen.dart')
              .readAsStringSync();
      final reader =
          File('lib/presentation/news/news_reader_screen.dart')
              .readAsStringSync();
      expect(screen, contains('NewsLikeButton'));
      expect(screen, contains('Icons.favorite_rounded'));
      expect(screen, isNot(contains('Share.share')));
      expect(reader, contains('NewsLikeButton'));
      expect(reader, isNot(contains('Share.share')));
      final service =
          File('lib/services/news/football_news_service.dart')
              .readAsStringSync();
      expect(service, contains('toggleLike'));
      expect(service, contains('football_news_liked_v1'));
    });

    test('image candidates: srcset, data-src, relative resolved', () {
      const xml = '''
<rss><channel><item>
<title>Real Madrid wins</title><description>Summary</description>
<link>https://example.com/news/rm</link>
<description><![CDATA[<img data-src="/img/a.jpg" srcset="/img/small.jpg 320w, /img/big.jpg 1280w">]]></description>
</item></channel></rss>''';
      final item = FootballNewsService.parseFeed(xml, 'ماركا').first;
      expect(item.imageUrls, contains('https://example.com/img/a.jpg'));
      expect(item.imageUrls, contains('https://example.com/img/big.jpg'));
      expect(item.imageUrl, startsWith('http'));
    });

    test('same story from two papers merges to one key', () {
      FootballNewsItem make(String source, String title) => FootballNewsItem(
            id: '$source|$title',
            source: source,
            title: title,
            summary: 'Real Madrid Deportivo 3-0',
            link: 'https://example.com/$source',
            publishedAt: DateTime(2026, 12, 21, 3),
          );
      final a = make('ماركا', 'Real Madrid beat Deportivo 3-0');
      final b = make('الغارديان', 'Mbappé scores twice as Real Madrid win 3-0');
      expect(FootballNewsService.storyKey(a),
          isNot(FootballNewsService.storyKey(b)));
      final c = make('سبورت', 'Deportivo 0-3 Real Madrid');
      expect(FootballNewsService.storyKey(a),
          FootballNewsService.storyKey(c));
    });

    test('sports subtitle follows section, news says قسم الأخبار', () {
      final hub = File('lib/presentation/sports/sports_hub_screen.dart')
          .readAsStringSync();
      expect(hub, contains("'قسم الأخبار'"));
      expect(hub, isNot(contains("subtitle: 'البث المباشر")));
    });

    test('match guide: header strip and goal diff removed, names uniform',
        () {
      final guide = File('lib/presentation/matches/match_guide_screen.dart')
          .readAsStringSync();
      expect(guide, isNot(contains('9 دوريات • ترتيب ومواعيد ونتائج')));
      expect(guide, isNot(contains("cell('+/-'")));
      expect(guide, isNot(contains('goalDifference')));
      expect(guide, contains('حجم موحّد لكل أسماء الفرق'));
      // وظيفة التحديث باقية في شريط الأدوات.
      expect(guide, contains('تحديث المباريات'));
    });
  });
}
