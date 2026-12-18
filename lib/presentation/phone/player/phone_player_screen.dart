import 'dart:async';

import 'package:chewie/chewie.dart';
import 'package:just_audio/just_audio.dart' hide PlayerState;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/models.dart';
import '../../../state/pairing_providers.dart';
import '../../../state/providers.dart';
import '../../widgets/common_widgets.dart';
import '../../../services/commentary/anis_fm_service.dart';
import '../../../services/commentary/fox_fm_service.dart';
import '../../../services/commentary/external_commentary_playback_options.dart';
import '../../../services/iptv/aram_hls_endpoint.dart';
import '../../../services/live/live_stream_playback_hints.dart';
import '../../../services/vip/vip_stream_headers.dart';

class PhonePlayerScreen extends ConsumerStatefulWidget {
  const PhonePlayerScreen({super.key, required this.initialChannelId});
  final String initialChannelId;

  @override
  ConsumerState<PhonePlayerScreen> createState() => _PhonePlayerScreenState();
}

class _PhonePlayerScreenState extends ConsumerState<PhonePlayerScreen> {
  VideoPlayerController? _videoController;
  ChewieController? _chewieController;
  Timer? _sleepTicker;
  bool _showZapping = false;
  bool _isFullscreen = false;
  bool _fullscreenCover = true;
  String? _playerError;
  int _loadToken = 0;

  final AudioPlayer _commentaryPlayer = AudioPlayer();
  List<AnisFmTrack> _commentaryTracks = AnisFmService.bundledTracks;
  int? _selectedCommentaryTrack = 1;
  final List<FoxFmTrack> _foxFmTracks = FoxFmService.tracks;
  String? _selectedFoxFmTrackId = FoxFmService.tracks.first.id;
  String _selectedCommentarySource =
      AnisFmService.bundledTracks.length == AnisFmService.trackCount
      ? 'anis'
      : 'fox';
  bool _commentaryEnabled = false;
  double? _previousVideoVolume;
  int _commentaryOperation = 0;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    ref
        .read(playerControllerProvider.notifier)
        .playChannel(widget.initialChannelId);
    _loadChannel(widget.initialChannelId);
  }

  Future<void> _loadChannel(String channelId) async {
    final channel = ref.read(channelRepoProvider).getById(channelId);
    if (channel == null) return;
    final token = ++_loadToken;

    await _stopCommentary(restoreVideoVolume: true);
    _chewieController?.dispose();
    await _videoController?.dispose();
    _chewieController = null;
    _videoController = null;
    if (mounted) setState(() => _playerError = null);

    final forcedHls = LiveStreamPlaybackHints.forceHlsForChannel(channel.id);
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(channel.streamUrl),
      formatHint: (forcedHls ?? isAramHlsServerUrl(channel.streamUrl))
          ? VideoFormat.hls
          : null,
      httpHeaders: VipStreamHeaders.forChannel(
        channel.id,
        fallbackUserAgent: channel.userAgent,
      ),
      videoPlayerOptions: externalCommentaryVideoPlayerOptions,
    );
    _videoController = controller;
    ref.read(playerControllerProvider.notifier).markBuffering(true);

    try {
      await controller.initialize().timeout(const Duration(seconds: 20));
      if (token != _loadToken || !mounted) return;
      final size = controller.value.size;
      ref
          .read(playerControllerProvider.notifier)
          .updateTechInfo(
            resolution: '${size.width.toInt()}×${size.height.toInt()}',
            bitrate: 0,
          );

      _chewieController = ChewieController(
        videoPlayerController: controller,
        autoPlay: true,
        looping: true,
        showControls: false, // نستخدم تحكمات مخصصة فوق الفيديو
        aspectRatio: controller.value.aspectRatio,
      );
      await controller.play();

      ref.read(playerControllerProvider.notifier).markBuffering(false);
      ref.read(playerControllerProvider.notifier).playChannel(channelId);
      if (mounted) setState(() {});
    } catch (error) {
      debugPrint('AramTv playback failed (${error.runtimeType}).');
      await controller.dispose();
      if (token != _loadToken || !mounted) return;
      ref.read(playerControllerProvider.notifier).markBuffering(false);
      setState(
        () => _playerError =
            'تعذر تشغيل القناة حالياً. تحقق من الاتصال ثم حاول مجدداً.',
      );
    }

    // إن كان الهاتف مرتبطاً بتلفاز، أعلم التلفاز بالقناة الحالية ليتزامن
    // (في حال كان وضع "مرآة" مفعّلاً من المستخدم) — هنا نكتفي بإتاحة الزر
    // اليدوي "بث إلى التلفاز" بدل المزامنة التلقائية الكاملة لكل تنقل.
  }

  @override
  void dispose() {
    // Do not restore a stale TextField focus when exiting the channel player.
    FocusManager.instance.primaryFocus?.unfocus();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    WakelockPlus.disable();
    _sleepTicker?.cancel();
    unawaited(_commentaryPlayer.dispose());
    _chewieController?.dispose();
    _videoController?.dispose();
    super.dispose();
  }

  Future<void> _stopCommentary({bool restoreVideoVolume = true}) async {
    ++_commentaryOperation;
    _commentaryEnabled = false;

    try {
      await _commentaryPlayer.stop();
    } catch (_) {}

    final previousVolume = _previousVideoVolume;
    _previousVideoVolume = null;

    final video = _videoController;
    if (restoreVideoVolume &&
        previousVolume != null &&
        video != null &&
        video.value.isInitialized) {
      try {
        await video.setVolume(previousVolume);
      } catch (_) {}
    }

    if (mounted) {
      setState(() => _commentaryEnabled = false);
    }
  }

  Future<void> _handleCommentaryPlaybackFailure({
    required int operation,
    required VideoPlayerController video,
    required double previousVolume,
  }) async {
    if (!mounted || operation != _commentaryOperation) return;

    try {
      await _commentaryPlayer.stop();
    } catch (_) {}

    if (!mounted || operation != _commentaryOperation) return;

    if (video.value.isInitialized) {
      try {
        await video.setVolume(previousVolume);
      } catch (_) {}
    }

    if (!mounted || operation != _commentaryOperation) return;

    _previousVideoVolume = null;
    _commentaryEnabled = false;
    setState(() {});
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('تعذر تشغيل التعليق. عاد صوت القناة الأصلي.'),
      ),
    );
  }

  void _resumeCommentarySafely() {
    final video = _videoController;
    final previousVolume = _previousVideoVolume;

    if (!_commentaryEnabled || video == null || previousVolume == null) {
      return;
    }

    final operation = _commentaryOperation;
    unawaited(
      _commentaryPlayer.play().catchError(
        (Object _) => _handleCommentaryPlaybackFailure(
          operation: operation,
          video: video,
          previousVolume: previousVolume,
        ),
      ),
    );
  }

  void _pauseCommentarySafely() {
    if (!_commentaryEnabled) return;
    unawaited(_commentaryPlayer.pause().catchError((Object _) {}));
  }

  Future<void> _setCommentaryTrack(int number) async {
    final matches = _commentaryTracks.where((track) => track.number == number);
    if (matches.isEmpty) return;

    final video = _videoController;
    if (video == null || !video.value.isInitialized) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتظر حتى يبدأ تشغيل المباراة.')),
      );
      return;
    }

    final videoWasPlaying = video.value.isPlaying;
    final operation = ++_commentaryOperation;
    final wasEnabled = _commentaryEnabled;
    final oldVolume = _previousVideoVolume ?? video.value.volume;

    try {
      if (wasEnabled) {
        await _commentaryPlayer.stop();
      }

      _previousVideoVolume = oldVolume;
      await video.setVolume(0);
      await _commentaryPlayer.setUrl(matches.first.url);

      if (!mounted || operation != _commentaryOperation) return;

      _selectedCommentaryTrack = number;
      _selectedCommentarySource = 'anis';
      _commentaryEnabled = true;
      setState(() {});

      unawaited(
        _commentaryPlayer.play().catchError(
          (Object _) => _handleCommentaryPlaybackFailure(
            operation: operation,
            video: video,
            previousVolume: oldVolume,
          ),
        ),
      );

      // Defensive recovery: if the native player still reports an unexpected
      // pause during audio startup, resume only when video was already playing
      // and this same commentary operation is still active.
      if (videoWasPlaying) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (mounted &&
            operation == _commentaryOperation &&
            video.value.isInitialized &&
            !video.value.isPlaying) {
          await video.play();
        }
      }
    } catch (_) {
      if (!mounted || operation != _commentaryOperation) return;
      try {
        await _commentaryPlayer.stop();
      } catch (_) {}

      if (video.value.isInitialized) {
        try {
          await video.setVolume(oldVolume);
        } catch (_) {}
      }

      _previousVideoVolume = null;
      _commentaryEnabled = false;

      if (mounted && operation == _commentaryOperation) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر تشغيل مسار التعليق. تحقق من صلاحية القائمة والاتصال.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _setFoxFmTrack(String id) async {
    final matches = _foxFmTracks.where((track) => track.id == id);
    if (matches.isEmpty) return;

    final video = _videoController;
    if (video == null || !video.value.isInitialized) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('انتظر حتى يبدأ تشغيل القناة.')),
      );
      return;
    }

    final videoWasPlaying = video.value.isPlaying;
    final operation = ++_commentaryOperation;
    final wasEnabled = _commentaryEnabled;
    final oldVolume = _previousVideoVolume ?? video.value.volume;

    try {
      if (wasEnabled) await _commentaryPlayer.stop();
      _previousVideoVolume = oldVolume;
      await video.setVolume(0);
      await _commentaryPlayer.setUrl(matches.first.url);
      if (!mounted || operation != _commentaryOperation) return;

      _selectedFoxFmTrackId = id;
      _selectedCommentarySource = 'fox';
      _commentaryEnabled = true;
      setState(() {});
      unawaited(
        _commentaryPlayer.play().catchError(
          (Object _) => _handleCommentaryPlaybackFailure(
            operation: operation,
            video: video,
            previousVolume: oldVolume,
          ),
        ),
      );

      if (videoWasPlaying) {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        if (mounted &&
            operation == _commentaryOperation &&
            video.value.isInitialized &&
            !video.value.isPlaying) {
          await video.play();
        }
      }
    } catch (_) {
      if (!mounted || operation != _commentaryOperation) return;
      try {
        await _commentaryPlayer.stop();
      } catch (_) {}
      if (video.value.isInitialized) {
        try {
          await video.setVolume(oldVolume);
        } catch (_) {}
      }
      _previousVideoVolume = null;
      _commentaryEnabled = false;
      if (mounted && operation == _commentaryOperation) {
        setState(() {});
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذر تشغيل صوتية FoX FM. عاد صوت القناة الأصلي.'),
          ),
        );
      }
    }
  }

  Future<void> _toggleCommentary(bool enabled) async {
    if (!enabled) {
      await _stopCommentary();
      return;
    }

    if (_selectedCommentarySource == 'fox') {
      await _setFoxFmTrack(
        _selectedFoxFmTrackId ?? FoxFmService.tracks.first.id,
      );
      return;
    }

    final number =
        _selectedCommentaryTrack ??
        (_commentaryTracks.isNotEmpty ? _commentaryTracks.first.number : null);
    if (number == null ||
        !_commentaryTracks.any((track) => track.number == number)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('مسارات التعليق المدمجة غير متاحة في هذا الإصدار.'),
        ),
      );
      return;
    }
    await _setCommentaryTrack(number);
  }

  Future<void> _chooseCommentaryTrack(int number) async {
    if (!_commentaryTracks.any((track) => track.number == number)) return;

    if (mounted) {
      setState(() {
        _selectedCommentaryTrack = number;
        _selectedCommentarySource = 'anis';
      });
    }
    if (_commentaryEnabled) await _setCommentaryTrack(number);
  }

  Future<void> _chooseFoxFmTrack(String id) async {
    if (!_foxFmTracks.any((track) => track.id == id)) return;

    if (mounted) {
      setState(() {
        _selectedFoxFmTrackId = id;
        _selectedCommentarySource = 'fox';
      });
    }
    if (_commentaryEnabled) await _setFoxFmTrack(id);
  }

  void _castCurrentToTv() {
    final playerState = ref.read(playerControllerProvider);
    final channelId = playerState.currentChannelId;
    if (channelId == null) return;
    final channel = ref.read(channelRepoProvider).getById(channelId);
    if (channel == null) return;
    ref
        .read(phonePairingClientProvider)
        .sendOpenChannel(
          channelId,
          channel: {
            'id': channel.id,
            'name': channel.name,
            'transponderId': channel.transponderId,
            'category': channel.category.name,
            'streamUrl': channel.streamUrl,
            'logoUrl': channel.logoUrl,
            'epgChannelId': channel.epgChannelId,
            'isFavorite': channel.isFavorite,
            'userAgent': channel.userAgent,
            'sortOrder': channel.sortOrder,
          },
        );
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم إرسال القناة إلى التلفاز')),
    );
  }

  Future<void> _openQuickSettings() async {
    if (!mounted) return;

    try {
      // افتح الإعدادات كمسار مستقل بدلاً من ModalBottomSheet الذي فشل وقت التشغيل.
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          fullscreenDialog: true,
          builder: (settingsRouteContext) => Scaffold(
            backgroundColor: AppColors.backgroundPanel,
            appBar: AppBar(
              backgroundColor: AppColors.backgroundPanel,
              title: const Text('إعدادات البث والتعليق العربي'),
              leading: IconButton(
                tooltip: 'رجوع',
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => Navigator.of(settingsRouteContext).pop(),
              ),
            ),
            body: SafeArea(
              child: StatefulBuilder(
                builder: (settingsContext, settingsSetState) =>
                    _QuickSettingsSheet(
                      commentaryTracks: _commentaryTracks,
                      selectedCommentaryTrack: _selectedCommentaryTrack,
                      foxFmTracks: _foxFmTracks,
                      selectedFoxFmTrackId: _selectedFoxFmTrackId,
                      selectedCommentarySource: _selectedCommentarySource,
                      commentaryEnabled: _commentaryEnabled,
                      onCommentaryToggle: (enabled) async {
                        await _toggleCommentary(enabled);
                        if (settingsContext.mounted) settingsSetState(() {});
                      },
                      onCommentaryTrackSelected: (number) async {
                        await _chooseCommentaryTrack(number);
                        if (settingsContext.mounted) settingsSetState(() {});
                      },
                      onFoxFmTrackSelected: (id) async {
                        await _chooseFoxFmTrack(id);
                        if (settingsContext.mounted) settingsSetState(() {});
                      },
                      onAspect: (mode) {
                        ref
                            .read(playerControllerProvider.notifier)
                            .setAspect(mode);
                        Navigator.of(settingsContext).pop();
                      },
                      onSubtitles: () {
                        ref
                            .read(playerControllerProvider.notifier)
                            .toggleSubtitles();
                        settingsSetState(() {});
                      },
                      onSleepTimer: (duration) {
                        ref
                            .read(playerControllerProvider.notifier)
                            .setSleepTimer(duration);
                        _armSleepTimer(duration);
                        Navigator.of(settingsContext).pop();
                      },
                    ),
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      debugPrint('ARAM_TV_QUICK_SETTINGS_ERROR: ${error.runtimeType}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('تعذّر فتح الإعدادات حالياً.'),
            duration: Duration(seconds: 4),
          ),
        );
      }
    }
  }

  void _armSleepTimer(Duration d) {
    _sleepTicker?.cancel();
    _sleepTicker = Timer(d, () {
      _videoController?.pause();
      if (_commentaryEnabled) {
        _pauseCommentarySafely();
      }
      ref.read(playerControllerProvider.notifier).togglePlayPause();
    });
  }

  Future<void> _setFullscreen(bool enabled) async {
    if (enabled) {
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    }
    if (mounted) setState(() => _isFullscreen = enabled);
  }

  Widget _buildFullscreenPlayer(PlayerState playerState, Channel? channel) {
    final controller = _videoController;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_playerError != null)
          _PlayerErrorPanel(
            message: _playerError!,
            onRetry: () => _loadChannel(channel?.id ?? widget.initialChannelId),
          )
        else if (controller != null && controller.value.isInitialized)
          FittedBox(
            fit: _fullscreenCover ? BoxFit.cover : BoxFit.contain,
            child: SizedBox(
              width: controller.value.size.width,
              height: controller.value.size.height,
              child: VideoPlayer(controller),
            ),
          )
        else
          const ColoredBox(color: Colors.black),
        PositionedDirectional(
          top: 8,
          end: 8,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: _fullscreenCover
                    ? 'احتواء الصورة كاملة'
                    : 'ملء الشاشة وقص الحواف',
                icon: Icon(
                  _fullscreenCover ? Icons.fit_screen : Icons.zoom_out_map,
                  color: Colors.white,
                  size: 28,
                ),
                onPressed: () {
                  setState(() {
                    _fullscreenCover = !_fullscreenCover;
                  });
                },
              ),
              IconButton(
                tooltip: 'إنهاء ملء الشاشة',
                icon: const Icon(
                  Icons.close_fullscreen,
                  color: Colors.white,
                  size: 30,
                ),
                onPressed: () => _setFullscreen(false),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(playerControllerProvider);
    final channel = ref
        .watch(channelRepoProvider)
        .getById(playerState.currentChannelId ?? '');
    final allChannels = ref.watch(allChannelsProvider);
    final epgRepo = ref.watch(epgRepoProvider);
    final now = epgRepo.currentFor(channel?.id ?? '');
    final next = epgRepo.nextFor(channel?.id ?? '');

    if (_isFullscreen) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: _buildFullscreenPlayer(playerState, channel),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_playerError != null)
                    _PlayerErrorPanel(
                      message: _playerError!,
                      onRetry: () =>
                          _loadChannel(channel?.id ?? widget.initialChannelId),
                    )
                  else if (_chewieController != null)
                    FittedBox(
                      fit: _fitFor(playerState.aspectMode),
                      child: SizedBox(
                        width: _videoController!.value.size.width,
                        height: _videoController!.value.size.height,
                        child: Chewie(controller: _chewieController!),
                      ),
                    )
                  else
                    const ColoredBox(color: Colors.black),
                  PositionedDirectional(
                    top: 8,
                    start: 8,
                    child: IconButton(
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  PositionedDirectional(
                    top: 8,
                    end: 8,
                    child: Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.cast, color: Colors.white),
                          onPressed: _castCurrentToTv,
                        ),
                        IconButton(
                          icon: const Icon(
                            Icons.fullscreen,
                            color: Colors.white,
                          ),
                          tooltip: 'ملء الشاشة بالعرض',
                          onPressed: () => _setFullscreen(true),
                        ),
                        IconButton(
                          tooltip: 'إعدادات البث والتعليق العربي',
                          icon: const Icon(Icons.tune, color: Colors.white),
                          onPressed: () => unawaited(_openQuickSettings()),
                        ),
                      ],
                    ),
                  ),
                  PositionedDirectional(
                    bottom: 8,
                    start: 8,
                    end: 8,
                    child: Row(
                      children: [
                        IconButton(
                          icon: Icon(
                            playerState.isPlaying
                                ? Icons.pause_circle
                                : Icons.play_circle,
                            color: Colors.white,
                            size: 34,
                          ),
                          onPressed: () {
                            ref
                                .read(playerControllerProvider.notifier)
                                .togglePlayPause();
                            if (playerState.isPlaying) {
                              _videoController?.pause();
                              if (_commentaryEnabled) {
                                _pauseCommentarySafely();
                              }
                            } else {
                              _videoController?.play();
                              if (_commentaryEnabled) {
                                _resumeCommentarySafely();
                              }
                            }
                          },
                        ),
                        const Spacer(),
                        Text(
                          playerState.resolutionLabel,
                          style: AppTypography.tabularNumbers(
                            size: 11,
                            color: Colors.white70,
                          ),
                        ),
                        const SizedBox(width: 10),
                        IconButton(
                          icon: Icon(
                            _showZapping
                                ? Icons.live_tv
                                : Icons.live_tv_outlined,
                            color: Colors.white,
                          ),
                          onPressed: () =>
                              setState(() => _showZapping = !_showZapping),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              child: NowNextBar(
                nowTitle: now?.title,
                nextTitle: next?.title,
                progress: now?.progressAt(DateTime.now()),
              ),
            ),
            if (_showZapping) ...[
              const SizedBox(height: 10),
              Expanded(
                child: ZappingBar(
                  channels: allChannels,
                  currentChannelId: channel?.id,
                  onSelect: _loadChannel,
                ),
              ),
            ] else
              const Spacer(),
          ],
        ),
      ),
    );
  }

  BoxFit _fitFor(AspectMode mode) {
    switch (mode) {
      case AspectMode.fill:
        return BoxFit.fill;
      case AspectMode.fit:
        return BoxFit.contain;
      case AspectMode.zoom:
        return BoxFit.cover;
      case AspectMode.ratio16x9:
      case AspectMode.ratio4x3:
        return BoxFit.contain;
    }
  }
}

class _PlayerErrorPanel extends StatelessWidget {
  const _PlayerErrorPanel({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              color: Colors.white70,
              size: 42,
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, height: 1.5),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickSettingsSheet extends StatelessWidget {
  const _QuickSettingsSheet({
    required this.onAspect,
    required this.onSubtitles,
    required this.onSleepTimer,
    required this.commentaryTracks,
    required this.selectedCommentaryTrack,
    required this.commentaryEnabled,
    required this.onCommentaryToggle,
    required this.onCommentaryTrackSelected,
    required this.foxFmTracks,
    required this.selectedFoxFmTrackId,
    required this.selectedCommentarySource,
    required this.onFoxFmTrackSelected,
  });

  final ValueChanged<AspectMode> onAspect;
  final VoidCallback onSubtitles;
  final ValueChanged<Duration> onSleepTimer;
  final List<AnisFmTrack> commentaryTracks;
  final int? selectedCommentaryTrack;
  final bool commentaryEnabled;
  final ValueChanged<bool> onCommentaryToggle;
  final ValueChanged<int> onCommentaryTrackSelected;
  final List<FoxFmTrack> foxFmTracks;
  final String? selectedFoxFmTrackId;
  final String selectedCommentarySource;
  final ValueChanged<String> onFoxFmTrackSelected;

  @override
  Widget build(BuildContext context) {
    final hasTracks = commentaryTracks.length == AnisFmService.trackCount;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'التعليق العربي – Anis FM',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.graphic_eq,
                    color: commentaryEnabled
                        ? AppColors.accentPrimary
                        : AppColors.textMuted,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                hasTracks
                    ? 'اختر مسار التعليق الخاص بالمباراة'
                    : 'مسارات التعليق المدمجة غير متاحة في هذا الإصدار.',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 10),
              if (hasTracks) ...[
                const Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    'مسارات أنيس FM',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: commentaryTracks.map((track) {
                    final selected =
                        selectedCommentarySource == 'anis' &&
                        selectedCommentaryTrack == track.number;
                    return ChoiceChip(
                      label: Text('تعليق أنيس ${track.number}'),
                      selected: selected,
                      onSelected: (_) =>
                          onCommentaryTrackSelected(track.number),
                      selectedColor: AppColors.accentPrimary.withOpacity(0.22),
                      backgroundColor: AppColors.backgroundElevated,
                      labelStyle: TextStyle(
                        color: selected
                            ? AppColors.accentPrimary
                            : AppColors.textPrimary,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w400,
                      ),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 16),
              const Divider(color: AppColors.textMuted),
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  'FoX FM — للإنترنت البطيء',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'ملاحظة: هذه الصوتيات مخصصة للإنترنت البطيء لتخفيف استهلاك البيانات. قد يختلف الاستقرار حسب مصدر البث.',
                style: TextStyle(
                  color: Colors.orangeAccent,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              for (final group in FoxFmService.groups) ...[
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      group,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: foxFmTracks
                      .where((track) => track.group == group)
                      .map((track) {
                        final selected =
                            selectedCommentarySource == 'fox' &&
                            selectedFoxFmTrackId == track.id;
                        return ChoiceChip(
                          label: Text(track.name),
                          selected: selected,
                          onSelected: (_) => onFoxFmTrackSelected(track.id),
                          selectedColor: AppColors.accentPrimary.withOpacity(
                            0.22,
                          ),
                          backgroundColor: AppColors.backgroundElevated,
                          labelStyle: TextStyle(
                            color: selected
                                ? AppColors.accentPrimary
                                : AppColors.textPrimary,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w400,
                          ),
                        );
                      })
                      .toList(),
                ),
                const SizedBox(height: 10),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: AppColors.accentPrimary,
                title: const Text(
                  'تشغيل التعليق الخارجي',
                  style: TextStyle(color: AppColors.textPrimary),
                ),
                subtitle: Text(
                  commentaryEnabled
                      ? 'التعليق يعمل وصوت القناة مكتوم'
                      : 'صوت القناة الأصلي يعمل',
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                  ),
                ),
                value: commentaryEnabled,
                onChanged: onCommentaryToggle,
              ),
              const SizedBox(height: 20),
              const Divider(color: AppColors.textMuted),
              const Text(
                'أبعاد الشاشة',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  _chip('ملء الشاشة', () => onAspect(AspectMode.fill)),
                  _chip('احتواء', () => onAspect(AspectMode.fit)),
                  _chip('16:9', () => onAspect(AspectMode.ratio16x9)),
                  _chip('4:3', () => onAspect(AspectMode.ratio4x3)),
                  _chip('تكبير', () => onAspect(AspectMode.zoom)),
                ],
              ),
              const SizedBox(height: 12),
              const Divider(color: AppColors.textMuted),
              const Text(
                'مؤقت النوم',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  _chip(
                    '15 دقيقة',
                    () => onSleepTimer(const Duration(minutes: 15)),
                  ),
                  _chip(
                    '30 دقيقة',
                    () => onSleepTimer(const Duration(minutes: 30)),
                  ),
                  _chip(
                    '45 دقيقة',
                    () => onSleepTimer(const Duration(minutes: 45)),
                  ),
                  _chip(
                    '60 دقيقة',
                    () => onSleepTimer(const Duration(minutes: 60)),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: AppColors.accentPrimary,
                title: const Text(
                  'الترجمة',
                  style: TextStyle(color: AppColors.textPrimary),
                ),
                value: false,
                onChanged: (_) => onSubtitles(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, VoidCallback onTap) {
    return ActionChip(
      label: Text(label),
      backgroundColor: AppColors.backgroundElevated,
      labelStyle: const TextStyle(color: AppColors.textPrimary, fontSize: 12),
      onPressed: onTap,
    );
  }
}
