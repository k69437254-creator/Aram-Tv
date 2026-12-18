import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:just_audio/just_audio.dart' hide PlayerState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/theme/app_theme.dart';
import '../../../services/pairing/pairing_models.dart';
import '../../../state/pairing_providers.dart';
import '../../../state/providers.dart';
import '../../widgets/common_widgets.dart';
import '../../../core/utils/tv_focus.dart';
import '../../../services/commentary/anis_fm_service.dart';
import '../../../services/commentary/fox_fm_service.dart';
import '../../../services/commentary/external_commentary_playback_options.dart';
import '../../../services/iptv/aram_hls_endpoint.dart';
import '../../../services/live/live_stream_playback_hints.dart';
import '../../../services/vip/vip_stream_headers.dart';

class TvPlayerScreen extends ConsumerStatefulWidget {
  const TvPlayerScreen({super.key, required this.initialChannelId});
  final String initialChannelId;

  @override
  ConsumerState<TvPlayerScreen> createState() => _TvPlayerScreenState();
}

class _TvPlayerScreenState extends ConsumerState<TvPlayerScreen> {
  VideoPlayerController? _controller;
  StreamSubscription? _remoteSub;
  bool _showOverlay = true;
  Timer? _overlayHideTimer;
  String? _playerError;
  String? _requestedChannelId;
  int _loadToken = 0;

  // The same five externally hosted Anis FM commentary streams used by the phone player.
  final AudioPlayer _commentaryPlayer = AudioPlayer();
  final List<AnisFmTrack> _commentaryTracks = AnisFmService.bundledTracks;
  final List<FoxFmTrack> _foxFmTracks = FoxFmService.tracks;
  int? _selectedCommentaryTrack = 1;
  String? _selectedFoxFmTrackId = FoxFmService.tracks.first.id;
  String _selectedCommentarySource =
      AnisFmService.bundledTracks.length == AnisFmService.trackCount
      ? 'anis'
      : 'fox';
  bool _commentaryEnabled = false;
  double? _previousVideoVolume;
  double _lastVideoVolume = 1.0;
  double _lastCommentaryVolume = 1.0;
  int _commentaryOperation = 0;
  bool _controlsFocused = false;

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    _loadChannel(widget.initialChannelId);
    _listenToRemoteCommands();
    _scheduleOverlayHide();
  }

  void _listenToRemoteCommands() {
    final server = ref.read(tvPairingServerProvider);
    _remoteSub = server.incomingCommands.listen((cmd) {
      switch (cmd.type) {
        case RemoteCommandType.playPause:
          _togglePlayPause();
          break;
        case RemoteCommandType.volumeUp:
          _adjustVolume(0.1);
          break;
        case RemoteCommandType.volumeDown:
          _adjustVolume(-0.1);
          break;
        case RemoteCommandType.mute:
          unawaited(_toggleMute());
          break;
        default:
          break;
      }
    });
  }

  Future<void> _loadChannel(String channelId) async {
    _requestedChannelId = channelId;
    final token = ++_loadToken;
    final channel = ref.read(channelRepoProvider).getById(channelId);
    if (channel == null) {
      ref.read(playerControllerProvider.notifier).markBuffering(false);
      if (mounted) {
        setState(
          () => _playerError = 'القناة غير موجودة في مكتبة التلفاز. أعد مزامنة القنوات من الهاتف.',
        );
      }
      return;
    }

    ref.read(playerControllerProvider.notifier).markBuffering(true);
    if (mounted) setState(() => _playerError = null);
    await _stopCommentary(restoreVideoVolume: true);
    if (token != _loadToken || !mounted) return;

    final previous = _controller;
    _controller = null;
    VideoPlayerController? controller;

    try {
      await previous?.dispose();
      if (token != _loadToken || !mounted) return;
      final uri = Uri.tryParse(channel.streamUrl.trim());
      if (uri == null || !(uri.isScheme('http') || uri.isScheme('https'))) {
        throw const FormatException('رابط بث غير صالح.');
      }
      final forcedHls = LiveStreamPlaybackHints.forceHlsForChannel(channel.id);
      controller = VideoPlayerController.networkUrl(
        uri,
        formatHint: (forcedHls ?? isAramHlsServerUrl(channel.streamUrl))
            ? VideoFormat.hls
            : null,
        httpHeaders: VipStreamHeaders.forChannel(
          channel.id,
          fallbackUserAgent: channel.userAgent,
        ),
        videoPlayerOptions: externalCommentaryVideoPlayerOptions,
      );
      _controller = controller;
      await controller.initialize().timeout(const Duration(seconds: 25));
      if (token != _loadToken || !mounted) {
        await controller.dispose();
        return;
      }
      await controller.play();
      ref.read(playerControllerProvider.notifier).playChannel(channelId);
      ref.read(playerControllerProvider.notifier).markBuffering(false);
      if (mounted) setState(() => _playerError = null);
    } catch (_) {
      if (token != _loadToken) {
        await controller?.dispose();
        return;
      }
      if (identical(_controller, controller)) _controller = null;
      await controller?.dispose();
      ref.read(playerControllerProvider.notifier).markBuffering(false);
      if (mounted) {
        setState(
          () => _playerError =
              'تعذّر تشغيل القناة حالياً. تحقق من الاتصال ثم حاول مجدداً.',
        );
      }
    }
  }

  void _togglePlayPause() {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;

    if (controller.value.isPlaying) {
      unawaited(controller.pause());
      _pauseCommentarySafely();
    } else {
      unawaited(controller.play());
      _resumeCommentarySafely();
    }
    ref.read(playerControllerProvider.notifier).togglePlayPause();
    if (mounted) setState(() {});
  }

  void _adjustVolume(double delta) {
    if (_commentaryEnabled) {
      final next = (_commentaryPlayer.volume + delta)
          .clamp(0.0, 1.0)
          .toDouble();
      if (next > 0) _lastCommentaryVolume = next;
      unawaited(_commentaryPlayer.setVolume(next));
      if (mounted) setState(() {});
      return;
    }

    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) return;
    final next = (controller.value.volume + delta).clamp(0.0, 1.0).toDouble();
    if (next > 0) _lastVideoVolume = next;
    unawaited(controller.setVolume(next));
    if (mounted) setState(() {});
  }

  Future<void> _toggleMute() async {
    if (_commentaryEnabled) {
      final current = _commentaryPlayer.volume;
      if (current > 0) {
        _lastCommentaryVolume = current;
        await _commentaryPlayer.setVolume(0);
      } else {
        await _commentaryPlayer.setVolume(_lastCommentaryVolume);
      }
    } else {
      final controller = _controller;
      if (controller == null || !controller.value.isInitialized) return;
      final current = controller.value.volume;
      if (current > 0) {
        _lastVideoVolume = current;
        await controller.setVolume(0);
      } else {
        await controller.setVolume(_lastVideoVolume);
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _stopCommentary({bool restoreVideoVolume = true}) async {
    ++_commentaryOperation;
    final wasEnabled = _commentaryEnabled;
    _commentaryEnabled = false;
    try {
      await _commentaryPlayer.stop();
    } catch (_) {}

    final previousVolume = _previousVideoVolume;
    _previousVideoVolume = null;
    final video = _controller;
    if (restoreVideoVolume &&
        previousVolume != null &&
        video != null &&
        video.value.isInitialized) {
      try {
        await video.setVolume(previousVolume);
        if (previousVolume > 0) _lastVideoVolume = previousVolume;
      } catch (_) {}
    }

    if (mounted && wasEnabled) setState(() => _commentaryEnabled = false);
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
    final video = _controller;
    final previousVolume = _previousVideoVolume;
    if (!_commentaryEnabled || video == null || previousVolume == null) return;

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

    final video = _controller;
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
      await _commentaryPlayer.setVolume(_lastCommentaryVolume);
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
              'تعذر تشغيل مسار التعليق. تحقق من الاتصال وإعدادات البث.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _setFoxFmTrack(String id) async {
    final matches = _foxFmTracks.where((track) => track.id == id);
    if (matches.isEmpty) return;

    final video = _controller;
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
      await _commentaryPlayer.setVolume(_lastCommentaryVolume);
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
          if (oldVolume > 0) _lastVideoVolume = oldVolume;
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

  Future<void> _openCommentarySettings() async {
    if (!mounted) return;
    _overlayHideTimer?.cancel();
    setState(() => _showOverlay = true);

    await showDialog<void>(
      context: context,
      builder: (dialogRouteContext) => StatefulBuilder(
        builder: (dialogContext, refreshDialog) => AlertDialog(
          backgroundColor: AppColors.backgroundPanel,
          title: const Text(
            'إعدادات البث والتعليق العربي',
            style: TextStyle(color: AppColors.textPrimary),
          ),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: FocusTraversalGroup(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        'اختر المعلّق',
                        style: TextStyle(
                          color: AppColors.textSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (_commentaryTracks.length != AnisFmService.trackCount)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          'مسارات أنيس FM الخمسة غير متاحة في هذه النسخة. تحقق من إعدادات بناء APK.',
                          style: TextStyle(color: Colors.orangeAccent),
                        ),
                      )
                    else
                      for (final track in _commentaryTracks)
                        RadioListTile<int>(
                          autofocus:
                              _selectedCommentarySource == 'anis' &&
                              track.number == (_selectedCommentaryTrack ?? 1),
                          value: track.number,
                          groupValue: _selectedCommentarySource == 'anis'
                              ? _selectedCommentaryTrack
                              : null,
                          onChanged: (number) async {
                            if (number == null) return;
                            await _chooseCommentaryTrack(number);
                            if (dialogContext.mounted) refreshDialog(() {});
                          },
                          title: Text(
                            'تعليق أنيس ${track.number}',
                            style: const TextStyle(
                              color: AppColors.textPrimary,
                            ),
                          ),
                          activeColor: AppColors.accentPrimary,
                          dense: true,
                        ),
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
                      style: TextStyle(color: Colors.orangeAccent, height: 1.4),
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
                        children: _foxFmTracks
                            .where((track) => track.group == group)
                            .map((track) {
                              final selected =
                                  _selectedCommentarySource == 'fox' &&
                                  _selectedFoxFmTrackId == track.id;
                              return ChoiceChip(
                                autofocus: selected,
                                label: Text(track.name),
                                selected: selected,
                                onSelected: (_) async {
                                  await _chooseFoxFmTrack(track.id);
                                  if (dialogContext.mounted)
                                    refreshDialog(() {});
                                },
                                selectedColor: AppColors.accentPrimary
                                    .withOpacity(0.22),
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
                      autofocus: false,
                      contentPadding: EdgeInsets.zero,
                      activeColor: AppColors.accentPrimary,
                      title: const Text(
                        'تشغيل التعليق الخارجي',
                        style: TextStyle(color: AppColors.textPrimary),
                      ),
                      subtitle: Text(
                        _commentaryEnabled
                            ? 'التعليق يعمل وصوت القناة مكتوم'
                            : 'صوت القناة الأصلي يعمل',
                        style: const TextStyle(color: AppColors.textSecondary),
                      ),
                      value: _commentaryEnabled,
                      onChanged: (enabled) async {
                        await _toggleCommentary(enabled);
                        if (dialogContext.mounted) refreshDialog(() {});
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              autofocus: _commentaryTracks.length != AnisFmService.trackCount,
              onPressed: () => Navigator.of(dialogRouteContext).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      ),
    );

    if (!mounted) return;
    setState(() => _showOverlay = true);
    _scheduleOverlayHide();
  }

  Widget _remoteButton({
    required IconData icon,
    required String label,
    required VoidCallback onSelect,
    bool autofocus = false,
    bool selected = false,
  }) {
    return SizedBox(
      width: 170,
      child: FocusableScale(
        autofocus: autofocus,
        glowColor: selected ? AppColors.accentPrimary : Colors.white70,
        onSelect: () {
          if (mounted) setState(() => _showOverlay = true);
          _scheduleOverlayHide();
          onSelect();
        },
        child: Container(
          height: 56,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.accentPrimary.withOpacity(0.20)
                : AppColors.backgroundPanel.withOpacity(0.94),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                color: selected ? AppColors.accentPrimary : Colors.white,
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: selected ? AppColors.accentPrimary : Colors.white,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _scheduleOverlayHide() {
    _overlayHideTimer?.cancel();
    _overlayHideTimer = Timer(const Duration(seconds: 5), () {
      if (!mounted) return;
      setState(() {
        _showOverlay = false;
        _controlsFocused = false;
      });
    });
  }

  void _zap(int direction) {
    final channels = ref.read(allChannelsProvider);
    final currentId = ref.read(playerControllerProvider).currentChannelId;
    final idx = channels.indexWhere((c) => c.id == currentId);
    if (idx == -1 || channels.isEmpty) return;
    final nextIdx = (idx + direction) % channels.length;
    final safeIdx = nextIdx < 0 ? channels.length - 1 : nextIdx;
    _loadChannel(channels[safeIdx].id);
    setState(() => _showOverlay = true);
    _scheduleOverlayHide();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (mounted && !_showOverlay) setState(() => _showOverlay = true);
    _scheduleOverlayHide();

    final key = event.logicalKey;
    // When a visible on-screen control has focus, let Flutter's D-pad traversal
    // move between buttons instead of interpreting arrows as channel changes.
    if (_controlsFocused &&
        {
          LogicalKeyboardKey.arrowUp,
          LogicalKeyboardKey.arrowDown,
          LogicalKeyboardKey.arrowLeft,
          LogicalKeyboardKey.arrowRight,
          LogicalKeyboardKey.select,
          LogicalKeyboardKey.enter,
          LogicalKeyboardKey.space,
        }.contains(key)) {
      return KeyEventResult.ignored;
    }

    switch (key) {
      case LogicalKeyboardKey.arrowUp:
      case LogicalKeyboardKey.channelUp:
      case LogicalKeyboardKey.pageUp:
        _zap(-1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
      case LogicalKeyboardKey.channelDown:
      case LogicalKeyboardKey.pageDown:
        _zap(1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.select:
      case LogicalKeyboardKey.enter:
      case LogicalKeyboardKey.space:
      case LogicalKeyboardKey.mediaPlayPause:
        _togglePlayPause();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.mediaPlay:
        if (_controller != null && !_controller!.value.isPlaying) {
          _togglePlayPause();
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.mediaPause:
        if (_controller != null && _controller!.value.isPlaying) {
          _togglePlayPause();
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.audioVolumeUp:
        _adjustVolume(0.1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.audioVolumeDown:
        _adjustVolume(-0.1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.audioVolumeMute:
        unawaited(_toggleMute());
        return KeyEventResult.handled;
      case LogicalKeyboardKey.mediaAudioTrack:
      case LogicalKeyboardKey.tvAudioDescription:
        unawaited(_openCommentarySettings());
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
      case LogicalKeyboardKey.goBack:
      case LogicalKeyboardKey.browserBack:
        Navigator.of(context).maybePop();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  @override
  void dispose() {
    _loadToken++;
    WakelockPlus.disable();
    _overlayHideTimer?.cancel();
    _remoteSub?.cancel();
    unawaited(_commentaryPlayer.stop());
    unawaited(_commentaryPlayer.dispose());
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final playerState = ref.watch(playerControllerProvider);
    final channel = ref
        .watch(channelRepoProvider)
        .getById(playerState.currentChannelId ?? '');
    final epgRepo = ref.watch(epgRepoProvider);
    final now = epgRepo.currentFor(channel?.id ?? '');
    final next = epgRepo.nextFor(channel?.id ?? '');

    if (playerState.isMosaicMode) {
      return _MosaicView(channelIds: playerState.mosaicChannelIds);
    }

    return Focus(
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (_playerError != null)
              Center(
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
                        _playerError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white70,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: () => _loadChannel(
                          _requestedChannelId ?? widget.initialChannelId,
                        ),
                        icon: const Icon(Icons.refresh),
                        label: const Text('إعادة المحاولة'),
                      ),
                    ],
                  ),
                ),
              )
            else if (_controller != null && _controller!.value.isInitialized)
              FittedBox(
                fit: BoxFit.contain,
                child: SizedBox(
                  width: _controller!.value.size.width,
                  height: _controller!.value.size.height,
                  child: VideoPlayer(_controller!),
                ),
              )
            else
              const Center(
                child: CircularProgressIndicator(
                  color: AppColors.accentPrimary,
                ),
              ),
            if (_showOverlay)
              PositionedDirectional(
                bottom: 40,
                start: 48,
                end: 48,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (channel != null)
                      Text(
                        channel.name,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 26,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    const SizedBox(height: 10),
                    NowNextBar(
                      nowTitle: now?.title,
                      nextTitle: next?.title,
                      progress: now?.progressAt(DateTime.now()),
                    ),
                    const SizedBox(height: 14),
                    Focus(
                      onFocusChange: (hasFocus) {
                        if (mounted && _controlsFocused != hasFocus) {
                          setState(() => _controlsFocused = hasFocus);
                        }
                      },
                      child: FocusTraversalGroup(
                        child: Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 10,
                          runSpacing: 10,
                          children: [
                            _remoteButton(
                              icon: Icons.graphic_eq_rounded,
                              label: 'التعليق العربي',
                              autofocus: true,
                              selected: _commentaryEnabled,
                              onSelect: () =>
                                  unawaited(_openCommentarySettings()),
                            ),
                            _remoteButton(
                              icon: playerState.isPlaying
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              label: playerState.isPlaying
                                  ? 'إيقاف مؤقت'
                                  : 'تشغيل',
                              onSelect: _togglePlayPause,
                            ),
                            _remoteButton(
                              icon: Icons.skip_previous_rounded,
                              label: 'القناة السابقة',
                              onSelect: () => _zap(-1),
                            ),
                            _remoteButton(
                              icon: Icons.skip_next_rounded,
                              label: 'القناة التالية',
                              onSelect: () => _zap(1),
                            ),
                            _remoteButton(
                              icon:
                                  (_commentaryEnabled
                                          ? _commentaryPlayer.volume
                                          : (_controller?.value.volume ??
                                                1.0)) <=
                                      0
                                  ? Icons.volume_off_rounded
                                  : Icons.volume_up_rounded,
                              label: 'كتم / صوت',
                              onSelect: () => unawaited(_toggleMute()),
                            ),
                            _remoteButton(
                              icon: Icons.arrow_back_rounded,
                              label: 'رجوع للقنوات',
                              onSelect: () => Navigator.of(context).maybePop(),
                            ),
                          ],
                        ),
                      ),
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

/// وضع العرض المتعدد (Mosaic): يشغّل حتى 4 قنوات في شبكة واحدة في وقت متزامن.
class _MosaicView extends ConsumerStatefulWidget {
  const _MosaicView({required this.channelIds});
  final List<String> channelIds;

  @override
  ConsumerState<_MosaicView> createState() => _MosaicViewState();
}

class _MosaicViewState extends ConsumerState<_MosaicView> {
  final Map<String, VideoPlayerController> _controllers = {};

  @override
  void initState() {
    super.initState();
    _initAll();
  }

  Future<void> _initAll() async {
    final repo = ref.read(channelRepoProvider);
    for (final id in widget.channelIds) {
      final channel = repo.getById(id);
      if (channel == null) continue;
      final c = VideoPlayerController.networkUrl(
        Uri.parse(channel.streamUrl),
        formatHint: isAramHlsServerUrl(channel.streamUrl)
            ? VideoFormat.hls
            : null,
      );
      await c.initialize();
      await c.setVolume(
        0,
      ); // كتم افتراضي لكل الشبكة باستثناء القناة المختارة يدوياً
      await c.play();
      _controllers[id] = c;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Column(
        children: [
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: widget.channelIds.length,
              itemBuilder: (context, i) {
                final id = widget.channelIds[i];
                final c = _controllers[id];
                return Container(
                  decoration: BoxDecoration(
                    border: Border.all(color: Colors.white24),
                  ),
                  child: c != null && c.value.isInitialized
                      ? FittedBox(
                          fit: BoxFit.cover,
                          clipBehavior: Clip.hardEdge,
                          child: SizedBox(
                            width: c.value.size.width,
                            height: c.value.size.height,
                            child: VideoPlayer(c),
                          ),
                        )
                      : const Center(
                          child: CircularProgressIndicator(
                            color: AppColors.accentPrimary,
                          ),
                        ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: FilledButton.icon(
              icon: const Icon(Icons.close_fullscreen),
              label: const Text('إنهاء وضع العرض المتعدد'),
              onPressed: () =>
                  ref.read(playerControllerProvider.notifier).exitMosaic(),
            ),
          ),
        ],
      ),
    );
  }
}
