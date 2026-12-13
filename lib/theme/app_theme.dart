import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AppColors {
  // الوضع النهاري: ورق كريمي دافئ + أخضر زمردي + ذهبي هادئ
  static const lightBg = Color(0xFFFBF9F5);
  static const lightCard = Color(0xFFFFFFFF);
  static const primaryEmerald = Color(0xFF146C43);
  static const softEmerald = Color(0xFFE8F3ED);
  static const warmGold = Color(0xFFC59B27);
  static const lightText = Color(0xFF1B2420);
  static const lightSubtext = Color(0xFF5C6B64);

  // الوضع الليلي: فحمي دافئ متناغم مع شاشة «اليوم» + ذهبي وزمردي هادئ
  static const darkBg = Color(0xFF0B0B0A);
  static const darkCard = Color(0xFF161513);
  static const darkPrimary = Color(0xFFC59B48);
  static const darkGold = Color(0xFFD9B24C);
  static const darkText = Color(0xFFF4F1EA);
  static const darkSubtext = Color(0xFFA69E8E);
}

class AppTheme {
  static const List<String> supportedFonts = [
    'Amiri',
    'Cairo',
    'Tajawal',
    'Almarai',
  ];

  static TextTheme _fontTextTheme(String fontFamily, TextTheme? base) {
    switch (fontFamily) {
      case 'Amiri':
        return GoogleFonts.amiriTextTheme(base);
      case 'Tajawal':
        return GoogleFonts.tajawalTextTheme(base);
      case 'Almarai':
        return GoogleFonts.almaraiTextTheme(base);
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
  }) {
    switch (fontFamily) {
      case 'Amiri':
        return GoogleFonts.amiri(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
          height: height,
        );
      case 'Tajawal':
        return GoogleFonts.tajawal(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
          height: height,
        );
      case 'Almarai':
        return GoogleFonts.almarai(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
          height: height,
        );
      case 'Cairo':
      default:
        return GoogleFonts.cairo(
          fontSize: fontSize,
          fontWeight: fontWeight,
          color: color,
          height: height,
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
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF141311),
        foregroundColor: AppColors.darkText,
        elevation: 0,
      ),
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
          side: BorderSide(color: AppColors.darkPrimary.withOpacity(0.14)),
        ),
      ),
      textTheme: baseText.apply(
        bodyColor: AppColors.darkText,
        displayColor: AppColors.darkText,
        fontSizeFactor: fontScale,
      ),
    );
  }

  static TextStyle dhikrTextStyle(BuildContext context, double fontScale) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return GoogleFonts.amiri(
      fontSize: 24 * fontScale,
      height: 1.85,
      fontWeight: FontWeight.w600,
      color: isDark ? AppColors.darkText : AppColors.lightText,
    );
  }
}
