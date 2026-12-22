import 'dart:async';

import 'cinema_catalog_connectors.dart';
import 'cinema_models.dart';

/// تقدم تحميل قسم سينما: أعمال وصلت فعلاً حتى الآن، لا وعداً.
class CinemaCatalogProgress {
  const CinemaCatalogProgress({
    required this.works,
    required this.completedConnectors,
    required this.totalConnectors,
    required this.fromCache,
    required this.isComplete,
  });

  final List<CinemaWork> works;
  final int completedConnectors;
  final int totalConnectors;
  final bool fromCache;
  final bool isComplete;
}

typedef CinemaCatalogProgressCallback = void Function(
  CinemaCatalogProgress progress,
);

typedef CinemaConnectorsFor = List<CinemaCatalogConnector> Function(
  CinemaCategory category,
);

class _CatalogCacheEntry {
  const _CatalogCacheEntry(this.at, this.works, {this.shortLived = false});
  final DateTime at;
  final List<CinemaWork> works;

  /// قائمة وصلت بلا شبكتي (فشل/مهلة جلبه): عمرها قصير فلا تُحبس
  /// السينما 30 دقيقة بلا مصدرها الأول، ويُعاد جلبه سريعاً.
  final bool shortLived;
}

class _CatalogJob {
  _CatalogJob({
    required this.key,
    required this.category,
    required this.page,
    required this.connectors,
    required this.background,
    required this.sequence,
  }) : results = List<List<CinemaWork>?>.filled(connectors.length, null);

  final String key;
  final CinemaCategory category;
  final int page;
  final List<CinemaCatalogConnector> connectors;
  final List<List<CinemaWork>?> results;
  final int sequence;
  bool background;
  int completed = 0;
  final List<CinemaCatalogProgressCallback> listeners =
      <CinemaCatalogProgressCallback>[];
  final Completer<List<CinemaWork>> completer = Completer<List<CinemaWork>>();
  DateTime? lastProgressAt;
  Timer? progressTimer;
  bool emittedNonEmpty = false;
}

class _ConnectorTask {
  const _ConnectorTask(this.job, this.index);
  final _CatalogJob job;
  final int index;
}

/// محمّل كتالوج سينما سريع ومشترك بين الشاشة والمساعد.
///
/// المشكلة التي يحلها: الشاشة كانت تنتظر كل موصّلات القسم
/// (عشرات المواقع) بـFuture.wait واحد وتمسح القائمة عند كل
/// تبديل قسم، فأبطأ موقع يحبس الشاشة على «0 عمل» ودائرة
/// تحميل، والعودة لقسم تعيد الجلب من الصفر.
///
/// الحل: عرض تدريجي فور وصول أول موصّلات، حد تزامن عالمي
/// حتى لا تختنق الشبكة/الواجهة بعشرات الطلبات وتحليلات HTML،
/// مهلة لكل موصّل، كاش قسم/صفحة مشترك، دمج طلبات متزامنة،
/// وجلب مسبق خلفي بأولوية أدنى من القسم المعروض دائماً.
class CinemaCatalogLoader {
  CinemaCatalogLoader({
    CinemaConnectorsFor? connectorsFor,
    DateTime Function()? now,
    this.maxConcurrent = 12,
    this.connectorTimeout = const Duration(seconds: 6),
    this.cacheTtl = const Duration(minutes: 30),
    this.emptyCacheTtl = const Duration(seconds: 45),
  })  : _connectorsFor = connectorsFor ?? CinemaCatalogConnectors.forCategory,
        _now = now ?? DateTime.now;

  /// نسخة مشتركة: الكاش يبقى عند التنقل بين الأقسام والتبويبات
  /// وإعادة بناء الشاشة، فلا إعادة جلب عند العودة.
  static final Map<String, CinemaCatalogLoader> _scoped =
      <String, CinemaCatalogLoader>{};

  static CinemaCatalogLoader forProviderIds(Iterable<String> providerIds) {
    final ids = providerIds.toSet().toList()..sort();
    final key = ids.join('|');
    return _scoped.putIfAbsent(
      key,
      () => CinemaCatalogLoader(
        // مهلة/تزامن لكل موصّل لا للكتالوج كله: دمج مصادر CloudStream
        // في سينما لا يخنق المصادر القياسية السريعة.
        maxConcurrent: 12,
        connectorTimeout: const Duration(seconds: 6),
        connectorsFor: (category) => CinemaCatalogConnectors.forCategory(
          category,
          providerIds: ids.toSet(),
        ),
      ),
    );
  }

  /// Production Cinema cache: includes former «جديدي» sources inside Cinema.
  static final CinemaCatalogLoader shared =
      CinemaCatalogLoader.forProviderIds(cinemaStandardProviderIds);

  final CinemaConnectorsFor _connectorsFor;
  final DateTime Function() _now;
  final int maxConcurrent;
  final Duration connectorTimeout;
  final Duration cacheTtl;
  final Duration emptyCacheTtl;

  final Map<String, _CatalogCacheEntry> _cache = <String, _CatalogCacheEntry>{};
  final Map<String, _CatalogJob> _jobs = <String, _CatalogJob>{};
  final List<_ConnectorTask> _queue = <_ConnectorTask>[];
  int _running = 0;
  int _sequence = 0;

  String _key(CinemaCategory category, int page) => 'v2|${category.name}|$page';

  /// أعمال مكاشة لقسم/صفحة إن وجدت، حتى لو قدمت: للعرض الفوري
  /// أثناء تحديث خلفي بدل شاشة فارغة.
  List<CinemaWork>? peek(CinemaCategory category, {int page = 1}) =>
      _cache[_key(category, page)]?.works;

  bool _isFresh(_CatalogCacheEntry entry) {
    final ttl =
        entry.works.isEmpty || entry.shortLived ? emptyCacheTtl : cacheTtl;
    return _now().difference(entry.at) < ttl;
  }

  /// تحميل قسم/صفحة مع تقدم تدريجي. الكاش الطازج يعود فوراً؛
  /// الكاش القديم يُعرض فوراً ثم يُحدَّث بالخلفية ويصل التقدم
  /// النهائي عبر [onProgress] نفسه.
  Future<List<CinemaWork>> load(
    CinemaCategory category, {
    int page = 1,
    CinemaCatalogProgressCallback? onProgress,
    bool forceRefresh = false,
    bool background = false,
  }) {
    unawaited(CinemaHealthRegistry.ensureLoaded());
    unawaited(CinemaLearnedTitles.ensureLoaded());
    final key = _key(category, page);
    final cached = _cache[key];
    if (cached != null && !forceRefresh) {
      onProgress?.call(CinemaCatalogProgress(
        works: cached.works,
        completedConnectors: 0,
        totalConnectors: 0,
        fromCache: true,
        isComplete: _isFresh(cached),
      ));
      if (_isFresh(cached)) return Future<List<CinemaWork>>.value(cached.works);
      // قديم: يُعرض الآن ويُحدَّث أدناه (stale-while-revalidate).
    }

    final existing = _jobs[key];
    if (existing != null) {
      if (onProgress != null) existing.listeners.add(onProgress);
      if (!background && existing.background) {
        // صار القسم معروضاً: مهامه تتقدم على الجلب المسبق.
        existing.background = false;
        _pump();
      }
      if (existing.completed > 0) {
        onProgress?.call(_progressOf(existing, isComplete: false));
      }
      return existing.completer.future;
    }

    final connectors = _connectorsFor(category);
    if (connectors.isEmpty) {
      const empty = <CinemaWork>[];
      _cache[key] = _CatalogCacheEntry(_now(), empty);
      onProgress?.call(const CinemaCatalogProgress(
        works: empty,
        completedConnectors: 0,
        totalConnectors: 0,
        fromCache: false,
        isComplete: true,
      ));
      return Future<List<CinemaWork>>.value(empty);
    }

    final job = _CatalogJob(
      key: key,
      category: category,
      page: page,
      connectors: connectors,
      background: background,
      sequence: _sequence++,
    );
    if (onProgress != null) job.listeners.add(onProgress);
    _jobs[key] = job;
    for (var i = 0; i < connectors.length; i++) {
      _queue.add(_ConnectorTask(job, i));
    }
    _pump();
    return job.completer.future;
  }

  /// جلب مسبق خلفي لأقسام بترتيبها، واحداً بعد واحد، بأولوية
  /// أدنى: اختيار المستخدم أي قسم يرقّي مهمته فوراً.
  Future<void> prefetchCategories(List<CinemaCategory> categories) async {
    // كل الأقسام بالتوازي بأولوية خلفية: التنقل إليها فوري من
    // الكاش، والقسم المعروض يرقّي مهمته فوقها دائماً.
    await Future.wait(<Future<void>>[
      for (final category in categories)
        load(category, background: true).then<void>((_) {}, onError: (_) {}),
    ]);
  }

  List<CinemaWork> _merged(_CatalogJob job) => cleanCinemaWorks(
        job.results.whereType<List<CinemaWork>>().expand((works) => works),
        category: job.category,
      );

  CinemaCatalogProgress _progressOf(_CatalogJob job,
          {required bool isComplete}) =>
      CinemaCatalogProgress(
        works: _merged(job),
        completedConnectors: job.completed,
        totalConnectors: job.connectors.length,
        fromCache: false,
        isComplete: isComplete,
      );

  void _emit(_CatalogJob job, {required bool isComplete}) {
    if (job.listeners.isEmpty) return;
    final progress = _progressOf(job, isComplete: isComplete);
    job.lastProgressAt = _now();
    if (progress.works.isNotEmpty) job.emittedNonEmpty = true;
    for (final listener
        in List<CinemaCatalogProgressCallback>.of(job.listeners)) {
      listener(progress);
    }
  }

  void _emitThrottled(_CatalogJob job) {
    final complete = job.completed >= job.connectors.length;
    if (complete) {
      job.progressTimer?.cancel();
      job.progressTimer = null;
      _emit(job, isComplete: true);
      return;
    }
    // أول أعمال تصل تُعرض فوراً؛ بعدها تحديث كل 200ms كحد
    // أقصى حتى لا تعيد الشاشة بناء الشبكة مع كل موصّل.
    final mergedCount = job.results.whereType<List<CinemaWork>>().fold<int>(
          0,
          (sum, works) => sum + works.length,
        );
    if (!job.emittedNonEmpty && mergedCount > 0) {
      _emit(job, isComplete: false);
      return;
    }
    final last = job.lastProgressAt;
    final now = _now();
    if (last == null ||
        now.difference(last) >= const Duration(milliseconds: 120)) {
      _emit(job, isComplete: false);
      return;
    }
    job.progressTimer ??= Timer(const Duration(milliseconds: 120), () {
      job.progressTimer = null;
      if (_jobs[job.key] == job && job.completed < job.connectors.length) {
        _emit(job, isComplete: false);
      }
    });
  }

  void _pump() {
    _queue.sort((a, b) {
      final byPriority =
          (a.job.background ? 1 : 0).compareTo(b.job.background ? 1 : 0);
      if (byPriority != 0) return byPriority;
      // شبكتي أول مهمة جلب دائماً حتى لا يزاحمه الجلب المسبق.
      final aShab = a.job.connectors[a.index].id == shabakatyProviderId ? 0 : 1;
      final bShab = b.job.connectors[b.index].id == shabakatyProviderId ? 0 : 1;
      if (aShab != bShab) return aShab.compareTo(bShab);
      final byJob = a.job.sequence.compareTo(b.job.sequence);
      if (byJob != 0) return byJob;
      return a.index.compareTo(b.index);
    });
    while (_running < maxConcurrent && _queue.isNotEmpty) {
      final task = _queue.removeAt(0);
      _running++;
      unawaited(_runTask(task));
    }
  }

  Future<void> _runTask(_ConnectorTask task) async {
    final job = task.job;
    List<CinemaWork> works;
    final connector = job.connectors[task.index];
    try {
      works = await connector.browse(job.category, page: job.page).timeout(
            // شبكتي طلبه الداخلي مهلته 12 ثانية؛ قطع المحمّل عند 6
            // كان يقتله على 3G قبل اكتماله فيختفي من السينما.
            connector.id == shabakatyProviderId ||
                    isExperimentalCinemaProvider(connector.id)
                ? const Duration(seconds: 14)
                : connectorTimeout,
            onTimeout: () => const <CinemaWork>[],
          );
    } catch (_) {
      // موصّل ميت/محجوب لا يسقط القسم كله.
      works = const <CinemaWork>[];
    }
    // صحة الموصل من نتيجة فعلية: قائمة حقيقية نجاح، وفراغ/مهلة
    // فشل يهبط بمحتواه لنهاية القائمة في الجلبات التالية.
    CinemaHealthRegistry.recordProvider(connector.id,
        success: works.isNotEmpty);
    job.results[task.index] = works;
    job.completed++;
    _running--;
    try {
      _emitThrottled(job);
    } catch (_) {
      // بطاقة واحدة تالفة لا تسقط المكتبة ولا تعلّق التحميل.
    }
    if (job.completed >= job.connectors.length) {
      List<CinemaWork> merged;
      try {
        merged = _merged(job);
      } catch (_) {
        merged = _cache[job.key]?.works ?? const <CinemaWork>[];
      }
      // تحديث فاشل كلياً لا يمسح كاشاً صالحاً أقدم.
      final previous = _cache[job.key];
      if (merged.isNotEmpty || previous == null || previous.works.isEmpty) {
        final shabakatyIndex = job.connectors
            .indexWhere((connector) => connector.id == shabakatyProviderId);
        final shabakatyMissing = shabakatyIndex >= 0 &&
            (job.results[shabakatyIndex]?.isEmpty ?? true);
        _cache[job.key] =
            _CatalogCacheEntry(_now(), merged, shortLived: shabakatyMissing);
      }
      _jobs.remove(job.key);
      if (!job.completer.isCompleted) job.completer.complete(merged);
    }
    _pump();
  }
}
