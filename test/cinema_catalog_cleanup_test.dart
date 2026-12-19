import 'package:aram_tv/services/cinema/cinema_catalog_connectors.dart';
import 'package:aram_tv/services/cinema/cinema_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;

CinemaWork work(
  String title, {
  String url = 'https://example.com/work/1',
  String providerId = 'egydead',
  CinemaCategory category = CinemaCategory.series,
  String? posterUrl,
  int? year,
  double? rating,
}) =>
    CinemaWork(
      title: title,
      url: url,
      category: category,
      providerId: providerId,
      posterUrl: posterUrl,
      year: year,
      rating: rating,
    );

void main() {
  group('cleanCinemaTitle', () {
    test('strips category prefix, season/episode and translation', () {
      expect(
        cleanCinemaTitle('مسلسل Maestro الموسم الاول الحلقة 1 مترجمة'),
        'Maestro',
      );
      expect(cleanCinemaTitle('فيلم Omega 2026 مترجم'), 'Omega');
      expect(cleanCinemaTitle('برنامج Raising the Cannons الحلقة 7'),
          'Raising the Cannons');
      expect(cleanCinemaTitle('انمي Tokyo Revengers الموسم الثاني'),
          'Tokyo Revengers');
    });

    test('strips year, quality and online suffixes', () {
      expect(
          cleanCinemaTitle('فيلم I Play Rocky 2026 اون لاين'), 'I Play Rocky');
      expect(cleanCinemaTitle('مسلسل عنبر اللوت الحلقة 8 1080p WEB-DL'),
          'عنبر اللوت');
      expect(cleanCinemaTitle('The Rings of Power Season 3 Episode 2'),
          'The Rings of Power');
    });

    test('keeps original Arabic titles intact', () {
      expect(cleanCinemaTitle('خواتم السلطة'), 'خواتم السلطة');
      expect(cleanCinemaTitle('مسلسل خواتم السلطة'), 'خواتم السلطة');
      expect(cleanCinemaTitle('Hotaru no Yomeiri'), 'Hotaru no Yomeiri');
    });
  });

  group('blocked warning card', () {
    test('anti-theft card is removed, other source works stay', () {
      final cleaned = cleanCinemaWorks(<CinemaWork>[
        work(
          '⚠️ هذا التطبيق سارق لمحتوى أنمي فينيكس',
          url: 'https://anime-phoenix.com/warning',
          providerId: 'anime-phoenix',
          category: CinemaCategory.anime,
        ),
        work(
          'Tokyo Revengers',
          url: 'https://anime-phoenix.com/tokyo',
          providerId: 'anime-phoenix',
          category: CinemaCategory.anime,
        ),
      ]);
      expect(cleaned, hasLength(1));
      expect(cleaned.single.displayTitle, 'Tokyo Revengers');
    });
  });

  group('grouping duplicates', () {
    test('episode entries merge into one work, best entry wins', () {
      final cleaned = cleanCinemaWorks(<CinemaWork>[
        for (var i = 1; i <= 6; i++)
          work(
            'مسلسل Maestro الموسم الاول الحلقة $i مترجمة',
            url: 'https://egydead.life/episode/maestro-$i',
            rating: i.toDouble(),
          ),
        work(
          'مسلسل Maestro',
          url: 'https://egydead.life/series/maestro',
          posterUrl: 'https://img.example.com/maestro.jpg',
          year: 2022,
        ),
      ]);
      expect(cleaned, hasLength(1));
      expect(cleaned.single.displayTitle, 'Maestro');
      expect(cleaned.single.url, 'https://egydead.life/series/maestro');
      expect(cleaned.single.posterUrl, 'https://img.example.com/maestro.jpg');
      expect(cleaned.single.year, 2022);
    });

    test('poster and year are borrowed from sibling entries', () {
      final cleaned = cleanCinemaWorks(<CinemaWork>[
        work('مسلسل Maestro الحلقة 1',
            url: 'https://egydead.life/series/maestro'),
        work(
          'مسلسل Maestro الحلقة 2',
          url: 'https://egydead.life/episode/maestro-2',
          posterUrl: 'https://img.example.com/m.jpg',
          year: 2022,
        ),
      ]);
      expect(cleaned, hasLength(1));
      expect(cleaned.single.posterUrl, 'https://img.example.com/m.jpg');
      expect(cleaned.single.year, 2022);
    });

    test('same title from another provider or category stays separate', () {
      final cleaned = cleanCinemaWorks(<CinemaWork>[
        work('Maestro', url: 'https://a.example.com/1'),
        work('Maestro', url: 'https://b.example.com/1', providerId: 'akwam'),
        work(
          'Maestro',
          url: 'https://a.example.com/movie',
          category: CinemaCategory.movie,
        ),
      ]);
      expect(cleaned, hasLength(3));
    });
  });

  group('rating sanitation', () {
    test('years and out-of-range values are not ratings', () {
      expect(sanitizeCinemaRating(2026.0), isNull);
      expect(sanitizeCinemaRating(14.0), isNull);
      expect(sanitizeCinemaRating(0), isNull);
      expect(sanitizeCinemaRating(null), isNull);
      expect(sanitizeCinemaRating(8.5), 8.5);
      expect(sanitizeCinemaRating(10), 10);
    });

    test('grouped work drops implausible rating', () {
      final cleaned = cleanCinemaWorks(<CinemaWork>[
        work('فيلم Omega 2026', rating: 2026.0, category: CinemaCategory.movie),
      ]);
      expect(cleaned.single.rating, isNull);
      expect(cleaned.single.displayTitle, 'Omega');
    });
  });

  group('poster extraction', () {
    final base = Uri.parse('https://mycima.recipes/movies/');

    test('CSS background poster (MyCima card) is found', () {
      final doc = html_parser.parse(
        '<div class="GridItem"><a href="/movie/x">'
        '<span class="BG--GridItem" '
        'style="background-image:url(https://img.example.com/omega.jpg)"></span>'
        '<strong>فيلم Omega</strong></a></div>',
      );
      final card = doc.querySelector('.GridItem')!;
      expect(
        extractCinemaPosterUrl(card, base),
        'https://img.example.com/omega.jpg',
      );
    });

    test('lazy attributes and srcset are honoured, placeholders skipped', () {
      final doc = html_parser.parse(
        '<div class="card"><img src="data:image/gif;base64,AAAA" '
        'data-lazy-src="/posters/a.jpg"></div>'
        '<div class="card2"><img srcset="/p/small.jpg 200w, /p/big.jpg 600w"></div>',
      );
      expect(
        extractCinemaPosterUrl(doc.querySelector('.card')!, base),
        'https://mycima.recipes/posters/a.jpg',
      );
      expect(
        extractCinemaPosterUrl(doc.querySelector('.card2')!, base),
        'https://mycima.recipes/p/big.jpg',
      );
    });

    test('og:image meta is found on a work page', () {
      final doc = html_parser.parse(
        '<html><head><meta property="og:image" '
        'content="https://img.example.com/og.jpg"></head>'
        '<body><p>x</p></body></html>',
      );
      expect(
        extractCinemaPosterUrl(doc.documentElement!, base),
        'https://img.example.com/og.jpg',
      );
    });
  });
}
