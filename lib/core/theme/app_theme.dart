import 'dart:ui';
import 'package:flutter/material.dart';

/// لوحة الألوان السينمائية العميقة لتطبيق Aram Tv.
class AppColors {
  AppColors._();

  static const Color backgroundDeep = Color(0xFF06080D);
  static const Color backgroundPanel = Color(0xFF0D131F);
  static const Color backgroundElevated = Color(0xFF151E2E);

  static const Color goldHairline = Color(0xFFC9A24B);
  static const Color skyHairline = Color(0xFF4FC3F7);

  static const Color accentPrimary = Color(0xFF2FD3C7); // تركواز هادئ
  static const Color accentGold = Color(0xFFD8B35C);

  static const Color textPrimary = Color(0xFFF4F6FB);
  static const Color textSecondary = Color(0xFFA7B0C3);
  static const Color textMuted = Color(0xFF5E6778);

  static const Color success = Color(0xFF34D399);
  static const Color warning = Color(0xFFF2B84B);
  static const Color danger = Color(0xFFE5555A);

  static const Color encryptedBadge = Color(0xFF5E6778);
  static const Color ftaBadge = Color(0xFF2FD3C7);

  /// توهج محيطي ديناميكي يُبنى من لون شعار القناة (Dynamic Ambient Glow).
  static RadialGradient ambientGlow(Color seed) {
    return RadialGradient(
      colors: [seed.withOpacity(0.35), Colors.transparent],
      radius: 1.2,
    );
  }
}

class AppTypography {
  AppTypography._();

  // أرقام جدولية ثابتة العرض لعرض الترددات ومعدل الترميز وأوقات البرامج.
  static const String tabularFeatures = 'tnum';

  static TextStyle tabularNumbers({
    double size = 14,
    FontWeight weight = FontWeight.w600,
    Color color = AppColors.textPrimary,
  }) {
    return TextStyle(
      fontSize: size,
      fontWeight: weight,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
      letterSpacing: 0.2,
    );
  }
}

/// ثيم التطبيق الموحّد (يُستخدم لواجهتي الهاتف والتلفاز، مع تجاوزات محلية
/// للكثافة والحجم عبر [DeviceProfile]).
class AppTheme {
  AppTheme._();

  static ThemeData dark() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: AppColors.backgroundDeep,
      colorScheme: base.colorScheme.copyWith(
        surface: AppColors.backgroundPanel,
        primary: AppColors.accentPrimary,
        secondary: AppColors.accentGold,
        error: AppColors.danger,
      ),
      textTheme: base.textTheme.apply(
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      ),
      visualDensity: VisualDensity.standard,
      splashFactory: InkRipple.splashFactory,
      focusColor: AppColors.accentPrimary.withOpacity(0.18),
    );
  }
}

/// بطاقة زجاجية شفافة ضبابية (Glassmorphism) بحدود دقيقة مضيئة.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.borderRadius = 20,
    this.borderColor = AppColors.goldHairline,
    this.blurSigma = 18,
    this.padding = const EdgeInsets.all(16),
    this.backgroundOpacity = 0.28,
  });

  final Widget child;
  final double borderRadius;
  final Color borderColor;
  final double blurSigma;
  final EdgeInsets padding;
  final double backgroundOpacity;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: AppColors.backgroundElevated.withOpacity(backgroundOpacity),
            borderRadius: BorderRadius.circular(borderRadius),
            border: Border.all(
              color: borderColor.withOpacity(0.35),
              width: 1,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}
