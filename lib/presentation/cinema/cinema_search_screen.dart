import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_catalog_connectors.dart';
import '../../services/cinema/cinema_models.dart';
import 'cinema_details_screen.dart';

class CinemaSearchScreen extends StatefulWidget {
  const CinemaSearchScreen({super.key, required this.initialCategory, this.isTv = false});
  final CinemaCategory initialCategory;
  final bool isTv;

  @override
  State<CinemaSearchScreen> createState() => _CinemaSearchScreenState();
}

class _CinemaSearchScreenState extends State<CinemaSearchScreen> {
  late CinemaCategory _category = widget.initialCategory;
  final TextEditingController _query = TextEditingController();
  final ScrollController _scroll = ScrollController();
  List<CinemaWork> _results = const <CinemaWork>[];
  bool _loading = false;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;
  int _page = 1;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _loading || _loadingMore || !_hasMore) return;
    if (_scroll.position.extentAfter < 500) unawaited(_loadMore());
  }

  Future<void> _search({bool reset = true}) async {
    final term = _query.text.trim();
    if (term.isEmpty) {
      setState(() {
        _results = const <CinemaWork>[];
        _error = null;
        _hasMore = false;
      });
      return;
    }
    if (reset) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
        _results = const <CinemaWork>[];
        _hasMore = false;
      });
    }
    try {
      final connectors = CinemaCatalogConnectors.forCategory(_category);
      final responses = await Future.wait(connectors.map(
        (connector) => connector.search(term, _category, page: _page),
      ));
      final seen = <String>{};
      final items = responses.expand((value) => value)
          .where((work) => seen.add(work.url)).toList();
      if (!mounted) return;
      setState(() {
        _results = items;
        _loading = false;
        _loadingMore = false;
        _hasMore = items.isNotEmpty && connectors.any((connector) => connector.id == 'akwam');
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
    if (_loading || _loadingMore || !_hasMore || _query.text.trim().isEmpty) return;
    setState(() => _loadingMore = true);
    final next = _page + 1;
    try {
      final connectors = CinemaCatalogConnectors.forCategory(_category);
      final responses = await Future.wait(connectors.map(
        (connector) => connector.search(_query.text.trim(), _category, page: next),
      ));
      final seen = _results.map((work) => work.url).toSet();
      final more = responses.expand((items) => items).where((work) => seen.add(work.url)).toList();
      if (!mounted) return;
      setState(() {
        _page = next;
        _results = <CinemaWork>[..._results, ...more];
        _hasMore = more.isNotEmpty && connectors.any((connector) => connector.id == 'akwam');
        _loadingMore = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
    }
  }

  Future<void> _selectCategory(CinemaCategory category) async {
    if (_category == category) return;
    setState(() => _category = category);
    if (_query.text.trim().isNotEmpty) await _search();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.backgroundDeep,
    appBar: AppBar(title: const Text('البحث في السينما')),
    body: Column(children: <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
        child: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _search(),
          style: const TextStyle(color: AppColors.textPrimary),
          decoration: InputDecoration(
            hintText: 'ابحث عن فيلم أو مسلسل أو أنمي أو كرتون',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: IconButton(
              onPressed: () {
                _query.clear();
                setState(() {
                  _results = const <CinemaWork>[];
                  _error = null;
                  _hasMore = false;
                });
              },
              icon: const Icon(Icons.close_rounded),
            ),
          ),
        ),
      ),
      SizedBox(
        height: 50,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
          children: <Widget>[
            for (final category in CinemaCategory.values) ...<Widget>[
              ChoiceChip(
                label: Text(category.labelAr),
                selected: _category == category,
                onSelected: (_) => _selectCategory(category),
              ),
              const SizedBox(width: 7),
            ],
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 2, 14, 8),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _loading ? null : _search,
            icon: const Icon(Icons.search_rounded),
            label: const Text('ابحث في المصادر المتصلة'),
          ),
        ),
      ),
      Expanded(
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: AppColors.accentPrimary))
            : _error != null && _results.isEmpty
                ? _SearchMessage(title: 'تعذر إكمال البحث', message: _error!, action: _search)
                : _results.isEmpty
                    ? _SearchMessage(
                        title: _query.text.trim().isEmpty ? 'ابحث عن عمل' : 'لا توجد نتائج',
                        message: _query.text.trim().isEmpty
                            ? 'تُرسل عبارة البحث إلى موصل المصدر وتُعرض النتائج التي يرجعها فعليًا.'
                            : 'لم يُرجع المصدر نتائج مطابقة لهذا العنوان والتصنيف.',
                      )
                    : GridView.builder(
                        controller: _scroll,
                        padding: const EdgeInsets.all(14),
                        itemCount: _results.length + (_loadingMore ? 1 : 0),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: widget.isTv ? 5 : 3,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 12,
                          childAspectRatio: 0.58,
                        ),
                        itemBuilder: (context, index) {
                          if (index >= _results.length) {
                            return const Center(child: CircularProgressIndicator());
                          }
                          final work = _results[index];
                          return _SearchWorkCard(
                            work: work,
                            onTap: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(
                              builder: (_) => CinemaDetailsScreen(work: work),
                            )),
                          );
                        },
                      ),
      ),
    ]),
  );
}

class _SearchWorkCard extends StatelessWidget {
  const _SearchWorkCard({required this.work, required this.onTap});
  final CinemaWork work;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(13),
    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: <Widget>[
      Expanded(
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: work.posterUrl != null && work.posterUrl!.startsWith('http')
              ? Image.network(work.posterUrl!, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const _SearchPosterFallback())
              : const _SearchPosterFallback(),
        ),
      ),
      const SizedBox(height: 6),
      Text(work.title, maxLines: 2, overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w800, fontSize: 11)),
      Text(work.providerId, style: const TextStyle(color: AppColors.textMuted, fontSize: 9)),
    ]),
  );
}

class _SearchPosterFallback extends StatelessWidget {
  const _SearchPosterFallback();
  @override
  Widget build(BuildContext context) => Container(
    color: AppColors.backgroundElevated,
    alignment: Alignment.center,
    child: const Icon(Icons.movie_outlined, color: AppColors.accentGold, size: 28),
  );
}

class _SearchMessage extends StatelessWidget {
  const _SearchMessage({required this.title, required this.message, this.action});
  final String title;
  final String message;
  final VoidCallback? action;
  @override
  Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(24),
    child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
      const Icon(Icons.manage_search_rounded, color: AppColors.accentGold, size: 45),
      const SizedBox(height: 10),
      Text(title, style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w800)),
      const SizedBox(height: 7),
      Text(message, textAlign: TextAlign.center,
        style: const TextStyle(color: AppColors.textMuted, fontSize: 11, height: 1.4)),
      if (action != null) ...<Widget>[
        const SizedBox(height: 12),
        OutlinedButton(onPressed: action, child: const Text('إعادة المحاولة')),
      ],
    ]),
  ));
}
