import 'dart:io';

import 'package:aram_tv/presentation/phone/match_notifications_settings.dart';
import 'package:aram_tv/services/news/football_news_service.dart';
import 'package:aram_tv/services/sports/match_notifications_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// البندان 1-2: قوائم الإشعارات الضخمة في الإعدادات أصبحت قسماً
/// صغيراً «إشعارات الأخبار» يفتح صفحة مضغوطة ببحث واختيار مرتب
/// للأندية والبطولات وإشعارات المباريات والأخبار، والافتراضي
/// ريال مدريد وبرشلونة مع حذف/إضافة واحترام الاختيار الصريح
/// السابق المحفوظ (لا قلب تعطيل أو اختيار صريح).
void main() {
  const twoClubs = <String>{'real madrid', 'barcelona'};
  const legacyNine = <String>{
    'real madrid',
    'barcelona',
    'manchester city',
    'arsenal',
    'manchester united',
    'newcastle',
    'chelsea',
    'bayern',
    'paris saint',
  };
  const legacySevenLeagues = <String>{
    'laliga',
    'premierleague',
    'championsleague',
    'europaleague',
    'bundesliga',
    'ligue1',
    'roshnleague',
  };

  group('item 2: defaults are real madrid + barcelona for both', () {
    test('fresh defaults: both enabled, two clubs, two leagues', () {
      const match = MatchNotificationPrefs();
      expect(match.enabled, isTrue);
      expect(match.teamKeys, twoClubs);
      expect(match.leagueKeys, <String>{'laliga', 'championsleague'});

      const news = FootballNewsPrefs();
      expect(news.notificationsEnabled, isTrue);
      expect(news.clubKeys, twoClubs);

      // لا حفظ سابق إطلاقاً يعني الافتراضي نفسه.
      expect(MatchNotificationPrefs.fromJson(null).teamKeys, twoClubs);
      expect(MatchNotificationPrefs.fromJson(null).enabled, isTrue);
      expect(FootballNewsPrefs.fromJson(null).clubKeys, twoClubs);
      expect(FootballNewsPrefs.fromJson(null).notificationsEnabled, isTrue);
    });

    test('explicit saved match choice and disable are never flipped', () {
      // اختيار صريح بالصيغة الحالية يبقى حرفياً، مع التعطيل.
      const custom = MatchNotificationPrefs(
        enabled: false,
        leagueKeys: <String>{'premierleague'},
        teamKeys: <String>{'arsenal'},
      );
      final restored = MatchNotificationPrefs.fromJson(custom.toJson());
      expect(restored.enabled, isFalse);
      expect(restored.teamKeys, <String>{'arsenal'});
      expect(restored.leagueKeys, <String>{'premierleague'});

      // حذف كل الأندية والبطولات اختيار صريح محفوظ لا يعود افتراضياً.
      const none = MatchNotificationPrefs(
        leagueKeys: <String>{},
        teamKeys: <String>{},
      );
      final restoredNone = MatchNotificationPrefs.fromJson(none.toJson());
      expect(restoredNone.teamKeys, isEmpty);
      expect(restoredNone.leagueKeys, isEmpty);

      // إعادة اختيار التسعة القديمة صراحة بالصيغة الحالية تبقى.
      const nineAgain = MatchNotificationPrefs(teamKeys: legacyNine);
      expect(
        MatchNotificationPrefs.fromJson(nineAgain.toJson()).teamKeys,
        legacyNine,
      );

      // مجموعة مختلفة محفوظة بالصيغة السابقة تبقى كما هي مع التعطيل.
      final previousCustom = MatchNotificationPrefs.fromJson(
        <String, dynamic>{
          'enabled': false,
          'leagues': <String>['seriea'],
          'teams': <String>['inter', 'juventus'],
          'clubsVersion': 2,
        },
      );
      expect(previousCustom.enabled, isFalse);
      expect(previousCustom.teamKeys, <String>{'inter', 'juventus'});
      expect(previousCustom.leagueKeys, <String>{'seriea'});

      // فرق صريحة من صيغة أقدم تبقى، وبطولاتها المحفوظة تبقى.
      final legacyExplicit = MatchNotificationPrefs.fromJson(
        <String, dynamic>{
          'enabled': false,
          'leagues': <String>['premierleague'],
          'teams': <String>['liverpool'],
        },
      );
      expect(legacyExplicit.enabled, isFalse);
      expect(legacyExplicit.teamKeys, <String>{'liverpool'});
      expect(legacyExplicit.leagueKeys, <String>{'premierleague'});
    });

    test('untouched legacy default snapshot migrates to the two clubs', () {
      // لقطة الافتراضي القديم حرفياً (تسعة أندية وسبع بطولات) لم
      // تكن اختياراً صريحاً للأندية، فتصبح الافتراضي الجديد.
      final migrated = MatchNotificationPrefs.fromJson(<String, dynamic>{
        'enabled': true,
        'leagues': legacySevenLeagues.toList(),
        'teams': legacyNine.toList(),
        'clubsVersion': 2,
      });
      expect(migrated.teamKeys, twoClubs);
      expect(migrated.leagueKeys, <String>{'laliga', 'championsleague'});

      // التعطيل الصريح مع اللقطة نفسها يُحترم ولا يُقلب.
      final migratedDisabled = MatchNotificationPrefs.fromJson(
        <String, dynamic>{
          'enabled': false,
          'leagues': legacySevenLeagues.toList(),
          'teams': legacyNine.toList(),
          'clubsVersion': 2,
        },
      );
      expect(migratedDisabled.enabled, isFalse);
      expect(migratedDisabled.teamKeys, twoClubs);

      // بطولات مختلفة عن الافتراضي القديم اختيار صريح يبقى.
      final customLeagues = MatchNotificationPrefs.fromJson(
        <String, dynamic>{
          'enabled': true,
          'leagues': <String>['laliga', 'seriea'],
          'teams': legacyNine.toList(),
          'clubsVersion': 2,
        },
      );
      expect(customLeagues.teamKeys, twoClubs);
      expect(customLeagues.leagueKeys, <String>{'laliga', 'seriea'});
    });

    test('explicit saved news choice and disable are never flipped', () {
      const custom = FootballNewsPrefs(
        notificationsEnabled: false,
        clubKeys: <String>{'arsenal', 'liverpool'},
      );
      final restored = FootballNewsPrefs.fromJson(custom.toJson());
      expect(restored.notificationsEnabled, isFalse);
      expect(restored.clubKeys, <String>{'arsenal', 'liverpool'});

      // حذف كل الأندية اختيار صريح محفوظ.
      const none = FootballNewsPrefs(clubKeys: <String>{});
      expect(FootballNewsPrefs.fromJson(none.toJson()).clubKeys, isEmpty);

      // صيغة سابقة بمجموعة مختلفة وتعطيل صريح تبقى كما هي.
      final previous = FootballNewsPrefs.fromJson(<String, dynamic>{
        'enabled': false,
        'scope': 'clubs',
        'clubs': <String>['bayern'],
        'clubsVersion': 2,
      });
      expect(previous.notificationsEnabled, isFalse);
      expect(previous.clubKeys, <String>{'bayern'});

      // نطاق نادٍ واحد قديم يبقى ذلك النادي وحده.
      final onlyBarca = FootballNewsPrefs.fromJson(<String, dynamic>{
        'enabled': true,
        'scope': 'barca',
      });
      expect(onlyBarca.clubKeys, <String>{'barcelona'});
    });
  });

  group('item 1: organized search', () {
    test('search matches arabic variants, english and league name', () {
      final arsenal = notificationClubByKey('arsenal')!;
      expect(notificationClubMatchesSearch(arsenal, 'ارسنال'), isTrue);
      expect(notificationClubMatchesSearch(arsenal, 'أرسنال'), isTrue);
      expect(notificationClubMatchesSearch(arsenal, 'arsenal'), isTrue);
      expect(
        notificationClubMatchesSearch(
          arsenal,
          'الدوري الإنجليزي',
          leagueName: 'الدوري الإنجليزي',
        ),
        isTrue,
      );
      expect(notificationClubMatchesSearch(arsenal, 'برشلونة'), isFalse);

      final barcelona = notificationClubByKey('barcelona')!;
      expect(notificationClubMatchesSearch(barcelona, 'برشلونه'), isTrue);
      expect(notificationClubMatchesSearch(barcelona, ''), isTrue);

      expect(
        notificationLeagueMatchesSearch('دوري أبطال أوروبا', 'ابطال'),
        isTrue,
      );
      expect(
        notificationLeagueMatchesSearch('دوري أبطال أوروبا', 'إنجليزي'),
        isFalse,
      );
    });
  });

  test('news bell opens the same compact page, no separate huge list', () {
    final newsScreen = File('lib/presentation/news/football_news_screen.dart')
        .readAsStringSync();
    expect(newsScreen, contains('NotificationsSettingsScreen'));
    expect(newsScreen, isNot(contains('إضافة نادٍ آخر')));
  });

  group('item 1: compact settings section and page', () {
    Future<void> pumpTile(
      WidgetTester tester, {
      required List<MatchNotificationPrefs> savedMatch,
      required List<FootballNewsPrefs> savedNews,
      required List<bool> permissionRequests,
      MatchNotificationPrefs matchPrefs = const MatchNotificationPrefs(),
      FootballNewsPrefs newsPrefs = const FootballNewsPrefs(),
    }) async {
      tester.view.physicalSize = const Size(420, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: <Widget>[
                  NewsNotificationsSettingsTile(
                    initialMatchPrefs: matchPrefs,
                    initialNewsPrefs: newsPrefs,
                    onSaveMatchPrefs: (prefs) async => savedMatch.add(prefs),
                    onSaveNewsPrefs: (prefs) async => savedNews.add(prefs),
                    onRequestPermission: () async =>
                        permissionRequests.add(true),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'small section summarizes defaults and opens compact searchable page',
      (tester) async {
        final savedMatch = <MatchNotificationPrefs>[];
        final savedNews = <FootballNewsPrefs>[];
        final permissionRequests = <bool>[];
        await pumpTile(
          tester,
          savedMatch: savedMatch,
          savedNews: savedNews,
          permissionRequests: permissionRequests,
        );

        // قسم صغير واحد بملخص الافتراضي، بلا قوائم أندية ضخمة.
        expect(find.text('إشعارات الأخبار'), findsOneWidget);
        expect(
          find.text('المباريات: ريال مدريد، برشلونة'),
          findsOneWidget,
        );
        expect(find.text('الأخبار: ريال مدريد، برشلونة'), findsOneWidget);
        expect(find.text('أرسنال'), findsNothing);
        expect(find.text('مانشستر سيتي'), findsNothing);

        await tester.tap(
          find.byKey(
            const ValueKey<String>('news-notifications-settings-tile'),
          ),
        );
        await tester.pumpAndSettle();

        // الصفحة المضغوطة: بحث ومفتاحا مباريات/أخبار وتبويبان.
        expect(
          find.byKey(const ValueKey<String>('notifications-search-field')),
          findsOneWidget,
        );
        expect(find.text('إشعارات المباريات'), findsOneWidget);
        expect(find.text('إشعارات الأخبار'), findsWidgets);
        expect(find.text('الأندية'), findsOneWidget);
        expect(find.text('البطولات'), findsOneWidget);
        // أندية المستخدم أولاً، وبقية الأندية مطوية حسب الدوري.
        expect(find.text('أنديتك'), findsOneWidget);
        expect(find.text('ريال مدريد'), findsOneWidget);
        expect(find.text('برشلونة'), findsOneWidget);
        expect(find.text('أرسنال'), findsNothing);

        // البحث يجد نادياً غير مختار بصيغة بلا همزة.
        await tester.enterText(
          find.byKey(const ValueKey<String>('notifications-search-field')),
          'ارسنال',
        );
        await tester.pumpAndSettle();
        expect(find.text('أرسنال'), findsOneWidget);
        expect(find.text('ريال مدريد'), findsNothing);

        // إضافة أرسنال للأخبار ثم للمباريات (مع بطولته تلقائياً).
        await tester.tap(
          find.byKey(const ValueKey<String>('news-club-arsenal')),
        );
        await tester.pumpAndSettle();
        expect(savedNews.last.clubKeys, <String>{...twoClubs, 'arsenal'});

        await tester.tap(
          find.byKey(const ValueKey<String>('match-club-arsenal')),
        );
        await tester.pumpAndSettle();
        expect(savedMatch.last.teamKeys, <String>{...twoClubs, 'arsenal'});
        expect(
          savedMatch.last.leagueKeys,
          containsAll(<String>['laliga', 'championsleague', 'premierleague']),
        );

        // مسح البحث وحذف برشلونة من إشعارات المباريات فقط.
        await tester.enterText(
          find.byKey(const ValueKey<String>('notifications-search-field')),
          '',
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('match-club-barcelona')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('match-club-barcelona')),
        );
        await tester.pumpAndSettle();
        expect(savedMatch.last.teamKeys, <String>{'real madrid', 'arsenal'});
        // أخبار برشلونة تبقى كما هي؛ الحذف لغرض واحد فقط.
        expect(savedNews.last.clubKeys, contains('barcelona'));

        // تبويب البطولات: إلغاء الدوري الإسباني اختيار محفوظ.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('notifications-tab-1')),
          -200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('notifications-tab-1')),
        );
        await tester.pumpAndSettle();
        expect(find.text('بطولات إشعارات المباريات'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('match-league-laliga')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('match-league-laliga')),
        );
        await tester.pumpAndSettle();
        expect(savedMatch.last.leagueKeys, isNot(contains('laliga')));
        expect(savedMatch.last.leagueKeys, contains('premierleague'));

        // بحث البطولات يعمل أيضاً.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('notifications-search-field')),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.enterText(
          find.byKey(const ValueKey<String>('notifications-search-field')),
          'ابطال',
        );
        await tester.pumpAndSettle();
        expect(find.text('دوري أبطال أوروبا'), findsOneWidget);
        expect(find.text('الدوري الإنجليزي'), findsNothing);
      },
    );

    testWidgets(
      'explicit disable is shown as-is and club pills stay inert',
      (tester) async {
        final savedMatch = <MatchNotificationPrefs>[];
        final savedNews = <FootballNewsPrefs>[];
        final permissionRequests = <bool>[];
        await pumpTile(
          tester,
          savedMatch: savedMatch,
          savedNews: savedNews,
          permissionRequests: permissionRequests,
          matchPrefs: const MatchNotificationPrefs(
            enabled: false,
            teamKeys: <String>{'arsenal'},
            leagueKeys: <String>{'premierleague'},
          ),
          newsPrefs: const FootballNewsPrefs(
            notificationsEnabled: false,
            clubKeys: <String>{'arsenal'},
          ),
        );

        // الملخص يحترم التعطيل الصريح ولا يقلبه.
        expect(find.text('المباريات: متوقفة'), findsOneWidget);
        expect(find.text('الأخبار: متوقفة'), findsOneWidget);

        await tester.tap(
          find.byKey(
            const ValueKey<String>('news-notifications-settings-tile'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('أرسنال'), findsOneWidget);
        expect(find.text('ريال مدريد'), findsNothing);

        // أزرار الأندية خاملة ما دامت الإشعارات متوقفة.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('match-club-arsenal')),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('match-club-arsenal')),
        );
        await tester.pumpAndSettle();
        expect(savedMatch, isEmpty);
        expect(savedNews, isEmpty);

        // إعادة التفعيل تطلب إذن الإشعارات وتحفظ الاختيار نفسه.
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey<String>('news-notifications-switch')),
          -300,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.tap(
          find.byKey(const ValueKey<String>('news-notifications-switch')),
        );
        await tester.pumpAndSettle();
        expect(permissionRequests, hasLength(1));
        expect(savedNews.last.notificationsEnabled, isTrue);
        expect(savedNews.last.clubKeys, <String>{'arsenal'});
      },
    );
  });
}
