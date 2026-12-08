import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/theme/app_theme.dart';
import '../../../services/pairing/pairing_models.dart';
import '../../../state/pairing_providers.dart';
import '../../../state/providers.dart';
import '../../widgets/common_widgets.dart';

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
          _controller?.setVolume(0);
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
      controller = VideoPlayerController.networkUrl(
        uri,
        httpHeaders:
            channel.userAgent != null && channel.userAgent!.trim().isNotEmpty
            ? {'User-Agent': channel.userAgent!}
            : const <String, String>{},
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
    } catch (error) {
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
              'تعذّر تشغيل القناة. قد يكون الرابط متوقفاً أو يحتاج إلى ترويسة HTTP غير مدعومة.\n$error',
        );
      }
    }
  }

  void _togglePlayPause() {
    if (_controller == null) return;
    if (_controller!.value.isPlaying) {
      _controller!.pause();
    } else {
      _controller!.play();
    }
    ref.read(playerControllerProvider.notifier).togglePlayPause();
  }

  void _adjustVolume(double delta) {
    if (_controller == null) return;
    final v = (_controller!.value.volume + delta).clamp(0.0, 1.0);
    _controller!.setVolume(v);
  }

  void _scheduleOverlayHide() {
    _overlayHideTimer?.cancel();
    _overlayHideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _showOverlay = false);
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
    setState(() => _showOverlay = true);
    _scheduleOverlayHide();

    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowUp:
        _zap(-1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowDown:
        _zap(1);
        return KeyEventResult.handled;
      case LogicalKeyboardKey.select:
      case LogicalKeyboardKey.enter:
        _togglePlayPause();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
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
      final c = VideoPlayerController.networkUrl(Uri.parse(channel.streamUrl));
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
