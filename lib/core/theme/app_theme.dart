import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// هوية Aram TV: فحمي عميق مع ذهبي شامبانيا ولمسات زمردية هادئة.
class AppColors {
  AppColors._();

  static const Color backgroundDeep = Color(0xFF070A10);
  static const Color backgroundPanel = Color(0xFF0D1420);
  static const Color backgroundElevated = Color(0xFF151F2E);

  static const Color goldHairline = Color(0xFF9A7D45);
  static const Color skyHairline = Color(0xFF426A76);

  static const Color accentPrimary = Color(0xFFD8B56A);
  static const Color accentGold = Color(0xFFF0D397);
  static const Color accentMint = Color(0xFF49D6C3);

  static const Color textPrimary = Color(0xFFF7F3EA);
  static const Color textSecondary = Color(0xFFB6BECC);
  static const Color textMuted = Color(0xFF798496);

  static const Color success = Color(0xFF45D6A5);
  static const Color warning = Color(0xFFF2BD62);
  static const Color danger = Color(0xFFF16D78);

  static const Color encryptedBadge = Color(0xFF798496);
  static const Color ftaBadge = Color(0xFFD8B56A);

  static RadialGradient ambientGlow(Color seed) {
    return RadialGradient(
      colors: [seed.withOpacity(0.24), Colors.transparent],
      radius: 1.18,
    );
  }
}

class AppTypography {
  AppTypography._();

  static const String tabularFeatures = 'tnum';

  static TextStyle tabularNumbers({
    double size = 14,
    FontWeight weight = FontWeight.w600,
    Color color = AppColors.textPrimary,
  }) {
    return TextStyle(
      fontFamily: 'sans-serif',
      fontSize: size,
      fontWeight: weight,
      color: color,
      fontFeatures: const [FontFeature.tabularFigures()],
      letterSpacing: 0.2,
    );
  }
}

/// الثيم الموحد للهاتف والتلفاز؛ لا يغيّر منطق الشاشات أو تدفق البيانات.
class AppTheme {
  AppTheme._();

  static ThemeData dark() {
    final base = ThemeData.dark(useMaterial3: true);
    final textTheme = GoogleFonts.ibmPlexSansArabicTextTheme(
      base.textTheme.apply(
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      ),
    );

    return base.copyWith(
      scaffoldBackgroundColor: AppColors.backgroundDeep,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.linux: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.windows: FadeUpwardsPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AppColors.backgroundPanel,
        foregroundColor: AppColors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleTextStyle: textTheme.titleLarge?.copyWith(
          color: AppColors.textPrimary,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.2,
        ),
        iconTheme: const IconThemeData(color: AppColors.accentPrimary),
      ),
      cardTheme: CardTheme(
        color: AppColors.backgroundPanel,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: AppColors.goldHairline.withOpacity(0.18),
          ),
        ),
      ),
      colorScheme: base.colorScheme.copyWith(
        surface: AppColors.backgroundPanel,
        primary: AppColors.accentPrimary,
        secondary: AppColors.accentMint,
        error: AppColors.danger,
        onPrimary: AppColors.backgroundDeep,
        onSurface: AppColors.textPrimary,
      ),
      textTheme: textTheme,
      primaryTextTheme: GoogleFonts.ibmPlexSansArabicTextTheme(base.primaryTextTheme),
      visualDensity: VisualDensity.standard,
      splashFactory: InkRipple.splashFactory,
      focusColor: AppColors.accentPrimary.withOpacity(0.16),
      dividerColor: Colors.white.withOpacity(0.08),
      iconTheme: const IconThemeData(color: AppColors.textSecondary),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: AppColors.backgroundElevated,
        selectedColor: AppColors.accentPrimary.withOpacity(0.18),
        side: BorderSide(color: AppColors.goldHairline.withOpacity(0.30)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
        labelStyle: const TextStyle(
          color: AppColors.textSecondary,
          fontWeight: FontWeight.w600,
        ),
        secondaryLabelStyle: const TextStyle(
          color: AppColors.accentGold,
          fontWeight: FontWeight.w700,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AppColors.backgroundPanel,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        hintStyle: const TextStyle(color: AppColors.textMuted),
        labelStyle: const TextStyle(color: AppColors.accentGold),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppColors.goldHairline.withOpacity(0.24)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: AppColors.goldHairline.withOpacity(0.24)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.accentPrimary, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.accentPrimary,
          foregroundColor: AppColors.backgroundDeep,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.backgroundElevated,
          foregroundColor: AppColors.accentGold,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
          side: BorderSide(color: AppColors.goldHairline.withOpacity(0.28)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.accentGold,
          minimumSize: const Size(48, 48),
          side: BorderSide(color: AppColors.goldHairline.withOpacity(0.42)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: AppColors.accentPrimary,
          backgroundColor: AppColors.backgroundElevated.withOpacity(0.78),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
          minimumSize: const Size(38, 38),
          padding: const EdgeInsets.all(8),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AppColors.backgroundElevated,
        contentTextStyle: const TextStyle(color: AppColors.textPrimary),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}

/// لوحة زجاجية بضباب خفيف وحد ذهبي وظل ناعم.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.borderRadius = 20,
    this.borderColor = AppColors.goldHairline,
    this.blurSigma = 14,
    this.padding = const EdgeInsets.all(16),
    this.backgroundOpacity = 0.52,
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
            border: Border.all(color: borderColor.withOpacity(0.32), width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.20),
                blurRadius: 20,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: child,
        ),
      ),
    );
  }
}
