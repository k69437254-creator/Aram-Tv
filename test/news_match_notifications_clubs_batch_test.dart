import 'dart:io';

import 'package:aram_tv/presentation/news/news_reader_screen.dart';
import 'package:aram_tv/services/news/football_news_service.dart';
import 'package:aram_tv/services/sports/match_notifications_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// بنود 1 و6 و7 و9: قارئ بلا مصدر مكرر وبلا قلب علوي وبلا تكرار
/// ملخص، وإشعارات أخبار «خبر: …» بلا مصدر. الافتراضي الحالي
/// للمباريات والأخبار معاً ريال مدريد وبرشلونة فقط (حُدّث بعد
/// أن كان افتراضي المباريات تسعة أندية).
void main() {
  FootballNewsItem news(
    String title, {
    String source = 'المنتخب',
    String summary = 'ملخص عربي واضح عن مباراة كبيرة في الدوري هذا الأسبوع.',
    DateTime? at,
  }) =>
      FootballNewsItem(
        id: '$source|$title',
        source: source,
        title: title,
        summary: summary,
        link: 'https://example.com/${title.hashCode}',
        publishedAt: at ?? DateTime(2026, 12, 21, 9),
        imageUrl: 'https://example.com/img.jpg',
        imageUrls: const <String>['https://example.com/img.jpg'],
      );

  MatchSnapshot match(String league, String home, String away) => MatchSnapshot(
        id: '$league-$home-$away',
        leagueKey: league,
        homeTeam: home,
        awayTeam: away,
        kickoffUtc: DateTime.utc(2026, 12, 21, 20),
        state: 'pre',
      );

  group('item 6: match notifications default real madrid + barcelona', () {
    test('default clubs are exactly real madrid and barcelona', () {
      expect(const MatchNotificationPrefs().teamKeys, <String>{
        'real madrid',
        'barcelona',
      });
      expect(
        selectedNotificationClubs(defaultMatchNotificationClubKeys)
            .map((c) => c.arabicName),
        <String>['ريال مدريد', 'برشلونة'],
      );
      // بطولتا الناديين الافتراضيتان فقط، لا قائمة بطولات عشوائية.
      expect(const MatchNotificationPrefs().leagueKeys, <String>{
        'laliga',
        'championsleague',
      });
    });

    test('default clubs notify, former default clubs no longer do', () {
      const prefs = MatchNotificationPrefs();
      expect(prefs.accepts(match('laliga', 'Real Madrid', 'Sevilla')), isTrue);
      expect(prefs.accepts(match('laliga', 'Valencia', 'Barcelona')), isTrue);
      expect(
          prefs.accepts(match('championsleague', 'Liverpool', 'Real Madrid')),
          isTrue);
      expect(
          prefs.accepts(match('championsleague', 'Barcelona', 'Inter Milan')),
          isTrue);
      // أندية الافتراضي القديم التسعة لا تُشعَر ما لم يضفها المستخدم.
      expect(
          prefs.accepts(match('premierleague', 'Manchester City', 'Everton')),
          isFalse);
      expect(
          prefs.accepts(match('premierleague', 'Arsenal', 'Fulham')), isFalse);
      expect(prefs.accepts(match('bundesliga', 'Bayern Munich', 'Mainz')),
          isFalse);
      expect(prefs.accepts(match('ligue1', 'Paris Saint-Germain', 'Marseille')),
          isFalse);
    });

    test('match with neither side selected never notifies', () {
      const prefs = MatchNotificationPrefs();
      expect(prefs.accepts(match('laliga', 'Sevilla', 'Valencia')), isFalse);
      expect(prefs.accepts(match('premierleague', 'Liverpool', 'Tottenham')),
          isFalse);
      expect(
          prefs.accepts(match('seriea', 'Inter Milan', 'Juventus')), isFalse);
    });

    test('added club notifies, removed club stops, empty means none', () {
      // إضافة نادٍ من الإعدادات تفعّل بطولته معه كما في الواجهة.
      final added = const MatchNotificationPrefs().copyWith(
        teamKeys: <String>{
          ...defaultMatchNotificationClubKeys,
          'liverpool',
        },
        leagueKeys: <String>{
          ...defaultMatchNotificationLeagueKeys,
          'premierleague',
        },
      );
      expect(added.accepts(match('premierleague', 'Liverpool', 'Everton')),
          isTrue);

      final removed = const MatchNotificationPrefs().copyWith(
        teamKeys: <String>{
          ...defaultMatchNotificationClubKeys,
        }..remove('barcelona'),
      );
      expect(removed.accepts(match('laliga', 'Barcelona', 'Sevilla')), isFalse);
      expect(
          removed.accepts(match('laliga', 'Real Madrid', 'Sevilla')), isTrue);

      const none = MatchNotificationPrefs(teamKeys: <String>{});
      expect(none.accepts(match('laliga', 'Barcelona', 'Sevilla')), isFalse);
      // حذف الكل اختيار محفوظ لا يعود افتراضياً عند إعادة القراءة.
      expect(MatchNotificationPrefs.fromJson(none.toJson()).teamKeys, isEmpty);
    });

    test('legacy prefs migrate: empty meant all, now the two defaults', () {
      final migrated = MatchNotificationPrefs.fromJson(<String, dynamic>{
        'enabled': true,
        'leagues': <String>['laliga', 'premierleague'],
        'teams': <String>[],
      });
      expect(migrated.teamKeys, defaultMatchNotificationClubKeys);
      // بطولات صريحة محفوظة تبقى كما هي ولا تُزاد عليها بطولات.
      expect(migrated.leagueKeys, <String>{'laliga', 'premierleague'});
      expect(
          migrated.accepts(match('laliga', 'Real Madrid', 'Sevilla')), isTrue);
      expect(migrated.accepts(match('bundesliga', 'Bayern Munich', 'Mainz')),
          isFalse);
      expect(migrated.accepts(match('laliga', 'Sevilla', 'Valencia')), isFalse);

      final explicit = MatchNotificationPrefs.fromJson(<String, dynamic>{
        'enabled': true,
        'leagues': <String>['premierleague'],
        'teams': <String>['liverpool'],
      });
      expect(explicit.teamKeys, <String>{'liverpool'});
      expect(explicit.accepts(match('premierleague', 'Liverpool', 'Arsenal')),
          isTrue);
    });

    test('settings has one small notifications section, no huge lists', () {
      final settings =
          File('lib/presentation/phone/match_notifications_settings.dart')
              .readAsStringSync();
      expect(settings.toUpperCase(), isNot(contains('ESPN')));
      expect(settings, contains('NewsNotificationsSettingsTile'));
      expect(settings, contains('NotificationsSettingsScreen'));
      expect(settings, contains('إشعارات الأخبار'));
      final phoneSettings =
          File('lib/presentation/phone/screens/phone_settings_screen.dart')
              .readAsStringSync();
      // قسم صغير واحد يفتح الصفحة المضغوطة، لا بطاقتا قوائم ضخمة.
      expect(phoneSettings, contains('NewsNotificationsSettingsTile'));
      expect(phoneSettings, isNot(contains('MatchNotificationsSettingsCard')));
      expect(phoneSettings, isNot(contains('NewsNotificationsSettingsCard')));
    });
  });

  group('item 7: news notifications', () {
    test('enabled by default for barcelona and real madrid only', () {
      const prefs = FootballNewsPrefs();
      expect(prefs.notificationsEnabled, isTrue);
      expect(prefs.clubKeys, <String>{'real madrid', 'barcelona'});
      expect(prefs.accepts(news('ريال مدريد يفوز في الدوري الإسباني')), isTrue);
      expect(
          prefs.accepts(news('برشلونة يستعد لمواجهة قوية في الليغا')), isTrue);
      expect(prefs.accepts(news('أرسنال يفوز في الدوري الإنجليزي')), isFalse);
      expect(prefs.accepts(news('ليفربول يتعاقد مع لاعب جديد هذا الصيف')),
          isFalse);
    });

    test('user adds another club and can remove a default', () {
      final added = const FootballNewsPrefs().copyWith(
        clubKeys: <String>{'real madrid', 'barcelona', 'arsenal'},
      );
      expect(added.accepts(news('أرسنال يفوز في الدوري الإنجليزي')), isTrue);
      expect(added.accepts(news('تشيلسي يفوز في الدوري الإنجليزي')), isFalse);

      final removed =
          const FootballNewsPrefs().copyWith(clubKeys: <String>{'real madrid'});
      expect(removed.accepts(news('برشلونة يستعد لمواجهة قوية في الليغا')),
          isFalse);
      expect(
          removed.accepts(news('ريال مدريد يفوز في الدوري الإسباني')), isTrue);
    });

    test('notification is خبر: headline only, never the source', () {
      final item = news('برشلونة يحسم صفقة جديدة قبل إغلاق السوق');
      final text = formatNewsNotification(item);
      expect(text.title, 'خبر: برشلونة يحسم صفقة جديدة قبل إغلاق السوق');
      expect(text.title, isNot(contains('المنتخب')));
      expect(text.body, isNot(contains('المنتخب')));
      final service = File('lib/services/news/football_news_service.dart')
          .readAsStringSync();
      expect(service, isNot(contains('أخبار كرة القدم\'')));
    });

    test('selection caps, dedupes titles and skips old news', () {
      final now = DateTime(2026, 12, 21, 10);
      final fresh = <FootballNewsItem>[
        news('ريال مدريد يفوز في مباراة الدوري', at: now),
        // نفس العنوان من مصدر آخر: لا إشعار ثانٍ.
        news('ريال مدريد يفوز في مباراة الدوري', source: 'كووورة', at: now),
        news('برشلونة يتعادل في مباراة الليغا', at: now),
        news('ريال مدريد يعلن إصابة لاعبه الأساسي', at: now),
        news('برشلونة يضم لاعباً شاباً من لاماسيا', at: now),
        news('أرسنال يفوز في الدوري الإنجليزي', at: now),
        news('ريال مدريد خبر قديم ظهر متأخراً',
            at: now.subtract(const Duration(hours: 9))),
      ];
      final selected =
          selectNewsNotifications(fresh, const FootballNewsPrefs(), now: now);
      expect(selected, hasLength(3));
      expect(selected.map((e) => e.displayTitle).toSet(), hasLength(3));
      expect(
        selected.any((e) => e.displayTitle.contains('أرسنال')),
        isFalse,
      );
    });

    test('legacy prefs migrate to the two default clubs', () {
      final migrated = FootballNewsPrefs.fromJson(<String, dynamic>{
        'enabled': true,
        'scope': 'all',
      });
      expect(migrated.notificationsEnabled, isTrue);
      expect(migrated.clubKeys, <String>{'real madrid', 'barcelona'});
      expect(
          migrated.accepts(news('أرسنال يفوز في الدوري الإنجليزي')), isFalse);

      final onlyReal = FootballNewsPrefs.fromJson(<String, dynamic>{
        'enabled': true,
        'scope': 'real',
      });
      expect(onlyReal.clubKeys, <String>{'real madrid'});

      // تعطيل صريح محفوظ يُحترم، وغياب أي حفظ يعني التفعيل الافتراضي.
      expect(
        FootballNewsPrefs.fromJson(<String, dynamic>{
          'enabled': false,
          'scope': 'all',
        }).notificationsEnabled,
        isFalse,
      );
      expect(FootballNewsPrefs.fromJson(null).notificationsEnabled, isTrue);

      const custom = FootballNewsPrefs(clubKeys: <String>{'arsenal'});
      expect(FootballNewsPrefs.fromJson(custom.toJson()).clubKeys,
          <String>{'arsenal'});
    });
  });

  group('items 1 and 9: reader paragraphs', () {
    const summary = 'حقق ريال مدريد فوزاً كبيراً على منافسه في الدوري الإسباني '
        'وواصل مطاردة برشلونة على صدارة الترتيب العام هذا الموسم.';
    const rest =
        'وسجل أهداف الفريق الملكي في الشوط الثاني بعد ضغط هجومي متواصل '
        'على مرمى المنافس طوال دقائق المباراة الأخيرة الحاسمة.';

    test('source line and source prefix are not repeated in the body', () {
      expect(
        newsReaderParagraphs('هاي كورة\n\n$summary\n\n$rest',
            source: 'هاي كورة'),
        <String>[summary, rest],
      );
      expect(
        newsReaderParagraphs('هاي كورة - $summary\n\n$rest',
            source: 'هاي كورة'),
        <String>[summary, rest],
      );
    });

    test('summary duplicated as first paragraph is removed from body', () {
      expect(
        newsReaderParagraphs('$summary\n\n$rest', summary: summary),
        <String>[rest],
      );
      // تشابه عالٍ مع اختلاف علامات وصور حروف: يزال أيضاً.
      final variant = summary.replaceAll('ة', 'ه').replaceAll('.', '!');
      expect(
        newsReaderParagraphs('$variant\n\n$rest', summary: summary),
        <String>[rest],
      );
    });

    test('summary prefix keeps the real remainder of the paragraph', () {
      final paragraphs = newsReaderParagraphs(
          '$summary $rest\n\nفقرة أخيرة مختلفة تماماً '
          'عن تصريحات المدرب بعد نهاية المباراة في المؤتمر الصحفي.',
          summary: summary);
      expect(paragraphs.first, rest);
      expect(paragraphs, hasLength(2));
    });

    test('consecutive duplicate paragraphs merge, distinct stay', () {
      expect(
        newsReaderParagraphs('$summary\n\n$summary\n\n$rest'),
        <String>[summary, rest],
      );
      expect(
          newsReaderParagraphs('$summary\n\n$rest'), <String>[summary, rest]);
    });

    testWidgets('reader: source once at top, no top heart, lead once',
        (tester) async {
      GoogleFonts.config.allowRuntimeFetching = false;
      final item = FootballNewsItem(
        id: 'reader-1',
        source: 'هاي كورة',
        title: 'ريال مدريد يفوز ويواصل مطاردة برشلونة في الدوري الإسباني',
        summary: summary,
        link: 'https://example.com/reader-1',
        publishedAt: DateTime(2026, 12, 21, 8),
        imageUrl: 'https://example.com/img.jpg',
        imageUrls: const <String>['https://example.com/img.jpg'],
        body: 'هاي كورة\n\n$summary\n\n$rest',
      );
      await tester.pumpWidget(
        MaterialApp(home: NewsReaderScreen(item: item)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      // المصدر في الترويسة مرة واحدة، لا مكرراً فوق الفقرات.
      expect(find.text('هاي كورة'), findsOneWidget);
      // الملخص في قالبه الأول مرة واحدة، لا مكرراً كفقرة أولى.
      await tester.scrollUntilVisible(
        find.text(summary),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(summary), findsOneWidget);
      await tester.scrollUntilVisible(
        find.textContaining('وسجل أهداف الفريق الملكي'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.textContaining('وسجل أهداف الفريق الملكي'), findsOneWidget);
      // القلب يبقى أسفل القارئ.
      await tester.scrollUntilVisible(
        find.textContaining('المصدر: هاي كورة'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
    });

    test('reader source has exactly one heart, in the footer', () {
      final reader = File('lib/presentation/news/news_reader_screen.dart')
          .readAsStringSync();
      expect('NewsLikeButton(item: _item)'.allMatches(reader), hasLength(1));
      final topBar = reader.substring(
        reader.indexOf('Widget _topBar()'),
        reader.indexOf('Widget _byline()'),
      );
      expect(topBar, isNot(contains('NewsLikeButton')));
      expect(topBar, contains('_item.source'));
      final byline = reader.substring(
        reader.indexOf('Widget _byline()'),
        reader.indexOf('Widget _ornament()'),
      );
      expect(byline, isNot(contains('_item.source')));
    });
  });
}
