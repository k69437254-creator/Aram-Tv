import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/theme/golden_design.dart';
import '../../core/utils/image_cache_sizing.dart';
import '../../services/cinema/cinema_catalog_connectors.dart';
import '../../services/cinema/cloudstream_cinema_bridge.dart';
import '../../services/cinema/cinema_playback_resolver.dart';
import '../../services/cinema/cinema_models.dart';
import '../../services/cinema/cinema_playback_policy.dart';
import '../../services/cinema/cinema_library_service.dart';
import '../widgets/web_stream_resolver_screen.dart';
import 'cinema_player_screen.dart';

class CinemaDetailsScreen extends StatefulWidget {
  const CinemaDetailsScreen({
    super.key,
    required this.work,
    this.initialSeason,
    this.initialEpisode,
  });
  final CinemaWork work;

  /// موسم/حلقة طلبها المستخدم من المساعد: تُفتح الصفحة عليها مباشرة.
  final int? initialSeason;
  final int? initialEpisode;

  @override
  State<CinemaDetailsScreen> createState() => _CinemaDetailsScreenState();
}

class _CinemaDetailsScreenState extends State<CinemaDetailsScreen> {
  CinemaDetails? _details;
  Object? _error;
  bool _loading = true;
  bool _favorite = false;
  bool _resolving = false;
  bool _preparingDownload = false;
  int _selectedSeason = 0;
  CinemaCatalogConnector? _connector;

  String? _activeDownloadId;
  Map<String, dynamic>? _downloadRecord;
  Timer? _downloadTimer;
  String? _lastDownloadSignature;
  final CinemaDownloadSpeedTracker _speedTracker = CinemaDownloadSpeedTracker();
  double _downloadSpeed = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _downloadTimer?.cancel();
    super.dispose();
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
      // تهيئة المكتبة محلية ولا تحبس جلب التفاصيل: تسير بالتوازي.
      final libraryReady = CinemaLibraryService.initialize()
          .timeout(const Duration(seconds: 5), onTimeout: () {});
      final connector = CinemaCatalogConnectors.forWork(widget.work);
      CinemaDetails? details;
      if (connector?.id != 'cinemana') {
        try {
          details = await CloudStreamCinemaBridge.loadDetails(work: widget.work)
              .timeout(const Duration(seconds: 20), onTimeout: () => null);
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
      }
      if (details == null && isExperimentalCinemaProvider(widget.work.providerId)) {
        throw StateError(
          'لم تُرجع إضافة CloudStream تفاصيل لهذا المصدر. لم نفتح متصفحًا بديلًا لأن «جديدي» يعمل بالمشغّل الأصلي فقط.',
        );
      }
      if (details == null) {
        if (connector == null) {
          throw StateError(
            'لا تتوفر إضافة CloudStream أو موصل تفاصيل لهذا المصدر.',
          );
        }
        details = await connector.details(widget.work).timeout(
              const Duration(seconds: 12),
              onTimeout: () => throw TimeoutException(
                'لم يُكمل المصدر تحميل تفاصيل العمل والحلقات خلال 12 ثانية. '
                'أوقفنا الانتظار حتى لا تبقى الواجهة معلّقة.',
              ),
            );
      }
      await libraryReady;
      CinemaHealthRegistry.recordWork(widget.work, success: true);
      // اسم العمل الحقيقي من داخل تفاصيله يُتعلَّم لبطاقته الوهمية
      // العنوان، فتظهر به في القوائم والبحث من الآن فصاعداً.
      CinemaLearnedTitles.record(widget.work, details.title);
      if (!mounted || generation != _loadGeneration) return;
      final wantedSeason = widget.initialSeason;
      if (wantedSeason != null) {
        final index = details.seasons
            .indexWhere((season) => season.number == wantedSeason);
        if (index >= 0) _selectedSeason = index;
      }
      setState(() {
        _connector = connector;
        _details = details;
        _favorite = CinemaLibraryService.isBookmarked(widget.work.url);
        _error = null;
      });
      await _restoreActiveDownload();
    } catch (error) {
      CinemaHealthRegistry.recordWork(widget.work, success: false);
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

  /// استعادة حالة تنزيل نشط لهذا العمل بعد إعادة فتح الصفحة أو التطبيق.
  Future<void> _restoreActiveDownload() async {
    await CinemaLibraryService.refreshDownloads();
    final active = CinemaLibraryService.activeDownloadForWork(widget.work.url);
    if (!mounted || active == null) return;
    setState(() {
      _activeDownloadId = active['id'].toString();
      _downloadRecord = active;
    });
    _startDownloadPolling();
  }

  void _startDownloadPolling() {
    _downloadTimer?.cancel();
    _downloadTimer = Timer.periodic(const Duration(seconds: 1), (_) async {
      // No IO/rebuilds while covered by the player route or backgrounded.
      if (!mounted ||
          WidgetsBinding.instance.lifecycleState !=
              AppLifecycleState.resumed ||
          !(ModalRoute.of(context)?.isCurrent ?? true)) {
        return;
      }
      final id = _activeDownloadId;
      if (id == null) {
        _downloadTimer?.cancel();
        return;
      }
      await CinemaLibraryService.refreshDownloads();
      final record = CinemaLibraryService.getDownload(id);
      if (!mounted) return;
      if (record == null) {
        _downloadTimer?.cancel();
        setState(() {
          _activeDownloadId = null;
          _downloadRecord = null;
          _downloadSpeed = 0;
        });
        return;
      }
      final status = parseCinemaDownloadStatus(record['status']);
      final received = (record['sizeBytes'] as num?)?.toInt() ?? 0;
      // Skip the whole-screen rebuild when the 1s poll sees no change.
      final signature =
          '${record['status']}|$received|${record['totalBytes']}';
      if (signature != _lastDownloadSignature || status.isTerminal) {
        _lastDownloadSignature = signature;
        setState(() {
          _downloadRecord = record;
          _downloadSpeed = status.isActive ? _speedTracker.add(received) : 0;
        });
      }
      if (status.isTerminal) {
        _downloadTimer?.cancel();
        if (status == CinemaDownloadStatus.successful) {
          _message('اكتمل التنزيل وأُضيف إلى مكتبة التحميلات.');
        } else if (status == CinemaDownloadStatus.failed) {
          _message(
            (record['error'] ?? 'فشل التنزيل. أعد المحاولة.').toString(),
          );
        }
      }
    });
  }

  Future<void> _cancelActiveDownload() async {
    final id = _activeDownloadId;
    if (id == null) return;
    _downloadTimer?.cancel();
    await CinemaLibraryService.cancelDownload(id);
    if (!mounted) return;
    setState(() {
      _activeDownloadId = null;
      _downloadRecord = null;
      _downloadSpeed = 0;
    });
    _message('أُلغي التنزيل وحُذف الملف الجزئي.');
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

  String _connectorPageUrl(CinemaDetails details, CinemaEpisode? episode) =>
      _fallbackSourcePageUrl(
        pageUrl: episode?.url ?? details.work.url,
        cloudStreamData: episode?.cloudStreamData ??
            (details.work.category == CinemaCategory.movie
                ? null
                : details.cloudStreamData),
      );

  /// نفس مسارات الاستخراج الناجحة للتشغيل، مشتركة بين التشغيل والتنزيل:
  /// إضافة CloudStream ثم موصل المصدر ثم المستخرج الداخلي المخفي.
  Future<List<CinemaStreamSource>> _resolveSources(
    CinemaDetails details,
    CinemaEpisode? episode,
    String title,
  ) {
    final connector = _connector;
    final pageUrl = episode?.url ?? details.work.url;
    final connectorPageUrl = _connectorPageUrl(details, episode);
    return CinemaPlaybackResolver.resolve(
      providerId: details.work.providerId,
      cloudStream: details.work.providerId == 'cinemana'
          ? () async => const <CinemaStreamSource>[]
          : () async {
        final resolved = await CloudStreamCinemaBridge.resolve(
          providerId: details.work.providerId,
          title: details.title,
          pageUrl: pageUrl,
          episodeTitle: episode?.title,
          seasonNumber: episode?.season,
          episodeNumber: episode?.number,
          episodeData: episode?.cloudStreamData ?? details.cloudStreamData,
        ).timeout(
          const Duration(seconds: 45),
          onTimeout: () => throw TimeoutException(
            'انتهت مهلة إضافة CloudStream بعد 45 ثانية.',
          ),
        );
        debugPrint(
          'Cinema CloudStream result: provider=${details.work.providerId}, streams=${resolved.length}',
        );
        return resolved;
          },
      sourceConnector: isExperimentalCinemaProvider(details.work.providerId) || connector == null
          ? null
          : () => connector.resolve(connectorPageUrl).timeout(
                const Duration(seconds: 20),
                onTimeout: () => throw TimeoutException(
                  'انتهت مهلة موصل المصدر الاحتياطي بعد 20 ثانية.',
                ),
              ),
      concealedWebView: details.work.providerId == 'cinemana' ||
              isExperimentalCinemaProvider(details.work.providerId)
          ? () async => const <CinemaStreamSource>[]
          : () async {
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
  }

  Future<CinemaSubtitleTrack?> _arabicSubtitleFor(
    CinemaEpisode? episode,
  ) async {
    final connector = _connector;
    final details = _details;
    if (connector is! CinemaConfiguredProviderConnector ||
        connector.id != 'cinemana' ||
        details == null) {
      return null;
    }
    final pageUrl = episode?.url ?? details.work.url;
    try {
      return await connector
          .arabicSubtitleFor(pageUrl)
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      // Subtitles are optional; a subtitle API failure must never block playback.
      return null;
    }
  }

  Future<void> _play(CinemaEpisode? episode) async {
    final details = _details;
    if (details == null || _resolving) return;
    final connectorPageUrl = _connectorPageUrl(details, episode);
    final title = episode == null ? details.title : episode.title;
    setState(() => _resolving = true);

    try {
      final subtitleFuture = _arabicSubtitleFor(episode);
      final sources = await _resolveSources(details, episode, title);
      CinemaHealthRegistry.recordWork(details.work,
          success: sources.isNotEmpty);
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

      // أعلى جودة متاحة فعلياً أولاً، وبقية المصادر بدائل مرتبة.
      final orderedSources = sources.asMap().entries.toList()
        ..sort((a, b) => compareCinemaCandidates(
              (
                quality: a.value.quality,
                hevc: cinemaCandidateLooksHevc(a.value.name, a.value.url),
                index: a.key,
              ),
              (
                quality: b.value.quality,
                hevc: cinemaCandidateLooksHevc(b.value.name, b.value.url),
                index: b.key,
              ),
            ));
      final sortedSources =
          orderedSources.map((entry) => entry.value).toList(growable: false);
      final selected = sortedSources.first;
      final subtitle = await subtitleFuture;
      if (!mounted) return;
      await Navigator.of(context).push<bool>(
        MaterialPageRoute<bool>(
          builder: (_) => CinemaPlayerScreen(
            title: title,
            streamUrl: selected.url,
            streamFormat: selected.format,
            streamQuality: selected.quality,
            headers: selected.headers,
            fallbackUrls: selected.fallbackUrls,
            fallbackSources: sortedSources
                .where((source) => !identical(source, selected))
                .toList(growable: false),
            resumeKey: connectorPageUrl,
            externalSubtitleUrl: subtitle?.url,
            externalSubtitleHeaders:
                subtitle?.headers ?? const <String, String>{},
            skipIntroStartMilliseconds: episode?.skipIntroStartMilliseconds ??
                (episode == null ? details.skipIntroStartMilliseconds : null),
            skipIntroEndMilliseconds: episode?.skipIntroEndMilliseconds ??
                (episode == null ? details.skipIntroEndMilliseconds : null),
            onPlaybackFailure:
                (playerContext, requestHeaders, attemptedUrls) async {
              final recovered = <CinemaStreamSource>[];
              final fallbackConnector = _connector;
              if (fallbackConnector != null && !isExperimentalCinemaProvider(details.work.providerId)) {
                try {
                  final connectorSources =
                      await fallbackConnector.resolve(connectorPageUrl).timeout(
                            const Duration(seconds: 20),
                            onTimeout: () => throw TimeoutException(
                              'انتهت مهلة موصل المصدر الاحتياطي بعد 20 ثانية.',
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
              if (!playerContext.mounted ||
                  details.work.providerId == 'cinemana' ||
                  isExperimentalCinemaProvider(details.work.providerId)) return recovered;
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
            backgroundColor: Golden.panel,
            title: const Text(
              'تعذّر استخراج رابط التشغيل',
              style: TextStyle(color: Golden.text),
            ),
            content: SingleChildScrollView(
              child: Text(
                error.toString(),
                style: const TextStyle(color: Golden.muted),
              ),
            ),
            actions: <Widget>[
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text(
                  'إغلاق',
                  style: TextStyle(color: Golden.gold),
                ),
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
    if (details == null || _preparingDownload || _resolving) return;
    final episodes =
        details.seasons.expand((season) => season.episodes).toList();
    if (!details.hasEpisodes || episodes.isEmpty) {
      await _download(null);
      return;
    }
    final season = details.seasons[_selectedSeason.clamp(
      0,
      details.seasons.length - 1,
    )];
    final selectedEpisode = await showModalBottomSheet<CinemaEpisode>(
      context: context,
      backgroundColor: Golden.panel,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 22),
          child: SizedBox(
            height: MediaQuery.of(sheetContext).size.height * 0.65,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const GoldenSectionTitle('اختر الحلقة للتنزيل'),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.separated(
                    itemCount: season.episodes.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final episode = season.episodes[index];
                      return InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => Navigator.of(sheetContext).pop(episode),
                        child: Container(
                          padding: const EdgeInsets.all(13),
                          decoration: Golden.card(radius: 16),
                          child: Row(
                            children: <Widget>[
                              const Icon(
                                Icons.download_rounded,
                                color: Golden.gold,
                              ),
                              const SizedBox(width: 11),
                              Expanded(
                                child: Text(
                                  cleanCinemaDisplayTitle(episode.title),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: Golden.text,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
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

  Future<bool> _confirmDownload(String title) async {
    if (CinemaLibraryService.setting('confirmDownloads', defaultValue: true) !=
        true) {
      return true;
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Golden.panel,
        title: const Text(
          'تنزيل إلى الجهاز؟',
          style: TextStyle(color: Golden.text),
        ),
        content: Text(
          'سيُحفظ «${cleanCinemaDisplayTitle(title)}» في مكتبة التحميلات ويستمر التنزيل في الخلفية حتى لو غادرت التطبيق.',
          style: const TextStyle(color: Golden.muted, height: 1.45),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء', style: TextStyle(color: Golden.muted)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Golden.gold,
              foregroundColor: const Color(0xFF2A1C05),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('تنزيل'),
          ),
        ],
      ),
    );
    return approved == true;
  }

  Future<void> _download(CinemaEpisode? episode) async {
    final details = _details;
    if (details == null || _preparingDownload || _resolving) return;
    final title = episode?.title ?? details.title;
    if (!await _confirmDownload(title)) return;
    if (!mounted) return;
    setState(() => _preparingDownload = true);
    try {
      // التنزيل يستعمل نفس مسارات استخراج التشغيل تماماً، لا الموصل وحده.
      final sources = await _resolveSources(details, episode, title);
      final pageUrl = _connectorPageUrl(details, episode);
      final candidates = <_CinemaDownloadCandidate>[];
      final seen = <String>{};

      void addCandidate(String rawUrl, CinemaStreamSource source) {
        final url = rawUrl.trim();
        if (!CinemaLibraryService.isDownloadableMediaUrl(url)) return;
        if (!seen.add(url)) return;
        candidates.add(
          _CinemaDownloadCandidate(
            url: url,
            title: cleanCinemaDisplayTitle(title),
            headers: source.headers,
            referer: _headerValue(source.headers, 'referer') ?? pageUrl,
            isHls: CinemaLibraryService.supportsHlsUrl(url),
          ),
        );
      }

      for (final source in sources) {
        addCandidate(source.url, source);
        for (final alternative in source.fallbackUrls) {
          addCandidate(alternative, source);
        }
      }
      // الملف المباشر أولاً (DownloadManager)، وHLS بديل أخير.
      candidates.sort((a, b) => (a.isHls ? 1 : 0).compareTo(b.isHls ? 1 : 0));

      if (candidates.isEmpty) {
        _message(
          'المصدر لم يوفّر ملفاً قابلاً للتنزيل لهذا المحتوى حالياً. يمكنك المشاهدة عبر الإنترنت.',
        );
        return;
      }

      Object? lastError;
      for (final candidate in candidates) {
        try {
          final record =
              await CinemaLibraryService.downloadDirectMediaInBackground(
            url: candidate.url,
            title: candidate.title,
            referer: candidate.referer,
            headers: candidate.headers,
            workUrl: details.work.url,
            posterUrl: details.work.posterUrl,
          );
          if (!mounted) return;
          setState(() {
            _activeDownloadId = record['id'].toString();
            _downloadRecord = record;
          });
          _startDownloadPolling();
          _message(
            'بدأ التنزيل في الخلفية. يمكنك التنقل أو مغادرة التطبيق وسيستمر.',
          );
          return;
        } catch (error) {
          lastError = error;
          debugPrint('Cinema download candidate failed: $error');
        }
      }
      _message(
        'تعذّر بدء التنزيل من روابط المصدر المتاحة حالياً. ${lastError ?? ''}',
      );
    } catch (error) {
      if (!mounted) return;
      debugPrint('Cinema download resolution failed: $error');
      _message(
        'تعذّر العثور على رابط تنزيل صالح من المصدر حالياً. جرّب لاحقاً أو شاهد عبر الإنترنت.',
      );
    } finally {
      if (mounted && _preparingDownload) {
        setState(() => _preparingDownload = false);
      }
    }
  }

  String? _headerValue(Map<String, String> headers, String name) {
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == name.toLowerCase()) return entry.value;
    }
    return null;
  }

  void _message(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: Golden.panelLight,
        content: Text(message, style: const TextStyle(color: Golden.text)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final details = _details;
    return Scaffold(
      backgroundColor: Golden.bg,
      body: GoldenBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                child: Row(
                  children: <Widget>[
                    GoldenIconButton(
                      icon: Icons.arrow_forward_rounded,
                      tooltip: 'رجوع',
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: GoldenText(
                        cleanCinemaDisplayTitle(
                          details?.title ?? widget.work.title,
                        ),
                        style: Golden.title(20),
                        maxLines: 1,
                      ),
                    ),
                    const SizedBox(width: 10),
                    GoldenIconButton(
                      icon: _favorite
                          ? Icons.favorite_rounded
                          : Icons.favorite_border_rounded,
                      tooltip: _favorite ? 'إزالة من المفضلة' : 'إضافة للمفضلة',
                      onTap: details == null ? null : _toggleFavorite,
                    ),
                  ],
                ),
              ),
              Expanded(
                child: _loading
                    ? _LoadingShell(work: widget.work)
                    : _error != null
                        ? _ErrorState(
                            message: _error.toString(), onRetry: _load)
                        : details == null
                            ? const Center(
                                child: Text(
                                  'لا توجد تفاصيل متاحة.',
                                  style: TextStyle(color: Golden.muted),
                                ),
                              )
                            : _buildDetails(details),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetails(CinemaDetails details) {
    final episodes =
        details.seasons.expand((season) => season.episodes).toList();
    final canPlayPage = !details.hasEpisodes;
    final poster = details.backgroundUrl ?? details.work.posterUrl;
    final cleanTitle = cleanCinemaDisplayTitle(details.title);
    final seasonIndex = details.seasons.isEmpty
        ? 0
        : _selectedSeason.clamp(0, details.seasons.length - 1);
    return ListView(
      padding: const EdgeInsets.only(bottom: 30),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Container(
            height: 270,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Golden.goldDeep.withOpacity(0.65)),
              boxShadow: <BoxShadow>[
                BoxShadow(
                  color: Golden.goldDeep.withOpacity(0.22),
                  blurRadius: 26,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (poster != null && poster.startsWith('http'))
                  Image.network(
                    poster,
                    cacheWidth: imageCacheWidthFor(
                      context,
                      MediaQuery.sizeOf(context).width - 32,
                    ),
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
                        Colors.black.withOpacity(0.04),
                        Colors.black.withOpacity(0.35),
                        Golden.bg,
                      ],
                      stops: const <double>[0, 0.55, 1],
                    ),
                  ),
                ),
                PositionedDirectional(
                  start: 18,
                  end: 18,
                  bottom: 16,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Icon(
                        Icons.auto_awesome_rounded,
                        color: Golden.gold,
                        size: 18,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        cleanTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Golden.text,
                          fontSize: 26,
                          fontWeight: FontWeight.w900,
                          height: 1.2,
                          shadows: <Shadow>[
                            Shadow(color: Colors.black, blurRadius: 12),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              _MetaChip(
                icon: Icons.category_rounded,
                text: details.work.category.labelAr,
              ),
              if (details.year != null)
                _MetaChip(
                  icon: Icons.calendar_month_rounded,
                  text: details.year.toString(),
                ),
              if (details.rating != null &&
                  details.rating! > 0 &&
                  details.rating! <= 10)
                _MetaChip(
                  icon: Icons.star_rounded,
                  text: details.rating!.toStringAsFixed(1),
                ),
              _MetaChip(
                icon: Icons.source_rounded,
                text: _providerLabel(details.work.providerId),
              ),
              for (final genre in details.genres)
                _MetaChip(icon: Icons.local_offer_rounded, text: genre),
            ],
          ),
        ),
        if (details.description.trim().isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Container(
              padding: const EdgeInsets.all(15),
              decoration: Golden.card(radius: 18),
              child: Text(
                details.description,
                style: const TextStyle(
                  color: Golden.muted,
                  fontSize: 13,
                  height: 1.65,
                ),
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: Row(
            children: <Widget>[
              Expanded(
                child: _GoldenActionButton(
                  filled: true,
                  busy: _resolving,
                  icon: Icons.play_arrow_rounded,
                  label: _resolving ? 'جارٍ التشغيل…' : 'مشاهدة الآن',
                  onTap: _resolving
                      ? null
                      : () => _play(
                            canPlayPage
                                ? null
                                : episodes.isEmpty
                                    ? null
                                    : episodes.first,
                          ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: _GoldenActionButton(
                  filled: false,
                  busy: _preparingDownload,
                  icon: Icons.download_rounded,
                  label: _preparingDownload
                      ? 'جارٍ تجهيز التنزيل…'
                      : details.hasEpisodes
                          ? 'تنزيل حلقة'
                          : 'تنزيل العمل',
                  onTap: (_resolving || _preparingDownload)
                      ? null
                      : _chooseEpisodeToDownload,
                ),
              ),
            ],
          ),
        ),
        if (_downloadRecord != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: _DownloadProgressPanel(
              record: _downloadRecord!,
              speedBytesPerSecond: _downloadSpeed,
              onCancel: _cancelActiveDownload,
            ),
          ),
        if (details.hasEpisodes) ...<Widget>[
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 24, 16, 12),
            child: GoldenSectionTitle('المواسم والحلقات'),
          ),
          SizedBox(
            height: 52,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: details.seasons.length,
              separatorBuilder: (_, __) => const SizedBox(width: 9),
              itemBuilder: (context, index) {
                final season = details.seasons[index];
                return GoldenPill(
                  label: season.title.isEmpty
                      ? 'الموسم ${season.number}'
                      : season.title,
                  icon: Icons.video_library_rounded,
                  selected: index == seasonIndex,
                  onTap: () => setState(() => _selectedSeason = index),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          for (final episode in details.seasons[seasonIndex].episodes)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: _resolving ? null : () => _play(episode),
                child: Container(
                  padding: const EdgeInsets.all(13),
                  decoration: widget.initialEpisode != null &&
                          episode.number == widget.initialEpisode &&
                          (widget.initialSeason == null ||
                              episode.season == widget.initialSeason)
                      ? BoxDecoration(
                          color: Golden.gold.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: Golden.gold, width: 1.6),
                        )
                      : Golden.card(radius: 18),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const RadialGradient(
                            colors: <Color>[
                              Color(0xFF4A3512),
                              Color(0xFF171006),
                            ],
                          ),
                          border: Border.all(
                            color: Golden.gold.withOpacity(0.85),
                            width: 1.3,
                          ),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: Golden.gold.withOpacity(0.25),
                              blurRadius: 15,
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Color(0xFFFFD98A),
                          size: 27,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              cleanCinemaDisplayTitle(episode.title),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Golden.text,
                                fontSize: 14,
                                fontWeight: FontWeight.w800,
                                height: 1.3,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'الموسم ${episode.season} • الحلقة ${episode.number ?? '—'}',
                              style: const TextStyle(
                                color: Golden.muted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                      GoldenIconButton(
                        icon: Icons.download_rounded,
                        tooltip: 'تنزيل الحلقة',
                        size: 42,
                        onTap: (_resolving || _preparingDownload)
                            ? null
                            : () => _download(episode),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  String _providerLabel(String providerId) =>
      cinemaProviderLabel(providerId);
}

class _DownloadProgressPanel extends StatelessWidget {
  const _DownloadProgressPanel({
    required this.record,
    required this.speedBytesPerSecond,
    required this.onCancel,
  });
  final Map<String, dynamic> record;
  final double speedBytesPerSecond;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final status = parseCinemaDownloadStatus(record['status']);
    final received = (record['sizeBytes'] as num?)?.toInt() ?? 0;
    final total = (record['totalBytes'] as num?)?.toInt() ?? 0;
    final fraction = total > 0
        ? (received / total).clamp(0.0, 1.0).toDouble()
        : ((record['progressFraction'] as num?)?.toDouble() ?? 0)
            .clamp(0.0, 1.0)
            .toDouble();
    final percent = (fraction * 100).round();
    final speed = formatCinemaSpeed(speedBytesPerSecond);
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: Golden.card(radius: 18, borderOpacity: 0.7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                status == CinemaDownloadStatus.successful
                    ? Icons.check_circle_rounded
                    : status == CinemaDownloadStatus.failed
                        ? Icons.error_rounded
                        : Icons.downloading_rounded,
                color: Golden.gold,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  '${status.labelAr} — ${(record['title'] ?? '').toString()}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Golden.text,
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
              ),
              Text(
                '$percent%',
                style: const TextStyle(
                  color: Golden.gold,
                  fontWeight: FontWeight.w900,
                  fontSize: 16,
                ),
              ),
            ],
          ),
          const SizedBox(height: 11),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: status.isActive && fraction == 0 ? null : fraction,
              minHeight: 7,
              backgroundColor: Colors.white.withOpacity(0.12),
              valueColor: const AlwaysStoppedAnimation<Color>(Golden.gold),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  total > 0
                      ? '${formatCinemaBytes(received)} من ${formatCinemaBytes(total)}'
                      : 'تم تنزيل ${formatCinemaBytes(received)}',
                  style: const TextStyle(color: Golden.muted, fontSize: 11),
                ),
              ),
              if (speed.isNotEmpty && status.isActive)
                Text(
                  speed,
                  style: const TextStyle(color: Golden.muted, fontSize: 11),
                ),
            ],
          ),
          if (status.isActive) ...<Widget>[
            const SizedBox(height: 11),
            OutlinedButton.icon(
              onPressed: onCancel,
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFF16D78),
                side: BorderSide(
                  color: const Color(0xFFF16D78).withOpacity(0.65),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(vertical: 11),
              ),
              icon: const Icon(Icons.cancel_rounded, size: 19),
              label: const Text(
                'إلغاء التنزيل',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GoldenActionButton extends StatelessWidget {
  const _GoldenActionButton({
    required this.filled,
    required this.busy,
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final bool filled;
  final bool busy;
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        borderRadius: BorderRadius.circular(17),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 15, horizontal: 10),
          decoration: BoxDecoration(
            gradient: filled ? Golden.goldGradient : Golden.panelGradient,
            borderRadius: BorderRadius.circular(17),
            border: Border.all(
              color: filled
                  ? const Color(0xFFFFE3A1)
                  : Golden.goldDeep.withOpacity(0.65),
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: Golden.gold.withOpacity(filled ? 0.34 : 0.12),
                blurRadius: 18,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              if (busy)
                SizedBox(
                  width: 19,
                  height: 19,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.2,
                    color: filled ? const Color(0xFF2A1C05) : Golden.gold,
                  ),
                )
              else
                Icon(
                  icon,
                  size: 21,
                  color: filled ? const Color(0xFF2A1C05) : Golden.gold,
                ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: filled ? const Color(0xFF2A1C05) : Golden.text,
                    fontWeight: FontWeight.w900,
                    fontSize: 14,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
}

/// One resolved downloadable URL and the request metadata it requires.
class _CinemaDownloadCandidate {
  const _CinemaDownloadCandidate({
    required this.url,
    required this.title,
    required this.headers,
    required this.referer,
    required this.isHls,
  });

  final String url;
  final String title;
  final Map<String, String> headers;
  final String referer;
  final bool isHls;
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.text});
  final IconData icon;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          gradient: Golden.panelGradient,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Golden.goldDeep.withOpacity(0.55)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 14, color: Golden.gold),
            const SizedBox(width: 6),
            Text(
              text,
              style: const TextStyle(
                color: Golden.text,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
}

class _BackdropFallback extends StatelessWidget {
  const _BackdropFallback();
  @override
  Widget build(BuildContext context) => Container(
        decoration: const BoxDecoration(gradient: Golden.panelGradient),
        alignment: Alignment.center,
        child: const Icon(
          Icons.movie_outlined,
          size: 72,
          color: Golden.gold,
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
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: Golden.card(radius: 22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  Icons.cloud_off_rounded,
                  color: Golden.gold,
                  size: 46,
                ),
                const SizedBox(height: 12),
                const Text(
                  'تعذر تحميل تفاصيل العمل',
                  style: TextStyle(
                    color: Golden.text,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Golden.muted,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 15),
                OutlinedButton.icon(
                  onPressed: onRetry,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Golden.gold,
                    side: BorderSide(color: Golden.goldDeep.withOpacity(0.7)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('إعادة المحاولة'),
                ),
              ],
            ),
          ),
        ),
      );
}


/// هيكل فوري أثناء جلب التفاصيل: غلاف العمل وعنوانه يظهران فور
/// الاختيار بدل شاشة فارغة ودائرة تحميل فقط.
class _LoadingShell extends StatelessWidget {
  const _LoadingShell({required this.work});
  final CinemaWork work;

  @override
  Widget build(BuildContext context) {
    final poster = work.posterUrl?.trim() ?? '';
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
      children: <Widget>[
        Container(
          height: 270,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: Golden.goldDeep.withOpacity(0.65)),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (poster.startsWith('http'))
                Image.network(
                  poster,
                  cacheWidth: imageCacheWidthFor(
                    context,
                    MediaQuery.sizeOf(context).width - 32,
                  ),
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const _BackdropFallback(),
                )
              else
                const _BackdropFallback(),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: <Color>[Colors.transparent, Golden.bg],
                  ),
                ),
              ),
              PositionedDirectional(
                start: 18,
                end: 18,
                bottom: 16,
                child: Text(
                  smartCinemaWorkTitle(work),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Golden.title(22),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),
        const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              CircularProgressIndicator(color: Golden.gold),
              SizedBox(height: 12),
              Text(
                'جارٍ تحميل تفاصيل المحتوى...',
                style: TextStyle(color: Golden.muted),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
