import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:video_player/video_player.dart';

import '../../core/theme/app_theme.dart';
import '../../services/cinema/cinema_library_service.dart';

class CinemaPlayerScreen extends StatefulWidget {
  const CinemaPlayerScreen({
    super.key,
    required this.title,
    this.streamUrl,
    this.headers = const <String, String>{},
    this.file,
    this.resumeKey,
  }) : assert(streamUrl != null || file != null);

  final String title;
  final String? streamUrl;
  final Map<String, String> headers;
  final File? file;
  final String? resumeKey;

  @override
  State<CinemaPlayerScreen> createState() => _CinemaPlayerScreenState();
}

class _CinemaPlayerScreenState extends State<CinemaPlayerScreen> {
  VideoPlayerController? _controller;
  Object? _error;
  bool _ready = false;
  bool _controlsVisible = true;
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

  Future<void> _initializePlayer() async {
    try {
      final file = widget.file;
      final url = widget.streamUrl;
      final controller = file != null
          ? VideoPlayerController.file(file)
          : VideoPlayerController.networkUrl(
              Uri.parse(url!),
              httpHeaders: widget.headers,
            );
      _controller = controller;
      await controller.initialize().timeout(
        const Duration(seconds: 30),
        onTimeout: () => throw TimeoutException(
          'لم يستجب مشغل الفيديو خلال 30 ثانية. قد يتطلب الرابط جلسة أو ترويسات إضافية أو قد انتهت صلاحيته.',
        ),
      );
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
      setState(() => _ready = true);
      await controller.play();
      _positionTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        unawaited(_persistPosition());
      });
      _scheduleHideControls();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error);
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
    if (mounted) Navigator.of(context).pop();
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _positionTimer?.cancel();
    unawaited(_persistPosition());
    unawaited(_controller?.dispose());
    unawaited(
      SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]),
    );
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
            'تعذر تشغيل هذا الرابط داخل مشغّل أرام',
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
