import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Lightweight, local stadium artwork. It does not depend on remote images.
class AramStadiumBackground extends StatelessWidget {
  const AramStadiumBackground({super.key});

  @override
  Widget build(BuildContext context) {
    return const IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _AramStadiumPainter(),
          child: SizedBox.expand(),
        ),
      ),
    );
  }
}

class _AramStadiumPainter extends CustomPainter {
  const _AramStadiumPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final width = size.width;
    final height = size.height;

    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Color(0xFF080F1B),
            Color(0xFF101A2A),
            Color(0xFF101A27),
            Color(0xFF07130F),
          ],
          stops: [0, .34, .72, 1],
        ).createShader(rect),
    );

    canvas.drawCircle(
      Offset(width * .5, height * .30),
      width * .82,
      Paint()
        ..shader = RadialGradient(
          colors: [
            const Color(0xFF6B8397).withOpacity(.20),
            const Color(0xFF25394F).withOpacity(.10),
            Colors.transparent,
          ],
          stops: const [0, .48, 1],
        ).createShader(
          Rect.fromCircle(
            center: Offset(width * .5, height * .30),
            radius: width * .82,
          ),
        ),
    );

    // Stadium roof and upper stands.
    for (var layer = 0; layer < 5; layer++) {
      final y = height * (.24 + layer * .047);
      final path = Path()
        ..moveTo(-width * .08, y + height * .11)
        ..quadraticBezierTo(width * .50, y - height * .22, width * 1.08, y + height * .11);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = layer == 0 ? 2.2 : 1.2
          ..color = (layer == 0 ? const Color(0xFF8393A2) : const Color(0xFF536477))
              .withOpacity(.15 - layer * .018),
      );
    }

    // Dim crowd lights give depth without using a downloaded stadium image.
    for (var row = 0; row < 7; row++) {
      final y = height * (.34 + row * .035);
      final count = 34 + row * 3;
      for (var column = 0; column < count; column++) {
        final x = width * (column + .5) / count;
        final edgeFade = math.min(column + 1, count - column).toDouble() / 5;
        final alpha = (.09 + ((row * 13 + column * 7) % 9) / 100) * edgeFade.clamp(.2, 1).toDouble();
        canvas.drawCircle(
          Offset(x, y + math.sin(column * .55 + row) * 2),
          .55 + ((column + row) % 3) * .18,
          Paint()..color = const Color(0xFFD6CBAE).withOpacity(alpha),
        );
      }
    }

    _drawFloodlight(canvas, Offset(width * .075, height * .19), width * .19);
    _drawFloodlight(canvas, Offset(width * .925, height * .19), width * .19);

    final pitchTop = height * .70;
    final pitchRect = Rect.fromLTWH(0, pitchTop, width, height - pitchTop);
    canvas.drawRect(
      pitchRect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF172B26), Color(0xFF0C2119), Color(0xFF06140F)],
        ).createShader(pitchRect),
    );
    final linePaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..color = const Color(0xFFB8C7AE).withOpacity(.18);
    canvas.drawRect(
      Rect.fromLTWH(width * .06, pitchTop + height * .035, width * .88, height * .24),
      linePaint,
    );
    canvas.drawLine(
      Offset(0, pitchTop + height * .16),
      Offset(width, pitchTop + height * .16),
      linePaint,
    );
    canvas.drawCircle(
      Offset(width * .5, pitchTop + height * .16),
      width * .22,
      linePaint,
    );
    canvas.drawRect(
      Rect.fromLTWH(width * .36, pitchTop + height * .035, width * .28, height * .07),
      linePaint,
    );

    // Vignette keeps text/cards readable near the screen edges.
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -.12),
          radius: 1.08,
          colors: [Colors.transparent, const Color(0xDD050912).withOpacity(.76)],
          stops: const [.40, 1],
        ).createShader(rect),
    );
  }

  void _drawFloodlight(Canvas canvas, Offset center, double span) {
    final glowRect = Rect.fromCircle(center: center, radius: span * .72);
    canvas.drawCircle(
      center,
      span * .72,
      Paint()
        ..shader = RadialGradient(
          colors: [Colors.white.withOpacity(.18), Colors.transparent],
        ).createShader(glowRect),
    );
    final plate = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: span, height: span * .25),
      const Radius.circular(5),
    );
    canvas.drawRRect(plate, Paint()..color = const Color(0xFFB8C8D1).withOpacity(.20));
    for (var row = 0; row < 2; row++) {
      for (var column = 0; column < 9; column++) {
        final dx = center.dx - span * .42 + column * span * .105;
        final dy = center.dy - span * .055 + row * span * .11;
        canvas.drawCircle(
          Offset(dx, dy),
          span * .018,
          Paint()..color = Colors.white.withOpacity(.72),
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AramStadiumPainter oldDelegate) => false;
}
