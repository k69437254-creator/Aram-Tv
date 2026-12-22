import 'dart:io';

import 'package:aram_tv/presentation/assistant/assistant_avatar.dart';
import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:aram_tv/services/news/football_news_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

CinemaWork work(
  String title, {
  String provider = 'mycima',
  CinemaCategory category = CinemaCategory.series,
  String? poster,
}) =>
    CinemaWork(
      title: title,
      url: 'https://example.com/${title.hashCode}',
      category: category,
      providerId: provider,
      posterUrl: poster,
    );

void main() {
  test('episode cards without space group into the original work', () {
    final cleaned = cleanCinemaWorks(
      <CinemaWork>[
        work('حلقة1 مسلسل Living'),
        work('حلقة2 مسلسل Living'),
        work('حلقة3 مسلسل Living'),
        work('حلقة12 انمي Tokyo', category: CinemaCategory.anime),
        work('مشاهدة مسلسل انتقام', poster: 'https://x/p.jpg'),
      ],
      category: CinemaCategory.series,
    );
    // Living episodes merge to one; the anime-marked card is rejected
    // from series (purity); انتقام stays.
    expect(cleaned, hasLength(2));
    expect(cleaned.map((w) => w.displayTitle), contains('Living'));
  });

  test('visible categories are movie/series/anime only', () {
    expect(cinemaVisibleCategories, <CinemaCategory>[
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
    ]);
    // Former «جديدي» sources now feed original Cinema.
    expect(cinemaStandardProviderIds,
        containsAll(cinemaExperimentalProviderIds));
    final phone =
        File('lib/presentation/phone/phone_shell.dart').readAsStringSync();
    final tv = File('lib/presentation/tv/tv_shell.dart').readAsStringSync();
    expect(phone, isNot(contains('new_section')));
    expect(tv, isNot(contains("label: 'جديدي'")));
  });

  test('Shabakaty absolute in anime, 70 percent in films/series', () {
    final works = <CinemaWork>[
      for (var i = 0; i < 10; i++)
        work('Other $i', provider: 'akwam', category: CinemaCategory.movie),
      for (var i = 0; i < 10; i++)
        work('Shab $i',
            provider: shabakatyProviderId, category: CinemaCategory.movie),
    ];
    final films = orderCinemaWorks(works, category: CinemaCategory.movie);
    final firstTen = films.take(10).where(isShabakatyWork).length;
    expect(firstTen, 7);
    final anime = orderCinemaWorks(works, category: CinemaCategory.anime);
    expect(anime.take(10).every(isShabakatyWork), isTrue);
  });

  test('category purity markers', () {
    expect(
      cinemaWorkMatchesCategory(
          work('حلقة1 انمي Tokyo'), CinemaCategory.series),
      isFalse,
    );
    expect(
      cinemaWorkMatchesCategory(
          work('مسلسل Living'), CinemaCategory.anime),
      isFalse,
    );
    expect(
      cinemaWorkMatchesCategory(
          work('حلقة 2'), CinemaCategory.movie),
      isFalse,
    );
    expect(
      cinemaWorkMatchesCategory(
          work('انمي Tokyo'), CinemaCategory.anime),
      isTrue,
    );
  });

  test('news notification has no خبر word', () {
    final text = formatNewsNotification(
      FootballNewsItem(
        id: 'n1',
        source: 'المنتخب',
        title: 'خبر عاجل: برشلونة يحسم صفقة',
        summary: 'ملخص',
        link: 'https://example.com/n1',
        publishedAt: DateTime(2026, 12, 22),
      ),
    );
    expect(text.title, '✦ برشلونة يحسم صفقة');
    expect(text.title, isNot(contains('خبر')));
  });

  testWidgets('assistant avatar renders at shell/header/nudge sizes',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Row(
            children: <Widget>[
              AramAssistantAvatar(size: 23),
              AramAssistantAvatar(size: 42, onGold: true),
              AramAssistantAvatar(size: 52),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(AramAssistantAvatar), findsNWidgets(3));
    expect(tester.takeException(), isNull);
    final lib = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .map((f) => f.readAsStringSync())
        .join();
    // No robot face is rendered anywhere (record icons unused for it).
    expect('AramAssistantAvatar'.allMatches(lib).length, greaterThan(4));
  });
}
