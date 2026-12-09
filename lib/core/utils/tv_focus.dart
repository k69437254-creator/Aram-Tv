import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/app_theme.dart';

/// يغلّف أي عنصر قابل للتركيز على شاشة التلفاز ليمنحه، عند التركيز:
/// - تكبيراً انسيابياً 1.06x
/// - هالة ضوئية حول الإطار
/// - تمريراً تلقائياً لإبقائه ضمن حدود الشاشة (عبر Scrollable.ensureVisible)
class FocusableScale extends StatefulWidget {
  const FocusableScale({
    super.key,
    required this.child,
    required this.onSelect,
    this.autofocus = false,
    this.glowColor = AppColors.accentPrimary,
    this.borderRadius = 14,
    this.onFocusChange,
  });

  final Widget child;
  final VoidCallback onSelect;
  final bool autofocus;
  final Color glowColor;
  final double borderRadius;
  final ValueChanged<bool>? onFocusChange;

  @override
  State<FocusableScale> createState() => _FocusableScaleState();
}

class _FocusableScaleState extends State<FocusableScale> {
  final FocusNode _node = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _node.addListener(_handleFocusChange);
  }

  void _handleFocusChange() {
    setState(() => _focused = _node.hasFocus);
    widget.onFocusChange?.call(_focused);
    if (_focused) {
      // تمرير تلقائي ناعم لإبقاء العنصر المركَّز ضمن حدود الشاشة.
      Scrollable.ensureVisible(
        context,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        alignment: 0.5,
      );
    }
  }

  @override
  void dispose() {
    _node.removeListener(_handleFocusChange);
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _node,
      autofocus: widget.autofocus,
      onKeyEvent: (node, event) {
        // Android TV remotes commonly report the OK/center key as Select,
        // Enter, or NumpadEnter depending on the device and firmware.
        // Handle only the initial key-down so holding OK does not activate
        // an item repeatedly. Leave directional navigation to Flutter's
        // normal focus traversal system.
        if (event is! KeyDownEvent) return KeyEventResult.ignored;

        switch (event.logicalKey) {
          case LogicalKeyboardKey.select:
          case LogicalKeyboardKey.enter:
          case LogicalKeyboardKey.numpadEnter:
          case LogicalKeyboardKey.gameButtonA:
          case LogicalKeyboardKey.gameButtonSelect:
          case LogicalKeyboardKey.space:
            node.requestFocus();
            widget.onSelect();
            return KeyEventResult.handled;
          default:
            return KeyEventResult.ignored;
        }
      },
      child: GestureDetector(
        onTap: () {
          _node.requestFocus();
          widget.onSelect();
        },
        child: AnimatedScale(
          scale: _focused ? 1.06 : 1.0,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              boxShadow: _focused
                  ? [
                      BoxShadow(
                        color: widget.glowColor.withOpacity(0.55),
                        blurRadius: 24,
                        spreadRadius: 1,
                      ),
                    ]
                  : [],
              border: Border.all(
                color: _focused
                    ? widget.glowColor
                    : Colors.white.withOpacity(0.06),
                width: _focused ? 2 : 1,
              ),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(widget.borderRadius - 1),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// اختصارات أزرار الريموت القياسية (أعلى/أسفل/يمين/يسار/موافق/رجوع) معرّفة
/// مركزياً بحيث لا تبقى أي نقطة ميتة في شجرة التنقل. يُستخدم مع
/// [FocusTraversalGroup] + [ReadingOrderTraversalPolicy] في شاشات التلفاز.
class TvNavigationIntents {
  TvNavigationIntents._();

  static Map<Type, Action<Intent>> actionsFor(BuildContext context) {
    return <Type, Action<Intent>>{
      DirectionalFocusIntent: _AlwaysHandledDirectionalFocusAction(),
    };
  }
}

class _AlwaysHandledDirectionalFocusAction
    extends Action<DirectionalFocusIntent> {
  @override
  void invoke(DirectionalFocusIntent intent) {
    Actions.invoke(
      primaryFocus!.context!,
      intent,
    );
  }
}
