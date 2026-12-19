import 'package:flutter/material.dart';

/// الهوية الذهبية الفخمة المعتمدة في شاشة السينما، مشتركة بين كل الشاشات.
class Golden {
  Golden._();
  static const Color bg = Color(0xFF0B0805);
  static const Color panel = Color(0xFF171006);
  static const Color panelLight = Color(0xFF241B0E);
  static const Color gold = Color(0xFFF0C96A);
  static const Color goldLight = Color(0xFFFFE9B0);
  static const Color goldDeep = Color(0xFFC99635);
  static const Color text = Color(0xFFFFF6E0);
  static const Color muted = Color(0xFFCBB98F);
  static const Color faint = Color(0xFF9A8A68);

  static const LinearGradient goldGradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[Color(0xFFFFE3A1), Color(0xFFF0C96A), Color(0xFFC99635)],
  );

  static const LinearGradient panelGradient = LinearGradient(
    begin: Alignment.topRight,
    end: Alignment.bottomLeft,
    colors: <Color>[Color(0xFF241B0E), Color(0xFF100C07)],
  );

  static BoxDecoration card({double radius = 18, double borderOpacity = 0.55}) {
    return BoxDecoration(
      gradient: panelGradient,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: goldDeep.withOpacity(borderOpacity)),
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: goldDeep.withOpacity(0.12),
          blurRadius: 18,
          offset: const Offset(0, 6),
        ),
      ],
    );
  }

  static TextStyle title(double size) => TextStyle(
    color: text,
    fontSize: size,
    fontWeight: FontWeight.w900,
    height: 1.2,
  );

  static TextStyle subtitle(double size) =>
      TextStyle(color: muted, fontSize: size, height: 1.4);
}

/// خلفية سوداء دافئة مع توهّج وبريق ذهبي مثل شاشة السينما.
class GoldenBackground extends StatelessWidget {
  const GoldenBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    children: <Widget>[
      const Positioned.fill(child: CustomPaint(painter: _GoldenPainter())),
      child,
    ],
  );
}

class _GoldenPainter extends CustomPainter {
  const _GoldenPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[
            Color(0xFF171006),
            Color(0xFF0B0805),
            Color(0xFF070504),
          ],
        ).createShader(rect),
    );
    for (final glow in <(Offset, double, double)>[
      (Offset(size.width * 0.78, -size.height * 0.05), size.width * 0.72, 0.20),
      (Offset(size.width * 0.08, size.height * 0.42), size.width * 0.55, 0.10),
    ]) {
      canvas.drawCircle(
        glow.$1,
        glow.$2,
        Paint()
          ..shader = RadialGradient(
            colors: <Color>[
              Golden.gold.withOpacity(glow.$3),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: glow.$1, radius: glow.$2)),
      );
    }
    var seed = 42;
    double next() {
      seed = (seed * 1103515245 + 12345) & 0x7fffffff;
      return seed / 0x7fffffff;
    }

    for (var i = 0; i < 90; i++) {
      final x = next() * size.width;
      final y = next() * next() * size.height;
      final r = 0.6 + next() * 1.5;
      canvas.drawCircle(
        Offset(x, y),
        r,
        Paint()..color = const Color(0xFFFFD98A).withOpacity(0.12 + next() * 0.5),
      );
      if (i % 13 == 0) {
        final len = 5 + next() * 6;
        final star = Paint()
          ..color = Golden.goldLight.withOpacity(0.55)
          ..strokeWidth = 0.8;
        canvas.drawLine(Offset(x - len, y), Offset(x + len, y), star);
        canvas.drawLine(Offset(x, y - len), Offset(x, y + len), star);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// نص بتدرّج ذهبي.
class GoldenText extends StatelessWidget {
  const GoldenText(this.text, {super.key, required this.style, this.maxLines});
  final String text;
  final TextStyle style;
  final int? maxLines;

  @override
  Widget build(BuildContext context) => ShaderMask(
    shaderCallback: (bounds) => const LinearGradient(
      colors: <Color>[Golden.goldLight, Golden.gold, Golden.goldDeep],
    ).createShader(bounds),
    child: Text(
      text,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: style.copyWith(color: Colors.white),
    ),
  );
}

/// زر أيقونة دائري ذهبي.
class GoldenIconButton extends StatelessWidget {
  const GoldenIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.showDot = false,
    this.size = 44,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  final bool showDot;
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: InkWell(
      borderRadius: BorderRadius.circular(size / 2),
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: const RadialGradient(
            colors: <Color>[Golden.panelLight, Color(0xFF100C07)],
          ),
          border: Border.all(color: Golden.goldDeep.withOpacity(0.65)),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: Golden.goldDeep.withOpacity(0.14),
              blurRadius: 14,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Icon(icon, color: const Color(0xFFF0D397), size: size * 0.48),
            if (showDot)
              Positioned(
                top: size * 0.2,
                right: size * 0.22,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFFF6C453),
                    boxShadow: <BoxShadow>[
                      BoxShadow(color: Color(0xFFF6C453), blurRadius: 7),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// حبة اختيار ذهبية؛ المختارة بتدرّج ذهبي كامل.
class GoldenPill extends StatelessWidget {
  const GoldenPill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(16),
    onTap: onTap,
    child: AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 11),
      decoration: BoxDecoration(
        gradient: selected ? Golden.goldGradient : Golden.panelGradient,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected
              ? const Color(0xFFFFE3A1)
              : Golden.goldDeep.withOpacity(0.50),
        ),
        boxShadow: selected
            ? <BoxShadow>[
                BoxShadow(
                  color: Golden.gold.withOpacity(0.38),
                  blurRadius: 18,
                  offset: const Offset(0, 5),
                ),
              ]
            : const <BoxShadow>[],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              color: selected ? const Color(0xFF2A1C05) : const Color(0xFFFFF1D6),
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (icon != null) ...<Widget>[
            const SizedBox(width: 7),
            Icon(
              icon,
              size: 19,
              color: selected ? const Color(0xFF2A1C05) : Golden.gold,
            ),
          ],
        ],
      ),
    ),
  );
}

/// ترويسة صفحة ذهبية: أيقونة متوهجة + عنوان متدرّج + وصف + أزرار.
class GoldenHeader extends StatelessWidget {
  const GoldenHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.actions = const <Widget>[],
  });
  final String title;
  final String? subtitle;
  final IconData? icon;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      if (icon != null) ...<Widget>[
        Container(
          width: 54,
          height: 54,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: const RadialGradient(
              colors: <Color>[Color(0xFF4A3512), Color(0xFF171006)],
            ),
            border: Border.all(color: Golden.gold.withOpacity(0.8), width: 1.3),
            boxShadow: <BoxShadow>[
              BoxShadow(color: Golden.gold.withOpacity(0.28), blurRadius: 18),
            ],
          ),
          child: Icon(icon, color: const Color(0xFFFFD98A), size: 27),
        ),
        const SizedBox(width: 12),
      ],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            GoldenText(title, style: Golden.title(23), maxLines: 1),
            if (subtitle != null) ...<Widget>[
              const SizedBox(height: 3),
              Text(
                subtitle!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Golden.subtitle(11.5),
              ),
            ],
          ],
        ),
      ),
      for (final action in actions) ...<Widget>[
        const SizedBox(width: 9),
        action,
      ],
    ],
  );
}

/// عنوان قسم مع بريق ذهبي.
class GoldenSectionTitle extends StatelessWidget {
  const GoldenSectionTitle(this.title, {super.key, this.trailing});
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
    children: <Widget>[
      const Icon(Icons.auto_awesome_rounded, color: Golden.gold, size: 19),
      const SizedBox(width: 7),
      Expanded(child: Text(title, style: Golden.title(18))),
      if (trailing != null) trailing!,
    ],
  );
}
