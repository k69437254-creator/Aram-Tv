import 'dart:math' as math;

import 'package:flutter/material.dart';

/// أيقونة المساعد Aram الاحترافية: شعار ذهبي مرسوم بهوية التطبيق —
/// قرص متدرج بحلقة مزدوجة وإكليل غار، وجه هادئ بعينين لوزيتين
/// ببؤبؤ ولمعة، حاجبين، معيّن ✦ على الجبين وابتسامة رفيعة،
/// وبريق نجمي جانبي في الأحجام الكبيرة. بلا أصول خارجية وبلا
/// أنيميشن حفاظاً على الأداء، والملامح الأساسية عريضة بما يكفي
/// لتبقى مقروءة في أيقونة الشريط السفلي الصغيرة.
class AramAssistantAvatar extends StatelessWidget {
  const AramAssistantAvatar({
    super.key,
    required this.size,
    this.active = true,
    this.onGold = false,
  });

  final double size;
  final bool active;

  /// نسخة داكنة الوجه على قرص ذهبي (رسالة المساعد المنبثقة).
  final bool onGold;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'المساعد',
      image: true,
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _AramFacePainter(active: active, onGold: onGold),
        ),
      ),
    );
  }
}

class _AramFacePainter extends CustomPainter {
  const _AramFacePainter({required this.active, required this.onGold});

  final bool active;
  final bool onGold;

  static const _goldLight = Color(0xFFFFEFC4);
  static const _gold = Color(0xFFF0C96A);
  static const _dark = Color(0xFF2A1D08);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;
    final face = onGold ? _dark : _goldLight;
    final ringAlpha = active ? 1.0 : 0.55;
    final detailed = size.shortestSide >= 34;

    // توهج خارجي ناعم خلف القرص في الأحجام الكبيرة.
    if (detailed) {
      canvas.drawCircle(
        center,
        radius * 0.99,
        Paint()
          ..color = _gold.withOpacity(0.16 * ringAlpha)
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, radius * 0.16),
      );
    }

    // القرص المتدرج بإضاءة علوية.
    final discRect = Rect.fromCircle(center: center, radius: radius * 0.96);
    canvas.drawCircle(
      center,
      radius * 0.96,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.35, -0.45),
          radius: 1.15,
          colors: onGold
              ? const <Color>[
                  Color(0xFFFFE7B0),
                  Color(0xFFF0C96A),
                  Color(0xFFB9822C),
                ]
              : const <Color>[
                  Color(0xFF7A5A1E),
                  Color(0xFF3A2A0E),
                  Color(0xFF140D04),
                ],
        ).createShader(discRect),
    );

    // حلقة خارجية متدرجة وحلقة داخلية رفيعة.
    canvas.drawCircle(
      center,
      radius * 0.93,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1.1, radius * 0.065)
        ..shader = const SweepGradient(
          colors: <Color>[
            Color(0xFFFFEFC4),
            Color(0xFFC99635),
            Color(0xFFFFEFC4),
            Color(0xFF8A6420),
            Color(0xFFFFEFC4),
          ],
        ).createShader(discRect),
    );
    canvas.drawCircle(
      center,
      radius * 0.80,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, radius * 0.032)
        ..color = (onGold ? _dark : _gold).withOpacity(0.55 * ringAlpha),
    );

    // إكليل غار: أوراق صغيرة على قوسين جانبيين (كبير فقط).
    if (detailed) {
      final leafPaint = Paint()
        ..color = face.withOpacity(0.75);
      for (final side in const <double>[-1, 1]) {
        for (var i = 0; i < 4; i++) {
          final angle = math.pi * (0.78 - i * 0.17) * side +
              (side < 0 ? math.pi : 0);
          final leafCenter = center +
              Offset(
                math.cos(angle) * radius * 0.66,
                math.sin(angle) * radius * 0.66,
              );
          canvas.save();
          canvas.translate(leafCenter.dx, leafCenter.dy);
          canvas.rotate(angle + math.pi / 2);
          canvas.drawOval(
            Rect.fromCenter(
              center: Offset.zero,
              width: radius * 0.11,
              height: radius * 0.22,
            ),
            leafPaint,
          );
          canvas.restore();
        }
      }
    }

    // معيّن ✦ على الجبين بلمعة مركزية.
    final diamondCenter = center + Offset(0, -radius * 0.40);
    final d = radius * (detailed ? 0.14 : 0.16);
    final diamond = Path()
      ..moveTo(diamondCenter.dx, diamondCenter.dy - d)
      ..lineTo(diamondCenter.dx + d * 0.52, diamondCenter.dy)
      ..lineTo(diamondCenter.dx, diamondCenter.dy + d)
      ..lineTo(diamondCenter.dx - d * 0.52, diamondCenter.dy)
      ..close();
    canvas.drawPath(diamond, Paint()..color = face);
    if (detailed) {
      canvas.drawCircle(
        diamondCenter,
        d * 0.22,
        Paint()..color = onGold ? _goldLight : _dark,
      );
    }

    // حاجبان مقوسان.
    final browPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = math.max(1, radius * 0.055)
      ..color = face.withOpacity(0.9);
    for (final side in const <double>[-1, 1]) {
      final browCenter =
          center + Offset(side * radius * 0.30, -radius * 0.20);
      canvas.drawArc(
        Rect.fromCenter(
          center: browCenter,
          width: radius * 0.38,
          height: radius * 0.26,
        ),
        math.pi * 1.12,
        math.pi * 0.76,
        false,
        browPaint,
      );
    }

    // عينان لوزيتان ببؤبؤ ولمعة.
    for (final side in const <double>[-1, 1]) {
      final eyeCenter = center + Offset(side * radius * 0.30, -radius * 0.04);
      final w = radius * 0.175;
      final h = radius * 0.105;
      final eye = Path()
        ..moveTo(eyeCenter.dx - w, eyeCenter.dy)
        ..quadraticBezierTo(
            eyeCenter.dx, eyeCenter.dy - h, eyeCenter.dx + w, eyeCenter.dy)
        ..quadraticBezierTo(
            eyeCenter.dx, eyeCenter.dy + h, eyeCenter.dx - w, eyeCenter.dy)
        ..close();
      canvas.drawPath(eye, Paint()..color = face);
      if (detailed) {
        canvas.drawCircle(
          eyeCenter,
          radius * 0.055,
          Paint()..color = onGold ? _goldLight : _dark,
        );
        canvas.drawCircle(
          eyeCenter + Offset(radius * 0.02, -radius * 0.02),
          radius * 0.02,
          Paint()..color = face,
        );
      }
    }

    // ابتسامة قوسية رفيعة.
    canvas.drawArc(
      Rect.fromCenter(
        center: center + Offset(0, radius * 0.14),
        width: radius * 0.70,
        height: radius * 0.54,
      ),
      math.pi * 0.16,
      math.pi * 0.68,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(1.2, radius * 0.075)
        ..color = face,
    );

    // بريق نجمي صغير أعلى الجانب (كبير فقط).
    if (detailed) {
      final sparkCenter = center + Offset(radius * 0.58, -radius * 0.58);
      final s = radius * 0.11;
      final spark = Path()
        ..moveTo(sparkCenter.dx, sparkCenter.dy - s)
        ..quadraticBezierTo(sparkCenter.dx, sparkCenter.dy,
            sparkCenter.dx + s, sparkCenter.dy)
        ..quadraticBezierTo(sparkCenter.dx, sparkCenter.dy,
            sparkCenter.dx, sparkCenter.dy + s)
        ..quadraticBezierTo(sparkCenter.dx, sparkCenter.dy,
            sparkCenter.dx - s, sparkCenter.dy)
        ..quadraticBezierTo(sparkCenter.dx, sparkCenter.dy,
            sparkCenter.dx, sparkCenter.dy - s)
        ..close();
      canvas.drawPath(spark, Paint()..color = face.withOpacity(0.9));
    }
  }

  @override
  bool shouldRepaint(_AramFacePainter oldDelegate) =>
      oldDelegate.active != active || oldDelegate.onGold != onGold;
}
