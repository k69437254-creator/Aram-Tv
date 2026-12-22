import 'dart:math' as math;

import 'package:flutter/material.dart';

/// وجه المساعد Aram: رسم ذهبي فخم بهوية التطبيق (حلقة مزدوجة، عينان
/// لوزيتان، معيّن ✦ على الجبين، ابتسامة رفيعة) بدل أيقونة الروبوت
/// الجاهزة. بلا أصول خارجية وبلا أنيميشن حفاظاً على الأداء، ويبقى
/// مقروءاً في الأحجام الصغيرة بحذف الزخارف الجانبية تلقائياً.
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

  static const _goldLight = Color(0xFFFFE7B0);
  static const _gold = Color(0xFFF0C96A);
  static const _goldDeep = Color(0xFFC99635);
  static const _dark = Color(0xFF2A1D08);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2;
    final face = onGold ? _dark : _goldLight;
    final ringAlpha = active ? 1.0 : 0.55;

    // القرص.
    final discPaint = Paint()
      ..shader = RadialGradient(
        colors: onGold
            ? const <Color>[Color(0xFFFFD98A), Color(0xFFC99635)]
            : const <Color>[Color(0xFF6B4E16), Color(0xFF171006)],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    canvas.drawCircle(center, radius, discPaint);

    // حلقة مزدوجة ذهبية.
    canvas.drawCircle(
      center,
      radius - radius * 0.03,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, radius * 0.05)
        ..color = (onGold ? _goldLight : _gold).withOpacity(ringAlpha),
    );
    canvas.drawCircle(
      center,
      radius * 0.84,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(0.8, radius * 0.035)
        ..color = _goldDeep.withOpacity(0.75 * ringAlpha),
    );

    // قوسا غار جانبيان في الأحجام الكبيرة فقط.
    if (size.shortestSide >= 34) {
      final arcPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(1, radius * 0.055)
        ..color = face.withOpacity(0.65);
      final arcRect = Rect.fromCircle(center: center, radius: radius * 0.70);
      canvas.drawArc(arcRect, math.pi * 0.72, math.pi * 0.56, false, arcPaint);
      canvas.drawArc(arcRect, -math.pi * 0.28, math.pi * 0.56, false, arcPaint);
    }

    // معيّن ✦ على الجبين.
    final diamondCenter = center + Offset(0, -radius * 0.42);
    final d = radius * 0.13;
    final diamond = Path()
      ..moveTo(diamondCenter.dx, diamondCenter.dy - d)
      ..lineTo(diamondCenter.dx + d * 0.55, diamondCenter.dy)
      ..lineTo(diamondCenter.dx, diamondCenter.dy + d)
      ..lineTo(diamondCenter.dx - d * 0.55, diamondCenter.dy)
      ..close();
    canvas.drawPath(diamond, Paint()..color = face);

    // عينان لوزيتان.
    final eyePaint = Paint()..color = face;
    for (final side in const <double>[-1, 1]) {
      final eyeCenter =
          center + Offset(side * radius * 0.30, -radius * 0.05);
      final w = radius * 0.17;
      final h = radius * 0.10;
      final eye = Path()
        ..moveTo(eyeCenter.dx - w, eyeCenter.dy)
        ..quadraticBezierTo(
            eyeCenter.dx, eyeCenter.dy - h, eyeCenter.dx + w, eyeCenter.dy)
        ..quadraticBezierTo(
            eyeCenter.dx, eyeCenter.dy + h, eyeCenter.dx - w, eyeCenter.dy)
        ..close();
      canvas.drawPath(eye, eyePaint);
    }

    // ابتسامة قوسية رفيعة.
    canvas.drawArc(
      Rect.fromCenter(
        center: center + Offset(0, radius * 0.16),
        width: radius * 0.72,
        height: radius * 0.52,
      ),
      math.pi * 0.18,
      math.pi * 0.64,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = math.max(1.1, radius * 0.07)
        ..color = face,
    );
  }

  @override
  bool shouldRepaint(_AramFacePainter oldDelegate) =>
      oldDelegate.active != active || oldDelegate.onGold != onGold;
}
