import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:aram_tv/presentation/cinema/cinema_screen.dart';
import 'package:aram_tv/presentation/sports/sports_hub_screen.dart';

String _read(String path) => File(path).readAsStringSync();

/// AnimatedSize clipping makes coordinate taps unreliable under runAsync;
/// invoke the menu InkWell's own onTap instead.
Future<void> _tapMenu(WidgetTester tester, String label) async {
  final inkWell = tester.widget<InkWell>(
    find.ancestor(of: find.text(label), matching: find.byType(InkWell)).first,
  );
  inkWell.onTap!();
  await _settleReal(tester);
}

Future<void> _settleReal(WidgetTester tester) async {
  await Future<void>.delayed(const Duration(milliseconds: 60));
  await tester.pump(const Duration(milliseconds: 450));
}

/// The news screen loads Cairo via google_fonts, which rethrows when the
/// test HttpClient answers 400; that font error is unrelated to visibility.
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
    final dir = await Directory.systemTemp.createTemp('aram_tv_test_');
    Hive.init(dir.path);
    await Hive.openBox<dynamic>('app_settings');
  });

  setUp(() {
    CinemaScreen.phoneBottomBarVisible.value = true;
    SportsHubScreen.phoneBottomBarHidden.value = false;
    SportsHubScreen.sectionRequests.value = 0;
  });

  testWidgets(
    'cinema: bottom bar visible on entry, hides scrolling down, '
    'returns scrolling up',
    (tester) async {
      tester.view.physicalSize = const Size(400, 300);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Real zone: catalog connectors own network timeout timers.
      await tester.runAsync(() async {
        await tester.pumpWidget(
          const MaterialApp(home: CinemaScreen(isTv: false)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(CinemaScreen.phoneBottomBarVisible.value, isTrue);

        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, -320),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(CinemaScreen.phoneBottomBarVisible.value, isFalse);

        await tester.drag(
          find.byType(CustomScrollView),
          const Offset(0, 320),
        );
        await tester.pump(const Duration(milliseconds: 100));
        expect(CinemaScreen.phoneBottomBarVisible.value, isTrue);

        // Scroll-to-top request keeps/restores the bar.
        CinemaScreen.scrollToTopRequests.value++;
        await _settleReal(tester);
        expect(CinemaScreen.phoneBottomBarVisible.value, isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
    },
  );

  testWidgets(
    'sports: menus visible on entry, back hides then shows them, news '
    'hides the phone bottom bar and back restores it, schedule on top',
    (tester) async {
      tester.view.physicalSize = const Size(480, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Real zone: the news/match services own periodic timers.
      await tester.runAsync(() => _ignoreFontErrors(() async {
            await tester.pumpWidget(
              const MaterialApp(
                home: SportsHubScreen(isTv: false, isActive: true),
              ),
            );
            await _settleReal(tester);

            // Entry into sports starts with the three menus visible on top.
            expect(find.text('الأخبار'), findsOneWidget);
            expect(find.text('جدول المباريات'), findsOneWidget);
            expect(find.text('البث المباشر'), findsOneWidget);
            expect(SportsHubScreen.phoneBottomBarHidden.value, isFalse);

            // Phone back hides the three menus instead of exiting.
            await tester.binding.handlePopRoute();
            await _settleReal(tester);
            expect(find.text('الأخبار'), findsNothing);
            expect(find.text('جدول المباريات'), findsNothing);

            // Phone back again brings them back for choosing a section.
            await tester.binding.handlePopRoute();
            await _settleReal(tester);
            expect(find.text('الأخبار'), findsOneWidget);
            expect(find.text('جدول المباريات'), findsOneWidget);
            expect(find.text('البث المباشر'), findsOneWidget);

            // Entering news hides the menus and signals the bottom bar away.
            await _tapMenu(tester, 'الأخبار');
            expect(find.text('جدول المباريات'), findsNothing);
            expect(SportsHubScreen.phoneBottomBarHidden.value, isTrue);

            // Phone back restores the menus and the bottom bar.
            await tester.binding.handlePopRoute();
            await _settleReal(tester);
            expect(find.text('الأخبار'), findsOneWidget);
            expect(SportsHubScreen.phoneBottomBarHidden.value, isFalse);

            // Schedule: no sports header above it, its toolbar strip is on top
            // and the league selector is part of that fixed strip.
            await _tapMenu(tester, 'جدول المباريات');
            expect(find.text('رياضة'), findsNothing);
            expect(find.text('اختيار الدوري'), findsOneWidget);
            expect(find.byIcon(Icons.search_rounded), findsOneWidget);
            expect(find.byIcon(Icons.calendar_month_rounded), findsOneWidget);
            expect(find.text('اليوم'), findsOneWidget);
            expect(
              tester.getTopLeft(find.byIcon(Icons.search_rounded)).dy,
              lessThan(24),
            );
            expect(SportsHubScreen.phoneBottomBarHidden.value, isFalse);

            // Re-requesting the same section (assistant) re-enters it hidden.
            await tester.binding.handlePopRoute();
            await _settleReal(tester);
            expect(find.text('الأخبار'), findsOneWidget);
            SportsHubScreen.requestSection(1);
            await _settleReal(tester);
            expect(find.text('الأخبار'), findsNothing);

            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
          }));
    },
  );

  test('phone shell fades the bottom bar and keeps assistant hiding', () {
    final shell = _read('lib/presentation/phone/phone_shell.dart');
    expect(shell, contains('bottomNavigationBar: _index == 3'));
    expect(shell, contains('CinemaScreen.phoneBottomBarVisible'));
    expect(shell, contains('SportsHubScreen.phoneBottomBarHidden'));
    expect(shell, contains('AnimatedOpacity('));
    expect(shell, contains('opacity: hidden ? 0 : 1'));
    expect(shell, contains('IgnorePointer('));
    expect(shell, contains('ignoring: hidden'));
    // The fade applies on cinema, Shabakaty, and sports tabs; other tabs and
    // horizontal swipe navigation keep a usable bar.
    expect(shell, contains('_index == 1'));
    expect(shell, contains('_index == 0'));
    expect(shell, contains('_index == 2'));
    expect(shell, contains('ShabakatyScreen.phoneBottomBarVisible'));
    expect(shell, contains('onHorizontalDragEnd'));
  });

  test('sports hub back coordination does not trap other tabs', () {
    final hub = _read('lib/presentation/sports/sports_hub_screen.dart');
    // Menus start visible in sports; back hides them on entry, shows
    // them from inside a section, then passes through to exit/return
    // so the user is never trapped in a show/hide loop.
    expect(hub, contains('bool _menusVisible = true;'));
    expect(hub, contains('bool _backHidesMenus = true;'));
    expect(
        hub,
        contains(
            'canPop: !widget.isActive || (_menusVisible && !_backHidesMenus)'));
    expect(hub, contains('_section == 2 && !_menusVisible'));
    expect(hub, contains('compactSchedule'));
  });

  test('match guide strip is fixed above the standings list', () {
    final guide = _read('lib/presentation/matches/match_guide_screen.dart');
    final build = guide.substring(
      guide.indexOf('Widget build(BuildContext context)'),
      guide.indexOf('double get _horizontal'),
    );
    expect(build.indexOf('_toolbar()'),
        lessThan(build.indexOf('_statusSelector()')));
    expect(
      build.indexOf('_statusSelector()'),
      lessThan(build.indexOf('_feedSummary(matches.length)')),
    );
    expect(
      build.indexOf('_feedSummary(matches.length)'),
      lessThan(build.indexOf('_leagueSelectorButton()')),
    );
    expect(
      build.indexOf('_leagueSelectorButton()'),
      lessThan(build.indexOf('Expanded(')),
    );
    // The league selector no longer scrolls away inside the results list.
    final results = guide.substring(
      guide.indexOf('Widget _buildResults'),
      guide.indexOf('Widget _sectionTitle'),
    );
    expect(results, isNot(contains('_leagueSelectorButton()')));
  });

  test('tv rail stays reachable and section requests are re-enterable', () {
    final tv = _read('lib/presentation/tv/tv_shell.dart');
    expect(tv, contains('SportsHubScreen.requestSection(2)'));
    expect(tv, contains('if (_index != 3 && railVisible)'));
    final cinema = _read('lib/presentation/cinema/cinema_screen.dart');
    expect(cinema, contains('if (widget.isTv || !_scroll.hasClients) return;'));
  });
}
