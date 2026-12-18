import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_library_service.dart';
import '../../services/cinema/cinema_models.dart';
import 'cinema_library_screens.dart';
import 'cinema_source_browser_screen.dart';
import 'cinema_search_screen.dart';

class CinemaScreen extends StatefulWidget {
  const CinemaScreen({super.key, required this.isTv});
  final bool isTv;

  @override
  State<CinemaScreen> createState() => _CinemaScreenState();
}

class _CinemaScreenState extends State<CinemaScreen> {
  CinemaCategory _category = CinemaCategory.movie;
  final TextEditingController _sourceQuery = TextEditingController();
  bool _loading = true;
  List<Map<String, dynamic>> _history = const [];
  bool _showNotices = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadLibrary());
  }

  Future<void> _loadLibrary() async {
    try {
      await CinemaLibraryService.initialize();
      final showNotices =
          CinemaLibraryService.setting(
            'showSourceNotices',
            defaultValue: true,
          ) ==
          true;
      if (!mounted) return;
      setState(() {
        _history = CinemaLibraryService.getHistory(limit: 8);
        _showNotices = showNotices;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('تعذر فتح مكتبة السينما: $error')));
    }
  }

  @override
  void dispose() {
    _sourceQuery.dispose();
    super.dispose();
  }

  Future<void> _openFavorites() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const CinemaFavoritesScreen()),
    );
    if (mounted) await _loadLibrary();
  }

  Future<void> _openDownloads() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const CinemaDownloadsScreen()),
    );
    if (mounted) await _loadLibrary();
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const CinemaSettingsScreen()),
    );
    if (mounted) await _loadLibrary();
  }

  Future<void> _openProvider(
    CinemaProvider provider, {
    String? searchQuery,
  }) async {
    if (provider.apiOnly) {
      if (!mounted) return;
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(provider.name),
          content: Text(
            provider.notice.isEmpty
                ? 'هذه الإضافة تعتمد واجهة API خاصة وليست موقعًا يمكن عرضه مباشرة. تحتاج موصلًا مستقلًا داخل أرام قبل تفعيلها.'
                : '${provider.notice}\n\nلن نحاول تجاوز تسجيل المصدر أو تقليد هوية تطبيق آخر.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('حسنًا'),
            ),
          ],
        ),
      );
      return;
    }
    final startUrl = searchQuery == null
        ? provider.startUrl(_category)
        : provider.searchUrl(searchQuery, _category);
    if (startUrl == null) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CinemaSourceBrowserScreen(
          provider: provider,
          category: _category,
          initialUrl: startUrl,
        ),
      ),
    );
    if (mounted) await _loadLibrary();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: AppColors.backgroundDeep,
        body: Center(
          child: CircularProgressIndicator(color: AppColors.accentPrimary),
        ),
      );
    }
    final query = _sourceQuery.text.trim().toLowerCase();
    final providers = cinemaProviders.where((provider) {
      if (!provider.categories.contains(_category)) return false;
      if (query.isEmpty) return true;
      return provider.name.toLowerCase().contains(query) ||
          provider.id.toLowerCase().contains(query) ||
          provider.notice.toLowerCase().contains(query);
    }).toList();
    final crossAxisCount = widget.isTv ? 3 : 2;

    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.isTv ? 30 : 16,
                  14,
                  widget.isTv ? 30 : 16,
                  10,
                ),
                child: Row(
                  children: [
                    Container(
                      width: widget.isTv ? 60 : 48,
                      height: widget.isTv ? 60 : 48,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(17),
                        gradient: const LinearGradient(
                          colors: [Color(0xFFE6CA8A), Color(0xFF87652C)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: const Icon(
                        Icons.movie_filter_rounded,
                        color: Color(0xFF11151C),
                        size: 29,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'سينما أرام',
                            style: TextStyle(
                              color: AppColors.textPrimary,
                              fontSize: widget.isTv ? 27 : 22,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'أفلام • مسلسلات • أنمي • كرتون',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    _RoundAction(
                      icon: Icons.search_rounded,
                      tooltip: 'البحث عن عمل',
                      onTap: () => Navigator.of(context).push<void>(
                        MaterialPageRoute<void>(
                          builder: (_) =>
                              CinemaSearchScreen(initialCategory: _category),
                        ),
                      ),
                      isTv: widget.isTv,
                    ),
                    const SizedBox(width: 5),
                    _RoundAction(
                      icon: Icons.favorite_border_rounded,
                      tooltip: 'المفضلة',
                      onTap: _openFavorites,
                      isTv: widget.isTv,
                    ),
                    const SizedBox(width: 5),
                    _RoundAction(
                      icon: Icons.download_for_offline_rounded,
                      tooltip: 'التحميلات',
                      onTap: _openDownloads,
                      isTv: widget.isTv,
                    ),
                    const SizedBox(width: 5),
                    _RoundAction(
                      icon: Icons.tune_rounded,
                      tooltip: 'تخصيص السينما',
                      onTap: _openSettings,
                      isTv: widget.isTv,
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: _HeroBanner(
                isTv: widget.isTv,
                onSearch: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        CinemaSearchScreen(initialCategory: _category),
                  ),
                ),
                onDownloads: _openDownloads,
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 54,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(
                    horizontal: widget.isTv ? 30 : 14,
                    vertical: 7,
                  ),
                  children: [
                    for (final category in CinemaCategory.values) ...[
                      ChoiceChip(
                        selected: _category == category,
                        label: Text(category.labelAr),
                        avatar: Icon(_categoryIcon(category), size: 17),
                        onSelected: (_) => setState(() => _category = category),
                      ),
                      const SizedBox(width: 7),
                    ],
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.isTv ? 30 : 16,
                  8,
                  widget.isTv ? 30 : 16,
                  12,
                ),
                child: TextField(
                  controller: _sourceQuery,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'ابحث عن مصدر ضمن ${_category.labelAr}',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _sourceQuery.text.isEmpty
                        ? null
                        : IconButton(
                            onPressed: () {
                              _sourceQuery.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  widget.isTv ? 30 : 16,
                  5,
                  widget.isTv ? 30 : 16,
                  10,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'مصادر ${_category.labelAr}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      '${providers.length} مصدر',
                      style: const TextStyle(
                        color: AppColors.accentGold,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (providers.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(
                    child: Text(
                      'لا توجد مصادر تطابق البحث.',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: widget.isTv ? 30 : 14,
                ),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    crossAxisSpacing: 10,
                    mainAxisSpacing: 10,
                    childAspectRatio: widget.isTv ? 2.25 : 1.28,
                  ),
                  delegate: SliverChildBuilderDelegate((context, index) {
                    final provider = providers[index];
                    return _ProviderCard(
                      provider: provider,
                      category: _category,
                      showNotice: _showNotices,
                      isTv: widget.isTv,
                      onTap: () => _openProvider(provider),
                    );
                  }, childCount: providers.length),
                ),
              ),
            if (_history.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    widget.isTv ? 30 : 16,
                    25,
                    widget.isTv ? 30 : 16,
                    12,
                  ),
                  child: const Text(
                    'تابع المشاهدة',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(
                  height: widget.isTv ? 130 : 112,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(
                      horizontal: widget.isTv ? 30 : 14,
                    ),
                    itemCount: _history.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 9),
                    itemBuilder: (context, index) {
                      final item = _history[index];
                      final provider = cinemaProviderById(
                        item['providerId']?.toString(),
                      );
                      if (provider == null || provider.apiOnly)
                        return const SizedBox.shrink();
                      return SizedBox(
                        width: widget.isTv ? 260 : 220,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(15),
                          onTap: () => Navigator.of(context)
                              .push<void>(
                                MaterialPageRoute<void>(
                                  builder: (_) => CinemaSourceBrowserScreen(
                                    provider: provider,
                                    category:
                                        CinemaCategoryLabel.parse(
                                          item['category'],
                                        ) ??
                                        _category,
                                    initialUrl:
                                        (item['url'] ?? provider.homeUrl!)
                                            .toString(),
                                  ),
                                ),
                              )
                              .then((_) => _loadLibrary()),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: AppColors.backgroundPanel,
                              borderRadius: BorderRadius.circular(15),
                              border: Border.all(
                                color: AppColors.goldHairline.withOpacity(0.22),
                              ),
                            ),
                            child: Row(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(9),
                                  child:
                                      (item['posterUrl']
                                              ?.toString()
                                              .isNotEmpty ??
                                          false)
                                      ? Image.network(
                                          item['posterUrl'].toString(),
                                          width: 52,
                                          height: 76,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, __, ___) =>
                                              _PosterPlaceholder(
                                                category: _category,
                                                width: 52,
                                                height: 76,
                                              ),
                                        )
                                      : _PosterPlaceholder(
                                          category: _category,
                                          width: 52,
                                          height: 76,
                                        ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Text(
                                        (item['title'] ?? provider.name)
                                            .toString(),
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppColors.textPrimary,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Text(
                                        provider.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppColors.textMuted,
                                          fontSize: 11,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      const Text(
                                        'فتح المصدر',
                                        style: TextStyle(
                                          color: AppColors.accentGold,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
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
            const SliverToBoxAdapter(child: SizedBox(height: 34)),
          ],
        ),
      ),
    );
  }

  IconData _categoryIcon(CinemaCategory category) => switch (category) {
    CinemaCategory.movie => Icons.local_movies_rounded,
    CinemaCategory.series => Icons.video_library_rounded,
    CinemaCategory.anime => Icons.auto_awesome_rounded,
    CinemaCategory.cartoon => Icons.child_care_rounded,
    CinemaCategory.asianDrama => Icons.theaters_rounded,
  };
}

class _HeroBanner extends StatelessWidget {
  const _HeroBanner({
    required this.isTv,
    required this.onSearch,
    required this.onDownloads,
  });
  final bool isTv;
  final VoidCallback onSearch;
  final VoidCallback onDownloads;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(isTv ? 30 : 14, 5, isTv ? 30 : 14, 12),
      child: Container(
        height: isTv ? 185 : 155,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(23),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF26323B), Color(0xFF141E2C), Color(0xFF10141E)],
          ),
          border: Border.all(color: AppColors.accentGold.withOpacity(0.34)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.20),
              blurRadius: 22,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Stack(
          children: [
            const PositionedDirectional(
              end: 15,
              top: 0,
              bottom: 0,
              child: Icon(
                Icons.movie_creation_outlined,
                size: 125,
                color: Color(0x16F0D397),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(17),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text(
                    'مكتبتك السينمائية',
                    style: TextStyle(
                      color: AppColors.accentGold,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    'اكتشف عملك القادم',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: isTv ? 25 : 21,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    'المحتوى يُجلب من المصادر عند الطلب، ولا يُضمّن داخل حجم التطبيق.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 10,
                    ),
                  ),
                  const SizedBox(height: 11),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: onSearch,
                        icon: const Icon(Icons.search_rounded, size: 17),
                        label: const Text('ابحث عن عمل'),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: onDownloads,
                        icon: const Icon(Icons.download_rounded, size: 17),
                        label: const Text('مكتبتي'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 36),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.provider,
    required this.category,
    required this.showNotice,
    required this.isTv,
    required this.onTap,
  });
  final CinemaProvider provider;
  final CinemaCategory category;
  final bool showNotice;
  final bool isTv;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final icon = switch (category) {
      CinemaCategory.movie => Icons.movie_outlined,
      CinemaCategory.series => Icons.video_library_outlined,
      CinemaCategory.anime => Icons.auto_awesome_outlined,
      CinemaCategory.cartoon => Icons.child_care_outlined,
      CinemaCategory.asianDrama => Icons.theaters_outlined,
    };
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: provider.apiOnly ? onTap : onTap,
        borderRadius: BorderRadius.circular(18),
        child: Ink(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: AppColors.backgroundPanel,
            border: Border.all(
              color: provider.apiOnly
                  ? AppColors.warning.withOpacity(0.38)
                  : AppColors.goldHairline.withOpacity(0.23),
            ),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFF172433), Color(0xFF0D1420)],
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: isTv ? 42 : 34,
                      height: isTv ? 42 : 34,
                      decoration: BoxDecoration(
                        color: AppColors.accentGold.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        icon,
                        color: AppColors.accentGold,
                        size: isTv ? 23 : 19,
                      ),
                    ),
                    const Spacer(),
                    Icon(
                      provider.apiOnly
                          ? Icons.build_circle_outlined
                          : Icons.arrow_outward_rounded,
                      size: 17,
                      color: provider.apiOnly
                          ? AppColors.warning
                          : AppColors.textMuted,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  provider.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: isTv ? 17 : 14,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  provider.apiOnly
                      ? 'موصل خاص مطلوب'
                      : provider.notice.isNotEmpty && showNotice
                      ? provider.notice
                      : _domain(provider.homeUrl),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: provider.apiOnly
                        ? AppColors.warning
                        : AppColors.textMuted,
                    fontSize: 10,
                    height: 1.3,
                  ),
                ),
                const Spacer(),
                Row(
                  children: [
                    Icon(
                      provider.apiOnly
                          ? Icons.info_outline_rounded
                          : Icons.language_rounded,
                      size: 13,
                      color: provider.apiOnly
                          ? AppColors.warning
                          : AppColors.accentPrimary,
                    ),
                    const SizedBox(width: 5),
                    Expanded(
                      child: Text(
                        provider.apiOnly ? 'بحاجة إلى تكامل' : 'فتح المصدر',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: provider.apiOnly
                              ? AppColors.warning
                              : AppColors.accentGold,
                          fontWeight: FontWeight.w700,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _domain(String? url) {
    if (url == null) return 'مصدر يحتاج موصلًا خاصًا';
    return Uri.tryParse(url)?.host ?? url;
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    required this.isTv,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool isTv;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onTap,
    icon: Icon(icon, size: isTv ? 25 : 21),
    style: IconButton.styleFrom(
      minimumSize: Size(isTv ? 48 : 38, isTv ? 48 : 38),
      padding: EdgeInsets.all(isTv ? 11 : 7),
    ),
  );
}

class _PosterPlaceholder extends StatelessWidget {
  const _PosterPlaceholder({
    required this.category,
    required this.width,
    required this.height,
  });
  final CinemaCategory category;
  final double width;
  final double height;
  @override
  Widget build(BuildContext context) => Container(
    width: width,
    height: height,
    color: AppColors.backgroundElevated,
    alignment: Alignment.center,
    child: Icon(switch (category) {
      CinemaCategory.movie => Icons.movie_outlined,
      CinemaCategory.series => Icons.video_library_outlined,
      CinemaCategory.anime => Icons.auto_awesome_outlined,
      CinemaCategory.cartoon => Icons.child_care_outlined,
      CinemaCategory.asianDrama => Icons.theaters_outlined,
    }, color: AppColors.accentGold),
  );
}
