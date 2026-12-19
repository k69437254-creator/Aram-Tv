import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_library_service.dart';
import '../../services/cinema/cinema_catalog_connectors.dart';

class CinemaPlayerScreen extends StatefulWidget {
  const CinemaPlayerScreen({
    super.key,
    required this.title,
    this.streamUrl,
    this.streamFormat,
    this.headers = const <String, String>{},
    this.fallbackUrls = const <String>[],
    this.fallbackSources = const <CinemaStreamSource>[],
    this.file,
    this.resumeKey,
    this.onPlaybackFailure,
  }) : assert(streamUrl != null || file != null);

  final String title;
  final String? streamUrl;
  final CinemaStreamFormat? streamFormat;
  final Map<String, String> headers;
  final List<String> fallbackUrls;
  final List<CinemaStreamSource> fallbackSources;
  final File? file;
  final String? resumeKey;
  final Future<CinemaStreamSource?> Function(
    BuildContext context,
    Map<String, String> initialHeaders,
  )? onPlaybackFailure;

  @override
  State<CinemaPlayerScreen> createState() => _CinemaPlayerScreenState();
}

class _CinemaPlayerScreenState extends State<CinemaPlayerScreen> {
  VideoPlayerController? _controller;
  Object? _error;
  bool _ready = false;
  bool _controlsVisible = true;
  bool _landscapeMode = false;
  bool? _initialLandscape;
  Timer? _positionTimer;
  Timer? _hideTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_enterPlaybackMode());
    unawaited(_initializePlayer());
  }

  Future<void> _enterPlaybackMode() async {
    // Respect device rotation settings instead of rotating the entire Flutter
    // screen sideways when auto-rotate is locked on the phone.
    await SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }

  Future<void> _toggleLandscape() async {
    final next = !_landscapeMode;
    try {
      await SystemChrome.setPreferredOrientations(
        next || _initialLandscape == true
            ? const <DeviceOrientation>[
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const <DeviceOrientation>[DeviceOrientation.portraitUp],
      );
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      if (mounted) setState(() => _landscapeMode = next);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('تعذر تغيير اتجاه العرض: $error')));
    }
  }

  Future<void> _restorePlaybackOrientation() async {
    try {
      await SystemChrome.setPreferredOrientations(
        _initialLandscape == true
            ? const <DeviceOrientation>[
                DeviceOrientation.landscapeLeft,
                DeviceOrientation.landscapeRight,
              ]
            : const <DeviceOrientation>[DeviceOrientation.portraitUp],
      );
    } catch (_) {
      // Do not block navigation if the platform rejects an orientation change.
    }
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    } catch (_) {
      // Platform UI-mode restoration is best-effort during dispose.
    }
  }

  List<_CinemaPlaybackCandidate> _playbackCandidates() {
    final result = <_CinemaPlaybackCandidate>[];
    final seen = <String>{};

    void add(
      String rawUrl,
      Map<String, String> headers,
      String label,
      CinemaStreamFormat? format,
    ) {
      final url = rawUrl.trim();
      if (url.isEmpty) return;
      var referer = '';
      for (final entry in headers.entries) {
        if (entry.key.toLowerCase() == 'referer') {
          referer = entry.value;
          break;
        }
      }
      // A URL can require a different Referer even when the path is repeated.
      final key = '$url\n$referer';
      if (!seen.add(key)) return;
      result.add(
        _CinemaPlaybackCandidate(
          url: url,
          headers: headers,
          label: label,
          format: format,
        ),
      );
    }

    final selectedUrl = widget.streamUrl;
    if (selectedUrl != null) {
      add(selectedUrl, widget.headers, widget.title, widget.streamFormat);
      for (final url in widget.fallbackUrls) {
        add(
          url,
          widget.headers,
          widget.title + ' (بديل البروتوكول)',
          widget.streamFormat,
        );
      }
    }
    for (final source in widget.fallbackSources) {
      add(source.url, source.headers, source.name, source.format);
      for (final url in source.fallbackUrls) {
        add(
          url,
          source.headers,
          source.name + ' (بديل البروتوكول)',
          source.format,
        );
      }
    }
    return result.take(6).toList(growable: false);
  }

  VideoFormat? _formatHint(_CinemaPlaybackCandidate candidate) {
    if (candidate.format == CinemaStreamFormat.hls) return VideoFormat.hls;
    if (candidate.format == CinemaStreamFormat.dash) return VideoFormat.dash;
    final path = Uri.tryParse(candidate.url)?.path.toLowerCase() ?? '';
    if (path.endsWith('.m3u8') || path.endsWith('.m3u')) return VideoFormat.hls;
    if (path.endsWith('.mpd')) return VideoFormat.dash;
    return null;
  }

  Future<void> _initializePlayer() async {
    Object? lastError;
    final attempted = <String>[];
    final file = widget.file;
    final candidates = file == null
        ? _playbackCandidates()
        : <_CinemaPlaybackCandidate>[];
    final attemptCount = file == null ? candidates.length : 1;
    if (attemptCount == 0 && widget.onPlaybackFailure == null) {
      if (mounted) {
        setState(
          () =>
              _error = StateError('لم يُعثر على رابط قابل للتجربة في المشغّل.'),
        );
      }
      return;
    }

    for (var index = 0; index < attemptCount; index++) {
      final candidate = file == null ? candidates[index] : null;
      VideoPlayerController? controller;
      try {
        controller = file != null
            ? VideoPlayerController.file(file)
            : VideoPlayerController.networkUrl(
                Uri.parse(candidate!.url),
                formatHint: _formatHint(candidate),
                httpHeaders: candidate.headers,
              );
        _controller = controller;
        await controller.initialize().timeout(
          const Duration(seconds: 20),
          onTimeout: () =>
              throw TimeoutException('لم يستجب مصدر الفيديو خلال 20 ثانية.'),
        );
        await _activateController(controller);
        return;
      } catch (error) {
        lastError = error;
        if (candidate != null) {
          final uri = Uri.tryParse(candidate.url);
          attempted.add(
            '${candidate.label} (${uri?.scheme ?? '?'}://${uri?.host ?? 'رابط غير صالح'}): ${error.runtimeType}',
          );
        } else {
          attempted.add('الملف المحلي: ${error.runtimeType}');
        }
        if (identical(_controller, controller)) _controller = null;
        if (controller != null) {
          try {
            await controller.dispose();
          } catch (_) {
            // Continue to the next URL even if Media3 disposal also fails.
          }
        }
        if (mounted) setState(() => _ready = false);
      }
    }

    final internalFallback = widget.onPlaybackFailure;
    if (internalFallback != null && mounted) {
      try {
        // A URL returned by an extension is only a candidate. The native player
        // has now tried to initialize every candidate; only then run the
        // independent concealed WebView extractor, carrying request headers.
        final inheritedHeaders = candidates.isNotEmpty
            ? candidates.first.headers
            : const <String, String>{};
        final recovered = await internalFallback(context, inheritedHeaders);
        if (recovered != null && mounted) {
          final fallbackCandidate = _CinemaPlaybackCandidate(
            url: recovered.url,
            headers: recovered.headers,
            label: recovered.name,
            format: recovered.format,
          );
          VideoPlayerController? fallbackController;
          try {
            fallbackController = VideoPlayerController.networkUrl(
              Uri.parse(fallbackCandidate.url),
              formatHint: _formatHint(fallbackCandidate),
              httpHeaders: fallbackCandidate.headers,
            );
            _controller = fallbackController;
            await fallbackController.initialize().timeout(
              const Duration(seconds: 20),
              onTimeout: () => throw TimeoutException(
                'لم يستجب رابط المستخرج الداخلي خلال 20 ثانية.',
              ),
            );
            await _activateController(fallbackController);
            return;
          } catch (error) {
            lastError = error;
            attempted.add('المستخرج الداخلي: ${error.runtimeType}');
            if (identical(_controller, fallbackController)) _controller = null;
            try {
              await fallbackController?.dispose();
            } catch (_) {}
            if (mounted) setState(() => _ready = false);
          }
        } else {
          attempted.add('المستخرج الداخلي: لم يُرجع وسيطًا بعد التحقق.');
        }
      } catch (error) {
        lastError = error;
        attempted.add('المستخرج الداخلي: $error');
        if (mounted) setState(() => _ready = false);
      }
    }

    if (!mounted) return;
    final summary = attempted.take(8).join('؛ ');
    setState(
      () => _error = StateError(
        'فشل تشغيل جميع الروابط بعد اختبار تهيئتها فعليًا. المحاولات: $summary. آخر خطأ من المشغّل: $lastError',
      ),
    );
  }

  Future<void> _activateController(VideoPlayerController controller) async {
    await controller.setLooping(false);
    final resumeKey = widget.resumeKey;
    if (resumeKey != null && resumeKey.isNotEmpty) {
      final milliseconds = CinemaLibraryService.watchPositionMilliseconds(
        resumeKey,
      );
      final duration = controller.value.duration.inMilliseconds;
      if (milliseconds > 1500 &&
          (duration <= 0 || milliseconds < duration - 12000)) {
        await controller.seekTo(Duration(milliseconds: milliseconds));
      }
    }
    if (!mounted) return;
    setState(() {
      _ready = true;
      _error = null;
    });
    await controller.play();
    _positionTimer?.cancel();
    _positionTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(_persistPosition());
    });
    _scheduleHideControls();
  }

  Future<void> _persistPosition() async {
    final key = widget.resumeKey;
    final controller = _controller;
    if (key == null ||
        key.isEmpty ||
        controller == null ||
        !controller.value.isInitialized) {
      return;
    }
    await CinemaLibraryService.saveWatchPosition(
      key,
      controller.value.position,
    );
  }

  void _scheduleHideControls() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && _controller?.value.isPlaying == true) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHideControls();
  }

  Future<void> _seekBy(int seconds) async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final target = controller.value.position + Duration(seconds: seconds);
    final safe = target < Duration.zero
        ? Duration.zero
        : target > controller.value.duration
        ? controller.value.duration
        : target;
    await controller.seekTo(safe);
    _scheduleHideControls();
  }

  Future<void> _togglePlayback() async {
    final controller = _controller;
    if (controller == null) return;
    if (controller.value.isPlaying) {
      await controller.pause();
      await _persistPosition();
    } else {
      await controller.play();
    }
    if (mounted) setState(() {});
    _scheduleHideControls();
  }

  Future<void> _close() async {
    await _persistPosition();
    await _restorePlaybackOrientation();
    if (mounted) Navigator.of(context).pop(false);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _positionTimer?.cancel();
    unawaited(_persistPosition());
    unawaited(_controller?.dispose());
    unawaited(_restorePlaybackOrientation());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _initialLandscape ??=
        MediaQuery.of(context).orientation == Orientation.landscape;
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleControls,
        child: Stack(
          fit: StackFit.expand,
          alignment: Alignment.center,
          children: <Widget>[
            if (_error != null)
              _PlayerError(message: _error.toString(), onBack: _close)
            else if (!_ready || controller == null)
              const Center(
                child: CircularProgressIndicator(
                  color: AppColors.accentPrimary,
                ),
              )
            else
              Center(
                child: AspectRatio(
                  aspectRatio: controller.value.aspectRatio > 0
                      ? controller.value.aspectRatio
                      : 16 / 9,
                  child: VideoPlayer(controller),
                ),
              ),
            if (_ready && controller != null && _controlsVisible)
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.30),
                  ),
                  child: SafeArea(
                    child: Column(
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            IconButton(
                              onPressed: _close,
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                color: Colors.white,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                widget.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: _landscapeMode
                                  ? 'إلغاء العرض الأفقي'
                                  : 'عرض أفقي بملء الشاشة',
                              onPressed: _toggleLandscape,
                              icon: const Icon(
                                Icons.screen_rotation_rounded,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 12),
                          ],
                        ),
                        const Spacer(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            IconButton(
                              iconSize: 34,
                              onPressed: () => _seekBy(-10),
                              icon: const Icon(
                                Icons.replay_10_rounded,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 20),
                            IconButton.filledTonal(
                              iconSize: 42,
                              onPressed: _togglePlayback,
                              icon: Icon(
                                controller.value.isPlaying
                                    ? Icons.pause_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                            ),
                            const SizedBox(width: 20),
                            IconButton(
                              iconSize: 34,
                              onPressed: () => _seekBy(10),
                              icon: const Icon(
                                Icons.forward_10_rounded,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                        const Spacer(),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(22, 0, 22, 14),
                          child: Column(
                            children: <Widget>[
                              VideoProgressIndicator(
                                controller,
                                allowScrubbing: true,
                                colors: const VideoProgressColors(
                                  playedColor: AppColors.accentPrimary,
                                  bufferedColor: Colors.white38,
                                  backgroundColor: Colors.white24,
                                ),
                              ),
                              const SizedBox(height: 7),
                              Row(
                                children: <Widget>[
                                  ValueListenableBuilder<VideoPlayerValue>(
                                    valueListenable: controller,
                                    builder: (context, value, _) => Text(
                                      _duration(value.position) +
                                          ' / ' +
                                          _duration(value.duration),
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                  const Spacer(),
                                  const Icon(
                                    Icons.volume_up_rounded,
                                    color: Colors.white70,
                                    size: 17,
                                  ),
                                  SizedBox(
                                    width: 110,
                                    child: Slider(
                                      value: controller.value.volume
                                          .clamp(0.0, 1.0)
                                          .toDouble(),
                                      onChanged: (value) =>
                                          controller.setVolume(value),
                                      activeColor: AppColors.accentPrimary,
                                      inactiveColor: Colors.white24,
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
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _duration(Duration duration) {
    final total = duration.inSeconds;
    final hours = total ~/ 3600;
    final minutes = (total % 3600) ~/ 60;
    final seconds = total % 60;
    String two(int value) => value.toString().padLeft(2, '0');
    return hours > 0
        ? hours.toString() + ':' + two(minutes) + ':' + two(seconds)
        : two(minutes) + ':' + two(seconds);
  }
}

class _CinemaPlaybackCandidate {
  const _CinemaPlaybackCandidate({
    required this.url,
    required this.headers,
    required this.label,
    required this.format,
  });

  final String url;
  final Map<String, String> headers;
  final String label;
  final CinemaStreamFormat? format;
}

class _PlayerError extends StatelessWidget {
  const _PlayerError({required this.message, required this.onBack});

  final String message;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const Icon(
            Icons.error_outline_rounded,
            color: Colors.orangeAccent,
            size: 46,
          ),
          const SizedBox(height: 12),
          const Text(
            'تعذر تشغيل رابط الوسائط داخل مشغّل أرام',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white60, fontSize: 11),
          ),
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back),
            label: const Text('العودة للتفاصيل'),
          ),
        ],
      ),
    ),
  );
}
