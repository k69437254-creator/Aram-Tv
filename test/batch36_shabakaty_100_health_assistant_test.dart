import 'dart:io';

import 'package:aram_tv/services/assistant/assistant_cinema_finder.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:flutter_test/flutter_test.dart';

CinemaWork work(
  String title, {
  String providerId = 'akwam',
  CinemaCategory category = CinemaCategory.movie,
  double? rating,
}) =>
    CinemaWork(
      title: title,
      url: 'https://example.com/$providerId/${title.hashCode}',
      category: category,
      providerId: providerId,
      rating: rating,
    );

void main() {
  group('Shabakaty 100% first in every section, health cannot bury it', () {
    setUp(CinemaHealthRegistry.resetForTest);
    tearDown(CinemaHealthRegistry.resetForTest);

    test('films/series/anime: all Shabakaty before proven-healthy others', () {
      // Akwam proven healthy; Shabakaty repeatedly "failed" (old
      // 6s loader timeout) — it must still lead every section.
      CinemaHealthRegistry.recordProvider('akwam', success: true);
      CinemaHealthRegistry.recordProvider('akwam', success: true);
      CinemaHealthRegistry.recordProvider('akwam', success: true);
      for (var i = 0; i < 4; i++) {
        CinemaHealthRegistry.recordProvider(shabakatyProviderId,
            success: false);
      }
      for (final category in CinemaCategory.values) {
        final works = <CinemaWork>[
          for (var i = 0; i < 5; i++) work('Other $i', category: category),
          for (var i = 0; i < 5; i++)
            work('Shab $i',
                providerId: shabakatyProviderId, category: category),
        ];
        final ordered = orderCinemaWorks(works, category: category);
        expect(ordered.take(5).every(isShabakatyWork), isTrue,
            reason: 'category $category');
        expect(ordered.skip(5).any(isShabakatyWork), isFalse,
            reason: 'category $category');
      }
    });

    test('broken Shabakaty work sinks only inside the Shabakaty block', () {
      final broken = work('Broken Shab', providerId: shabakatyProviderId);
      final goodShab = work('Good Shab', providerId: shabakatyProviderId);
      final other = work('Other');
      CinemaHealthRegistry.recordWork(broken, success: false);
      final ordered = orderCinemaWorks([broken, other, goodShab],
          category: CinemaCategory.movie);
      expect(
          ordered.map((w) => w.title), ['Good Shab', 'Broken Shab', 'Other']);
    });

    test('anime slayer still last behind Shabakaty and others', () {
      final ordered = orderCinemaWorks(
        <CinemaWork>[
          work('Slayer',
              providerId: 'animeslayer', category: CinemaCategory.anime),
          work('Other', category: CinemaCategory.anime),
          work('Shab',
              providerId: shabakatyProviderId, category: CinemaCategory.anime),
        ],
        category: CinemaCategory.anime,
      );
      expect(ordered.map((w) => w.title), ['Shab', 'Other', 'Slayer']);
    });
  });

  group('assistant recommends and sends from Shabakaty first', () {
    test('recommend picks verified Shabakaty over higher-rated healthy other',
        () async {
      CinemaHealthRegistry.resetForTest();
      CinemaHealthRegistry.recordProvider('akwam', success: true);
      CinemaHealthRegistry.recordProvider('akwam', success: true);
      CinemaHealthRegistry.recordProvider('akwam', success: true);
      final finder = AssistantCinemaFinder(
        search: (_, __) async => const <CinemaWork>[],
        browse: (_) async => <CinemaWork>[
          work('Other Film', rating: 9.9),
          work('Shab Film', providerId: shabakatyProviderId, rating: 5.0),
        ],
        verify: (_, __, ___) async => true,
      );
      final result = await finder.recommend(category: CinemaCategory.movie);
      expect(result.work?.providerId, shabakatyProviderId);
      CinemaHealthRegistry.resetForTest();
    });

    test('requested title sends the Shabakaty copy first', () async {
      final finder = AssistantCinemaFinder(
        search: (_, __) async => <CinemaWork>[
          work('Dexter'),
          work('Dexter', providerId: shabakatyProviderId),
        ],
        browse: (_) async => const <CinemaWork>[],
        verify: (_, __, ___) async => true,
      );
      final result = await finder.find(const CinemaRequest(
        title: 'Dexter',
        category: CinemaCategory.series,
      ));
      expect(result.work?.providerId, shabakatyProviderId);
    });

    test('broken Shabakaty copy falls back to a working copy', () async {
      final finder = AssistantCinemaFinder(
        search: (_, __) async => <CinemaWork>[
          work('Dexter'),
          work('Dexter', providerId: shabakatyProviderId),
        ],
        browse: (_) async => const <CinemaWork>[],
        verify: (w, _, __) async => !isShabakatyWork(w),
      );
      final result = await finder.find(const CinemaRequest(
        title: 'Dexter',
        category: CinemaCategory.series,
      ));
      expect(result.work?.providerId, 'akwam');
    });
  });

  test('loader/search give Shabakaty time beyond its 12s inner timeout', () {
    final loader = File('lib/services/cinema/cinema_catalog_loader.dart')
        .readAsStringSync();
    expect(loader, contains('connector.id == shabakatyProviderId'));
    expect(loader, contains('Duration(seconds: 14)'));
    expect(loader, contains('shortLived'));
    final search = File('lib/presentation/cinema/cinema_search_screen.dart')
        .readAsStringSync();
    expect(search, contains('connector.id == shabakatyProviderId'));
    expect(search, contains('isShabakatyWork(b.\$3)'));
    final health = File('lib/services/cinema/cinema_catalog_connectors.dart')
        .readAsStringSync();
    expect(health, contains('cinema_health_v2'));
    expect(health, contains('cinema_health_v1'));
  });

  test('live hub: beIN SPORTS and VIP3 lead, locked sections last', () {
    final hub = File('lib/presentation/broadcast/live_broadcast_screen.dart')
        .readAsStringSync();
    int at(String title) => hub.indexOf("title: '$title'");
    expect(at('beIN SPORTS'), lessThan(at('VIP3')));
    expect(at('VIP3'), lessThan(at('القنوات المفتوحة')));
    expect(at('قنوات رياضية عربية'), lessThan(at('قنوات آرام')));
    expect(at('قنوات آرام'), lessThan(at('VIP2')));
    // القفل ورسالته باقيان دون حذف المحتوى.
    expect(hub, contains('_BroadcastDestination.aramChannels ||'));
    expect(
        hub,
        contains(
            'تم قفل هذا القسم مؤقتًا من قبل المطور لغرض الصيانة، يُفتح لاحقًا'));
  });
}
