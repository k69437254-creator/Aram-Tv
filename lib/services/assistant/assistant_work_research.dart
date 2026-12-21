import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hive/hive.dart';

import '../cinema/cinema_catalog_connectors.dart';
import '../cinema/cinema_models.dart';
import 'assistant_cards.dart';
import 'assistant_cinema_finder.dart';
import 'gemini_key_pool.dart';

/// جلب HTTP قابل للحقن للاختبارات: يعيد جسم الاستجابة نصاً،
/// ويرمي عند أي فشل شبكة/حالة. الافتراضي [HttpClient] من dart:io
/// كما في بقية المشروع (لا package:http في المشروع).
typedef WorkResearchHttpGet = Future<String> Function(Uri uri);

/// نتيجة بحث نبذة/تقييم عمل غابا من المكتبة.
///
/// لا تحمل أي اسم مصدر أو رابط عمداً: تُعرض النبذة والتقييم فقط
/// دون ذكر من أين جاءا. أي حقل null يعني أنه لم يثبت، فلا يُعرض
/// ولا يُختلق بديل عنه.
class WorkResearchResult {
  const WorkResearchResult({this.synopsis, this.rating, this.year});

  /// نبذة قصيرة دون حرق النهاية/المفاجآت، أو null إن لم تثبت.
  /// من المصادر المجانية قد تكون بالإنجليزية؛ من Gemini بالعربية.
  final String? synopsis;

  /// تقييم مثبت ضمن 0..10 (مقرّب لخانة عشرية)، أو null.
  final double? rating;

  /// سنة صدوره كما تحققت من البحث، أو null إن لم تثبت/طابقت.
  final int? year;

  bool get hasSynopsis => (synopsis ?? '').trim().isNotEmpty;
  bool get hasRating => rating != null;
  bool get isEmpty => !hasSynopsis && !hasRating;
}

/// مخزن كاش البحث الدائم. القيم خرائط JSON بسيطة حتى يمكن
/// استبداله في الاختبارات بذاكرة، وفي التطبيق بـ Hive (المستعمل
/// أصلاً في المشروع؛ لا shared_preferences فيه).
abstract class WorkResearchCache {
  Future<Map<String, dynamic>?> read(String key);
  Future<void> write(String key, Map<String, dynamic> entry);
}

/// كاش ذاكرة فقط (اختبارات/جلسة واحدة).
class InMemoryWorkResearchCache implements WorkResearchCache {
  final Map<String, Map<String, dynamic>> _entries =
      <String, Map<String, dynamic>>{};

  @override
  Future<Map<String, dynamic>?> read(String key) async => _entries[key];

  @override
  Future<void> write(String key, Map<String, dynamic> entry) async {
    _entries[key] = entry;
  }
}

/// كاش دائم على القرص في صندوق Hive خاص بالبحث، بنفس نمط
/// صناديق السينما القائمة. أي فشل فتح/قراءة/كتابة صامت:
/// البحث يعمل بدونه ولا ينكسر المساعد بسببه.
class HiveWorkResearchCache implements WorkResearchCache {
  static const String boxName = 'assistant_work_research_v1';
  static const int _maxEntries = 400;

  Future<Box<dynamic>?>? _opening;

  Future<Box<dynamic>?> _box() => _opening ??= _open();

  Future<Box<dynamic>?> _open() async {
    try {
      // صندوق إعدادات التطبيق المفتوح أصلاً عند الإقلاع؛ لا نفتح
      // صندوقاً جديداً هنا (فتحه قبل تهيئة Hive يرمي خطأ غير
      // ملتقط داخلياً)، وغيابه يعني كاش جلسة فقط.
      if (Hive.isBoxOpen('app_settings')) {
        return Hive.box<dynamic>('app_settings');
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Map<String, dynamic>?> read(String key) async {
    try {
      final box = await _box();
      final raw = box?.get('$boxName:$key');
      if (raw is String && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      }
      if (raw is Map) return Map<String, dynamic>.from(raw);
    } catch (_) {
      // كاش تالف/غير متاح: يُعامل كغياب كاش.
    }
    return null;
  }

  @override
  Future<void> write(String key, Map<String, dynamic> entry) async {
    try {
      final box = await _box();
      if (box == null) return;
      await box.put('$boxName:$key', jsonEncode(entry));
      final ourKeys = box.keys
          .where((k) => k.toString().startsWith('$boxName:'))
          .toList();
      if (ourKeys.length > _maxEntries) {
        await box.deleteAll(
            ourKeys.take(ourKeys.length - (_maxEntries - 50)).toList());
      }
    } catch (_) {
      // الكتابة تحسين حصة فقط؛ فشلها لا يفشل البحث.
    }
  }
}

/// بحث تلقائي في الإنترنت عن نبذة قصيرة دون حرق وتقييم عمل
/// (فيلم/مسلسل/أنمي) عند غيابهما من مكتبة التطبيق، دون ذكر
/// المصدر للمستخدم أبداً.
///
/// ترشيد الحصة:
/// - لا بحث إطلاقاً إن وُجدت النبذة والتقييم في المكتبة، أو لم
///   يُطلب أيٌّ منهما ناقصاً: يعيد null فوراً بلا شبكة ولا كاش.
/// - كاش دائم (Hive) ٣٠ يوماً للنتيجة، وكاش سلبي ٧ أيام لما
///   ثبت غيابه من مصدر ردّ فعلاً، فلا يُعاد البحث عن العمل نفسه.
/// - طلب واحد يجلب النبذة والتقييم معاً متى أمكن: مصدر مجاني
///   بلا مفتاح أولاً حسب النوع (أنمي/مسلسل)، وGemini المُسند
///   بطلب JSON واحد احتياطاً لما بقي ناقصاً فقط.
/// - طلبات متزامنة للعمل نفسه تُدمج في بحث واحد.
///
/// التحقق والصدق:
/// - لا تُقبل نتيجة إلا لعمل طابق عنوانه (بعد التطبيع) عنوان
///   المكتبة، وسنته إن عُرفت (الفيلم مطابقة تامة؛ المسلسل/الأنمي
///   بهامش سنة لأن سنة المكتبة قد تكون سنة موسم).
/// - النبذة تمر على [assistantWorkSynopsis] فتُحذف جمل الحرق
///   الصريحة، وتُرفض القصيرة/غير المؤكدة/الحاملة روابط.
/// - التقييم لا يُقبل إلا ضمن 0..10 ومن مصدر ردّ فعلاً؛ عند
///   الشك null. أي فشل صامت ويعيد ما ثبت فقط أو null.
///
/// ملاحظة مصادر (متحقق منها): OMDb يتطلب مفتاحاً فلا يُستعمل؛
/// المصادر المجانية هنا بلا أي مفتاح. نبذاتها غالباً إنجليزية،
/// فإن لزمت عربية مرّر [research] بـ requireArabicSynopsis.
class AssistantWorkResearch {
  AssistantWorkResearch({
    GeminiKeyPool? pool,
    WorkResearchHttpGet? httpGet,
    WorkResearchCache? cache,
    DateTime Function()? now,
    this.freeSourceTimeout = const Duration(seconds: 8),
    this.geminiTimeout = const Duration(seconds: 35),
    this.failureCooldown = const Duration(minutes: 10),
  })  : _pool = pool ?? GeminiKeyPool.instance,
        _httpGet = httpGet ?? _defaultHttpGet,
        _cache = cache ?? HiveWorkResearchCache(),
        _now = now ?? DateTime.now;

  final GeminiKeyPool _pool;
  final WorkResearchHttpGet _httpGet;
  final WorkResearchCache _cache;
  final DateTime Function() _now;

  /// مهلة كل طلب مصدر مجاني واحد.
  final Duration freeSourceTimeout;

  /// مهلة طلب Gemini المُسند الواحد.
  final Duration geminiTimeout;

  /// بعد فشل شبكي كامل لا يُعاد المحاولة من نفس الجلسة قبل هذه
  /// المدة، حتى لا تحرق إعادة بناء البطاقة الطلبات.
  final Duration failureCooldown;

  static const Duration _positiveTtl = Duration(days: 30);
  static const Duration _negativeTtl = Duration(days: 7);

  /// كاش جلسة فوق الكاش الدائم + دمج الطلبات المتزامنة.
  final Map<String, Map<String, dynamic>> _memory =
      <String, Map<String, dynamic>>{};
  final Map<String, DateTime> _recentFailures = <String, DateTime>{};
  final Map<String, Future<WorkResearchResult?>> _inFlight =
      <String, Future<WorkResearchResult?>>{};

  /// مفتاح كاش العمل: تصنيف + عنوان مطبّع + سنة المكتبة.
  static String cacheKeyFor(CinemaWork work) => 'v1|${work.category.name}|'
      '${AssistantCinemaFinder.normalizeTitle(work.displayTitle)}|'
      '${work.year ?? ''}';

  /// ابحث عن الناقص من نبذة/تقييم [work].
  ///
  /// يعيد null إن لم ينقص شيء مطلوب (المكتبة كاملة) أو لم يثبت
  /// شيء. النتيجة قد تحمل حقلاً لم يُطلب صراحة إن جلبه الطلب
  /// نفسه مع المطلوب (توفيراً لطلب لاحق)؛ للمستدعي تجاهله.
  /// [requireArabicSynopsis]: نبذة غير عربية لا تُحتسب، فيُكمل
  /// البحث بـ Gemini عن نبذة عربية ولو وُجدت إنجليزية مجاناً.
  Future<WorkResearchResult?> research(
    CinemaWork work, {
    bool needSynopsis = true,
    bool needRating = true,
    bool requireArabicSynopsis = false,
  }) {
    final title = work.displayTitle.trim();
    if (title.isEmpty) return Future<WorkResearchResult?>.value(null);
    final librarySynopsis = assistantWorkSynopsis(work.description);
    final libraryRating = sanitizeCinemaRating(work.rating);
    final wantSynopsis = needSynopsis && librarySynopsis.isEmpty;
    final wantRating = needRating && libraryRating == null;
    if (!wantSynopsis && !wantRating) {
      return Future<WorkResearchResult?>.value(null);
    }
    final key = cacheKeyFor(work);
    final flightKey = '$key|$wantSynopsis|$wantRating|$requireArabicSynopsis';
    return _inFlight.putIfAbsent(
      flightKey,
      () => _research(
        work,
        key: key,
        wantSynopsis: wantSynopsis,
        wantRating: wantRating,
        librarySynopsisMissing: librarySynopsis.isEmpty,
        libraryRatingMissing: libraryRating == null,
        requireArabicSynopsis: requireArabicSynopsis,
      ).whenComplete(() {
        _inFlight.remove(flightKey);
      }),
    );
  }

  Future<WorkResearchResult?> _research(
    CinemaWork work, {
    required String key,
    required bool wantSynopsis,
    required bool wantRating,
    required bool librarySynopsisMissing,
    required bool libraryRatingMissing,
    required bool requireArabicSynopsis,
  }) async {
    try {
      return await _researchInner(
        work,
        key: key,
        wantSynopsis: wantSynopsis,
        wantRating: wantRating,
        librarySynopsisMissing: librarySynopsisMissing,
        libraryRatingMissing: libraryRatingMissing,
        requireArabicSynopsis: requireArabicSynopsis,
      );
    } catch (_) {
      // فشل صامت دائماً: غياب النبذة/التقييم يُعلن بصدق في الواجهة.
      return null;
    }
  }

  Future<WorkResearchResult?> _researchInner(
    CinemaWork work, {
    required String key,
    required bool wantSynopsis,
    required bool wantRating,
    required bool librarySynopsisMissing,
    required bool libraryRatingMissing,
    required bool requireArabicSynopsis,
  }) async {
    final now = _now();
    final cached = await _readEntry(key, now);
    var synopsis = _usableSynopsis(cached?.synopsis, requireArabicSynopsis);
    var rating = cached?.rating;
    var year = cached?.year;
    final synopsisMissFresh = cached != null &&
        cached.synopsisMissAt != null &&
        now.difference(cached.synopsisMissAt!) < _negativeTtl;
    final ratingMissFresh = cached != null &&
        cached.ratingMissAt != null &&
        now.difference(cached.ratingMissAt!) < _negativeTtl;

    final synopsisSettled =
        !wantSynopsis || synopsis != null || synopsisMissFresh;
    final ratingSettled = !wantRating || rating != null || ratingMissFresh;
    if (synopsisSettled && ratingSettled) {
      return _resultOrNull(synopsis, rating, year);
    }

    // فشل شبكي كامل قريباً: لا إعادة محاولة فورية من الجلسة نفسها.
    final failedAt = _recentFailures[key];
    if (failedAt != null && now.difference(failedAt) < failureCooldown) {
      return _resultOrNull(synopsis, rating, year);
    }

    var anySourceResponded = false;
    // غياب ثبت من مصدر قادر على إثباته، فيجوز كاشه سلبياً أسبوعاً.
    var synopsisMissProven = false;
    var ratingMissProven = false;

    bool missingSynopsis() => wantSynopsis && synopsis == null;
    bool missingRating() => wantRating && rating == null;

    void merge(_Candidate? candidate) {
      if (candidate == null) return;
      synopsis ??= _usableSynopsis(candidate.synopsis, requireArabicSynopsis);
      rating ??= candidate.rating;
      if (year == null &&
          candidate.year != null &&
          (work.year == null || candidate.year == work.year)) {
        year = candidate.year;
      }
    }

    void absorb(_SourceOutcome outcome) {
      anySourceResponded = anySourceResponded || outcome.responded;
      synopsisMissProven = synopsisMissProven || outcome.synopsisProven;
      ratingMissProven = ratingMissProven || outcome.ratingProven;
      merge(outcome.candidate);
    }

    // ١) مصدر مجاني بلا مفتاح يجلب الاثنين بطلب واحد (أنمي/مسلسل).
    if (work.category != CinemaCategory.movie) {
      absorb(await _freeBothSource(work,
          requireArabicSynopsis: requireArabicSynopsis));
    }

    // ٢) فيلم تنقصه النبذة فقط: مصادر مجانية بلا مفتاح قبل Gemini.
    if (work.category == CinemaCategory.movie &&
        missingSynopsis() &&
        !missingRating()) {
      absorb(await _freeMovieSynopsis(work,
          requireArabicSynopsis: requireArabicSynopsis));
    }

    // ٣) Gemini المُسند بطلب واحد لما بقي ناقصاً (ويجلب معه الحقل
    // الآخر إن كان ناقصاً من المكتبة والكاش، توفيراً لطلب لاحق).
    if ((missingSynopsis() || missingRating()) && _pool.hasKeys) {
      final askSynopsis = synopsis == null && librarySynopsisMissing;
      final askRating = rating == null && libraryRatingMissing;
      if (askSynopsis || askRating) {
        absorb(await _geminiResearch(
          work,
          askSynopsis: askSynopsis,
          askRating: askRating,
        ));
      }
    }

    // ٤) فيلم ما زالت نبذته ناقصة بعد Gemini: المجاني أخيراً.
    if (work.category == CinemaCategory.movie && missingSynopsis()) {
      absorb(await _freeMovieSynopsis(work,
          requireArabicSynopsis: requireArabicSynopsis));
    }

    final foundSomething = synopsis != null || rating != null;
    if (!foundSomething && !anySourceResponded) {
      // كل شيء فشل شبكياً/مهلة: لا كاش سلبي دائم، تهدئة جلسة فقط.
      _recentFailures[key] = _now();
      return null;
    }

    // كتابة الكاش: النتيجة + علامات غياب لما ثبت غيابه من مصدر
    // ردّ فعلاً، حتى لا يُعاد البحث عنه قبل أسبوع. ما بقي ناقصاً
    // بلا إثبات (فشل عابر) يهدّئ الجلسة فقط ولا يُكاش سلبياً.
    final entry = _Entry(
      synopsis: synopsis ?? cached?.synopsis,
      rating: rating ?? cached?.rating,
      year: year ?? cached?.year,
      at: _now(),
      synopsisMissAt: synopsis != null
          ? null
          : (synopsisMissProven ? _now() : cached?.synopsisMissAt),
      ratingMissAt: rating != null
          ? null
          : (ratingMissProven ? _now() : cached?.ratingMissAt),
    );
    final synopsisUnsettled =
        missingSynopsis() && !synopsisMissFresh && !synopsisMissProven;
    final ratingUnsettled =
        missingRating() && !ratingMissFresh && !ratingMissProven;
    if (synopsisUnsettled || ratingUnsettled) {
      _recentFailures[key] = _now();
    } else {
      _recentFailures.remove(key);
    }
    _memory[key] = entry.toMap();
    await _cache.write(key, entry.toMap());
    return _resultOrNull(synopsis, rating, year);
  }

  WorkResearchResult? _resultOrNull(
      String? synopsis, double? rating, int? year) {
    if (synopsis == null && rating == null) return null;
    return WorkResearchResult(synopsis: synopsis, rating: rating, year: year);
  }

  Future<_Entry?> _readEntry(String key, DateTime now) async {
    var raw = _memory[key];
    raw ??= await _cache.read(key);
    if (raw == null) return null;
    _memory[key] = raw;
    final entry = _Entry.fromMap(raw);
    if (entry == null) return null;
    if (now.difference(entry.at) > _positiveTtl) return null;
    return entry;
  }

  // ------------------------------------------------------------------
  // المصادر المجانية بلا مفاتيح.
  // ------------------------------------------------------------------

  /// أنمي: Jikan؛ مسلسل/دراما/كرتون: TVmaze. طلب واحد، نبذة+تقييم.
  Future<_SourceOutcome> _freeBothSource(
    CinemaWork work, {
    required bool requireArabicSynopsis,
  }) async {
    final title = work.displayTitle.trim();
    try {
      if (work.category == CinemaCategory.anime) {
        final body = await _httpGet(Uri.https(
          'api.jikan.moe',
          '/v4/anime',
          <String, String>{'q': title, 'limit': '5', 'sfw': 'true'},
        )).timeout(freeSourceTimeout);
        final decoded = jsonDecode(body);
        if (decoded is! Map || decoded['data'] is! List) {
          return const _SourceOutcome(responded: false);
        }
        final candidates = <_Candidate>[];
        for (final item in decoded['data'] as List) {
          if (item is! Map) continue;
          final titles = <String>[
            if (item['title'] is String) item['title'] as String,
            if (item['title_english'] is String)
              item['title_english'] as String,
            if (item['title_japanese'] is String)
              item['title_japanese'] as String,
          ];
          final extraTitles = item['titles'];
          if (extraTitles is List) {
            for (final extra in extraTitles) {
              if (extra is Map && extra['title'] is String) {
                titles.add(extra['title'] as String);
              }
            }
          }
          candidates.add(_Candidate(
            titles: titles,
            year: _jikanYear(item),
            synopsis: _cleanSynopsis(item['synopsis']?.toString()),
            rating: _cleanRating(item['score']),
          ));
        }
        return _SourceOutcome(
          responded: true,
          candidate: _pickVerified(work, candidates),
          synopsisProven: !requireArabicSynopsis,
          ratingProven: true,
        );
      }
      final body = await _httpGet(Uri.https(
        'api.tvmaze.com',
        '/search/shows',
        <String, String>{'q': title},
      )).timeout(freeSourceTimeout);
      final decoded = jsonDecode(body);
      if (decoded is! List) return const _SourceOutcome(responded: false);
      final candidates = <_Candidate>[];
      for (final item in decoded) {
        if (item is! Map || item['show'] is! Map) continue;
        final show = item['show'] as Map;
        final ratingMap = show['rating'];
        candidates.add(_Candidate(
          titles: <String>[
            if (show['name'] is String) show['name'] as String,
          ],
          year: _yearFromDate(show['premiered']?.toString()),
          synopsis: _cleanSynopsis(show['summary']?.toString()),
          rating: _cleanRating(ratingMap is Map ? ratingMap['average'] : null),
        ));
      }
      return _SourceOutcome(
        responded: true,
        candidate: _pickVerified(work, candidates),
        synopsisProven: !requireArabicSynopsis,
        ratingProven: true,
      );
    } catch (_) {
      return const _SourceOutcome(responded: false);
    }
  }

  /// نبذة فيلم مجاناً: Wikipedia بلغة العنوان أولاً (عربية لعنوان
  /// عربي)، ثم iTunes Search. بلا تقييم في كليهما.
  Future<_SourceOutcome> _freeMovieSynopsis(
    CinemaWork work, {
    required bool requireArabicSynopsis,
  }) async {
    final wiki = await _wikipediaSynopsis(work,
        requireArabicSynopsis: requireArabicSynopsis);
    if (wiki.candidate != null) return wiki;
    final itunes = await _itunesSynopsis(work,
        requireArabicSynopsis: requireArabicSynopsis);
    return _SourceOutcome(
      responded: wiki.responded || itunes.responded,
      candidate: itunes.candidate,
      synopsisProven: wiki.synopsisProven || itunes.synopsisProven,
    );
  }

  Future<_SourceOutcome> _wikipediaSynopsis(
    CinemaWork work, {
    required bool requireArabicSynopsis,
  }) async {
    final title = work.displayTitle.trim();
    final lang = _hasArabic(title) ? 'ar' : 'en';
    try {
      final body = await _httpGet(Uri.https(
        '$lang.wikipedia.org',
        '/w/api.php',
        <String, String>{
          'action': 'query',
          'generator': 'search',
          'gsrsearch': work.year == null ? title : '$title ${work.year}',
          'gsrlimit': '5',
          'prop': 'extracts|description',
          'exintro': '1',
          'explaintext': '1',
          'exlimit': '5',
          'format': 'json',
          'formatversion': '2',
        },
      )).timeout(freeSourceTimeout);
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['query'] is! Map) {
        return const _SourceOutcome(responded: false);
      }
      final pagesRaw = (decoded['query'] as Map)['pages'];
      final pages = <Map>[];
      if (pagesRaw is List) {
        pages.addAll(pagesRaw.whereType<Map>());
      } else if (pagesRaw is Map) {
        pages.addAll(pagesRaw.values.whereType<Map>());
      }
      final candidates = <_Candidate>[];
      for (final page in pages) {
        final pageTitle = (page['title'] ?? '').toString();
        // إزالة لاحقة التوضيح «(film)»/«(فيلم)» قبل مطابقة العنوان.
        final bareTitle =
            pageTitle.replaceAll(RegExp(r'\s*\([^)]*\)\s*$'), '').trim();
        final description = (page['description'] ?? '').toString();
        final extract = (page['extract'] ?? '').toString();
        candidates.add(_Candidate(
          titles: <String>[bareTitle],
          year: _firstYear(description) ??
              _firstYear(
                  extract.length > 220 ? extract.substring(0, 220) : extract),
          synopsis: _cleanSynopsis(extract),
        ));
      }
      return _SourceOutcome(
        responded: true,
        candidate: _pickVerified(work, candidates),
        synopsisProven: lang == 'ar' || !requireArabicSynopsis,
      );
    } catch (_) {
      return const _SourceOutcome(responded: false);
    }
  }

  Future<_SourceOutcome> _itunesSynopsis(
    CinemaWork work, {
    required bool requireArabicSynopsis,
  }) async {
    final title = work.displayTitle.trim();
    try {
      final body = await _httpGet(Uri.https(
        'itunes.apple.com',
        '/search',
        <String, String>{
          'term': title,
          'media': 'movie',
          'entity': 'movie',
          'limit': '5',
        },
      )).timeout(freeSourceTimeout);
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['results'] is! List) {
        return const _SourceOutcome(responded: false);
      }
      final candidates = <_Candidate>[];
      for (final item in decoded['results'] as List) {
        if (item is! Map) continue;
        candidates.add(_Candidate(
          titles: <String>[
            if (item['trackName'] is String) item['trackName'] as String,
          ],
          year: _yearFromDate(item['releaseDate']?.toString()),
          synopsis: _cleanSynopsis(
            (item['longDescription'] ?? item['shortDescription'])?.toString(),
          ),
        ));
      }
      return _SourceOutcome(
        responded: true,
        candidate: _pickVerified(work, candidates),
        synopsisProven: !requireArabicSynopsis,
      );
    } catch (_) {
      return const _SourceOutcome(responded: false);
    }
  }

  // ------------------------------------------------------------------
  // Gemini المُسند احتياطاً: طلب واحد، JSON فقط، بلا ذكر مصدر.
  // ------------------------------------------------------------------

  Future<_SourceOutcome> _geminiResearch(
    CinemaWork work, {
    required bool askSynopsis,
    required bool askRating,
  }) async {
    final title = work.displayTitle.trim();
    final kind = switch (work.category) {
      CinemaCategory.movie => 'فيلم',
      CinemaCategory.series => 'مسلسل',
      CinemaCategory.anime => 'أنمي',
      CinemaCategory.cartoon => 'كرتون',
      CinemaCategory.asianDrama => 'دراما آسيوية',
    };
    final prompt = 'ابحث في الإنترنت الآن عن العمل التالي وتحقّق أنه العمل '
        'نفسه بالعنوان والسنة قبل ما تجاوب:\n'
        'العنوان: «$title»\n'
        'النوع: $kind\n'
        'سنة الصدور: ${work.year ?? 'غير معروفة عندي'}\n'
        '${work.genres.isEmpty ? '' : 'تصنيفاته: ${work.genres.join('، ')}\n'}'
        'أعد JSON فقط، دون أي نص قبله أو بعده، وبهذا الشكل بالضبط:\n'
        '{"found":true,"title":"$title","year":${work.year ?? 0},'
        '"synopsis":${askSynopsis ? '"نبذة قصيرة"' : 'null'},'
        '"rating":${askRating ? '8.5' : 'null'}}\n'
        'قواعد صارمة:\n'
        '- إن لم تجد العمل نفسه بيقين، أو اختلفت سنة صدوره عن المذكورة، '
        'أعد {"found":false} فقط ولا تخمّن.\n'
        '- title انسخه حرفياً كما هو أعلاه إن كان العمل نفسه.\n'
        '${askSynopsis ? '- synopsis: نبذة قصيرة جداً باللهجة العراقية '
            '(جملتان بالكثير) عن الفكرة الأساسية فقط، دون حرق النهاية '
            'أو موت أي شخصية أو أي مفاجأة، ودون ذكر أي مصدر أو موقع '
            'أو رابط.\n' : ''}'
        '${askRating ? '- rating: تقييم العمل من 10 كما هو منشور فعلاً '
            'في نتائج بحثك؛ إن لم يثبت من البحث ضع null ولا تخمّن '
            'أبداً.\n' : ''}'
        '- لا تخترع سنة أو تقييماً أو قصة لعمل آخر مشابه بالاسم.';
    try {
      final grounded =
          await _pool.generateGroundedText(prompt).timeout(geminiTimeout);
      if (grounded == null) return const _SourceOutcome(responded: false);
      final parsed = _parseGrounded(work, grounded.text);
      return _SourceOutcome(
        responded: parsed.responded,
        candidate: parsed.candidate,
        synopsisProven: parsed.responded && askSynopsis,
        ratingProven: parsed.responded && askRating,
      );
    } catch (_) {
      return const _SourceOutcome(responded: false);
    }
  }

  /// تحليل JSON جواب Gemini والتحقق الصارم منه: found صريح،
  /// عنوان مطابق حرفياً بعد التطبيع، وسنة مطابقة إن عُرفت سنة
  /// المكتبة. أي خلل يرفض النتيجة كلها.
  _SourceOutcome _parseGrounded(CinemaWork work, String text) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) {
      return const _SourceOutcome(responded: false);
    }
    Object? decoded;
    try {
      decoded = jsonDecode(text.substring(start, end + 1));
    } catch (_) {
      return const _SourceOutcome(responded: false);
    }
    if (decoded is! Map || decoded['found'] is! bool) {
      return const _SourceOutcome(responded: false);
    }
    if (decoded['found'] != true) {
      // ردّ صريح بعدم الثبوت: يُكاش سلبياً ولا يُعاد البحث قريباً.
      return const _SourceOutcome(responded: true);
    }
    final returnedTitle = (decoded['title'] ?? '').toString();
    if (AssistantCinemaFinder.normalizeTitle(cleanCinemaTitle(returnedTitle)) !=
        AssistantCinemaFinder.normalizeTitle(work.displayTitle)) {
      return const _SourceOutcome(responded: true);
    }
    final returnedYear = (decoded['year'] as num?)?.toInt();
    if (work.year != null) {
      final tolerance = work.category == CinemaCategory.movie ? 0 : 1;
      if (returnedYear == null ||
          (returnedYear - work.year!).abs() > tolerance) {
        return const _SourceOutcome(responded: true);
      }
    }
    var synopsis = _cleanSynopsis(decoded['synopsis']?.toString());
    // نبذة Gemini مطلوبة عربية وبلا ذكر مصدر؛ غير ذلك تُرفض وحدها.
    if (synopsis != null &&
        (!_isMostlyArabic(synopsis) || _mentionsSource(synopsis))) {
      synopsis = null;
    }
    return _SourceOutcome(
      responded: true,
      candidate: _Candidate(
        titles: <String>[returnedTitle],
        year: returnedYear,
        synopsis: synopsis,
        rating: _cleanRating(decoded['rating']),
      ),
    );
  }

  // ------------------------------------------------------------------
  // تحقق الهوية وتنظيف الحقول.
  // ------------------------------------------------------------------

  /// اختيار مرشح العمل نفسه فقط: عنوان مطابق تماماً بعد التطبيع
  /// (أيٌّ من أسمائه البديلة)، والسنة تحسم بين المتشابهين.
  /// غموض بلا سنة حاسمة يعني رفضاً، لا تخميناً.
  _Candidate? _pickVerified(CinemaWork work, List<_Candidate> candidates) {
    final wanted = AssistantCinemaFinder.normalizeTitle(work.displayTitle);
    final exact = candidates
        .where((candidate) => candidate.titles.any(
              (title) =>
                  AssistantCinemaFinder.normalizeTitle(
                      cleanCinemaTitle(title)) ==
                  wanted,
            ))
        .toList(growable: false);
    if (exact.isEmpty) return null;
    final workYear = work.year;
    if (workYear == null) {
      if (exact.length == 1) return exact.first;
      final years = exact.map((c) => c.year).whereType<int>().toSet();
      return years.length <= 1 ? exact.first : null;
    }
    final tolerance = work.category == CinemaCategory.movie ? 0 : 1;
    for (final candidate in exact) {
      if (candidate.year == workYear) return candidate;
    }
    for (final candidate in exact) {
      final year = candidate.year;
      if (year != null && (year - workYear).abs() <= tolerance) {
        return candidate;
      }
    }
    // مرشح وحيد بعنوان مطابق تماماً: للمسلسل/الأنمي قد تكون سنة
    // المكتبة سنة موسم لا سنة البداية فيُقبل؛ للفيلم اختلاف السنة
    // يعني غالباً نسخة أخرى فيُرفض. سنة مجهولة عند المرشح الوحيد
    // تُقبل بعنوانه المطابق وحده.
    if (exact.length == 1) {
      final only = exact.first;
      if (only.year == null) return only;
      if (work.category != CinemaCategory.movie) return only;
    }
    return null;
  }

  String? _usableSynopsis(String? synopsis, bool requireArabic) {
    final cleaned = _cleanSynopsis(synopsis);
    if (cleaned == null) return null;
    if (requireArabic && !_isMostlyArabic(cleaned)) return null;
    return cleaned;
  }

  /// تنظيف نبذة ورفض غير الصالحة: HTML/كيانات، ملاحظات المصدر
  /// التحريرية، روابط، عبارات عدم يقين، وقصر مفرط. جمل الحرق
  /// الصريحة تحذفها [assistantWorkSynopsis] نفسها.
  String? _cleanSynopsis(String? raw) {
    if (raw == null) return null;
    var text = raw
        .replaceAll(RegExp(r'\[Written by [^\]]*\]', caseSensitive: false), ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .trim();
    if (text.isEmpty) return null;
    final lower = text.toLowerCase();
    if (lower.contains('http://') ||
        lower.contains('https://') ||
        lower.contains('no synopsis information') ||
        lower.contains('غير مؤكد') ||
        lower.contains('ما أعرف هذا العمل') ||
        lower.contains('لا أعرف هذا العمل')) {
      return null;
    }
    text = assistantWorkSynopsis(text, maxChars: 320);
    if (text.length < 25) return null;
    return text;
  }

  /// تقييم مثبت فقط: رقم ضمن 0..10 مقرّب لخانة عشرية، وإلا null.
  double? _cleanRating(Object? raw) {
    final value = raw is num ? raw.toDouble() : double.tryParse('$raw');
    final sanitized = sanitizeCinemaRating(value);
    if (sanitized == null) return null;
    return (sanitized * 10).round() / 10;
  }

  bool _mentionsSource(String text) {
    final lower = text.toLowerCase();
    return lower.contains('wikipedia') ||
        lower.contains('ويكيبيديا') ||
        lower.contains('imdb') ||
        lower.contains('myanimelist') ||
        lower.contains('tvmaze') ||
        lower.contains('حسب المصدر') ||
        lower.contains('وفقاً لموقع') ||
        lower.contains('وفقا لموقع');
  }

  bool _hasArabic(String text) => RegExp(r'[\u0600-\u06FF]').hasMatch(text);

  bool _isMostlyArabic(String text) {
    final arabic = RegExp(r'[\u0600-\u06FF]').allMatches(text).length;
    final latin = RegExp(r'[A-Za-z]').allMatches(text).length;
    return arabic >= 20 && arabic > latin;
  }

  int? _jikanYear(Map item) {
    final year = (item['year'] as num?)?.toInt();
    if (year != null) return year;
    final aired = item['aired'];
    if (aired is Map) return _yearFromDate(aired['from']?.toString());
    return null;
  }

  int? _yearFromDate(String? date) {
    if (date == null || date.length < 4) return null;
    return int.tryParse(date.substring(0, 4));
  }

  int? _firstYear(String text) {
    final match = RegExp(r'\b(?:19|20)\d{2}\b').firstMatch(text);
    return match == null ? null : int.tryParse(match.group(0)!);
  }

  static Future<String> _defaultHttpGet(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(uri);
      request.headers
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(HttpHeaders.userAgentHeader, 'AramTV-Assistant/1.0');
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }
      final bytes = <int>[];
      await for (final chunk in response) {
        if (bytes.length + chunk.length > 1024 * 1024) {
          throw const FormatException('Response too large.');
        }
        bytes.addAll(chunk);
      }
      return utf8.decode(bytes);
    } finally {
      client.close(force: true);
    }
  }
}

class _Candidate {
  const _Candidate({
    required this.titles,
    this.year,
    this.synopsis,
    this.rating,
  });

  final List<String> titles;
  final int? year;
  final String? synopsis;
  final double? rating;
}

class _SourceOutcome {
  const _SourceOutcome({
    required this.responded,
    this.candidate,
    this.synopsisProven = false,
    this.ratingProven = false,
  });

  /// المصدر ردّ فعلاً ببيانات قابلة للتحليل (ولو بلا مطابقة).
  /// false تعني فشل شبكة/مهلة/تحليل، فلا كاش سلبي.
  final bool responded;
  final _Candidate? candidate;

  /// غياب النبذة/التقييم ثبت من هذا المصدر حتى مع اشتراط نبذة
  /// عربية (مصدر عربي القدرة أو Gemini)، فيجوز كاشه سلبياً.
  /// مصدر إنجليزي ردّ بلا نبذة عربية لا يثبت غيابها.
  final bool synopsisProven;
  final bool ratingProven;
}

class _Entry {
  const _Entry({
    required this.at,
    this.synopsis,
    this.rating,
    this.year,
    this.synopsisMissAt,
    this.ratingMissAt,
  });

  final String? synopsis;
  final double? rating;
  final int? year;
  final DateTime at;
  final DateTime? synopsisMissAt;
  final DateTime? ratingMissAt;

  Map<String, dynamic> toMap() => <String, dynamic>{
        'v': 1,
        'synopsis': synopsis,
        'rating': rating,
        'year': year,
        'at': at.millisecondsSinceEpoch,
        'synopsisMissAt': synopsisMissAt?.millisecondsSinceEpoch,
        'ratingMissAt': ratingMissAt?.millisecondsSinceEpoch,
      };

  static _Entry? fromMap(Map<String, dynamic> map) {
    final at = (map['at'] as num?)?.toInt();
    if (at == null) return null;
    DateTime? time(Object? raw) =>
        raw is num ? DateTime.fromMillisecondsSinceEpoch(raw.toInt()) : null;
    return _Entry(
      synopsis: map['synopsis']?.toString(),
      rating: sanitizeCinemaRating((map['rating'] as num?)?.toDouble()),
      year: (map['year'] as num?)?.toInt(),
      at: DateTime.fromMillisecondsSinceEpoch(at),
      synopsisMissAt: time(map['synopsisMissAt']),
      ratingMissAt: time(map['ratingMissAt']),
    );
  }
}
