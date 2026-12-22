import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;

import '../../core/theme/app_theme.dart';
import '../../core/utils/image_cache_sizing.dart';
import '../../services/cinema/cinema_catalog_connectors.dart';
import '../../services/cinema/cinema_catalog_loader.dart';
import '../../services/cinema/cinema_library_service.dart';
import '../../services/cinema/cinema_models.dart';
import 'cinema_details_screen.dart';
import 'cinema_library_screens.dart';
import 'cinema_search_screen.dart';

/// Direction logic for the phone bottom bar over the cinema catalog.
///
/// Hiding needs a sustained scroll down (dead zone against jitter), but
/// showing is deliberately much easier: the first clear reverse movement
/// brings the bar back, so the user is never trapped without navigation
/// and reverse scrolling resumes immediately. Pure and unit-testable.
class CinemaBottomBarVisibilityLogic {
  bool visible = true;
  double _lastOffset = 0;
  double _accumulatedDelta = 0;

  void reset({bool visible = true}) {
    this.visible = visible;
    _accumulatedDelta = 0;
  }

  /// A deliberate reverse (upward) user scroll restores the bar at once,
  /// before any distance threshold, and scrolling itself is never blocked.
  void onReverseUserScroll() {
    _accumulatedDelta = 0;
    visible = true;
  }

  /// Feeds the latest scroll [offset]; returns the bar visibility.
  bool onScrollOffset(double offset) {
    final delta = offset - _lastOffset;
    _lastOffset = offset;
    if (offset <= 24) {
      _accumulatedDelta = 0;
      visible = true;
      return visible;
    }
    if (delta == 0) return visible;
    if ((_accumulatedDelta > 0) != (delta > 0)) _accumulatedDelta = 0;
    _accumulatedDelta += delta;
    if (_accumulatedDelta > 28 && offset > 72) {
      _accumulatedDelta = 0;
      visible = false;
    } else if (_accumulatedDelta < -6) {
      // Reverse drag: restore after only a few pixels, not a full
      // dead-zone of travel, so the way back is obvious and immediate.
      _accumulatedDelta = 0;
      visible = true;
    }
    return visible;
  }
}

class CinemaScreen extends StatelessWidget {
  const CinemaScreen({
    super.key,
    required this.isTv,
    this.isActive = true,
    this.catalogLoader,
    this.allowedCategories,
    this.sectionTitle = 'سينما أرام',
    this.sectionSubtitle = 'مكتبة الأفلام والمسلسلات والأنمي',
    this.providerIds,
    this.autoRefreshInterval,
    this.phoneBottomBarVisibility,
  });

  /// Incremented by the phone shell whenever the cinema tab icon is
  /// tapped, so the catalog returns to the start of the list.
  static final ValueNotifier<int> scrollToTopRequests = ValueNotifier<int>(0);

  /// Phone only: true while the shell bottom bar should be shown over the
  /// cinema catalog. Scrolling down to browse fades it out; scrolling back
  /// up (or reaching the top) fades it in. TV keeps its rail for the remote.
  static final ValueNotifier<bool> phoneBottomBarVisible =
      ValueNotifier<bool>(true);
  final bool isTv;

  /// False while another shell tab is showing: the catalog then does no
  /// scroll-driven work (no page loads, no bottom-bar signals).
  final bool isActive;

  /// للاختبارات: محمّل كتالوج بموصّلات وهمية؛ الافتراضي مشترك
  /// بكاش يبقى بين الأقسام والتبويبات.
  final CinemaCatalogLoader? catalogLoader;
  final List<CinemaCategory>? allowedCategories;
  final String sectionTitle;
  final String sectionSubtitle;
  final List<String>? providerIds;
  final Duration? autoRefreshInterval;
  final ValueNotifier<bool>? phoneBottomBarVisibility;

  @override
  Widget build(BuildContext context) => CinemaCatalogScreen(
        isTv: isTv,
        isActive: isActive,
        catalogLoader: catalogLoader,
        allowedCategories: allowedCategories,
        sectionTitle: sectionTitle,
        sectionSubtitle: sectionSubtitle,
        providerIds: providerIds,
        autoRefreshInterval: autoRefreshInterval,
        phoneBottomBarVisibility: phoneBottomBarVisibility,
      );
}

class CinemaCatalogScreen extends StatefulWidget {
  const CinemaCatalogScreen({
    super.key,
    required this.isTv,
    this.isActive = true,
    this.catalogLoader,
    this.allowedCategories,
    this.sectionTitle = 'سينما أرام',
    this.sectionSubtitle = 'مكتبة الأفلام والمسلسلات والأنمي',
    this.providerIds,
    this.autoRefreshInterval,
    this.phoneBottomBarVisibility,
  });
  final bool isTv;
  final bool isActive;
  final CinemaCatalogLoader? catalogLoader;
  final List<CinemaCategory>? allowedCategories;
  final String sectionTitle;
  final String sectionSubtitle;
  final List<String>? providerIds;
  final Duration? autoRefreshInterval;
  final ValueNotifier<bool>? phoneBottomBarVisibility;

  @override
  State<CinemaCatalogScreen> createState() => _CinemaCatalogScreenState();
}

class _CinemaCatalogScreenState extends State<CinemaCatalogScreen> {
  final ScrollController _scroll = ScrollController();
  CinemaCategory _category = CinemaCategory.movie;
  List<CinemaWork> _works = const <CinemaWork>[];
  List<_HistoryEntry> _history = const <_HistoryEntry>[];
  bool _loading = true;
  bool _catalogComplete = false;
  bool _prefetchStarted = false;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  int _page = 1;
  final CinemaBottomBarVisibilityLogic _bottomBarLogic =
      CinemaBottomBarVisibilityLogic();
  Timer? _autoRefreshTimer;

  // Vertical browsing is NEVER gated on the bottom bar: the catalog
  // scrolls freely up and down whether the bar is shown or faded out.
  // The bar only follows scroll direction (down fades it, up restores
  // it) — it must never lock the user in place while browsing.

  /// Incremented whenever a newer catalog request supersedes older ones
  /// (category change / reset), so stale responses are discarded instead
  /// of overwriting the current category or appending wrong pages.
  int _requestGeneration = 0;

  List<String> get _visibleProviderIds =>
      widget.providerIds ?? cinemaStandardProviderIds;

  CinemaCatalogLoader get _loader =>
      widget.catalogLoader ?? CinemaCatalogLoader.forProviderIds(_visibleProviderIds);

  List<CinemaCategory> get _visibleCategories =>
      widget.allowedCategories ?? cinemaVisibleCategories;

  ValueNotifier<bool> get _phoneBottomBarVisibility =>
      widget.phoneBottomBarVisibility ?? CinemaScreen.phoneBottomBarVisible;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    CinemaScreen.scrollToTopRequests.addListener(_scrollToTop);
    // Entering cinema always starts with the phone bottom bar visible.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !widget.isTv) {
        _phoneBottomBarVisibility.value = true;
      }
    });
    final interval = widget.autoRefreshInterval;
    if (interval != null && interval > Duration.zero) {
      _autoRefreshTimer = Timer.periodic(interval, (_) {
        if (!mounted || !widget.isActive || _loading) return;
        if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
        unawaited(_load(reset: true, forceRefresh: true));
      });
    }
    unawaited(_load(reset: true));
  }

  @override
  void didUpdateWidget(covariant CinemaCatalogScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isActive != widget.isActive && !widget.isTv) {
      // Leaving or re-entering cinema always starts from a visible bar:
      // a bar hidden on a previous visit must never greet the user.
      _bottomBarLogic.reset();
      _phoneBottomBarVisibility.value = true;
    }
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    CinemaScreen.scrollToTopRequests.removeListener(_scrollToTop);
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (!widget.isTv) _phoneBottomBarVisibility.value = true;
    _bottomBarLogic.reset();
    if (!_scroll.hasClients) return;
    unawaited(
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _onScroll() {
    _updatePhoneBottomBarVisibility();
    if (!widget.isActive ||
        !_scroll.hasClients ||
        _loading ||
        !_catalogComplete ||
        _loadingMore ||
        !_hasMore) {
      return;
    }
    if (_scroll.position.extentAfter < 600) unawaited(_loadMore());
  }

  /// Reverse (upward) user scrolling restores the bottom bar immediately;
  /// the scroll view itself is never gated on the bar, so drag scrolling
  /// keeps working whether the bar is shown or faded out.
  bool _onScrollNotification(ScrollNotification notification) {
    if (!widget.isTv &&
        widget.isActive &&
        notification is UserScrollNotification &&
        notification.direction == ScrollDirection.reverse) {
      _bottomBarLogic.onReverseUserScroll();
      _phoneBottomBarVisibility.value = true;
    }
    return false;
  }

  /// Direction-aware: sustained scroll down fades the bar out; a reverse
  /// drag (or reaching the top) brings it back almost immediately.
  void _updatePhoneBottomBarVisibility() {
    if (widget.isTv || !_scroll.hasClients) return;
    if (!widget.isActive) return;
    // Only the bar follows direction; scrolling itself stays free.
    _phoneBottomBarVisibility.value =
        _bottomBarLogic.onScrollOffset(_scroll.offset);
  }

  Future<void> _load({bool reset = false, bool forceRefresh = false}) async {
    if (_loadingMore && !reset) return;
    // A reset (entry / category change / retry) supersedes any in-flight
    // page load: bump the generation so its late response is discarded
    // instead of overwriting or appending to the new category.
    final generation = ++_requestGeneration;
    final category = _category;
    final page = reset ? 1 : _page;
    bool isStale() =>
        !mounted || generation != _requestGeneration || category != _category;
    if (reset) {
      // كاش القسم يُعرض فوراً عند العودة إليه: لا مسح للقائمة
      // ولا «0 عمل» أثناء تحديث خلفي.
      final cached = forceRefresh ? _works : _loader.peek(category);
      setState(() {
        _works = cached ?? const <CinemaWork>[];
        _loading = _works.isEmpty;
        _catalogComplete = false;
        _loadingMore = false;
        _error = null;
        _page = 1;
        _hasMore = true;
      });
    }
    // تاريخ المشاهدة محلي: يلحق بالعرض ولا يحبس جلب الكتالوج.
    unawaited(() async {
      try {
        await CinemaLibraryService.initialize();
        if (!isStale()) {
          setState(() {
            _history = _parseHistory(
              CinemaLibraryService.getHistory(limit: 10),
            );
          });
        }
      } catch (_) {
        // غياب التاريخ لا يعطّل الكتالوج.
      }
    }());
    try {
      // عرض تدريجي: أول موصّلات تصل تظهر أعمالها فوراً، وأبطأ
      // موصّل لا يحبس القسم كله خلف دائرة تحميل.
      final works = await _loader.load(
        category,
        page: page,
        forceRefresh: forceRefresh,
        onProgress: (progress) {
          if (isStale()) return;
          if (progress.works.isEmpty && !progress.isComplete) return;
          setState(() {
            _works = progress.works;
            _loading = false;
            _catalogComplete = progress.isComplete;
            _error = null;
          });
        },
      );
      if (isStale()) return;
      setState(() {
        _works = works;
        _loading = false;
        _catalogComplete = true;
        _loadingMore = false;
        _hasMore = works.isNotEmpty;
        _error = null;
      });
      _enrichGenericTitles(generation, category);
      _prefetchOtherCategories(category);
    } catch (error) {
      if (isStale()) return;
      setState(() {
        _loading = false;
        _catalogComplete = true;
        _loadingMore = false;
        if (_works.isEmpty) _error = error.toString();
      });
    }
  }

  /// بطاقات بعنوان وهمي («البرامج الآسيوية»): اسمها الحقيقي داخل
  /// تفاصيلها، فيُجلب بالخلفية لعدد صغير من أول القائمة ويُصحَّح
  /// العرض في مكانه دون إعادة تحميل أو قفز بالتمرير.
  void _enrichGenericTitles(int generation, CinemaCategory category) {
    unawaited(enrichGenericCinemaTitles(
      _works,
      onCorrected: (corrected) {
        if (!mounted ||
            generation != _requestGeneration ||
            category != _category) {
          return;
        }
        setState(() {
          _works = <CinemaWork>[
            for (final work in _works)
              corrected.containsKey(work.url)
                  ? work.copyWith(title: corrected[work.url])
                  : work,
          ];
        });
      },
    ));
  }

  /// بعد أول قسم يظهر: بقية الأقسام تُجلب مسبقاً بالخلفية
  /// واحداً بعد واحد وبأولوية أدنى، فالتنقل إليها فوري من
  /// الكاش دون إعادة جلب، ودون مزاحمة القسم المعروض.
  void _prefetchOtherCategories(CinemaCategory current) {
    if (_prefetchStarted || widget.providerIds != null) return;
    _prefetchStarted = true;
    final order = _visibleCategories
        .where((category) => category != current)
        .toList(growable: false);
    unawaited(_loader.prefetchCategories(order));
  }

  Future<void> _loadMore() async {
    if (_loading || !_catalogComplete || _loadingMore || !_hasMore) return;
    final generation = _requestGeneration;
    final category = _category;
    final baseWorks = _works;
    setState(() => _loadingMore = true);
    final nextPage = _page + 1;
    bool isStale() =>
        !mounted || generation != _requestGeneration || category != _category;
    try {
      final additions = await _loader.load(
        category,
        page: nextPage,
        onProgress: (progress) {
          if (isStale() || progress.works.isEmpty) return;
          setState(() {
            _works = cleanCinemaWorks(
              <CinemaWork>[...baseWorks, ...progress.works],
              category: category,
            );
          });
        },
      );
      if (isStale()) return;
      setState(() {
        _page = nextPage;
        final merged = cleanCinemaWorks(
            <CinemaWork>[...baseWorks, ...additions],
            category: category);
        _works = merged;
        _hasMore = widget.providerIds != null
            ? merged.length > baseWorks.length
            : additions.isNotEmpty;
        _loadingMore = false;
      });
      _enrichGenericTitles(generation, category);
    } catch (error) {
      if (isStale()) return;
      setState(() {
        _loadingMore = false;
        if (_works.isEmpty) _error = error.toString();
      });
    }
  }

  Future<void> _selectCategory(CinemaCategory category) async {
    if (_category == category) return;
    setState(() => _category = category);
    await _load(reset: true);
  }

  Future<void> _openWork(CinemaWork work) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => CinemaDetailsScreen(work: work)),
    );
    if (mounted) {
      await CinemaLibraryService.initialize();
      setState(() {
        _history = _parseHistory(
          CinemaLibraryService.getHistory(limit: 10),
        );
      });
    }
  }

  Future<void> _openFavorites() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => const CinemaCatalogFavoritesScreen(),
      ),
    );
  }

  Future<void> _openDownloads() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const CinemaDownloadsScreen()),
    );
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const CinemaSettingsScreen()),
    );
  }

  List<_HistoryEntry> _parseHistory(List<Map<String, dynamic>> raw) {
    return raw
        .map((map) {
          final work = CinemaWork.tryFromMap(map);
          if (work == null) return null;
          if (!_visibleProviderIds.contains(work.providerId)) return null;
          final resumeKey =
              (map['lastEpisodeUrl'] ?? map['url'] ?? '').toString();
          return _HistoryEntry(work: work, resumeKey: resumeKey);
        })
        .whereType<_HistoryEntry>()
        .toList();
  }

  Future<void> _openHistory() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => _CinemaHistoryScreen(entries: _history),
      ),
    );
    if (mounted) {
      await CinemaLibraryService.initialize();
      setState(() {
        _history = _parseHistory(CinemaLibraryService.getHistory(limit: 30));
      });
    }
  }

  IconData _categoryIcon(CinemaCategory category) {
    switch (category) {
      case CinemaCategory.movie:
        return Icons.videocam_outlined;
      case CinemaCategory.series:
        return Icons.tv_rounded;
      case CinemaCategory.anime:
        return Icons.auto_awesome_rounded;
      case CinemaCategory.cartoon:
        return Icons.theater_comedy_outlined;
      case CinemaCategory.asianDrama:
        return Icons.language_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final horizontal = widget.isTv ? 30.0 : 16.0;
    final columns = widget.isTv ? 6 : 3;
    return Scaffold(
      backgroundColor: const Color(0xFF0B0805),
      body: Stack(
        children: <Widget>[
          const Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(painter: _GoldenBackdropPainter()),
            ),
          ),
          SafeArea(
            bottom: false,
            child: NotificationListener<ScrollNotification>(
              onNotification: _onScrollNotification,
              child: CustomScrollView(
                controller: _scroll,
                // Always scrollable, in both directions, regardless of the
                // bottom bar: browsing down past the fade and back up must
                // stay smooth and uninterrupted, never locked.
                // Clamping parent keeps the native Android feel and avoids
                // an overscroll spring-back being read as a reverse scroll
                // that would pop the bottom bar back mid-browse.
                physics: const AlwaysScrollableScrollPhysics(
                  parent: ClampingScrollPhysics(),
                ),
                slivers: <Widget>[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding:
                          EdgeInsets.fromLTRB(horizontal, 12, horizontal, 0),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          _OrnateCinemaLogo(size: widget.isTv ? 76 : 62),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                ShaderMask(
                                  shaderCallback: (bounds) =>
                                      const LinearGradient(
                                    colors: <Color>[
                                      Color(0xFFFFE9B0),
                                      Color(0xFFF0C96A),
                                      Color(0xFFC99635),
                                    ],
                                  ).createShader(bounds),
                                  child: Text(
                                    widget.sectionTitle,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: widget.isTv ? 30 : 24,
                                      fontWeight: FontWeight.w900,
                                      height: 1.1,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  widget.sectionSubtitle,
                                  style: const TextStyle(
                                    color: Color(0xFFD8C9A8),
                                    fontSize: 10.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          // Space for the shell back button at the top corner.
                          SizedBox(width: widget.isTv ? 8 : 46),
                        ],
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding:
                          EdgeInsets.fromLTRB(horizontal, 12, horizontal, 0),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              _ActionIcon(
                                icon: Icons.search_rounded,
                                label: 'بحث',
                                onTap: () {
                                  Navigator.of(context).push<void>(
                                    MaterialPageRoute<void>(
                                      builder: (_) => CinemaSearchScreen(
                                        initialCategory: _category,
                                        isTv: widget.isTv,
                                        availableCategories: _visibleCategories,
                                        providerIds: _visibleProviderIds,
                                      ),
                                    ),
                                  );
                                },
                              ),
                              const SizedBox(width: 10),
                              _ActionIcon(
                                icon: Icons.favorite_border_rounded,
                                label: 'المفضلة',
                                onTap: _openFavorites,
                              ),
                              const SizedBox(width: 10),
                              _ActionIcon(
                                icon: Icons.download_rounded,
                                label: 'التنزيلات',
                                onTap: _openDownloads,
                              ),
                              const SizedBox(width: 10),
                              _ActionIcon(
                                icon: Icons.notifications_none_rounded,
                                label: 'إعدادات السينما',
                                showDot: true,
                                onTap: _openSettings,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding:
                          EdgeInsets.fromLTRB(horizontal, 16, horizontal, 0),
                      child: _GoldenHeroBanner(isTv: widget.isTv),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: 66,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        padding:
                            EdgeInsets.fromLTRB(horizontal, 14, horizontal, 4),
                        children: <Widget>[
                          for (final category
                              in _visibleCategories) ...<Widget>[
                            _CategoryPill(
                              label: category.labelAr,
                              icon: _categoryIcon(category),
                              selected: _category == category,
                              onTap: () => _selectCategory(category),
                            ),
                            const SizedBox(width: 9),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (_history.isNotEmpty) ...<Widget>[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding:
                            EdgeInsets.fromLTRB(horizontal, 12, horizontal, 10),
                        child: Row(
                          children: <Widget>[
                            const Expanded(
                              child: Text(
                                'تابع المشاهدة',
                                style: TextStyle(
                                  color: Color(0xFFFFF6E0),
                                  fontSize: 17,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: _openHistory,
                              child: const Padding(
                                padding: EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 4),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    Icon(
                                      Icons.chevron_left_rounded,
                                      color: Color(0xFFE8C87E),
                                      size: 18,
                                    ),
                                    SizedBox(width: 2),
                                    Text(
                                      'عرض الكل',
                                      style: TextStyle(
                                        color: Color(0xFFE8C87E),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: widget.isTv ? 146 : 132,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.symmetric(horizontal: horizontal),
                          itemCount: _history.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(width: 11),
                          itemBuilder: (context, index) {
                            final entry = _history[index];
                            return _ContinueWatchingCard(
                              entry: entry,
                              isTv: widget.isTv,
                              onTap: () => _openWork(entry.work),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                  SliverToBoxAdapter(
                    child: Padding(
                      padding:
                          EdgeInsets.fromLTRB(horizontal, 18, horizontal, 11),
                      child: Row(
                        children: <Widget>[
                          const Icon(
                            Icons.auto_awesome_rounded,
                            color: Color(0xFFF0C96A),
                            size: 19,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              _category.labelAr,
                              style: const TextStyle(
                                color: Color(0xFFFFF6E0),
                                fontSize: 19,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1A140B).withOpacity(0.88),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color:
                                    const Color(0xFFC99635).withOpacity(0.55),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                Text(
                                  _works.length.toString() + ' عمل',
                                  style: const TextStyle(
                                    color: Color(0xFFF0D397),
                                    fontWeight: FontWeight.w800,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                const Icon(
                                  Icons.tune_rounded,
                                  color: Color(0xFFF0D397),
                                  size: 15,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_loading && _works.isEmpty)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: CircularProgressIndicator(
                          color: AppColors.accentPrimary,
                        ),
                      ),
                    )
                  else if (_error != null && _works.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _CatalogMessage(
                        title: 'تعذر جلب المكتبة',
                        message: _error!,
                        actionLabel: 'إعادة المحاولة',
                        onAction: () => _load(reset: true, forceRefresh: true),
                      ),
                    )
                  else if (_works.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _CatalogMessage(
                        title: 'لا توجد نتائج من المصادر الحالية',
                        message: _category == CinemaCategory.anime
                            ? 'لم يرجع مصدر أكوام عناصر مصنفة كأنمي في هذه الصفحة. جرّب البحث بعنوان محدد.'
                            : 'لم تُرجع المصادر أعمالًا لهذا التصنيف في الوقت الحالي.',
                        actionLabel: 'تحديث',
                        onAction: () => _load(reset: true, forceRefresh: true),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        horizontal,
                        0,
                        horizontal,
                        widget.isTv ? 28 : 122,
                      ),
                      sliver: SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: columns,
                          crossAxisSpacing: widget.isTv ? 16 : 12,
                          mainAxisSpacing: widget.isTv ? 20 : 16,
                          childAspectRatio: widget.isTv ? 0.56 : 0.50,
                        ),
                        delegate: SliverChildBuilderDelegate((context, index) {
                          final work = _works[index];
                          return _WorkCard(
                            key: ValueKey<String>(
                                '${work.providerId}|${work.url}'),
                            work: work,
                            isTv: widget.isTv,
                            onTap: () => _openWork(work),
                          );
                        }, childCount: _works.length),
                      ),
                    ),
                  if (_loadingMore || (!_catalogComplete && _works.isNotEmpty))
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.all(20),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: AppColors.accentPrimary,
                          ),
                        ),
                      ),
                    ),
                  if (!_hasMore && _works.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding:
                            EdgeInsets.only(bottom: widget.isTv ? 24 : 122),
                        child: const Center(
                          child: Text(
                            'نهاية النتائج المتاحة',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryEntry {
  const _HistoryEntry({required this.work, required this.resumeKey});
  final CinemaWork work;
  final String resumeKey;
}

class _CinemaHistoryScreen extends StatelessWidget {
  const _CinemaHistoryScreen({required this.entries});
  final List<_HistoryEntry> entries;

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF0B0805),
        appBar: AppBar(title: const Text('تابع المشاهدة')),
        body: ListView.separated(
          padding: const EdgeInsets.all(14),
          itemCount: entries.length,
          separatorBuilder: (_, __) => const SizedBox(height: 11),
          itemBuilder: (context, index) {
            final entry = entries[index];
            return SizedBox(
              height: 132,
              child: _ContinueWatchingCard(
                entry: entry,
                isTv: false,
                fullWidth: true,
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => CinemaDetailsScreen(work: entry.work),
                  ),
                ),
              ),
            );
          },
        ),
      );
}

String _formatClock(int milliseconds) {
  final totalSeconds = (milliseconds / 1000).round();
  final hours = totalSeconds ~/ 3600;
  final minutes = (totalSeconds % 3600) ~/ 60;
  final seconds = totalSeconds % 60;
  final mm = minutes.toString().padLeft(2, '0');
  final ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}

class _ContinueWatchingCard extends StatelessWidget {
  const _ContinueWatchingCard({
    required this.entry,
    required this.isTv,
    required this.onTap,
    this.fullWidth = false,
  });
  final _HistoryEntry entry;
  final bool isTv;
  final VoidCallback onTap;
  final bool fullWidth;

  @override
  Widget build(BuildContext context) {
    final work = entry.work;
    final position = CinemaLibraryService.watchPositionMilliseconds(
      entry.resumeKey,
    );
    final duration = CinemaLibraryService.watchDurationMilliseconds(
      entry.resumeKey,
    );
    final fraction = duration > 0
        ? (position / duration).clamp(0.0, 1.0)
        : (position > 0 ? 0.35 : 0.12);
    final chipText = duration > position && position > 0
        ? 'متبقي ${_formatClock(duration - position)}'
        : (position > 0 ? 'عند ${_formatClock(position)}' : null);
    return SizedBox(
      width: fullWidth ? double.infinity : (isTv ? 350 : 296),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(13, 11, 11, 11),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topRight,
              end: Alignment.bottomLeft,
              colors: <Color>[Color(0xFF241B0E), Color(0xFF100C07)],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: const Color(0xFFC99635).withOpacity(0.55),
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: const Color(0xFFC99635).withOpacity(0.10),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            children: <Widget>[
              Expanded(
                child: Row(
                  children: <Widget>[
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: const Color(0xFFC99635).withOpacity(0.65),
                        ),
                      ),
                      child: _Poster(
                        work: work,
                        url: work.posterUrl,
                        width: isTv ? 72 : 62,
                        height: isTv ? 98 : 86,
                        radius: 11,
                      ),
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          Text(
                            smartCinemaWorkTitle(work),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFFFF6E0),
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            work.category.labelAr +
                                (work.year == null
                                    ? ''
                                    : ' · ' + work.year.toString()),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Color(0xFFCBB98F),
                              fontSize: 11,
                            ),
                          ),
                          if (chipText != null) ...<Widget>[
                            const SizedBox(height: 7),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color:
                                    const Color(0xFFC99635).withOpacity(0.16),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color:
                                      const Color(0xFFC99635).withOpacity(0.35),
                                ),
                              ),
                              child: Text(
                                chipText,
                                style: const TextStyle(
                                  color: Color(0xFFF0D397),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const RadialGradient(
                          colors: <Color>[Color(0xFF4A3512), Color(0xFF171006)],
                        ),
                        border: Border.all(
                          color: const Color(0xFFF0C96A).withOpacity(0.85),
                          width: 1.4,
                        ),
                        boxShadow: <BoxShadow>[
                          BoxShadow(
                            color: const Color(0xFFF0C96A).withOpacity(0.28),
                            blurRadius: 16,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Color(0xFFFFD98A),
                        size: 27,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 9),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Container(
                  height: 4,
                  color: Colors.white.withOpacity(0.13),
                  alignment: Alignment.centerRight,
                  child: FractionallySizedBox(
                    widthFactor: fraction,
                    child: Container(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          colors: <Color>[Color(0xFFB57F26), Color(0xFFFFD98A)],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 11),
          decoration: BoxDecoration(
            gradient: selected
                ? const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Color(0xFFFFE3A1),
                      Color(0xFFF0C96A),
                      Color(0xFFC99635),
                    ],
                  )
                : const LinearGradient(
                    colors: <Color>[Color(0xFF1C160D), Color(0xFF100C07)],
                  ),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: selected
                  ? const Color(0xFFFFE3A1)
                  : const Color(0xFFC99635).withOpacity(0.50),
            ),
            boxShadow: selected
                ? <BoxShadow>[
                    BoxShadow(
                      color: const Color(0xFFF0C96A).withOpacity(0.38),
                      blurRadius: 18,
                      offset: const Offset(0, 5),
                    ),
                  ]
                : const <BoxShadow>[],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: TextStyle(
                  color: selected
                      ? const Color(0xFF2A1C05)
                      : const Color(0xFFFFF1D6),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 7),
              Icon(
                icon,
                size: 19,
                color: selected
                    ? const Color(0xFF2A1C05)
                    : const Color(0xFFF0C96A),
              ),
            ],
          ),
        ),
      );
}

class _GoldenHeroBanner extends StatelessWidget {
  const _GoldenHeroBanner({required this.isTv});
  final bool isTv;

  @override
  Widget build(BuildContext context) => Container(
        height: isTv ? 156 : 134,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: const LinearGradient(
            begin: Alignment.centerRight,
            end: Alignment.centerLeft,
            colors: <Color>[
              Color(0xFF2A1F0E),
              Color(0xFF171006),
              Color(0xFF0D0905)
            ],
          ),
          border: Border.all(color: const Color(0xFFC99635).withOpacity(0.65)),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: const Color(0xFFC99635).withOpacity(0.16),
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Stack(
          children: <Widget>[
            const Positioned.fill(
                child: CustomPaint(painter: _TheaterPainter())),
            Padding(
              padding: EdgeInsets.all(isTv ? 22 : 15),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.movie_creation_outlined,
                    color: const Color(0xFFF6D98B),
                    size: isTv ? 68 : 48,
                    shadows: <Shadow>[
                      Shadow(
                        color: const Color(0xFFF0C96A).withOpacity(0.75),
                        blurRadius: 22,
                      ),
                    ],
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            const Icon(
                              Icons.auto_awesome_rounded,
                              color: Color(0xFFF6D98B),
                              size: 17,
                            ),
                            const SizedBox(width: 7),
                            Flexible(
                              child: ShaderMask(
                                shaderCallback: (bounds) =>
                                    const LinearGradient(
                                  colors: <Color>[
                                    Color(0xFFFFE9B0),
                                    Color(0xFFF0C96A),
                                  ],
                                ).createShader(bounds),
                                child: const Text(
                                  'اكتشف عملك القادم',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 19,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            const Icon(
                              Icons.auto_awesome_rounded,
                              color: Color(0xFFF6D98B),
                              size: 15,
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'تصفح مكتبة متصلة بالمصادر، وافتح التفاصيل وشغّل المتاح داخل أرام.',
                          style: TextStyle(
                            color: Color(0xFFE4D3AC),
                            fontSize: 11.5,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
}

class _OrnateCinemaLogo extends StatelessWidget {
  const _OrnateCinemaLogo({required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: CustomPaint(painter: _OrnateLogoPainter()),
      );
}

class _OrnateLogoPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final gold = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..shader = const LinearGradient(
        colors: <Color>[Color(0xFFFFE9B0), Color(0xFFB57F26)],
      ).createShader(Offset.zero & size);
    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..color = const Color(0xFFF0C96A).withOpacity(0.16)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7);

    Path diamond(double radius) => Path()
      ..moveTo(center.dx, center.dy - radius)
      ..lineTo(center.dx + radius, center.dy)
      ..lineTo(center.dx, center.dy + radius)
      ..lineTo(center.dx - radius, center.dy)
      ..close();

    canvas.drawPath(diamond(size.width * 0.47), glow);
    canvas.drawPath(diamond(size.width * 0.47), gold);
    canvas.drawPath(diamond(size.width * 0.38), gold);
    canvas.drawCircle(center, size.width * 0.27, gold);
    canvas.drawCircle(
      center,
      size.width * 0.27,
      Paint()..color = const Color(0xFF1D1407).withOpacity(0.72),
    );
    final play = Path()
      ..moveTo(center.dx - size.width * 0.09, center.dy - size.width * 0.14)
      ..lineTo(center.dx + size.width * 0.16, center.dy)
      ..lineTo(center.dx - size.width * 0.09, center.dy + size.width * 0.14)
      ..close();
    canvas.drawPath(
      play,
      Paint()
        ..shader = const LinearGradient(
          colors: <Color>[Color(0xFFFFE9B0), Color(0xFFD9A94A)],
        ).createShader(Offset.zero & size),
    );
    final dot = Paint()..color = const Color(0xFFFFE9B0);
    for (final offset in <Offset>[
      Offset(center.dx, size.height * 0.06),
      Offset(center.dx, size.height * 0.94),
      Offset(size.width * 0.06, center.dy),
      Offset(size.width * 0.94, center.dy),
    ]) {
      canvas.drawCircle(offset, 1.8, dot);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GoldenBackdropPainter extends CustomPainter {
  const _GoldenBackdropPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0xFF171006),
            Color(0xFF0B0805),
            Color(0xFF070504),
          ],
        ).createShader(rect),
    );
    canvas.drawCircle(
      Offset(size.width * 0.78, -size.height * 0.05),
      size.width * 0.72,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            const Color(0xFFF0C96A).withOpacity(0.20),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(
            center: Offset(size.width * 0.78, -size.height * 0.05),
            radius: size.width * 0.72,
          ),
        ),
    );
    canvas.drawCircle(
      Offset(size.width * 0.08, size.height * 0.42),
      size.width * 0.55,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[
            const Color(0xFFB57F26).withOpacity(0.10),
            Colors.transparent,
          ],
        ).createShader(
          Rect.fromCircle(
            center: Offset(size.width * 0.08, size.height * 0.42),
            radius: size.width * 0.55,
          ),
        ),
    );
    // Deterministic sparkles, denser near the top like the reference.
    var seed = 42;
    double next() {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed / 0x7fffffff;
    }

    for (var i = 0; i < 90; i++) {
      final x = next() * size.width;
      final y = next() * next() * size.height;
      final r = 0.6 + next() * 1.5;
      final paint = Paint()
        ..color = const Color(0xFFFFD98A).withOpacity(0.12 + next() * 0.5);
      canvas.drawCircle(Offset(x, y), r, paint);
      if (i % 13 == 0) {
        final len = 5 + next() * 6;
        final star = Paint()
          ..color = const Color(0xFFFFE9B0).withOpacity(0.55)
          ..strokeWidth = 0.8;
        canvas.drawLine(Offset(x - len, y), Offset(x + len, y), star);
        canvas.drawLine(Offset(x, y - len), Offset(x, y + len), star);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _TheaterPainter extends CustomPainter {
  const _TheaterPainter();
  @override
  void paint(Canvas canvas, Size size) {
    // Cinema screen glow on the left, seat silhouettes below it.
    final screenRect = Rect.fromLTWH(
      size.width * 0.015,
      size.height * 0.10,
      size.width * 0.34,
      size.height * 0.52,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(screenRect, const Radius.circular(6)),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            const Color(0xFFFFE9B0).withOpacity(0.34),
            const Color(0xFF8A5A1E).withOpacity(0.10),
          ],
        ).createShader(screenRect),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(screenRect, const Radius.circular(6)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFFF0C96A).withOpacity(0.35),
    );
    final ray = Paint()
      ..color = const Color(0xFFFFD98A).withOpacity(0.07)
      ..style = PaintingStyle.fill;
    final rayPath = Path()
      ..moveTo(screenRect.right, screenRect.top + 8)
      ..lineTo(size.width * 0.62, size.height * 0.02)
      ..lineTo(size.width * 0.62, size.height * 0.98)
      ..lineTo(screenRect.right, screenRect.bottom - 8)
      ..close();
    canvas.drawPath(rayPath, ray);

    for (var row = 0; row < 3; row++) {
      final y = size.height * (0.70 + row * 0.11);
      final seatW = size.width * (0.055 + row * 0.012);
      final seatH = size.height * (0.13 + row * 0.025);
      for (var i = 0; i < 6; i++) {
        final x = size.width * 0.02 + i * (seatW + 7) + row * 5;
        final seat = RRect.fromRectAndCorners(
          Rect.fromLTWH(x, y, seatW, seatH),
          topLeft: const Radius.circular(7),
          topRight: const Radius.circular(7),
        );
        canvas.drawRRect(
          seat,
          Paint()..color = const Color(0xFF3A140D).withOpacity(0.88),
        );
        canvas.drawRRect(
          seat,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 0.7
            ..color = const Color(0xFFF0C96A).withOpacity(0.22),
        );
      }
    }
    var seed = 7;
    double next() {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed / 0x7fffffff;
    }

    for (var i = 0; i < 34; i++) {
      canvas.drawCircle(
        Offset(next() * size.width, next() * size.height),
        0.7 + next() * 1.3,
        Paint()
          ..color = const Color(0xFFFFD98A).withOpacity(0.25 + next() * 0.55),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class CinemaCatalogFavoritesScreen extends StatefulWidget {
  const CinemaCatalogFavoritesScreen({super.key});
  @override
  State<CinemaCatalogFavoritesScreen> createState() =>
      _CinemaCatalogFavoritesScreenState();
}

class _CinemaCatalogFavoritesScreenState
    extends State<CinemaCatalogFavoritesScreen> {
  List<CinemaWork> _items = const <CinemaWork>[];
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    await CinemaLibraryService.initialize();
    if (!mounted) return;
    setState(() {
      _items = cleanCinemaWorks(
        CinemaLibraryService.getBookmarks()
            .map(CinemaWork.tryFromMap)
            .whereType<CinemaWork>(),
      );
      _ready = true;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.backgroundDeep,
        appBar: AppBar(title: const Text('مفضلة السينما')),
        body: !_ready
            ? const Center(
                child:
                    CircularProgressIndicator(color: AppColors.accentPrimary),
              )
            : _items.isEmpty
                ? const _CatalogMessage(
                    title: 'مفضلتك فارغة',
                    message: 'احفظ الأعمال من صفحة التفاصيل لتظهر هنا.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(14),
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 9),
                    itemBuilder: (context, index) {
                      final work = _items[index];
                      return ListTile(
                        tileColor: AppColors.backgroundPanel,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        leading: _Poster(
                            work: work,
                            url: work.posterUrl,
                            width: 48,
                            height: 67),
                        title: Text(
                          smartCinemaWorkTitle(work),
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        subtitle: Text(
                          work.category.labelAr + ' · ' + work.providerId,
                          style: const TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                        onTap: () => Navigator.of(context)
                            .push<void>(
                              MaterialPageRoute<void>(
                                builder: (_) => CinemaDetailsScreen(work: work),
                              ),
                            )
                            .then((_) => _load()),
                        trailing: IconButton(
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: AppColors.danger,
                          ),
                          onPressed: () async {
                            await CinemaLibraryService.removeBookmark(work.url);
                            await _load();
                          },
                        ),
                      );
                    },
                  ),
      );
}

class _WorkCard extends StatelessWidget {
  const _WorkCard({
    super.key,
    required this.work,
    required this.isTv,
    required this.onTap,
  });
  final CinemaWork work;
  final bool isTv;
  final VoidCallback onTap;

  String get _providerLabel {
    switch (work.providerId) {
      case 'cinemana':
        return 'شبكتي';
      case 'dima-toon':
        return 'Dima Toon';
      case 'akwam':
        return 'Akwam';
      default:
        return work.providerId;
    }
  }

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: const Color(0xFFC99635).withOpacity(0.70),
                    width: 1.2,
                  ),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                      color: const Color(0xFFC99635).withOpacity(0.18),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Stack(
                  children: <Widget>[
                    Positioned.fill(
                      child:
                          _Poster(work: work, url: work.posterUrl, radius: 15),
                    ),
                    PositionedDirectional(
                      top: 7,
                      start: 7,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.72),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: const Color(0xFFC99635).withOpacity(0.35),
                          ),
                        ),
                        child: Text(
                          _providerLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (work.rating != null)
                      PositionedDirectional(
                        bottom: 7,
                        end: 7,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.78),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: const Color(0xFFC99635).withOpacity(0.45),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: <Widget>[
                              const Icon(
                                Icons.star_rounded,
                                color: Color(0xFFF6C453),
                                size: 13,
                              ),
                              const SizedBox(width: 3),
                              Text(
                                work.rating!.toStringAsFixed(1),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              smartCinemaWorkTitle(work),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: const Color(0xFFFFF6E0),
                fontSize: isTv ? 15 : 12.5,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              work.year?.toString() ?? work.category.labelAr,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Color(0xFFB8A888), fontSize: 10.5),
            ),
          ],
        ),
      );
}

class _Poster extends StatefulWidget {
  const _Poster({
    this.work,
    this.url,
    this.width,
    this.height,
    this.radius = 12,
  });
  final CinemaWork? work;
  final String? url;
  final double? width;
  final double? height;
  final double radius;

  @override
  State<_Poster> createState() => _PosterState();
}

class _PosterState extends State<_Poster> {
  String? _resolvedUrl;
  bool _resolveStarted = false;
  bool _primaryFailed = false;

  @override
  void didUpdateWidget(_Poster oldWidget) {
    super.didUpdateWidget(oldWidget);
    // إعادة ترتيب القائمة لا تورّث بطاقةً حالة غلاف عمل آخر.
    if (oldWidget.work?.url != widget.work?.url ||
        oldWidget.url != widget.url) {
      _resolvedUrl = null;
      _resolveStarted = false;
      _primaryFailed = false;
    }
  }

  void _resolveFallback() {
    final work = widget.work;
    if (work == null || _resolveStarted) return;
    _resolveStarted = true;
    CinemaPosterResolver.resolve(work).then((url) {
      if (mounted && url != null && url.startsWith('http')) {
        setState(() => _resolvedUrl = url);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.url?.trim() ?? '';
    final value = _resolvedUrl ??
        (!_primaryFailed && primary.startsWith('http') ? primary : '');
    if (value.isEmpty && !_resolveStarted) {
      // No cover from the source: look one up once in the
      // background (not a fresh post-frame callback per rebuild).
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _resolveFallback();
      });
    }
    final screenWidth = MediaQuery.sizeOf(context).width;
    final displayWidth =
        widget.width ?? screenWidth / (screenWidth > 900 ? 6 : 3);
    final child = value.startsWith('http')
        ? Image.network(
            value,
            headers: cinemaPosterHeaders(widget.work),
            cacheWidth: imageCacheWidthFor(context, displayWidth),
            fit: BoxFit.cover,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) {
              if (_resolvedUrl == null && !_primaryFailed) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) {
                    setState(() => _primaryFailed = true);
                    _resolveFallback();
                  }
                });
              }
              return const _PosterFallback();
            },
          )
        : const _PosterFallback();
    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.radius),
      child: SizedBox(width: widget.width, height: widget.height, child: child),
    );
  }
}

class _PosterFallback extends StatelessWidget {
  const _PosterFallback();
  @override
  Widget build(BuildContext context) => Container(
        color: AppColors.backgroundElevated,
        alignment: Alignment.center,
        child: const Icon(
          Icons.movie_outlined,
          color: AppColors.accentGold,
          size: 30,
        ),
      );
}

class _ActionIcon extends StatelessWidget {
  const _ActionIcon({
    required this.icon,
    required this.label,
    required this.onTap,
    this.showDot = false,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool showDot;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: onTap,
          child: Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(
                colors: <Color>[Color(0xFF241B0E), Color(0xFF100C07)],
              ),
              border: Border.all(
                color: const Color(0xFFC99635).withOpacity(0.65),
              ),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: const Color(0xFFC99635).withOpacity(0.14),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Icon(icon, color: const Color(0xFFF0D397), size: 21),
                if (showDot)
                  Positioned(
                    top: 9,
                    right: 10,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color(0xFFF6C453),
                        boxShadow: <BoxShadow>[
                          BoxShadow(color: Color(0xFFF6C453), blurRadius: 7),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
}

class _CatalogMessage extends StatelessWidget {
  const _CatalogMessage({
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.video_library_outlined,
                size: 48,
                color: AppColors.accentGold,
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              if (actionLabel != null && onAction != null) ...<Widget>[
                const SizedBox(height: 13),
                OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
              ],
            ],
          ),
        ),
      );
}
