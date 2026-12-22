import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/golden_design.dart';
import '../../core/utils/image_cache_sizing.dart';
import '../../services/assistant/assistant_cinema_finder.dart';
import '../../services/cinema/cinema_catalog_connectors.dart';
import '../../services/cinema/cinema_models.dart';
import 'cinema_details_screen.dart';

class CinemaSearchScreen extends StatefulWidget {
  const CinemaSearchScreen({
    super.key,
    required this.initialCategory,
    this.isTv = false,
    this.availableCategories,
    this.providerIds,
  });
  final CinemaCategory initialCategory;
  final bool isTv;
  final List<CinemaCategory>? availableCategories;
  final List<String>? providerIds;

  @override
  State<CinemaSearchScreen> createState() => _CinemaSearchScreenState();
}

class _CinemaSearchScreenState extends State<CinemaSearchScreen> {
  /// Null means "search every section".
  CinemaCategory? _category;
  final TextEditingController _query = TextEditingController();
  final ScrollController _scroll = ScrollController();
  List<CinemaWork> _results = const <CinemaWork>[];
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  bool _searched = false;
  String? _error;
  int _page = 1;

  /// Newer searches supersede older ones; stale responses are discarded
  /// instead of replacing the results of the latest query/category.
  int _requestGeneration = 0;

  /// بحث حي أثناء الكتابة: كل حرف يعيد جدولة بحث قصير التأخير،
  /// فتظهر النتائج المطابقة للمقصود تدريجياً قبل إكمال الاسم
  /// والضغط على بحث، والجيل الأحدث يلغي نتائج الأقدم دائماً.
  Timer? _liveSearchTimer;
  static const Duration liveSearchDebounce = Duration(milliseconds: 500);

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory;
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _liveSearchTimer?.cancel();
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _liveSearchTimer?.cancel();
    if (value.trim().length < 2) {
      _requestGeneration++;
      setState(() {
        _results = const <CinemaWork>[];
        _loading = false;
        _error = null;
        _hasMore = false;
        _searched = false;
      });
      return;
    }
    _liveSearchTimer = Timer(liveSearchDebounce, () {
      if (mounted) unawaited(_search());
    });
  }

  void _onScroll() {
    if (!_scroll.hasClients || _loading || _loadingMore || !_hasMore) return;
    if (_scroll.position.extentAfter < 500) unawaited(_loadMore());
  }

  List<CinemaCategory> get _availableCategories =>
      widget.availableCategories ?? cinemaVisibleCategories;

  List<CinemaCategory> get _scopeCategories {
    if (_category == null) return _availableCategories;
    return _availableCategories
        .where((category) => category == _category)
        .toList(growable: false);
  }

  List<CinemaCatalogConnector> _connectorsFor(CinemaCategory category) {
    final allowed = (widget.providerIds ?? cinemaStandardProviderIds).toSet();
    return CinemaCatalogConnectors.forCategory(category, providerIds: allowed);
  }

  Future<List<CinemaWork>> _fetchPage(
    String term,
    int page, {
    void Function(List<CinemaWork> partial)? onPartial,
  }) async {
    // كل الموصلات بالتوازي بحد تزامن واسع ونتائج تدريجية: أول
    // نتائج تظهر فور وصولها، وأبطأ مصدر لا يحبس البحث كله.
    // الاسم العربي يُبحث أيضاً باسمه الأصلي الإنجليزي ونقحرته،
    // فيتعرف النظام على المقصود أياً كانت لغة كتابته.
    final variants = AssistantCinemaFinder.searchQueryVariants(term);
    final seen = <String>{};
    final tasks = <(CinemaCatalogConnector, CinemaCategory, String)>[];
    for (final variant in variants) {
      for (final category in _scopeCategories) {
        for (final connector in _connectorsFor(category)) {
          if (seen.add('${connector.id}|${category.name}|$variant')) {
            tasks.add((connector, category, variant));
          }
        }
      }
    }
    final out = <CinemaWork>[];
    var next = 0;
    Future<void> worker() async {
      while (next < tasks.length) {
        final (connector, category, variant) = tasks[next++];
        List<CinemaWork> works;
        try {
          works = await connector.search(variant, category, page: page).timeout(
                connector.id == shabakatyProviderId ||
                        isExperimentalCinemaProvider(connector.id)
                    ? const Duration(seconds: 15)
                    : const Duration(seconds: 6),
                onTimeout: () => const <CinemaWork>[],
              );
        } catch (_) {
          works = const <CinemaWork>[];
        }
        CinemaHealthRegistry.recordProvider(connector.id,
            success: works.isNotEmpty);
        if (works.isNotEmpty) {
          out.addAll(works);
          onPartial?.call(List<CinemaWork>.of(out));
        }
      }
    }

    final workers = tasks.length < 16 ? tasks.length : 16;
    await Future.wait(<Future<void>>[
      for (var i = 0; i < workers; i++) worker(),
    ]);
    return out;
  }

  /// شبكتي أولاً 100% في البحث أيضاً، ثم الأقرب للمقصود بتشابه
  /// العنوان (عربياً أو إنجليزياً أو بخطأ إملائي)، وأنمي سلاير
  /// أخيراً دائماً.
  List<CinemaWork> _rankForQuery(List<CinemaWork> works, String term) {
    final scored = <(int, double, CinemaWork)>[
      for (var i = 0; i < works.length; i++)
        (
          i,
          AssistantCinemaFinder.titleSimilarity(
              term, smartCinemaWorkTitle(works[i])),
          works[i],
        ),
    ];
    scored.sort((a, b) {
      // أنمي سلاير أخيراً في نتائج البحث أيضاً.
      final slayer = (isAnimeSlayerWork(a.$3) ? 1 : 0)
          .compareTo(isAnimeSlayerWork(b.$3) ? 1 : 0);
      if (slayer != 0) return slayer;
      final shabakaty = (isShabakatyWork(b.$3) ? 1 : 0)
          .compareTo(isShabakatyWork(a.$3) ? 1 : 0);
      if (shabakaty != 0) return shabakaty;
      final byScore = b.$2.compareTo(a.$2);
      return byScore != 0 ? byScore : a.$1.compareTo(b.$1);
    });
    return <CinemaWork>[for (final entry in scored) entry.$3];
  }

  bool get _scopeHasPaging => _scopeCategories.any(
        (category) => _connectorsFor(category)
            .any((connector) => connector.id == 'akwam'),
      );

  Future<void> _search({bool reset = true}) async {
    final term = _query.text.trim();
    if (term.isEmpty) {
      setState(() {
        _results = const <CinemaWork>[];
        _error = null;
        _hasMore = false;
        _searched = false;
      });
      return;
    }
    final generation = ++_requestGeneration;
    if (reset) {
      setState(() {
        _loading = true;
        _loadingMore = false;
        _error = null;
        _page = 1;
        _results = const <CinemaWork>[];
        _hasMore = false;
        _searched = true;
      });
    }
    try {
      final items = _rankForQuery(
          cleanCinemaWorks(
              await _fetchPage(term, _page, onPartial: (partial) {
                if (!mounted || generation != _requestGeneration) return;
                setState(() {
                  _results = _rankForQuery(
                      cleanCinemaWorks(partial, category: _category), term);
                  _loading = false;
                  _error = null;
                });
              }),
              category: _category),
          term);
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _results = items;
        _loading = false;
        _loadingMore = false;
        _hasMore = items.isNotEmpty && _scopeHasPaging;
        _error = null;
      });
      // عناوين وهمية في النتائج تُصحَّح باسمها الحقيقي من داخلها.
      unawaited(enrichGenericCinemaTitles(
        items,
        onCorrected: (corrected) {
          if (!mounted || generation != _requestGeneration) return;
          setState(() {
            _results = <CinemaWork>[
              for (final work in _results)
                corrected.containsKey(work.url)
                    ? work.copyWith(title: corrected[work.url])
                    : work,
            ];
          });
        },
      ));
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore || _query.text.trim().isEmpty) {
      return;
    }
    final generation = _requestGeneration;
    setState(() => _loadingMore = true);
    final next = _page + 1;
    try {
      final more = await _fetchPage(_query.text.trim(), next);
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _page = next;
        _results = cleanCinemaWorks(<CinemaWork>[..._results, ...more],
            category: _category);
        _hasMore = more.isNotEmpty && _scopeHasPaging;
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<void> _selectScope(CinemaCategory? category) async {
    if (_category == category) return;
    setState(() => _category = category);
    if (_query.text.trim().isNotEmpty) await _search();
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
    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 14, horizontal, 0),
                child: GoldenHeader(
                  title: 'البحث في السينما',
                  subtitle: 'ابحث في كل الأقسام أو اختر قسماً محدداً',
                  icon: Icons.manage_search_rounded,
                  actions: <Widget>[
                    GoldenIconButton(
                      icon: Icons.arrow_forward_rounded,
                      tooltip: 'رجوع',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 18, horizontal, 0),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: Golden.panelGradient,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: Golden.goldDeep.withOpacity(0.65),
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: Golden.gold.withOpacity(0.12),
                        blurRadius: 18,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: TextField(
                    controller: _query,
                    autofocus: true,
                    textInputAction: TextInputAction.search,
                    onChanged: _onQueryChanged,
                    onSubmitted: (_) {
                      _liveSearchTimer?.cancel();
                      _search();
                    },
                    style: const TextStyle(color: Golden.text, fontSize: 15),
                    decoration: InputDecoration(
                      hintText:
                          'ابحث بالعربية أو الإنجليزية عن فيلم أو مسلسل أو أنمي',
                      hintStyle: const TextStyle(color: Golden.faint),
                      prefixIcon: const Icon(
                        Icons.search_rounded,
                        color: Golden.gold,
                      ),
                      suffixIcon: IconButton(
                        onPressed: () {
                          _liveSearchTimer?.cancel();
                          _requestGeneration++;
                          _query.clear();
                          setState(() {
                            _results = const <CinemaWork>[];
                            _error = null;
                            _hasMore = false;
                            _searched = false;
                          });
                        },
                        icon: const Icon(
                          Icons.close_rounded,
                          color: Golden.muted,
                        ),
                      ),
                      border: InputBorder.none,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 16,
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(
                height: 66,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.fromLTRB(horizontal, 14, horizontal, 4),
                  children: <Widget>[
                    GoldenPill(
                      label: 'كل الأقسام',
                      icon: Icons.apps_rounded,
                      selected: _category == null,
                      onTap: () => _selectScope(null),
                    ),
                    const SizedBox(width: 9),
                    for (final category in _availableCategories) ...<Widget>[
                      GoldenPill(
                        label: category.labelAr,
                        icon: _categoryIcon(category),
                        selected: _category == category,
                        onTap: () => _selectScope(category),
                      ),
                      const SizedBox(width: 9),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 6, horizontal, 10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: _loading ? null : _search,
                  child: Container(
                    height: 52,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: Golden.goldGradient,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Golden.gold.withOpacity(0.35),
                          blurRadius: 18,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (_loading)
                          const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Color(0xFF2A1C05),
                            ),
                          )
                        else
                          const Icon(
                            Icons.search_rounded,
                            color: Color(0xFF2A1C05),
                          ),
                        const SizedBox(width: 8),
                        Text(
                          _category == null
                              ? 'ابحث في كل الأقسام'
                              : 'ابحث في ${_category!.labelAr}',
                          style: const TextStyle(
                            color: Color(0xFF2A1C05),
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(child: _buildResults(horizontal)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResults(double horizontal) {
    if (_loading && _results.isEmpty) {
      return const Center(
        child: CircularProgressIndicator(color: Golden.gold),
      );
    }
    if (_error != null && _results.isEmpty) {
      return _SearchMessage(
        title: 'تعذر إكمال البحث',
        message: _error!,
        action: _search,
      );
    }
    if (_results.isEmpty) {
      return _SearchMessage(
        title: _searched ? 'لا توجد نتائج' : 'ابحث عن عمل',
        message: _searched
            ? 'لم تُرجع المصادر نتائج مطابقة لهذا العنوان في النطاق المختار.'
            : 'اختر كل الأقسام أو قسماً محدداً ثم اكتب اسم العمل.',
      );
    }
    return Column(
      children: <Widget>[
        Padding(
          padding: EdgeInsets.fromLTRB(horizontal, 4, horizontal, 8),
          child: GoldenSectionTitle(
            'نتائج البحث',
            trailing: Text(
              '${_results.length} عمل',
              style: const TextStyle(
                color: Golden.gold,
                fontWeight: FontWeight.w800,
                fontSize: 12,
              ),
            ),
          ),
        ),
        Expanded(
          child: GridView.builder(
            controller: _scroll,
            padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 28),
            itemCount: _results.length + (_loadingMore ? 1 : 0),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: widget.isTv ? 5 : 3,
              crossAxisSpacing: 12,
              mainAxisSpacing: 16,
              childAspectRatio: widget.isTv ? 0.56 : 0.50,
            ),
            itemBuilder: (context, index) {
              if (index >= _results.length) {
                return const Center(
                  child: CircularProgressIndicator(color: Golden.gold),
                );
              }
              final work = _results[index];
              return _SearchWorkCard(
                work: work,
                showCategory: _category == null,
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => CinemaDetailsScreen(work: work),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SearchWorkCard extends StatelessWidget {
  const _SearchWorkCard({
    required this.work,
    required this.onTap,
    required this.showCategory,
  });
  final CinemaWork work;
  final VoidCallback onTap;
  final bool showCategory;

  @override
  Widget build(BuildContext context) {
    final rating = sanitizeCinemaRating(work.rating);
    return InkWell(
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
                  color: Golden.goldDeep.withOpacity(0.70),
                  width: 1.2,
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Golden.goldDeep.withOpacity(0.18),
                    blurRadius: 16,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: _SearchPoster(work: work),
                  ),
                  PositionedDirectional(
                    top: 7,
                    start: 7,
                    child: _Badge(text: cinemaProviderLabel(work.providerId)),
                  ),
                  if (rating != null)
                    PositionedDirectional(
                      bottom: 7,
                      end: 7,
                      child: _Badge(
                        text: rating.toStringAsFixed(1),
                        icon: Icons.star_rounded,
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
            style: const TextStyle(
              color: Golden.text,
              fontWeight: FontWeight.w800,
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            showCategory
                ? work.category.labelAr
                : (work.year?.toString() ?? work.category.labelAr),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFFB8A888), fontSize: 10.5),
          ),
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, this.icon});
  final String text;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.74),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Golden.goldDeep.withOpacity(0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, color: const Color(0xFFF6C453), size: 13),
              const SizedBox(width: 3),
            ],
            Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      );
}

class _SearchPoster extends StatefulWidget {
  const _SearchPoster({required this.work});
  final CinemaWork work;

  @override
  State<_SearchPoster> createState() => _SearchPosterState();
}

class _SearchPosterState extends State<_SearchPoster> {
  String? _resolvedUrl;
  bool _resolveStarted = false;
  bool _primaryFailed = false;

  void _resolveFallback() {
    if (_resolveStarted) return;
    _resolveStarted = true;
    CinemaPosterResolver.resolve(widget.work).then((url) {
      if (mounted && url != null && url.startsWith('http')) {
        setState(() => _resolvedUrl = url);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.work.posterUrl?.trim() ?? '';
    final value = _resolvedUrl ??
        (!_primaryFailed && primary.startsWith('http') ? primary : '');
    if (value.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _resolveFallback();
      });
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(15),
      child: value.startsWith('http')
          ? Image.network(
              value,
              cacheWidth: imageCacheWidthFor(
                context,
                MediaQuery.sizeOf(context).width /
                    (MediaQuery.sizeOf(context).width > 900 ? 5 : 3),
              ),
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) {
                if (_resolvedUrl == null && !_primaryFailed) {
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) {
                      setState(() => _primaryFailed = true);
                      _resolveFallback();
                    }
                  });
                }
                return const _SearchPosterFallback();
              },
            )
          : const _SearchPosterFallback(),
    );
  }
}

class _SearchPosterFallback extends StatelessWidget {
  const _SearchPosterFallback();
  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(gradient: Golden.panelGradient),
        alignment: Alignment.center,
        child: const Icon(
          Icons.movie_outlined,
          color: Golden.gold,
          size: 30,
        ),
      );
}

class _SearchMessage extends StatelessWidget {
  const _SearchMessage({
    required this.title,
    required this.message,
    this.action,
  });
  final String title;
  final String message;
  final VoidCallback? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const RadialGradient(
                    colors: <Color>[Color(0xFF4A3512), Color(0xFF171006)],
                  ),
                  border: Border.all(color: Golden.gold.withOpacity(0.7)),
                  boxShadow: <BoxShadow>[
                    BoxShadow(
                        color: Golden.gold.withOpacity(0.22), blurRadius: 22),
                  ],
                ),
                child: const Icon(
                  Icons.manage_search_rounded,
                  color: Color(0xFFFFD98A),
                  size: 40,
                ),
              ),
              const SizedBox(height: 16),
              Text(title, style: Golden.title(17)),
              const SizedBox(height: 7),
              Text(
                message,
                textAlign: TextAlign.center,
                style: Golden.subtitle(12),
              ),
              if (action != null) ...<Widget>[
                const SizedBox(height: 14),
                OutlinedButton(
                  onPressed: action,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Golden.gold,
                    side: BorderSide(color: Golden.goldDeep.withOpacity(0.7)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text('إعادة المحاولة'),
                ),
              ],
            ],
          ),
        ),
      );
}
