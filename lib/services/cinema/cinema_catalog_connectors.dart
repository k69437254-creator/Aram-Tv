import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:html/dom.dart' as dom;
import 'package:hive/hive.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:path_provider/path_provider.dart';

import 'cinema_cover_identity.dart';
import 'cloudstream_cinema_bridge.dart';
import 'cinema_models.dart';
import 'cinema_provider_profiles.dart';

enum CinemaStreamFormat { progressive, hls, dash }

/// CloudStream providers may expose provider-defined page identifiers (for example
/// `meowtv://movie/123`). These identifiers are sent only to the matching .cs3 MainAPI;
/// they are never opened in a browser or treated as media streams.
bool isAllowedCinemaWorkUrl(String rawUrl, String providerId) {
  final uri = Uri.tryParse(repairCinemaUrl(rawUrl));
  if (uri == null) return false;
  final scheme = uri.scheme.toLowerCase();
  if ((scheme == 'http' || scheme == 'https') && uri.host.isNotEmpty) {
    return true;
  }
  // Non-HTTP identifiers are provider-owned CloudStream page IDs, never
  // general URLs. Bind each custom scheme to its owning .cs3 provider.
  if (!isExperimentalCinemaProvider(providerId)) return false;
  if (!RegExp(r'^[a-z][a-z0-9+.-]*$').hasMatch(scheme)) return false;
  const blocked = <String>{
    'javascript',
    'data',
    'file',
    'content',
    'intent',
    'ftp',
    'ws',
    'wss',
    'http',
    'https',
  };
  if (blocked.contains(scheme)) return false;
  if (uri.host.isEmpty && uri.path.isEmpty) return false;
  return scheme == providerId.trim().toLowerCase();
}

class CinemaWork {
  const CinemaWork({
    required this.title,
    required this.url,
    required this.category,
    required this.providerId,
    this.posterUrl,
    this.year,
    this.rating,
    this.description = '',
    this.genres = const <String>[],
  });

  final String title;
  final String url;
  final CinemaCategory category;
  final String providerId;
  final String? posterUrl;
  final int? year;
  final double? rating;
  final String description;
  final List<String> genres;

  /// Work name only, without category/translation/season decorations.
  String get displayTitle => cleanCinemaTitle(title);

  CinemaWork copyWith({
    String? title,
    String? posterUrl,
    int? year,
    double? rating,
    String? description,
    List<String>? genres,
  }) =>
      CinemaWork(
        title: title ?? this.title,
        url: url,
        category: category,
        providerId: providerId,
        posterUrl: posterUrl ?? this.posterUrl,
        year: year ?? this.year,
        rating: rating ?? this.rating,
        description: description ?? this.description,
        genres: genres ?? this.genres,
      );

  Map<String, dynamic> toMap() => <String, dynamic>{
        'title': title,
        'url': url,
        'providerId': providerId,
        'category': category.name,
        'posterUrl': posterUrl ?? '',
        'year': year,
        'rating': rating,
        'description': description,
        'genres': genres,
      };

  static CinemaWork? tryFromMap(Map<String, dynamic> value) {
    final title = (value['title'] ?? '').toString().trim();
    final rawUrl = repairCinemaUrl((value['url'] ?? '').toString());
    final category = CinemaCategoryLabel.parse(value['category']);
    final providerId = (value['providerId'] ?? 'akwam').toString();
    if (title.isEmpty ||
        category == null ||
        !isAllowedCinemaWorkUrl(rawUrl, providerId)) {
      return null;
    }
    final rawGenres = value['genres'];
    return CinemaWork(
      title: title,
      url: rawUrl,
      category: category,
      providerId: providerId,
      posterUrl: (value['posterUrl'] ?? '').toString().trim().isEmpty
          ? null
          : value['posterUrl'].toString(),
      year: (value['year'] as num?)?.toInt(),
      rating: sanitizeCinemaRating((value['rating'] as num?)?.toDouble()),
      description: (value['description'] ?? '').toString(),
      genres: rawGenres is List
          ? rawGenres.map((item) => item.toString()).toList()
          : const <String>[],
    );
  }
}

bool _isEpisodeUrl(String url) {
  final path = (Uri.tryParse(url)?.path ?? '').toLowerCase();
  return RegExp(
    r'/(episode|episodes|watch|مشاهده|مشاهدة)(/|-|_|$)',
  ).hasMatch(path);
}

int _workOpenScore(CinemaWork work) {
  var score = 0;
  if ((work.posterUrl ?? '').trim().startsWith('http')) score += 4;
  if (!_isEpisodeUrl(work.url)) score += 3;
  if (!RegExp(r'(?:الحلقة|حلقة)\s*[-:#]?\s*\d').hasMatch(work.title)) {
    score += 2;
  }
  if (work.year != null) score += 1;
  if (sanitizeCinemaRating(work.rating) != null) score += 1;
  if (work.description.trim().isNotEmpty) score += 1;
  // Prefer the entry whose raw title needed the least cleaning.
  if (work.title.trim() == work.displayTitle) score += 1;
  return score;
}

/// Provider id of the Shabakaty (Cinemana) connector whose content lives
/// inside the cinema section and is shown/searched first.
const String shabakatyProviderId = 'cinemana';

bool isShabakatyWork(CinemaWork work) => work.providerId == shabakatyProviderId;

/// أنمي سلاير غالباً لا يعمل كما ينبغي: نتائجه في الأخير دائماً،
/// بعد شبكتي (أولوية 100% في كل الأقسام) وباقي الموصلات الشغالة.
bool isAnimeSlayerWork(CinemaWork work) => work.providerId == 'animeslayer';

/// ترويسات عرض الغلاف: بعض المصادر تحجب الربط الساخن بلا Referer.
Map<String, String>? cinemaPosterHeaders(CinemaWork? work) {
  final home = cinemaProviderById(work?.providerId)?.homeUrl;
  if (home == null || home.isEmpty) return null;
  return <String, String>{'Referer': home};
}

/// Stable ordering: Shabakaty works first, then every other source in its
/// existing order.
List<CinemaWork> prioritizeShabakatyWorks(Iterable<CinemaWork> works) {
  final shabakaty = <CinemaWork>[];
  final others = <CinemaWork>[];
  for (final work in works) {
    (isShabakatyWork(work) ? shabakaty : others).add(work);
  }
  return <CinemaWork>[...shabakaty, ...others];
}

/// نظام صحة ذكي للموصلات والمحتوى: كل نجاح/فشل فعلي (تصفح موصّل،
/// فتح تفاصيل، استخراج تشغيل، تحقق مساعد) يُسجَّل بنتيجة ووقت،
/// فيتقدم الشغال الصحيح وينزل غير الشغال لنهاية القائمة جداً في
/// السينما والبحث وترشيح المساعد. لا فحص شبكي إضافي على كل بطاقة
/// (يبطئ التصفح ويخطئ بحجب مؤقت)؛ الحكم من استعمال فعلي متراكم،
/// ويتقادم مع الوقت فلا يُحبس مصدر عاد للعمل.
class CinemaHealthRegistry {
  CinemaHealthRegistry._();

  static final Map<String, double> _workScore = <String, double>{};
  static final Map<String, double> _providerScore = <String, double>{};
  static final Map<String, DateTime> _updatedAt = <String, DateTime>{};
  static bool _loadStarted = false;
  static Box<dynamic>? _box;

  static String _workKey(CinemaWork work) => 'w|${work.providerId}|${work.url}';
  static String _providerKey(String providerId) => 'p|$providerId';

  static Future<void> ensureLoaded() async {
    if (_loadStarted) return;
    _loadStarted = true;
    try {
      _box = await Hive.openBox<dynamic>('cinema_health_v2');
      if (_box!.isEmpty) {
        // ترحيل من v1 مع تصفير نقاط شبكتي: مهلة المحمّل القديمة
        // (6 ثوانٍ) كانت تقطع جلبه فتُسجَّل فشلاً وتدفنه آخر
        // القائمة؛ نقاطه القديمة غير عادلة فلا تُرحَّل أبداً.
        final legacy = await Hive.openBox<dynamic>('cinema_health_v1');
        for (final key in legacy.keys) {
          final name = key.toString();
          if (name == 'p|$shabakatyProviderId' ||
              name.startsWith('w|$shabakatyProviderId|')) {
            continue;
          }
          await _box!.put(key, legacy.get(key));
        }
      }
      for (final key in _box!.keys) {
        final value = _box!.get(key);
        if (value is! Map) continue;
        final score = (value['s'] as num?)?.toDouble();
        final at = DateTime.tryParse('${value['t'] ?? ''}');
        if (score == null || at == null) continue;
        if (DateTime.now().difference(at) > const Duration(days: 14)) {
          continue;
        }
        final name = key.toString();
        (name.startsWith('p|') ? _providerScore : _workScore)[name] = score;
        _updatedAt[name] = at;
      }
    } catch (_) {
      // الصحة تحسين ترتيب؛ غياب التخزين لا يعطّل السينما.
    }
  }

  static void _record(Map<String, double> map, String key, double delta) {
    final now = DateTime.now();
    final last = _updatedAt[key];
    var score = map[key] ?? 0;
    if (last != null) {
      final days = now.difference(last).inHours / 24;
      // تقادم: نصف الوزن كل 3 أيام تقريباً.
      score *= days <= 0 ? 1 : (1 / (1 + days / 3));
    }
    score = (score + delta).clamp(-6, 6).toDouble();
    map[key] = score;
    _updatedAt[key] = now;
    // الحفظ فقط إن كان الصندوق مفتوحاً من ensureLoaded؛ فتحه هنا
    // قبل تهيئة Hive يرمي خطأ غير مُعالج داخل Hive نفسه.
    final box = _box;
    if (box != null) {
      unawaited(() async {
        try {
          await box.put(key, <String, dynamic>{
            's': score,
            't': now.toIso8601String(),
          });
        } catch (_) {}
      }());
    }
  }

  static void recordProvider(String providerId, {required bool success}) {
    // شبكتي مستثنى من عقوبة الصحة: أولويته 100% في كل الأقسام،
    // وفشل جلب مؤقت (شبكة/مهلة) لا يدفن مصدره آخر القائمة.
    if (providerId == shabakatyProviderId && !success) return;
    _record(_providerScore, _providerKey(providerId), success ? 1 : -1.5);
  }

  static void recordWork(CinemaWork work, {required bool success}) {
    _record(_workScore, _workKey(work), success ? 2 : -2.5);
    if (work.providerId == shabakatyProviderId && !success) return;
    _record(
        _providerScore, _providerKey(work.providerId), success ? 0.5 : -0.5);
  }

  /// 0 شغال مثبت، 1 غير معروف بعد، 2 غير شغال (آخر القائمة جداً).
  static int tierOf(CinemaWork work) {
    final workScore = _workScore[_workKey(work)] ?? 0;
    if (workScore <= -2) return 2;
    if (workScore >= 2) return 0;
    if (isShabakatyWork(work)) return 1;
    final providerScore = _providerScore[_providerKey(work.providerId)] ?? 0;
    if (providerScore <= -3) return 2;
    if (providerScore >= 2) return 0;
    return 1;
  }

  static double scoreOf(CinemaWork work) =>
      (_workScore[_workKey(work)] ?? 0) * 2 +
      (_providerScore[_providerKey(work.providerId)] ?? 0);

  /// للاختبارات فقط.
  static void resetForTest() {
    _workScore.clear();
    _providerScore.clear();
    _updatedAt.clear();
  }
}

/// أسماء حقيقية متعلَّمة من صفحة تفاصيل العمل نفسها: بطاقة عنوانها
/// وهمي («البرامج الآسيوية 2025») واسمها الحقيقي داخلها
/// («مجرد مكياج JUST MAKEUP») تُحفظ هنا بمفتاح مصدرها ورابطها،
/// فتظهر باسمها الحقيقي في كل قائمة وبحث بعدها، وتبقى محفوظة
/// بين الجلسات. لا يُتعلَّم إلا اسم حقيقي غير عام مختلف عن البطاقة.
class CinemaLearnedTitles {
  CinemaLearnedTitles._();

  static final Map<String, String> _titles = <String, String>{};
  static final Set<String> _attempted = <String>{};
  static bool _loadStarted = false;
  static Box<dynamic>? _box;

  static String _key(CinemaWork work) => '${work.providerId}|${work.url}';

  static Future<void> ensureLoaded() async {
    if (_loadStarted) return;
    _loadStarted = true;
    try {
      // تهيئة صريحة قبل الفتح: فتح صندوق قبل تهيئة Hive يرمي
      // خطأ غير متزامن يهرب من الحارس.
      final dir = await getApplicationDocumentsDirectory();
      Hive.init(dir.path);
      _box = await Hive.openBox<dynamic>('cinema_learned_titles_v1');
      for (final key in _box!.keys) {
        final value = _box!.get(key);
        if (value is String && value.trim().isNotEmpty) {
          _titles[key.toString()] = value.trim();
        }
      }
    } catch (_) {
      // التعلم تحسين عرض؛ غياب التخزين لا يعطّل السينما.
    }
  }

  static String? titleFor(CinemaWork work) => _titles[_key(work)];

  /// يسجل الاسم الحقيقي من التفاصيل إن كانت بطاقة العمل وهمية
  /// العنوان والاسم الوارد حقيقياً. يعيد الاسم المسجل أو null.
  static String? record(CinemaWork work, String realTitle) {
    final candidate = cleanCinemaTitle(realTitle).trim();
    if (candidate.length < 2 ||
        isGenericCinemaCollectionTitle(candidate) ||
        !isGenericCinemaCollectionTitle(work.displayTitle)) {
      return null;
    }
    _titles[_key(work)] = candidate;
    try {
      _box?.put(_key(work), candidate);
    } catch (_) {}
    return candidate;
  }

  /// هل جُرّب إثراء هذه البطاقة في هذه الجلسة؟ يمنع إعادة جلب
  /// تفاصيل البطاقة نفسها عند كل تمرير/تحديث.
  static bool markAttempted(CinemaWork work) => _attempted.add(_key(work));

  /// للاختبارات فقط.
  static void resetForTest() {
    _titles.clear();
    _attempted.clear();
  }
}

/// اسم العمل الذكي: العنوان الحقيقي المتعلَّم من تفاصيله، أو من
/// الغلاف/النبذة/الرابط حين يكون عنوان البطاقة اسم مجموعة عاماً
/// («الأفلام اليابانية 2026»، «البرامج الآسيوية») لا اسم المحتوى،
/// مع إبقاء العنوان الأصلي إن لم يثبت بديل.
String smartCinemaWorkTitle(CinemaWork work) {
  final title = work.displayTitle;
  if (!isGenericCinemaCollectionTitle(title)) return title;
  final learned = CinemaLearnedTitles.titleFor(work);
  if (learned != null && learned.isNotEmpty) return learned;
  for (final candidate in <String>[
    workTitleFromDescription(work.description),
    workTitleFromUrl(work.url),
    workTitleFromPosterUrl(work.posterUrl),
  ]) {
    if (candidate.length >= 2 && !isGenericCinemaCollectionTitle(candidate)) {
      return candidate;
    }
  }
  return title;
}

/// إثراء خلفي محدود للبطاقات وهمية العنوان المعروضة: يجلب تفاصيل
/// عدد صغير منها (الأولى في القائمة) بتزامن منخفض، ويتعلم اسمها
/// الحقيقي من داخلها، ثم يبلّغ الواجهة بالبطاقات المصححة لتحدّث
/// عرضها دون إعادة جلب القائمة. بطاقة واحدة لكل عمل في الجلسة،
/// ومهلة قصيرة، فلا يبطئ التصفح ولا يزاحم التشغيل.
Future<void> enrichGenericCinemaTitles(
  List<CinemaWork> works, {
  required void Function(Map<String, String> correctedByUrl) onCorrected,
  int limit = 9,
  Future<CinemaDetails> Function(CinemaWork work)? fetchDetails,
}) async {
  await CinemaLearnedTitles.ensureLoaded();
  final targets = <CinemaWork>[];
  for (final work in works) {
    if (targets.length >= limit) break;
    if (!isGenericCinemaCollectionTitle(work.displayTitle)) continue;
    if (smartCinemaWorkTitle(work) != work.displayTitle) continue;
    if (!CinemaLearnedTitles.markAttempted(work)) continue;
    targets.add(work);
  }
  if (targets.isEmpty) return;
  final corrected = <String, String>{};
  var next = 0;
  Future<void> worker() async {
    while (next < targets.length) {
      final work = targets[next++];
      try {
        final details = fetchDetails != null
            ? await fetchDetails(work)
            : await _fetchWorkDetailsForTitle(work);
        final learned = details == null
            ? null
            : CinemaLearnedTitles.record(work, details.title);
        if (learned != null) corrected[work.url] = learned;
      } catch (_) {
        // بطاقة بلا اسم مثبت تبقى كما هي؛ لا خطأ يصل المستخدم.
      }
    }
  }

  await Future.wait(<Future<void>>[
    for (var i = 0; i < (targets.length < 3 ? targets.length : 3); i++)
      worker(),
  ]);
  if (corrected.isNotEmpty) onCorrected(corrected);
}

Future<CinemaDetails?> _fetchWorkDetailsForTitle(CinemaWork work) async {
  if (isExperimentalCinemaProvider(work.providerId)) {
    return CloudStreamCinemaBridge.loadDetails(work: work)
        .timeout(const Duration(seconds: 10), onTimeout: () => null);
  }
  final connector = CinemaCatalogConnectors.forWork(work);
  if (connector == null) return null;
  return connector.details(work).timeout(const Duration(seconds: 8),
      onTimeout: () => throw TimeoutException('title'));
}

/// أولوية شبكتي 100% في كل الأقسام (أفلام/مسلسلات/أنمي) والبحث:
/// كل محتواه أولاً قبل أي مصدر آخر وقبل طبقات الصحة، فلا يدفنه
/// نظام الصحة مهما كانت نقاط غيره. داخل كتلة شبكتي نفسها يتقدم
/// الشغال المثبت ويتأخر عمله المكسور بعينه، ثم بقية المصادر
/// بطبقات الصحة (شغال مثبت ← غير معروف ← غير شغال آخراً جداً)،
/// وأنمي سلاير أخيراً جداً في الأنمي.
List<CinemaWork> orderCinemaWorks(
  Iterable<CinemaWork> works, {
  CinemaCategory? category,
}) {
  final shabakatyTiers = <int, List<CinemaWork>>{0: [], 1: [], 2: []};
  final tiers = <int, List<CinemaWork>>{0: [], 1: [], 2: []};
  final slayerLast = <CinemaWork>[];
  for (final work in works) {
    if (category == CinemaCategory.anime && isAnimeSlayerWork(work)) {
      slayerLast.add(work);
      continue;
    }
    final tier = CinemaHealthRegistry.tierOf(work);
    (isShabakatyWork(work) ? shabakatyTiers : tiers)[tier]!.add(work);
  }
  return <CinemaWork>[
    for (final tier in const [0, 1, 2]) ...shabakatyTiers[tier]!,
    for (final tier in const [0, 1, 2]) ...tiers[tier]!,
    ...slayerLast,
  ];
}

/// نقاء الأقسام بعلامات صريحة في العنوان/الرابط: الأنمي لا يقبل
/// مسلسل/فيلم/برنامج بلا علامة أنمي، والمسلسلات ترفض الأنمي/الكرتون،
/// والأفلام ترفض الحلقات والمسلسلات والأنمي.
bool cinemaWorkMatchesCategory(CinemaWork work, CinemaCategory category) {
  final title = work.title;
  final path = (Uri.tryParse(work.url)?.path ?? '').toLowerCase();
  final animeMark = title.contains('انمي') ||
      title.contains('أنمي') ||
      path.contains('anime');
  final cartoonMark = title.contains('كرتون') || title.contains('كارتون');
  final seriesMark = title.contains('مسلسل') ||
      path.contains('/series') ||
      path.contains('/show');
  final movieMark = title.contains('فيلم') || path.contains('/movie');
  final episodeMark = _isEpisodeUrl(work.url) ||
      RegExp(r'(?:الحلقة|حلقة)\s*[-:#]?\s*\d').hasMatch(title);
  switch (category) {
    case CinemaCategory.anime:
      if (animeMark || cartoonMark) return true;
      return !seriesMark && !movieMark && !title.contains('برنامج');
    case CinemaCategory.series:
      if (animeMark || cartoonMark) return false;
      return true;
    case CinemaCategory.movie:
      if (animeMark || cartoonMark || seriesMark || episodeMark) return false;
      return true;
    case CinemaCategory.cartoon:
    case CinemaCategory.asianDrama:
      return true;
  }
}

/// Removes blocked warning cards, merges episode/season duplicates of the
/// same work (cleaned title + provider + category) into a single entry that
/// is the best one to open, and sanitises ratings. Shabakaty works come
/// first; the relative order inside each source group is preserved.
List<CinemaWork> cleanCinemaWorks(Iterable<CinemaWork> works,
    {CinemaCategory? category}) {
  final groups = <String, List<CinemaWork>>{};
  final order = <String>[];
  final seenUrls = <String>{};
  // A poster reused by many different titles is the source logo/ad
  // banner, not a real cover: strip it so the poster resolver can
  // fetch the work's real cover instead of showing the logo.
  final posterUse = <String, Set<String>>{};
  for (final work in works) {
    final poster = (work.posterUrl ?? '').trim();
    if (poster.isEmpty) continue;
    posterUse
        .putIfAbsent(poster, () => <String>{})
        .add(cinemaTitleGroupKey(work.title));
  }
  final logoPosters = <String>{
    for (final entry in posterUse.entries)
      if (entry.value.length >= 3) entry.key,
  };
  for (final rawWork in works) {
    if (isBlockedCinemaTitle(rawWork.title) ||
        isFakeCinemaTitle(rawWork.title)) {
      continue;
    }
    if (category != null && !cinemaWorkMatchesCategory(rawWork, category)) {
      continue;
    }
    // بطاقة حلقة عارية («الحلقة 10»): اسم عملها من رابطها، فتندمج
    // حلقات العمل الواحد في بطاقة العمل الأصلي بغلافها بدل التبعثر.
    // ما لا اسم له في عنوانه ولا رابطه ليس عملاً فيُترك.
    var work = rawWork;
    if (isBareEpisodeTitle(work.title)) {
      final derived = workTitleFromUrl(work.url);
      if (derived.isEmpty) continue;
      work = work.copyWith(title: derived);
    }
    work = CinemaWork(
      title: work.title,
      url: repairCinemaUrl(work.url),
      category: work.category,
      providerId: work.providerId,
      posterUrl:
          work.posterUrl == null ? null : repairCinemaUrl(work.posterUrl!),
      year: work.year,
      rating: work.rating,
      description: work.description,
      genres: work.genres,
    );
    if (!seenUrls.add(work.url)) continue;
    final key = '${work.providerId}|${work.category.name}|'
        '${cinemaTitleGroupKey(work.title)}';
    if (!groups.containsKey(key)) order.add(key);
    groups.putIfAbsent(key, () => <CinemaWork>[]).add(work);
  }
  final output = <CinemaWork>[];
  for (final key in order) {
    final group = groups[key]!;
    final sorted = <CinemaWork>[...group]
      ..sort((a, b) => _workOpenScore(b).compareTo(_workOpenScore(a)));
    final best = sorted.first;
    String? poster = (best.posterUrl ?? '').trim().isEmpty ||
            logoPosters.contains(best.posterUrl!.trim()) ||
            _looksLikePlaceholderImage(best.posterUrl!)
        ? null
        : best.posterUrl;
    int? year = best.year;
    double? rating = sanitizeCinemaRating(best.rating);
    var description = best.description;
    var genres = best.genres;
    for (final other in sorted.skip(1)) {
      poster ??= (other.posterUrl ?? '').trim().isEmpty ||
              logoPosters.contains(other.posterUrl!.trim()) ||
              _looksLikePlaceholderImage(other.posterUrl!)
          ? null
          : other.posterUrl;
      year ??= other.year;
      rating ??= sanitizeCinemaRating(other.rating);
      if (description.trim().isEmpty) description = other.description;
      if (genres.isEmpty) genres = other.genres;
    }
    output.add(
      CinemaWork(
        title: smartCinemaWorkTitle(
          best.copyWith(description: description, posterUrl: poster),
        ),
        url: best.url,
        category: best.category,
        providerId: best.providerId,
        posterUrl: poster,
        year: year,
        rating: rating,
        description: description,
        genres: genres,
      ),
    );
  }
  return orderCinemaWorks(output, category: category);
}

bool _looksLikePlaceholderImage(String raw) {
  final value = raw.trim().toLowerCase();
  if (value.isEmpty || value.startsWith('data:image')) return true;
  return value.contains('placeholder') ||
      value.contains('blank.') ||
      value.contains('no-image') ||
      value.contains('noimage') ||
      value.contains('default-thumb') ||
      value.contains('transparent') ||
      value.contains('lazy.') ||
      value.contains('default.jpg') ||
      value.contains('1x1') ||
      value.contains('pixel') ||
      value.endsWith('logo.png') ||
      value.contains('/logo') ||
      value.contains('banner') ||
      value.contains('/ads/') ||
      value.contains('advert') ||
      value.contains('spinner') ||
      value.contains('loading.gif');
}

String _bestFromSrcset(String srcset) {
  var best = '';
  var bestWidth = -1;
  for (final part in srcset.split(',')) {
    final bits = part.trim().split(RegExp(r'\s+'));
    if (bits.isEmpty || bits.first.isEmpty) continue;
    var width = 0;
    if (bits.length > 1) {
      width = int.tryParse(bits[1].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
    }
    if (width >= bestWidth) {
      bestWidth = width;
      best = bits.first;
    }
  }
  return best;
}

String _backgroundImageUrl(String style) {
  final match = RegExp(
    r'''background(?:-image)?\s*:\s*url\(\s*['"]?([^'")]+)['"]?\s*\)''',
    caseSensitive: false,
  ).firstMatch(style);
  return (match?.group(1) ?? '').trim();
}

/// Extracts a poster from a card/page element, covering lazy-load
/// attributes, srcset and CSS background images (MyCima-style cards keep
/// the poster in a `span` background, with no `img` at all).
String extractCinemaPosterUrl(dom.Element element, Uri base) {
  final candidates = <String>[];
  void add(String? raw) {
    final value = (raw ?? '').trim();
    if (value.isNotEmpty && !_looksLikePlaceholderImage(value)) {
      candidates.add(value);
    }
  }

  for (final meta in element.querySelectorAll(
    'meta[property="og:image"], meta[name="twitter:image"]',
  )) {
    add(meta.attributes['content']);
  }
  final images = <dom.Element>[
    if ((element.localName ?? '').toLowerCase() == 'img') element,
    ...element.querySelectorAll('img'),
  ];
  for (final image in images) {
    for (final attr in const <String>[
      'data-src',
      'data-lazy-src',
      'data-original',
      'data-image',
      'data-poster',
      'data-bg',
      'data-background',
    ]) {
      add(image.attributes[attr]);
    }
    add(_bestFromSrcset(image.attributes['data-srcset'] ?? ''));
    add(_bestFromSrcset(image.attributes['srcset'] ?? ''));
    add(image.attributes['src']);
  }
  // CSS background posters on the card or any descendant.
  final styled = <dom.Element>[element, ...element.querySelectorAll('*')];
  for (final node in styled) {
    add(_backgroundImageUrl(node.attributes['style'] ?? ''));
    add(node.attributes['data-bg']);
    add(node.attributes['data-background']);
    add(node.attributes['data-poster']);
  }
  if (candidates.isEmpty) return '';
  final raw = candidates.first;
  final parsed = Uri.tryParse(raw);
  if (parsed == null) return '';
  final absolute = parsed.hasScheme ? parsed : base.resolveUri(parsed);
  if (absolute.scheme != 'http' && absolute.scheme != 'https') return '';
  return absolute.toString();
}

/// Runtime poster fallback for works whose source exposes no cover:
/// first the work page itself (og:image / page poster), then a general
/// web image search by title. Results (including failures) are cached
/// persistently and in-flight requests are de-duplicated, so the UI
/// never hammers the network and never breaks on failure.
class CinemaPosterResolver {
  CinemaPosterResolver._();

  static const String _boxName = 'cinema_poster_cache_v3';
  static final Map<String, Future<String?>> _inFlight =
      <String, Future<String?>>{};
  static final Map<String, String?> _memory = <String, String?>{};
  static int _active = 0;
  static final List<Completer<void>> _waiters = <Completer<void>>[];

  static String _key(CinemaWork work) =>
      '${work.providerId}|${work.category.name}|'
      '${cinemaTitleGroupKey(work.title)}';

  static Future<String?> resolve(CinemaWork work) {
    final key = _key(work);
    if (_memory.containsKey(key)) return Future<String?>.value(_memory[key]);
    final existing = _inFlight[key];
    if (existing != null) return existing;
    final future = _resolve(key, work);
    _inFlight[key] = future;
    return future.whenComplete(() => _inFlight.remove(key));
  }

  static Future<void> _acquire() async {
    if (_active < 4) {
      _active++;
      return;
    }
    final waiter = Completer<void>();
    _waiters.add(waiter);
    await waiter.future;
    _active++;
  }

  static void _release() {
    _active--;
    if (_waiters.isNotEmpty && _active < 4) {
      _waiters.removeAt(0).complete();
    }
  }

  static Future<Box<dynamic>?> _box() async {
    try {
      if (!Hive.isBoxOpen(_boxName)) {
        final dir = await getApplicationDocumentsDirectory();
        Hive.init(dir.path);
        await Hive.openBox<dynamic>(_boxName);
      }
      return Hive.box<dynamic>(_boxName);
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _resolve(String key, CinemaWork work) async {
    final box = await _box();
    try {
      final cached = box?.get(key);
      if (cached is Map) {
        final url = (cached['url'] ?? '').toString();
        final at = (cached['at'] as num?)?.toInt() ?? 0;
        final fresh = DateTime.now().millisecondsSinceEpoch - at <
            const Duration(days: 30).inMilliseconds;
        if (url.startsWith('http') && fresh) {
          _memory[key] = url;
          return url;
        }
        final negativeFresh = DateTime.now().millisecondsSinceEpoch - at <
            const Duration(hours: 12).inMilliseconds;
        if (url.isEmpty && negativeFresh) {
          _memory[key] = null;
          return null;
        }
      }
    } catch (_) {}
    await _acquire();
    try {
      final found = await _fetchPoster(work);
      // سقف ذاكرة: لا نمو بلا حد مع تصفح طويل.
      if (_memory.length >= 400) _memory.remove(_memory.keys.first);
      _memory[key] = found;
      try {
        await box?.put(key, <String, dynamic>{
          'url': found ?? '',
          'at': DateTime.now().millisecondsSinceEpoch,
        });
      } catch (_) {}
      return found;
    } catch (_) {
      _memory[key] = null;
      return null;
    } finally {
      _release();
    }
  }

  /// بوابة ترشيد لطلبات مصادر الأغلفة الخارجية: طلب واحد كل
  /// 250ms على الأكثر مهما كثرت البطاقات بلا غلاف، فوق سيمافور
  /// التوازي القائم ودمج الطلبات المتطابقة والكاش الدائم.
  static Future<void> _apiGate = Future<void>.value();
  static DateTime? _lastApiCallAt;

  static Future<T> _throttledApi<T>(Future<T> Function() call) {
    final completer = Completer<T>();
    _apiGate = _apiGate.then((_) async {
      final last = _lastApiCallAt;
      if (last != null) {
        final wait =
            const Duration(milliseconds: 250) - DateTime.now().difference(last);
        if (wait > Duration.zero) await Future<void>.delayed(wait);
      }
      _lastApiCallAt = DateTime.now();
      try {
        completer.complete(await call());
      } catch (error, stack) {
        completer.completeError(error, stack);
      }
    });
    return completer.future;
  }

  static Future<String?> _fetchPoster(CinemaWork work) async {
    const headers = <String, String>{
      'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
              '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
      'Accept': 'text/html,application/xhtml+xml',
    };
    // 1) صفحة العمل نفسها: og:image/twitter:image فقط، لا أول صورة
    // في الصفحة (قد تكون عملاً مقترحاً أو شعاراً).
    try {
      final uri = Uri.tryParse(work.url);
      if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
        final body = await _get(uri, headers);
        if (body != null) {
          final document = html_parser.parse(body);
          for (final meta in document.querySelectorAll(
            'meta[property="og:image"], meta[name="twitter:image"]',
          )) {
            final raw = (meta.attributes['content'] ?? '').trim();
            if (raw.isEmpty || _looksLikePlaceholderImage(raw)) continue;
            final parsed = Uri.tryParse(raw);
            final absolute = parsed == null
                ? null
                : (parsed.hasScheme ? parsed : uri.resolveUri(parsed));
            if (absolute != null &&
                (absolute.scheme == 'http' || absolute.scheme == 'https')) {
              return absolute.toString();
            }
          }
        }
      }
    } catch (_) {}
    // 2) مصادر مفتوحة بلا مفتاح مع تحقق هوية عنوان+سنة، لكل
    // الفئات (الأفلام كانت بلا أي مصدر خارجي) وبالتوازي، فحجب
    // مصدر واحد من شبكة ما لا يترك البطاقة بلا غلاف. العنوان
    // العربي وحده يُبحث في ويكيبيديا العربية بتحقق الهوية نفسه.
    final title = work.displayTitle;
    final latinTitle = RegExp(r'[A-Za-z]{3,}').hasMatch(title)
        ? title
        : (RegExp(r'[A-Za-z]{3,}').hasMatch(work.title)
            ? cleanCinemaTitle(
                work.title.replaceAll(RegExp(r"[^A-Za-z0-9 :-']"), ' '),
              )
            : '');
    try {
      final searches = <Future<List<CinemaCoverCandidate>>>[
        _wikipediaCoverCandidates(title),
        if (latinTitle.isNotEmpty) ...<Future<List<CinemaCoverCandidate>>>[
          switch (work.category) {
            CinemaCategory.anime ||
            CinemaCategory.cartoon =>
              _animeCoverCandidates(latinTitle),
            CinemaCategory.series ||
            CinemaCategory.asianDrama =>
              _seriesCoverCandidates(latinTitle),
            CinemaCategory.movie => Future<List<CinemaCoverCandidate>>.value(
                const <CinemaCoverCandidate>[],
              ),
          },
          _itunesCoverCandidates(latinTitle, work.category),
          if (latinTitle != title) _wikipediaCoverCandidates(latinTitle),
        ],
      ];
      final results = await Future.wait(
        searches.map(
          (future) => future.catchError(
            (_) => const <CinemaCoverCandidate>[],
          ),
        ),
      );
      final candidates = results.expand((rows) => rows).toList();
      for (final queryTitle in <String>{title, latinTitle}) {
        if (queryTitle.isEmpty) continue;
        final picked = pickVerifiedCover(
          title: queryTitle,
          // سنة تساوي السنة الحالية على بطاقة حلقية هي سنة النشر
          // لا سنة العمل، فلا ترفض غلاف العمل الأصلي الأقدم.
          year: work.year == DateTime.now().year ? null : work.year,
          candidates: candidates,
        );
        if (picked != null) return picked.imageUrl;
      }
    } catch (_) {}
    return null;
  }

  /// Kitsu العام للأنمي بلا مفتاح، بديل ثالث عند حجب AniList/Jikan.
  static Future<List<CinemaCoverCandidate>> _kitsuCoverCandidates(
    String title,
  ) {
    return _throttledApi(() async {
      final uri = Uri.parse('https://kitsu.io/api/edge/anime').replace(
        queryParameters: <String, String>{
          'filter[text]': title,
          'page[limit]': '5',
        },
      );
      final body = await _get(uri, const <String, String>{
        'Accept': 'application/vnd.api+json',
      });
      final decoded = body == null ? null : jsonDecode(body);
      final data = decoded is Map ? decoded['data'] : null;
      if (data is! List) return const <CinemaCoverCandidate>[];
      return data.whereType<Map>().map((row) {
        final attrs = row['attributes'] is Map
            ? row['attributes'] as Map
            : const <String, dynamic>{};
        final titles = attrs['titles'] is Map
            ? (attrs['titles'] as Map).values
            : const <dynamic>[];
        final poster = attrs['posterImage'] is Map
            ? attrs['posterImage'] as Map
            : const <String, dynamic>{};
        final start = (attrs['startDate'] ?? '').toString();
        return CinemaCoverCandidate(
          titles: <String>[
            for (final name in <dynamic>[attrs['canonicalTitle'], ...titles])
              if (name != null && name.toString().trim().isNotEmpty)
                name.toString(),
          ],
          imageUrl: (poster['large'] ?? poster['original'] ?? '').toString(),
          year: start.length >= 4 ? int.tryParse(start.substring(0, 4)) : null,
        );
      }).toList(growable: false);
    }).catchError((_) => const <CinemaCoverCandidate>[]);
  }

  /// iTunes Search العام بلا مفتاح للأفلام والمسلسلات والأنمي؛
  /// artworkUrl100 تُرفع إلى 600x600.
  static Future<List<CinemaCoverCandidate>> _itunesCoverCandidates(
    String title,
    CinemaCategory category,
  ) {
    return _throttledApi(() async {
      final entity = switch (category) {
        CinemaCategory.movie => 'movie',
        CinemaCategory.series ||
        CinemaCategory.asianDrama ||
        CinemaCategory.anime ||
        CinemaCategory.cartoon =>
          'tvSeason',
      };
      final uri = Uri.parse('https://itunes.apple.com/search').replace(
        queryParameters: <String, String>{
          'term': title,
          'entity': entity,
          'limit': '5',
        },
      );
      final body = await _get(uri, const <String, String>{
        'Accept': 'application/json',
      });
      final decoded = body == null ? null : jsonDecode(body);
      final results = decoded is Map ? decoded['results'] : null;
      if (results is! List) return const <CinemaCoverCandidate>[];
      return results.whereType<Map>().map((row) {
        final artwork = (row['artworkUrl100'] ?? '').toString().replaceAll(
              '100x100',
              '600x600',
            );
        final release = (row['releaseDate'] ?? '').toString();
        final collection = (row['collectionName'] ?? '').toString();
        return CinemaCoverCandidate(
          titles: <String>[
            (row['trackName'] ?? '').toString(),
            collection.replaceAll(
              RegExp(r',?\s*Season\s+\d+$', caseSensitive: false),
              '',
            ),
          ].where((name) => name.trim().isNotEmpty).toList(),
          imageUrl: artwork,
          year: release.length >= 4
              ? int.tryParse(release.substring(0, 4))
              : null,
        );
      }).toList(growable: false);
    }).catchError((_) => const <CinemaCoverCandidate>[]);
  }

  /// ويكيبيديا (عربية للعنوان العربي، إنجليزية للاتيني) بصور
  /// الصفحات، بتحقق هوية العنوان نفسه.
  static Future<List<CinemaCoverCandidate>> _wikipediaCoverCandidates(
    String title,
  ) {
    return _throttledApi(() async {
      final lang = RegExp(r'[\u0600-\u06FF]').hasMatch(title) ? 'ar' : 'en';
      final uri = Uri.parse('https://$lang.wikipedia.org/w/api.php').replace(
        queryParameters: <String, String>{
          'action': 'query',
          'generator': 'search',
          'gsrsearch': title,
          'gsrlimit': '5',
          'prop': 'pageimages|extracts',
          'piprop': 'original',
          'exintro': '1',
          'explaintext': '1',
          'exchars': '120',
          'format': 'json',
        },
      );
      final body = await _get(uri, const <String, String>{
        'Accept': 'application/json',
      });
      final decoded = body == null ? null : jsonDecode(body);
      final pages =
          decoded is Map ? ((decoded['query'] as Map?)?['pages']) : null;
      if (pages is! Map) return const <CinemaCoverCandidate>[];
      return pages.values.whereType<Map>().map((row) {
        final original = row['original'] is Map
            ? row['original'] as Map
            : const <String, dynamic>{};
        final extract = (row['extract'] ?? '').toString();
        final yearMatch = RegExp(r'\b(19|20)\d{2}\b').firstMatch(extract);
        return CinemaCoverCandidate(
          titles: <String>[(row['title'] ?? '').toString()],
          imageUrl: (original['source'] ?? '').toString(),
          year: yearMatch == null ? null : int.tryParse(yearMatch.group(0)!),
        );
      }).toList(growable: false);
    }).catchError((_) => const <CinemaCoverCandidate>[]);
  }

  /// AniList GraphQL العام أولاً ثم Jikan/MyAnimeList، كلاهما بلا
  /// مفتاح. الفشل/الحجب من شبكة ما يعني لا غلاف، لا صورة عشوائية.
  static Future<List<CinemaCoverCandidate>> _animeCoverCandidates(
    String title,
  ) async {
    final aniList = await _throttledApi(() async {
      final body = await _postJson(
        Uri.parse('https://graphql.anilist.co'),
        jsonEncode(<String, dynamic>{
          'query': 'query(\$s:String){Page(perPage:5){media(search:\$s,'
              'type:ANIME){title{romaji english native} synonyms '
              'seasonYear coverImage{extraLarge large}}}}',
          'variables': <String, String>{'s': title},
        }),
      );
      final decoded = body == null ? null : jsonDecode(body);
      final media = decoded is Map
          ? (((decoded['data'] as Map?)?['Page'] as Map?)?['media'])
          : null;
      if (media is! List) return const <CinemaCoverCandidate>[];
      return media.whereType<Map>().map((row) {
        final titles = row['title'] is Map
            ? (row['title'] as Map).values
            : const <dynamic>[];
        final synonyms = row['synonyms'] is List
            ? row['synonyms'] as List
            : const <dynamic>[];
        final cover = row['coverImage'] is Map
            ? row['coverImage'] as Map
            : const <String, dynamic>{};
        return CinemaCoverCandidate(
          titles: <String>[
            for (final name in <dynamic>[...titles, ...synonyms])
              if (name != null && name.toString().trim().isNotEmpty)
                name.toString(),
          ],
          imageUrl: (cover['extraLarge'] ?? cover['large'] ?? '').toString(),
          year: (row['seasonYear'] as num?)?.toInt(),
        );
      }).toList(growable: false);
    }).catchError((_) => const <CinemaCoverCandidate>[]);
    if (aniList.isNotEmpty) return aniList;
    final kitsu = await _kitsuCoverCandidates(title);
    if (kitsu.isNotEmpty) return kitsu;
    return _throttledApi(() async {
      final uri = Uri.parse('https://api.jikan.moe/v4/anime').replace(
        queryParameters: <String, String>{
          'q': title,
          'limit': '5',
          'sfw': 'true',
        },
      );
      final body = await _get(uri, const <String, String>{
        'Accept': 'application/json',
      });
      final decoded = body == null ? null : jsonDecode(body);
      final data = decoded is Map ? decoded['data'] : null;
      if (data is! List) return const <CinemaCoverCandidate>[];
      return data.whereType<Map>().map((row) {
        final images = row['images'] is Map
            ? ((row['images'] as Map)['jpg'] as Map? ?? const {})
            : const <String, dynamic>{};
        final airedYear = row['aired'] is Map
            ? ((((row['aired'] as Map)['prop'] as Map?)?['from']
                    as Map?)?['year'] as num?)
                ?.toInt()
            : null;
        return CinemaCoverCandidate(
          titles: <String>[
            for (final name in <dynamic>[
              row['title'],
              row['title_english'],
              row['title_japanese'],
              ...(row['title_synonyms'] is List
                  ? row['title_synonyms'] as List
                  : const <dynamic>[]),
            ])
              if (name != null && name.toString().trim().isNotEmpty)
                name.toString(),
          ],
          imageUrl: (images['large_image_url'] ?? images['image_url'] ?? '')
              .toString(),
          year: (row['year'] as num?)?.toInt() ?? airedYear,
        );
      }).toList(growable: false);
    }).catchError((_) => const <CinemaCoverCandidate>[]);
  }

  /// TVMaze العام للمسلسلات، بلا مفتاح.
  static Future<List<CinemaCoverCandidate>> _seriesCoverCandidates(
    String title,
  ) {
    return _throttledApi(() async {
      final uri = Uri.parse('https://api.tvmaze.com/search/shows').replace(
        queryParameters: <String, String>{'q': title},
      );
      final body = await _get(uri, const <String, String>{
        'Accept': 'application/json',
      });
      final decoded = body == null ? null : jsonDecode(body);
      if (decoded is! List) return const <CinemaCoverCandidate>[];
      return decoded.whereType<Map>().map((row) {
        final show =
            row['show'] is Map ? row['show'] as Map : const <String, dynamic>{};
        final image = show['image'] is Map
            ? show['image'] as Map
            : const <String, dynamic>{};
        final premiered = (show['premiered'] ?? '').toString();
        return CinemaCoverCandidate(
          titles: <String>[(show['name'] ?? '').toString()],
          imageUrl: (image['original'] ?? image['medium'] ?? '').toString(),
          year: premiered.length >= 4
              ? int.tryParse(premiered.substring(0, 4))
              : null,
        );
      }).toList(growable: false);
    }).catchError((_) => const <CinemaCoverCandidate>[]);
  }

  static Future<String?> _postJson(Uri uri, String payload) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.postUrl(uri).timeout(
            const Duration(seconds: 10),
          );
      request.headers.set(HttpHeaders.contentTypeHeader, 'application/json');
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.write(payload);
      final response = await request.close().timeout(
            const Duration(seconds: 12),
          );
      if (response.statusCode < 200 || response.statusCode >= 400) {
        await response.drain<void>();
        return null;
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(
        const Duration(seconds: 12),
      )) {
        bytes.addAll(chunk);
        if (bytes.length > 1500000) break;
      }
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      client.close(force: true);
    }
  }

  static Future<String?> _get(Uri uri, Map<String, String> headers) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(uri).timeout(
            const Duration(seconds: 10),
          );
      headers.forEach(request.headers.set);
      final response = await request.close().timeout(
            const Duration(seconds: 12),
          );
      if (response.statusCode < 200 || response.statusCode >= 400) {
        await response.drain<void>();
        return null;
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(
        const Duration(seconds: 12),
      )) {
        bytes.addAll(chunk);
        if (bytes.length > 1500000) break;
      }
      return utf8.decode(bytes, allowMalformed: true);
    } finally {
      client.close(force: true);
    }
  }
}

class CinemaEpisode {
  const CinemaEpisode({
    required this.title,
    required this.url,
    this.season = 1,
    this.number,
    this.posterUrl,
    this.cloudStreamData,
    this.skipIntroStartMilliseconds,
    this.skipIntroEndMilliseconds,
  });
  final String title;
  final String url;
  final int season;
  final int? number;
  final String? posterUrl;

  /// Exact episode payload returned by the CloudStream extension.
  final String? cloudStreamData;
  final int? skipIntroStartMilliseconds;
  final int? skipIntroEndMilliseconds;
}

class CinemaSeason {
  const CinemaSeason({
    required this.number,
    required this.title,
    required this.episodes,
  });
  final int number;
  final String title;
  final List<CinemaEpisode> episodes;
}

class CinemaDetails {
  const CinemaDetails({
    required this.work,
    required this.title,
    required this.description,
    required this.seasons,
    this.backgroundUrl,
    this.year,
    this.rating,
    this.genres = const <String>[],
    this.cloudStreamData,
    this.skipIntroStartMilliseconds,
    this.skipIntroEndMilliseconds,
  });
  final CinemaWork work;
  final String title;
  final String description;
  final String? backgroundUrl;
  final int? year;
  final double? rating;
  final List<String> genres;
  final List<CinemaSeason> seasons;

  /// Exact movie payload returned by the CloudStream extension, when applicable.
  final String? cloudStreamData;

  /// Optional intro boundaries explicitly supplied by the source.
  final int? skipIntroStartMilliseconds;
  final int? skipIntroEndMilliseconds;
  bool get hasEpisodes => seasons.any((season) => season.episodes.isNotEmpty);
}

class CinemaSubtitleTrack {
  const CinemaSubtitleTrack({
    required this.name,
    required this.url,
    required this.headers,
  });
  final String name;
  final String url;
  final Map<String, String> headers;
}

/// مصدر تشغيل إعلاني لا محتوى حقيقي: شبكات إعلانات معروفة أو
/// أسماء/روابط ترويجية (BC.GAME ونحوها). يُحذف من كل مسارات
/// الاستخراج فلا يصل المشغّل أصلاً، والمحتوى فقط يظهر.
bool isCinemaAdStream(String name, String url) {
  final haystack = '${name.toLowerCase()} ${url.toLowerCase()}';
  const markers = <String>[
    'bc.game',
    'doubleclick',
    'googlesyndication',
    'googleadservices',
    'adsterra',
    'popads',
    'popcash',
    'propellerads',
    'exoclick',
    'juicyads',
    'trafficjunky',
    'adserver',
    'adsystem',
    'advertisement',
    'casino',
    'betting',
    'bookmaker',
    '1xbet',
    'mostbet',
    'stake.com',
    'promo-video',
    '/ads/',
    '/ad/',
    'preroll',
    'pre-roll',
  ];
  return markers.any(haystack.contains);
}

class CinemaStreamSource {
  const CinemaStreamSource({
    required this.name,
    required this.url,
    required this.format,
    required this.headers,
    this.quality,
    this.fallbackUrls = const <String>[],
    this.verified = true,
    this.verificationNote,
  });
  final String name;
  final String url;
  final CinemaStreamFormat format;
  final Map<String, String> headers;
  final int? quality;

  /// Alternate URLs for the same mirror (for example HTTP/HTTPS compatibility).
  final List<String> fallbackUrls;

  /// False when the provider explicitly exposed a URL but it was not pre-verified.
  final bool verified;
  final String? verificationNote;

  String get formatLabel {
    switch (format) {
      case CinemaStreamFormat.progressive:
        return 'ملف مباشر';
      case CinemaStreamFormat.hls:
        return 'HLS';
      case CinemaStreamFormat.dash:
        return 'MPEG-DASH';
    }
  }
}

class CinemaHttpResponse {
  const CinemaHttpResponse({
    required this.statusCode,
    required this.finalUri,
    required this.headers,
    required this.body,
  });
  final int statusCode;
  final Uri finalUri;
  final Map<String, List<String>> headers;
  final String body;
}

class CinemaProbeResponse {
  const CinemaProbeResponse({
    required this.statusCode,
    required this.contentType,
    required this.prefix,
  });
  final int statusCode;
  final String contentType;
  final String prefix;
}

abstract interface class CinemaTransport {
  Future<CinemaHttpResponse> get(
    Uri uri, {
    required Map<String, String> headers,
  });
  Future<CinemaProbeResponse> probe(
    Uri uri, {
    required Map<String, String> headers,
  });
}

/// Optional POST support used by extensions whose playback/search API is form or JSON based.
/// Kept separate so existing read-only test transports do not need to implement it.
abstract interface class CinemaPostTransport {
  Future<CinemaHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  });
}

class CinemaResolutionException implements Exception {
  const CinemaResolutionException(
    this.message, [
    this.attempts = const <String>[],
  ]);
  final String message;
  final List<String> attempts;

  @override
  String toString() {
    if (attempts.isEmpty) return message;
    return message + ' التفاصيل: ' + attempts.take(5).join('؛ ');
  }
}

class CinemaMediaValidation {
  const CinemaMediaValidation({
    required this.format,
    required this.verified,
    this.note,
  });
  final CinemaStreamFormat format;
  final bool verified;
  final String? note;
}

/// An independent validation engine. Range is a probe, not proof that media is invalid.
class CinemaPlaybackResolutionEngine {
  const CinemaPlaybackResolutionEngine(this.transport);
  final CinemaTransport transport;

  bool _hasMediaExtension(Uri uri) {
    final path = uri.path.toLowerCase();
    return path.endsWith('.m3u8') ||
        path.endsWith('.mpd') ||
        path.endsWith('.mp4') ||
        path.endsWith('.m4v') ||
        path.endsWith('.webm') ||
        path.endsWith('.mov') ||
        path.endsWith('.mkv') ||
        path.endsWith('.ts');
  }

  bool _looksLikeMediaBytes(String prefix) {
    final value = prefix.trimLeft();
    return value.contains('ftyp') ||
        value.startsWith('OggS') ||
        value.startsWith('ID3') ||
        value.startsWith('#EXTM3U') ||
        value.contains('<MPD') ||
        value.contains(':MPD');
  }

  bool _looksLikeHtml(CinemaProbeResponse probe) {
    final prefix = probe.prefix.trimLeft().toLowerCase();
    final type = probe.contentType.toLowerCase();
    if (prefix.startsWith('<!doctype html') ||
        prefix.startsWith('<html') ||
        prefix.startsWith('<head') ||
        prefix.startsWith('<body') ||
        prefix.startsWith('<script') ||
        prefix.contains('cloudflare ray id') ||
        prefix.contains('just a moment')) return true;
    if (type.contains('text/html')) {
      // A text/html response is a page, not a playable stream, even when a
      // server returns it with an error status and an empty Range response.
      if (prefix.isEmpty) return true;
      final playlist = prefix.startsWith('#extm3u');
      final dash = prefix.contains('<mpd') || prefix.contains(':mpd');
      final binary = prefix.contains('ftyp') ||
          prefix.startsWith('oggs') ||
          prefix.startsWith('id3');
      return !playlist && !dash && !binary;
    }
    return false;
  }

  CinemaStreamFormat _format(Uri uri, String contentType) {
    final path = uri.path.toLowerCase();
    final type = contentType.toLowerCase();
    if (path.endsWith('.m3u8') ||
        type.contains('mpegurl') ||
        type.contains('vnd.apple')) {
      return CinemaStreamFormat.hls;
    }
    if (path.endsWith('.mpd') || type.contains('dash+xml'))
      return CinemaStreamFormat.dash;
    return CinemaStreamFormat.progressive;
  }

  CinemaMediaValidation? classify(
    Uri uri,
    CinemaProbeResponse probe, {
    bool explicitMedia = false,
  }) {
    final type = probe.contentType.toLowerCase();
    final prefix = probe.prefix.trimLeft();
    final mediaPrefix = prefix.toLowerCase();
    // Some anime CDNs serve extensionless manifests with generic MIME types.
    // Detect HLS/DASH by the response body, as the provider extractor does.
    final format = mediaPrefix.startsWith('#extm3u')
        ? CinemaStreamFormat.hls
        : (mediaPrefix.contains('<mpd') || mediaPrefix.contains(':mpd'))
            ? CinemaStreamFormat.dash
            : _format(uri, probe.contentType);
    final hls = format == CinemaStreamFormat.hls;
    final dash = format == CinemaStreamFormat.dash;
    final knownMedia = explicitMedia ||
        _hasMediaExtension(uri) ||
        type.startsWith('video/') ||
        type.contains('mpegurl') ||
        type.contains('dash+xml') ||
        type.contains('vnd.apple');
    if (_looksLikeHtml(probe)) return null;
    final statusOk = probe.statusCode >= 200 && probe.statusCode < 400;

    if (statusOk) {
      if (hls) {
        if (prefix.startsWith('#EXTM3U'))
          return CinemaMediaValidation(format: format, verified: true);
        if (type.contains('mpegurl') || type.contains('vnd.apple')) {
          return const CinemaMediaValidation(
            format: CinemaStreamFormat.hls,
            verified: false,
            note: 'لم يسمح فحص النطاق بقراءة قائمة HLS كاملة',
          );
        }
        return null;
      }
      if (dash) {
        if (prefix.contains('<MPD') || prefix.contains(':MPD'))
          return CinemaMediaValidation(format: format, verified: true);
        if (type.contains('dash+xml'))
          return CinemaMediaValidation(
            format: format,
            verified: false,
            note: 'لم يسمح فحص النطاق بقراءة بيان DASH كاملًا',
          );
        return null;
      }
      if (type.startsWith('video/') || _looksLikeMediaBytes(prefix)) {
        return CinemaMediaValidation(format: format, verified: true);
      }
      if (knownMedia && prefix.isEmpty) {
        return CinemaMediaValidation(
          format: format,
          verified: false,
          note:
              'استجاب الخادم دون بيانات قابلة للفحص؛ ستتم تجربة الرابط مع الترويسات',
        );
      }
      if (_hasMediaExtension(uri) &&
          type.contains('octet-stream') &&
          prefix.isNotEmpty) {
        return CinemaMediaValidation(format: format, verified: true);
      }
      return null;
    }

    if (probe.statusCode == 404 || probe.statusCode == 410) return null;
    const retryable = <int>{401, 403, 405, 416, 429, 500, 501, 502, 503, 504};
    if (knownMedia &&
        (retryable.contains(probe.statusCode) ||
            _looksLikeMediaBytes(prefix) ||
            type.startsWith('video/'))) {
      return CinemaMediaValidation(
        format: format,
        verified: false,
        note: 'رفض الخادم فحص الرابط أو قيّد الوصول (HTTP ' +
            probe.statusCode.toString() +
            ')',
      );
    }
    return null;
  }

  Future<CinemaMediaValidation?> validate(
    Uri uri, {
    required Map<String, String> headers,
    bool explicitMedia = false,
  }) async {
    try {
      final probe = await transport
          .probe(uri, headers: headers)
          .timeout(const Duration(seconds: 12));
      return classify(uri, probe, explicitMedia: explicitMedia);
    } catch (error) {
      if (explicitMedia || _hasMediaExtension(uri)) {
        return CinemaMediaValidation(
          format: _format(uri, ''),
          verified: false,
          note:
              'تعذر فحص الرابط مبدئيًا (' + error.runtimeType.toString() + ')',
        );
      }
      return null;
    }
  }
}

class IoCinemaTransport implements CinemaTransport, CinemaPostTransport {
  IoCinemaTransport({HttpClient? client}) : _client = client ?? HttpClient() {
    // Keep source resolution bounded; the UI's overall timeout must not be
    // shorter than a single unbounded HTTP read.
    _client.connectionTimeout = const Duration(seconds: 8);
    _client.idleTimeout = const Duration(seconds: 10);
  }

  final HttpClient _client;

  @override
  Future<CinemaHttpResponse> get(
    Uri uri, {
    required Map<String, String> headers,
  }) async {
    final request =
        await _client.getUrl(uri).timeout(const Duration(seconds: 8));
    request.followRedirects = true;
    request.maxRedirects = 8;
    headers.forEach((name, value) => request.headers.set(name, value));
    final response = await request.close().timeout(const Duration(seconds: 10));
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 10))) {
      bytes.add(chunk);
      if (bytes.length > 8 * 1024 * 1024) {
        throw const FormatException('استجابة المصدر تجاوزت الحد المسموح');
      }
    }
    final responseHeaders = <String, List<String>>{};
    response.headers.forEach((name, values) {
      responseHeaders[name.toLowerCase()] = List<String>.from(values);
    });
    var finalUri = uri;
    for (final redirect in response.redirects) {
      finalUri = finalUri.resolveUri(redirect.location);
    }
    return CinemaHttpResponse(
      statusCode: response.statusCode,
      finalUri: finalUri,
      headers: responseHeaders,
      body: utf8.decode(bytes.takeBytes(), allowMalformed: true),
    );
  }

  @override
  Future<CinemaHttpResponse> post(
    Uri uri, {
    required Map<String, String> headers,
    required String body,
  }) async {
    final request =
        await _client.postUrl(uri).timeout(const Duration(seconds: 8));
    request.followRedirects = true;
    request.maxRedirects = 8;
    headers.forEach((name, value) => request.headers.set(name, value));
    request.add(utf8.encode(body));
    final response = await request.close().timeout(const Duration(seconds: 10));
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 10))) {
      bytes.add(chunk);
      if (bytes.length > 8 * 1024 * 1024) {
        throw const FormatException('استجابة المصدر تجاوزت الحد المسموح');
      }
    }
    final responseHeaders = <String, List<String>>{};
    response.headers.forEach((name, values) {
      responseHeaders[name.toLowerCase()] = List<String>.from(values);
    });
    var finalUri = uri;
    for (final redirect in response.redirects) {
      finalUri = finalUri.resolveUri(redirect.location);
    }
    return CinemaHttpResponse(
      statusCode: response.statusCode,
      finalUri: finalUri,
      headers: responseHeaders,
      body: utf8.decode(bytes.takeBytes(), allowMalformed: true),
    );
  }

  @override
  Future<CinemaProbeResponse> probe(
    Uri uri, {
    required Map<String, String> headers,
  }) async {
    final request =
        await _client.getUrl(uri).timeout(const Duration(seconds: 8));
    request.followRedirects = true;
    request.maxRedirects = 8;
    headers.forEach((name, value) => request.headers.set(name, value));
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-8191');
    final response = await request.close().timeout(const Duration(seconds: 8));
    List<int> prefix = const <int>[];
    try {
      prefix = await response.first.timeout(const Duration(seconds: 4));
    } on StateError {
      prefix = const <int>[];
    } on TimeoutException {
      prefix = const <int>[];
    }
    return CinemaProbeResponse(
      statusCode: response.statusCode,
      contentType: response.headers.contentType?.mimeType ?? '',
      prefix: utf8.decode(prefix, allowMalformed: true),
    );
  }

  void close() => _client.close(force: true);
}

abstract interface class CinemaCatalogConnector {
  String get id;
  String get name;
  bool supports(CinemaCategory category);
  Future<List<CinemaWork>> browse(CinemaCategory category, {int page = 1});
  Future<List<CinemaWork>> catalog(CinemaCategory category, {int page = 1});
  Future<List<CinemaWork>> search(
    String query,
    CinemaCategory category, {
    int page = 1,
  });
  Future<CinemaDetails> details(CinemaWork work);
  Future<List<CinemaSeason>> seasons(CinemaWork work);
  Future<List<CinemaEpisode>> episodes(CinemaWork work, {int? seasonNumber});
  Future<List<CinemaStreamSource>> resolve(String mediaPageUrl);
}

mixin _CinemaCatalogOperations implements CinemaCatalogConnector {
  @override
  Future<List<CinemaWork>> catalog(CinemaCategory category, {int page = 1}) =>
      browse(category, page: page);

  @override
  Future<List<CinemaSeason>> seasons(CinemaWork work) async =>
      (await details(work)).seasons;

  @override
  Future<List<CinemaEpisode>> episodes(
    CinemaWork work, {
    int? seasonNumber,
  }) async {
    final result = await details(work);
    return result.seasons
        .where(
          (season) => seasonNumber == null || season.number == seasonNumber,
        )
        .expand((season) => season.episodes)
        .toList(growable: false);
  }
}

class _CinemaConnectorBase {
  _CinemaConnectorBase({CinemaTransport? transport})
      : transport = transport ?? IoCinemaTransport();

  final CinemaTransport transport;
  late final CinemaPlaybackResolutionEngine _playbackEngine =
      CinemaPlaybackResolutionEngine(transport);
  final Map<String, Map<String, String>> cookies =
      <String, Map<String, String>>{};

  Map<String, String> cookieHeader(Uri uri) {
    final values = <String, String>{};
    for (final entry in cookies.entries) {
      if (uri.host == entry.key || uri.host.endsWith('.' + entry.key)) {
        values.addAll(entry.value);
      }
    }
    return <String, String>{
      if (values.isNotEmpty)
        HttpHeaders.cookieHeader: values.entries
            .map((entry) => entry.key + '=' + entry.value)
            .join('; '),
    };
  }

  void captureCookies(CinemaHttpResponse response) {
    final values = response.headers['set-cookie'] ?? const <String>[];
    if (values.isEmpty) return;
    final jar = cookies.putIfAbsent(
      response.finalUri.host,
      () => <String, String>{},
    );
    for (final raw in values) {
      final pair = raw.split(';').first.trim();
      final separator = pair.indexOf('=');
      if (separator <= 0) continue;
      final name = pair.substring(0, separator).trim();
      final value = pair.substring(separator + 1).trim();
      if (name.isEmpty) continue;
      if (value.isEmpty) {
        jar.remove(name);
      } else {
        jar[name] = value;
      }
    }
  }

  Future<CinemaHttpResponse> fetch(
    Uri uri, {
    required String userAgent,
    required String referer,
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    final headers = <String, String>{
      HttpHeaders.userAgentHeader: userAgent,
      HttpHeaders.acceptHeader:
          'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      HttpHeaders.acceptLanguageHeader: 'ar,en-US;q=0.8,en;q=0.6',
      HttpHeaders.refererHeader: referer,
      ...cookieHeader(uri),
      ...extraHeaders,
    };
    final response = await transport.get(uri, headers: headers);
    captureCookies(response);
    if (response.statusCode < 200 || response.statusCode >= 400) {
      throw HttpException(
        'استجابة المصدر HTTP ' + response.statusCode.toString(),
        uri: uri,
      );
    }
    return response;
  }

  Future<CinemaHttpResponse> post(
    Uri uri, {
    required String userAgent,
    required String referer,
    required String body,
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    final postTransport = transport;
    if (postTransport is! CinemaPostTransport) {
      throw UnsupportedError('وسيلة النقل الحالية لا تدعم POST.');
    }
    final headers = <String, String>{
      HttpHeaders.userAgentHeader: userAgent,
      HttpHeaders.refererHeader: referer,
      HttpHeaders.acceptHeader: 'application/json, text/plain, */*',
      ...cookieHeader(uri),
      ...extraHeaders,
    };
    final response = await (postTransport as CinemaPostTransport)
        .post(uri, headers: headers, body: body)
        .timeout(const Duration(seconds: 10));
    captureCookies(response);
    if (response.statusCode < 200 || response.statusCode >= 400) {
      throw HttpException(
        'استجابة POST من المصدر HTTP ${response.statusCode}',
        uri: uri,
      );
    }
    return response;
  }

  String normalizeInlineSourceText(String value) => value
      .replaceAll(r'\\/', '/')
      .replaceAll(r'\/', '/')
      .replaceAll(r'\\u0026', '&')
      .replaceAll(r'\u0026', '&')
      .replaceAll(r'\u003d', '=')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#038;', '&');

  String? decodeBase64Payload(String raw) {
    final original = raw.trim();
    if (original.isEmpty) return null;
    final cleaned =
        original.replaceAll(' ', '+').replaceAll(RegExp(r'\s+'), '');
    final variants = <String>{
      cleaned,
      if (!cleaned.startsWith('aHR0c')) 'aHR0c$cleaned',
      cleaned.replaceAll('+', ''),
      if (!cleaned.startsWith('aHR0c')) 'aHR0c${cleaned.replaceAll('+', '')}',
    };
    for (final candidate in variants) {
      try {
        var encoded = candidate.replaceAll('-', '+').replaceAll('_', '/');
        encoded = encoded.padRight(
          encoded.length + ((4 - encoded.length % 4) % 4),
          '=',
        );
        var decoded =
            utf8.decode(base64.decode(encoded), allowMalformed: true).trim();
        if (RegExp(r'%[0-9a-fA-F]{2}').hasMatch(decoded) &&
            !decoded.startsWith('http')) {
          try {
            decoded = Uri.decodeComponent(decoded.replaceAll('+', '%20'));
          } catch (_) {}
        }
        decoded = normalizeInlineSourceText(decoded).trim();
        if (decoded.contains('https://') ||
            decoded.contains('http://') ||
            decoded.toLowerCase().contains('<iframe') ||
            decoded.startsWith('{') ||
            decoded.startsWith('[')) {
          return decoded;
        }
      } catch (_) {
        // Try the prefixed/alternate representation.
      }
    }
    return null;
  }

  Uri absolute(String raw, Uri base) {
    final value = raw.trim();
    if (value.isEmpty) return base;
    final parsed = Uri.tryParse(value);
    if (parsed == null) return base;
    return parsed.hasScheme ? parsed : base.resolveUri(parsed);
  }

  String poster(dom.Element element, Uri base) =>
      extractCinemaPosterUrl(element, base);

  int? yearFrom(String text) {
    final match = RegExp(r'\b(?:19|20)\d{2}\b').firstMatch(text);
    return int.tryParse(match?.group(0) ?? '');
  }

  /// Extracts a rating only when it is plausible (0..10). In generic card
  /// text a plain integer is usually an episode number or a year, so a
  /// decimal value or an explicit rating/star context is required there.
  double? ratingFrom(String text, {bool explicit = false}) {
    if (explicit) {
      final value = double.tryParse(
        RegExp(r'\d+(?:\.\d+)?').firstMatch(text)?.group(0) ?? '',
      );
      return sanitizeCinemaRating(value);
    }
    final starred = RegExp(
      r'(\d+(?:\.\d+)?)\s*(?:★|/\s*10)|(?:تقييم|rating|score)\D{0,8}(\d+(?:\.\d+)?)',
      caseSensitive: false,
    ).firstMatch(text);
    final starredValue = double.tryParse(
      starred?.group(1) ?? starred?.group(2) ?? '',
    );
    final sanitizedStar = sanitizeCinemaRating(starredValue);
    if (sanitizedStar != null) return sanitizedStar;
    for (final match in RegExp(r'\d+\.\d+').allMatches(text)) {
      final value = sanitizeCinemaRating(
        double.tryParse(match.group(0) ?? ''),
      );
      if (value != null) return value;
    }
    return null;
  }

  String plotFrom(dom.Document document) {
    for (final heading in document.querySelectorAll('h2, h3, h4')) {
      if (!heading.text.contains('قصة')) continue;
      final next = heading.nextElementSibling;
      if (next != null && next.text.trim().isNotEmpty) return next.text.trim();
      final parentText = heading.parent?.text.trim() ?? '';
      if (parentText.length > heading.text.length) {
        return parentText.replaceFirst(heading.text, '').trim();
      }
    }
    return document
            .querySelector('meta[name="description"]')
            ?.attributes['content']
            ?.trim() ??
        document
            .querySelector('meta[property="og:description"]')
            ?.attributes['content']
            ?.trim() ??
        '';
  }

  int? episodeNumber(String title) {
    final values = RegExp(r'\d+')
        .allMatches(title)
        .map((match) => int.tryParse(match.group(0) ?? ''))
        .whereType<int>()
        .toList();
    return values.isEmpty ? null : values.last;
  }

  int seasonNumber(String title) {
    final numeric = episodeNumber(title);
    if (numeric != null) return numeric;
    const arabic = <String, int>{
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
      'الحادي عشر': 11,
      'الثاني عشر': 12,
    };
    for (final entry in arabic.entries) {
      if (title.contains(entry.key)) return entry.value;
    }
    return 1;
  }

  CinemaStreamFormat formatFor(Uri uri, String contentType) {
    final path = uri.path.toLowerCase();
    final type = contentType.toLowerCase();
    if (path.endsWith('.m3u8') ||
        type.contains('mpegurl') ||
        type.contains('vnd.apple')) {
      return CinemaStreamFormat.hls;
    }
    if (path.endsWith('.mpd') || type.contains('dash+xml'))
      return CinemaStreamFormat.dash;
    return CinemaStreamFormat.progressive;
  }

  Future<void> validateMedia(
    List<CinemaStreamSource> output,
    Set<String> seen,
    Uri uri, {
    required String userAgent,
    required String referer,
    required String name,
    required String cookie,
    int? quality,
    int depth = 0,
    bool explicitMedia = false,
    List<String>? diagnostics,
    Map<String, String> extraHeaders = const <String, String>{},
  }) async {
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      diagnostics?.add('تم تجاهل رابط ببروتوكول غير مدعوم');
      return;
    }
    if (!seen.add(uri.toString())) return;
    final cookieForUri = cookieHeader(uri)[HttpHeaders.cookieHeader] ?? cookie;
    final headers = <String, String>{
      HttpHeaders.userAgentHeader: userAgent,
      HttpHeaders.refererHeader: referer,
      if (cookieForUri.isNotEmpty) HttpHeaders.cookieHeader: cookieForUri,
      ...extraHeaders,
    };
    try {
      final validation = await _playbackEngine.validate(
        uri,
        headers: headers,
        explicitMedia: explicitMedia,
      );
      if (validation == null) {
        diagnostics?.add('رُفض رابط غير مؤكد أو صفحة HTML بدل الوسائط');
        return;
      }
      if (validation.format == CinemaStreamFormat.hls && depth < 2) {
        try {
          final playlist = await transport
              .get(uri, headers: headers)
              .timeout(const Duration(seconds: 12));
          final body = playlist.body.trimLeft();
          final isPlaylist = body.startsWith('#EXTM3U');
          final statusOk =
              playlist.statusCode >= 200 && playlist.statusCode < 400;
          if (isPlaylist && statusOk) {
            final lines = playlist.body.split(RegExp(r'\r?\n'));
            var variants = 0;
            for (var index = 0; index < lines.length; index++) {
              final line = lines[index].trim();
              if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
              var next = '';
              for (var j = index + 1; j < lines.length; j++) {
                final candidate = lines[j].trim();
                if (candidate.isNotEmpty && !candidate.startsWith('#')) {
                  next = candidate;
                  break;
                }
              }
              if (next.isEmpty) continue;
              final match =
                  RegExp(r'RESOLUTION=[0-9]+x([0-9]+)').firstMatch(line);
              final height = int.tryParse(match?.group(1) ?? '');
              await validateMedia(
                output,
                seen,
                absolute(next, playlist.finalUri),
                userAgent: userAgent,
                referer: uri.toString(),
                name: height == null
                    ? name + ' (Auto)'
                    : name + ' (' + height.toString() + 'p)',
                cookie: cookieForUri,
                quality: height,
                depth: depth + 1,
                explicitMedia: true,
                diagnostics: diagnostics,
                extraHeaders: extraHeaders,
              );
              variants++;
            }
            if (variants > 0) return;
            output.add(
              CinemaStreamSource(
                name: name,
                url: uri.toString(),
                format: validation.format,
                headers: headers,
                quality: quality,
                verified: true,
              ),
            );
            return;
          }
          final lower = body.toLowerCase();
          final html = lower.startsWith('<!doctype html') ||
              lower.startsWith('<html') ||
              lower.startsWith('<head') ||
              lower.startsWith('<body') ||
              lower.contains('just a moment');
          if (html) {
            diagnostics?.add(
              'أعاد عنوان HLS صفحة HTML أو صفحة حماية بدل قائمة تشغيل',
            );
            return;
          }
          if (!isPlaylist && validation.verified) {
            diagnostics?.add(
              'لم يُرجع GET قائمة HLS صالحة (HTTP ' +
                  playlist.statusCode.toString() +
                  ')',
            );
            return;
          }
          if (playlist.statusCode == 404 || playlist.statusCode == 410) {
            diagnostics?.add(
              'رابط HLS غير موجود (HTTP ' +
                  playlist.statusCode.toString() +
                  ')',
            );
            return;
          }
          output.add(
            CinemaStreamSource(
              name: name,
              url: uri.toString(),
              format: validation.format,
              headers: headers,
              quality: quality,
              verified: false,
              verificationNote: validation.note ?? 'تعذر تأكيد قائمة HLS',
            ),
          );
          diagnostics?.add(
            'أُبقي رابط HLS مرشحًا غير مؤكد لتجربته داخل المشغل',
          );
          return;
        } catch (error) {
          diagnostics?.add(
            'تعذرت قراءة قائمة HLS (' + error.runtimeType.toString() + ')',
          );
          output.add(
            CinemaStreamSource(
              name: name,
              url: uri.toString(),
              format: validation.format,
              headers: headers,
              quality: quality,
              verified: false,
              verificationNote: validation.note ?? 'تعذر تأكيد قائمة HLS',
            ),
          );
          return;
        }
      }
      output.add(
        CinemaStreamSource(
          name: name,
          url: uri.toString(),
          format: validation.format,
          headers: headers,
          quality: quality,
          verified: validation.verified,
          verificationNote: validation.note,
        ),
      );
    } catch (error) {
      diagnostics?.add(
        'تعذر تقييم مرشح تشغيل (' + error.runtimeType.toString() + ')',
      );
    }
  }
}

class CinemaAkwamConnector extends _CinemaConnectorBase
    with _CinemaCatalogOperations
    implements CinemaCatalogConnector {
  CinemaAkwamConnector({super.transport});
  static final CinemaAkwamConnector instance = CinemaAkwamConnector();
  static const String _userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';
  Uri _baseUri = Uri.parse('https://akwam.ss/');

  @override
  String get id => 'akwam';
  @override
  String get name => 'Akwam';
  @override
  bool supports(CinemaCategory category) => category != CinemaCategory.cartoon;

  @override
  Future<List<CinemaWork>> browse(
    CinemaCategory category, {
    int page = 1,
  }) async {
    if (!supports(category)) return const <CinemaWork>[];
    if (page < 1) throw ArgumentError.value(page, 'page');
    final paths = <String>[];
    switch (category) {
      case CinemaCategory.movie:
        paths.add('/movies');
        break;
      case CinemaCategory.series:
        paths.add('/series');
        break;
      case CinemaCategory.asianDrama:
        paths.add(
          '/series?section=33&category=0&rating=0&year=0&language=0&formats=0&quality=0',
        );
        break;
      case CinemaCategory.anime:
        paths.add('/movies');
        paths.add('/series');
        break;
      case CinemaCategory.cartoon:
        break;
    }
    final output = <CinemaWork>[];
    final seen = <String>{};
    for (final path in paths) {
      final route = _baseUri.resolve(path);
      final uri = page <= 1
          ? route
          : route.replace(
              queryParameters: <String, String>{
                ...route.queryParameters,
                'page': page.toString(),
              },
            );
      try {
        final response = await fetch(
          uri,
          userAgent: _userAgent,
          referer: _baseUri.toString(),
        );
        if (response.finalUri.host.endsWith('akwam.ss')) {
          _baseUri = Uri(
            scheme: response.finalUri.scheme,
            host: response.finalUri.host,
          );
        }
        final document = html_parser.parse(response.body);
        for (final card in document.querySelectorAll(
          'div.col-lg-auto.col-md-4.col-6, div.col-lg-4.col-md-6',
        )) {
          final anchor = card.querySelector('h3.entry-title a') ??
              card.querySelector('h3 a');
          final title = anchor?.text.trim() ?? '';
          final rawUrl = anchor?.attributes['href'] ??
              card.querySelector('a[href]')?.attributes['href'] ??
              '';
          if (title.isEmpty || rawUrl.isEmpty) continue;
          final itemUri = absolute(rawUrl, response.finalUri).removeFragment();
          if (!_matchesCategory(
            category,
            title + ' ' + card.text,
            itemUri,
            route,
          )) continue;
          if (!seen.add(itemUri.toString())) continue;
          final image = poster(card, response.finalUri);
          output.add(
            CinemaWork(
              title: title,
              url: itemUri.toString(),
              category: category,
              providerId: id,
              posterUrl: image.isEmpty ? null : image,
              year: yearFrom(card.text),
              rating: ratingFrom(
                card.querySelector('span.mx-2, .rating, .score')?.text ?? '',
                explicit: true,
              ),
            ),
          );
        }
      } catch (_) {
        // Category routes are independent; preserve successful route results.
      }
    }
    return output;
  }

  bool _matchesCategory(
    CinemaCategory category,
    String text,
    Uri itemUri,
    Uri route,
  ) {
    switch (category) {
      case CinemaCategory.movie:
        return !itemUri.path.contains('/series/') &&
            !itemUri.path.contains('/episode/');
      case CinemaCategory.series:
        return itemUri.path.contains('/series/') || route.path == '/series';
      case CinemaCategory.anime:
        final lower = text.toLowerCase();
        return lower.contains('انمي') ||
            lower.contains('أنمي') ||
            lower.contains('anime');
      case CinemaCategory.asianDrama:
        return route.queryParameters['section'] == '33' ||
            RegExp(r'آسيو|اسيو|كوري|كورية|صيني|صينية|ياباني|يابانية|تايلند')
                .hasMatch(text);
      case CinemaCategory.cartoon:
        return false;
    }
  }

  @override
  Future<List<CinemaWork>> search(
    String query,
    CinemaCategory category, {
    int page = 1,
  }) async {
    final term = query.trim();
    if (!supports(category) || term.isEmpty) return const <CinemaWork>[];
    final parameters = <String, String>{'q': term};
    if (page > 1) parameters['page'] = page.toString();
    final uri = _baseUri.replace(path: '/search', queryParameters: parameters);
    final response = await fetch(
      uri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    );
    final document = html_parser.parse(response.body);
    final output = <CinemaWork>[];
    final seen = <String>{};
    for (final card in document.querySelectorAll(
      'div.col-lg-auto.col-md-4.col-6',
    )) {
      final anchor =
          card.querySelector('h3.entry-title a') ?? card.querySelector('h3 a');
      final title = anchor?.text.trim() ?? '';
      final rawUrl = anchor?.attributes['href'] ?? '';
      if (title.isEmpty || rawUrl.isEmpty) continue;
      final itemUri = absolute(rawUrl, response.finalUri).removeFragment();
      if (!_matchesCategory(category, title + ' ' + card.text, itemUri, uri))
        continue;
      if (!seen.add(itemUri.toString())) continue;
      final image = poster(card, response.finalUri);
      output.add(
        CinemaWork(
          title: title,
          url: itemUri.toString(),
          category: category,
          providerId: id,
          posterUrl: image.isEmpty ? null : image,
          year: yearFrom(card.text),
        ),
      );
    }
    return output;
  }

  List<CinemaEpisode> _episodesFrom(
    dom.Document document,
    Uri base,
    int season,
  ) {
    final result = <CinemaEpisode>[];
    final seen = <String>{};
    for (final container in document.querySelectorAll(
      '#series-episodes div.col-lg-4, #series-episodes div.col-md-6',
    )) {
      final anchor = container.querySelector('a[href*="/episode/"]');
      final raw = anchor?.attributes['href'] ?? '';
      final title =
          anchor?.querySelector('h2')?.text.trim() ?? anchor?.text.trim() ?? '';
      if (raw.isEmpty || title.isEmpty) continue;
      final uri = absolute(raw, base).removeFragment();
      if (!seen.add(uri.toString())) continue;
      final image = poster(container, base);
      result.add(
        CinemaEpisode(
          title: title,
          url: uri.toString(),
          season: season,
          number: episodeNumber(title),
          posterUrl: image.isEmpty ? null : image,
        ),
      );
    }
    result.sort((a, b) => (a.number ?? 9999).compareTo(b.number ?? 9999));
    return result;
  }

  @override
  Future<CinemaDetails> details(CinemaWork work) async {
    final pageUri = Uri.parse(work.url).removeFragment();
    final response = await fetch(
      pageUri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    );
    final document = html_parser.parse(response.body);
    final heading = document.querySelector('h1.entry-title');
    final title = heading?.text.trim().isNotEmpty == true
        ? heading!.text.trim()
        : work.title;
    final image = document
            .querySelector('meta[property="og:image"]')
            ?.attributes['content'] ??
        work.posterUrl ??
        '';
    final description = plotFrom(document);
    final rating = ratingFrom(document.querySelector('span.mx-2')?.text ?? '',
            explicit: true) ??
        work.rating;
    final yearLink = document.querySelector(
      'div.font-size-16.text-white a[href*="/year/"]',
    );
    final year = int.tryParse(yearLink?.text.trim() ?? '') ?? work.year;
    final genres = document
        .querySelectorAll(
          'div.font-size-16.text-white a[href*="/genre/"], div.font-size-16.text-white a[href*="/category/"]',
        )
        .map((item) => item.text.trim())
        .where((item) => item.isNotEmpty)
        .toSet()
        .toList();
    final seasonLinks = <String, String>{pageUri.toString(): title};
    for (final anchor in document.querySelectorAll(
      'div.widget-body > a.btn[href*="/series/"]',
    )) {
      final raw = anchor.attributes['href'] ?? '';
      final seasonTitle = anchor.text.trim();
      if (raw.isNotEmpty && seasonTitle.isNotEmpty) {
        final seasonUri = absolute(raw, response.finalUri).removeFragment();
        seasonLinks[seasonUri.toString()] = seasonTitle;
      }
    }
    final allEpisodes = <CinemaEpisode>[];
    final directEpisodes = _episodesFrom(document, response.finalUri, 1);
    final isSeries = seasonLinks.length > 1 || directEpisodes.isNotEmpty;
    final seasons = <CinemaSeason>[];
    if (isSeries) {
      final sorted = seasonLinks.entries.toList()
        ..sort(
          (a, b) => seasonNumber(a.value).compareTo(seasonNumber(b.value)),
        );
      for (final season in sorted) {
        final number = seasonNumber(season.value);
        if (season.key == pageUri.toString() && directEpisodes.isNotEmpty) {
          allEpisodes.addAll(
            directEpisodes.map(
              (episode) => CinemaEpisode(
                title: episode.title,
                url: episode.url,
                season: number,
                number: episode.number,
                posterUrl: episode.posterUrl,
              ),
            ),
          );
          continue;
        }
        try {
          final seasonResponse = await fetch(
            Uri.parse(season.key),
            userAgent: _userAgent,
            referer: response.finalUri.toString(),
          );
          allEpisodes.addAll(
            _episodesFrom(
              html_parser.parse(seasonResponse.body),
              seasonResponse.finalUri,
              number,
            ),
          );
        } catch (_) {
          // Keep available seasons when one season request fails.
        }
      }
      final grouped = <int, List<CinemaEpisode>>{};
      for (final episode in allEpisodes) {
        grouped
            .putIfAbsent(episode.season, () => <CinemaEpisode>[])
            .add(episode);
      }
      for (final entry in grouped.entries) {
        final labels = sorted
            .where((item) => seasonNumber(item.value) == entry.key)
            .map((item) => item.value)
            .toList();
        seasons.add(
          CinemaSeason(
            number: entry.key,
            title: labels.isEmpty
                ? 'الموسم ' + entry.key.toString()
                : labels.first,
            episodes: List<CinemaEpisode>.unmodifiable(entry.value),
          ),
        );
      }
      seasons.sort((a, b) => a.number.compareTo(b.number));
    }
    final updatedWork = CinemaWork(
      title: title,
      url: pageUri.toString(),
      category: work.category,
      providerId: id,
      posterUrl: image.isEmpty
          ? work.posterUrl
          : absolute(image, response.finalUri).toString(),
      year: year,
      rating: rating,
      description: description,
      genres: genres,
    );
    return CinemaDetails(
      work: updatedWork,
      title: title,
      description: description,
      backgroundUrl: updatedWork.posterUrl,
      year: year,
      rating: rating,
      genres: genres,
      seasons: seasons,
    );
  }

  /// Ports the explicit link path used by re-3arabi's Akwam loadLinks():
  /// episode page -> download/watch page -> direct video candidates.
  /// This intentionally does not require an HTTP Range probe before handing
  /// an explicitly extracted link to the in-app player; many hosts reject Range
  /// requests while still accepting a normal playback request.
  Future<List<CinemaStreamSource>> _resolveCloudStreamAkwamLinks(
    Uri episodeUri,
  ) async {
    const maxSources = 12;
    final output = <CinemaStreamSource>[];
    final seen = <String>{};

    Uri? normalizeCandidate(String raw, Uri base) {
      var value = raw
          .trim()
          .replaceAll('&amp;', '&')
          .replaceAll(' ', '%20')
          .replaceAll(r'\/', '/');
      if (value.isEmpty || value == '#' || value.startsWith('javascript:')) {
        return null;
      }
      final parsed = Uri.tryParse(value);
      if (parsed == null) return null;
      final absoluteUri = (parsed.hasScheme ? parsed : base.resolveUri(parsed))
          .removeFragment();
      if ((absoluteUri.scheme != 'http' && absoluteUri.scheme != 'https') ||
          absoluteUri.host.isEmpty) {
        return null;
      }
      // Keep provider and watch/download-page requests on their original
      // scheme. The Akwam extension changes the scheme only for extracted
      // media links, not for the pages that must be fetched first.
      return absoluteUri;
    }

    int? qualityFrom(String value) {
      final match = RegExp(
        r'(?<!\d)(2160|1440|1080|720|576|480|360)(?:p)?\b',
        caseSensitive: false,
      ).firstMatch(value);
      return int.tryParse(match?.group(1) ?? '');
    }

    final diagnostics = <String>[];

    Future<void> addCandidate(
      String raw, {
      required Uri base,
      required String label,
      required String referer,
      int? quality,
    }) async {
      if (output.length >= maxSources) return;
      final target = normalizeCandidate(raw, base);
      if (target == null ||
          target == episodeUri ||
          !seen.add(target.toString())) {
        return;
      }

      // Match the Akwam extension's loadLinks() URL behavior: it rewrites
      // extracted HTTPS media URLs to HTTP. Keep the original HTTPS URL as a
      // fallback so Aram can retry it if the source rejects HTTP.
      // Do not Range-probe here: some signed servers reject Range but stream normally.
      final playbackTarget =
          target.scheme == 'https' ? target.replace(scheme: 'http') : target;
      final fallbackUrls = playbackTarget.toString() == target.toString()
          ? const <String>[]
          : <String>[target.toString()];
      final headers = <String, String>{
        HttpHeaders.userAgentHeader: _userAgent,
        HttpHeaders.refererHeader: referer,
        ...cookieHeader(target),
      };
      output.add(
        CinemaStreamSource(
          name: label,
          url: playbackTarget.toString(),
          format: formatFor(playbackTarget, ''),
          headers: headers,
          quality: quality,
          fallbackUrls: fallbackUrls,
          verified: false,
          verificationNote:
              'مطابقة لمسار إضافة Akwam: يُجرّب رابط HTTP أولًا ثم HTTPS تلقائيًا '
              'إذا فشل بدء التشغيل. لم يُجرَ فحص Range مسبق.',
        ),
      );
    }

    final episodeResponse = await fetch(
      episodeUri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    ).timeout(const Duration(seconds: 10));
    final episodeDocument = html_parser.parse(episodeResponse.body);

    // First, mirror Akwam's download flow. It is kept before the watch flow,
    // which gives the player a direct-file candidate before weaker embed links.
    final downloadElements = episodeDocument.querySelectorAll(
      'a.link-download, a[href*="/download/"]',
    );
    for (final downloadElement in downloadElements) {
      if (output.length >= maxSources) break;
      final rawHref = downloadElement.attributes['href'] ?? '';
      if (rawHref.trim().isEmpty) continue;
      final downloadUri = normalizeCandidate(rawHref, episodeResponse.finalUri);
      if (downloadUri == null) continue;

      try {
        final downloadResponse = await fetch(
          downloadUri,
          userAgent: _userAgent,
          referer: episodeUri.toString(),
        ).timeout(const Duration(seconds: 8));
        final downloadDocument = html_parser.parse(downloadResponse.body);
        final sizeText =
            downloadElement.querySelector('span.font-size-14')?.text.trim() ??
                '';
        final directElements = downloadDocument.querySelectorAll(
          'a[href*="downet.net"], a[href*=".mp4"], a.link-btn',
        );
        for (final directElement in directElements) {
          if (output.length >= maxSources) break;
          final rawUrl = directElement.attributes['href']?.trim() ?? '';
          if (rawUrl.isEmpty) continue;
          final anchorText = directElement.text.trim();
          final detail = sizeText.isNotEmpty
              ? 'تنزيل $sizeText'
              : (anchorText.isNotEmpty ? 'تنزيل $anchorText' : 'سيرفر تنزيل');
          await addCandidate(
            rawUrl,
            base: downloadResponse.finalUri,
            label: 'Akwam · $detail',
            referer: downloadUri.toString(),
            quality: qualityFrom('$sizeText $anchorText'),
          );
        }
      } catch (_) {
        // A failed download mirror must not prevent trying other mirrors or
        // the watch flow below.
      }
    }

    // Then mirror Akwam's watch flow. The Referer is the watch page itself,
    // not the generic provider homepage.
    final watchElements = episodeDocument.querySelectorAll(
      'a.link-show, a[href*="/watch/"]',
    );
    for (final watchElement in watchElements) {
      if (output.length >= maxSources) break;
      final rawHref = watchElement.attributes['href']?.trim() ?? '';
      if (rawHref.isEmpty) continue;
      final watchUri = normalizeCandidate(rawHref, episodeResponse.finalUri);
      if (watchUri == null) continue;

      try {
        final watchResponse = await fetch(
          watchUri,
          userAgent: _userAgent,
          referer: episodeUri.toString(),
        ).timeout(const Duration(seconds: 8));
        final watchDocument = html_parser.parse(watchResponse.body);
        final sourceElements = watchDocument.querySelectorAll(
          'source[src], video[src], source[data-src], video[data-src], '
          'source[data-url], video[data-url], source[data-hls], video[data-hls]',
        );
        for (final sourceElement in sourceElements) {
          if (output.length >= maxSources) break;
          final rawUrl = sourceElement.attributes['src'] ??
              sourceElement.attributes['data-src'] ??
              sourceElement.attributes['data-url'] ??
              sourceElement.attributes['data-hls'] ??
              '';
          if (rawUrl.trim().isEmpty) continue;
          final qualityText = sourceElement.attributes['size'] ??
              sourceElement.attributes['label'] ??
              '720p';
          await addCandidate(
            rawUrl,
            base: watchResponse.finalUri,
            label: 'Akwam · مشاهدة $qualityText',
            referer: watchUri.toString(),
            quality: qualityFrom(qualityText),
          );
        }
      } catch (_) {
        // Keep any direct download links already discovered.
      }
    }

    return output;
  }

  @override
  Future<List<CinemaStreamSource>> resolve(String mediaPageUrl) async {
    final start = Uri.tryParse(mediaPageUrl);
    if (start == null || (start.scheme != 'http' && start.scheme != 'https')) {
      throw const FormatException('رابط صفحة العمل غير صالح');
    }

    // Prefer the provider-specific extraction contract used by the working
    // CloudStream Akwam extension. The general HTML crawler remains fallback.
    try {
      final pluginCompatibleLinks = await _resolveCloudStreamAkwamLinks(start);
      if (pluginCompatibleLinks.isNotEmpty) return pluginCompatibleLinks;
    } catch (_) {
      // Fall through to the existing bounded crawler if this path is unavailable.
    }

    final resolutionDeadline = DateTime.now().add(const Duration(seconds: 28));
    const maxVisitedPages = 12;
    const maxPendingPages = 12;
    const maxSources = 6;
    const ignoredExternalDomains = <String>{
      'facebook.com',
      'fb.com',
      'fb.watch',
      'instagram.com',
      'tiktok.com',
      'twitter.com',
      'x.com',
      'telegram.me',
      't.me',
      'pinterest.com',
      'themoviedb.org',
      'imdb.com',
      'thetvdb.com',
      'wikipedia.org',
      'youtube.com',
      'youtu.be',
    };

    final output = <CinemaStreamSource>[];
    final diagnostics = <String>[];
    final seenMedia = <String>{};
    final visited = <String>{};
    final queued = <String>{};
    final pending = <({Uri uri, String referer, String label, int depth})>[];

    void enqueue(Uri uri, String referer, String label, int depth) {
      if (depth > 4 || pending.length >= maxPendingPages) return;
      if (uri.scheme != 'http' && uri.scheme != 'https') return;
      if (visited.contains(uri.toString()) || !queued.add(uri.toString()))
        return;
      pending.add((uri: uri, referer: referer, label: label, depth: depth));
    }

    bool isMedia(Uri uri) {
      final path = uri.path.toLowerCase();
      return path.endsWith('.m3u8') ||
          path.endsWith('.mpd') ||
          path.endsWith('.mp4') ||
          path.endsWith('.m4v') ||
          path.endsWith('.webm') ||
          path.endsWith('.mov') ||
          path.endsWith('.mkv') ||
          path.endsWith('.ts');
    }

    bool isPlayerPage(Uri uri) {
      final path = uri.path.toLowerCase();
      return RegExp(r'/(?:watch|embed|player|server|download)(?:/|$)')
          .hasMatch(path);
    }

    bool isIgnoredExternalHost(String host) {
      final normalized = host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
      return ignoredExternalDomains.any(
        (domain) => normalized == domain || normalized.endsWith('.' + domain),
      );
    }

    bool isSameProviderHost(Uri target, Uri current) {
      final targetHost = target.host.toLowerCase();
      final currentHost = current.host.toLowerCase();
      return targetHost == currentHost ||
          targetHost.endsWith('.' + currentHost) ||
          currentHost.endsWith('.' + targetHost);
    }

    bool shouldQueuePlayerPage(
      Uri target,
      Uri current, {
      required bool allowExternalPlayer,
    }) {
      if ((target.scheme != 'http' && target.scheme != 'https') ||
          target.host.isEmpty ||
          isIgnoredExternalHost(target.host)) {
        return false;
      }
      final sameProvider = isSameProviderHost(target, current);
      if (sameProvider) return isPlayerPage(target);
      // Cross-domain URLs are followed only when discovered in an explicit
      // iframe/player/server control, never merely because an anchor is external.
      return allowExternalPlayer;
    }

    final first = await fetch(
      start,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    ).timeout(const Duration(seconds: 10));
    enqueue(first.finalUri, _baseUri.toString(), 'Akwam', 0);

    var pageCount = 0;
    while (pending.isNotEmpty &&
        pageCount < maxVisitedPages &&
        output.length < maxSources &&
        DateTime.now().isBefore(resolutionDeadline)) {
      final item = pending.removeAt(0);
      if (!visited.add(item.uri.toString())) continue;
      pageCount++;

      CinemaHttpResponse response;
      try {
        response = item.depth == 0
            ? first
            : await fetch(
                item.uri,
                userAgent: _userAgent,
                referer: item.referer,
              ).timeout(const Duration(seconds: 8));
      } catch (error) {
        diagnostics.add(
          'تعذر جلب صفحة سيرفر ' +
              item.uri.host +
              ' (' +
              error.runtimeType.toString() +
              ')',
        );
        continue;
      }

      final document = html_parser.parse(response.body);
      final cookie =
          cookieHeader(response.finalUri)[HttpHeaders.cookieHeader] ?? '';

      Future<void> consider(
        String raw,
        String label, {
        int? quality,
        bool explicitMedia = false,
        bool allowExternalPlayer = false,
      }) async {
        if (output.length >= maxSources ||
            DateTime.now().isAfter(resolutionDeadline)) {
          return;
        }
        var value = raw
            .trim()
            .replaceFirst(RegExp(r'''[)'";,]+$'''), '')
            .replaceAll('&amp;', '&')
            .replaceAll(r'\/', '/')
            .replaceAll(r'\u0026', '&')
            .replaceAll(r'\\u0026', '&')
            .replaceAll('&quot;', '"')
            .replaceAll('&#038;', '&');
        if (value.isEmpty || value == '#' || value.startsWith('javascript:'))
          return;
        final target = absolute(value, response.finalUri).removeFragment();
        if (target == response.finalUri || isIgnoredExternalHost(target.host))
          return;

        if (isMedia(target) || explicitMedia) {
          final remaining = resolutionDeadline.difference(DateTime.now());
          if (remaining <= Duration.zero) return;
          try {
            await validateMedia(
              output,
              seenMedia,
              target,
              userAgent: _userAgent,
              referer: response.finalUri.toString(),
              name: label,
              cookie: cookie,
              quality: quality,
              explicitMedia: explicitMedia || isMedia(target),
              diagnostics: diagnostics,
            ).timeout(remaining);
          } on TimeoutException {
            diagnostics.add('انتهت المهلة الآمنة أثناء فحص رابط وسائط.');
          }
        } else if (shouldQueuePlayerPage(
          target,
          response.finalUri,
          allowExternalPlayer: allowExternalPlayer,
        )) {
          enqueue(target, response.finalUri.toString(), label, item.depth + 1);
        }
      }

      // Direct video tags and lazy-loaded sources.
      for (final element in document.querySelectorAll(
        'video[src], source[src], video[data-src], source[data-src], '
        'video[data-url], source[data-url], video[data-hls], source[data-hls]',
      )) {
        final raw = element.attributes['src'] ??
            element.attributes['data-src'] ??
            element.attributes['data-url'] ??
            element.attributes['data-hls'] ??
            '';
        final qualityText =
            element.attributes['label'] ?? element.attributes['size'] ?? '';
        await consider(
          raw,
          item.label +
              ' · ' +
              (qualityText.isEmpty ? 'مشغل مباشر' : qualityText),
          quality: int.tryParse(
            RegExp(r'\d{3,4}').firstMatch(qualityText)?.group(0) ?? '',
          ),
          explicitMedia: true,
        );
      }

      // Iframes and player/server data attributes.
      for (final element in document.querySelectorAll(
        'iframe[src], iframe[data-src], iframe[data-lazy-src], '
        '[data-url], [data-href], [data-link], [data-embed], [data-player], '
        '[data-video], [data-server], [data-src], [data-hls]',
      )) {
        final identity = '${element.id} ${element.className}'.toLowerCase();
        final playerContext =
            (element.localName ?? '').toLowerCase() == 'iframe' ||
                RegExp(
                  r'(player|server|watch|embed|video|stream)',
                  caseSensitive: false,
                ).hasMatch(identity) ||
                <String>[
                  'data-embed',
                  'data-player',
                  'data-server',
                  'data-hls',
                ].any(element.attributes.containsKey);
        if (!playerContext) continue;
        for (final key in <String>[
          'src',
          'data-src',
          'data-lazy-src',
          'data-url',
          'data-href',
          'data-link',
          'data-embed',
          'data-player',
          'data-video',
          'data-server',
          'data-hls',
        ]) {
          final raw = element.attributes[key];
          if (raw != null && raw.trim().isNotEmpty) {
            await consider(
              raw,
              item.label + ' · مشغل/سيرفر',
              allowExternalPlayer: playerContext,
            );
          }
        }
      }

      // Akwam's watch button can have href="#" and its real URL in onclick.
      for (final element in document.querySelectorAll(
        'a[href], button[onclick], [role="button"][onclick], '
        '.link-show, .server, .server-item, .watch, .watch-server',
      )) {
        final textLabel = element.text.trim();
        final classes = element.className.toLowerCase();
        final looksLikeServer = classes.contains('link-show') ||
            classes.contains('server') ||
            classes.contains('watch') ||
            classes.contains('player') ||
            classes.contains('embed') ||
            classes.contains('stream') ||
            textLabel.contains('مشاهدة') ||
            textLabel.toLowerCase().contains('watch') ||
            RegExp(r'\b(360|480|720|1080|2160)p?\b').hasMatch(textLabel);

        final href = element.attributes['href'] ?? '';
        final hrefTarget = href.isEmpty
            ? null
            : absolute(href, response.finalUri).removeFragment();
        if (href.isNotEmpty &&
            href != '#' &&
            (looksLikeServer ||
                (hrefTarget != null &&
                    shouldQueuePlayerPage(
                      hrefTarget,
                      response.finalUri,
                      allowExternalPlayer: false,
                    )))) {
          await consider(
            href,
            item.label + ' · ' + (textLabel.isEmpty ? 'رابط سيرفر' : textLabel),
            allowExternalPlayer: looksLikeServer,
          );
        }

        final onclick = element.attributes['onclick'] ?? '';
        final onclickLooksLikePlayer = RegExp(
          r'(server|player|stream|embed|video)',
          caseSensitive: false,
        ).hasMatch(onclick);
        if (looksLikeServer || onclickLooksLikePlayer) {
          for (final key in <String>[
            'data-url',
            'data-href',
            'data-link',
            'data-embed',
            'data-player',
            'data-server',
            'data-src',
          ]) {
            final raw = element.attributes[key] ?? '';
            if (raw.isNotEmpty) {
              await consider(
                raw,
                item.label +
                    ' · ' +
                    (textLabel.isEmpty ? 'اختيار سيرفر' : textLabel),
                allowExternalPlayer: true,
              );
            }
          }
          final pattern = RegExp(
            r'''(?:https?:\/\/|\/)[A-Za-z0-9._~:/?#\[\]@!$&()*+,;=%-]+''',
          );
          for (final match in pattern.allMatches(onclick)) {
            await consider(
              match.group(0) ?? '',
              item.label + ' · onclick',
              allowExternalPlayer: true,
            );
          }
        }
      }

      // Player configuration URLs embedded in inline scripts, including
      // escaped URLs and common base64 atob()/data-config payloads.
      for (final script in document.querySelectorAll('script')) {
        final source = script.text
            .replaceAll(r'\/', '/')
            .replaceAll(r'\u0026', '&')
            .replaceAll(r'\\u0026', '&')
            .replaceAll('&amp;', '&');
        final pattern = RegExp(
          r'''(?:https?:\/\/|\/)[A-Za-z0-9._~:/?#\[\]@!$&()*+,;=%-]+''',
          caseSensitive: false,
        );
        for (final match in pattern.allMatches(source)) {
          final raw = match.group(0) ?? '';
          final target = absolute(raw, response.finalUri);
          if (isMedia(target) || isPlayerPage(target)) {
            await consider(
              raw,
              item.label + ' · إعدادات المشغل',
              allowExternalPlayer: isPlayerPage(target),
            );
          }
        }

        final encoded = RegExp(
          r'''(?:atob\s*\(\s*['"]|data-config\s*=\s*['"])([A-Za-z0-9+/=_-]{24,})''',
        );
        for (final match in encoded.allMatches(source)) {
          try {
            final decoded = utf8.decode(
              base64.decode(base64Url.normalize(match.group(1) ?? '')),
              allowMalformed: true,
            );
            for (final urlMatch in pattern.allMatches(decoded)) {
              final raw = urlMatch.group(0) ?? '';
              final target = absolute(raw, response.finalUri);
              if (isMedia(target) || isPlayerPage(target)) {
                await consider(
                  raw,
                  item.label + ' · إعدادات مشغل مشفرة',
                  allowExternalPlayer: isPlayerPage(target),
                );
              }
            }
          } catch (_) {
            // Ignore unrelated encoded script data.
          }
        }
      }
    }

    if (DateTime.now().isAfter(resolutionDeadline)) {
      diagnostics.add('أوقف محرك السينما البحث بعد انتهاء المهلة الآمنة.');
    }
    if (output.isEmpty) {
      throw CinemaResolutionException(
        'لم يعثر محرك السينما على رابط يمكن تأكيده أو تجربته داخل المشغل.',
        diagnostics.isEmpty
            ? const <String>[
                'لم يعرض HTML رابط وسائط مباشرًا أو صفحة سيرفر قابلة للتتبع.',
              ]
            : diagnostics,
      );
    }
    return output;
  }
}

class CinemaDimaToonConnector extends _CinemaConnectorBase
    with _CinemaCatalogOperations
    implements CinemaCatalogConnector {
  CinemaDimaToonConnector({super.transport});
  static final CinemaDimaToonConnector instance = CinemaDimaToonConnector();
  static const String _userAgent =
      'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
  final Uri _baseUri = Uri.parse('https://www.dima-toon.com/');

  @override
  String get id => 'dima-toon';
  @override
  String get name => 'Dima Toon';
  @override
  bool supports(CinemaCategory category) =>
      category == CinemaCategory.cartoon || category == CinemaCategory.anime;

  CinemaWork? _parseCard(dom.Element card, Uri base, CinemaCategory category) {
    final anchor = card.querySelector('a.eael-grid-post-link') ??
        card.querySelector('a[href]');
    final altTitle = card.querySelector('p, .episode-title')?.text.trim() ?? '';
    final title =
        anchor?.text.trim().isNotEmpty == true ? anchor!.text.trim() : altTitle;
    final raw = anchor?.attributes['href'] ?? '';
    if (title.isEmpty || raw.isEmpty) return null;
    final uri = absolute(raw, base).removeFragment();
    final image = poster(card, base);
    return CinemaWork(
      title: title,
      url: uri.toString(),
      category: category,
      providerId: id,
      posterUrl: image.isEmpty ? null : image,
    );
  }

  @override
  Future<List<CinemaWork>> browse(
    CinemaCategory category, {
    int page = 1,
  }) async {
    if (!supports(category) || page != 1) return const <CinemaWork>[];
    final response = await fetch(
      _baseUri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    );
    final document = html_parser.parse(response.body);
    final output = <CinemaWork>[];
    final seen = <String>{};
    for (final card in document.querySelectorAll(
      '#cartoon-list div.cartoon-item, #cartoon-episodes-container div.episode-card',
    )) {
      final work = _parseCard(card, response.finalUri, category);
      if (work != null && seen.add(work.url)) output.add(work);
    }
    return output;
  }

  @override
  Future<List<CinemaWork>> search(
    String query,
    CinemaCategory category, {
    int page = 1,
  }) async {
    final term = query.trim();
    if (!supports(category) || term.isEmpty || page != 1)
      return const <CinemaWork>[];
    final uri = _baseUri.replace(queryParameters: <String, String>{'s': term});
    final response = await fetch(
      uri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
      extraHeaders: const <String, String>{
        'X-Requested-With': 'XMLHttpRequest',
      },
    );
    final document = html_parser.parse(response.body);
    final output = <CinemaWork>[];
    final seen = <String>{};
    for (final card in document.querySelectorAll('article.eael-grid-post')) {
      final work = _parseCard(card, response.finalUri, category);
      if (work != null && seen.add(work.url)) output.add(work);
    }
    return output;
  }

  @override
  Future<CinemaDetails> details(CinemaWork work) async {
    final uri = Uri.parse(work.url);
    final response = await fetch(
      uri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    );
    final document = html_parser.parse(response.body);
    final isEpisode = uri.path.contains('/cartoon-episode/');
    final title = isEpisode
        ? (document.querySelector('h1.xpro-post-title')?.text.trim() ??
            document.querySelector('title')?.text.split('|').first.trim() ??
            work.title)
        : (document.querySelector('h1.anime-title')?.text.trim() ?? work.title);
    final posterUrl = isEpisode
        ? document
            .querySelector('div.elementor-element-e7ee95b img')
            ?.attributes['src']
        : document.querySelector('div.cartoon-image img')?.attributes['src'];
    final description = isEpisode
        ? document
                .querySelector('div.elementor-element-024e1d8')
                ?.text
                .trim() ??
            ''
        : document.querySelector('div.brief-story p')?.text.trim() ?? '';
    final episodes = <CinemaEpisode>[];
    if (!isEpisode) {
      for (final anchor in document.querySelectorAll(
        'div.episodes-grid div.episode-box a',
      )) {
        final raw = anchor.attributes['href'] ?? '';
        final episodeTitle = anchor.text.trim();
        if (raw.isEmpty || episodeTitle.isEmpty) continue;
        episodes.add(
          CinemaEpisode(
            title: episodeTitle,
            url: absolute(raw, response.finalUri).toString(),
            number: episodeNumber(episodeTitle),
            season: 1,
          ),
        );
      }
      episodes.sort((a, b) => (a.number ?? 9999).compareTo(b.number ?? 9999));
    }
    final resolvedPoster = posterUrl == null || posterUrl.trim().isEmpty
        ? work.posterUrl
        : absolute(posterUrl, response.finalUri).toString();
    final updatedWork = CinemaWork(
      title: title,
      url: work.url,
      category: work.category,
      providerId: id,
      posterUrl: resolvedPoster,
      description: description,
    );
    return CinemaDetails(
      work: updatedWork,
      title: title,
      description: description,
      backgroundUrl: resolvedPoster,
      seasons: episodes.isEmpty
          ? const <CinemaSeason>[]
          : <CinemaSeason>[
              CinemaSeason(number: 1, title: 'الحلقات', episodes: episodes),
            ],
    );
  }

  @override
  Future<List<CinemaStreamSource>> resolve(String mediaPageUrl) async {
    final uri = Uri.tryParse(mediaPageUrl);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      throw const FormatException('رابط الحلقة غير صالح');
    }
    final response = await fetch(
      uri,
      userAgent: _userAgent,
      referer: _baseUri.toString(),
    );
    final document = html_parser.parse(response.body);
    final raw = document
            .querySelector('video.easy-video-player > source')
            ?.attributes['src']
            ?.trim() ??
        '';
    if (raw.isEmpty) {
      throw const CinemaResolutionException(
        'لم يعثر محلل Dima Toon على video/source في صفحة الحلقة.',
      );
    }
    final target = absolute(raw, response.finalUri);
    // Dima Toon (re-3arabi) does not require .mp4/.m3u8 in the URL. Its
    // plugin passes extensionless media to the extractor and trusts the
    // response MIME/body to identify HLS or progressive video. An HTML hoster
    // page is deliberately rejected here and handled by Aram's internal
    // WebView extractor, never passed to the video player as media.
    final output = <CinemaStreamSource>[];
    await validateMedia(
      output,
      <String>{},
      target,
      userAgent: _userAgent,
      referer: response.finalUri.toString(),
      name: 'Dima Toon',
      cookie: cookieHeader(response.finalUri)[HttpHeaders.cookieHeader] ?? '',
      explicitMedia: false,
    );
    if (output.isEmpty) {
      throw const CinemaResolutionException(
        'رابط Dima Toon ليس وسيطًا مباشرًا مؤكدًا؛ يجب تتبّع صفحة المستضيف داخليًا.',
      );
    }
    return output;
  }
}

/// Native best-effort adapter for catalogue providers whose public HTML
/// structure can be parsed without loading the CloudStream plugin runtime.
/// Site-specific selectors live in cinema_provider_profiles.dart.
class CinemaConfiguredProviderConnector extends _CinemaConnectorBase
    with _CinemaCatalogOperations
    implements CinemaCatalogConnector {
  CinemaConfiguredProviderConnector(this.provider, {CinemaTransport? transport})
      : super(transport: transport);

  final CinemaProvider provider;
  static const String _userAgent =
      'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';

  CinemaProviderProfile get _profile =>
      cinemaProviderProfiles[provider.id] ??
      CinemaProviderProfile(
        id: provider.id,
        cardSelectors: 'article, .card, .item, [class*="GridItem"]',
      );

  @override
  String get id => provider.id;
  @override
  String get name => provider.name;

  Uri get _siteUri {
    final raw = _profile.baseUrl ?? provider.homeUrl;
    if (raw == null || raw.trim().isEmpty) {
      throw StateError('المصدر لا يوفّر عنوان ويب عامًا.');
    }
    var uri = Uri.parse(raw.trim());
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw const FormatException('عنوان المصدر غير صالح.');
    }
    // Normalize root URLs as well as path-based home pages. A URL such as
    // https://anime3rb.com has an empty URI path until normalized, while HTTP
    // requests and the test transport use '/'. Keep both representations aligned.
    if (_profile.apiKind != 'restricted') {
      if (uri.path.isEmpty) {
        uri = uri.replace(path: '/');
      } else if (!uri.path.endsWith('/')) {
        uri = uri.replace(path: '${uri.path}/');
      }
    }
    return uri;
  }

  bool get _apiV2 => _profile.apiKind == 'catalogV2';
  bool get _restrictedApi => _profile.apiKind == 'restricted';

  @override
  bool supports(CinemaCategory category) =>
      provider.categories.contains(category);

  Map<String, dynamic> _stringMap(dynamic value) {
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  String _firstText(Map<String, dynamic> value, List<String> keys) {
    for (final key in keys) {
      final raw = value[key];
      if (raw == null) continue;
      if (raw is Map || raw is List) continue;
      final text = raw.toString().trim();
      if (text.isNotEmpty && text != 'null') return text;
    }
    return '';
  }

  List<Map<String, dynamic>> _jsonRows(dynamic value) {
    if (value is List) {
      return value.map(_stringMap).where((map) => map.isNotEmpty).toList();
    }
    final map = _stringMap(value);
    for (final key in const <String>[
      'data',
      'items',
      'results',
      'videos',
      'media',
      'content',
      'list',
      'episodes',
      'seasons',
      'result',
    ]) {
      final nested = map[key];
      if (nested is List) {
        return nested.map(_stringMap).where((item) => item.isNotEmpty).toList();
      }
      if (nested is Map) {
        final rows = _jsonRows(nested);
        if (rows.isNotEmpty) return rows;
      }
    }
    return map.isEmpty ? <Map<String, dynamic>>[] : <Map<String, dynamic>>[map];
  }

  Uri _apiUri(
    String endpoint, [
    Map<String, String> params = const <String, String>{},
  ]) {
    final site = _siteUri;
    return Uri(
      scheme: site.scheme,
      userInfo: site.userInfo,
      host: site.host,
      port: site.hasPort ? site.port : null,
      path: '/api/android/${endpoint.replaceFirst(RegExp(r'^/+'), '')}',
      queryParameters: params.isEmpty ? null : params,
    );
  }

  Future<CinemaHttpResponse> _apiGet(
    String endpoint, [
    Map<String, String> params = const <String, String>{},
  ]) async {
    return fetch(
      _apiUri(endpoint, params),
      userAgent: _userAgent,
      referer: _siteUri.toString(),
      extraHeaders: const <String, String>{
        'Accept': 'application/json, text/plain, */*',
        'Content-Type': 'application/json',
      },
    ).timeout(const Duration(seconds: 12));
  }

  dynamic _decodeJson(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      return null;
    }
  }

  String _apiItemUrl(String itemId, {bool episode = false}) {
    final site = _siteUri;
    final kind = episode ? '__aram_api_episode__' : '__aram_api_item__';
    return site
        .replace(path: '/$kind/${Uri.encodeComponent(itemId)}')
        .toString();
  }

  String _apiIdFromUrl(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null || uri.pathSegments.isEmpty) return '';
    return safeDecodeUriComponent(uri.pathSegments.last);
  }

  int? _apiMilliseconds(Map<String, dynamic> item, List<String> keys) {
    for (final key in keys) {
      final raw = item[key];
      if (raw == null) continue;
      if (raw is num) return raw.round();
      final text = raw.toString().trim();
      if (text.isEmpty) continue;
      if (text.contains(':')) {
        final parts = text.split(':');
        final numbers = parts.map(double.tryParse).toList();
        if (numbers.any((value) => value == null)) continue;
        var seconds = 0.0;
        for (final part in numbers) {
          seconds = seconds * 60 + part!;
        }
        return (seconds * 1000).round();
      }
      return int.tryParse(text) ?? double.tryParse(text)?.round();
    }
    return null;
  }

  bool _apiRowLooksLikeAnime(Map<String, dynamic> item) {
    const fields = <String>[
      'ar_title',
      'en_title',
      'title',
      'name',
      'genre',
      'genres',
      'category',
      'categories',
      'subCategory',
      'sub_category',
      'tags',
      'description',
      'ar_content',
      'contentType',
      'mediaType',
    ];
    String flatten(dynamic value) {
      if (value == null) return '';
      if (value is Map) return value.values.map(flatten).join(' ');
      if (value is Iterable) return value.map(flatten).join(' ');
      return value.toString();
    }

    final searchable =
        fields.map((key) => flatten(item[key])).join(' ').toLowerCase();
    return RegExp(r'anime|animation|animated|أنمي|انمي|مانغا|manga')
        .hasMatch(searchable);
  }

  CinemaWork? _apiWorkFromMap(
    Map<String, dynamic> item,
    CinemaCategory category,
  ) {
    final itemId = _firstText(item, <String>[
      'nb',
      'id',
      'featured_id',
      'videoId',
      'video_id',
      'media_id',
      'idVideo',
    ]);
    final title = _firstText(item, <String>[
      'ar_title',
      'title',
      'name',
      'videoTitle',
      'titleAr',
      'en_title',
    ]);
    if (itemId.isEmpty || title.isEmpty) return null;
    final image = _firstText(item, <String>[
      'imgObjUrl',
      'poster_path',
      'poster',
      'image',
      'imageUrl',
      'thumbnail',
    ]);
    final parsedPoster =
        image.isEmpty ? null : absolute(image, _siteUri).toString();
    final year = int.tryParse(
      _firstText(item, <String>['year', 'release_year']),
    );
    final rating = sanitizeCinemaRating(
      double.tryParse(_firstText(item, <String>['stars', 'rating', 'rate'])),
    );
    return CinemaWork(
      title: title,
      url: _apiItemUrl(itemId),
      category: category,
      providerId: id,
      posterUrl: parsedPoster,
      year: year,
      rating: rating,
      description: _firstText(item, <String>[
        'ar_content',
        'en_content',
        'description',
        'plot',
      ]),
    );
  }

  static const String _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  /// Fetch with one retry under a desktop user-agent: several sources
  /// reject the mobile agent or reset the first connection, and a
  /// single honest retry keeps the connector working without touching
  /// any login/paywall/protection challenge.
  Future<CinemaHttpResponse> _fetchPage(Uri uri) async {
    try {
      return await fetch(
        uri,
        userAgent: _userAgent,
        referer: _siteUri.toString(),
      ).timeout(const Duration(seconds: 12));
    } catch (_) {
      return fetch(
        uri,
        userAgent: _desktopUserAgent,
        referer: _siteUri.toString(),
      ).timeout(const Duration(seconds: 12));
    }
  }

  @override
  Future<List<CinemaWork>> browse(
    CinemaCategory category, {
    int page = 1,
  }) async {
    if (!supports(category) || page < 1) return const <CinemaWork>[];
    if (_restrictedApi) return const <CinemaWork>[];
    // YouTube homepage is not a cinema catalogue; search only.
    if (provider.id == 'youtube') return const <CinemaWork>[];
    if (_apiV2) {
      try {
        return await _browseApiV2(category, page: page);
      } catch (_) {
        return const <CinemaWork>[];
      }
    }

    final uris = _browseUris(category, page);
    final results = <CinemaWork>[];
    final seen = <String>{};
    for (final uri in uris.take(2)) {
      try {
        final response = await _fetchPage(uri);
        final document = html_parser.parse(response.body);
        for (final card in _cardsFrom(document)) {
          final work = _parseCard(card, response.finalUri, category);
          if (work != null &&
              _matchesCategory(work, category) &&
              seen.add(work.url)) {
            results.add(work);
          }
        }
        if (results.isNotEmpty) break;
      } catch (_) {
        // Each provider is isolated: a blocked domain must not break other sources.
      }
    }
    return results;
  }

  List<Uri> _browseUris(CinemaCategory category, int page) {
    final site = _siteUri;
    final configured =
        _profile.categoryPaths[category] ?? provider.categoryPaths[category];
    final routes = <Uri>[];
    if (configured != null && configured.trim().isNotEmpty) {
      final parsed = Uri.tryParse(configured.trim());
      final uri = parsed != null && parsed.hasScheme
          ? parsed
          : site.resolve(configured.trim());
      routes.add(uri);
      if (site.toString() != uri.toString()) routes.add(site);
    } else {
      final start = provider.startUrl(category);
      var parsed = start == null ? site : (Uri.tryParse(start) ?? site);
      if (parsed.path.isEmpty) parsed = parsed.replace(path: '/');
      routes.add(parsed);
    }
    return routes.map((uri) {
      if (page <= 1) return uri;
      if (uri.queryParameters.isNotEmpty) {
        return uri.replace(
          queryParameters: <String, String>{
            ...uri.queryParameters,
            'page': page.toString(),
          },
        );
      }
      final cleanPath = uri.path.endsWith('/') ? uri.path : '${uri.path}/';
      return uri.replace(path: '${cleanPath}page/$page/');
    }).toList(growable: false);
  }

  bool _matchesCategory(CinemaWork work, CinemaCategory category) {
    final path = (Uri.tryParse(work.url)?.path ?? '').toLowerCase();
    if (category == CinemaCategory.movie &&
        RegExp(r'/(series|season|episode|episodes)(/|$)').hasMatch(path))
      return false;
    if (category == CinemaCategory.series &&
        RegExp(r'/(movie|movies|film|films)(/|$)').hasMatch(path)) return false;
    return true;
  }

  /// Profile cards first; if a site changed its markup and the profile
  /// selectors match nothing, fall back to generic poster anchors so the
  /// connector keeps working instead of returning an empty library.
  List<dom.Element> _cardsFrom(dom.Document document) {
    final cards = document.querySelectorAll(_profile.cardSelectors);
    if (cards.isNotEmpty) return cards;
    return document.querySelectorAll(
      'a[href]:has(img), article, .item, .card, [class*="card"], '
      '[class*="poster"], [class*="movie"], [class*="show"]',
    );
  }

  CinemaWork? _parseCard(dom.Element card, Uri base, CinemaCategory category) {
    dom.Element? anchor;
    if ((card.localName ?? '').toLowerCase() == 'a' &&
        (card.attributes['href'] ?? '').isNotEmpty) {
      anchor = card;
    }
    anchor ??= card.querySelector('a[href]');
    final rawUrl =
        (anchor?.attributes['href'] ?? card.attributes['href'] ?? '').trim();
    if (rawUrl.isEmpty || rawUrl == '#' || rawUrl.startsWith('javascript:'))
      return null;
    final uri = absolute(rawUrl, base).removeFragment();
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    final titleElement = card.querySelector(_profile.titleSelectors);
    var title = (titleElement?.text ?? '').trim();
    if (title.isEmpty) {
      title = (anchor?.attributes['aria-label'] ?? '').trim();
    }
    if (title.isEmpty) title = (anchor?.text ?? card.text).trim();
    if (title.isEmpty)
      title = (anchor?.attributes['title'] ?? card.attributes['title'] ?? '')
          .trim();
    if (title.isEmpty)
      title = (card.querySelector('img')?.attributes['alt'] ?? '').trim();
    title = title.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (title.length < 2 || title.length > 240) return null;
    if (uri.path.toLowerCase().endsWith('.jpg') ||
        uri.path.toLowerCase().endsWith('.png') ||
        uri.path.toLowerCase().endsWith('.webp') ||
        uri.path.toLowerCase().endsWith('.css') ||
        uri.path.toLowerCase().endsWith('.js')) return null;
    final image = poster(card, base);
    final text = card.text;
    return CinemaWork(
      title: title,
      url: uri.toString(),
      category: category,
      providerId: id,
      posterUrl: image.isEmpty ? null : image,
      year: yearFrom(text),
      rating: ratingFrom(text),
    );
  }

  Future<List<CinemaWork>> _searchAnime3rb(String query) async {
    try {
      final home = await fetch(
        _siteUri,
        userAgent: _anime3rbUserAgent,
        referer: _siteUri.toString(),
      ).timeout(const Duration(seconds: 10));
      final document = html_parser.parse(home.body);
      final script = document.querySelector('script[data-csrf]');
      final csrf = (script?.attributes['data-csrf'] ?? '').trim();
      dom.Element? livewireForm;
      for (final form in document.querySelectorAll('form')) {
        if (form.attributes.containsKey('wire:id')) {
          livewireForm = form;
          break;
        }
      }
      final snapshot = livewireForm?.attributes['wire:snapshot'] ?? '';
      if (csrf.isEmpty || snapshot.isEmpty) return const <CinemaWork>[];
      final updateRaw = (script?.attributes['data-update-uri'] ?? '').trim();
      final updateUri = updateRaw.isEmpty
          ? _siteUri.resolve('/livewire/update')
          : absolute(updateRaw, home.finalUri);
      final payload = jsonEncode(<String, dynamic>{
        '_token': csrf,
        'components': <Map<String, dynamic>>[
          <String, dynamic>{
            'snapshot': snapshot,
            'updates': <String, String>{'query': query},
            'calls': <dynamic>[],
          },
        ],
      });
      final response = await post(
        updateUri,
        userAgent: _anime3rbUserAgent,
        referer: '${_siteUri.scheme}://${_siteUri.authority}/',
        body: payload,
        extraHeaders: <String, String>{
          HttpHeaders.acceptHeader: '*/*',
          HttpHeaders.contentTypeHeader: 'application/json',
          'X-Livewire': '1',
          'Sec-Fetch-Site': 'same-origin',
          'Origin': '${_siteUri.scheme}://${_siteUri.authority}',
        },
      ).timeout(const Duration(seconds: 10));
      final root = _stringMap(_decodeJson(response.body));
      final components = root['components'];
      if (components is! List || components.isEmpty)
        return const <CinemaWork>[];
      final component = _stringMap(components.first);
      final effects = _stringMap(component['effects']);
      final html = effects['html']?.toString() ?? '';
      if (html.isEmpty) return const <CinemaWork>[];
      final resultsDocument = html_parser.parse(html);
      final output = <CinemaWork>[];
      final seen = <String>{};
      for (final card in resultsDocument.querySelectorAll(
        'a.simple-title-card',
      )) {
        final work = _parseCard(card, home.finalUri, CinemaCategory.anime);
        if (work != null && seen.add(work.url)) output.add(work);
      }
      return output;
    } catch (_) {
      return const <CinemaWork>[];
    }
  }

  @override
  Future<List<CinemaWork>> search(
    String query,
    CinemaCategory category, {
    int page = 1,
  }) async {
    final term = query.trim();
    if (!supports(category) || term.isEmpty || page < 1 || _restrictedApi) {
      return const <CinemaWork>[];
    }
    if (provider.id == 'anime3rb') {
      if (page > 1) return const <CinemaWork>[];
      return _searchAnime3rb(term);
    }
    if (_apiV2) {
      try {
        return await _searchApiV2(term, category, page: page);
      } catch (_) {
        return const <CinemaWork>[];
      }
    }
    String? raw;
    if (provider.id == 'youtube') {
      raw = _siteUri.replace(
        path: '/results',
        queryParameters: <String, String>{'search_query': term},
      ).toString();
    } else {
      raw = provider.searchUrl(term, category);
    }
    if (raw == null || raw.trim().isEmpty) return const <CinemaWork>[];
    var uri = Uri.tryParse(raw.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return const <CinemaWork>[];
    }
    if (page > 1) {
      uri = uri.replace(
        queryParameters: <String, String>{
          ...uri.queryParameters,
          'page': page.toString(),
        },
      );
    }
    try {
      final response = await _fetchPage(uri);
      final document = html_parser.parse(response.body);
      final output = <CinemaWork>[];
      final seen = <String>{};
      for (final card in _cardsFrom(document)) {
        final work = _parseCard(card, response.finalUri, category);
        if (work != null &&
            _matchesCategory(work, category) &&
            seen.add(work.url)) {
          output.add(work);
        }
      }
      return output;
    } catch (_) {
      return const <CinemaWork>[];
    }
  }

  @override
  Future<CinemaDetails> details(CinemaWork work) async {
    if (_restrictedApi) {
      throw CinemaResolutionException(
        'لا يمكن لهذا المصدر تحميل التفاصيل بهذه النسخة: ${_profile.limitation}',
      );
    }
    if (_apiV2) return _detailsApiV2(work);

    final pageUri = Uri.tryParse(work.url);
    if (pageUri == null ||
        (pageUri.scheme != 'http' && pageUri.scheme != 'https')) {
      throw const FormatException('رابط صفحة العمل غير صالح.');
    }
    // نفس إعادة محاولة وكيل سطح المكتب المستعملة في التصفح/البحث:
    // بعض المصادر ترفض وكيل الهاتف أو تقطع أول اتصال.
    final response = await _fetchPage(pageUri);
    final document = html_parser.parse(response.body);
    final documentText = document.text ?? '';
    final title = _firstNodeText(
          document,
          _profile.detailsTitleSelectors ?? _profile.titleSelectors,
        ) ??
        _firstNodeText(document, 'h1, [property="og:title"], title') ??
        work.title;
    final posterRaw = document
            .querySelector('meta[property="og:image"]')
            ?.attributes['content'] ??
        document
            .querySelector('meta[name="twitter:image"]')
            ?.attributes['content'] ??
        poster(document.body ?? document.documentElement!, response.finalUri);
    final posterUrl = posterRaw.trim().isEmpty
        ? work.posterUrl
        : absolute(posterRaw, response.finalUri).toString();
    final description = _firstNodeText(document, 'meta[name="description"]') ??
        _firstNodeText(document, 'meta[property="og:description"]') ??
        plotFrom(document);
    final year = yearFrom(documentText) ?? work.year;
    final genres = document
        .querySelectorAll(
          'a[href*="genre"], a[href*="category"], .genre a, .genres a',
        )
        .map((element) => element.text.trim())
        .where((value) => value.isNotEmpty && value.length < 50)
        .toSet()
        .toList(growable: false);

    final episodeGroups = <int, List<CinemaEpisode>>{};
    final seenEpisodes = <String>{};
    final episodeAnchors = document.querySelectorAll(_profile.episodeSelectors);
    for (final anchor in episodeAnchors) {
      final raw = (anchor.attributes['href'] ?? '').trim();
      if (raw.isEmpty || raw == '#' || raw.startsWith('javascript:')) continue;
      final episodeUri = absolute(raw, response.finalUri).removeFragment();
      // Carateen watch pages mix related shows with real episodes
      // (/watch/{showId}/{episodeId}); keep only this show's episodes.
      final showPath = pageUri.path.replaceFirst(RegExp(r'/+$'), '');
      if (provider.id == 'carateen' &&
          !episodeUri.path.startsWith('$showPath/')) {
        continue;
      }
      if ((episodeUri.scheme != 'http' && episodeUri.scheme != 'https') ||
          episodeUri.host.isEmpty ||
          episodeUri == response.finalUri ||
          _looksLikeAsset(episodeUri) ||
          !seenEpisodes.add(episodeUri.toString())) continue;
      var episodeTitle = anchor.text.trim();
      if (provider.id == 'anime3rb') {
        final videoData = anchor.querySelector('.video-data');
        final parts = videoData?.children ?? const <dom.Element>[];
        if (parts.length > 1) episodeTitle = parts[1].text.trim();
        if (episodeTitle.isEmpty && parts.isNotEmpty)
          episodeTitle = parts.first.text.trim();
        if (episodeTitle.isEmpty)
          episodeTitle = (anchor.querySelector('p.number')?.text ?? '').trim();
      }
      if (episodeTitle.isEmpty)
        episodeTitle = (anchor.attributes['title'] ?? '').trim();
      if (episodeTitle.isEmpty)
        episodeTitle = (anchor.attributes['aria-label'] ?? '').trim();
      if (episodeTitle.isEmpty)
        episodeTitle =
            (anchor.querySelector('img')?.attributes['alt'] ?? '').trim();
      // رقم الحلقة من نص الرابط نفسه أولاً: نص الحاوية الأب يجمع
      // كل الحلقات فيعطي آخر رقم لكل رابط ويكسر الترتيب.
      final parsedEpisodeNumber = episodeNumber(anchor.text) ??
          episodeNumber(anchor.parent?.text ?? '');
      if (episodeTitle.isEmpty && parsedEpisodeNumber != null)
        episodeTitle = 'الحلقة $parsedEpisodeNumber';
      if (episodeTitle.isEmpty || episodeTitle.length > 240) continue;
      final contextText = '${anchor.parent?.text ?? ''} ${anchor.text}';
      final seasonMatch = RegExp(
        r'(?:season|الموسم|موسم)\s*[-#:]?\s*(\d+)',
        caseSensitive: false,
      ).firstMatch(contextText);
      final season = int.tryParse(seasonMatch?.group(1) ?? '') ?? 1;
      episodeGroups.putIfAbsent(season, () => <CinemaEpisode>[]).add(
            CinemaEpisode(
              title: episodeTitle,
              url: episodeUri.toString(),
              season: season,
              number: parsedEpisodeNumber ?? episodeNumber(episodeTitle),
              posterUrl: poster(anchor, response.finalUri),
            ),
          );
    }

    // Anime3rb's newer /titles/<slug> pages may render the episode list with
    // JavaScript and return no episode anchors to a plain HTTP client. Recover
    // the latest public episode link for that exact slug from the provider's
    // server-rendered latest-episodes list, instead of treating the series page
    // itself as a playable media page.
    if (provider.id == 'anime3rb' &&
        episodeGroups.values.every((episodes) => episodes.isEmpty) &&
        pageUri.pathSegments.length >= 2 &&
        pageUri.pathSegments.first == 'titles') {
      final slug = pageUri.pathSegments.last.toLowerCase();
      try {
        final latest = await fetch(
          _siteUri,
          userAgent: _anime3rbUserAgent,
          referer: _siteUri.toString(),
        ).timeout(const Duration(seconds: 7));
        final latestDoc = html_parser.parse(latest.body);
        for (final anchor in latestDoc.querySelectorAll(
          'a[href*="/episode/"], .video-list a[href], a[href*="/watch/"]',
        )) {
          final raw = (anchor.attributes['href'] ?? '').trim();
          if (raw.isEmpty || raw == '#') continue;
          final target = absolute(raw, latest.finalUri).removeFragment();
          final segments =
              target.pathSegments.map((value) => value.toLowerCase()).toList();
          final belongsToSeries = segments.length >= 3 &&
              segments.first == 'episode' &&
              segments[1] == slug;
          if (!belongsToSeries ||
              (target.scheme != 'http' && target.scheme != 'https') ||
              !seenEpisodes.add(target.toString())) {
            continue;
          }
          var episodeTitle = anchor.text.trim();
          if (episodeTitle.isEmpty) {
            episodeTitle = anchor.attributes['title']?.trim() ?? '';
          }
          final number = episodeNumber('$episodeTitle ${segments.last}');
          if (episodeTitle.isEmpty) {
            episodeTitle = number == null ? 'أحدث حلقة' : 'الحلقة $number';
          }
          episodeGroups.putIfAbsent(1, () => <CinemaEpisode>[]).add(
                CinemaEpisode(
                  title: episodeTitle,
                  url: target.toString(),
                  season: 1,
                  number: number,
                  posterUrl: poster(anchor, latest.finalUri),
                ),
              );
          if (episodeGroups.values.fold<int>(
                0,
                (count, list) => count + list.length,
              ) >=
              12) {
            break;
          }
        }
      } catch (_) {
        // The normal details page remains usable if the latest list is offline.
      }
    }

    // Anime4Up frequently places the full episode navigation on its first
    // episode page. Follow that provider-specific route as in its CloudStream
    // extension, and merge all episodes while de-duplicating the initial link.
    if (provider.id == 'anime4up') {
      final firstEpisodeAnchor = document.querySelector(
            '.anime-external-links a.anime-first-ep[href]',
          ) ??
          document.querySelector('#episodesList .themexblock a[href]') ??
          document.querySelector('.anime-page-link a[href]') ??
          document.querySelector('a[href*="/episode/"]');
      final firstEpisodeRaw =
          (firstEpisodeAnchor?.attributes['href'] ?? '').trim();
      if (firstEpisodeRaw.isNotEmpty && firstEpisodeRaw != '#') {
        final firstEpisodeUri = absolute(
          firstEpisodeRaw,
          response.finalUri,
        ).removeFragment();
        if ((firstEpisodeUri.scheme == 'http' ||
                firstEpisodeUri.scheme == 'https') &&
            firstEpisodeUri.host.isNotEmpty &&
            firstEpisodeUri != response.finalUri) {
          try {
            final episodePage = await fetch(
              firstEpisodeUri,
              userAgent: _anime4upUserAgent,
              referer: response.finalUri.toString(),
            ).timeout(const Duration(seconds: 8));
            final episodeDoc = html_parser.parse(episodePage.body);
            final seasonTitle =
                '${episodeDoc.querySelector('h1, h2')?.text ?? ''} ${firstEpisodeUri.path}';
            final season = this.seasonNumber(seasonTitle);
            final episodes = episodeGroups.putIfAbsent(
              season,
              () => <CinemaEpisode>[],
            );
            for (final anchor in episodeDoc.querySelectorAll(
              'ul.all-episodes-list li a[href], .all-episodes-list li a[href], #episodesList a[href]',
            )) {
              final raw = (anchor.attributes['href'] ?? '').trim();
              if (raw.isEmpty || raw == '#') continue;
              final target = absolute(
                raw,
                episodePage.finalUri,
              ).removeFragment();
              if ((target.scheme != 'http' && target.scheme != 'https') ||
                  target.host.isEmpty ||
                  target == response.finalUri ||
                  _looksLikeAsset(target) ||
                  !seenEpisodes.add(target.toString())) {
                continue;
              }
              var episodeTitle = anchor.text.trim();
              if (episodeTitle.isEmpty)
                episodeTitle = (anchor.attributes['title'] ?? '').trim();
              final number = episodeNumber(
                '$episodeTitle ${target.pathSegments.isEmpty ? '' : target.pathSegments.last}',
              );
              if (episodeTitle.isEmpty)
                episodeTitle = number == null ? 'حلقة' : 'الحلقة $number';
              episodes.add(
                CinemaEpisode(
                  title: episodeTitle,
                  url: target.toString(),
                  season: season,
                  number: number,
                  posterUrl: poster(anchor, episodePage.finalUri),
                ),
              );
            }
          } catch (_) {
            // Keep episodes already parsed from the title page if this route fails.
          }
        }
      }
    }

    // Some sites list seasons as separate pages. Follow only links found in a
    // season selector, with a strict cap; one inaccessible season is non-fatal.
    final seasonLinks = <Uri>[];
    for (final anchor in document.querySelectorAll(_profile.seasonSelectors)) {
      final raw = (anchor.attributes['href'] ?? '').trim();
      if (raw.isEmpty || raw == '#') continue;
      final target = absolute(raw, response.finalUri).removeFragment();
      if (target.host == response.finalUri.host &&
          target != response.finalUri &&
          !_looksLikeAsset(target) &&
          !seasonLinks.contains(target)) seasonLinks.add(target);
    }
    for (final seasonUri in seasonLinks.take(8)) {
      try {
        final seasonResponse = await fetch(
          seasonUri,
          userAgent: _userAgent,
          referer: response.finalUri.toString(),
        ).timeout(const Duration(seconds: 8));
        final seasonDoc = html_parser.parse(seasonResponse.body);
        final seasonTitle =
            '${seasonDoc.querySelector('h1, h2')?.text ?? ''} ${seasonUri.path}';
        final seasonNumber = this.seasonNumber(seasonTitle);
        final list = episodeGroups.putIfAbsent(
          seasonNumber,
          () => <CinemaEpisode>[],
        );
        for (final anchor in seasonDoc.querySelectorAll(
          _profile.episodeSelectors,
        )) {
          final raw = (anchor.attributes['href'] ?? '').trim();
          if (raw.isEmpty || raw == '#') continue;
          final target = absolute(
            raw,
            seasonResponse.finalUri,
          ).removeFragment();
          if (_looksLikeAsset(target) || !seenEpisodes.add(target.toString()))
            continue;
          var episodeTitle = anchor.text.trim();
          if (episodeTitle.isEmpty)
            episodeTitle = anchor.attributes['title'] ?? '';
          if (episodeTitle.trim().isEmpty) continue;
          list.add(
            CinemaEpisode(
              title: episodeTitle.trim(),
              url: target.toString(),
              season: seasonNumber,
              number: episodeNumber(episodeTitle),
            ),
          );
        }
      } catch (_) {
        // Keep episodes from the main page if this season is unavailable.
      }
    }

    final seasons = episodeGroups.entries.map((entry) {
      entry.value.sort(
        (a, b) => (a.number ?? 99999).compareTo(b.number ?? 99999),
      );
      return CinemaSeason(
        number: entry.key,
        title: entry.key == 1 ? 'الحلقات' : 'الموسم ${entry.key}',
        episodes: List<CinemaEpisode>.unmodifiable(entry.value),
      );
    }).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    final updatedWork = CinemaWork(
      title: title,
      url: work.url,
      category: work.category,
      providerId: provider.id,
      posterUrl: posterUrl,
      year: year,
      rating: ratingFrom(documentText) ?? sanitizeCinemaRating(work.rating),
      description: description,
      genres: genres,
    );
    return CinemaDetails(
      work: updatedWork,
      title: title,
      description: description,
      backgroundUrl: posterUrl,
      year: year,
      rating: ratingFrom(documentText) ?? sanitizeCinemaRating(work.rating),
      genres: genres,
      seasons: seasons,
    );
  }

  String? _firstNodeText(dom.Document document, String selectors) {
    final node = document.querySelector(selectors);
    if (node == null) return null;
    final content = node.attributes['content'];
    final value = (content ?? node.text).trim();
    return value.isEmpty ? null : value;
  }

  bool _looksLikeAsset(Uri uri) {
    final path = uri.path.toLowerCase();
    return RegExp(
      r'\.(?:jpg|jpeg|png|gif|webp|svg|css|js|woff2?|ttf|ico|mp3|zip|rar|pdf)$',
    ).hasMatch(path);
  }

  static const String _anime3rbUserAgent =
      'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';
  static const String _anime4upUserAgent =
      'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/137.0.0.0 Mobile Safari/537.36';
  String get _configuredUserAgent =>
      provider.id == 'anime4up' ? _anime4upUserAgent : _userAgent;

  List<String> _extractAssignedJsonArrays(String source, String variableName) {
    final declaration = RegExp(
      r'\b(?:var|let|const)\s+' + RegExp.escape(variableName) + r'\s*=',
      caseSensitive: false,
    );
    final output = <String>[];
    for (final match in declaration.allMatches(source)) {
      final start = source.indexOf('[', match.end);
      if (start < 0) continue;
      var depth = 0;
      var quote = '';
      var escaped = false;
      for (var index = start; index < source.length; index++) {
        final char = source[index];
        if (quote.isNotEmpty) {
          if (escaped) {
            escaped = false;
            continue;
          }
          if (char == '\\') {
            escaped = true;
            continue;
          }
          if (char == quote) quote = '';
          continue;
        }
        if (char == '"' || char == "'" || char == '`') {
          quote = char;
          continue;
        }
        if (char == '[') depth++;
        if (char == ']') {
          depth--;
          if (depth == 0) {
            output.add(source.substring(start, index + 1));
            break;
          }
        }
      }
    }
    return output;
  }

  Future<List<CinemaStreamSource>> _resolveAnime3rb(Uri episodeUri) async {
    final page = await fetch(
      episodeUri,
      userAgent: _anime3rbUserAgent,
      referer: '${_siteUri.scheme}://${_siteUri.authority}/',
    ).timeout(const Duration(seconds: 10));
    final html = normalizeInlineSourceText(page.body);
    final match = RegExp(
      r'''https://video\.vid3rb\.com/player/[^\s"'<>]+''',
      caseSensitive: false,
    ).firstMatch(html);
    if (match == null) return const <CinemaStreamSource>[];
    final rawPlayer = (match.group(0) ?? '').replaceFirst(
      RegExp(r'[),;]+$'),
      '',
    );
    final playerUri = Uri.tryParse(rawPlayer);
    if (playerUri == null ||
        playerUri.host.toLowerCase() != 'video.vid3rb.com') {
      return const <CinemaStreamSource>[];
    }
    final playerResponse = await fetch(
      playerUri,
      userAgent: _anime3rbUserAgent,
      referer: 'https://anime3rb.com/',
      extraHeaders: const <String, String>{
        HttpHeaders.hostHeader: 'video.vid3rb.com',
        'Sec-Fetch-Dest': 'iframe',
        'Sec-Fetch-Site': 'cross-site',
      },
    ).timeout(const Duration(seconds: 10));
    final playerText = normalizeInlineSourceText(playerResponse.body);
    final output = <CinemaStreamSource>[];
    final seenUrls = <String>{};
    for (final arrayText in _extractAssignedJsonArrays(
      playerText,
      'video_sources',
    )) {
      dynamic decoded;
      try {
        decoded = jsonDecode(arrayText);
      } on FormatException {
        continue;
      }
      if (decoded is! List) continue;
      for (final rawItem in decoded) {
        if (rawItem is! Map) continue;
        final item = _stringMap(rawItem);
        final premium = item['premium'] == true ||
            item['premium']?.toString().toLowerCase() == 'true' ||
            item['premium']?.toString() == '1';
        if (premium) continue;
        final rawSource = normalizeInlineSourceText(
          _firstText(item, <String>['src', 'file', 'url']),
        ).trim();
        if (rawSource.isEmpty) continue;
        final mediaUri = absolute(rawSource, playerResponse.finalUri);
        if ((mediaUri.scheme != 'http' && mediaUri.scheme != 'https') ||
            mediaUri.host.isEmpty ||
            !seenUrls.add(mediaUri.toString())) continue;
        final label = _firstText(item, <String>['label', 'quality', 'name']);
        final quality = int.tryParse(
          RegExp(r'\d{3,4}').firstMatch(label)?.group(0) ?? '',
        );
        output.add(
          CinemaStreamSource(
            name: '${provider.name}${label.isEmpty ? '' : ' · $label'}',
            url: mediaUri.toString(),
            format: formatFor(
              mediaUri,
              _firstText(item, <String>['type', 'mime', 'contentType']),
            ),
            headers: const <String, String>{
              HttpHeaders.userAgentHeader: _anime3rbUserAgent,
              HttpHeaders.refererHeader: 'https://video.vid3rb.com/',
            },
            quality: quality,
            verified: false,
            verificationNote:
                'رابط صريح من video_sources في إضافة Anime3rb؛ سيُختبر داخل مشغل أرام مع Referer المصدر.',
          ),
        );
        if (output.length >= 8) return output;
      }
    }
    // Fallback for a provider revision that exposes a normal video tag instead of video_sources.
    final playerDoc = html_parser.parse(playerResponse.body);
    for (final element in playerDoc.querySelectorAll(
      'video[src], video source[src], video source[data-src]',
    )) {
      final raw =
          element.attributes['src'] ?? element.attributes['data-src'] ?? '';
      final target = absolute(
        normalizeInlineSourceText(raw),
        playerResponse.finalUri,
      );
      if (raw.trim().isEmpty ||
          (target.scheme != 'http' && target.scheme != 'https') ||
          !seenUrls.add(target.toString())) continue;
      output.add(
        CinemaStreamSource(
          name: provider.name,
          url: target.toString(),
          format: formatFor(target, element.attributes['type'] ?? ''),
          headers: const <String, String>{
            HttpHeaders.userAgentHeader: _anime3rbUserAgent,
            HttpHeaders.refererHeader: 'https://video.vid3rb.com/',
          },
          verified: false,
          verificationNote: 'رابط مصدر مباشر من صفحة مشغل Anime3rb.',
        ),
      );
    }
    return output;
  }

  Future<List<({Uri uri, String referer, String label})>> _anime4upPlayerSeeds(
    Uri pageUri,
  ) async {
    final page = await fetch(
      pageUri,
      userAgent: _anime4upUserAgent,
      referer: _siteUri.toString(),
    ).timeout(const Duration(seconds: 8));
    final finalUri = page.finalUri;
    final document = html_parser.parse(page.body);
    final episodeId = (document
                .querySelector('#ep-comments')
                ?.attributes['data-ep'] ??
            RegExp(r'episodeId\s*=\s*(\d+)').firstMatch(page.body)?.group(1) ??
            '')
        .trim();
    final endpointBase = finalUri.hasQuery
        ? finalUri.replace(query: null, fragment: null).toString()
        : finalUri.toString().replaceFirst(RegExp(r'/+$'), '');
    final endpoint = Uri.parse(
      finalUri.hasQuery
          ? '$endpointBase?a4sl_media=1'
          : '$endpointBase/?a4sl_media=1',
    );
    final output = <({Uri uri, String referer, String label})>[];
    final seen = <String>{};
    final servers = document
        .querySelectorAll('ul#episode-servers li[data-watch]')
        .take(8)
        .toList(growable: false);
    Future<({Uri uri, String referer, String label})?> resolveServer(
      dom.Element server,
    ) async {
      final rawWatch = (server.attributes['data-watch'] ?? '').trim();
      if (rawWatch.isEmpty) return null;
      var rawUrl = rawWatch;
      if (!rawWatch.startsWith('http://') && !rawWatch.startsWith('https://')) {
        if (episodeId.isEmpty) return null;
        try {
          final formBody = Uri(
            queryParameters: <String, String>{
              'ep': episodeId,
              'kind': 'watch',
              'id': rawWatch,
            },
          ).query;
          final api = await post(
            endpoint,
            userAgent: _anime4upUserAgent,
            referer: finalUri.toString(),
            body: formBody,
            extraHeaders: <String, String>{
              'Origin': '${finalUri.scheme}://${finalUri.authority}',
              HttpHeaders.acceptHeader: 'application/json',
              HttpHeaders.contentTypeHeader:
                  'application/x-www-form-urlencoded;charset=UTF-8',
              'X-Requested-With': 'XMLHttpRequest',
            },
          ).timeout(const Duration(seconds: 5));
          rawUrl = _firstText(_stringMap(_decodeJson(api.body)), <String>[
            'play',
          ]);
        } catch (_) {
          return null;
        }
      }
      final target = absolute(normalizeInlineSourceText(rawUrl), finalUri);
      if ((target.scheme != 'http' && target.scheme != 'https') ||
          target.host.isEmpty ||
          !seen.add(target.toString())) return null;
      return (
        uri: target,
        referer: finalUri.toString(),
        label:
            '${provider.name} · ${server.text.trim().isEmpty ? 'سيرفر' : server.text.trim()}',
      );
    }

    final serverResults = await Future.wait(servers.map(resolveServer));
    output.addAll(
      serverResults.whereType<({Uri uri, String referer, String label})>(),
    );
    for (final anchor in document
        .querySelectorAll(
          'div.download-list table.table tbody tr td.td-link a[href]',
        )
        .take(6)) {
      final raw = (anchor.attributes['href'] ?? '').trim();
      final target = absolute(raw, finalUri);
      if (raw.isNotEmpty &&
          (target.scheme == 'http' || target.scheme == 'https') &&
          seen.add(target.toString())) {
        output.add((
          uri: target,
          referer: finalUri.toString(),
          label: '${provider.name} · تنزيل',
        ));
      }
    }
    return output;
  }

  @override
  Future<List<CinemaStreamSource>> resolve(String mediaPageUrl) async {
    final start = Uri.tryParse(mediaPageUrl.trim());
    if (start == null ||
        (start.scheme != 'http' && start.scheme != 'https') ||
        start.host.isEmpty) {
      throw const FormatException('رابط صفحة المشاهدة غير صالح.');
    }
    if (_restrictedApi) {
      throw CinemaResolutionException(
        'لا يتوفر مستخرج بث صالح لهذا المصدر: ${_profile.limitation}',
      );
    }
    if (_apiV2) return _resolveApiV2(start);

    if (provider.id == 'anime3rb' &&
        (start.host.toLowerCase() == 'anime3rb.com' ||
            start.host.toLowerCase().endsWith('.anime3rb.com'))) {
      try {
        final sources = await _resolveAnime3rb(start);
        if (sources.isNotEmpty) return sources;
      } catch (_) {
        // Continue through the shared extractor as a fallback for upstream changes.
      }
    }
    final preloadedSeeds = <({Uri uri, String referer, String label})>[];
    if (provider.id == 'anime4up' &&
        start.host.toLowerCase().contains('anime4up')) {
      try {
        preloadedSeeds.addAll(await _anime4upPlayerSeeds(start));
      } catch (_) {
        /* shared extractor remains available */
      }
    }

    const maxPages = 7;
    const maxSources = 7;
    final deadline = DateTime.now().add(
      Duration(
        seconds: provider.id == 'anime3rb'
            ? 12
            : provider.id == 'anime4up'
                ? 18
                : 22,
      ),
    );
    final output = <CinemaStreamSource>[];
    final seen = <String>{};
    final queued = <String>{};
    final pending = <({Uri uri, String referer, String label, int depth})>[];

    bool isMediaUri(Uri uri) => RegExp(
          r'\.(?:m3u8|mpd|mp4|m4v|webm|mov|mkv|ts)(?:$)',
          caseSensitive: false,
        ).hasMatch(uri.path);
    bool isPlayerUri(Uri uri) => RegExp(
          r'/(?:watch|embed|player|server|download|play|video)(?:/|$)',
          caseSensitive: false,
        ).hasMatch(uri.path);
    bool isIgnoredHost(String host) => const <String>[
          'facebook.com',
          'instagram.com',
          'tiktok.com',
          'twitter.com',
          'x.com',
          'telegram.me',
          't.me',
          'pinterest.com',
          'imdb.com',
          'themoviedb.org',
          'wikipedia.org',
          'google.com',
          'googleusercontent.com',
          'bc.game',
          'doubleclick.net',
          'googlesyndication.com',
          'googleadservices.com',
          'adsterra.com',
          'popads.net',
          'popcash.net',
          'propellerads.com',
          'exoclick.com',
          'juicyads.com',
        ].any((domain) => host == domain || host.endsWith('.$domain'));

    void enqueue(Uri uri, String referer, String label, int depth) {
      if (pending.length >= 14 ||
          depth > 3 ||
          uri.host.isEmpty ||
          (uri.scheme != 'http' && uri.scheme != 'https') ||
          isIgnoredHost(uri.host)) return;
      if (queued.add(uri.toString()) && !seen.contains(uri.toString())) {
        pending.add((uri: uri, referer: referer, label: label, depth: depth));
      }
    }

    Future<void> consider(
      String raw, {
      required Uri base,
      required String referer,
      required String label,
      bool explicitMedia = false,
      bool allowExternalPlayer = false,
      int depth = 0,
    }) async {
      if (output.length >= maxSources || DateTime.now().isAfter(deadline))
        return;
      var value = raw
          .trim()
          .replaceAll('&amp;', '&')
          .replaceAll(r'\/', '/')
          .replaceAll(r'\u0026', '&')
          .replaceAll('&quot;', '"')
          .replaceAll('&#038;', '&')
          .replaceAll('\\/', '/');
      value = value.replaceFirst(RegExp(r'''[)'";,]+$'''), '');
      if (value.isEmpty ||
          value == '#' ||
          value.startsWith('javascript:') ||
          value.startsWith('blob:')) return;
      final parsed = Uri.tryParse(value);
      if (parsed == null) return;
      final target = (parsed.hasScheme ? parsed : base.resolveUri(parsed))
          .removeFragment();
      if (target.host.isEmpty || target == base || isIgnoredHost(target.host))
        return;
      // إعلانات WitAnime وغيره: لا تُستخرج أصلاً، المحتوى فقط.
      if (isCinemaAdStream(label, target.toString())) return;
      final candidateIsMedia = explicitMedia || isMediaUri(target);
      if (candidateIsMedia) {
        if (seen.contains(target.toString())) return;
        final headers = <String, String>{
          HttpHeaders.userAgentHeader: _configuredUserAgent,
          HttpHeaders.refererHeader: referer,
          ...cookieHeader(target),
        };
        final refererUri = Uri.tryParse(referer);
        final originHeaders = provider.id == 'anime4up' &&
                refererUri != null &&
                (refererUri.scheme == 'http' || refererUri.scheme == 'https') &&
                refererUri.host.isNotEmpty
            ? <String, String>{
                'Origin': '${refererUri.scheme}://${refererUri.authority}',
              }
            : const <String, String>{};
        try {
          await validateMedia(
            output,
            seen,
            target,
            userAgent: _configuredUserAgent,
            referer: referer,
            name: label,
            cookie: headers[HttpHeaders.cookieHeader] ?? '',
            explicitMedia: true,
            extraHeaders: originHeaders,
          ).timeout(deadline.difference(DateTime.now()));
        } on TimeoutException {
          // Do not block playback forever on a mirror's range probe.
        } catch (_) {
          // Continue to other URLs discovered on the same page.
        }
        return;
      }
      if (depth < 3 && (allowExternalPlayer || isPlayerUri(target))) {
        enqueue(target, referer, label, depth + 1);
      }
    }

    if (isMediaUri(start)) {
      await validateMedia(
        output,
        seen,
        start,
        userAgent: _configuredUserAgent,
        referer: _siteUri.toString(),
        name: provider.name,
        cookie: cookieHeader(start)[HttpHeaders.cookieHeader] ?? '',
        explicitMedia: true,
      );
      if (output.isNotEmpty) return output;
    }

    for (final seed in preloadedSeeds) {
      if (isMediaUri(seed.uri)) {
        await consider(
          seed.uri.toString(),
          base: seed.uri,
          referer: seed.referer,
          label: seed.label,
          explicitMedia: true,
        );
      } else {
        enqueue(seed.uri, seed.referer, seed.label, 0);
      }
    }
    enqueue(start, _siteUri.toString(), provider.name, 0);
    var pageCount = 0;
    while (pending.isNotEmpty &&
        pageCount < maxPages &&
        output.length < maxSources &&
        DateTime.now().isBefore(deadline)) {
      final item = pending.removeAt(0);
      if (!seen.add('page:${item.uri}')) continue;
      pageCount++;
      CinemaHttpResponse response;
      try {
        response = await fetch(
          item.uri,
          userAgent: _configuredUserAgent,
          referer: item.referer,
        ).timeout(const Duration(seconds: 9));
      } catch (_) {
        // One failed iframe is normal; carry on with other mirrors.
        continue;
      }
      final document = html_parser.parse(response.body);
      final currentUri = response.finalUri;
      final currentCookies =
          cookieHeader(currentUri)[HttpHeaders.cookieHeader] ?? '';

      for (final element in document.querySelectorAll(
        '[data-server], [data-url], [data-href]',
      )) {
        final rawEncoded = element.attributes['data-server'] ??
            element.attributes['data-url'] ??
            element.attributes['data-href'];
        if (rawEncoded == null || rawEncoded.trim().isEmpty) continue;
        final decodedPayload = decodeBase64Payload(rawEncoded);
        if (decodedPayload == null ||
            decodedPayload.trim() == rawEncoded.trim()) continue;
        final decodedJson = _decodeJson(decodedPayload);
        var rawLink = '';
        var serverName = '';
        var linkType = '';
        if (decodedJson is Map) {
          final serverInfo = _stringMap(decodedJson);
          rawLink = _firstText(serverInfo, <String>[
            'link',
            'url',
            'src',
            'file',
            'videoUrl',
          ]);
          serverName = _firstText(serverInfo, <String>[
            'name',
            'label',
            'title',
          ]);
          linkType = _firstText(serverInfo, <String>['type']).toLowerCase();
        } else {
          rawLink = decodedPayload;
        }
        if (rawLink.toLowerCase().contains('<iframe')) {
          final embedded = html_parser.parse(rawLink);
          rawLink =
              embedded.querySelector('iframe[src]')?.attributes['src'] ?? '';
        }
        rawLink = normalizeInlineSourceText(rawLink).trim();
        if (rawLink.isEmpty) continue;
        final parsedLink = Uri.tryParse(rawLink);
        final linkUri = parsedLink == null
            ? null
            : (parsedLink.hasScheme
                ? parsedLink
                : currentUri.resolveUri(parsedLink));
        final directType = linkType == 'direct' ||
            (linkUri != null &&
                (linkUri.path.toLowerCase().endsWith('.m3u8') ||
                    linkUri.path.toLowerCase().endsWith('.mp4') ||
                    linkUri.path.toLowerCase().endsWith('.mpd')));
        await consider(
          rawLink,
          base: currentUri,
          referer: currentUri.toString(),
          label: '${item.label}${serverName.isEmpty ? '' : ' · $serverName'}',
          allowExternalPlayer: true,
          explicitMedia: directType,
          depth: item.depth,
        );
      }

      for (final element in document.querySelectorAll(
        'video[src], source[src], video[data-src], source[data-src], video[data-url], source[data-url], video[data-hls], source[data-hls], source[data-file], video[data-file]',
      )) {
        final raw = element.attributes['src'] ??
            element.attributes['data-src'] ??
            element.attributes['data-url'] ??
            element.attributes['data-hls'] ??
            element.attributes['data-file'] ??
            '';
        final quality =
            element.attributes['label'] ?? element.attributes['size'] ?? '';
        await consider(
          raw,
          base: currentUri,
          referer: currentUri.toString(),
          label: '${item.label}${quality.isEmpty ? '' : ' · $quality'}',
          explicitMedia: true,
          depth: item.depth,
        );
      }
      for (final element in document.querySelectorAll(
        'iframe[src], iframe[data-src], iframe[data-lazy-src], [data-embed], [data-player], [data-server], [data-hls], [data-file], [data-video], [data-url], [data-watch], [data-href], [data-embed-url]',
      )) {
        final tag = (element.localName ?? '').toLowerCase();
        final identity = '${element.id} ${element.className}'.toLowerCase();
        final playerContext = tag == 'iframe' ||
            RegExp(r'player|server|embed|watch|stream|video|download|xtgo')
                .hasMatch(identity) ||
            <String>[
              'data-embed',
              'data-player',
              'data-server',
              'data-hls',
              'data-file',
              'data-video',
              'data-watch',
              'data-href',
              'data-embed-url',
            ].any(element.attributes.containsKey);
        if (!playerContext) continue;
        for (final key in const <String>[
          'src',
          'data-src',
          'data-lazy-src',
          'data-embed',
          'data-player',
          'data-server',
          'data-hls',
          'data-file',
          'data-video',
          'data-url',
          'data-watch',
          'data-href',
          'data-embed-url',
        ]) {
          final raw = element.attributes[key];
          if (raw != null && raw.trim().isNotEmpty) {
            await consider(
              raw,
              base: currentUri,
              referer: currentUri.toString(),
              label: '${item.label} · مشغل',
              allowExternalPlayer: true,
              depth: item.depth,
            );
          }
        }
      }
      for (final anchor in document.querySelectorAll(
        'a[href], button[onclick], [role="button"][onclick], a.xtgo[href], ul#watch li[data-watch], div.embeding li[data-embed], .ServersList.Download a[href], ul.downloads li a[href], .openLinkDown[data-href]',
      )) {
        final rawHref = (anchor.attributes['href'] ?? '').trim();
        final identity =
            '${anchor.className} ${anchor.id} ${anchor.text}'.toLowerCase();
        final likelyServer = RegExp(
              r'player|server|watch|embed|stream|download|xtgo|مشاهدة|سيرفر|مشغل|تنزيل',
            ).hasMatch(identity) ||
            anchor.attributes.containsKey('data-watch') ||
            anchor.attributes.containsKey('data-embed') ||
            anchor.attributes.containsKey('data-href');
        if (rawHref.isNotEmpty &&
            (likelyServer || isMediaUri(absolute(rawHref, currentUri)))) {
          await consider(
            rawHref,
            base: currentUri,
            referer: currentUri.toString(),
            label:
                '${item.label} · ${anchor.text.trim().isEmpty ? 'سيرفر' : anchor.text.trim()}',
            allowExternalPlayer: likelyServer,
            depth: item.depth,
          );
        }
        final onclick = anchor.attributes['onclick'] ?? '';
        if (likelyServer && onclick.isNotEmpty) {
          final urlPattern = RegExp(
            r'''(?:https?:\/\/|\/)[A-Za-z0-9._~:/?#\[\]@!$&()*+,;=%-]+''',
          );
          for (final match in urlPattern.allMatches(onclick)) {
            await consider(
              match.group(0) ?? '',
              base: currentUri,
              referer: currentUri.toString(),
              label: '${item.label} · server action',
              allowExternalPlayer: true,
              depth: item.depth,
            );
          }
        }
      }
      for (final script in document.querySelectorAll('script')) {
        final sourceText = script.text
            .replaceAll(r'\/', '/')
            .replaceAll(r'\u0026', '&')
            .replaceAll('&amp;', '&');
        final assignments = RegExp(
          r'''["']?(file|src|source|hls|mp4|m3u8|dash|embed|player|url|streamUrl|videoUrl|mediaUrl|hlsUrl|fileUrl|playUrl)["']?\s*[:=]\s*["']([^"']{4,})["']''',
          caseSensitive: false,
        );
        for (final match in assignments.allMatches(sourceText)) {
          final field = (match.group(1) ?? '').toLowerCase();
          final raw = match.group(2) ?? '';
          final target = absolute(raw, currentUri);
          final explicitMediaField = const <String>{
            'streamurl',
            'videourl',
            'mediaurl',
            'hlsurl',
            'fileurl',
            'playurl',
            'hls',
            'm3u8',
            'mp4',
            'dash',
          }.contains(field);
          if (explicitMediaField || isMediaUri(target) || isPlayerUri(target)) {
            await consider(
              raw,
              base: currentUri,
              referer: currentUri.toString(),
              label: '${item.label} · script $field',
              explicitMedia: explicitMediaField || isMediaUri(target),
              allowExternalPlayer: isPlayerUri(target),
              depth: item.depth,
            );
          }
        }
        final urls = RegExp(r'''https?://[^"'<>\s\\]+''');
        for (final match in urls.allMatches(sourceText)) {
          final raw = match.group(0) ?? '';
          final target = Uri.tryParse(raw);
          if (target != null && (isMediaUri(target) || isPlayerUri(target))) {
            await consider(
              raw,
              base: currentUri,
              referer: currentUri.toString(),
              label: '${item.label} · embedded url',
              allowExternalPlayer: isPlayerUri(target),
              depth: item.depth,
            );
          }
        }
      }
      // `currentCookies` is intentionally captured before following the next
      // page; fetch() keeps the per-host cookies in the connector base.
      if (currentCookies.isNotEmpty) {
        // Cookie state is already stored by _CinemaConnectorBase.captureCookies.
      }
    }
    if (output.isEmpty) {
      throw CinemaResolutionException(
        'لم يتم العثور على مصدر فيديو مباشر في صفحات المصدر المتاحة.',
        <String>[
          'المصدر: ${provider.name}.',
          if (_profile.limitation.isNotEmpty) _profile.limitation,
          'قد يحتاج الموقع إلى JavaScript أو تسجيل/مصادقة أو مستخرج لا يمكن استنتاجه من HTML وحده.',
        ],
      );
    }
    return output;
  }

  Future<List<CinemaWork>> _browseApiV2(
    CinemaCategory category, {
    required int page,
  }) async {
    if (category != CinemaCategory.movie &&
        category != CinemaCategory.series &&
        category != CinemaCategory.anime) {
      return const <CinemaWork>[];
    }
    final kinds = category == CinemaCategory.movie
        ? const <String>['1']
        : category == CinemaCategory.series
            ? const <String>['2']
            : const <String>['1', '2'];
    final output = <CinemaWork>[];
    final seen = <String>{};
    for (final kind in kinds) {
      try {
        final response = await _apiGet('video/V/2', <String, String>{
          'videoKind': kind,
          'langNb': '',
          'itemsPerPage': '30',
          'pageNumber': (page - 1).toString(),
          'level': '0',
          'sortParam': 'desc',
        });
        for (final row in _jsonRows(_decodeJson(response.body))) {
          if (category == CinemaCategory.anime && !_apiRowLooksLikeAnime(row)) {
            continue;
          }
          final work = _apiWorkFromMap(row, category);
          if (work != null && seen.add(work.url)) output.add(work);
        }
      } catch (_) {
        // Preserve rows from the other content kind if one API call fails.
      }
    }
    return output;
  }

  Future<List<CinemaWork>> _searchApiV2(
    String query,
    CinemaCategory category, {
    required int page,
  }) async {
    if (category != CinemaCategory.movie &&
        category != CinemaCategory.series &&
        category != CinemaCategory.anime) {
      return const <CinemaWork>[];
    }
    final year = DateTime.now().year;
    final types = category == CinemaCategory.movie
        ? const <String>['movies']
        : category == CinemaCategory.series
            ? const <String>['series']
            : const <String>['movies', 'series'];
    final output = <CinemaWork>[];
    final seen = <String>{};
    for (final type in types) {
      try {
        final response = await _apiGet('AdvancedSearch', <String, String>{
          'level': '0',
          'videoTitle': query,
          'staffTitle': query,
          'year': '1900,$year',
          'page': (page - 1).toString(),
          'type': type,
          'itemsPerPage': '30',
        });
        for (final row in _jsonRows(_decodeJson(response.body))) {
          if (category == CinemaCategory.anime && !_apiRowLooksLikeAnime(row)) {
            continue;
          }
          final work = _apiWorkFromMap(row, category);
          if (work != null && seen.add(work.url)) output.add(work);
        }
      } catch (_) {
        // Search results from the other kind are still useful.
      }
    }
    return output;
  }

  Future<CinemaDetails> _detailsApiV2(CinemaWork work) async {
    final itemId = _apiIdFromUrl(work.url);
    if (itemId.isEmpty) throw const FormatException('معرّف العمل غير صالح.');
    final response = await _apiGet(
      'allVideoInfo/id/${Uri.encodeComponent(itemId)}',
    );
    final root = _stringMap(_decodeJson(response.body));
    final nested = root['data'] is Map
        ? _stringMap(root['data'])
        : root['item'] is Map
            ? _stringMap(root['item'])
            : root;
    final title = _firstText(nested, <String>[
      'ar_title',
      'en_title',
      'title',
      'name',
    ]).isEmpty
        ? work.title
        : _firstText(nested, <String>['ar_title', 'en_title', 'title', 'name']);
    final posterRaw = _firstText(nested, <String>[
      'imgObjUrl',
      'poster_path',
      'poster',
      'image',
    ]);
    final posterUrl = posterRaw.isEmpty
        ? work.posterUrl
        : absolute(posterRaw, _siteUri).toString();
    final description = _firstText(nested, <String>[
      'ar_content',
      'en_content',
      'description',
      'plot',
    ]);
    final kind = _firstText(nested, <String>['kind', 'videoKind', 'type']);
    final isSeries = work.category == CinemaCategory.series ||
        kind == '2' ||
        kind.toLowerCase() == 'series';
    final episodes = <CinemaEpisode>[];
    final seasonGroups = <int, List<CinemaEpisode>>{};
    if (isSeries) {
      try {
        final seasonResponse = await _apiGet(
          'videoSeason/id/${Uri.encodeComponent(itemId)}',
        );
        final rows = _jsonRows(_decodeJson(seasonResponse.body));
        for (final row in rows) {
          final nestedEpisodes =
              row['episodes'] ?? row['items'] ?? row['videos'];
          final seasonNumber = int.tryParse(
                _firstText(row, <String>[
                  'season',
                  'seasonNumber',
                  'season_number',
                  'number',
                ]),
              ) ??
              1;
          if (nestedEpisodes is List) {
            for (final rawEpisode in nestedEpisodes) {
              final epMap = _stringMap(rawEpisode);
              final episodeId = _firstText(epMap, <String>[
                'nb',
                'id',
                'videoId',
                'video_id',
                'episode_id',
              ]);
              final epTitle = _firstText(epMap, <String>[
                'episodeTitle',
                'episode_title',
                'ar_title',
                'title',
                'name',
                'episodeNummer',
              ]);
              if (episodeId.isEmpty || epTitle.isEmpty) continue;
              seasonGroups
                  .putIfAbsent(seasonNumber, () => <CinemaEpisode>[])
                  .add(
                    CinemaEpisode(
                      title: epTitle,
                      url: _apiItemUrl(episodeId, episode: true),
                      season: seasonNumber,
                      skipIntroStartMilliseconds:
                          _apiMilliseconds(epMap, <String>[
                        'skipIntroStartMilliseconds',
                        'skipIntroStartMs',
                        'introStartMs',
                        'intro_start_ms',
                      ]),
                      skipIntroEndMilliseconds:
                          _apiMilliseconds(epMap, <String>[
                        'skipIntroEndMilliseconds',
                        'skipIntroEndMs',
                        'introEndMs',
                        'intro_end_ms',
                      ]),
                      number: int.tryParse(
                            _firstText(epMap, <String>[
                              'episodeNummer',
                              'episode_number',
                              'episodeNumber',
                              'number',
                            ]),
                          ) ??
                          episodeNumber(epTitle),
                    ),
                  );
            }
          } else {
            final episodeId = _firstText(row, <String>[
              'episode_id',
              'episodeId',
              'videoId',
              'video_id',
              'nb',
              'id',
            ]);
            final epTitle = _firstText(row, <String>[
              'episodeTitle',
              'episode_title',
              'ar_title',
              'title',
              'name',
              'episodeNummer',
            ]);
            if (episodeId.isNotEmpty &&
                epTitle.isNotEmpty &&
                (row.containsKey('episodeNummer') ||
                    row.containsKey('episode_number') ||
                    row.containsKey('episodeId'))) {
              seasonGroups
                  .putIfAbsent(seasonNumber, () => <CinemaEpisode>[])
                  .add(
                    CinemaEpisode(
                      title: epTitle,
                      url: _apiItemUrl(episodeId, episode: true),
                      season: seasonNumber,
                      skipIntroStartMilliseconds:
                          _apiMilliseconds(row, <String>[
                        'skipIntroStartMilliseconds',
                        'skipIntroStartMs',
                        'introStartMs',
                        'intro_start_ms',
                      ]),
                      skipIntroEndMilliseconds: _apiMilliseconds(row, <String>[
                        'skipIntroEndMilliseconds',
                        'skipIntroEndMs',
                        'introEndMs',
                        'intro_end_ms',
                      ]),
                      number: int.tryParse(
                            _firstText(row, <String>[
                              'episodeNummer',
                              'episode_number',
                              'episodeNumber',
                              'number',
                            ]),
                          ) ??
                          episodeNumber(epTitle),
                    ),
                  );
            }
          }
        }
      } catch (_) {
        // Keep the series detail usable even if the provider's episode endpoint is unavailable.
      }
    }
    for (final entry in seasonGroups.entries) {
      entry.value.sort(
        (a, b) => (a.number ?? 99999).compareTo(b.number ?? 99999),
      );
      episodes.addAll(entry.value);
    }
    final seasons = seasonGroups.entries
        .map(
          (entry) => CinemaSeason(
            number: entry.key,
            title: entry.key == 1 ? 'الحلقات' : 'الموسم ${entry.key}',
            episodes: List<CinemaEpisode>.unmodifiable(entry.value),
          ),
        )
        .toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    final updated = CinemaWork(
      title: title,
      url: work.url,
      category: work.category,
      providerId: id,
      posterUrl: posterUrl,
      year:
          int.tryParse(_firstText(nested, <String>['year', 'release_year'])) ??
              work.year,
      rating: sanitizeCinemaRating(
            double.tryParse(
              _firstText(nested, <String>['stars', 'rating', 'rate']),
            ),
          ) ??
          sanitizeCinemaRating(work.rating),
      description: description,
    );
    return CinemaDetails(
      work: updated,
      title: title,
      description: description,
      backgroundUrl: posterUrl,
      year: updated.year,
      rating: updated.rating,
      seasons: seasons,
      skipIntroStartMilliseconds: _apiMilliseconds(nested, <String>[
        'skipIntroStartMilliseconds',
        'skipIntroStartMs',
        'introStartMs',
        'intro_start_ms',
      ]),
      skipIntroEndMilliseconds: _apiMilliseconds(nested, <String>[
        'skipIntroEndMilliseconds',
        'skipIntroEndMs',
        'introEndMs',
        'intro_end_ms',
      ]),
    );
  }

  Future<List<CinemaStreamSource>> _resolveApiV2(Uri page) async {
    final isEpisode = page.pathSegments.length >= 2 &&
        page.pathSegments[page.pathSegments.length - 2] ==
            '__aram_api_episode__';
    final itemId = _apiIdFromUrl(page.toString());
    if (itemId.isEmpty) throw const FormatException('معرّف البث غير صالح.');
    final response = await _apiGet(
      'transcoddedFiles/id/${Uri.encodeComponent(itemId)}',
    );
    final output = <CinemaStreamSource>[];
    final seen = <String>{};
    for (final row in _jsonRows(_decodeJson(response.body))) {
      final raw = _firstText(row, <String>[
        'videoUrl',
        'url',
        'file',
        'video_url',
        'streamUrl',
        'src',
      ]);
      if (raw.isEmpty) continue;
      final target = absolute(raw, _siteUri);
      if ((target.scheme != 'http' && target.scheme != 'https') ||
          !seen.add(target.toString())) continue;
      final quality = _firstText(row, <String>[
        'resolution',
        'quality',
        'label',
      ]);
      output.add(
        CinemaStreamSource(
          name: '${provider.name}${quality.isEmpty ? '' : ' · $quality'}',
          url: target.toString(),
          format: formatFor(
            target,
            _firstText(row, <String>['mime', 'contentType', 'type']),
          ),
          headers: <String, String>{
            HttpHeaders.userAgentHeader: _userAgent,
            HttpHeaders.refererHeader: page.toString(),
          },
          quality: int.tryParse(
            RegExp(r'\d{3,4}').firstMatch(quality)?.group(0) ?? '',
          ),
          verified: false,
          verificationNote:
              'رابط مباشر من API؛ سيحسم المشغّل نجاح الاستجابة الفعلية.',
        ),
      );
      if (output.length >= 8) break;
    }
    if (output.isEmpty) {
      throw CinemaResolutionException(
        'لم تُرجع واجهة المصدر ملفات تشغيل لهذا المعرّف.',
        <String>[
          'API: /transcoddedFiles/id/$itemId',
          if (provider.id == 'cinemana')
            'قد يقيّد المصدر الطلب حسب الشبكة/المنطقة.',
          if (isEpisode) 'تم التعامل مع الحلقة كمعرّف مستقل.',
        ],
      );
    }
    return output;
  }

  /// Returns the best Arabic VTT/SRT track exposed by Cinemana for this item.
  /// The returned URL is passed directly to Aram's native subtitle renderer.
  Future<CinemaSubtitleTrack?> arabicSubtitleFor(String mediaPageUrl) async {
    if (provider.id != 'cinemana' || !_apiV2) return null;
    final itemId = _apiIdFromUrl(mediaPageUrl);
    if (itemId.isEmpty) return null;
    final response = await _apiGet(
      'translationFiles/id/${Uri.encodeComponent(itemId)}',
    );
    final decoded = _decodeJson(response.body);
    var root = _stringMap(decoded);
    if (root['data'] is Map) root = _stringMap(root['data']);
    dynamic rawTracks = root['translations'];
    rawTracks ??= root['data'];
    rawTracks ??= decoded is List ? decoded : null;
    if (rawTracks is! List) return null;

    final tracks = <CinemaSubtitleTrack>[];
    for (final value in rawTracks) {
      final row = _stringMap(value);
      final rawFile = _firstText(row, <String>[
        'file',
        'url',
        'subtitleUrl',
        'subtitle_url',
        'src',
      ]);
      if (rawFile.isEmpty ||
          RegExp(r'defaultImages/loading\.gif', caseSensitive: false)
              .hasMatch(rawFile)) {
        continue;
      }
      final language = _firstText(row, <String>[
        'type',
        'name',
        'language',
        'lang',
        'label',
        'langCode',
      ]);
      if (!RegExp(
        r'(^|[^a-z])ar(?:a|abic)?([^a-z]|$)|عربي|العربية',
        caseSensitive: false,
      ).hasMatch(language)) {
        continue;
      }
      final target = absolute(rawFile, _siteUri);
      if ((target.scheme != 'http' && target.scheme != 'https') ||
          target.host.isEmpty) {
        continue;
      }
      final format = _firstText(row, <String>[
        'ext',
        'extension',
        'format',
        'fileType',
      ]).toLowerCase();
      final extension = '${target.path} $format'.toLowerCase();
      if (!RegExp(r'\.(srt|vtt)(?:$|[^a-z])|\b(srt|vtt)\b')
          .hasMatch(extension)) {
        continue;
      }
      tracks.add(CinemaSubtitleTrack(
        name: language,
        url: target.toString(),
        headers: <String, String>{
          HttpHeaders.userAgentHeader: _userAgent,
          HttpHeaders.refererHeader: mediaPageUrl,
        },
      ));
    }
    if (tracks.isEmpty) return null;
    tracks.sort((a, b) {
      final avtt =
          Uri.tryParse(a.url)?.path.toLowerCase().endsWith('.vtt') ?? false;
      final bvtt =
          Uri.tryParse(b.url)?.path.toLowerCase().endsWith('.vtt') ?? false;
      return avtt == bvtt ? 0 : (avtt ? -1 : 1);
    });
    return tracks.first;
  }
}

class CinemaCatalogConnectors {
  static final List<CinemaCatalogConnector> all =
      List<CinemaCatalogConnector>.unmodifiable(<CinemaCatalogConnector>[
    CinemaAkwamConnector.instance,
    CinemaDimaToonConnector.instance,
    ...cinemaProviders
        .where((provider) =>
            provider.id != 'akwam' &&
            provider.id != 'dima-toon' &&
            !isExperimentalCinemaProvider(provider.id))
        .map((provider) => CinemaConfiguredProviderConnector(provider)),
    ...CloudStreamCinemaCatalogConnector.all,
  ]);

  static CinemaCatalogConnector? forWork(CinemaWork work) {
    for (final connector in all) {
      if (connector.id == work.providerId) return connector;
    }
    return null;
  }

  /// Connectors for a category with Shabakaty first, so its catalogue is
  /// fetched and searched before the other sources.
  static List<CinemaCatalogConnector> forCategory(
    CinemaCategory category, {
    Set<String>? providerIds,
  }) {
    // نقل الفروع المحذوفة: الكارتون يغذّي الأنمي، والدراما الآسيوية
    // تغذّي المسلسلات (وأفلامها تصل عبر مسار الأفلام للمصدر نفسه).
    final effective = switch (category) {
      CinemaCategory.anime => const [
          CinemaCategory.anime,
          CinemaCategory.cartoon
        ],
      CinemaCategory.series => const [
          CinemaCategory.series,
          CinemaCategory.asianDrama
        ],
      _ => [category],
    };
    final connectors = all
        .where((connector) =>
            effective.any(connector.supports) &&
            (providerIds == null || providerIds.contains(connector.id)))
        .toList();
    connectors.sort((a, b) {
      final aFirst = a.id == shabakatyProviderId ? 0 : 1;
      final bFirst = b.id == shabakatyProviderId ? 0 : 1;
      return aFirst.compareTo(bFirst);
    });
    return connectors;
  }
}
