/// Small runtime catalogue for Aram TV Cinema.
/// Media itself is never bundled into the APK; source sites are opened on demand.
enum CinemaCategory { movie, series, anime, cartoon, asianDrama }

extension CinemaCategoryLabel on CinemaCategory {
  String get labelAr => switch (this) {
    CinemaCategory.movie => 'الأفلام',
    CinemaCategory.series => 'المسلسلات',
    CinemaCategory.anime => 'الأنمي',
    CinemaCategory.cartoon => 'الكرتون',
    CinemaCategory.asianDrama => 'الدراما الآسيوية',
  };

  String get key => name;

  static CinemaCategory? parse(Object? value) {
    for (final category in CinemaCategory.values) {
      if (category.name == value) return category;
    }
    return null;
  }
}

class CinemaProvider {
  const CinemaProvider({
    required this.id,
    required this.name,
    required this.categories,
    this.homeUrl,
    this.notice = '',
    this.searchMode = CinemaSearchMode.wordpress,
    this.categoryPaths = const {},
    this.apiOnly = false,
    this.sourceUrl = 'https://github.com/Abodabodd/re-3arabi',
  });

  final String id;
  final String name;
  final Set<CinemaCategory> categories;
  final String? homeUrl;
  final String notice;
  final CinemaSearchMode searchMode;
  final Map<CinemaCategory, String> categoryPaths;
  final bool apiOnly;
  final String sourceUrl;

  String? startUrl(CinemaCategory category) {
    final home = homeUrl;
    if (home == null || home.isEmpty) return null;
    final path = categoryPaths[category];
    if (path == null || path.isEmpty) return home;
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    return '${home.replaceFirst(RegExp(r'/+$'), '')}/${path.replaceFirst(RegExp(r'^/+'), '')}';
  }

  String? searchUrl(String query, CinemaCategory category) {
    final home = homeUrl;
    if (home == null || home.isEmpty) return null;
    final encoded = Uri.encodeQueryComponent(query.trim());
    switch (searchMode) {
      case CinemaSearchMode.myCima:
        return '${home.replaceFirst(RegExp(r'/+$'), '')}/filtering/?keywords=$encoded';
      case CinemaSearchMode.akwam:
        return '${home.replaceFirst(RegExp(r'/+$'), '')}/search?q=$encoded';
      case CinemaSearchMode.topCinema:
        return '${home.replaceFirst(RegExp(r'/+$'), '')}/search/?query=$encoded&type=all';
      case CinemaSearchMode.cimaLight:
        return '${home.replaceFirst(RegExp(r'/+$'), '')}/search.php?keywords=$encoded';
      case CinemaSearchMode.egyWatch:
        // EgyWatch is an API-based provider in the source repo, so native catalog
        // search is not claimed here. The web homepage remains the fallback.
        return home;
      case CinemaSearchMode.wordpress:
        final uri = Uri.parse(home);
        return uri
            .replace(queryParameters: <String, String>{'s': query.trim()})
            .toString();
      case CinemaSearchMode.generic:
        final uri = Uri.parse(home);
        return uri
            .replace(queryParameters: <String, String>{'q': query.trim()})
            .toString();
    }
  }
}

enum CinemaSearchMode {
  wordpress,
  generic,
  myCima,
  akwam,
  topCinema,
  cimaLight,
  egyWatch,
}

/// Active entertainment providers from re-3arabi, excluding providers already
/// integrated in Aram TV live broadcast (Yacintv, OscarTv, Syria-live, TVgarden)
/// and the FullMatchShows sports source. Disabled entries are not listed.
/// Categories here follow the providers' source declarations where inspected;
/// unknown website item types are not forced into a movie/series bucket.
const List<CinemaProvider> cinemaProviders = <CinemaProvider>[
  CinemaProvider(
    id: '3isk',
    name: '3isk · قصة عشق',
    homeUrl: 'https://3esk.onl',
    categories: {CinemaCategory.movie, CinemaCategory.series},
    notice: 'محتوى تركي',
  ),
  CinemaProvider(
    id: '5tv',
    name: '5TV',
    homeUrl: 'https://5tv.rest',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.asianDrama,
    },
  ),
  CinemaProvider(
    id: 'aflaam',
    name: 'Aflaam · أفلام',
    homeUrl: 'https://aflaam.com',
    categories: {CinemaCategory.movie, CinemaCategory.series},
  ),
  CinemaProvider(
    id: 'asia2tv',
    name: 'Asia2TV',
    homeUrl: 'https://ww1.asia2tv.pw',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.asianDrama,
    },
  ),
  CinemaProvider(
    id: 'akwam',
    name: 'Akwam · أكوام',
    homeUrl: 'https://akwam.ss',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
      CinemaCategory.asianDrama,
    },
    searchMode: CinemaSearchMode.akwam,
    categoryPaths: {
      CinemaCategory.movie: 'movies',
      CinemaCategory.series: 'series',
      CinemaCategory.asianDrama: 'series?section=33&category=0&rating=0&year=0&language=0&formats=0&quality=0',
    },
  ),
  CinemaProvider(
    id: 'alooytv',
    name: 'AlooyTV',
    homeUrl: 'https://fitnur.com/alooytv',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
    },
  ),
  CinemaProvider(
    id: 'anime3rb',
    name: 'Anime3rb',
    homeUrl: 'https://anime3rb.com',
    categories: {CinemaCategory.anime},
  ),
  CinemaProvider(
    id: 'anime-phoenix',
    name: 'Anime Phoenix',
    homeUrl: 'https://anime-phoenix.com',
    categories: {CinemaCategory.anime},
  ),
  CinemaProvider(
    id: 'anime4up',
    name: 'Anime4up',
    homeUrl: 'https://w1.anime4up.rest',
    categories: {CinemaCategory.anime},
  ),
  CinemaProvider(
    id: 'animerco',
    name: 'Animerco',
    homeUrl: 'https://gat.animerco.org',
    categories: {CinemaCategory.anime},
  ),
  CinemaProvider(
    id: 'animerift',
    name: 'AnimeRift',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
    },
    apiOnly: true,
    notice: 'الإضافة المنشورة تعتمد API خاصًا وتحتاج موصلًا مستقلًا؛ لم يتم تقليد هوية تطبيق آخر أو تجاوز تسجيل المصدر.',
  ),
  CinemaProvider(
    id: 'animewitcher',
    name: 'AnimeWitcher',
    homeUrl: 'https://animewitcher.com',
    categories: {CinemaCategory.anime},
  ),
  CinemaProvider(
    id: 'brstej',
    name: 'Brstej',
    homeUrl: 'https://hd1.brstej.com',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
    },
  ),
  CinemaProvider(
    id: 'carateen',
    name: 'Carateen',
    homeUrl: 'https://carateen.tv',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
      CinemaCategory.cartoon,
    },
    notice: 'يدعم الكرتون والأنمي أيضًا',
  ),
  CinemaProvider(
    id: 'cee',
    name: 'Cee',
    homeUrl: 'https://cee.buzz',
    categories: {CinemaCategory.movie, CinemaCategory.series},
    notice: 'حسب تعريف المصدر: قد لا يعمل خارج العراق',
  ),
  CinemaProvider(
    id: 'cimaclub',
    name: 'CimaClub',
    homeUrl: 'https://cimacub.com',
    categories: {CinemaCategory.movie, CinemaCategory.series},
  ),
  CinemaProvider(
    id: 'cimalight',
    name: 'CimaLight',
    homeUrl: 'https://r.cimalight.co',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
    },
    searchMode: CinemaSearchMode.cimaLight,
    categoryPaths: {
      CinemaCategory.movie: 'movies.php',
      CinemaCategory.series: 'all-series.php',
    },
  ),
  CinemaProvider(
    id: 'cinemana',
    name: 'Shabakaty Cinemana',
    homeUrl: 'https://cinemana.shabakaty.cc',
    categories: {CinemaCategory.movie, CinemaCategory.series},
    notice: 'بحسب تعريف الإضافة: يحتاج شبكة مدعومة داخل العراق',
  ),
  CinemaProvider(
    id: 'dima-toon',
    name: 'Dima Toon',
    homeUrl: 'https://www.dima-toon.com',
    categories: {CinemaCategory.cartoon, CinemaCategory.anime},
  ),
  CinemaProvider(
    id: 'egywatch',
    name: 'EgyWatch',
    homeUrl: 'https://rn62mwg.com/egywatchapp/public/api',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
    },
    apiOnly: true,
    searchMode: CinemaSearchMode.egyWatch,
    notice: 'واجهة API وليست موقع عرض؛ يتطلب موصل API مستقلًا قبل التصفح.',
  ),
  CinemaProvider(
    id: 'egydead',
    name: 'Egydead',
    homeUrl: 'https://egydead.life/',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
      CinemaCategory.asianDrama,
    },
  ),
  CinemaProvider(
    id: 'elif',
    name: 'Elif',
    homeUrl: 'https://n.elif.news',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
    },
  ),
  CinemaProvider(
    id: 'eshek',
    name: 'Eshek · عشق',
    homeUrl: 'https://qeseh.net',
    categories: {CinemaCategory.movie, CinemaCategory.series},
  ),
  CinemaProvider(
    id: 'faselhd',
    name: 'FaselHD',
    homeUrl: 'https://web11118x.faselhdx.life',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
    },
  ),
  CinemaProvider(
    id: 'krmzy',
    name: 'Krmzy · قرمزي',
    homeUrl: 'https://krmzi.org',
    categories: {CinemaCategory.movie, CinemaCategory.series},
    notice: 'وصف المستودع يحذر من أن البحث قد لا يعمل',
  ),
  CinemaProvider(
    id: 'larozatv',
    name: 'LarozaTV',
    homeUrl: 'https://laroza1.skin',
    categories: {CinemaCategory.movie, CinemaCategory.series},
  ),
  CinemaProvider(
    id: 'lodynet',
    name: 'LodyNet',
    homeUrl: 'https://lodynet.watch',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.asianDrama,
    },
  ),
  CinemaProvider(
    id: 'mycima',
    name: 'MyCima · ماي سيما',
    homeUrl: 'https://mycima.recipes',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
      CinemaCategory.asianDrama,
    },
    searchMode: CinemaSearchMode.myCima,
    categoryPaths: {
      CinemaCategory.movie: 'movies/',
      CinemaCategory.series: 'series/',
    },
  ),
  CinemaProvider(
    id: 'shahid4u',
    name: 'Shahid4u',
    homeUrl: 'https://shahheed4u.co/',
    categories: {CinemaCategory.movie, CinemaCategory.series},
  ),
  CinemaProvider(
    id: 'shahidwbas',
    name: 'ShahidWBas',
    homeUrl: 'https://w30.shahidwbas.tv',
    categories: {CinemaCategory.movie, CinemaCategory.series},
  ),
  CinemaProvider(
    id: 'topcinema',
    name: 'TopCinema',
    homeUrl: 'https://web8.topcinema.cam',
    categories: {CinemaCategory.movie, CinemaCategory.series},
    searchMode: CinemaSearchMode.topCinema,
  ),
  CinemaProvider(
    id: 'tuktukcima',
    name: 'TukTukCima',
    homeUrl: 'https://tuktukhd.com',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
    },
  ),
  CinemaProvider(
    id: 'tuniflex-blog',
    name: 'Tuniflex Blog',
    homeUrl: 'https://ttunflix.blogspot.com',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
    },
  ),
  CinemaProvider(
    id: 'tuniflix',
    name: 'Tuniflix',
    homeUrl: 'https://tuniflix.site',
    categories: {CinemaCategory.movie, CinemaCategory.series},
  ),
  CinemaProvider(
    id: 'viu',
    name: 'VIU',
    homeUrl: 'https://www.viu.com',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.asianDrama,
    },
    searchMode: CinemaSearchMode.generic,
  ),
  CinemaProvider(
    id: 'vodu',
    name: 'Vodu',
    homeUrl: 'https://movie.vodu.me',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
    },
    categoryPaths: {
      CinemaCategory.movie: 'movies',
      CinemaCategory.series: 'series',
      CinemaCategory.anime: 'category/2',
    },
    notice: 'قد يتطلب شبكة مدعومة داخل العراق',
  ),
  CinemaProvider(
    id: 'wecima',
    name: 'WeCima · وي سيما',
    homeUrl: 'https://wecima.lifestyle',
    categories: {CinemaCategory.movie, CinemaCategory.series},
  ),
  CinemaProvider(
    id: 'witanime',
    name: 'WitAnime',
    homeUrl: 'https://witanime.site',
    categories: {CinemaCategory.anime},
  ),
  CinemaProvider(
    id: 'youtube',
    name: 'YouTube',
    homeUrl: 'https://www.youtube.com',
    categories: {CinemaCategory.movie},
    notice: 'مصدر فيديو عام؛ التصنيف السينمائي يعتمد على نتائج YouTube وليس كل الفيديوهات أفلامًا.',
  ),
];

CinemaProvider? cinemaProviderById(String? id) {
  if (id == null) return null;
  for (final provider in cinemaProviders) {
    if (provider.id == id) return provider;
  }
  return null;
}
