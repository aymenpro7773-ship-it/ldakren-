import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  // الوضع النهاري: ورق كريمي دافئ هادئ ومريح للعين
  static const lightBg = Color(0xFFF3EFE6);
  static const lightCard = Color(0xFFFAF8F3);
  static const primaryEmerald = Color(0xFF2B6E57);
  static const softEmerald = Color(0xFFE4EEE9);
  static const warmGold = Color(0xFFB59449);
  static const lightText = Color(0xFF222B27);
  static const lightSubtext = Color(0xFF5F6E67);

  // الوضع الليلي: كحلي فحمي هادئ مريح للعين
  static const darkBg = Color(0xFF111822);
  static const darkCard = Color(0xFF1A2432);
  static const darkPrimary = Color(0xFF5FA89A);
  static const darkGold = Color(0xFFD1B35C);
  static const darkText = Color(0xFFE8EEF4);
  static const darkSubtext = Color(0xFF91A0B2);
}

class AppTheme {
  static const List<String> supportedFonts = [
    'Cairo',
    'Amiri',
    'Tajawal',
    'Almarai',
    'Readex Pro',
    'Noto Naskh Arabic',
  ];

  static TextTheme _fontTextTheme(String fontFamily, TextTheme? base) {
    switch (fontFamily) {
      case 'Amiri':
        return GoogleFonts.amiriTextTheme(base);
      case 'Tajawal':
        return GoogleFonts.tajawalTextTheme(base);
      case 'Almarai':
        return GoogleFonts.almaraiTextTheme(base);
      case 'Readex Pro':
        return GoogleFonts.readexProTextTheme(base);
      case 'Noto Naskh Arabic':
        return GoogleFonts.notoNaskhArabicTextTheme(base);
      case 'Cairo':
      default:
        return GoogleFonts.cairoTextTheme(base);
    }
  }

  static TextStyle resolveFontStyle(
    String fontFamily, {
    double? fontSize,
    FontWeight? fontWeight,
    Color? color,
    double? height,
    TextDecoration? decoration,
    double? letterSpacing,
    List<Shadow>? shadows,
    FontStyle? fontStyle,
  }) {
    switch (fontFamily) {
      case 'Amiri':
        return GoogleFonts.amiri(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
          height: height,
          decoration: decoration,
          letterSpacing: letterSpacing,
          shadows: shadows,
          fontStyle: fontStyle,
        );
      case 'Tajawal':
        return GoogleFonts.tajawal(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
          height: height,
          decoration: decoration,
          letterSpacing: letterSpacing,
          shadows: shadows,
          fontStyle: fontStyle,
        );
      case 'Almarai':
        return GoogleFonts.almarai(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
          height: height,
          decoration: decoration,
          letterSpacing: letterSpacing,
          shadows: shadows,
          fontStyle: fontStyle,
        );
      case 'Readex Pro':
        return GoogleFonts.readexPro(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
          height: height,
          decoration: decoration,
          letterSpacing: letterSpacing,
          shadows: shadows,
          fontStyle: fontStyle,
        );
      case 'Noto Naskh Arabic':
        return GoogleFonts.notoNaskhArabic(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
          height: height,
          decoration: decoration,
          letterSpacing: letterSpacing,
          shadows: shadows,
          fontStyle: fontStyle,
        );
      case 'Cairo':
      default:
        return GoogleFonts.cairo(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
          height: height,
          decoration: decoration,
          letterSpacing: letterSpacing,
          shadows: shadows,
          fontStyle: fontStyle,
        );
    }
  }

  static ThemeData lightTheme(double fontScale, {String fontFamily = 'Cairo'}) {
    final baseText = _fontTextTheme(fontFamily, ThemeData.light().textTheme);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: AppColors.lightBg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.primaryEmerald,
        brightness: Brightness.light,
        primary: AppColors.primaryEmerald,
        secondary: AppColors.warmGold,
        surface: AppColors.lightCard,
      ),
      cardTheme: CardTheme(
        color: AppColors.lightCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.black.withOpacity(0.05)),
        ),
      ),
      textTheme: baseText.apply(
        bodyColor: AppColors.lightText,
        displayColor: AppColors.lightText,
        fontSizeFactor: fontScale,
      ),
    );
  }

  static ThemeData darkTheme(double fontScale, {String fontFamily = 'Cairo'}) {
    final baseText = _fontTextTheme(fontFamily, ThemeData.dark().textTheme);
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AppColors.darkBg,
      colorScheme: ColorScheme.fromSeed(
        seedColor: AppColors.darkPrimary,
        brightness: Brightness.dark,
        primary: AppColors.darkPrimary,
        secondary: AppColors.darkGold,
        surface: AppColors.darkCard,
      ),
      cardTheme: CardTheme(
        color: AppColors.darkCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withOpacity(0.06)),
        ),
      ),
      textTheme: baseText.apply(
        bodyColor: AppColors.darkText,
        displayColor: AppColors.darkText,
        fontSizeFactor: fontScale,
      ),
    );
  }

  static TextStyle dhikrTextStyle(
    BuildContext context,
    double fontScale, {
    String fontFamily = 'Cairo',
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return resolveFontStyle(
      fontFamily,
      fontSize: 22 * fontScale,
      height: 1.85,
      fontWeight: FontWeight.w600,
      color: isDark ? AppColors.darkText : AppColors.lightText,
    );
  }
}
