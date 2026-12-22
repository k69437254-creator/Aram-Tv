import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_library_service.dart';
import '../../services/cinema/cinema_catalog_connectors.dart';
import '../../services/cinema/cinema_playback_policy.dart';

class CinemaPlayerScreen extends StatefulWidget {
  const CinemaPlayerScreen({
    super.key,
    required this.title,
    this.streamUrl,
    this.streamFormat,
    this.streamQuality,
    this.headers = const <String, String>{},
    this.fallbackUrls = const <String>[],
    this.fallbackSources = const <CinemaStreamSource>[],
    this.file,
    this.resumeKey,
    this.externalSubtitleUrl,
    this.externalSubtitleHeaders = const <String, String>{},
    this.skipIntroStartMilliseconds,
    this.skipIntroEndMilliseconds,
    this.onPlaybackFailure,
  }) : assert(streamUrl != null || file != null);

  final String title;
  final String? streamUrl;
  final CinemaStreamFormat? streamFormat;
  final int? streamQuality;
  final Map<String, String> headers;
  final List<String> fallbackUrls;
  final List<CinemaStreamSource> fallbackSources;
  final File? file;
  final String? resumeKey;

  /// Optional VTT/SRT track supplied by an integrated provider.
  /// Existing Cinema sources remain unchanged when this is null.
  final String? externalSubtitleUrl;
  final Map<String, String> externalSubtitleHeaders;
  /// Intro boundaries are only used when explicitly exposed by the source page.
  final int? skipIntroStartMilliseconds;
  final int? skipIntroEndMilliseconds;

  /// Reopens the independent extraction paths after every candidate failed
  /// real player initialization. Returns every recovered source so the
  /// player can try each one, not just a single WebView result.
  final Future<List<CinemaStreamSource>> Function(
    BuildContext context,
    Map<String, String> initialHeaders,
    Set<String> attemptedUrls,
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
  Timer? _externalSubtitleTimer;
  Timer? _skipIntroTimer;
  bool _skipIntroPerformed = false;
  Timer? _hideTimer;
  List<_ExternalSubtitleCue> _externalSubtitleCues =
      const <_ExternalSubtitleCue>[];
  String _currentExternalSubtitle = '';
  Timer? _seekIndicatorTimer;
  List<_CinemaPlaybackCandidate> _candidates =
      const <_CinemaPlaybackCandidate>[];
  _CinemaPlaybackCandidate? _activeCandidate;
  int _doubleTapSeekSeconds = 0;
  bool _enhancePicture = true;
  bool _switchingQuality = false;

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
    final primaries = <_CinemaPlaybackCandidate>[];
    final protocolFallbacks = <_CinemaPlaybackCandidate>[];
    final seen = <String>{};

    void add(
      List<_CinemaPlaybackCandidate> target,
      String rawUrl,
      Map<String, String> headers,
      String label,
      CinemaStreamFormat? format,
      int? quality,
    ) {
      final url = rawUrl.trim();
      if (url.isEmpty) return;
      // لا إعلانات في المشغّل: المحتوى الحقيقي فقط مرشح للتشغيل.
      if (isCinemaAdStream(label, url)) return;
      // The same URL with different Cookie/User-Agent/Authorization headers
      // is a different candidate; only exact request duplicates are dropped.
      if (!seen.add(cinemaCandidateDedupeKey(url, headers))) return;
      target.add(
        _CinemaPlaybackCandidate(
          url: url,
          headers: headers,
          label: label,
          format: format,
          quality: quality,
        ),
      );
    }

    final selectedUrl = widget.streamUrl;
    if (selectedUrl != null) {
      add(primaries, selectedUrl, widget.headers, widget.title,
          widget.streamFormat, widget.streamQuality);
      for (final url in widget.fallbackUrls) {
        add(
            protocolFallbacks,
            url,
            widget.headers,
            '${widget.title} (بديل البروتوكول)',
            widget.streamFormat,
            widget.streamQuality);
      }
    }
    for (final source in widget.fallbackSources) {
      add(primaries, source.url, source.headers, source.name, source.format,
          source.quality);
      for (final url in source.fallbackUrls) {
        add(protocolFallbacks, url, source.headers,
            '${source.name} (بديل البروتوكول)', source.format, source.quality);
      }
    }

    // Distinct mirrors first, protocol duplicates of the same file last, so
    // an http/https pair cannot crowd out a compatible lower rendition.
    // Candidates that explicitly advertise HEVC/10-bit are tried after
    // AVC/unknown ones: several devices reject HEVC Main10 at 1080p while
    // playing the AVC mirror of the same episode fine.
    final indexed = primaries.asMap().entries.toList()
      ..sort((a, b) => compareCinemaCandidates(
            (
              quality: a.value.quality,
              hevc: cinemaCandidateLooksHevc(a.value.label, a.value.url),
              index: a.key,
            ),
            (
              quality: b.value.quality,
              hevc: cinemaCandidateLooksHevc(b.value.label, b.value.url),
              index: b.key,
            ),
          ));
    final ordered = <_CinemaPlaybackCandidate>[
      ...indexed.map((e) => e.value),
      ...protocolFallbacks,
    ];
    if (ordered.length <= 8) return ordered;

    final selected = ordered.take(8).toList();
    var replaceIndex = selected.length - 1;
    void ensureIncluded(_CinemaPlaybackCandidate? candidate) {
      if (candidate == null || selected.contains(candidate)) return;
      selected[replaceIndex--] = candidate;
    }

    final byQuality = primaries.toList()
      ..sort((a, b) =>
          cinemaQualityRank(b.quality).compareTo(cinemaQualityRank(a.quality)));
    ensureIncluded(byQuality.isEmpty ? null : byQuality.first);
    ensureIncluded(byQuality.isEmpty ? null : byQuality.last);
    final nonHevc = primaries
        .where((c) => !cinemaCandidateLooksHevc(c.label, c.url))
        .toList();
    ensureIncluded(nonHevc.isEmpty ? null : nonHevc.first);
    return selected;
  }

  VideoFormat? _formatHint(_CinemaPlaybackCandidate candidate) {
    if (candidate.format == CinemaStreamFormat.hls) return VideoFormat.hls;
    if (candidate.format == CinemaStreamFormat.dash) return VideoFormat.dash;
    final path = Uri.tryParse(candidate.url)?.path.toLowerCase() ?? '';
    if (path.endsWith('.m3u8') || path.endsWith('.m3u')) return VideoFormat.hls;
    if (path.endsWith('.mpd')) return VideoFormat.dash;
    return null;
  }

  /// For HLS masters, prefer a variant the device decoder can actually
  /// play (AVC at or below 1080p) instead of letting Media3 pick an
  /// unsupported HEVC Main10 rendition. Any fetch/parse failure falls back
  /// to the original master URL unchanged.
  Future<String?> _compatibleHlsVariantUrl(
    _CinemaPlaybackCandidate candidate,
  ) async {
    final uri = Uri.tryParse(candidate.url);
    if (uri == null) return null;
    final path = uri.path.toLowerCase();
    final isHls = candidate.format == CinemaStreamFormat.hls ||
        path.endsWith('.m3u8') ||
        path.endsWith('.m3u');
    if (!isHls) return null;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(uri).timeout(
            const Duration(seconds: 6),
          );
      candidate.headers.forEach((key, value) {
        final lower = key.toLowerCase();
        if (lower == 'host' || lower == 'content-length') return;
        request.headers.set(key, value);
      });
      final response = await request.close().timeout(
            const Duration(seconds: 6),
          );
      if (response.statusCode < 200 || response.statusCode >= 400) {
        await response.drain<void>().catchError((_) {});
        return null;
      }
      final buffer = StringBuffer();
      await for (final chunk in response.transform(utf8.decoder)) {
        buffer.write(chunk);
        if (buffer.length > 262144) break;
      }
      return chooseCompatibleHlsVariant(buffer.toString(), uri);
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _initializePlayer() async {
    Object? lastError;
    final attempted = <String>[];
    final attemptedUrls = <String>{};
    final failureKinds = <CinemaPlaybackFailureKind>[];
    final file = widget.file;
    final candidates =
        file == null ? _playbackCandidates() : <_CinemaPlaybackCandidate>[];
    _candidates = candidates;

    Future<bool> tryCandidate(
      _CinemaPlaybackCandidate candidate, {
      String labelPrefix = '',
    }) async {
      final urls = <String>[];
      final variant = await _compatibleHlsVariantUrl(candidate);
      if (variant != null && variant != candidate.url) urls.add(variant);
      urls.add(candidate.url);
      for (final url in urls) {
        attemptedUrls.add(url);
        VideoPlayerController? controller;
        try {
          controller = VideoPlayerController.networkUrl(
            Uri.parse(url),
            formatHint: _formatHint(candidate),
            httpHeaders: candidate.headers,
          );
          _controller = controller;
          await controller.initialize().timeout(
                const Duration(seconds: 20),
                onTimeout: () => throw TimeoutException(
                    'لم يستجب مصدر الفيديو خلال 20 ثانية.'),
              );
          // إعلان متنكر كمصدر: فيلم/حلقة حقيقية لا تدوم ثواني.
          // أي وسيط أقصر من 45 ثانية إعلان/ترويج يُرفض ويُجرَّب
          // المصدر التالي حتى يظهر المحتوى فقط.
          final mediaDuration = controller.value.duration;
          if (mediaDuration > Duration.zero &&
              mediaDuration < const Duration(seconds: 45)) {
            throw StateError(
                'مصدر إعلاني قصير (${mediaDuration.inSeconds} ثانية) رُفض.');
          }
          _activeCandidate = candidate;
          await _activateController(controller);
          return true;
        } catch (error) {
          lastError = error;
          final kind = classifyCinemaPlaybackError(error);
          failureKinds.add(kind);
          final uri = Uri.tryParse(url);
          attempted.add(
            '$labelPrefix${candidate.label} '
            '(${uri?.scheme ?? '?'}://${uri?.host ?? 'رابط غير صالح'}): '
            '${cinemaPlaybackFailureLabel(kind)}',
          );
          if (identical(_controller, controller)) _controller = null;
          if (controller != null) {
            try {
              await controller.dispose();
            } catch (_) {
              // Continue to the next URL even if Media3 disposal also fails.
            }
          }
          if (mounted) setState(() => _ready = false);
          // A decoder rejection of the compatible variant will not be fixed
          // by the higher master rendition of the same stream.
          if (kind == CinemaPlaybackFailureKind.unsupportedCodec &&
              urls.length > 1 &&
              url == urls.first) {
            break;
          }
        }
      }
      return false;
    }

    if (file != null) {
      VideoPlayerController? controller;
      try {
        controller = VideoPlayerController.file(file);
        _controller = controller;
        await controller.initialize().timeout(
              const Duration(seconds: 20),
              onTimeout: () => throw TimeoutException(
                  'لم يستجب الملف المحلي خلال 20 ثانية.'),
            );
        await _activateController(controller);
        return;
      } catch (error) {
        lastError = error;
        final kind = classifyCinemaPlaybackError(error);
        failureKinds.add(kind);
        attempted.add('الملف المحلي: ${cinemaPlaybackFailureLabel(kind)}');
        if (identical(_controller, controller)) _controller = null;
        try {
          await controller?.dispose();
        } catch (_) {}
      }
    } else {
      for (final candidate in candidates) {
        if (await tryCandidate(candidate)) return;
        if (!mounted) return;
      }
    }

    // Every extracted candidate failed real initialization (for example the
    // only link was HEVC Main10 the decoder rejects). Reopen the independent
    // extraction paths and try every recovered source, not just one.
    final internalFallback = widget.onPlaybackFailure;
    if (internalFallback != null && mounted && file == null) {
      try {
        final inheritedHeaders = candidates.isNotEmpty
            ? candidates.first.headers
            : const <String, String>{};
        final recovered = await internalFallback(
          context,
          inheritedHeaders,
          attemptedUrls,
        );
        if (!mounted) return;
        if (recovered.isEmpty) {
          attempted.add('مسارات الاستخراج البديلة: لم تُرجع وسيطًا جديدًا.');
        }
        for (final source in recovered) {
          final recoveredCandidates = <_CinemaPlaybackCandidate>[
            _CinemaPlaybackCandidate(
              url: source.url,
              headers: source.headers,
              label: source.name,
              format: source.format,
              quality: source.quality,
            ),
            for (final url in source.fallbackUrls)
              _CinemaPlaybackCandidate(
                url: url,
                headers: source.headers,
                label: '${source.name} (بديل البروتوكول)',
                format: source.format,
                quality: source.quality,
              ),
          ];
          for (final candidate in recoveredCandidates) {
            if (attemptedUrls.contains(candidate.url)) continue;
            if (await tryCandidate(candidate, labelPrefix: 'بديل: ')) return;
            if (!mounted) return;
          }
        }
      } catch (error) {
        lastError = error;
        attempted.add('مسارات الاستخراج البديلة: $error');
        if (mounted) setState(() => _ready = false);
      }
    }

    if (!mounted) return;
    final summary = attempted.take(10).join('؛ ');
    final allUnsupportedCodec = failureKinds.isNotEmpty &&
        failureKinds.every(
          (kind) => kind == CinemaPlaybackFailureKind.unsupportedCodec,
        );
    setState(
      () => _error = StateError(
        allUnsupportedCodec
            ? 'جهازك لا يدعم ترميز الفيديو الذي وفره المصدر '
                '(مثل HEVC 10-bit بدقة عالية)، ولم يوفر المصدر نسخة '
                'متوافقة يمكن تشغيلها. المحاولات: $summary. '
                'آخر خطأ من المشغّل: $lastError'
            : 'فشل تشغيل جميع الروابط بعد اختبار تهيئتها فعليًا. '
                'المحاولات: $summary. آخر خطأ من المشغّل: $lastError',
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
    unawaited(_loadExternalSubtitle());
    _startIntroSkipMonitoring();
  }

  void _startIntroSkipMonitoring() {
    final startMs = widget.skipIntroStartMilliseconds;
    final endMs = widget.skipIntroEndMilliseconds;
    if (startMs == null || endMs == null || startMs < 0 || endMs <= startMs) {
      return;
    }
    _skipIntroTimer?.cancel();
    _skipIntroPerformed = false;
    _skipIntroTimer = Timer.periodic(const Duration(milliseconds: 250), (timer) async {
      final controller = _controller;
      if (!mounted || controller == null || !controller.value.isInitialized) return;
      final position = controller.value.position.inMilliseconds;
      if (position >= endMs) {
        _skipIntroPerformed = true;
        timer.cancel();
        return;
      }
      if (!_skipIntroPerformed && position >= startMs && position < endMs) {
        _skipIntroPerformed = true;
        timer.cancel();
        try {
          await controller.seekTo(Duration(milliseconds: endMs));
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('تم تجاوز المقدمة'),
                duration: Duration(seconds: 2),
              ),
            );
          }
        } catch (error) {
          debugPrint('Aram intro skip failed: $error');
        }
      }
    });
  }

  Future<void> _loadExternalSubtitle() async {
    final rawUrl = widget.externalSubtitleUrl;
    if (rawUrl == null || rawUrl.trim().isEmpty) return;
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final request = await client.getUrl(uri).timeout(
        const Duration(seconds: 6),
      );
      widget.externalSubtitleHeaders.forEach((key, value) {
        final lower = key.toLowerCase();
        if (lower == 'host' || lower == 'content-length') return;
        request.headers.set(key, value);
      });
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>().catchError((_) {});
        return;
      }
      final rawText = await response.transform(utf8.decoder).join().timeout(
        const Duration(seconds: 12),
      );
      final cues = _parseExternalSubtitleCues(rawText);
      if (!mounted || cues.isEmpty) return;
      _externalSubtitleTimer?.cancel();
      setState(() {
        _externalSubtitleCues = cues;
        _currentExternalSubtitle = '';
      });
      _externalSubtitleTimer = Timer.periodic(
        const Duration(milliseconds: 130),
        (_) => _updateExternalSubtitleAtPosition(),
      );
    } catch (error) {
      debugPrint('Aram external subtitle load failed: $error');
    } finally {
      client.close(force: true);
    }
  }

  List<_ExternalSubtitleCue> _parseExternalSubtitleCues(String rawText) {
    final normalized = rawText
        .replaceFirst('﻿', '')
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n');
    final cues = <_ExternalSubtitleCue>[];
    for (final block in normalized.split(RegExp(r'\n[ \t]*\n'))) {
      final lines = block.split('\n');
      final timeIndex = lines.indexWhere((line) => line.contains('-->'));
      if (timeIndex < 0 || timeIndex + 1 >= lines.length) continue;
      final parts = lines[timeIndex].split('-->');
      if (parts.length < 2) continue;
      final start = _parseExternalSubtitleTime(parts[0].trim());
      final endToken = parts[1].trim().split(RegExp(r'\s+')).first;
      final end = _parseExternalSubtitleTime(endToken);
      if (start == null || end == null || end <= start) continue;
      final text = lines
          .skip(timeIndex + 1)
          .join('\n')
          .replaceAll(RegExp(r'<[^>]*>'), '')
          .replaceAll(RegExp(r'\{\\.*?\}'), '')
          .replaceAll('&amp;', '&')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&nbsp;', ' ')
          .trim();
      if (text.isEmpty) continue;
      cues.add(_ExternalSubtitleCue(start: start, end: end, text: text));
    }
    cues.sort((a, b) => a.start.compareTo(b.start));
    return cues;
  }

  Duration? _parseExternalSubtitleTime(String raw) {
    final match = RegExp(
      r'^(?:(\d+):)?(\d{2}):(\d{2})[,.](\d{1,3})$',
    ).firstMatch(raw.trim());
    if (match == null) return null;
    final hours = int.tryParse(match.group(1) ?? '0') ?? 0;
    final minutes = int.tryParse(match.group(2) ?? '0') ?? 0;
    final seconds = int.tryParse(match.group(3) ?? '0') ?? 0;
    final millisText = (match.group(4) ?? '0').padRight(3, '0');
    final milliseconds = int.tryParse(millisText) ?? 0;
    return Duration(
      hours: hours,
      minutes: minutes,
      seconds: seconds,
      milliseconds: milliseconds,
    );
  }

  void _updateExternalSubtitleAtPosition() {
    final controller = _controller;
    if (!mounted || controller == null || _externalSubtitleCues.isEmpty) return;
    final position = controller.value.position;
    var nextText = '';
    for (final cue in _externalSubtitleCues) {
      if (position >= cue.start && position < cue.end) {
        nextText = cue.text;
        break;
      }
      if (cue.start > position) break;
    }
    if (nextText != _currentExternalSubtitle) {
      setState(() => _currentExternalSubtitle = nextText);
    }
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
      duration: controller.value.duration,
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

  /// نقر مزدوج على جانب الشاشة مثل يوتيوب: يمين/يسار تقديم وترجيع
  /// مع تراكم الثواني عند تكرار النقر بنفس الاتجاه.
  void _onDoubleTapDown(TapDownDetails details) {
    final width = MediaQuery.of(context).size.width;
    // الواجهة RTL: الجانب الأيسر تقديم والأيمن ترجيع كيوتيوب العربي.
    final forward = details.globalPosition.dx < width / 2;
    final total = cinemaDoubleTapSeekSeconds(
      previousSeconds: _doubleTapSeekSeconds,
      forward: forward,
    );
    setState(() => _doubleTapSeekSeconds = total);
    unawaited(_seekBy(forward ? 10 : -10));
    _seekIndicatorTimer?.cancel();
    _seekIndicatorTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _doubleTapSeekSeconds = 0);
    });
  }

  Future<void> _switchQuality(_CinemaPlaybackCandidate candidate) async {
    if (_switchingQuality || identical(candidate, _activeCandidate)) return;
    final old = _controller;
    final position = old?.value.position ?? Duration.zero;
    final wasPlaying = old?.value.isPlaying ?? true;
    setState(() => _switchingQuality = true);
    VideoPlayerController? controller;
    try {
      final variant = await _compatibleHlsVariantUrl(candidate);
      controller = VideoPlayerController.networkUrl(
        Uri.parse(variant ?? candidate.url),
        formatHint: _formatHint(candidate),
        httpHeaders: candidate.headers,
      );
      await controller.initialize().timeout(const Duration(seconds: 20));
      await controller.seekTo(position);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _activeCandidate = candidate;
        _ready = true;
        _error = null;
      });
      if (wasPlaying) await controller.play();
      await old?.dispose();
      _scheduleHideControls();
    } catch (_) {
      await controller?.dispose();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('تعذّر التبديل لهذه الجودة، بقي التشغيل الحالي.')),
        );
      }
    } finally {
      if (mounted) setState(() => _switchingQuality = false);
    }
  }

  void _openQualityMenu() {
    final qualities = <int?, _CinemaPlaybackCandidate>{};
    for (final candidate in _candidates) {
      qualities.putIfAbsent(candidate.quality, () => candidate);
    }
    final entries = qualities.entries.toList()
      ..sort((a, b) =>
          cinemaQualityRank(b.key).compareTo(cinemaQualityRank(a.key)));
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF171006),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Text(
                'جودة التشغيل',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'الحالية: ${cinemaQualityLabel(_activeCandidate?.quality)}'
                '${_activeCandidate == null ? '' : ' • ${_activeCandidate!.label}'}',
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              const SizedBox(height: 12),
              if (entries.length <= 1)
                const Text(
                  'المصدر يوفر مساراً واحداً فقط لهذا العمل، وهو الأعلى المتاح منه.',
                  style: TextStyle(color: Colors.white70, height: 1.6),
                )
              else
                for (final entry in entries)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      identical(entry.value, _activeCandidate)
                          ? Icons.check_circle_rounded
                          : Icons.high_quality_rounded,
                      color: AppColors.accentPrimary,
                    ),
                    title: Text(
                      cinemaQualityLabel(entry.key),
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text(
                      entry.value.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white54),
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      unawaited(_switchQuality(entry.value));
                    },
                  ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'تحسين الصورة والحدة',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w800),
                ),
                value: _enhancePicture,
                activeColor: AppColors.accentPrimary,
                onChanged: (value) {
                  setState(() => _enhancePicture = value);
                  Navigator.of(sheetContext).pop();
                },
              ),
            ],
          ),
        ),
      ),
    );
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
    _seekIndicatorTimer?.cancel();
    _hideTimer?.cancel();
    _positionTimer?.cancel();
    _externalSubtitleTimer?.cancel();
    _skipIntroTimer?.cancel();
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
        onDoubleTapDown: _ready ? _onDoubleTapDown : null,
        onDoubleTap: () {},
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
                  child: _enhancePicture
                      ? ColorFiltered(
                          // معالجة عرض: تباين وتشبع خفيفان يرفعان إحساس
                          // الحدة دون ادعاء دقة فوق ما يوفره المصدر.
                          colorFilter: const ColorFilter.matrix(<double>[
                            1.07,
                            0,
                            0,
                            0,
                            -6,
                            0,
                            1.07,
                            0,
                            0,
                            -6,
                            0,
                            0,
                            1.07,
                            0,
                            -6,
                            0,
                            0,
                            0,
                            1,
                            0,
                          ]),
                          child: VideoPlayer(controller),
                        )
                      : VideoPlayer(controller),
                ),
              ),
            if (_currentExternalSubtitle.isNotEmpty)
              Positioned(
                left: 22,
                right: 22,
                bottom: _controlsVisible ? 96 : 28,
                child: IgnorePointer(
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.72),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        _currentExternalSubtitle,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        textDirection: RegExp(r'[\u0600-\u06FF]')
                                .hasMatch(_currentExternalSubtitle)
                            ? TextDirection.rtl
                            : TextDirection.ltr,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          height: 1.24,
                          fontWeight: FontWeight.w500,
                          shadows: <Shadow>[
                            Shadow(color: Colors.black, blurRadius: 3),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (_doubleTapSeekSeconds != 0)
              Positioned.fill(
                child: IgnorePointer(
                  child: Align(
                    alignment: _doubleTapSeekSeconds > 0
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 34),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 16),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.55),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            _doubleTapSeekSeconds > 0
                                ? Icons.fast_forward_rounded
                                : Icons.fast_rewind_rounded,
                            color: Colors.white,
                            size: 34,
                          ),
                          Text(
                            '${_doubleTapSeekSeconds.abs()} ثانية',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (_switchingQuality)
              const Positioned.fill(
                child: IgnorePointer(
                  child: Center(
                    child: CircularProgressIndicator(
                      color: AppColors.accentPrimary,
                    ),
                  ),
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
                              tooltip: 'الجودة',
                              onPressed: _openQualityMenu,
                              icon: const Icon(
                                Icons.high_quality_rounded,
                                color: Colors.white,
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
    this.quality,
  });

  final String url;
  final Map<String, String> headers;
  final String label;
  final CinemaStreamFormat? format;
  final int? quality;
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
                style:
                    TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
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

class _ExternalSubtitleCue {
  const _ExternalSubtitleCue({
    required this.start,
    required this.end,
    required this.text,
  });

  final Duration start;
  final Duration end;
  final String text;
}
