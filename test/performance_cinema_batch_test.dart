import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:aram_tv/core/utils/image_cache_sizing.dart';
import 'package:aram_tv/presentation/cinema/cinema_screen.dart';
import 'package:aram_tv/presentation/phone/phone_shell.dart';
import 'package:aram_tv/presentation/sports/sports_hub_screen.dart';

String _read(String path) => File(path).readAsStringSync();

double _pixels(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;

/// The news section loads Cairo via google_fonts, which rethrows when the
/// test HttpClient answers 400; that font error is unrelated here.
Future<void> _ignoreFontErrors(Future<void> Function() body) {
  final done = Completer<void>();
  runZonedGuarded(() async {
    try {
      await body();
      if (!done.isCompleted) done.complete();
    } catch (error, stack) {
      if (!done.isCompleted) done.completeError(error, stack);
    }
  }, (error, stack) {
    if (!error.toString().contains('Failed to load font') &&
        !done.isCompleted) {
      done.completeError(error, stack);
    }
  });
  return done.future;
}

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('aram_tv_perf_test_');
    Hive.init(dir.path);
    if (!Hive.isBoxOpen('app_settings')) {
      await Hive.openBox<dynamic>('app_settings');
    }
  });

  setUp(() {
    CinemaScreen.phoneBottomBarVisible.value = true;
    SportsHubScreen.phoneBottomBarHidden.value = false;
  });

  group('cinema bottom-bar logic (item 6: never trapped)', () {
    test('sustained scroll down hides, small reverse drag restores', () {
      final logic = CinemaBottomBarVisibilityLogic();
      expect(logic.onScrollOffset(40), isTrue);
      expect(logic.onScrollOffset(90), isFalse, reason: 'sustained down');
      // Only a few pixels back up: the bar returns without needing a
      // full dead-zone of reverse travel.
      expect(logic.onScrollOffset(82), isTrue);
    });

    test('reverse user scroll restores immediately, top restores', () {
      final logic = CinemaBottomBarVisibilityLogic();
      logic.onScrollOffset(200);
      expect(logic.visible, isFalse);
      logic.onReverseUserScroll();
      expect(logic.visible, isTrue);
      logic.onScrollOffset(400);
      expect(logic.visible, isFalse);
      expect(logic.onScrollOffset(10), isTrue);
    });

    test('jitter does not flicker the bar', () {
      final logic = CinemaBottomBarVisibilityLogic();
      for (final offset in <double>[100, 104, 100, 104, 100]) {
        logic.onScrollOffset(offset);
      }
      // Alternating small deltas never accumulate past the hide threshold
      // in one direction from a standing start at the top region.
      final fresh = CinemaBottomBarVisibilityLogic();
      expect(fresh.onScrollOffset(30), isTrue);
      expect(fresh.onScrollOffset(26), isTrue);
      expect(fresh.onScrollOffset(30), isTrue);
    });
  });

  group('image decode sizing', () {
    test('caps decode size by displayed size and pixel ratio', () {
      expect(imageCacheDimension(38, 3), 114);
      expect(imageCacheDimension(38, 1), 38);
      // Very dense screens do not defeat the saving.
      expect(imageCacheDimension(100, 4), 300);
      expect(imageCacheDimension(2000, 3), 1440);
      expect(imageCacheDimension(0, 3), 1);
    });

    test('every non-news Image.network site caps its decode width', () {
      const files = <String>[
        'lib/presentation/broadcast/oscar_tv_screen.dart',
        'lib/presentation/broadcast/syria_live_screen.dart',
        'lib/presentation/cinema/cinema_library_screens.dart',
        'lib/presentation/cinema/cinema_search_screen.dart',
        'lib/presentation/cinema/cinema_details_screen.dart',
        'lib/presentation/cinema/cinema_screen.dart',
        'lib/presentation/matches/live_hd_screen.dart',
        'lib/presentation/matches/majed_sport_screen.dart',
        'lib/presentation/matches/match_guide_screen.dart',
        'lib/presentation/phone/screens/phone_home_screen.dart',
        'lib/presentation/phone/screens/vip_screen.dart',
        'lib/presentation/widgets/common_widgets.dart',
      ];
      var sites = 0;
      var capped = 0;
      for (final file in files) {
        final source = _read(file);
        sites += 'Image.network('.allMatches(source).length;
        capped += 'cacheWidth:'.allMatches(source).length;
      }
      expect(sites, 15); // +هيكل تفاصيل فوري بغلاف مقيد العرض
      expect(capped, greaterThanOrEqualTo(sites));
    });
  });

  test('hidden sections do no periodic work; tabs build lazily', () {
    final phone = _read('lib/presentation/phone/phone_shell.dart');
    final tv = _read('lib/presentation/tv/tv_shell.dart');
    final hub = _read('lib/presentation/sports/sports_hub_screen.dart');
    for (final shell in <String>[phone, tv, hub]) {
      expect(shell, contains('TickerMode('));
      expect(shell, contains('SizedBox.shrink()'));
    }
    expect(phone, contains('_visitedTabs'));
    expect(tv, contains('_visitedTabs'));
    expect(hub, contains('_visitedSections'));
    // The shell swipe must not compete with vertical scroll drags.
    expect(phone, contains('Listener('));
    expect(phone, isNot(contains('onHorizontalDragStart:')));
    // Back first restores the faded cinema bar.
    expect(
      phone,
      contains('CinemaScreen.phoneBottomBarVisible.value = true;'),
    );
    // Announcements timer stops while its tab is hidden.
    final announcements =
        _read('lib/presentation/announcements/announcements_screen.dart');
    expect(announcements, contains('widget.isActive'));
    expect(announcements, contains('_expiryRefreshTimer?.cancel();'));
    // Download polls skip unchanged snapshots and covered/backgrounded
    // ticks instead of rebuilding every second.
    final library =
        _read('lib/presentation/cinema/cinema_library_screens.dart');
    expect(library, contains('_lastItemsSignature'));
    expect(library, contains('ModalRoute.of(context)?.isCurrent'));
    final details =
        _read('lib/presentation/cinema/cinema_details_screen.dart');
    expect(details, contains('_lastDownloadSignature'));
    // Match-guide silent refresh skips identical feeds.
    final guide = _read('lib/presentation/matches/match_guide_screen.dart');
    expect(guide, contains('_feedSignature'));
    // Stale catalog/search responses are discarded by generation.
    expect(_read('lib/presentation/cinema/cinema_screen.dart'),
        contains('_requestGeneration'));
    expect(_read('lib/presentation/cinema/cinema_search_screen.dart'),
        contains('_requestGeneration'));
    // Global decoded-image cache is bounded.
    expect(_read('lib/main.dart'), contains('maximumSizeBytes'));
  });

  testWidgets(
    'cinema: drag down fades bar, browsing keeps scrolling while '
    'hidden, reverse swipe restores bar',
    (tester) async {
      tester.view.physicalSize = const Size(400, 300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        await tester.pumpWidget(
          const MaterialApp(home: CinemaScreen(isTv: false)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(CinemaScreen.phoneBottomBarVisible.value, isTrue);

        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -90),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(CinemaScreen.phoneBottomBarVisible.value, isFalse);
        final hiddenPixels = _pixels(tester);
        expect(hiddenPixels, greaterThan(0));

        // Browsing rule: while the bar is faded out, vertical scrolling
        // stays fully free — a further downward drag keeps moving the
        // catalog and the bar simply stays faded.
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -60),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(_pixels(tester), greaterThan(hiddenPixels));
        expect(CinemaScreen.phoneBottomBarVisible.value, isFalse);

        // Reverse swipe: bar returns while scrolling back up.
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, 120),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(CinemaScreen.phoneBottomBarVisible.value, isTrue);
        final unlockedPixels = _pixels(tester);
        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, 120),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(_pixels(tester), lessThan(unlockedPixels));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
    },
  );

  testWidgets(
    'phone shell: cinema builds lazily, back restores faded bar first, '
    'second back returns home',
    (tester) async {
      tester.view.physicalSize = const Size(400, 360);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() => _ignoreFontErrors(() async {
            await tester.pumpWidget(
              const MaterialApp(home: PhoneShell()),
            );
            await Future<void>.delayed(const Duration(milliseconds: 60));
            await tester.pump(const Duration(milliseconds: 300));
            // Lazy tabs: cinema (and its catalog load) not built yet.
            expect(find.byType(CinemaScreen), findsNothing);

            await tester.tap(find.byIcon(Icons.weekend_rounded));
            await Future<void>.delayed(const Duration(milliseconds: 60));
            await tester.pump(const Duration(milliseconds: 300));
            expect(find.byType(CinemaScreen), findsOneWidget);
            expect(CinemaScreen.phoneBottomBarVisible.value, isTrue);

            await tester.drag(
              find.byType(CustomScrollView),
              const Offset(0, -300),
            );
            await tester.pump(const Duration(milliseconds: 150));
            expect(CinemaScreen.phoneBottomBarVisible.value, isFalse);

            // Back restores the bar and stays in cinema.
            await tester.binding.handlePopRoute();
            await tester.pump(const Duration(milliseconds: 150));
            expect(CinemaScreen.phoneBottomBarVisible.value, isTrue);
            expect(find.byType(CinemaScreen), findsOneWidget);

            // A further back returns to the home (sports) tab.
            await tester.binding.handlePopRoute();
            await Future<void>.delayed(const Duration(milliseconds: 60));
            await tester.pump(const Duration(milliseconds: 300));
            expect(find.byType(SportsHubScreen), findsOneWidget);

            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
          }));
    },
  );
}
