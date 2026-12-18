import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_catalog_connectors.dart';
import '../../services/cinema/cinema_library_service.dart';
import '../../services/cinema/cinema_models.dart';
import 'cinema_details_screen.dart';
import 'cinema_library_screens.dart';
import 'cinema_search_screen.dart';

class CinemaScreen extends StatelessWidget {
  const CinemaScreen({super.key, required this.isTv});
  final bool isTv;

  @override
  Widget build(BuildContext context) => CinemaCatalogScreen(isTv: isTv);
}

class CinemaCatalogScreen extends StatefulWidget {
  const CinemaCatalogScreen({super.key, required this.isTv});
  final bool isTv;

  @override
  State<CinemaCatalogScreen> createState() => _CinemaCatalogScreenState();
}

class _CinemaCatalogScreenState extends State<CinemaCatalogScreen> {
  final ScrollController _scroll = ScrollController();
  CinemaCategory _category = CinemaCategory.movie;
  List<CinemaWork> _works = const <CinemaWork>[];
  List<CinemaWork> _history = const <CinemaWork>[];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = true;
  String? _error;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    unawaited(_load(reset: true));
  }

  @override
  void dispose() {
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _loading || _loadingMore || !_hasMore) return;
    if (_scroll.position.extentAfter < 600) unawaited(_loadMore());
  }

  Future<void> _load({bool reset = false}) async {
    if (_loadingMore) return;
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
        _hasMore = true;
        _works = const <CinemaWork>[];
      });
    }
    try {
      await CinemaLibraryService.initialize();
      final connectors = CinemaCatalogConnectors.forCategory(_category);
      final responses = await Future.wait(
        connectors.map((connector) => connector.browse(_category, page: _page)),
      );
      final items = responses.expand((value) => value).toList();
      final seen = <String>{};
      final unique = items.where((work) => seen.add(work.url)).toList();
      final rawHistory = CinemaLibraryService.getHistory(limit: 10);
      final history = rawHistory
          .map(CinemaWork.tryFromMap)
          .whereType<CinemaWork>()
          .toList();
      if (!mounted) return;
      setState(() {
        _works = unique;
        _history = history;
        _loading = false;
        _loadingMore = false;
        _hasMore = unique.isNotEmpty && connectors.isNotEmpty;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loading || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    final nextPage = _page + 1;
    try {
      final connectors = CinemaCatalogConnectors.forCategory(_category);
      final responses = await Future.wait(
        connectors.map(
          (connector) => connector.browse(_category, page: nextPage),
        ),
      );
      final seen = _works.map((work) => work.url).toSet();
      final additions = responses
          .expand((items) => items)
          .where((work) => seen.add(work.url))
          .toList();
      if (!mounted) return;
      setState(() {
        _page = nextPage;
        _works = <CinemaWork>[..._works, ...additions];
        _hasMore = additions.isNotEmpty && connectors.isNotEmpty;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _error = error.toString();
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
        _history = CinemaLibraryService.getHistory(limit: 10)
            .map(CinemaWork.tryFromMap)
            .whereType<CinemaWork>()
            .toList();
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

  @override
  Widget build(BuildContext context) {
    final horizontal = widget.isTv ? 30.0 : 16.0;
    final columns = widget.isTv ? 6 : 3;
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          controller: _scroll,
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 14, horizontal, 12),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: widget.isTv ? 58 : 48,
                      height: widget.isTv ? 58 : 48,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        gradient: const LinearGradient(
                          colors: <Color>[Color(0xFFE6CA8A), Color(0xFF87652C)],
                        ),
                      ),
                      child: const Icon(
                        Icons.movie_filter_rounded,
                        color: Color(0xFF11151C),
                        size: 28,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'سينما أرام',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: widget.isTv ? 27 : 22,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 3),
                          const Text(
                            'مكتبة الأفلام والمسلسلات والأنمي والكرتون',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _ActionIcon(
                      icon: Icons.search_rounded,
                      label: 'بحث',
                      onTap: () {
                        Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => CinemaSearchScreen(
                              initialCategory: _category,
                              isTv: widget.isTv,
                            ),
                          ),
                        );
                      },
                    ),
                    _ActionIcon(
                      icon: Icons.favorite_border_rounded,
                      label: 'المفضلة',
                      onTap: _openFavorites,
                    ),
                    _ActionIcon(
                      icon: Icons.download_for_offline_outlined,
                      label: 'التنزيلات',
                      onTap: _openDownloads,
                    ),
                    _ActionIcon(
                      icon: Icons.tune_rounded,
                      label: 'الإعدادات',
                      onTap: _openSettings,
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: horizontal),
                child: Container(
                  padding: EdgeInsets.all(widget.isTv ? 22 : 17),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    gradient: const LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: <Color>[Color(0xFF25221B), Color(0xFF11151D)],
                    ),
                    border: Border.all(
                      color: AppColors.goldHairline.withOpacity(0.35),
                    ),
                  ),
                  child: Row(
                    children: <Widget>[
                      const Icon(
                        Icons.local_movies_rounded,
                        color: AppColors.accentGold,
                        size: 34,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: const <Widget>[
                            Text(
                              'اكتشف عملك القادم',
                              style: TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: 17,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'تصفح مكتبة متصلة بالمصادر، وافتح التفاصيل وشغّل المتاح داخل أرام.',
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 11,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 58,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.fromLTRB(horizontal, 10, horizontal, 6),
                  children: <Widget>[
                    for (final category in CinemaCategory.values) ...<Widget>[
                      ChoiceChip(
                        selected: _category == category,
                        label: Text(category.labelAr),
                        onSelected: (_) => _selectCategory(category),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
            ),
            if (_history.isNotEmpty) ...<Widget>[
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(horizontal, 12, horizontal, 9),
                  child: const Text(
                    'تابع المشاهدة',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: 108,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: horizontal),
                    itemCount: _history.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 9),
                    itemBuilder: (context, index) {
                      final item = _history[index];
                      return SizedBox(
                        width: widget.isTv ? 270 : 210,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(13),
                          onTap: () => _openWork(item),
                          child: Container(
                            padding: const EdgeInsets.all(9),
                            decoration: BoxDecoration(
                              color: AppColors.backgroundPanel,
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: AppColors.goldHairline.withOpacity(0.2),
                              ),
                            ),
                            child: Row(
                              children: <Widget>[
                                _Poster(
                                  url: item.posterUrl,
                                  width: 54,
                                  height: 82,
                                ),
                                const SizedBox(width: 9),
                                Expanded(
                                  child: Text(
                                    item.title,
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppColors.textPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(horizontal, 17, horizontal, 10),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        _category.labelAr,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    Text(
                      _works.length.toString() + ' عمل',
                      style: const TextStyle(
                        color: AppColors.accentGold,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_loading)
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
                  onAction: () => _load(reset: true),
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
                  onAction: () => _load(reset: true),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 20),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: widget.isTv ? 16 : 10,
                    mainAxisSpacing: widget.isTv ? 18 : 12,
                    childAspectRatio: widget.isTv ? 0.58 : 0.57,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final work = _works[index];
                    return _WorkCard(
                      work: work,
                      isTv: widget.isTv,
                      onTap: () => _openWork(work),
                    );
                  }, childCount: _works.length),
                ),
              ),
            if (_loadingMore)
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
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.only(bottom: 24),
                  child: Center(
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
    );
  }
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
      _items = CinemaLibraryService.getBookmarks()
          .map(CinemaWork.tryFromMap)
          .whereType<CinemaWork>()
          .toList();
      _ready = true;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.backgroundDeep,
    appBar: AppBar(title: const Text('مفضلة السينما')),
    body: !_ready
        ? const Center(
            child: CircularProgressIndicator(color: AppColors.accentPrimary),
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
                leading: _Poster(url: work.posterUrl, width: 48, height: 67),
                title: Text(
                  work.title,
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
    required this.work,
    required this.isTv,
    required this.onTap,
  });
  final CinemaWork work;
  final bool isTv;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(15),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: Stack(
            children: <Widget>[
              Positioned.fill(child: _Poster(url: work.posterUrl, radius: 13)),
              PositionedDirectional(
                top: 7,
                start: 7,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.72),
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    work.providerId == 'dima-toon' ? 'Dima Toon' : 'Akwam',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 7),
        Text(
          work.title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: isTv ? 15 : 12,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          <String>[
                if (work.year != null) work.year.toString(),
                if (work.rating != null) '★ ' + work.rating!.toStringAsFixed(1),
              ].join(' · ').isEmpty
              ? work.category.labelAr
              : <String>[
                  if (work.year != null) work.year.toString(),
                  if (work.rating != null)
                    '★ ' + work.rating!.toStringAsFixed(1),
                ].join(' · '),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
        ),
      ],
    ),
  );
}

class _Poster extends StatelessWidget {
  const _Poster({this.url, this.width, this.height, this.radius = 12});
  final String? url;
  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final value = url?.trim() ?? '';
    final child = value.startsWith('http')
        ? Image.network(
            value,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const _PosterFallback(),
          )
        : const _PosterFallback();
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(width: width, height: height, child: child),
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
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onTap,
    icon: Icon(icon, color: AppColors.textPrimary, size: 21),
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
