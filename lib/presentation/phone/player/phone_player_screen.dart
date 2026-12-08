import 'dart:async';

import 'package:chewie/chewie.dart';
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

    _chewieController?.dispose();
    await _videoController?.dispose();
    _chewieController = null;
    _videoController = null;
    if (mounted) setState(() => _playerError = null);

    final controller = VideoPlayerController.networkUrl(
      Uri.parse(channel.streamUrl),
      httpHeaders: channel.userAgent != null
          ? {'User-Agent': channel.userAgent!}
          : const {},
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
    } catch (_) {
      await controller.dispose();
      if (token != _loadToken || !mounted) return;
      ref.read(playerControllerProvider.notifier).markBuffering(false);
      setState(
        () => _playerError =
            'تعذر تشغيل القناة. رابط البث غير متاح أو غير مدعوم.\n'
            'أضف رابط HLS مرخّصًا من استوديو القنوات ثم أعد المحاولة.',
      );
    }

    // إن كان الهاتف مرتبطاً بتلفاز، أعلم التلفاز بالقناة الحالية ليتزامن
    // (في حال كان وضع "مرآة" مفعّلاً من المستخدم) — هنا نكتفي بإتاحة الزر
    // اليدوي "بث إلى التلفاز" بدل المزامنة التلقائية الكاملة لكل تنقل.
  }

  @override
  void dispose() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
    WakelockPlus.disable();
    _sleepTicker?.cancel();
    _chewieController?.dispose();
    _videoController?.dispose();
    super.dispose();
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

  void _openQuickSettings() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.backgroundPanel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => _QuickSettingsSheet(
        onAspect: (mode) {
          ref.read(playerControllerProvider.notifier).setAspect(mode);
          Navigator.pop(ctx);
        },
        onSubtitles: () {
          ref.read(playerControllerProvider.notifier).toggleSubtitles();
        },
        onSleepTimer: (d) {
          ref.read(playerControllerProvider.notifier).setSleepTimer(d);
          _armSleepTimer(d);
          Navigator.pop(ctx);
        },
      ),
    );
  }

  void _armSleepTimer(Duration d) {
    _sleepTicker?.cancel();
    _sleepTicker = Timer(d, () {
      _videoController?.pause();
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
                          icon: const Icon(Icons.tune, color: Colors.white),
                          onPressed: _openQuickSettings,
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
                            playerState.isPlaying
                                ? _videoController?.pause()
                                : _videoController?.play();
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
  });

  final ValueChanged<AspectMode> onAspect;
  final VoidCallback onSubtitles;
  final ValueChanged<Duration> onSleepTimer;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
            const SizedBox(height: 16),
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
