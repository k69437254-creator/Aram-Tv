import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_catalog_connectors.dart';
import '../../services/cinema/cinema_models.dart';
import '../../services/cinema/cinema_library_service.dart';
import 'cinema_player_screen.dart';

class CinemaDetailsScreen extends StatefulWidget {
  const CinemaDetailsScreen({super.key, required this.work});
  final CinemaWork work;

  @override
  State<CinemaDetailsScreen> createState() => _CinemaDetailsScreenState();
}

class _CinemaDetailsScreenState extends State<CinemaDetailsScreen> {
  CinemaDetails? _details;
  Object? _error;
  bool _loading = true;
  bool _favorite = false;
  bool _resolving = false;
  CinemaCatalogConnector? _connector;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      await CinemaLibraryService.initialize();
      final connector = CinemaCatalogConnectors.forWork(widget.work);
      if (connector == null) throw StateError('موصل هذا المصدر غير متوفر.');
      final details = await connector.details(widget.work);
      if (!mounted) return;
      setState(() {
        _connector = connector;
        _details = details;
        _favorite = CinemaLibraryService.isBookmarked(widget.work.url);
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  Future<void> _toggleFavorite() async {
    final details = _details;
    if (details == null) return;
    if (_favorite) {
      await CinemaLibraryService.removeBookmark(details.work.url);
    } else {
      await CinemaLibraryService.saveBookmark(details.work.toMap());
    }
    if (mounted) setState(() => _favorite = !_favorite);
  }

  Future<void> _play(CinemaEpisode? episode) async {
    final connector = _connector;
    final details = _details;
    if (connector == null || details == null || _resolving) return;
    final pageUrl = episode?.url ?? details.work.url;
    final title = episode == null ? details.title : episode.title;
    setState(() => _resolving = true);
    try {
      final sources = await connector.resolve(pageUrl).timeout(
        const Duration(seconds: 35),
        onTimeout: () => throw TimeoutException('انتهت مهلة استخراج روابط التشغيل بعد 35 ثانية.'),
      );
      if (!mounted) return;
      if (sources.isEmpty) {
        setState(() => _resolving = false);
        _message('لم يعثر المحرك على رابط تشغيل. تحقق من حالة المصدر أو جرّب لاحقًا.');
        return;
      }
      final selected = sources.length == 1 ? sources.first : await _chooseSource(sources);
      if (!mounted) return;
      setState(() => _resolving = false);
      if (selected == null) return;
      if (!selected.verified) {
        _message('سيُجرّب رابط غير مؤكد؛ لم يسمح الخادم بالتحقق المسبق. ' +
            (selected.verificationNote ?? ''));
      }
      await CinemaLibraryService.addHistory(<String, dynamic>{
        ...details.work.toMap(),
        'title': details.title,
        'url': details.work.url,
        'lastEpisodeUrl': pageUrl,
        'episodeTitle': episode?.title ?? '',
      });
      if (!mounted) return;
      await Navigator.of(context).push<void>(MaterialPageRoute<void>(
        builder: (_) => CinemaPlayerScreen(
          title: title,
          streamUrl: selected.url,
          headers: selected.headers,
          fallbackUrls: selected.fallbackUrls,
          fallbackSources: sources
              .where((source) => !identical(source, selected))
              .toList(growable: false),
          resumeKey: pageUrl,
        ),
      ));
    } catch (error) {
      if (!mounted) return;
      setState(() => _resolving = false);
      _message('تعذر استخراج رابط تشغيل: ' + error.toString());
    }
  }

  Future<CinemaStreamSource?> _chooseSource(List<CinemaStreamSource> sources) {
    return showModalBottomSheet<CinemaStreamSource>(
      context: context,
      backgroundColor: AppColors.backgroundPanel,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text('اختر مصدر التشغيل', style: TextStyle(
                color: AppColors.textPrimary, fontSize: 17, fontWeight: FontWeight.w800,
              )),
              const SizedBox(height: 8),
              for (final source in sources)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.play_circle_outline_rounded, color: AppColors.accentGold),
                  title: Text(source.name, style: const TextStyle(color: AppColors.textPrimary)),
                  subtitle: Text(<String>[
                    source.formatLabel,
                    if (source.quality != null) source.quality.toString() + 'p',
                  ].join(' · '), style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                  trailing: const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
                  onTap: () => Navigator.of(context).pop(source),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _message(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: AppBar(
        title: Text(details?.title ?? widget.work.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          IconButton(
            tooltip: _favorite ? 'إزالة من المفضلة' : 'إضافة للمفضلة',
            onPressed: details == null ? null : _toggleFavorite,
            icon: Icon(_favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
              color: _favorite ? AppColors.accentGold : null),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.accentPrimary))
          : _error != null
              ? _ErrorState(message: _error.toString(), onRetry: _load)
              : details == null
                  ? const Center(child: Text('لا توجد تفاصيل متاحة.'))
                  : _buildDetails(details),
    );
  }

  Widget _buildDetails(CinemaDetails details) {
    final episodes = details.seasons.expand((season) => season.episodes).toList();
    final canPlayPage = !details.hasEpisodes;
    final poster = details.backgroundUrl ?? details.work.posterUrl;
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: <Widget>[
        SizedBox(
          height: 260,
          child: Stack(fit: StackFit.expand, children: <Widget>[
            if (poster != null && poster.startsWith('http'))
              Image.network(poster, fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => const _BackdropFallback())
            else
              const _BackdropFallback(),
            DecoratedBox(decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[Colors.black.withOpacity(0.05), AppColors.backgroundDeep],
              ),
            )),
            PositionedDirectional(
              start: 18, end: 18, bottom: 18,
              child: Text(details.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.w900,
                  shadows: <Shadow>[Shadow(color: Colors.black, blurRadius: 10)])),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Wrap(spacing: 8, runSpacing: 7, children: <Widget>[
            _MetaChip(text: details.work.category.labelAr),
            if (details.year != null) _MetaChip(text: details.year.toString()),
            if (details.rating != null) _MetaChip(text: '★ ' + details.rating!.toStringAsFixed(1)),
            _MetaChip(text: details.work.providerId == 'akwam' ? 'Akwam' : 'Dima Toon'),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(details.description.isEmpty ? 'لا يتوفر وصف من المصدر.' : details.description,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13, height: 1.6)),
        ),
        if (details.genres.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Wrap(spacing: 7, runSpacing: 7, children: details.genres.map((genre) => _MetaChip(text: genre)).toList()),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: SizedBox(
            height: 48,
            child: FilledButton.icon(
              onPressed: _resolving ? null : () => _play(canPlayPage ? null : episodes.isEmpty ? null : episodes.first),
              icon: _resolving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.play_arrow_rounded),
              label: Text(_resolving ? 'جاري استخراج البث والتحقق منه' : 'مشاهدة الآن'),
            ),
          ),
        ),
        if (details.hasEpisodes) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: Text('المواسم والحلقات', style: const TextStyle(
              color: AppColors.textPrimary, fontSize: 18, fontWeight: FontWeight.w900,
            )),
          ),
          for (final season in details.seasons) ...<Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Text(season.title, style: const TextStyle(
                color: AppColors.accentGold, fontSize: 14, fontWeight: FontWeight.w800,
              )),
            ),
            for (final episode in season.episodes)
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: AppColors.backgroundElevated,
                  child: Icon(Icons.play_arrow_rounded, color: AppColors.accentGold),
                ),
                title: Text(episode.title, style: const TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w700)),
                subtitle: Text('الحلقة ' + (episode.number?.toString() ?? '—'),
                  style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                trailing: const Icon(Icons.play_circle_outline_rounded, color: AppColors.accentPrimary),
                onTap: _resolving ? null : () => _play(episode),
              ),
          ],
        ],
      ],
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: AppColors.backgroundPanel,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.goldHairline.withOpacity(0.25)),
    ),
    child: Text(text, style: const TextStyle(color: AppColors.textMuted, fontSize: 10, fontWeight: FontWeight.w700)),
  );
}

class _BackdropFallback extends StatelessWidget {
  const _BackdropFallback();
  @override
  Widget build(BuildContext context) => Container(
    color: AppColors.backgroundElevated,
    alignment: Alignment.center,
    child: const Icon(Icons.movie_outlined, size: 70, color: AppColors.accentGold),
  );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Center(child: Padding(
    padding: const EdgeInsets.all(24),
    child: Column(mainAxisSize: MainAxisSize.min, children: <Widget>[
      const Icon(Icons.cloud_off_rounded, color: AppColors.warning, size: 44),
      const SizedBox(height: 12),
      const Text('تعذر تحميل تفاصيل العمل', style: TextStyle(color: AppColors.textPrimary, fontWeight: FontWeight.w800)),
      const SizedBox(height: 7),
      Text(message, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
      const SizedBox(height: 13),
      OutlinedButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
    ]),
  ));
}
