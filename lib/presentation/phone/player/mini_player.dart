import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';
import '../../../core/theme/app_theme.dart';
import '../../../state/providers.dart';

/// نافذة مصغّرة عائمة داخل التطبيق (In-App Floating Window)، تُستخدم عند
/// تصغير المشغّل من داخل أي شاشة. تختلف عن PiP على مستوى نظام أندرويد
/// (الذي يتطلب تنفيذاً أصلياً عبر PictureInPictureParams في MainActivity)
/// — هذه النافذة تعمل بالكامل داخل شجرة Flutter وتبقى مرئية فوق أي شاشة
/// أخرى من شاشات التطبيق نفسه.
///
/// للتفعيل: لفّ [MaterialApp] (أو الشاشة الجذر) بـ [MiniPlayerOverlay]
/// واستدعِ `MiniPlayerOverlay.of(context).show(controller, onExpand: ...)`.
class MiniPlayerOverlay extends StatefulWidget {
  const MiniPlayerOverlay({super.key, required this.child});
  final Widget child;

  static _MiniPlayerOverlayState of(BuildContext context) {
    return context.findAncestorStateOfType<_MiniPlayerOverlayState>()!;
  }

  @override
  State<MiniPlayerOverlay> createState() => _MiniPlayerOverlayState();
}

class _MiniPlayerOverlayState extends State<MiniPlayerOverlay> {
  VideoPlayerController? _controller;
  VoidCallback? _onExpand;
  Offset _position = const Offset(16, 120);

  void show(VideoPlayerController controller, {required VoidCallback onExpand}) {
    setState(() {
      _controller = controller;
      _onExpand = onExpand;
    });
  }

  void hide() => setState(() => _controller = null);

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_controller != null)
          Positioned(
            left: _position.dx,
            top: _position.dy,
            child: GestureDetector(
              onPanUpdate: (details) {
                setState(() => _position += details.delta);
              },
              onTap: _onExpand,
              child: Container(
                width: 160,
                height: 90,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.goldHairline.withOpacity(0.5)),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 16)],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      VideoPlayer(_controller!),
                      PositionedDirectional(
                        top: 2,
                        end: 2,
                        child: IconButton(
                          icon: const Icon(Icons.close, size: 16, color: Colors.white),
                          onPressed: hide,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// زر مساعد لتضمينه في شريط تحكمات المشغّل لتفعيل التصغير.
class MinimizeButton extends ConsumerWidget {
  const MinimizeButton({super.key, required this.controller, required this.onExpandRequested});
  final VideoPlayerController controller;
  final VoidCallback onExpandRequested;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return IconButton(
      icon: const Icon(Icons.picture_in_picture_alt, color: Colors.white),
      onPressed: () {
        MiniPlayerOverlay.of(context).show(controller, onExpand: onExpandRequested);
        Navigator.of(context).pop();
      },
    );
  }
}
