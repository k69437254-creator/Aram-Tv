import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_catalog_connectors.dart';
import '../../services/cinema/cloudstream_cinema_bridge.dart';
import '../../services/cinema/cinema_playback_resolver.dart';
import '../../services/cinema/cinema_models.dart';
import '../../services/cinema/cinema_library_service.dart';
import '../widgets/web_stream_resolver_screen.dart';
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
  bool _downloading = false;
  int _downloadBytesReceived = 0;
  int? _downloadBytesTotal;
  CinemaCatalogConnector? _connector;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  int _loadGeneration = 0;

  Future<void> _load() async {
    final generation = ++_loadGeneration;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      await CinemaLibraryService.initialize().timeout(
        const Duration(seconds: 5),
        onTimeout: () => throw TimeoutException(
          'انتهت مهلة تهيئة مكتبة السينما. أعد المحاولة.',
        ),
      );
      final connector = CinemaCatalogConnectors.forWork(widget.work);
      CinemaDetails? details;
      try {
        details = await CloudStreamCinemaBridge.loadDetails(work: widget.work)
            .timeout(const Duration(seconds: 45), onTimeout: () => null);
      } catch (cloudStreamError) {
        debugPrint(
          'CloudStream metadata failed; using bounded source fallback: $cloudStreamError',
        );
      }
      if (details != null &&
          !details.hasEpisodes &&
          details.cloudStreamData == null &&
          widget.work.category != CinemaCategory.movie) {
        debugPrint(
          'CloudStream returned no episode payloads; trying the existing source connector.',
        );
        details = null;
      }
      if (details == null) {
        if (connector == null)
          throw StateError(
            'لا تتوفر إضافة CloudStream أو موصل تفاصيل لهذا المصدر.',
          );
        details = await connector
            .details(widget.work)
            .timeout(
              const Duration(seconds: 16),
              onTimeout: () => throw TimeoutException(
                'لم يُكمل المصدر تحميل تفاصيل العمل والحلقات خلال 16 ثانية. '
                'أوقفنا الانتظار حتى لا تبقى الواجهة معلّقة.',
              ),
            );
      }
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _connector = connector;
        _details = details;
        _favorite = CinemaLibraryService.isBookmarked(widget.work.url);
        _error = null;
      });
    } catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _error = error;
      });
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _loading = false;
        });
      }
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

  /// CloudStream's Episode.data is provider-defined. When it is an HTTP URL,
  /// it often is the actual episode page, while episode.url may still be the
  /// parent series URL used to select the provider API. Use the payload URL
  /// only for Aram's HTML connector fallback; keep the provider page for
  /// CloudStream's loadLinks contract.
  String _fallbackSourcePageUrl({
    required String pageUrl,
    String? cloudStreamData,
  }) {
    final payload = cloudStreamData?.trim() ?? '';
    final uri = Uri.tryParse(payload);
    if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty) {
      return payload;
    }
    return pageUrl;
  }

  /// Runs the source page in the concealed in-app WebView resolver.
  /// The provider page is covered by Aram's own opaque loading layer; only a
  /// validated media URL is returned to the native Cinema player.
  Future<WebResolvedMedia?> _resolveInsideAram(
    String pageUrl,
    String title, {
    BuildContext? navigatorContext,
    Map<String, String> initialHeaders = const <String, String>{},
  }) {
    final uri = Uri.tryParse(pageUrl);
    if (uri == null ||
        !uri.hasAuthority ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      return Future<WebResolvedMedia?>.value(null);
    }
    return Navigator.of(navigatorContext ?? context).push<WebResolvedMedia>(
      MaterialPageRoute<WebResolvedMedia>(
        builder: (_) => WebStreamResolverScreen(
          title: title,
          initialUrl: pageUrl,
          initialHeaders: initialHeaders,
        ),
      ),
    );
  }

  CinemaStreamFormat _webResolvedFormat(WebResolvedMedia media) {
    final name = media.name.toLowerCase();
    final path = Uri.tryParse(media.url)?.path.toLowerCase() ?? '';
    if (name.contains('hls') ||
        path.endsWith('.m3u8') ||
        path.endsWith('.m3u')) {
      return CinemaStreamFormat.hls;
    }
    if (name.contains('dash') || path.endsWith('.mpd')) {
      return CinemaStreamFormat.dash;
    }
    return CinemaStreamFormat.progressive;
  }

  Future<void> _play(CinemaEpisode? episode) async {
    final connector = _connector;
    final details = _details;
    if (details == null || _resolving || _downloading) return;

    final pageUrl = episode?.url ?? details.work.url;
    final connectorPageUrl = _fallbackSourcePageUrl(
      pageUrl: pageUrl,
      cloudStreamData:
          episode?.cloudStreamData ??
          (details.work.category == CinemaCategory.movie
              ? null
              : details.cloudStreamData),
    );
    final title = episode == null ? details.title : episode.title;
    setState(() => _resolving = true);

    try {
      final sources = await CinemaPlaybackResolver.resolve(
        providerId: details.work.providerId,
        cloudStream: () async {
          final resolved = await CloudStreamCinemaBridge.resolve(
            providerId: details.work.providerId,
            title: details.title,
            pageUrl: pageUrl,
            episodeTitle: episode?.title,
            seasonNumber: episode?.season,
            episodeNumber: episode?.number,
            episodeData: episode?.cloudStreamData ?? details.cloudStreamData,
          ).timeout(
            const Duration(seconds: 98),
            onTimeout: () => throw TimeoutException(
              'انتهت مهلة إضافة CloudStream بعد 98 ثانية.',
            ),
          );
          debugPrint(
            'Cinema CloudStream result: provider=${details.work.providerId}, streams=${resolved.length}',
          );
          return resolved;
        },
        sourceConnector: connector == null
            ? null
            : () => connector!.resolve(connectorPageUrl).timeout(
                  const Duration(seconds: 35),
                  onTimeout: () => throw TimeoutException(
                    'انتهت مهلة موصل المصدر الاحتياطي بعد 35 ثانية.',
                  ),
                ),
        concealedWebView: () async {
          final media = await _resolveInsideAram(connectorPageUrl, title);
          if (media == null) return const <CinemaStreamSource>[];
          return <CinemaStreamSource>[
            CinemaStreamSource(
              name: media.name,
              url: media.url,
              format: _webResolvedFormat(media),
              headers: media.headers,
              verified: false,
              verificationNote:
                  'تم التحقق من استجابة الوسائط داخل المستخرج المخفي؛ سيعيد المشغّل تهيئتها قبل بدء العرض.',
            ),
          ];
        },
      );

      debugPrint(
        'Cinema resolver final result: provider=${details.work.providerId}, '
        'streams=${sources.length}, connectorUsesEpisodeUrl=${connectorPageUrl != pageUrl}',
      );
      if (!mounted) return;
      if (sources.isEmpty) {
        _message(
          'لم يعثر محرك الإضافة أو موصل المصدر أو محلّل صفحات التشغيل الداخلي على وسيط صالح لهذه الحلقة. قد لا يكون بثها متاحًا من المصدر حاليًا.',
        );
        return;
      }

      await CinemaLibraryService.addHistory(<String, dynamic>{
        ...details.work.toMap(),
        'title': details.title,
        'url': details.work.url,
        'lastEpisodeUrl': connectorPageUrl,
        'episodeTitle': episode?.title ?? '',
      });
      if (!mounted) return;

      // All resolvers now share CinemaStreamSource before native playback.
      final selected = sources.first;
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => CinemaPlayerScreen(
            title: title,
            streamUrl: selected.url,
            streamFormat: selected.format,
            streamQuality: selected.quality,
            headers: selected.headers,
            fallbackUrls: selected.fallbackUrls,
            fallbackSources: sources
                .where((source) => !identical(source, selected))
                .toList(growable: false),
            resumeKey: connectorPageUrl,
            onPlaybackFailure:
                (playerContext, requestHeaders, attemptedUrls) async {
              // Playback failure reopens every independent extraction path,
              // in the same order as initial resolution: the Dart source
              // connector first, then the concealed WebView. Previously only
              // the WebView was retried, so a single unplayable CloudStream
              // link (e.g. HEVC the decoder rejects) stranded playback even
              // when the connector could supply a compatible mirror.
              final recovered = <CinemaStreamSource>[];
              final fallbackConnector = _connector;
              if (fallbackConnector != null) {
                try {
                  final connectorSources =
                      await fallbackConnector.resolve(connectorPageUrl).timeout(
                            const Duration(seconds: 35),
                            onTimeout: () => throw TimeoutException(
                              'انتهت مهلة موصل المصدر الاحتياطي بعد 35 ثانية.',
                            ),
                          );
                  recovered.addAll(
                    connectorSources.where(
                      (source) => !attemptedUrls.contains(source.url),
                    ),
                  );
                } catch (error) {
                  debugPrint(
                    'Cinema playback-failure connector retry failed: $error',
                  );
                }
              }
              if (recovered.isNotEmpty) return recovered;
              if (!playerContext.mounted) return recovered;
              final media = await _resolveInsideAram(
                connectorPageUrl,
                title,
                navigatorContext: playerContext,
                initialHeaders: requestHeaders,
              );
              if (media == null || attemptedUrls.contains(media.url)) {
                return recovered;
              }
              recovered.add(
                CinemaStreamSource(
                  name: media.name,
                  url: media.url,
                  format: _webResolvedFormat(media),
                  headers: media.headers,
                  verified: false,
                  verificationNote:
                      'استخرج المستضيف الداخلي رابطًا مرشحًا بعد فشل تهيئة روابط الإضافات.',
                ),
              );
              return recovered;
            },
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      debugPrint('Cinema playback resolution failed: $error');
      if (error is CinemaResolutionException) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('تعذّر استخراج رابط التشغيل'),
            content: SingleChildScrollView(child: Text(error.toString())),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('إغلاق'),
              ),
            ],
          ),
        );
      } else {
        _message('تعذّر تجهيز رابط التشغيل: $error');
      }
    } finally {
      if (mounted && _resolving) setState(() => _resolving = false);
    }
  }

  Future<void> _chooseEpisodeToDownload() async {
    final details = _details;
    if (details == null || _downloading || _resolving) return;
    final episodes = details.seasons
        .expand((season) => season.episodes)
        .toList();
    if (!details.hasEpisodes || episodes.isEmpty) {
      await _download(null);
      return;
    }

    final selectedEpisode = await showModalBottomSheet<CinemaEpisode>(
      context: context,
      backgroundColor: AppColors.backgroundPanel,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 22),
          child: SizedBox(
            height: MediaQuery.of(sheetContext).size.height * 0.7,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const Text(
                  'اختر الحلقة للتنزيل',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: ListView.builder(
                    itemCount: episodes.length,
                    itemBuilder: (context, index) {
                      final episode = episodes[index];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(
                          Icons.download_for_offline_outlined,
                          color: AppColors.accentGold,
                        ),
                        title: Text(
                          episode.title,
                          style: const TextStyle(color: AppColors.textPrimary),
                        ),
                        onTap: () => Navigator.of(sheetContext).pop(episode),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted || selectedEpisode == null) return;
    await _download(selectedEpisode);
  }

  Future<void> _download(CinemaEpisode? episode) async {
    final connector = _connector;
    final details = _details;
    if (connector == null || details == null || _downloading || _resolving) {
      return;
    }

    final pageUrl = _fallbackSourcePageUrl(
      pageUrl: episode?.url ?? details.work.url,
      cloudStreamData:
          episode?.cloudStreamData ??
          (details.work.category == CinemaCategory.movie
              ? null
              : details.cloudStreamData),
    );
    final title = episode?.title ?? details.title;
    setState(() {
      _downloading = true;
      _downloadBytesReceived = 0;
      _downloadBytesTotal = null;
    });

    try {
      final sources = await connector
          .resolve(pageUrl)
          .timeout(
            const Duration(seconds: 35),
            onTimeout: () => throw TimeoutException(
              'انتهت مهلة العثور على رابط التنزيل بعد 35 ثانية.',
            ),
          );
      final candidates = <_CinemaDownloadCandidate>[];
      final seen = <String>{};

      void addCandidate(String rawUrl, CinemaStreamSource source) {
        final url = rawUrl.trim();
        if (!CinemaLibraryService.supportsDirectMediaUrl(url)) return;
        final referer = _headerValue(source.headers, 'referer') ?? pageUrl;
        if (!seen.add('$url\n$referer')) return;
        final uri = Uri.tryParse(url);
        final pathName = uri == null || uri.pathSegments.isEmpty
            ? ''
            : uri.pathSegments.last;
        candidates.add(
          _CinemaDownloadCandidate(
            url: url,
            title: title,
            headers: source.headers,
            referer: referer,
            filenameHint: pathName.isEmpty ? '$title.mp4' : pathName,
          ),
        );
      }

      for (final source in sources) {
        addCandidate(source.url, source);
        for (final alternative in source.fallbackUrls) {
          addCandidate(alternative, source);
        }
      }

      if (candidates.isEmpty) {
        throw const FormatException(
          'لم يوفّر المصدر رابط ملف مباشر للتنزيل. يدعم التنزيل الحالي ملفات MP4 وM4V وWebM وMOV؛ لا يمكن حفظ قائمة HLS/DASH كملف واحد بهذه الطريقة.',
        );
      }

      Object? lastError;
      for (final candidate in candidates) {
        if (mounted) {
          setState(() {
            _downloadBytesReceived = 0;
            _downloadBytesTotal = null;
          });
        }
        var lastProgressBucket = -1;
        try {
          final record = await CinemaLibraryService.downloadDirectMedia(
            url: candidate.url,
            title: candidate.title,
            referer: candidate.referer,
            headers: candidate.headers,
            filenameHint: candidate.filenameHint,
            onProgress: (received, total) {
              if (!mounted) return;
              final bucket = total != null && total > 0
                  ? (received * 100 ~/ total)
                  : received ~/ (512 * 1024);
              if (bucket == lastProgressBucket) return;
              lastProgressBucket = bucket;
              setState(() {
                _downloadBytesReceived = received;
                _downloadBytesTotal = total;
              });
            },
          );
          if (mounted) {
            setState(() {
              _downloading = false;
              _downloadBytesReceived = 0;
              _downloadBytesTotal = null;
            });
            _message(
              'اكتمل تنزيل المحتوى وأُضيف إلى مكتبة التنزيلات: ${record['filename']}',
            );
          }
          return;
        } catch (error) {
          lastError = error;
        }
      }
      throw StateError('فشلت روابط التنزيل المباشر المتاحة. $lastError');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadBytesReceived = 0;
        _downloadBytesTotal = null;
      });
      _message('تعذر تنزيل المحتوى: $error');
    }
  }

  String? _headerValue(Map<String, String> headers, String name) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name.toLowerCase()) return entry.value;
    }
    return null;
  }

  double? get _downloadProgress {
    final total = _downloadBytesTotal;
    if (total == null || total <= 0) return null;
    return (_downloadBytesReceived / total).clamp(0.0, 1.0).toDouble();
  }

  String _downloadButtonLabel(CinemaDetails details) {
    if (!_downloading)
      return details.hasEpisodes ? 'تنزيل حلقة' : 'تنزيل العمل';
    final progress = _downloadProgress;
    return progress == null
        ? 'جارٍ التنزيل'
        : 'تنزيل ${(progress * 100).round()}%';
  }

  String _formatDownloadBytes(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  void _message(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    return Scaffold(
      backgroundColor: AppColors.backgroundDeep,
      appBar: AppBar(
        title: Text(
          details?.title ?? widget.work.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: <Widget>[
          IconButton(
            tooltip: _favorite ? 'إزالة من المفضلة' : 'إضافة للمفضلة',
            onPressed: details == null ? null : _toggleFavorite,
            icon: Icon(
              _favorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              color: _favorite ? AppColors.accentGold : null,
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  CircularProgressIndicator(color: AppColors.accentPrimary),
                  SizedBox(height: 14),
                  Text('جارٍ تحميل تفاصيل المحتوى...'),
                ],
              ),
            )
          : _error != null
          ? _ErrorState(message: _error.toString(), onRetry: _load)
          : details == null
          ? const Center(child: Text('لا توجد تفاصيل متاحة.'))
          : _buildDetails(details),
    );
  }

  Widget _buildDetails(CinemaDetails details) {
    final episodes = details.seasons
        .expand((season) => season.episodes)
        .toList();
    final canPlayPage = !details.hasEpisodes;
    final poster = details.backgroundUrl ?? details.work.posterUrl;
    return ListView(
      padding: const EdgeInsets.only(bottom: 28),
      children: <Widget>[
        SizedBox(
          height: 260,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (poster != null && poster.startsWith('http'))
                Image.network(
                  poster,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const _BackdropFallback(),
                )
              else
                const _BackdropFallback(),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[
                      Colors.black.withOpacity(0.05),
                      AppColors.backgroundDeep,
                    ],
                  ),
                ),
              ),
              PositionedDirectional(
                start: 18,
                end: 18,
                bottom: 18,
                child: Text(
                  details.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.w900,
                    shadows: <Shadow>[
                      Shadow(color: Colors.black, blurRadius: 10),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
          child: Wrap(
            spacing: 8,
            runSpacing: 7,
            children: <Widget>[
              _MetaChip(text: details.work.category.labelAr),
              if (details.year != null)
                _MetaChip(text: details.year.toString()),
              if (details.rating != null)
                _MetaChip(text: '★ ' + details.rating!.toStringAsFixed(1)),
              _MetaChip(
                text: details.work.providerId == 'akwam'
                    ? 'Akwam'
                    : 'Dima Toon',
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            details.description.isEmpty
                ? 'لا يتوفر وصف من المصدر.'
                : details.description,
            style: const TextStyle(
              color: AppColors.textMuted,
              fontSize: 13,
              height: 1.6,
            ),
          ),
        ),
        if (details.genres.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Wrap(
              spacing: 7,
              runSpacing: 7,
              children: details.genres
                  .map((genre) => _MetaChip(text: genre))
                  .toList(),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  onPressed: (_resolving || _downloading)
                      ? null
                      : () => _play(
                          canPlayPage
                              ? null
                              : episodes.isEmpty
                              ? null
                              : episodes.first,
                        ),
                  icon: _resolving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.play_arrow_rounded),
                  label: Text(_resolving ? 'جارٍ التشغيل…' : 'مشاهدة الآن'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: (_resolving || _downloading)
                      ? null
                      : _chooseEpisodeToDownload,
                  icon: _downloading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_for_offline_outlined),
                  label: Text(_downloadButtonLabel(details)),
                ),
              ),
            ],
          ),
        ),
        if (_downloading)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                LinearProgressIndicator(value: _downloadProgress),
                const SizedBox(height: 4),
                Text(
                  _downloadBytesTotal == null
                      ? 'تم تنزيل ${_formatDownloadBytes(_downloadBytesReceived)}'
                      : '${_formatDownloadBytes(_downloadBytesReceived)} من ${_formatDownloadBytes(_downloadBytesTotal!)}',
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
        if (details.hasEpisodes) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: Text(
              'المواسم والحلقات',
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
          for (final season in details.seasons) ...<Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
              child: Text(
                season.title,
                style: const TextStyle(
                  color: AppColors.accentGold,
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            for (final episode in season.episodes)
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: AppColors.backgroundElevated,
                  child: Icon(
                    Icons.play_arrow_rounded,
                    color: AppColors.accentGold,
                  ),
                ),
                title: Text(
                  episode.title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                subtitle: Text(
                  'الحلقة ' + (episode.number?.toString() ?? '—'),
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    IconButton(
                      tooltip: 'تنزيل الحلقة',
                      onPressed: (_resolving || _downloading)
                          ? null
                          : () => _download(episode),
                      icon: const Icon(
                        Icons.download_for_offline_outlined,
                        color: AppColors.accentGold,
                      ),
                    ),
                    const Icon(
                      Icons.play_circle_outline_rounded,
                      color: AppColors.accentPrimary,
                    ),
                  ],
                ),
                onTap: (_resolving || _downloading)
                    ? null
                    : () => _play(episode),
              ),
          ],
        ],
      ],
    );
  }
}

/// One resolved direct-media URL and the request metadata required to download it.
class _CinemaDownloadCandidate {
  const _CinemaDownloadCandidate({
    required this.url,
    required this.title,
    required this.headers,
    required this.referer,
    required this.filenameHint,
  });

  final String url;
  final String title;
  final Map<String, String> headers;
  final String referer;
  final String filenameHint;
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
    child: Text(
      text,
      style: const TextStyle(
        color: AppColors.textMuted,
        fontSize: 10,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _BackdropFallback extends StatelessWidget {
  const _BackdropFallback();
  @override
  Widget build(BuildContext context) => Container(
    color: AppColors.backgroundElevated,
    alignment: Alignment.center,
    child: const Icon(
      Icons.movie_outlined,
      size: 70,
      color: AppColors.accentGold,
    ),
  );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.cloud_off_rounded,
                color: AppColors.warning,
                size: 44,
              ),
              const SizedBox(height: 12),
              const Text(
                'تعذر تحميل تفاصيل العمل',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 7),
              Text(
                message,
                textAlign: TextAlign.center,
                style:
                    const TextStyle(color: AppColors.textMuted, fontSize: 11),
              ),
              const SizedBox(height: 13),
              OutlinedButton(
                onPressed: onRetry,
                child: const Text('إعادة المحاولة'),
              ),
            ],
          ),
        ),
      );
}
