import 'dart:io';

import 'package:aram_tv/presentation/cinema/cinema_screen.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_loader.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

class _FakeConnector implements CinemaCatalogConnector {
  _FakeConnector(
    this.id,
    this.works, {
    this.delay = Duration.zero,
    this.onStart,
    this.onEnd,
  });

  @override
  final String id;
  final List<CinemaWork> works;
  final Duration delay;
  final void Function()? onStart;
  final void Function()? onEnd;
  int browseCalls = 0;

  @override
  String get name => id;

  @override
  bool supports(CinemaCategory category) => true;

  @override
  Future<List<CinemaWork>> browse(CinemaCategory category,
      {int page = 1}) async {
    browseCalls++;
    onStart?.call();
    try {
      if (delay > Duration.zero) await Future<void>.delayed(delay);
      return works
          .map((work) => CinemaWork(
                title: work.title,
                url: '${work.url}/$page',
                category: category,
                providerId: id,
                posterUrl: work.posterUrl,
              ))
          .toList(growable: false);
    } finally {
      onEnd?.call();
    }
  }

  @override
  Future<List<CinemaWork>> catalog(CinemaCategory category, {int page = 1}) =>
      browse(category, page: page);

  @override
  Future<List<CinemaWork>> search(String query, CinemaCategory category,
          {int page = 1}) async =>
      const <CinemaWork>[];

  @override
  Future<CinemaDetails> details(CinemaWork work) => throw UnimplementedError();

  @override
  Future<List<CinemaSeason>> seasons(CinemaWork work) async =>
      const <CinemaSeason>[];

  @override
  Future<List<CinemaEpisode>> episodes(CinemaWork work,
          {int? seasonNumber}) async =>
      const <CinemaEpisode>[];

  @override
  Future<List<CinemaStreamSource>> resolve(String mediaPageUrl) async =>
      const <CinemaStreamSource>[];
}

CinemaWork _work(String title, String provider) => CinemaWork(
      title: title,
      url: 'https://example.com/$provider/$title',
      category: CinemaCategory.movie,
      providerId: provider,
    );

void main() {
  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('aram_tv_cinema_loader_');
    Hive.init(dir.path);
    if (!Hive.isBoxOpen('app_settings')) {
      await Hive.openBox<dynamic>('app_settings');
    }
  });

  group('CinemaCatalogLoader', () {
    test('fast connector results progress before the slowest finishes',
        () async {
      final fast = _FakeConnector(
        'fast',
        <CinemaWork>[_work('Fast Film', 'fast')],
        delay: const Duration(milliseconds: 30),
      );
      final slow = _FakeConnector(
        'slow',
        <CinemaWork>[_work('Slow Film', 'slow')],
        delay: const Duration(milliseconds: 500),
      );
      final loader = CinemaCatalogLoader(
        connectorsFor: (_) => <CinemaCatalogConnector>[fast, slow],
      );
      final progress = <CinemaCatalogProgress>[];
      final watch = Stopwatch()..start();
      final future = loader.load(
        CinemaCategory.movie,
        onProgress: progress.add,
      );
      await Future<void>.delayed(const Duration(milliseconds: 120));
      // قبل إصلاح التدريجي كانت الشاشة تنتظر 500ms كاملة.
      expect(progress.any((p) => p.works.isNotEmpty && !p.isComplete), isTrue);
      expect(
        progress.expand((p) => p.works).map((w) => w.title),
        contains('Fast Film'),
      );
      final works = await future;
      watch.stop();
      expect(works.map((w) => w.title),
          containsAll(<String>['Fast Film', 'Slow Film']));
      expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(480));
    });

    test('category cache returns instantly without refetch', () async {
      final connector = _FakeConnector(
        'only',
        <CinemaWork>[_work('Cached Film', 'only')],
        delay: const Duration(milliseconds: 200),
      );
      final loader = CinemaCatalogLoader(
        connectorsFor: (_) => <CinemaCatalogConnector>[connector],
      );
      final first = await loader.load(CinemaCategory.series);
      expect(first.single.title, 'Cached Film');
      expect(connector.browseCalls, 1);

      final watch = Stopwatch()..start();
      CinemaCatalogProgress? cachedProgress;
      final second = await loader.load(
        CinemaCategory.series,
        onProgress: (p) => cachedProgress = p,
      );
      watch.stop();
      expect(second.single.title, 'Cached Film');
      expect(connector.browseCalls, 1);
      expect(cachedProgress?.fromCache, isTrue);
      expect(cachedProgress?.isComplete, isTrue);
      expect(watch.elapsedMilliseconds, lessThan(50));
    });

    test('concurrency is bounded and concurrent loads are deduped', () async {
      var running = 0;
      var peak = 0;
      final connectors = <_FakeConnector>[
        for (var i = 0; i < 12; i++)
          _FakeConnector(
            'c$i',
            <CinemaWork>[_work('Film $i', 'c$i')],
            delay: const Duration(milliseconds: 60),
            onStart: () {
              running++;
              if (running > peak) peak = running;
            },
            onEnd: () => running--,
          ),
      ];
      final loader = CinemaCatalogLoader(
        connectorsFor: (_) => connectors,
        maxConcurrent: 4,
      );
      final both = await Future.wait(<Future<List<CinemaWork>>>[
        loader.load(CinemaCategory.anime),
        loader.load(CinemaCategory.anime),
      ]);
      expect(both[0].length, 12);
      expect(both[1].length, 12);
      expect(peak, lessThanOrEqualTo(4));
      expect(
        connectors.fold<int>(0, (sum, c) => sum + c.browseCalls),
        12,
      );
    });

    test('dead connector times out and does not hold the category', () async {
      final dead = _FakeConnector(
        'dead',
        <CinemaWork>[_work('Never', 'dead')],
        delay: const Duration(seconds: 5),
      );
      final alive = _FakeConnector(
        'alive',
        <CinemaWork>[_work('Alive Film', 'alive')],
        delay: const Duration(milliseconds: 20),
      );
      final loader = CinemaCatalogLoader(
        connectorsFor: (_) => <CinemaCatalogConnector>[dead, alive],
        connectorTimeout: const Duration(milliseconds: 150),
      );
      final watch = Stopwatch()..start();
      final works = await loader.load(CinemaCategory.cartoon);
      watch.stop();
      expect(works.map((w) => w.title), <String>['Alive Film']);
      expect(watch.elapsedMilliseconds, lessThan(600));
    });
  });

  testWidgets('cinema shows fast works, then category switch uses cache',
      (tester) async {
    final movieFast = _FakeConnector(
      'movie-fast',
      <CinemaWork>[_work('Fast Movie', 'movie-fast')],
      delay: const Duration(milliseconds: 30),
    );
    final movieSlow = _FakeConnector(
      'movie-slow',
      <CinemaWork>[_work('Slow Movie', 'movie-slow')],
      delay: const Duration(milliseconds: 600),
    );
    final series = _FakeConnector(
      'series',
      <CinemaWork>[_work('Fast Series', 'series')],
      delay: const Duration(milliseconds: 30),
    );
    final loader = CinemaCatalogLoader(
      connectorsFor: (category) => switch (category) {
        CinemaCategory.movie => <CinemaCatalogConnector>[
            movieFast,
            movieSlow,
          ],
        CinemaCategory.series => <CinemaCatalogConnector>[series],
        _ => const <CinemaCatalogConnector>[],
      },
    );

    await tester.pumpWidget(MaterialApp(
      home: CinemaScreen(isTv: false, catalogLoader: loader),
    ));
    await tester.pump(const Duration(milliseconds: 80));
    // عمل سريع ظاهر رغم أن موصّلاً آخر لم ينته بعد: لا «0 عمل».
    expect(find.text('Fast Movie'), findsWidgets);
    expect(find.text('0 عمل'), findsNothing);

    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump();
    // الجلب المسبق ملأ المسلسلات؛ التبديل إليها من الكاش.
    final seriesCallsBefore = series.browseCalls;
    await tester.tap(find.text('المسلسلات').first);
    await tester.pump();
    expect(find.text('Fast Series'), findsWidgets);
    expect(series.browseCalls, seriesCallsBefore);

    // العودة للأفلام من الكاش أيضاً بلا إعادة جلب.
    final movieCallsBefore = movieFast.browseCalls + movieSlow.browseCalls;
    await tester.tap(find.text('الأفلام').first);
    await tester.pump();
    expect(find.text('Fast Movie'), findsWidgets);
    expect(movieFast.browseCalls + movieSlow.browseCalls, movieCallsBefore);
  });
}
