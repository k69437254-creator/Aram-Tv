import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

import 'package:aram_tv/presentation/cinema/cinema_screen.dart';
import 'package:aram_tv/presentation/phone/phone_shell.dart';
import 'package:aram_tv/presentation/sports/sports_hub_screen.dart';

String _read(String path) => File(path).readAsStringSync();

double _pixels(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .pixels;

/// The sports/news sections load Cairo via google_fonts, which rethrows
/// when the test HttpClient answers 400; unrelated to scrolling.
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
    final dir = await Directory.systemTemp.createTemp('aram_tv_cinema_scroll_');
    Hive.init(dir.path);
    if (!Hive.isBoxOpen('app_settings')) {
      await Hive.openBox<dynamic>('app_settings');
    }
  });

  setUp(() {
    CinemaScreen.phoneBottomBarVisible.value = true;
    SportsHubScreen.phoneBottomBarHidden.value = false;
  });

  test('cinema catalog has no scroll lock tied to the bottom bar', () {
    final cinema = _read('lib/presentation/cinema/cinema_screen.dart');
    // Root cause of the trapped browsing: the catalog physics switched
    // to a non-scrollable physics while the bottom bar was faded out.
    expect(cinema, isNot(contains('NeverScrollableScrollPhysics')));
    expect(cinema, isNot(contains('_scrollLocked')));
    expect(cinema, contains('AlwaysScrollableScrollPhysics'));
    // The bar still follows direction only.
    expect(cinema, contains('CinemaBottomBarVisibilityLogic'));
    expect(cinema, contains('phoneBottomBarVisible'));
  });

  test('shell tab swipe is disabled inside cinema only', () {
    final shell = _read('lib/presentation/phone/phone_shell.dart');
    final handler = shell.substring(
      shell.indexOf('void _onHorizontalDragEnd'),
      shell.indexOf('@override', shell.indexOf('void _onHorizontalDragEnd')),
    );
    // Both the regular cinema tab (1) and isolated Jadidi tab (5)
    // return before any tab switch is considered.
    expect(handler, contains('if (_index == 1 || _index == 5) return;'));
    expect(
      handler.indexOf('if (_index == 1 || _index == 5) return;'),
      lessThan(handler.indexOf('_selectTab(target)')),
    );
    // ...while the swipe itself still exists for the other tabs.
    expect(handler, contains('_selectTab(target)'));
  });

  testWidgets(
    'cinema: continuous browsing down past the fade, up, and down again '
    'never locks',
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
        final physics = tester
            .widget<CustomScrollView>(find.byType(CustomScrollView))
            .physics;
        expect(physics, isA<AlwaysScrollableScrollPhysics>());

        Future<double> drag(double dy) async {
          await tester.drag(
            find.byType(CustomScrollView),
            Offset(0, dy),
          );
          await tester.pump(const Duration(milliseconds: 120));
          return _pixels(tester);
        }

        // Down: bar fades out...
        var pixels = await drag(-90);
        expect(pixels, greaterThan(0));
        expect(CinemaScreen.phoneBottomBarVisible.value, isFalse);

        // ...and browsing further down keeps moving, bar stays faded.
        final deeper = await drag(-30);
        expect(deeper, greaterThan(pixels));
        expect(CinemaScreen.phoneBottomBarVisible.value, isFalse);
        pixels = deeper;

        // Up: moves back and the bar returns.
        final backUp = await drag(70);
        expect(backUp, lessThan(pixels));
        expect(CinemaScreen.phoneBottomBarVisible.value, isTrue);
        pixels = backUp;

        // Down again: fades again and still keeps scrolling past it.
        final downAgain = await drag(-80);
        expect(downAgain, greaterThan(pixels));
        expect(CinemaScreen.phoneBottomBarVisible.value, isFalse);
        // Still moves further down (bar state at the very end of the
        // short test catalog may legitimately restore at the edge).
        final evenDeeper = await drag(-15);
        expect(evenDeeper, greaterThan(downAgain));

        // All the way back up: bar returns, user never trapped.
        final top = await drag(240);
        expect(top, lessThan(evenDeeper));
        expect(CinemaScreen.phoneBottomBarVisible.value, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
    },
  );

  testWidgets(
    'phone shell: horizontal swipes inside cinema never switch tabs, '
    'swipe outside cinema still works',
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

            // Preserved behaviour outside cinema: a clear horizontal
            // swipe on the sports tab moves to the next tab (cinema).
            await tester.drag(
              find.byType(SportsHubScreen),
              const Offset(-220, 0),
            );
            await Future<void>.delayed(const Duration(milliseconds: 60));
            await tester.pump(const Duration(milliseconds: 300));
            expect(find.byType(CinemaScreen), findsOneWidget);

            // Inside cinema both horizontal directions stay in cinema:
            // they belong to the catalog rows, not tab navigation.
            await tester.drag(
              find.byType(CustomScrollView),
              const Offset(-240, 0),
            );
            await tester.pump(const Duration(milliseconds: 200));
            expect(find.byType(CinemaScreen), findsOneWidget);

            await tester.drag(
              find.byType(CustomScrollView),
              const Offset(240, 0),
            );
            await tester.pump(const Duration(milliseconds: 200));
            expect(find.byType(CinemaScreen), findsOneWidget);

            // And vertical browsing in the shell still fades/restores
            // the bar without locking.
            await tester.drag(
              find.byType(CustomScrollView),
              const Offset(0, -160),
            );
            await tester.pump(const Duration(milliseconds: 150));
            expect(CinemaScreen.phoneBottomBarVisible.value, isFalse);
            final hiddenPixels = _pixels(tester);
            await tester.drag(
              find.byType(CustomScrollView),
              const Offset(0, -60),
            );
            await tester.pump(const Duration(milliseconds: 150));
            expect(_pixels(tester), greaterThan(hiddenPixels));
            expect(CinemaScreen.phoneBottomBarVisible.value, isFalse);
            await tester.drag(
              find.byType(CustomScrollView),
              const Offset(0, 220),
            );
            await tester.pump(const Duration(milliseconds: 150));
            expect(CinemaScreen.phoneBottomBarVisible.value, isTrue);

            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pump();
          }));
    },
  );
}
