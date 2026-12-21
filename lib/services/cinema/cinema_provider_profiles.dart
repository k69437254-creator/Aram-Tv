import 'cinema_models.dart';

/// Site-specific parsing hints for the 37 additional re-3arabi sources.
/// This is metadata for the native Dart connector; it is not a CloudStream
/// binary runtime. The connector still validates extracted media URLs and
/// passes request headers/referers to the in-app player.
class CinemaProviderProfile {
  const CinemaProviderProfile({
    required this.id,
    required this.cardSelectors,
    this.titleSelectors =
        'h1, h2, h3, h4, .title, .Title, .entry-title, [itemprop="name"]',
    this.detailsTitleSelectors,
    this.episodeSelectors = 'a[href*="/episode/"], a[href*="/episodes/"], a[href*="/ep-"], a[href*="episode-"], .episode-list a, .episodes-list a, .episodes a, a.ep-num',
    this.seasonSelectors = '.season-list a, .seasons a, .season a, .SeasonsEpisodes a, a[href*="/season/"]',
    this.categoryPaths = const <CinemaCategory, String>{},
    this.baseUrl,
    this.apiKind,
    this.limitation = '',
  });

  final String id;
  final String cardSelectors;
  final String titleSelectors;
  final String? detailsTitleSelectors;
  final String episodeSelectors;
  final String seasonSelectors;
  final Map<CinemaCategory, String> categoryPaths;
  final String? baseUrl;

  /// `catalogV2` is implemented for Cee and Cinemana. `restricted` describes
  /// source APIs which depend on private credentials or app/device registration.
  final String? apiKind;
  final String limitation;
}

const Map<String, CinemaProviderProfile>
cinemaProviderProfiles = <String, CinemaProviderProfile>{
  '3isk': CinemaProviderProfile(
    id: '3isk',
    cardSelectors: 'li.type_item_box, li.type_item_wide_box, ul.search-page li.type_item_box',
    titleSelectors:
        'a.type_item, a.type_item_wide, div.single_info h1.title, h3, h2',
    episodeSelectors: 'a.ep-num, div.season-eps a[href], a[href*="/episode/"]',
    seasonSelectors: 'div.season-eps a, a.single-serie-btn',
    categoryPaths: <CinemaCategory, String>{
      CinemaCategory.movie: 'movies/',
      CinemaCategory.series: 'series/',
    },
  ),
  '5tv': CinemaProviderProfile(
    id: '5tv',
    cardSelectors: 'article.ftv-home-poster-card, article.ftv-home-episode-card, article.ftv-status-row__card',
    titleSelectors: '.ftv-home-poster-card__title, .ftv-home-episode-card__title, h2, h3, a',
    episodeSelectors:
        'article.ftv-home-episode-card a[href], a[href*="/episode/"]',
    limitation: 'قد يحتاج Cookies أو تحدي حماية؛ لا يوجد تجاوز WebView تلقائي.',
  ),
  'aflaam': CinemaProviderProfile(
    id: 'aflaam',
    cardSelectors: 'a.box, div.item, article, .movie-container > div',
    titleSelectors: 'h3.entry-title, h3, h2, .title, a',
    episodeSelectors:
        'div.entry-box-2 a[href], a[href*="episode"], a[href*="season"]',
    categoryPaths: <CinemaCategory, String>{
      CinemaCategory.movie: 'movies/',
      CinemaCategory.series: 'series/',
    },
  ),
  'asia2tv': CinemaProviderProfile(
    id: 'asia2tv',
    cardSelectors: 'div.box-item, div.postmovie-photo, article',
    titleSelectors: 'h1 span.title, h2, h3, .title, a',
    episodeSelectors:
        'div.loop-episode a[href], a.current[href], a[href*="episode"]',
    seasonSelectors: 'div.loop-episode a[href*="season"], a[href*="season"]',
  ),
  'alooytv': CinemaProviderProfile(
    id: 'alooytv',
    cardSelectors: '.movie-title h3, .movie-container > div, .tab-content .col-md-3, article',
    titleSelectors: '.movie-title h3 a, h1, h2, h3, a',
    episodeSelectors: '.season a.btn-ep, a[href*="episode"], a[href*="ep-"]',
  ),
  'anime3rb': CinemaProviderProfile(
    id: 'anime3rb',
    cardSelectors: '#videos a.video-card, .glide__slide:not(.glide__slide--clone) a.video-card, a.simple-title-card',
    titleSelectors: 'h3.title-name, h4, h3, h2, .title, a',
    detailsTitleSelectors: 'h1, meta[property="og:title"], title',
    episodeSelectors: '.video-list a[href], a[href*="/watch/"], a[href*="/episode/"], a[href*="episode"]',
    limitation: 'التشغيل يتطلب استخراج player من صفحة الحلقة وقراءة video_sources؛ البحث وحده يستخدم Livewire POST.',
  ),
  'anime-phoenix': CinemaProviderProfile(
    id: 'anime-phoenix',
    cardSelectors: 'a.FJ-Phoenix-Anastasia-EpCard, a.home-cols-card, main.FJ-Phoenix-Anastasia-Latest a[href], section.FJ-Phoenix-Anastasia-Movies a[href]',
    titleSelectors: '.FJ-Phoenix-Anastasia-EpCard-Name, h2.FJ-Phoenix-Anastasia-Title, h3, h2, a',
    episodeSelectors: 'a.FJ-Phoenix-Anastasia-EpCard[href], a[href*="/episode/"], a[href*="/watch/"]',
    limitation: 'قد يتطلب Cookies أو طلبات POST وتحدي حماية يتغير حسب الموقع.',
  ),
  'anime4up': CinemaProviderProfile(
    id: 'anime4up',
    cardSelectors: 'div.anime-grid div.anime-card-themex, .themexblock, .anime-card-container, article',
    titleSelectors: '.anime-card-title h3 a, h1.anime-details-title, h3, h2, a',
    episodeSelectors:
        '.anime-page-link a[href], a[href*="episode"], a[href*="/watch/"]',
    limitation: 'قد يتطلب Cookie وتحدي حماية أو مستخرجًا خاصًا بخادم الفيديو.',
  ),
  'animerco': CinemaProviderProfile(
    id: 'animerco',
    cardSelectors: 'div.featured-slider div.anime-card, div.media-section div.episode-card, div.media-section div.anime-card, div.search-card, article',
    titleSelectors: 'div.info a h3, h3, h2, a.title, a',
    episodeSelectors: 'ul.episodes-lists li a[href], a[href*="/episode/"], a[href*="/watch/"]',
    limitation:
        'يستخدم بعض الصفحات ومزودي الفيديو تحديات أو استخراجًا خارجيًا.',
  ),
  'animerift': CinemaProviderProfile(
    id: 'animerift',
    cardSelectors: 'article, a[href*="/anime/"], a[href*="/movie/"]',
    apiKind: 'restricted',
    baseUrl: 'https://gateway.kindlewick.xyz/api/v5',
    limitation: 'واجهة API تتطلب تسجيل جهاز ورموز جلسة وترويسات خاصة؛ لم تتم محاكاة هوية عميل أو تجاوز تسجيل المصدر.',
  ),
  'animewitcher': CinemaProviderProfile(
    id: 'animewitcher',
    cardSelectors: '.anime-card, .post, article, a[href*="/anime/"]',
    titleSelectors: 'h1, h2, h3, .title, a',
    episodeSelectors: 'a[href*="episode"], a[href*="watch"], .episodes a[href]',
    limitation: 'تختلف بنية بيانات صفحات الحلقات ومشغلات المصدر بين الإصدارات.',
  ),
  'brstej': CinemaProviderProfile(
    id: 'brstej',
    cardSelectors: 'a.pcg-series-card, .pcg-series-card, .prs-caption, .pcg-media, article',
    titleSelectors: '.pcg-series-name span, .prs-caption h3 a, .pcg-caption h3 a, .pcg-card-title, h1, h2, h3, a',
    episodeSelectors:
        'section.pds-season a[href], a[href*="episode"], a[href*="/watch/"]',
  ),
  'carateen': CinemaProviderProfile(
    id: 'carateen',
    cardSelectors:
        '.show-card, .episode-card, .card, .movie-item, .post, article',
    titleSelectors: '.info.title span, .info.title, h1, h2, h3, .title',
    // صفحة العمل الحالية: روابط الحلقات a.episode-row نحو
    // /watch/{showId}/{episodeId} (تحقق حي 2026-12-22)؛ المحددات
    // القديمة لم تطابق شيئاً فظهر العمل بلا حلقات ولا تشغيل.
    episodeSelectors:
        'a.episode-row[href], .episode-card a[href], a.ep-link[href], '
        'a[href*="episode"], .episodes a[href]',
  ),
  'cee': CinemaProviderProfile(
    id: 'cee',
    cardSelectors: 'article, .card',
    apiKind: 'catalogV2',
    baseUrl: 'https://cee.buzz',
    limitation: 'بحسب الإضافة الأصلية قد لا يعمل المصدر خارج العراق.',
  ),
  'cimaclub': CinemaProviderProfile(
    id: 'cimaclub',
    cardSelectors: '.BlocksHolder > div.Small--Box, section.allseasonss .Small--Box, article',
    titleSelectors: '.inner--title > h2, h1.PostTitle, h2, h3, a',
    episodeSelectors: 'section.allepcont .row a[href], section.allseasonss .Small--Box a[href], a[href*="episode"]',
  ),
  'cimalight': CinemaProviderProfile(
    id: 'cimalight',
    cardSelectors: 'ul[id*="pm-carousel_featured"] > li, div.sSlide.feat li.block-post, .block-post, .block-series, article',
    titleSelectors: 'h2 a, h3 a, .title, a',
    episodeSelectors:
        'a[href*="episode"], a[href*="/series/"], .episodes a[href]',
    limitation: 'قد يتطلب Cookies وReferer وتحدي حماية.',
  ),
  'cinemana': CinemaProviderProfile(
    id: 'cinemana',
    cardSelectors: 'article, .card',
    apiKind: 'catalogV2',
    baseUrl: 'https://cinemana.shabakaty.com',
    limitation:
        'المصدر مقيّد حسب إضافة CloudStream الأصلية بشبكات مدعومة داخل العراق.',
  ),
  'egywatch': CinemaProviderProfile(
    id: 'egywatch',
    cardSelectors: 'article, .card',
    apiKind: 'restricted',
    baseUrl: 'https://rn62mwg.com/egywatchapp/public/api',
    limitation: 'الإضافة العامة تحتوي مفاتيح API نائبة؛ يلزم اعتماد صالح من مزوّد الخدمة قبل تشغيل API.',
  ),
  'egydead': CinemaProviderProfile(
    id: 'egydead',
    cardSelectors: 'div.pin-posts-list li.movieItem, li.movieItem, ul.posts-list li.movieItem, .related-posts li.movieItem, article',
    titleSelectors: 'h1.TitleMaster, h1.BottomTitle, h2, h3, a',
    episodeSelectors:
        'div.EpsList a[href], .episodes-list a[href], a[href*="episode"]',
    limitation: 'قد يحتاج Cookies أو اجتياز صفحة حماية.',
  ),
  'elif': CinemaProviderProfile(
    id: 'elif',
    cardSelectors: 'ul.pm-ul-browse-videos li, ul#pm-grid li, article',
    titleSelectors: '.caption h3 a, h1[itemprop="name"], h3, h2, a',
    episodeSelectors: '.serie_eps a[href], #Season0 a[href], .tabcontent a[href], a[href*="episode"]',
    limitation: 'توجد مسارات خاصة لتحديات الحماية وملفات Cookies.',
  ),
  'eshek': CinemaProviderProfile(
    id: 'eshek',
    cardSelectors: 'article.post, article.postEp, div.block-post, article',
    titleSelectors: 'div.title, div.info h1, h1, h2, h3, a',
    episodeSelectors:
        'article.postEp a[href], a[href*="episode"], a[href*="/watch/"]',
  ),
  'faselhd': CinemaProviderProfile(
    id: 'faselhd',
    cardSelectors: '#homeSlide .swiper-slide, .blockMovie, .postDiv, .epDivHome, .itemviews .postDiv, article',
    titleSelectors: '.h1 a, .h4, .h5, h1, h2, h3, a',
    episodeSelectors:
        'a[href*="episode"], a[href*="/watch/"], .episodes a[href]',
    limitation: 'يتغير User-Agent وCookieJar مع تحديات الحماية.',
  ),
  'krmzy': CinemaProviderProfile(
    id: 'krmzy',
    cardSelectors: 'div.block-post, article.postEp, article.post, article',
    titleSelectors:
        'div.title, div.singleSeries div.info h1 a, div.info h1, h1, h2, h3, a',
    episodeSelectors:
        'article.postEp a[href], a[href*="episode"], a[href*="/watch/"]',
    limitation: 'البحث لدى المصدر قد يكون معطلًا من جهة الموقع، وقد يلزم Cloudflare clearance.',
  ),
  'larozatv': CinemaProviderProfile(
    id: 'larozatv',
    cardSelectors: 'div.thumbnail, #pm-related div.thumbnail, ul.pm-ul-browse-videos > li, article',
    titleSelectors: 'h1, h2, h3, .title, a',
    episodeSelectors:
        '.SeasonsEpisodes a[href], a[href*="episode"], .episodes a[href]',
  ),
  'lodynet': CinemaProviderProfile(
    id: 'lodynet',
    cardSelectors: '.IndexNewlyField, .ItemNewlyField, .ItemNewly, #IndexPinned .ItemPinnedField, article',
    titleSelectors: '.IndexFieldTitle a, .NewlyTitle, h1, h2, h3, a',
    episodeSelectors: '#ListEpisodes a[href], #AreaNewly .ItemNewly a[href], a[href*="episode"]',
  ),
  'mycima': CinemaProviderProfile(
    id: 'mycima',
    cardSelectors:
        'div.Thumb--GridItem, div#MainFiltar div.GridItem, .GridItem, article',
    titleSelectors: 'strong, h1, h2, h3, .title, a',
    episodeSelectors:
        'a[href*="episode"], a[href*="/season/"], .EpisodesList a[href]',
    limitation: 'قد يلزم Cookie أو صفحة تحقق قبل إظهار بيانات العمل.',
  ),
  'shahid4u': CinemaProviderProfile(
    id: 'shahid4u',
    cardSelectors: 'a.show-card, a.show.card, a.glide_post',
    titleSelectors: 'p.title, h5.title, .title, h3, h2, a',
    episodeSelectors:
        'a[href*="episode"], a[href*="/watch/"], .episodes a[href]',
    limitation: 'تتضمن الإضافة الأصلية منطق Cookies وطلبات API/استخراج خاصة؛ هذا الموصل يستخدم HTML العام المتاح.',
  ),
  'shahidwbas': CinemaProviderProfile(
    id: 'shahidwbas',
    cardSelectors: '.caption, ul.pm-ul-browse-videos li, .row.pm-featured-cat-row, article',
    titleSelectors: '.caption h3 a, h1, h2, h3, a',
    episodeSelectors: '.ep a[href], li a[href*="episode"], a[href*="/watch/"]',
  ),
  'topcinema': CinemaProviderProfile(
    id: 'topcinema',
    cardSelectors: '.Slides--Main .Slides--Item, section.Two--Items, .Posts--List .Small--Box, .Small--Box, article',
    titleSelectors: '.Title--Box h3, h1.post-title a, h1.post-title, h2, h3, a',
    episodeSelectors:
        'a[href*="episode"], a[href*="/season/"], .episodes a[href]',
    limitation: 'قد يتطلب CloudflareKiller وطلبات GET/POST مخصصة.',
  ),
  'tuktukcima': CinemaProviderProfile(
    id: 'tuktukcima',
    cardSelectors: 'li.Small--Box, div.Block--Item, article',
    titleSelectors: '.title, h1.post-title a, h1, h2, h3, a',
    episodeSelectors:
        'a[href*="episode"], a[href*="/season/"], .episodes a[href]',
  ),
  'tuniflex-blog': CinemaProviderProfile(
    id: 'tuniflex-blog',
    cardSelectors: '.story-content, .post-body, article',
    titleSelectors: '.story-title-inline, h1.entry-title, h2, h3, a',
    episodeSelectors:
        '.post-body a[href*="episode"], a[data-embed-url], a[href*="/watch/"]',
  ),
  'tuniflix': CinemaProviderProfile(
    id: 'tuniflix',
    cardSelectors: 'article.TPost.B, .TPost.B, article',
    titleSelectors: '.Title, h1.Title, h1, h2, h3, a',
    episodeSelectors:
        '.SeasonBx .Title a[href], a[href*="episode"], a[href*="/watch/"]',
  ),
  'viu': CinemaProviderProfile(
    id: 'viu',
    cardSelectors: 'a[href*="/movies/"], a[href*="/tv/"], a[href*="/vod/"], article, .card',
    titleSelectors: 'h1, h2, h3, .title, a',
    episodeSelectors: 'a[href*="/episode/"], a[href*="/episodes/"], a[href*="/play/"], .episodes a[href]',
    limitation: 'يستخدم API/بوابة Playback ومصادقة تختلف باختلاف المنطقة؛ HTML العام لا يضمن روابط البث.',
  ),
  'vodu': CinemaProviderProfile(
    id: 'vodu',
    cardSelectors: 'div.grid a[href*="/movie/"], div.grid a[href*="/series/"], a[href*="/movie/"], a[href*="/series/"]',
    titleSelectors: 'p.truncate, h1, h2, h3, a',
    episodeSelectors: 'a[href*="episode"], a[href*="/watch/"], ul.flex a[href]',
    limitation:
        'قد تكون الخدمة مقيدة بالمنطقة أو بالشبكة حسب إشعار المصدر الأصلي.',
  ),
  'wecima': CinemaProviderProfile(
    id: 'wecima',
    cardSelectors: 'div#MainFiltar div.GridItem, div.Slides--Main div.GridItem, div.widget-body div[class*="col-"], article',
    titleSelectors: 'h2, strong, h1, h3, a',
    episodeSelectors: 'div.Seasons--Episodes a[href], div.SeasonsList a[href], div.EpisodesList a[href], a[href*="episode"]',
    limitation: 'الإضافة الأصلية تستخدم CloudflareKiller وCookie cf_clearance؛ هذا الموصل لا يتجاوز تحديات الحماية.',
  ),
  'witanime': CinemaProviderProfile(
    id: 'witanime',
    cardSelectors: 'section.mb-14 a[href], div.grid a[href*="/anime/"], div.grid a[href*="/watch/"], article',
    titleSelectors: 'h1 span[dir="ltr"], h1, h2, h3, span[dir="ltr"], a',
    episodeSelectors:
        'a[href*="/episode/"], a[href*="/watch/"], a[href*="episode"]',
    limitation:
        'قد يحتاج CookieJar أو مستخرج Videa/Mega أو اجتياز تحدي من الموقع.',
  ),
  'youtube': CinemaProviderProfile(
    id: 'youtube',
    cardSelectors: 'a#video-title, a[href*="watch?v="], ytd-video-renderer, ytd-compact-video-renderer',
    titleSelectors: '#video-title, h3, h2, a',
    episodeSelectors: 'a[href*="watch?v="], a#video-title',
    limitation: 'القائمة/البحث قد يعملان من HTML، لكن تشغيل YouTube قد يحتاج استخراج توقيع player/cipher غير مدعوم بالكامل هنا.',
  ),
};
