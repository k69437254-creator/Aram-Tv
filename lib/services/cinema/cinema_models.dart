/// Small runtime catalogue for Aram TV Cinema.
/// Media itself is never bundled into the APK; source sites are opened on demand.
enum CinemaCategory { movie, series, anime, cartoon, asianDrama }

/// الأقسام الظاهرة في سينما: أفلام/مسلسلات/أنمي فقط. الكارتون انتقل
/// للأنمي والدراما الآسيوية للمسلسلات (والفيلم منها للأفلام)، وقيمتا
/// الـenum باقيتان داخلياً لبيانات محفوظة وأنواع المصادر فقط.
const List<CinemaCategory> cinemaVisibleCategories = <CinemaCategory>[
  CinemaCategory.movie,
  CinemaCategory.series,
  CinemaCategory.anime,
];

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

/// Visible source badge label for a cinema provider. Badges stay visible
/// on work posters (Shabakaty, Akwam, and every other source).
String cinemaProviderLabel(String providerId) {
  switch (providerId) {
    case 'cinemana':
      return 'شبكتي';
    case 'akwam':
      return 'Akwam';
    case 'dima-toon':
      return 'Dima Toon';
    default:
      return cinemaProviderById(providerId)?.name ?? providerId;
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
        return uri.replace(
            queryParameters: <String, String>{'s': query.trim()}).toString();
      case CinemaSearchMode.generic:
        final uri = Uri.parse(home);
        return uri.replace(
            queryParameters: <String, String>{'q': query.trim()}).toString();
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
    homeUrl: 'https://ww2.asia2tv.pw',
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
      CinemaCategory.asianDrama:
          'series?section=33&category=0&rating=0&year=0&language=0&formats=0&quality=0',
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
    notice:
        'الإضافة المنشورة تعتمد API خاصًا وتحتاج موصلًا مستقلًا؛ لم يتم تقليد هوية تطبيق آخر أو تجاوز تسجيل المصدر.',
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
    homeUrl: 'https://brstejj.hair',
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
    categories: {CinemaCategory.anime, CinemaCategory.cartoon},
    notice: 'كرتون وأنمي وسبيستون',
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
    homeUrl: 'https://w.cimacub.com',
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
    homeUrl: 'https://cinemana.shabakaty.com',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime
    },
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
    homeUrl: 'https://www.faselhd.cc',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.anime,
    },
    categoryPaths: {
      CinemaCategory.movie: 'movies',
      CinemaCategory.series: 'series',
    },
  ),
  CinemaProvider(
    id: 'krmzy',
    name: 'Krmzy · قرمزي',
    homeUrl: 'https://krmzi.org',
    categories: {CinemaCategory.movie, CinemaCategory.series},
    notice: 'وصف المستودع يحذر من أن البحث قد لا يعمل',
    categoryPaths: {CinemaCategory.series: 'series-list/'},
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
    homeUrl: 'https://lodynet.top',
    categories: {
      CinemaCategory.movie,
      CinemaCategory.series,
      CinemaCategory.asianDrama,
    },
  ),
  CinemaProvider(
    id: 'mycima',
    name: 'MyCima · ماي سيما',
    homeUrl: 'https://mycima.pizza',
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
    homeUrl: 'https://shahied4u.info/',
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
    homeUrl: 'https://wecima.food',
    categories: {CinemaCategory.movie, CinemaCategory.series},
  ),
  CinemaProvider(
    id: 'witanime',
    name: 'WitAnime',
    homeUrl: 'https://witanime.site',
    categories: {CinemaCategory.anime},
  ),
  // CloudStream .cs3 experimental providers. These are intentionally isolated
  // from the production Cinema catalogue until each provider passes device tests.
  CinemaProvider(
    id: 'cinemabox', name: 'Cinema Box', homeUrl: 'https://cinema.albox.co',
    categories: {CinemaCategory.movie, CinemaCategory.series, CinemaCategory.anime, CinemaCategory.cartoon}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),
  CinemaProvider(
    id: 'meowtv', name: 'MeowTV', homeUrl: 'https://meowtv.ru',
    categories: {CinemaCategory.movie, CinemaCategory.series, CinemaCategory.anime, CinemaCategory.cartoon}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),
  CinemaProvider(
    id: 'cinemaplus', name: 'Cinema Plus',
    categories: {CinemaCategory.movie, CinemaCategory.series, CinemaCategory.anime}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),
  CinemaProvider(
    id: 'cartoondub', name: 'CartoonDub',
    categories: {CinemaCategory.movie, CinemaCategory.series, CinemaCategory.anime, CinemaCategory.cartoon}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),
  CinemaProvider(
    id: 'cimacloud', name: 'Cima Cloud', homeUrl: 'https://cima-cloud.com',
    categories: {CinemaCategory.movie, CinemaCategory.series, CinemaCategory.anime}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),
  CinemaProvider(
    id: 'moviebox', name: 'MovieBox',
    categories: {CinemaCategory.movie, CinemaCategory.series}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),
  CinemaProvider(
    id: 'stardima', name: 'StarDima', homeUrl: 'https://stardima.app',
    categories: {CinemaCategory.movie, CinemaCategory.series, CinemaCategory.anime, CinemaCategory.cartoon}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),
  CinemaProvider(
    id: 'animeslayer', name: 'Anime Slayer', homeUrl: 'https://anslayer.com',
    categories: {CinemaCategory.movie, CinemaCategory.series, CinemaCategory.anime}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),
  CinemaProvider(
    id: 'arabseed', name: 'ArabSeed', homeUrl: 'https://m.myseed.pics',
    categories: {CinemaCategory.movie, CinemaCategory.series, CinemaCategory.anime, CinemaCategory.asianDrama}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),
  CinemaProvider(
    id: 'viola', name: 'Vio-La', homeUrl: 'https://hq.vio-la.com',
    categories: {CinemaCategory.movie, CinemaCategory.series}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),
  CinemaProvider(
    id: 'streamplay', name: 'StreamPlay',
    categories: {CinemaCategory.movie, CinemaCategory.series}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),
  CinemaProvider(
    id: 'animeday', name: 'AnimeDay', homeUrl: 'https://www.anime-day.com',
    categories: {CinemaCategory.movie, CinemaCategory.series, CinemaCategory.anime, CinemaCategory.cartoon}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),
  CinemaProvider(
    id: 'dramaworld', name: 'DramaWorld',
    categories: {CinemaCategory.movie, CinemaCategory.series}, apiOnly: true,
    sourceUrl: 'https://github.com/mo7AmMeD64/cs-ar',
  ),

  CinemaProvider(
    id: 'youtube',
    name: 'YouTube',
    homeUrl: 'https://www.youtube.com',
    categories: {CinemaCategory.movie},
    notice:
        'مصدر فيديو عام؛ التصنيف السينمائي يعتمد على نتائج YouTube وليس كل الفيديوهات أفلامًا.',
  ),
];

/// CloudStream («جديدي» سابقاً) sources: the section is hidden and its
/// content lives inside the original Cinema section; this list only marks
/// source identity for details/playback handling.
const List<String> cinemaExperimentalProviderIds = <String>[
  'cinemabox', 'meowtv', 'cinemaplus', 'cartoondub', 'cimacloud',
  'moviebox', 'stardima', 'animeslayer', 'arabseed', 'viola',
  'streamplay', 'animeday', 'dramaworld',
];

bool isExperimentalCinemaProvider(String id) =>
    cinemaExperimentalProviderIds.contains(id);

/// Every source (including the former «جديدي» CloudStream ones) feeds the
/// original Cinema section, search and the assistant.
final List<String> cinemaStandardProviderIds = List<String>.unmodifiable(
  cinemaProviders.map((provider) => provider.id),
);

CinemaProvider? cinemaProviderById(String? id) {
  if (id == null) return null;
  for (final provider in cinemaProviders) {
    if (provider.id == id) return provider;
  }
  return null;
}

/// True for the anti-theft warning card injected by some sources
/// (e.g. anime-phoenix «هذا التطبيق سارق»); such entries are not works.
bool isBlockedCinemaTitle(String title) =>
    title.replaceAll(RegExp(r'\s+'), ' ').contains('هذا التطبيق سارق');

/// True for non-work cards scraped from source pages: ads/promos,
/// join-telegram/app-download banners, and schedule/date-only entries
/// (e.g. date-led rows whose poster is the site logo). Such entries
/// are not films/series/anime and must not reach the library.
bool isFakeCinemaTitle(String raw) {
  final title = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (title.length < 2) return true;
  final lower = title.toLowerCase();
  const adSignals = <String>[
    'اعلان',
    'إعلان',
    'advertisement',
    'sponsored',
    'promo',
    'انضم الى قناتنا',
    'انضم لقناتنا',
    'قناتنا على تيليجرام',
    'قناتنا على التليجرام',
    'telegram channel',
    'join our telegram',
    'حمل التطبيق',
    'حمّل التطبيق',
    'download our app',
    'download app',
    'اشترك الان',
    'اشترك الآن',
    'subscribe now',
    'تابعنا على',
    'follow us',
    'اضغط هنا',
    'click here',
    'رابط التحميل المباشر',
  ];
  if (adSignals.any(lower.contains)) return true;
  if (RegExp(r'^\d{4}[-/]\d{1,2}[-/]\d{1,2}\b').hasMatch(title)) {
    return true;
  }
  if (RegExp(r'^\d{1,2}[-/]\d{1,2}[-/]\d{4}\b').hasMatch(title)) {
    return true;
  }
  final letters = RegExp(r'[\p{L}]', unicode: true).allMatches(title).length;
  if (letters < 2) return true;
  return false;
}

/// A rating is only meaningful inside 0..10; years and episode numbers
/// scraped from card text must never be shown as a rating.
double? sanitizeCinemaRating(double? value) {
  if (value == null || value.isNaN || value.isInfinite) return null;
  if (value <= 0 || value > 10) return null;
  return value;
}

const Map<String, int> _arabicOrdinals = <String, int>{
  'الأول': 1,
  'الاول': 1,
  'الثاني': 2,
  'الثالث': 3,
  'الرابع': 4,
  'الخامس': 5,
  'السادس': 6,
  'السابع': 7,
  'الثامن': 8,
  'التاسع': 9,
  'العاشر': 10,
};

/// Display title containing only the work name: strips category prefixes
/// (فيلم/مسلسل/برنامج/انمي), translation/quality/year suffixes and
/// season/episode markers, without damaging original Arabic titles.
String cleanCinemaTitle(String raw) {
  var title = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (title.isEmpty) return title;
  title = title.replaceAll(RegExp(r'^[⚠️⭐★\s]+'), '').trim();

  // Season/episode markers anywhere after the name.
  title = title.replaceAll(
    RegExp(
      r'\b[Ss]\d{1,2}\s*[Ee]\d{1,3}\b|\b[Ss]\d{1,2}\b|'
      r'\b(?:season|episode|ep|part)\s*[-#:]?\s*\d+\b',
      caseSensitive: false,
    ),
    ' ',
  );
  title = title.replaceAllMapped(
    RegExp(r'[٠-٩]'),
    (m) => '${'٠١٢٣٤٥٦٧٨٩'.indexOf(m.group(0)!)}',
  );
  final ordinals = _arabicOrdinals.keys.join('|');
  title = title.replaceAll(
    RegExp(
      '(?:الموسم|موسم|الجزء|جزء)\\s*[-:#]?\\s*(?:$ordinals|\\d+)\\s*(?:كامل|كاملة)?'
      '|(?:الحلقة|الحلقه|حلقة|حلقه)\\s*[-:#]?\\s*(?:$ordinals|\\d+)\\s*(?:والاخيرة|والأخيرة|الاخيرة|الأخيرة)?',
    ),
    ' ',
  );
  title = title.replaceAll(RegExp(r'(?:الموسم|الحلقة)\s*$'), ' ');

  // Quality / release tags.
  title = title.replaceAll(
    RegExp(
      r'\b(?:1080p|720p|480p|360p|240p|2160p|4k|web-?dl|webrip|bluray|hdtv|hd|fhd|uhd)\b',
      caseSensitive: false,
    ),
    ' ',
  );

  // Category prefixes (repeated, e.g. «مسلسل انمي ...»).
  final prefix = RegExp(
    r'^(?:مشاهدة|مشاهده)?\s*(?:فيلم|مسلسل|برنامج|انمي|أنمي|كرتون|دراما)\s*[:\-–]?\s+',
  );
  while (prefix.hasMatch(title)) {
    title = title.replaceFirst(prefix, '').trim();
  }

  // Translation / availability suffixes and trailing year.
  var changed = true;
  final suffix = RegExp(
    r'[\s\-–|:،,]*(?:مترجم|مترجمة|مدبلج|مدبلجة|اون\s*لاين|أون\s*لاين|online|كامل|كاملة|مشاهدة\s+وتحميل|مشاهدة|تحميل)\s*$',
    caseSensitive: false,
  );
  while (changed) {
    changed = false;
    final next = title.replaceFirst(suffix, '').trim();
    if (next != title && next.isNotEmpty) {
      title = next;
      changed = true;
    }
    final noYear = title
        .replaceFirst(RegExp(r'[\s\-–|:(،,]*\b(?:19|20)\d{2}\b\s*\)?\s*$'), '')
        .trim();
    if (noYear != title && noYear.isNotEmpty) {
      title = noYear;
      changed = true;
    }
  }

  title = title
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAll(RegExp(r'^[\-–|:،,\s]+|[\-–|:،,\s]+$'), '')
      .trim();
  return title.isEmpty ? raw.trim() : title;
}

/// Normalised key used to merge episode/season duplicates of one work.
String cinemaTitleGroupKey(String title) {
  var key = cleanCinemaTitle(title).toLowerCase();
  key = key.replaceAll(RegExp(r'[ً-ٰٟ]'), '');
  key = key.replaceAll('إ', 'ا').replaceAll('أ', 'ا').replaceAll('آ', 'ا');
  key = key.replaceAll('ة', 'ه').replaceAll('ى', 'ي');
  key = key.replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ');
  return key.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// عنوان حلقة عارٍ بلا اسم عمل («الحلقة 10»، «Episode 7»): بطاقة
/// حلقة مبعثرة لا عملاً، واسم عملها الحقيقي في رابطها عادة.
bool isBareEpisodeTitle(String raw) {
  final title = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (title.isEmpty) return true;
  final ordinals = _arabicOrdinals.keys.join('|');
  return RegExp(
        '^(?:الحلقة|الحلقه|حلقة|حلقه|الموسم|موسم|الجزء|جزء)\\s*[-:#]?\\s*(?:$ordinals|\\d+|[٠-٩]+)'
        '(?:\\s+(?:والاخيرة|والأخيرة|الاخيرة|الأخيرة|كاملة|كامل))?\$',
      ).hasMatch(title) ||
      RegExp(
        r'^(?:episode|ep|season|part)\s*[-#:]?\s*\d+$',
        caseSensitive: false,
      ).hasMatch(title) ||
      RegExp(r'^s\d{1,2}\s*e\d{1,3}$', caseSensitive: false).hasMatch(title);
}

/// اسم العمل من رابط بطاقته حين يكون العنوان حلقة عارية:
/// `/anime/one-piece-episode-1100/` ← «One Piece». يرجع فارغاً
/// إن لم يحمل الرابط اسماً قابلاً للقراءة.
String workTitleFromUrl(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return '';
  const stop = <String>{
    'episode',
    'episodes',
    'ep',
    'season',
    'seasons',
    'part',
    'watch',
    'anime',
    'series',
    'movie',
    'movies',
    'show',
    'shows',
    'title',
    'الحلقة',
    'حلقة',
    'الموسم',
    'موسم',
    'الجزء',
    'جزء',
    'مشاهدة',
    'مترجم',
    'مترجمة',
    'مدبلج',
    'كامل',
    'كاملة',
    'اون',
    'لاين',
    'online',
    'sub',
    'dub',
    'hd',
    'full',
  };
  final segments = uri.pathSegments
      .map((s) => safeDecodeUriComponent(s).trim())
      .where((s) => s.isNotEmpty)
      .toList();
  // أطول مقطع يحمل كلمات اسم هو مرشح اسم العمل.
  var best = <String>[];
  for (final segment in segments) {
    final words = segment
        .replaceAll(RegExp(r'\.[a-z0-9]{2,5}$', caseSensitive: false), '')
        .split(RegExp(r'[-_\s]+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final nameWords = <String>[];
    for (final word in words) {
      final lower = word.toLowerCase();
      if (stop.contains(lower) ||
          RegExp(r'^\d+$').hasMatch(word) ||
          RegExp(r'^s\d{1,2}e\d{1,3}$', caseSensitive: false).hasMatch(word) ||
          RegExp(r'^(19|20)\d{2}$').hasMatch(word)) {
        if (nameWords.isNotEmpty) break;
        continue;
      }
      nameWords.add(word);
    }
    if (nameWords.length > best.length) best = nameWords;
  }
  if (best.isEmpty) return '';
  final joined = best.join(' ');
  if (RegExp(r'[A-Za-z]').hasMatch(joined)) {
    return best
        .map(
          (w) => w.length <= 2
              ? w.toUpperCase()
              : '${w[0].toUpperCase()}${w.substring(1).toLowerCase()}',
        )
        .join(' ');
  }
  return joined;
}


/// فك ترميز آمن: رابط مصدر يحمل `%` شاردة (ليست ترميزاً صالحاً)
/// كان يرمي «Illegal percent encoding in URI» فيسقط جلب المكتبة
/// كله. هنا تُرمَّم الـ% الشاردة إلى %25 قبل الفك، وأي فشل آخر
/// يرجع النص كما هو بدل إسقاط القسم.
String safeDecodeUriComponent(String raw) {
  final repaired = raw.replaceAllMapped(
    RegExp(r'%(?![0-9a-fA-F]{2})'),
    (_) => '%25',
  );
  try {
    return Uri.decodeComponent(repaired);
  } catch (_) {
    return raw;
  }
}

/// ترميم رابط عمل/غلاف قبل أي تحليل: `%` شاردة ومسافات خام من
/// المصادر لا تُسقط المكتبة ولا البحث ولا التفاصيل.
String repairCinemaUrl(String raw) {
  var value = raw.trim().replaceAll(' ', '%20');
  value = value.replaceAllMapped(
    RegExp(r'%(?![0-9a-fA-F]{2})'),
    (_) => '%25',
  );
  return value;
}

/// عنوان مجموعة/قسم عام لا اسم عمل («الأفلام اليابانية 2026»،
/// «الدراما الأجنبية»، «البرامج الآسيوية 2025»، «أفلام 2026»):
/// اسم العمل الحقيقي يُستخرج من النبذة أو رابط العمل أو اسم ملف
/// الغلاف أو صفحة تفاصيله نفسها بدل عرض العنوان الوهمي كما هو.
/// الكشف بتطبيع الهمزات/التاء فلا تفلت صيغة كتابة واحدة.
bool isGenericCinemaCollectionTitle(String raw) {
  var title = cleanCinemaTitle(raw).trim();
  title = title.replaceAll(RegExp(r'\b(?:19|20)\d{2}\b'), ' ');
  title = title
      .toLowerCase()
      .replaceAll(RegExp(r'[إأآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (title.isEmpty) return true;
  const generic = <String>{
    // أسماء فئات/أقسام.
    'الافلام', 'افلام', 'المسلسلات', 'مسلسلات', 'الدراما', 'دراما',
    'الانمي', 'انمي', 'البرامج', 'برامج', 'البرنامج', 'برنامج',
    'الكرتون', 'كرتون', 'الكارتون', 'كارتون', 'الحلقات', 'حلقات',
    'المواسم', 'مواسم', 'الموسم', 'الاعمال', 'اعمال', 'المحتوى',
    'المحتوي', 'قائمه', 'القائمه', 'مجموعه', 'المجموعه', 'تشكيله',
    'التشكيله', 'العروض', 'عروض', 'الوثائقيات', 'وثائقيات',
    // صفات منشأ/نوع لا تميّز عملاً بعينه.
    'الاجنبيه', 'اجنبيه', 'اليابانيه', 'الكوريه', 'التايوانيه',
    'الصينيه', 'الهنديه', 'التركيه', 'العربيه', 'المصريه',
    'الامريكيه', 'البريطانيه', 'الفرنسيه', 'الالمانيه', 'الاسبانيه',
    'الروسيه', 'الاسيويه', 'اسيويه', 'الخليجيه', 'الشاميه',
    'المغربيه', 'العراقيه', 'السوريه', 'اللبنانيه', 'الاردنيه',
    'الفلسطينيه', 'التونسيه', 'الجزائريه', 'الوثائقيه', 'وثائقيه',
    // صفات عرض/ترتيب.
    'المترجمه', 'المدبلجه', 'الجديده', 'الحديثه', 'القديمه',
    'الكامل', 'الكاملة', 'الكامله', 'الاحدث', 'احدث', 'الاكثر',
    'مشاهده', 'المشاهده', 'الافضل', 'افضل', 'المميزه', 'المختاره',
    'المقترحه', 'الشائعه', 'الرائجه', 'المشهوره', 'كل', 'جميع',
    'movies', 'movie', 'series', 'anime', 'drama', 'foreign',
    'japanese', 'korean', 'chinese', 'indian', 'turkish', 'arabic',
    'asian', 'shows', 'show', 'programs', 'program', 'tv', 'cartoon',
    'cartoons', 'documentary', 'documentaries', 'collection', 'list',
    'latest', 'new', 'popular', 'trending', 'dubbed', 'subtitled',
    'episodes', 'episode', 'seasons', 'season', 'all',
  };
  final words = title.split(' ');
  return words.every(generic.contains);
}

/// اسم عمل من نبذته: أنماط «قصة فيلم X»، «فيلم X 2026»،
/// أو الاسم بين علامتي تنصيص في أول النبذة.
String workTitleFromDescription(String description) {
  final text = description.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (text.isEmpty) return '';
  final patterns = <RegExp>[
    RegExp(r'(?:قصة|مشاهدة|تحميل)\s+(?:فيلم|مسلسل|أنمي|انمي|دراما)\s+([^،.:؛|]{2,60}?)(?:\s+(?:19|20)\d{2}\b|،|\.|$)'),
    RegExp(r'^(?:فيلم|مسلسل|أنمي|انمي|دراما)\s+([^،.:؛|]{2,60}?)(?:\s+(?:19|20)\d{2}\b|،|\.|$)'),
    RegExp(r'[«"]([^«»"]{2,60})[»"]'),
  ];
  for (final pattern in patterns) {
    final match = pattern.firstMatch(text);
    final candidate = cleanCinemaTitle(match?.group(1) ?? '');
    if (candidate.length >= 2 &&
        !isGenericCinemaCollectionTitle(candidate)) {
      return candidate;
    }
  }
  return '';
}

/// اسم عمل من اسم ملف غلافه (`never-after-dark.jpg` ←
/// «Never After Dark») حين لا يحمل العنوان ولا النبذة اسماً.
String workTitleFromPosterUrl(String? posterUrl) {
  final uri = Uri.tryParse(repairCinemaUrl(posterUrl ?? ''));
  if (uri == null || uri.pathSegments.isEmpty) return '';
  final file = safeDecodeUriComponent(uri.pathSegments.last);
  final slug = file.replaceAll(
    RegExp(r'\.(?:jpe?g|png|webp|gif|avif)$', caseSensitive: false),
    '',
  );
  if (RegExp(r'^\d+$').hasMatch(slug)) return '';
  return workTitleFromUrl('https://poster.invalid/$slug');
}
