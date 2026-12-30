import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

import '../data/adhkar/adhkar_my_notifications.dart';
import '../data/adhkar/wird_items.dart';
import '../theme/app_theme.dart';
import 'azkari_hub_service.dart';
import 'unified_adhan_engine.dart';

enum NotificationStylePreset {
  feminineFloral,
  feminineRoseGold,
  masculineRoyal,
  masculineEmeraldSand,
  customTheme,
}

enum OverlayAnchorPosition {
  top,
  center,
  bottom,
}

enum OverlaySideAlignment {
  right,
  center,
  left,
}

enum OverlayCardSize {
  compact,
  standard,
  large,
}

class SerenityDhikrMeta {
  final String key;
  final String label;
  final int coinCount;
  final int primaryColorValue;
  final int sparkColorValue;
  final bool isSilverCoin;
  final bool showRing;

  const SerenityDhikrMeta({
    required this.key,
    required this.label,
    required this.coinCount,
    required this.primaryColorValue,
    required this.sparkColorValue,
    this.isSilverCoin = false,
    this.showRing = false,
  });
}

class GoldCoinBurstWidget extends StatefulWidget {
  final SerenityDhikrMeta meta;
  final VoidCallback? onCompleted;
  final double width;
  final double height;

  const GoldCoinBurstWidget({
    super.key,
    required this.meta,
    this.onCompleted,
    this.width = 260,
    this.height = 210,
  });

  @override
  State<GoldCoinBurstWidget> createState() => _GoldCoinBurstWidgetState();
}

class _GoldCoinBurstWidgetState extends State<GoldCoinBurstWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    final int ms = widget.meta.coinCount >= 10 ? 1150 : 950;
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: ms),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          widget.onCompleted?.call();
        }
      });
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => CustomPaint(
            painter: _GoldCoinBurstPainter(
              progress: Curves.easeOut.transform(_controller.value),
              meta: widget.meta,
            ),
          ),
        ),
      ),
    );
  }
}

class _GoldCoinBurstPainter extends CustomPainter {
  final double progress;
  final SerenityDhikrMeta meta;

  static const List<double> _angles = <double>[
    -1.57, -1.24, -1.90, -0.92, -2.22,
    -0.62, -2.52, -1.42, -1.72, -1.08,
  ];
  static const List<double> _speeds = <double>[
    1.00, 0.92, 0.95, 0.86, 0.88,
    0.76, 0.78, 0.68, 0.72, 0.82,
  ];

  const _GoldCoinBurstPainter({
    required this.progress,
    required this.meta,
  });

  void _drawStar4(
    Canvas canvas,
    Offset center,
    double outerR,
    Color color,
    double opacity,
  ) {
    if (opacity <= 0.01 || outerR <= 0.5) return;
    final double innerR = outerR * 0.30;
    final Path path = Path();
    for (int i = 0; i < 8; i++) {
      final double r = i.isEven ? outerR : innerR;
      final double ang = i * (math.pi / 4.0) - (math.pi / 2.0);
      final double px = center.dx + math.cos(ang) * r;
      final double py = center.dy + math.sin(ang) * r;
      if (i == 0) {
        path.moveTo(px, py);
      } else {
        path.lineTo(px, py);
      }
    }
    path.close();
    final Paint paint = Paint()
      ..isAntiAlias = true
      ..color = color.withOpacity(opacity.clamp(0.0, 1.0));
    canvas.drawPath(path, paint);
  }

  void _drawCoin(
    Canvas canvas,
    Offset center,
    double radius,
    double spinRad,
    double opacity,
    bool isSilver,
  ) {
    final double op = opacity.clamp(0.0, 1.0);
    if (op <= 0.02 || radius <= 1.0) return;
    final double cosVal = math.cos(spinRad);
    final double scaleX = cosVal.abs().clamp(0.16, 1.0);

    canvas.save();
    canvas.translate(center.dx, center.dy);

    final Color glow =
        isSilver ? const Color(0xFF7DD3FC) : const Color(0xFFFDE047);
    canvas.drawCircle(
      Offset.zero,
      radius * 1.9,
      Paint()
        ..shader = RadialGradient(
          colors: [glow.withOpacity(0.45 * op), glow.withOpacity(0.0)],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius * 1.9)),
    );

    canvas.scale(scaleX, 1.0);

    final double edgeShift = (cosVal >= 0 ? 1.0 : -1.0) * (1.0 - scaleX) * radius * 0.55;
    canvas.drawCircle(
      Offset(edgeShift, 0),
      radius,
      Paint()
        ..color = (isSilver ? const Color(0xFF64748B) : const Color(0xFF92400E))
            .withOpacity(op),
    );

    final List<Color> rimCols = isSilver
        ? [
            Colors.white.withOpacity(op),
            const Color(0xFF94A3B8).withOpacity(op),
            const Color(0xFF475569).withOpacity(op),
          ]
        : [
            const Color(0xFFFEF08A).withOpacity(op),
            const Color(0xFFF59E0B).withOpacity(op),
            const Color(0xFFB45309).withOpacity(op),
          ];
    canvas.drawCircle(
      Offset.zero,
      radius,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: rimCols,
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius)),
    );

    final double innerR = radius * 0.78;
    final List<Color> faceCols = isSilver
        ? [
            const Color(0xFFF0F9FF).withOpacity(op),
            const Color(0xFF7DD3FC).withOpacity(op),
          ]
        : [
            const Color(0xFFFEF9C3).withOpacity(op),
            const Color(0xFFF59E0B).withOpacity(op),
          ];
    canvas.drawCircle(
      Offset.zero,
      innerR,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.25, -0.30),
          radius: 1.2,
          colors: faceCols,
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: innerR)),
    );

    canvas.drawCircle(
      Offset.zero,
      innerR * 0.90,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..color = (isSilver ? const Color(0xFF0284C7) : const Color(0xFFB45309))
            .withOpacity(0.65 * op),
    );

    _drawStar4(
      canvas,
      Offset.zero,
      innerR * 0.56,
      isSilver ? Colors.white : const Color(0xFFFEF08A),
      0.92 * op,
    );

    canvas.drawArc(
      Rect.fromCircle(center: Offset.zero, radius: innerR * 0.72),
      -2.53,
      1.02,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.0
        ..color = Colors.white.withOpacity(0.78 * op),
    );

    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double cx = size.width / 2.0;
    final double baseY = size.height * 0.66;
    final double t = progress.clamp(0.0, 1.0);
    const double heroR = 21.0;
    final Color spark = Color(meta.sparkColorValue);

    if (meta.coinCount >= 10) {
      if (t < 0.24) {
        final double p = t / 0.24;
        final double ease = 1.0 - (1.0 - p) * (1.0 - p);
        final double riseY = baseY - (44.0 * ease);
        final double pop = 0.45 + (0.72 * ease);
        _drawCoin(canvas, Offset(cx, riseY), heroR * pop, p * 4.5, 1.0, false);
      } else {
        final double bp = ((t - 0.24) / 0.76).clamp(0.0, 1.0);
        final double burstY0 = baseY - 44.0;
        if (bp < 0.26) {
          final double fOp = 1.0 - bp / 0.26;
          final double fR = 16.0 + 62.0 * (bp / 0.26);
          canvas.drawCircle(
            Offset(cx, burstY0),
            fR,
            Paint()
              ..shader = RadialGradient(
                colors: [
                  Colors.white.withOpacity(0.82 * fOp),
                  const Color(0xFFFEF08A).withOpacity(0.45 * fOp),
                  const Color(0xFFF59E0B).withOpacity(0.0),
                ],
              ).createShader(Rect.fromCircle(center: Offset(cx, burstY0), radius: fR)),
          );
        }
        final double fade = bp < 0.62 ? 1.0 : (1.0 - (bp - 0.62) / 0.38);
        for (int i = 0; i < 10; i++) {
          final double ang = _angles[i];
          final double spd = _speeds[i];
          final double dist = 94.0 * spd * (1.0 - (1.0 - bp) * (1.0 - bp));
          final double gx = cx + math.cos(ang) * dist * 1.05;
          final double gy = burstY0 + math.sin(ang) * dist * 0.90 + (62.0 * bp * bp);
          final double miniR = (11.5 + (i % 3) * 1.8) * (0.95 - bp * 0.22);
          _drawCoin(
            canvas,
            Offset(gx, gy),
            miniR,
            bp * (7.5 + (i % 4) * 1.7) + i * 0.6,
            fade,
            false,
          );
        }
        for (int s = 0; s < 8; s++) {
          final double ang = s * (math.pi / 4.0) + 0.22;
          final double dist = 28.0 + 76.0 * bp;
          final Offset pos = Offset(
            cx + math.cos(ang) * dist,
            burstY0 + math.sin(ang) * dist - 14.0 * bp,
          );
          _drawStar4(canvas, pos, 7.5 * (1.0 - bp * 0.55), spark, 0.94 * fade);
        }
      }
    } else {
      if (t < 0.44) {
        final double p = t / 0.44;
        final double ease = 1.0 - (1.0 - p) * (1.0 - p);
        final double riseY = baseY - (56.0 * ease);
        final double pop = 0.50 + (0.58 * ease);
        _drawCoin(
          canvas,
          Offset(cx, riseY),
          heroR * pop,
          p * 7.8,
          1.0,
          meta.isSilverCoin,
        );
        if (p > 0.25) {
          _drawStar4(
            canvas,
            Offset(cx + 22.0, riseY - 14.0),
            6.5,
            spark,
            ((p - 0.25) / 0.75) * 0.80,
          );
        }
      } else {
        final double bp = ((t - 0.44) / 0.56).clamp(0.0, 1.0);
        final double burstY0 = baseY - 56.0;
        final double fade = (1.0 - bp * bp).clamp(0.0, 1.0);
        if (bp < 0.35) {
          final double fR = heroR * (1.0 + bp * 1.15) * 1.5;
          final double fOp = 1.0 - bp / 0.35;
          canvas.drawCircle(
            Offset(cx, burstY0),
            fR,
            Paint()
              ..shader = RadialGradient(
                colors: [
                  Colors.white.withOpacity(0.86 * fOp),
                  spark.withOpacity(0.45 * fOp),
                  spark.withOpacity(0.0),
                ],
              ).createShader(Rect.fromCircle(center: Offset(cx, burstY0), radius: fR)),
          );
        }
        if (meta.showRing) {
          canvas.drawCircle(
            Offset(cx, burstY0),
            20.0 + 56.0 * bp,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.6 * (1.0 - bp * 0.5)
              ..color = spark.withOpacity(0.82 * fade),
          );
        }
        for (int i = 0; i < 8; i++) {
          final double ang = i * (math.pi / 4.0);
          final double dist = 14.0 + 68.0 * (1.0 - (1.0 - bp) * (1.0 - bp));
          final Offset pos = Offset(
            cx + math.cos(ang) * dist,
            burstY0 + math.sin(ang) * dist - (8.0 * bp),
          );
          _drawStar4(
            canvas,
            pos,
            9.5 * (1.0 - bp * 0.42),
            i.isEven ? spark : Colors.white,
            fade,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _GoldCoinBurstPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.meta.key != meta.key;
}

double _safeDouble(dynamic value, double fallback, double min, double max) {
  if (value is num && value.isFinite) {
    return value.toDouble().clamp(min, max);
  }
  final parsed = double.tryParse(value?.toString() ?? '');
  if (parsed != null && parsed.isFinite) {
    return parsed.clamp(min, max);
  }
  return fallback.clamp(min, max);
}

int _safeInt(dynamic value, int fallback, int min, int max) {
  if (value is int) {
    return value.clamp(min, max);
  }
  if (value is num && value.isFinite) {
    return value.round().clamp(min, max);
  }
  final parsed = int.tryParse(value?.toString() ?? '');
  if (parsed != null) {
    return parsed.clamp(min, max);
  }
  return fallback.clamp(min, max);
}

double computeBalancedAlertScale(double rawScale) {
  final double safeRaw = _safeDouble(rawScale, 0.72, 0.1, 100.0);
  final double percent = safeRaw > 2.0 ? safeRaw : safeRaw * 100.0;
  final double clampedPercent = percent.clamp(55.0, 100.0);
  final double ratio = (clampedPercent - 55.0) / (100.0 - 55.0);
  return (0.82 + ratio * (1.28 - 0.82)).clamp(0.80, 1.32);
}

double computeBalancedAlertFontSize({
  required double baseSize,
  required double alertScale,
  double appFontScale = 1.0,
}) {
  final double scale = computeBalancedAlertScale(alertScale);
  final double safeAppScale = _safeDouble(appFontScale, 1.0, 0.85, 1.35);
  return (baseSize * scale * safeAppScale).clamp(12.0, 26.0);
}

class AzkariSettingsConfig {
  final NotificationStylePreset stylePreset;
  final OverlayAnchorPosition anchorPosition;
  final OverlaySideAlignment sideAlignment;
  final OverlayCardSize cardSize;
  final double cardScaleFactor;
  final String colorName;
  final String iconShapeName;
  final bool showOrnaments;
  final bool progressiveHighlightEnabled;
  final bool showAboveApps;
  final bool soundEnabled;
  final bool vibrationEnabled;

  final int customPrimaryColor;
  final int customSecondaryColor;
  final int customSurfaceStartColor;
  final int customSurfaceEndColor;
  final int customBorderColor;
  final int customTextColor;
  final int customIconColor;

  final double customAlignmentX;
  final double customAlignmentY;
  final bool useCustomAlignment;

  final String themeMode;
  final String fontFamily;
  final String alertFontFamily;
  final double appFontScale;
  final bool compassAutoCalibrate;
  final bool prayerTimesReminderEnabled;
  final int prayerReminderMinutesBefore;
  final bool tasbihHapticEnabled;
  final int tasbihDefaultTarget;

  final bool generalNotifications;
  final bool morningNotifications;
  final bool eveningNotifications;
  final bool wirdNotifications;
  final bool periodicNotifications;
  final bool backgroundWorkEnabled;

  final int morningHour;
  final int morningMinute;
  final int eveningHour;
  final int eveningMinute;
  final int wirdHour;
  final int wirdMinute;
  final int wirdTargetCount;
  final int wirdSnoozeMinutes;
  final int intervalMinutes;

  const AzkariSettingsConfig({
    this.stylePreset = NotificationStylePreset.masculineRoyal,
    this.anchorPosition = OverlayAnchorPosition.top,
    this.sideAlignment = OverlaySideAlignment.center,
    this.cardSize = OverlayCardSize.standard,
    this.cardScaleFactor = 0.72,
    this.colorName = 'زمردي',
    this.iconShapeName = 'هلال',
    this.showOrnaments = false,
    this.progressiveHighlightEnabled = true,
    this.showAboveApps = false,
    this.soundEnabled = true,
    this.vibrationEnabled = true,
    this.customPrimaryColor = 0xFF0F766E,
    this.customSecondaryColor = 0xFFD97706,
    this.customSurfaceStartColor = 0xFFFFFFFF,
    this.customSurfaceEndColor = 0xFFF0FDFA,
    this.customBorderColor = 0xFF2DD4BF,
    this.customTextColor = 0xFF102A27,
    this.customIconColor = 0xFF14B8A6,
    this.customAlignmentX = 0.0,
    this.customAlignmentY = -0.75,
    this.useCustomAlignment = false,
    this.themeMode = 'dark',
    this.fontFamily = 'Cairo',
    this.alertFontFamily = 'Cairo',
    this.appFontScale = 1.0,
    this.compassAutoCalibrate = true,
    this.prayerTimesReminderEnabled = true,
    this.prayerReminderMinutesBefore = 10,
    this.tasbihHapticEnabled = true,
    this.tasbihDefaultTarget = 33,
    this.generalNotifications = true,
    this.morningNotifications = true,
    this.eveningNotifications = true,
    this.wirdNotifications = true,
    this.periodicNotifications = true,
    this.backgroundWorkEnabled = true,
    this.morningHour = 6,
    this.morningMinute = 0,
    this.eveningHour = 16,
    this.eveningMinute = 30,
    this.wirdHour = 20,
    this.wirdMinute = 0,
    this.wirdTargetCount = 100,
    this.wirdSnoozeMinutes = 60,
    this.intervalMinutes = 10,
  });

  double get effectiveScale => computeBalancedAlertScale(cardScaleFactor);

  double get safeFontScale {
    return _safeDouble(appFontScale, 1.0, 0.85, 1.35);
  }

  TextStyle buildTextStyle({
    double baseFontSize = 13.0,
    double extraScale = 1.0,
    FontWeight? fontWeight,
    Color? color,
    double? height,
  }) {
    final resolvedSize = computeBalancedAlertFontSize(
      baseSize: baseFontSize,
      alertScale: cardScaleFactor * _safeDouble(extraScale, 1.0, 0.5, 2.0),
      appFontScale: safeFontScale,
    );
    return AppTheme.resolveFontStyle(
      alertFontFamily,
      fontSize: resolvedSize,
      fontWeight: fontWeight,
      color: color,
      height: height ?? 1.3,
    );
  }

  AzkariSettingsConfig copyWith({
    NotificationStylePreset? stylePreset,
    OverlayAnchorPosition? anchorPosition,
    OverlaySideAlignment? sideAlignment,
    OverlayCardSize? cardSize,
    double? cardScaleFactor,
    String? colorName,
    String? iconShapeName,
    bool? showOrnaments,
    bool? progressiveHighlightEnabled,
    bool? showAboveApps,
    bool? soundEnabled,
    bool? vibrationEnabled,
    int? customPrimaryColor,
    int? customSecondaryColor,
    int? customSurfaceStartColor,
    int? customSurfaceEndColor,
    int? customBorderColor,
    int? customTextColor,
    int? customIconColor,
    double? customAlignmentX,
    double? customAlignmentY,
    bool? useCustomAlignment,
    String? themeMode,
    String? fontFamily,
    String? alertFontFamily,
    double? appFontScale,
    bool? compassAutoCalibrate,
    bool? prayerTimesReminderEnabled,
    int? prayerReminderMinutesBefore,
    bool? tasbihHapticEnabled,
    int? tasbihDefaultTarget,
    bool? generalNotifications,
    bool? morningNotifications,
    bool? eveningNotifications,
    bool? wirdNotifications,
    bool? periodicNotifications,
    bool? backgroundWorkEnabled,
    int? morningHour,
    int? morningMinute,
    int? eveningHour,
    int? eveningMinute,
    int? wirdHour,
    int? wirdMinute,
    int? wirdTargetCount,
    int? wirdSnoozeMinutes,
    int? intervalMinutes,
  }) {
    final nextScale =
        _safeDouble(cardScaleFactor ?? this.cardScaleFactor, 0.72, 0.55, 1.0);
    final rawAppFont = fontFamily ?? this.fontFamily;
    final rawAlertFont = alertFontFamily ?? this.alertFontFamily;
    final safeAppFont =
        (rawAppFont.isEmpty || rawAppFont == 'Arial') ? 'Cairo' : rawAppFont;
    final safeAlertFont = (rawAlertFont.isEmpty || rawAlertFont == 'Arial')
        ? 'Cairo'
        : rawAlertFont;
    return AzkariSettingsConfig(
      stylePreset: stylePreset ?? this.stylePreset,
      anchorPosition: anchorPosition ?? this.anchorPosition,
      sideAlignment: sideAlignment ?? this.sideAlignment,
      cardSize: cardSize ?? this.cardSize,
      cardScaleFactor: nextScale,
      colorName: (colorName ?? this.colorName).isNotEmpty
          ? (colorName ?? this.colorName)
          : 'زمردي',
      iconShapeName: (iconShapeName ?? this.iconShapeName).isNotEmpty
          ? (iconShapeName ?? this.iconShapeName)
          : 'هلال',
      showOrnaments: showOrnaments ?? this.showOrnaments,
      progressiveHighlightEnabled:
          progressiveHighlightEnabled ?? this.progressiveHighlightEnabled,
      showAboveApps: showAboveApps ?? this.showAboveApps,
      soundEnabled: soundEnabled ?? this.soundEnabled,
      vibrationEnabled: vibrationEnabled ?? this.vibrationEnabled,
      customPrimaryColor: customPrimaryColor ?? this.customPrimaryColor,
      customSecondaryColor: customSecondaryColor ?? this.customSecondaryColor,
      customSurfaceStartColor:
          customSurfaceStartColor ?? this.customSurfaceStartColor,
      customSurfaceEndColor:
          customSurfaceEndColor ?? this.customSurfaceEndColor,
      customBorderColor: customBorderColor ?? this.customBorderColor,
      customTextColor: customTextColor ?? this.customTextColor,
      customIconColor: customIconColor ?? this.customIconColor,
      customAlignmentX: _safeDouble(
          customAlignmentX ?? this.customAlignmentX, 0.0, -1.0, 1.0),
      customAlignmentY: _safeDouble(
          customAlignmentY ?? this.customAlignmentY, -0.75, -1.0, 1.0),
      useCustomAlignment: useCustomAlignment ?? this.useCustomAlignment,
      themeMode: (themeMode ?? this.themeMode).isNotEmpty
          ? (themeMode ?? this.themeMode)
          : 'dark',
      fontFamily: safeAppFont,
      alertFontFamily: safeAlertFont,
      appFontScale:
          _safeDouble(appFontScale ?? this.appFontScale, 1.0, 0.85, 1.35),
      compassAutoCalibrate: compassAutoCalibrate ?? this.compassAutoCalibrate,
      prayerTimesReminderEnabled:
          prayerTimesReminderEnabled ?? this.prayerTimesReminderEnabled,
      prayerReminderMinutesBefore: _safeInt(
          prayerReminderMinutesBefore ?? this.prayerReminderMinutesBefore,
          10,
          0,
          60),
      tasbihHapticEnabled: tasbihHapticEnabled ?? this.tasbihHapticEnabled,
      tasbihDefaultTarget: _safeInt(
          tasbihDefaultTarget ?? this.tasbihDefaultTarget, 33, 1, 10000),
      generalNotifications: generalNotifications ?? this.generalNotifications,
      morningNotifications: morningNotifications ?? this.morningNotifications,
      eveningNotifications: eveningNotifications ?? this.eveningNotifications,
      wirdNotifications: wirdNotifications ?? this.wirdNotifications,
      periodicNotifications:
          periodicNotifications ?? this.periodicNotifications,
      backgroundWorkEnabled:
          backgroundWorkEnabled ?? this.backgroundWorkEnabled,
      morningHour: _safeInt(morningHour ?? this.morningHour, 6, 0, 23),
      morningMinute: _safeInt(morningMinute ?? this.morningMinute, 0, 0, 59),
      eveningHour: _safeInt(eveningHour ?? this.eveningHour, 16, 0, 23),
      eveningMinute: _safeInt(eveningMinute ?? this.eveningMinute, 30, 0, 59),
      wirdHour: _safeInt(wirdHour ?? this.wirdHour, 20, 0, 23),
      wirdMinute: _safeInt(wirdMinute ?? this.wirdMinute, 0, 0, 59),
      wirdTargetCount:
          _safeInt(wirdTargetCount ?? this.wirdTargetCount, 100, 1, 10000),
      wirdSnoozeMinutes:
          _safeInt(wirdSnoozeMinutes ?? this.wirdSnoozeMinutes, 60, 15, 180),
      intervalMinutes:
          _safeInt(intervalMinutes ?? this.intervalMinutes, 10, 1, 240),
    );
  }
}

typedef NotificationAppearanceConfig = AzkariSettingsConfig;

class NotificationPalette {
  final Color primaryColor;
  final Color secondaryColor;
  final Color surfaceStart;
  final Color surfaceEnd;
  final Color borderColor;
  final Color textColor;
  final Color mutedTextColor;
  final Color badgeBg;
  final Color badgeText;
  final String ornamentGlyph;
  final String styleLabel;

  const NotificationPalette({
    required this.primaryColor,
    required this.secondaryColor,
    required this.surfaceStart,
    required this.surfaceEnd,
    required this.borderColor,
    required this.textColor,
    required this.mutedTextColor,
    required this.badgeBg,
    required this.badgeText,
    required this.ornamentGlyph,
    required this.styleLabel,
  });

  static NotificationPalette fromConfig(AzkariSettingsConfig config) {
    switch (config.stylePreset) {
      case NotificationStylePreset.feminineFloral:
        return const NotificationPalette(
          primaryColor: Color(0xFFD85A8A),
          secondaryColor: Color(0xFF9D72C8),
          surfaceStart: Color(0xFFFFF5F8),
          surfaceEnd: Color(0xFFF7EEFF),
          borderColor: Color(0xFFE9A8C2),
          textColor: Color(0xFF3B1E2E),
          mutedTextColor: Color(0xFF7A4B63),
          badgeBg: Color(0xFFFCE4EE),
          badgeText: Color(0xFFB83B6B),
          ornamentGlyph: '',
          styleLabel: 'وردي ولافندر',
        );
      case NotificationStylePreset.feminineRoseGold:
        return const NotificationPalette(
          primaryColor: Color(0xFFC25975),
          secondaryColor: Color(0xFFD49A6A),
          surfaceStart: Color(0xFFFFFAF7),
          surfaceEnd: Color(0xFFFFF0F3),
          borderColor: Color(0xFFEAB8A8),
          textColor: Color(0xFF3E2228),
          mutedTextColor: Color(0xFF835560),
          badgeBg: Color(0xFFFDE8EC),
          badgeText: Color(0xFFA6435E),
          ornamentGlyph: '',
          styleLabel: 'روز جولد وكريمي',
        );
      case NotificationStylePreset.masculineEmeraldSand:
        return const NotificationPalette(
          primaryColor: Color(0xFF0F766E),
          secondaryColor: Color(0xFF0284C7),
          surfaceStart: Color(0xFFFFFFFF),
          surfaceEnd: Color(0xFFECFDF5),
          borderColor: Color(0xFF2DD4BF),
          textColor: Color(0xFF102A27),
          mutedTextColor: Color(0xFF3F625E),
          badgeBg: Color(0xFFCCFBF1),
          badgeText: Color(0xFF0F766E),
          ornamentGlyph: '',
          styleLabel: 'فيروزي مضيء',
        );
      case NotificationStylePreset.customTheme:
        final p = Color(config.customPrimaryColor);
        final s = Color(config.customSecondaryColor);
        final st = Color(config.customSurfaceStartColor);
        final en = Color(config.customSurfaceEndColor);
        final bd = Color(config.customBorderColor);
        final tx = Color(config.customTextColor);
        return NotificationPalette(
          primaryColor: p,
          secondaryColor: s,
          surfaceStart: st,
          surfaceEnd: en,
          borderColor: bd,
          textColor: tx,
          mutedTextColor: tx.withOpacity(0.75),
          badgeBg: p.withOpacity(0.12),
          badgeText: p,
          ornamentGlyph: '',
          styleLabel: 'مخصص',
        );
      case NotificationStylePreset.masculineRoyal:
        return const NotificationPalette(
          primaryColor: Color(0xFF1B5E4A),
          secondaryColor: Color(0xFFC59B27),
          surfaceStart: Color(0xFFF4F9F6),
          surfaceEnd: Color(0xFFFAF5E6),
          borderColor: Color(0xFFD5BE78),
          textColor: Color(0xFF132A22),
          mutedTextColor: Color(0xFF426356),
          badgeBg: Color(0xFFE3F1EB),
          badgeText: Color(0xFF144E3D),
          ornamentGlyph: '',
          styleLabel: 'زمردي وذهبي',
        );
    }
  }
}

class WirdCountdownState {
  final String itemId;
  final String title;
  final String text;
  final int remainingCount;
  final int targetCount;
  final DateTime? updatedAt;

  const WirdCountdownState({
    required this.itemId,
    required this.title,
    required this.text,
    required this.remainingCount,
    required this.targetCount,
    this.updatedAt,
  });

  bool get isCompleted => remainingCount <= 0;

  WirdCountdownState copyWith({
    String? itemId,
    String? title,
    String? text,
    int? remainingCount,
    int? targetCount,
    DateTime? updatedAt,
  }) {
    final nextTarget = _safeInt(targetCount ?? this.targetCount, 100, 1, 10000);
    final nextRem = _safeInt(
        remainingCount ?? this.remainingCount, nextTarget, 0, nextTarget);
    return WirdCountdownState(
      itemId: itemId ?? this.itemId,
      title: title ?? this.title,
      text: text ?? this.text,
      remainingCount: nextRem,
      targetCount: nextTarget,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'itemId': itemId,
        'title': title,
        'text': text,
        'remainingCount': remainingCount,
        'targetCount': targetCount,
        'updatedAt': updatedAt?.toIso8601String(),
      };

  factory WirdCountdownState.fromJson(Map<String, dynamic> json) {
    final int target = _safeInt(json['targetCount'], 100, 1, 10000);
    final int rem = _safeInt(json['remainingCount'], target, 0, target);
    return WirdCountdownState(
      itemId: (json['itemId'] ?? 'w_default').toString(),
      title: (json['title'] ?? '').toString(),
      text: (json['text'] ?? 'سبحان الله').toString(),
      remainingCount: rem,
      targetCount: target,
      updatedAt: json['updatedAt'] != null
          ? DateTime.tryParse(json['updatedAt'].toString())
          : null,
    );
  }
}

class ActiveDhikrAlert {
  final String id;
  final String routeTarget;
  final String categoryTitle;
  final String title;
  final String body;
  final int? remainingWird;
  final int? targetWird;
  final bool isWirdReminder;
  final bool allowLater;
  final bool dismissOnTap;
  final bool isMorningEveningCircle;
  final bool isEvening;
  final String circleLabel;

  const ActiveDhikrAlert({
    required this.id,
    required this.routeTarget,
    required this.categoryTitle,
    required this.title,
    required this.body,
    this.remainingWird,
    this.targetWird,
    this.isWirdReminder = false,
    this.allowLater = false,
    this.dismissOnTap = true,
    this.isMorningEveningCircle = false,
    this.isEvening = false,
    this.circleLabel = '',
  });

  ActiveDhikrAlert copyWith({
    String? id,
    String? routeTarget,
    String? categoryTitle,
    String? title,
    String? body,
    int? remainingWird,
    int? targetWird,
    bool? isWirdReminder,
    bool? allowLater,
    bool? dismissOnTap,
    bool? isMorningEveningCircle,
    bool? isEvening,
    String? circleLabel,
  }) {
    return ActiveDhikrAlert(
      id: id ?? this.id,
      routeTarget: routeTarget ?? this.routeTarget,
      categoryTitle: categoryTitle ?? this.categoryTitle,
      title: title ?? this.title,
      body: body ?? this.body,
      remainingWird: remainingWird ?? this.remainingWird,
      targetWird: targetWird ?? this.targetWird,
      isWirdReminder: isWirdReminder ?? this.isWirdReminder,
      allowLater: allowLater ?? this.allowLater,
      dismissOnTap: dismissOnTap ?? this.dismissOnTap,
      isMorningEveningCircle:
          isMorningEveningCircle ?? this.isMorningEveningCircle,
      isEvening: isEvening ?? this.isEvening,
      circleLabel: circleLabel ?? this.circleLabel,
    );
  }
}

class WirdAlertCardWidget extends StatefulWidget {
  final String wirdText;
  final int remainingCount;
  final int targetCount;
  final String fontFamily;
  final double fontScale;
  final Color accentColor;
  final Color? surfaceColor;
  final Color? textColor;
  final Color? iconColor;
  final VoidCallback onDecrement;
  final VoidCallback? onClose;
  final VoidCallback? onLater;
  final int snoozeMinutes;
  final AzkariSettingsConfig? config;

  const WirdAlertCardWidget({
    super.key,
    required this.wirdText,
    required this.remainingCount,
    required this.targetCount,
    required this.fontFamily,
    required this.fontScale,
    required this.accentColor,
    this.surfaceColor,
    this.textColor,
    this.iconColor,
    required this.onDecrement,
    this.onClose,
    this.onLater,
    this.snoozeMinutes = 60,
    this.config,
  });

  @override
  State<WirdAlertCardWidget> createState() => _WirdAlertCardWidgetState();
}

class _WirdAlertCardWidgetState extends State<WirdAlertCardWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmerCtrl;
  late final Animation<double> _shimmerOpacity;

  @override
  void initState() {
    super.initState();
    _shimmerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
    );
    _shimmerOpacity = Tween<double>(begin: 0.0, end: 0.22).animate(
      CurvedAnimation(parent: _shimmerCtrl, curve: Curves.easeOut),
    );
  }

  @override
  void didUpdateWidget(covariant WirdAlertCardWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.remainingCount != widget.remainingCount) {
      _shimmerCtrl.forward(from: 0.0).then((_) {
        if (mounted) _shimmerCtrl.reverse();
      });
    }
  }

  @override
  void dispose() {
    _shimmerCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.config ?? const AzkariSettingsConfig();
    final palette = NotificationPalette.fromConfig(cfg);
    final double scale = cfg.effectiveScale;
    final Color cardSurf = widget.surfaceColor ?? palette.surfaceStart;
    final Color cardSurfEnd = widget.surfaceColor ?? palette.surfaceEnd;
    final Color borderCol = widget.accentColor;
    final Color inkCol = widget.textColor ?? palette.textColor;
    final Color icCol = widget.iconColor ?? widget.accentColor;

    final int safeTarget = widget.targetCount <= 0 ? 100 : widget.targetCount;
    final int safeRem = widget.remainingCount.clamp(0, safeTarget);
    final double ratio = safeRem / safeTarget;
    final double circleSize =
        ((42.0 * ratio) + 18.0).clamp(18.0, 46.0) * scale.clamp(0.85, 1.2);
    final double numberFontSize =
        ((13.5 * ratio) + 9.5).clamp(9.5, 15.0) * scale.clamp(0.85, 1.2);

    final double dhikrFontSize = computeBalancedAlertFontSize(
      baseSize: 15.2,
      alertScale: cfg.cardScaleFactor,
      appFontScale: widget.fontScale,
    );

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(
          child: GestureDetector(
            onTap: () async {
              _shimmerCtrl.forward(from: 0.0).then((_) {
                if (mounted) _shimmerCtrl.reverse();
              });
              await NotificationService.decrementWirdOnTap(
                openAlertCard: false,
                updateActiveAlert: true,
              );
              widget.onDecrement();
            },
            child: AnimatedBuilder(
              animation: _shimmerOpacity,
              builder: (context, child) {
                return Container(
                  constraints: BoxConstraints(
                    minWidth: 165,
                    maxWidth: (295.0 * scale).clamp(210.0, 355.0),
                  ),
                  padding: EdgeInsets.symmetric(
                    horizontal: (12.0 * scale).clamp(10.0, 16.0),
                    vertical: (8.0 * scale).clamp(7.0, 12.0),
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [cardSurf, cardSurfEnd],
                    ),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: borderCol,
                      width: 1.5,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: borderCol.withOpacity(0.18),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                      BoxShadow(
                        color: icCol.withOpacity(_shimmerOpacity.value),
                        blurRadius: 16,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: child,
                );
              },
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.wirdText.trim(),
                      textAlign: TextAlign.right,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontSize: dhikrFontSize,
                        fontWeight: FontWeight.w700,
                        height: 1.35,
                        color: inkCol,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    width: circleSize,
                    height: circleSize,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: icCol.withOpacity(0.16),
                      border: Border.all(
                        color: icCol,
                        width: 1.7,
                      ),
                    ),
                    child: Text(
                      '$safeRem',
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontSize: numberFontSize,
                        fontWeight: FontWeight.bold,
                        color: icCol,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (widget.onLater != null || widget.onClose != null) ...[
          const SizedBox(width: 6),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onLater != null)
                InkWell(
                  onTap: widget.onLater,
                  borderRadius: BorderRadius.circular(99),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: cardSurf,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: borderCol,
                        width: 1.4,
                      ),
                    ),
                    child: Text(
                      'لاحقاً',
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: borderCol,
                      ),
                    ),
                  ),
                ),
              if (widget.onClose != null) ...[
                const SizedBox(height: 5),
                InkWell(
                  onTap: () {
                    NotificationService.dismissCurrentAlert();
                    widget.onClose?.call();
                  },
                  borderRadius: BorderRadius.circular(99),
                  child: Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: cardSurf,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: borderCol.withOpacity(0.45),
                        width: 1.1,
                      ),
                    ),
                    child: Icon(
                      Icons.close_rounded,
                      size: 14,
                      color: inkCol.withOpacity(0.75),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class ExternalAudioSession {
  final String id;
  final String title;
  final String assetOrUrl;
  final bool isPlaying;

  const ExternalAudioSession({
    required this.id,
    required this.title,
    required this.assetOrUrl,
    this.isPlaying = false,
  });

  ExternalAudioSession copyWith({
    String? id,
    String? title,
    String? assetOrUrl,
    bool? isPlaying,
  }) {
    return ExternalAudioSession(
      id: id ?? this.id,
      title: title ?? this.title,
      assetOrUrl: assetOrUrl ?? this.assetOrUrl,
      isPlaying: isPlaying ?? this.isPlaying,
    );
  }
}

typedef AudioTrackSession = ExternalAudioSession;

class NotificationService {
  NotificationService._();

  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static const MethodChannel _overlayChannel =
      MethodChannel('muslim_adhkar/overlay_channel');
  static const MethodChannel _adhanChannel =
      MethodChannel('muslim_adhkar/adhan_channel');
  static final AudioPlayer _audioPlayer = AudioPlayer();
  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static const DarwinNotificationDetails _iosDetails = DarwinNotificationDetails(
    presentAlert: true,
    presentBadge: true,
    presentSound: true,
  );
  static NotificationDetails _buildNotificationDetails(
    AndroidNotificationDetails android,
  ) {
    return NotificationDetails(
      android: android,
      iOS: _iosDetails,
    );
  }

  static Future<void> _zonedScheduleSafe({
    required int id,
    required String title,
    required String body,
    required tz.TZDateTime scheduledDate,
    required AndroidNotificationDetails androidDetails,
    DateTimeComponents? matchDateTimeComponents,
    String? payload,
    bool allowWhileIdle = true,
  }) async {
    final details = _buildNotificationDetails(androidDetails);
    try {
      await _plugin.zonedSchedule(
        id,
        title,
        body,
        scheduledDate,
        details,
        androidScheduleMode: allowWhileIdle
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexact,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: matchDateTimeComponents,
        payload: payload,
      );
    } catch (_) {
      try {
        await _plugin.zonedSchedule(
          id,
          title,
          body,
          scheduledDate,
          details,
          androidScheduleMode: allowWhileIdle
              ? AndroidScheduleMode.inexactAllowWhileIdle
              : AndroidScheduleMode.inexact,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          matchDateTimeComponents: matchDateTimeComponents,
          payload: payload,
        );
      } catch (_) {}
    }
  }

  static bool _initialized = false;
  static bool _isRescheduling = false;
  static bool _isSchedulingPrayers = false;
  static Timer? _rescheduleDebounceTimer;

  static void scheduleRescheduleDebounced({
    Duration delay = const Duration(milliseconds: 450),
    bool force = false,
  }) {
    _rescheduleDebounceTimer?.cancel();
    _rescheduleDebounceTimer = Timer(delay, () {
      unawaited(rescheduleAll(force: force));
    });
  }

  static const String _audioChannelId = 'azkari_audio_player_channel_v1';
  static const int _audioPlayerNotifId = 777;
  static const String _actionToggleAudio = 'audio_toggle_pause_resume';
  static const String _actionStopAudio = 'audio_stop_dismiss';
  static const String _actionDismissCircle = 'dismiss_circle_notif';
  static const String _quranWirdChannelId = 'azkari_quran_wird_v2';
  static const int _quranWirdNotifId = 9201;
  static const int _quranWirdSnoozeNotifId = 9202;
  static const String _actionQuranWirdOpen = 'action_open_quran_wird';
  static const String _actionQuranWirdSnooze1h = 'action_snooze_quran_wird_1h';

  static const String _adhkarDataAssetPath = 'assets/data/adhkar.json';
  static const String _myNotificationsCursorKey =
      'azkari_my_notifications_cycle_cursor_v1';
  static const String _myNotificationsBagKey =
      'azkari_my_notifications_shuffle_bag_v1';
  static const String _myNotificationsKnownPoolKey =
      'azkari_my_notifications_known_pool_v1';
  static const String _myNotificationsPoolSigKey =
      'azkari_my_notifications_pool_sig_v1';
  static const String _myNotificationsLastDhikrKey =
      'azkari_my_notifications_last_dhikr_v1';
  static const String _nativePeriodicPoolKey = 'azkari_periodic_pool_v1';
  static const String _nativePeriodicPoolSigKey =
      'azkari_periodic_pool_sig_v1';
  static const String _nativePeriodicIndexKey =
      'azkari_periodic_index_native_v1';
  static const String _defaultFallbackMyDhikr =
      'سبحان الله وبحمده، سبحان الله العظيم';
  static const String _tabCustomEntriesKey = 'azkari_custom_adhkar_entries_v1';
  static const String _tabReplacedEntriesKey =
      'azkari_replaced_adhkar_entries_v1';
  static const String _customAudiosPrefsKey = 'azkari_custom_adhkar_audios_v1';
  static const String _selectedRecitersPrefsKey =
      'azkari_selected_reciters_v1';
  static const String _downloadedAudiosPrefsKey =
      'azkari_downloaded_adhkar_audios_v1';

  static const Map<String, String> _knownReciterSourcesById = {
    'my_notif_afasy_morning': 'audio/morning_adhkar.mp3',
    'my_notif_istighfar': 'https://www.hisnmuslim.com/audio/ar/79.mp3',
    'my_notif_kursi': 'https://everyayah.com/data/Alafasy_128kbps/002255.mp3',
    'my_notif_kursi_hisn': 'https://www.hisnmuslim.com/audio/ar/75.mp3',
    'my_notif_karb':
        'https://www.hisnmuslim.com/audio/ar/ar_7esn_AlMoslem_by_Doors_036.mp3',
    'my_notif_baqarah_end': 'https://www.hisnmuslim.com/audio/ar/101.mp3',
    'my_notif_ikhlas_afasy': 'https://server8.mp3quran.net/afs/112.mp3',
    'my_notif_mulk_minshawi': 'https://server10.mp3quran.net/minsh/067.mp3',
    'morning_afasy_offline': 'audio/morning_adhkar.mp3',
    'morning_hisn_full':
        'https://www.hisnmuslim.com/audio/ar/ar_7esn_AlMoslem_by_Doors_028.mp3',
    'morning_istighfar_online': 'https://www.hisnmuslim.com/audio/ar/79.mp3',
    'morning_kursi_afasy':
        'https://everyayah.com/data/Alafasy_128kbps/002255.mp3',
    'morning_kursi_online': 'https://www.hisnmuslim.com/audio/ar/75.mp3',
    'morning_ikhlas_online': 'https://server8.mp3quran.net/afs/112.mp3',
    'morning_falaq_online': 'https://server8.mp3quran.net/afs/113.mp3',
    'morning_nas_online': 'https://server8.mp3quran.net/afs/114.mp3',
    'evening_afasy_offline': 'audio/evening_adhkar.mp3',
    'evening_hisn_full':
        'https://www.hisnmuslim.com/audio/ar/ar_7esn_AlMoslem_by_Doors_028.mp3',
    'evening_kursi_afasy':
        'https://everyayah.com/data/Alafasy_128kbps/002255.mp3',
    'evening_baqarah_end': 'https://www.hisnmuslim.com/audio/ar/101.mp3',
    'evening_kursi_online': 'https://www.hisnmuslim.com/audio/ar/75.mp3',
    'evening_ikhlas_online': 'https://server8.mp3quran.net/afs/112.mp3',
    'evening_falaq_online': 'https://server8.mp3quran.net/afs/113.mp3',
    'evening_nas_online': 'https://server8.mp3quran.net/afs/114.mp3',
    'ruqyah_tariq_offline': 'audio/ruqyah.mp3',
    'ruqyah_fatiha_afasy': 'https://server8.mp3quran.net/afs/001.mp3',
    'ruqyah_kursi_afasy':
        'https://everyayah.com/data/Alafasy_128kbps/002255.mp3',
    'ruqyah_baqarah_afasy': 'https://server8.mp3quran.net/afs/002.mp3',
    'ruqyah_baqarah_maher': 'https://server12.mp3quran.net/maher/002.mp3',
    'ruqyah_baqarah_dosari': 'https://server11.mp3quran.net/yasser/002.mp3',
    'kahf_dibrov_offline': 'audio/kahf_dibrov.mp3',
    'kahf_afasy_online': 'https://server8.mp3quran.net/afs/018.mp3',
    'kahf_muaiqly_online': 'https://server12.mp3quran.net/maher/018.mp3',
    'kahf_dosari_online': 'https://server11.mp3quran.net/yasser/018.mp3',
    'kahf_ghamdi_online': 'https://server7.mp3quran.net/s_gmd/018.mp3',
    'kahf_qatami_online': 'https://server6.mp3quran.net/qtm/018.mp3',
    'kahf_ajmi_online': 'https://server10.mp3quran.net/ajm/128/018.mp3',
    'kahf_husary_online': 'https://server13.mp3quran.net/husr/018.mp3',
    'kahf_abkar_online': 'https://server6.mp3quran.net/abkr/018.mp3',
    'kahf_basit_online': 'https://server7.mp3quran.net/basit/018.mp3',
    'kahf_sudais_online': 'https://server11.mp3quran.net/sds/018.mp3',
    'mulk_minshawi_online': 'https://server10.mp3quran.net/minsh/067.mp3',
    'lib_afasy_morning': 'audio/morning_adhkar.mp3',
    'lib_afasy_evening': 'audio/evening_adhkar.mp3',
    'lib_tariq_ruqyah': 'audio/ruqyah.mp3',
    'lib_dibrov_kahf': 'audio/kahf_dibrov.mp3',
  };

  static String _resolveAudioAssetOrUrlForSection(
    SharedPreferences prefs,
    String sectionKey,
    String fallbackSource,
  ) {
    try {
      final String? customRaw = prefs.getString(_customAudiosPrefsKey);
      if (customRaw != null && customRaw.isNotEmpty) {
        final decodedCustom = json.decode(customRaw);
        if (decodedCustom is Map) {
          final customVal =
              (decodedCustom[sectionKey] ?? '').toString().trim();
          if (customVal.isNotEmpty) {
            return customVal;
          }
        }
      }
    } catch (_) {}

    String? selectedOptionId;
    try {
      final String? selectedRaw = prefs.getString(_selectedRecitersPrefsKey);
      if (selectedRaw != null && selectedRaw.isNotEmpty) {
        final decodedSelected = json.decode(selectedRaw);
        if (decodedSelected is Map) {
          final val = (decodedSelected[sectionKey] ?? '').toString().trim();
          if (val.isNotEmpty) {
            selectedOptionId = val;
          }
        }
      }
    } catch (_) {}

    if (selectedOptionId != null) {
      try {
        final String? downloadedRaw = prefs.getString(_downloadedAudiosPrefsKey);
        if (downloadedRaw != null && downloadedRaw.isNotEmpty) {
          final decodedDl = json.decode(downloadedRaw);
          if (decodedDl is Map) {
            final localPath =
                (decodedDl[selectedOptionId] ?? '').toString().trim();
            if (localPath.isNotEmpty && File(localPath).existsSync()) {
              return localPath;
            }
          }
        }
      } catch (_) {}

      final knownSource = _knownReciterSourcesById[selectedOptionId];
      if (knownSource != null && knownSource.isNotEmpty) {
        return knownSource;
      }
    }

    return fallbackSource;
  }

  static List<String>? _cachedDataPool;
  static int _myNotificationsCursor = 0;
  static Timer? _autoHideAlertTimer;
  static Timer? _reappearTimer;

  static const String _notifTabStateKey = 'azkari_notif_tab_state_v1';
  static const List<String> _displayDurationSecondsKeys = [
    'wirdDisplaySeconds',
    'overlayDisplaySeconds',
    'alertDisplaySeconds',
    'notificationDisplaySeconds',
    'displayDurationSeconds',
    'alertDurationSeconds',
    'notificationDurationSeconds',
  ];

  static Future<int> getNotificationDisplayDurationSeconds({
    int fallbackSeconds = 10,
  }) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();

    final String? tabRaw = prefs.getString(_notifTabStateKey);
    if (tabRaw != null && tabRaw.isNotEmpty) {
      try {
        final decoded = json.decode(tabRaw);
        if (decoded is Map<String, dynamic>) {
          final dynamic rawSec = decoded['wirdDisplaySeconds'];
          if (rawSec is int && rawSec > 0) {
            return rawSec.clamp(4, 60);
          }
          if (rawSec is num && rawSec.isFinite && rawSec > 0) {
            return rawSec.round().clamp(4, 60);
          }
        }
      } catch (_) {}
    }

    for (final key in _displayDurationSecondsKeys) {
      if (!prefs.containsKey(key)) continue;
      final dynamic raw = prefs.get(key);
      if (raw is int && raw > 0) {
        return raw.clamp(4, 60);
      }
      if (raw is double && raw.isFinite && raw > 0) {
        return raw.round().clamp(4, 60);
      }
      if (raw is String) {
        final parsed =
            int.tryParse(raw.trim()) ?? double.tryParse(raw.trim())?.round();
        if (parsed != null && parsed > 0) {
          return parsed.clamp(4, 60);
        }
      }
    }

    return fallbackSeconds.clamp(4, 60);
  }

  static Future<Duration> getReappearDelayDuration() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String? tabRaw = prefs.getString(_notifTabStateKey);
    if (tabRaw != null && tabRaw.isNotEmpty) {
      try {
        final decoded = json.decode(tabRaw);
        if (decoded is Map<String, dynamic>) {
          final int mins = _safeInt(decoded['intervalMinutes'], 10, 1, 240);
          return Duration(minutes: mins);
        }
      } catch (_) {}
    }

    final int cfgMins = _safeInt(prefs.get('intervalMinutes'), 10, 1, 240);
    return Duration(minutes: cfgMins);
  }

  static void dismissAlertOnTapAndReschedule({Duration? customDelay}) {
    dismissCurrentAlert();
    _reappearTimer?.cancel();

    unawaited(() async {
      final Duration delay = customDelay ?? await getReappearDelayDuration();
      _reappearTimer?.cancel();
      _reappearTimer = Timer(delay, () {
        unawaited(showPeriodicDhikrAlertNow(showSystemNotif: false));
      });
    }());
  }

  static Future<List<String>> _loadAdhkarFromDataFile() async {
    if (_cachedDataPool != null && _cachedDataPool!.isNotEmpty) {
      return _cachedDataPool!;
    }
    final List<String> items = [];
    final Set<String> seen = {};

    void addItem(dynamic raw) {
      final String cleaned = (raw ?? '').toString().trim();
      if (cleaned.isEmpty || cleaned.length > 260) return;
      if (seen.add(cleaned)) {
        items.add(cleaned);
      }
    }

    try {
      final String jsonStr = await rootBundle.loadString(_adhkarDataAssetPath);
      final decoded = json.decode(jsonStr);
      void walk(dynamic node) {
        if (node is String) {
          addItem(node);
        } else if (node is List) {
          for (final element in node) {
            walk(element);
          }
        } else if (node is Map) {
          for (final key in const [
            'text',
            'dhikr',
            'content',
            'arabic',
            'title',
          ]) {
            if (node[key] is String) {
              addItem(node[key]);
            }
          }
          for (final value in node.values) {
            if (value is List || value is Map) {
              walk(value);
            }
          }
        }
      }

      walk(decoded);
    } catch (_) {}

    if (items.isNotEmpty) {
      _cachedDataPool = items;
    }
    return items;
  }

  static String _computePoolSignature(List<String> items) {
    int hash = 17;
    for (final item in items) {
      for (int i = 0; i < item.length; i++) {
        hash = ((hash * 31) + item.codeUnitAt(i)) & 0x7FFFFFFF;
      }
      hash = ((hash * 31) + 124) & 0x7FFFFFFF;
    }
    return '${items.length}:$hash';
  }

  static List<String> _decodeStringListPref(String? raw) {
    if (raw == null || raw.isEmpty) return <String>[];
    try {
      final decoded = json.decode(raw);
      if (decoded is List) {
        final List<String> result = <String>[];
        for (final entry in decoded) {
          final String cleaned = entry.toString().trim();
          if (cleaned.isNotEmpty) result.add(cleaned);
        }
        return result;
      }
    } catch (_) {}
    return <String>[];
  }

  static List<String> _buildShuffledBag(
    List<String> pool, {
    String? avoidFirst,
  }) {
    final List<String> bag = List<String>.from(pool);
    final math.Random rng = math.Random();
    bag.shuffle(rng);
    if (avoidFirst != null &&
        bag.length > 1 &&
        bag.first == avoidFirst) {
      final int swapIdx = 1 + rng.nextInt(bag.length - 1);
      final String tmp = bag[0];
      bag[0] = bag[swapIdx];
      bag[swapIdx] = tmp;
    }
    return bag;
  }

  static List<String> _loadMyAdhkarOnlyPool(
    SharedPreferences prefs, {
    int? maxLength,
  }) {
    final List<String> pool = <String>[];
    final Set<String> seen = <String>{};

    void addText(String raw) {
      String cleaned = raw.trim();
      if (cleaned.isEmpty) return;
      if (maxLength != null && cleaned.length > maxLength) {
        cleaned = '${cleaned.substring(0, maxLength - 3).trimRight()}...';
      }
      if (seen.add(cleaned)) {
        pool.add(cleaned);
      }
    }

    final Set<String> hiddenIds = <String>{};
    final String? replacedRaw = prefs.getString(_tabReplacedEntriesKey);
    if (replacedRaw != null && replacedRaw.isNotEmpty) {
      try {
        final decoded = json.decode(replacedRaw);
        if (decoded is Map && decoded['my_notifications'] is List) {
          for (final id in decoded['my_notifications'] as List) {
            hiddenIds.add(id.toString());
          }
        }
      } catch (_) {}
    }

    for (final item in myNotificationAdhkarList) {
      if (hiddenIds.contains(item.id) && !item.id.startsWith('custom_')) {
        continue;
      }
      addText(item.text);
    }

    final String? customRaw = prefs.getString(_tabCustomEntriesKey);
    if (customRaw != null && customRaw.isNotEmpty) {
      try {
        final decoded = json.decode(customRaw);
        if (decoded is Map && decoded['my_notifications'] is List) {
          for (final entry in decoded['my_notifications'] as List) {
            if (entry is Map) {
              addText((entry['text'] ?? '').toString());
            }
          }
        }
      } catch (_) {}
    }

    return pool;
  }

  static Future<List<String>> _reconcileFlutterShuffleBag(
    SharedPreferences prefs,
    List<String> pool, {
    bool reshuffleIfEmpty = true,
  }) async {
    if (pool.isEmpty) {
      await prefs.setString(_myNotificationsBagKey, json.encode(<String>[]));
      await prefs.setString(
        _myNotificationsKnownPoolKey,
        json.encode(<String>[]),
      );
      await prefs.setString(_myNotificationsPoolSigKey, _computePoolSignature(pool));
      return <String>[];
    }

    final Set<String> currentSet = pool.toSet();
    final String newSig = _computePoolSignature(pool);
    final String? savedSig = prefs.getString(_myNotificationsPoolSigKey);
    final String? lastShown = prefs.getString(_myNotificationsLastDhikrKey);

    final List<String> savedBag = _decodeStringListPref(
      prefs.getString(_myNotificationsBagKey),
    );
    final List<String> savedKnown = _decodeStringListPref(
      prefs.getString(_myNotificationsKnownPoolKey),
    );
    final Set<String> knownSet = savedKnown.toSet();

    final List<String> bag = <String>[];
    final Set<String> inBag = <String>{};
    for (final item in savedBag) {
      if (currentSet.contains(item) && inBag.add(item)) {
        bag.add(item);
      }
    }

    if (savedKnown.isNotEmpty) {
      final math.Random rng = math.Random();
      for (final item in pool) {
        if (!knownSet.contains(item) && inBag.add(item)) {
          final int insertAt =
              bag.isEmpty ? 0 : rng.nextInt(bag.length + 1);
          bag.insert(insertAt, item);
        }
      }
    } else if (bag.isEmpty && reshuffleIfEmpty) {
      bag.addAll(_buildShuffledBag(pool, avoidFirst: lastShown));
    }

    if (bag.isEmpty && reshuffleIfEmpty) {
      bag.addAll(_buildShuffledBag(pool, avoidFirst: lastShown));
    }

    if (savedSig != newSig || savedBag.length != bag.length) {
      await prefs.setString(_myNotificationsBagKey, json.encode(bag));
      await prefs.setString(_myNotificationsKnownPoolKey, json.encode(pool));
      await prefs.setString(_myNotificationsPoolSigKey, newSig);
    }

    return bag;
  }

  static Future<String> getNextMyNotificationDhikr() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<String> pool = _loadMyAdhkarOnlyPool(prefs);

    if (pool.isEmpty) {
      return _defaultFallbackMyDhikr;
    }

    final List<String> bag = await _reconcileFlutterShuffleBag(
      prefs,
      pool,
      reshuffleIfEmpty: true,
    );
    if (bag.isEmpty) {
      return _defaultFallbackMyDhikr;
    }

    final String chosen = bag.removeAt(0);
    await prefs.setString(_myNotificationsBagKey, json.encode(bag));
    await prefs.setString(_myNotificationsKnownPoolKey, json.encode(pool));
    await prefs.setString(
      _myNotificationsPoolSigKey,
      _computePoolSignature(pool),
    );
    await prefs.setString(_myNotificationsLastDhikrKey, chosen);
    _myNotificationsCursor =
        ((_myNotificationsCursor + 1) % pool.length + pool.length) %
            pool.length;
    await prefs.setInt(_myNotificationsCursorKey, _myNotificationsCursor);
    return chosen;
  }

  static Future<void> syncMyAdhkarPeriodicPoolNow({
    bool rescheduleAlarms = false,
  }) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<String> fullPool = _loadMyAdhkarOnlyPool(prefs);
    await _reconcileFlutterShuffleBag(
      prefs,
      fullPool,
      reshuffleIfEmpty: fullPool.isNotEmpty,
    );
    await _syncNativePeriodicPool(prefs);
    if (rescheduleAlarms) {
      await rescheduleAll(force: true);
    }
  }

  static void _scheduleAutoDismissAfterConfiguredDuration() {
    _autoHideAlertTimer?.cancel();
    unawaited(() async {
      final seconds = await getNotificationDisplayDurationSeconds(
        fallbackSeconds: 10,
      );
      _autoHideAlertTimer?.cancel();
      _autoHideAlertTimer = Timer(Duration(seconds: seconds), () {
        dismissCurrentAlert();
      });
    }());
  }

  static ExternalAudioSession? _currentAudioSession;
  static ExternalAudioSession? get currentAudioSession => _currentAudioSession;
  static bool _nativeAudioSession = false;
  static bool _audioListenersAttached = false;
  static int _playRequestSeq = 0;
  static Timer? _nativeAudioMonitorTimer;

  static final StreamController<ExternalAudioSession?> _audioSessionController =
      StreamController<ExternalAudioSession?>.broadcast();
  static Stream<ExternalAudioSession?> get audioSessionStream =>
      _audioSessionController.stream;

  static void _ensureAudioListeners() {
    if (_audioListenersAttached) return;
    _audioListenersAttached = true;
    _audioPlayer.onPlayerComplete.listen((_) {
      if (!_nativeAudioSession && _currentAudioSession != null) {
        unawaited(stopAudioTrack());
      }
    });
  }

  static void _startNativeAudioMonitor(int reqSeq) {
    _nativeAudioMonitorTimer?.cancel();
    _nativeAudioMonitorTimer = Timer.periodic(
      const Duration(milliseconds: 950),
      (timer) async {
        if (!_nativeAudioSession ||
            _currentAudioSession == null ||
            reqSeq != _playRequestSeq) {
          timer.cancel();
          return;
        }
        try {
          final raw = await _overlayChannel
              .invokeMapMethod<String, dynamic>('getDhikrAudioProgress');
          if (reqSeq != _playRequestSeq || !_nativeAudioSession) {
            timer.cancel();
            return;
          }
          if (raw == null) {
            timer.cancel();
            _nativeAudioSession = false;
            _currentAudioSession = null;
            _audioSessionController.add(null);
            return;
          }
          final bool isPlayingNow = _safeInt(raw['isPlaying'], 0, 0, 1) == 1;
          final session = _currentAudioSession;
          if (session != null && session.isPlaying != isPlayingNow) {
            _currentAudioSession = session.copyWith(isPlaying: isPlayingNow);
            _audioSessionController.add(_currentAudioSession);
          }
        } catch (_) {}
      },
    );
  }

  static Future<void> _showOrUpdateAudioShadeNotification({
    required String title,
    required bool isPlaying,
  }) async {
    try {
      if (!_initialized) {
        await init();
      }
      final AndroidNotificationDetails details = AndroidNotificationDetails(
        _audioChannelId,
        'مشغل الصوت الخارجي',
        channelDescription:
            'التحكم بتشغيل وايقاف صوت الاذكار من شريط الاشعارات',
        importance: Importance.low,
        priority: Priority.low,
        ongoing: false,
        autoCancel: false,
        showWhen: false,
        playSound: false,
        enableVibration: false,
        category: AndroidNotificationCategory.transport,
        actions: <AndroidNotificationAction>[
          AndroidNotificationAction(
            _actionToggleAudio,
            isPlaying ? 'ايقاف مؤقت' : 'استئناف',
            showsUserInterface: false,
            cancelNotification: false,
          ),
          const AndroidNotificationAction(
            _actionStopAudio,
            'ايقاف والغاء',
            showsUserInterface: false,
            cancelNotification: true,
          ),
        ],
      );

      await _plugin.show(
        _audioPlayerNotifId,
        title,
        isPlaying ? 'جاري التشغيل' : 'متوقف مؤقتا',
        _buildNotificationDetails(details),
        payload: 'audio_session',
      );
    } catch (_) {}
  }

  static Future<void> _hideAudioShadeNotification() async {
    try {
      await _plugin.cancel(_audioPlayerNotifId);
    } catch (_) {}
  }

  static Future<void> _stopUnderlyingPlayersOnly() async {
    _nativeAudioMonitorTimer?.cancel();
    _nativeAudioMonitorTimer = null;
    if (_nativeAudioSession && _isAndroid) {
      try {
        await _overlayChannel.invokeMethod<void>('stopDhikrAudio');
      } catch (_) {}
    }
    try {
      await _audioPlayer.stop();
    } catch (_) {}
    try {
      await _audioPlayer.release();
    } catch (_) {}
    _nativeAudioSession = false;
  }

  static Future<void> playAudioTrack({
    String id = 'dhikr_audio',
    String title = 'تلاوة وذكر',
    String assetPath = '',
    String url = '',
  }) async {
    _ensureAudioListeners();
    final int reqSeq = ++_playRequestSeq;

    try {
      await _stopUnderlyingPlayersOnly();
      await _hideAudioShadeNotification();
      if (reqSeq != _playRequestSeq) return;

      final String resolvedSource =
          url.trim().isNotEmpty ? url.trim() : assetPath.trim();
      if (resolvedSource.isEmpty) {
        throw ArgumentError('لم يتم تحديد ملف او رابط صوتي');
      }

      final bool isRemote = resolvedSource.startsWith('http://') ||
          resolvedSource.startsWith('https://');
      final bool isLocalFile = !isRemote &&
          (resolvedSource.startsWith('/') ||
              resolvedSource.startsWith('file://') ||
              resolvedSource.contains(':\\'));
      final String nativePath = (isRemote || isLocalFile)
          ? resolvedSource
          : resolvedSource.replaceFirst(RegExp(r'^assets/'), '');

      bool nativeReady = false;
      if (_isAndroid) {
        try {
          final ok = await _overlayChannel.invokeMethod<bool>('playDhikrAudio', {
            'assetPath': nativePath,
            'title': title,
            'trackId': id,
          });
          if (ok == true) {
            _nativeAudioSession = true;
            final int maxAttempts = isRemote ? 35 : 15;
            for (int attempt = 0; attempt < maxAttempts; attempt++) {
              if (reqSeq != _playRequestSeq) {
                await _stopUnderlyingPlayersOnly();
                return;
              }
              await Future<void>.delayed(const Duration(milliseconds: 200));
              if (reqSeq != _playRequestSeq) {
                await _stopUnderlyingPlayersOnly();
                return;
              }
              bool failed = false;
              try {
                failed = await _overlayChannel
                        .invokeMethod<bool>('didDhikrAudioFail') ==
                    true;
              } catch (_) {}
              if (failed) {
                break;
              }
              try {
                final snap = await _overlayChannel
                    .invokeMapMethod<String, dynamic>('getDhikrAudioProgress');
                if (snap != null) {
                  final int buffering = _safeInt(snap['isBuffering'], 0, 0, 1);
                  final int durationMs =
                      _safeInt(snap['durationMs'], 0, 0, 86400000);
                  final int isPlayingNow =
                      _safeInt(snap['isPlaying'], 0, 0, 1);
                  if (buffering == 0 &&
                      (durationMs > 0 || isPlayingNow == 1 || !isRemote)) {
                    nativeReady = true;
                    break;
                  }
                }
              } catch (_) {}
            }
          }
        } on PlatformException {
          _nativeAudioSession = false;
        } on MissingPluginException {
          _nativeAudioSession = false;
        }
      }

      if (reqSeq != _playRequestSeq) {
        await _stopUnderlyingPlayersOnly();
        return;
      }

      if (!nativeReady) {
        await _stopUnderlyingPlayersOnly();
        _nativeAudioSession = false;
        if (reqSeq != _playRequestSeq) return;

        if (isRemote) {
          await _audioPlayer
              .play(UrlSource(resolvedSource))
              .timeout(const Duration(seconds: 12));
        } else if (isLocalFile) {
          final cleanPath = resolvedSource.startsWith('file://')
              ? Uri.parse(resolvedSource).toFilePath()
              : resolvedSource;
          await _audioPlayer
              .play(DeviceFileSource(cleanPath))
              .timeout(const Duration(seconds: 8));
        } else {
          await _audioPlayer
              .play(AssetSource(nativePath))
              .timeout(const Duration(seconds: 8));
        }
      }

      if (reqSeq != _playRequestSeq) {
        await _stopUnderlyingPlayersOnly();
        return;
      }

      _currentAudioSession = ExternalAudioSession(
        id: id,
        title: title,
        assetOrUrl: resolvedSource,
        isPlaying: true,
      );
      _audioSessionController.add(_currentAudioSession);

      if (_nativeAudioSession) {
        _startNativeAudioMonitor(reqSeq);
      } else {
        await _showOrUpdateAudioShadeNotification(
          title: title,
          isPlaying: true,
        );
      }
    } catch (_) {
      if (reqSeq == _playRequestSeq) {
        await _stopUnderlyingPlayersOnly();
        _currentAudioSession = null;
        _audioSessionController.add(null);
        await _hideAudioShadeNotification();
      }
      rethrow;
    }
  }

  static Future<void> pauseOrResumeAudioTrack() async {
    try {
      final session = _currentAudioSession;
      if (session == null) return;
      if (session.isPlaying) {
        if (_nativeAudioSession) {
          await _overlayChannel.invokeMethod<void>('toggleDhikrAudio');
        } else {
          await _audioPlayer.pause();
        }
        _currentAudioSession = session.copyWith(isPlaying: false);
        _audioSessionController.add(_currentAudioSession);
        if (!_nativeAudioSession) {
          await _showOrUpdateAudioShadeNotification(
            title: _currentAudioSession!.title,
            isPlaying: false,
          );
        }
      } else {
        if (_nativeAudioSession) {
          await _overlayChannel.invokeMethod<void>('toggleDhikrAudio');
        } else {
          await _audioPlayer.resume();
        }
        _currentAudioSession = session.copyWith(isPlaying: true);
        _audioSessionController.add(_currentAudioSession);
        if (!_nativeAudioSession) {
          await _showOrUpdateAudioShadeNotification(
            title: _currentAudioSession!.title,
            isPlaying: true,
          );
        }
      }
    } catch (_) {}
  }

  static Future<void> stopAudioTrack() async {
    _playRequestSeq++;
    await _stopUnderlyingPlayersOnly();
    _currentAudioSession = null;
    _audioSessionController.add(null);
    await _hideAudioShadeNotification();
  }

  static Future<Map<String, dynamic>?> getAudioProgress() async {
    try {
      if (_currentAudioSession == null) return null;
      if (_nativeAudioSession) {
        final raw = await _overlayChannel
            .invokeMapMethod<String, dynamic>('getDhikrAudioProgress');
        if (raw == null) return null;
        return {
          'positionMs': _safeInt(raw['positionMs'], 0, 0, 86400000),
          'durationMs': _safeInt(raw['durationMs'], 0, 0, 86400000),
          'isPlaying': _safeInt(raw['isPlaying'], 0, 0, 1),
        };
      }
      final position = await _audioPlayer.getCurrentPosition();
      final duration = await _audioPlayer.getDuration();
      return {
        'positionMs': (position?.inMilliseconds ?? 0).clamp(0, 86400000),
        'durationMs': (duration?.inMilliseconds ?? 0).clamp(0, 86400000),
        'isPlaying': _currentAudioSession?.isPlaying == true ? 1 : 0,
      };
    } catch (_) {
      return null;
    }
  }

  static Future<void> seekAudioTrackTo(Duration position) async {
    final safePosition =
        Duration(milliseconds: position.inMilliseconds.clamp(0, 86400000));
    try {
      if (_nativeAudioSession) {
        await _overlayChannel.invokeMethod<void>('seekDhikrAudio', {
          'positionMs': safePosition.inMilliseconds,
        });
      } else {
        await _audioPlayer.seek(safePosition);
      }
    } catch (_) {}
  }
  static const String _periodChannelId = 'azkari_period_channel_v2';
  static const String _fridaySalawatChannelId = 'azkari_friday_salawat_v1';
  static const String _qiyamQuietChannelId = 'azkari_qiyam_quiet_v1';
  static const String _wirdChannelId = 'azkari_wird_channel_v2';
  static const String _periodicChannelId = 'azkari_periodic_channel_v2';
  static const String _prayerChannelId = 'azkari_prayer_channel_v2';
  static const String _launcherChannelId = 'azkari_launcher_channel_v2';

  static const int _morningId = 101;
  static const int _eveningId = 102;
  static const int _fridayId = 8153;
  static const int _fridaySalawatId = 8254;
  static const int _fridaySalawatClosingId = 8255;
  static const int _qiyamId = 8256;

  static const String serenityMotionEnabledKey = 'serenityMotionEnabled';
  static const String serenityHapticEnabledKey = 'serenityHapticEnabled';
  static const String dhikrTapEffectStyleKey = 'dhikrTapEffectStyle';
  static const String dhikrEntranceStyleKey = 'dhikrEntranceStyle';
  static const String fridayKahfEnabledKey = 'fridayKahfEnabled';
  static const String fridayKahfHourKey = 'fridayKahfHour';
  static const String fridayKahfMinuteKey = 'fridayKahfMinute';
  static const String fridaySalawatEnabledKey = 'fridaySalawatEnabled';
  static const String fridaySalawatHourKey = 'fridaySalawatHour';
  static const String fridaySalawatMinuteKey = 'fridaySalawatMinute';
  static const String qiyamEnabledKey = 'qiyamEnabled';
  static const String qiyamHourKey = 'qiyamHour';
  static const String qiyamMinuteKey = 'qiyamMinute';

  static final ValueNotifier<int> serenityPrefsRevision = ValueNotifier<int>(0);

  static void notifySerenityPrefsChanged() {
    serenityPrefsRevision.value = serenityPrefsRevision.value + 1;
  }

  static SerenityDhikrMeta classifySerenityDhikr(String text) {
    final String t = text.trim();
    if (t.contains('صلّ') ||
        t.contains('صل على') ||
        t.contains('صل وسلم') ||
        t.contains('صلى الله') ||
        t.contains('النبي') ||
        t.contains('رسول الله')) {
      return const SerenityDhikrMeta(
        key: 'salawat',
        label: 'الصلاة على النبي ﷺ (10 عملات ذهبية)',
        coinCount: 10,
        primaryColorValue: 0xFFF59E0B,
        sparkColorValue: 0xFFFEF08A,
      );
    }
    if (t.contains('أستغفر') ||
        t.contains('استغفر') ||
        t.contains('عفو') ||
        t.contains('كفارة') ||
        t.contains('سبحانك اللهم') ||
        t.contains('توب') ||
        t.contains('ذنب') ||
        t.contains('خطايا')) {
      return const SerenityDhikrMeta(
        key: 'forgiveness',
        label: 'الاستغفار والعفو',
        coinCount: 1,
        primaryColorValue: 0xFF38BDF8,
        sparkColorValue: 0xFF7DD3FC,
        isSilverCoin: true,
      );
    }
    if (t.contains('سبحان الله وبحمده') ||
        t.contains('سبحان الله العظيم') ||
        t.contains('الباقيات') ||
        t.contains('غرس') ||
        t.contains('نخلة') ||
        t.contains('الحمد لله')) {
      return const SerenityDhikrMeta(
        key: 'ghars',
        label: 'التسبيح والحمد',
        coinCount: 1,
        primaryColorValue: 0xFFF59E0B,
        sparkColorValue: 0xFF34D399,
      );
    }
    if (t.contains('لا إله إلا الله') ||
        t.contains('حسبنا الله') ||
        t.contains('أعوذ') ||
        t.contains('بسم الله الذي لا يضر') ||
        t.contains('يحفظ') ||
        t.contains('توكلت') ||
        t.contains('الكرسي')) {
      return const SerenityDhikrMeta(
        key: 'protection',
        label: 'التوحيد والحفظ',
        coinCount: 1,
        primaryColorValue: 0xFFF59E0B,
        sparkColorValue: 0xFF2DD4BF,
        showRing: true,
      );
    }
    return const SerenityDhikrMeta(
      key: 'duaa',
      label: 'الأدعية والرضا',
      coinCount: 1,
      primaryColorValue: 0xFFF59E0B,
      sparkColorValue: 0xFFFDE047,
    );
  }
  static const int _wirdScheduledId = 150;
  static const int _wirdCountdownNotifId = 151;
  static const int _persistentLauncherId = 200;
  static const int _periodicBaseId = 300;
  static const int _testNotifId = 999;

  static const String _wirdStateKey = 'wird_countdown_state_v2';
  static const String _wirdHourKey = 'wirdReminderHour';
  static const String _wirdMinuteKey = 'wirdReminderMinute';
  static const String _wirdEnabledKey = 'wirdNotificationsEnabled';
  static const String _stylePresetKey = 'notificationStylePreset';
  static const String _anchorPosKey = 'overlayAnchorPosition';
  static const String _sideAlignKey = 'overlaySideAlignment';
  static const String _cardSizeKey = 'overlayCardSize';
  static const String _cardScaleKey = 'overlayCardScaleFactor';
  static const String _colorNameKey = 'overlayColorName';
  static const String _iconShapeKey = 'overlayIconShapeName';
  static const String _showOrnamentsKey = 'overlayShowOrnaments';
  static const String _progressiveHighlightKey = 'progressiveHighlightEnabled';
  static const String _showAboveAppsKey = 'overlayShowAboveApps';
  static const String _soundEnabledKey = 'notifSoundEnabled';
  static const String _vibrationEnabledKey = 'notifVibrationEnabled';
  static const String _customPrimaryKey = 'overlayCustomPrimary';
  static const String _customSecondaryKey = 'overlayCustomSecondary';
  static const String _customSurfStartKey = 'overlayCustomSurfStart';
  static const String _customSurfEndKey = 'overlayCustomSurfEnd';
  static const String _customBorderKey = 'overlayCustomBorder';
  static const String _customTextKey = 'overlayCustomText';
  static const String _customIconKey = 'overlayCustomIcon';
  static const String _customAlignXKey = 'overlayCustomAlignX';
  static const String _customAlignYKey = 'overlayCustomAlignY';
  static const String _useCustomAlignKey = 'overlayUseCustomAlign';
  static const String _fontFamilyKey = 'appFontFamily';
  static const String _alertFontFamilyKey = 'alertFontFamily';
  static const String _appFontScaleKey = 'appFontScale';
  static const String _compassCalibrateKey = 'compassAutoCalibrate';
  static const String _prayerReminderKey = 'prayerTimesReminderEnabled';
  static const String _prayerBeforeMinKey = 'prayerReminderMinutesBefore';
  static const String _tasbihHapticKey = 'tasbihHapticEnabled';
  static const String _tasbihTargetKey = 'tasbihDefaultTarget';
  static const String _customWirdKey = 'modular_custom_wird_v2';
  static const String _wirdCustomOrderKey = 'wird_custom_order_v1';
  static const String _wirdSnoozeMinutesKey = 'wirdSnoozeMinutes';

  static final StreamController<ActiveDhikrAlert?> _alertStreamController =
      StreamController<ActiveDhikrAlert?>.broadcast();
  static final StreamController<String> _navigationStreamController =
      StreamController<String>.broadcast();
  static final StreamController<WirdCountdownState> _wirdStreamController =
      StreamController<WirdCountdownState>.broadcast();
  static final StreamController<AzkariSettingsConfig>
      _settingsStreamController =
      StreamController<AzkariSettingsConfig>.broadcast();

  static Stream<ActiveDhikrAlert?> get activeAlertStream =>
      _alertStreamController.stream;
  static Stream<String> get navigationStream =>
      _navigationStreamController.stream;
  static Stream<WirdCountdownState> get wirdStateStream =>
      _wirdStreamController.stream;
  static Stream<AzkariSettingsConfig> get settingsStream =>
      _settingsStreamController.stream;
  static Stream<AzkariSettingsConfig> get appearanceStream =>
      _settingsStreamController.stream;

  static void Function(String routeName)? onNavigateToRoute;
  static String? _pendingLaunchRoute;
  static int? _pendingQuranPage;
  static ActiveDhikrAlert? _currentAlert;
  static ActiveDhikrAlert? get currentAlert => _currentAlert;

  static String? consumePendingLaunchRoute() {
    final route = _pendingLaunchRoute;
    _pendingLaunchRoute = null;
    return route;
  }

  static int? consumePendingQuranPage() {
    final page = _pendingQuranPage;
    _pendingQuranPage = null;
    return page;
  }

  static final List<void Function(String routeName)> _routeListeners = [];
  static final List<void Function(WirdCountdownState state)> _wirdListeners =
      [];
  static final List<void Function(ActiveDhikrAlert? alert)> _alertListeners =
      [];
  static final List<void Function(AzkariSettingsConfig config)>
      _settingsListeners = [];

  static void addRouteListener(void Function(String routeName) listener) {
    if (!_routeListeners.contains(listener)) _routeListeners.add(listener);
  }

  static void removeRouteListener(void Function(String routeName) listener) {
    _routeListeners.remove(listener);
  }

  static void addWirdListener(
      void Function(WirdCountdownState state) listener) {
    if (!_wirdListeners.contains(listener)) _wirdListeners.add(listener);
  }

  static void removeWirdListener(
      void Function(WirdCountdownState state) listener) {
    _wirdListeners.remove(listener);
  }

  static void addAlertListener(
      void Function(ActiveDhikrAlert? alert) listener) {
    if (!_alertListeners.contains(listener)) _alertListeners.add(listener);
  }

  static void removeAlertListener(
      void Function(ActiveDhikrAlert? alert) listener) {
    _alertListeners.remove(listener);
  }

  static void addSettingsListener(
      void Function(AzkariSettingsConfig config) listener) {
    if (!_settingsListeners.contains(listener)) {
      _settingsListeners.add(listener);
    }
  }

  static void removeSettingsListener(
      void Function(AzkariSettingsConfig config) listener) {
    _settingsListeners.remove(listener);
  }

  static void addAppearanceListener(
      void Function(AzkariSettingsConfig config) listener) {
    addSettingsListener(listener);
  }

  static void removeAppearanceListener(
      void Function(AzkariSettingsConfig config) listener) {
    removeSettingsListener(listener);
  }

  static Future<void> hideBlackOverlayCompletely() async {
    if (!_isAndroid) return;
    for (final method in const [
      'hideFloatingDhikr',
      'hideOverlay',
      'stopOverlayService',
      'stopAdhanAudio',
      'dismissAllAdhan',
    ]) {
      try {
        await _overlayChannel.invokeMethod<void>(method);
      } catch (_) {}
    }
    try {
      await _adhanChannel.invokeMethod<void>('stopAdhanAudio');
    } catch (_) {}
  }

  static Future<void> hideOverlayCard() => dismissAllAlertsAndAudioNow();

  static Future<void> dismissAllAlertsAndAudioNow() async {
    _reappearTimer?.cancel();
    _reappearTimer = null;
    dismissCurrentAlert();
    await stopAudioTrack();
    await hideBlackOverlayCompletely();
    try {
      await _plugin.cancelAll();
    } catch (_) {}
  }

  static Future<void> requestIgnoreBatteryOptimizationsIfNeeded() async {
    if (!_isAndroid) return;
    try {
      final bool alreadyIgnored = await _overlayChannel.invokeMethod<bool>(
            'isIgnoringBatteryOptimizations',
          ) ??
          false;
      if (!alreadyIgnored) {
        await _overlayChannel.invokeMethod<bool>(
          'requestIgnoreBatteryOptimizations',
        );
      }
    } catch (_) {}
  }

  static Future<void> requestOverlayPermission() async {
    if (!_isAndroid) return;
    await hideBlackOverlayCompletely();
    try {
      await _overlayChannel.invokeMethod<void>('requestOverlayPermission');
    } on PlatformException catch (e) {
      debugPrint('Overlay permission error: ${e.code} - ${e.message}');
    } on MissingPluginException catch (e) {
      debugPrint('Overlay channel is not implemented: $e');
    } catch (e) {
      debugPrint('Unexpected overlay permission error: $e');
    }
  }

  static Future<void> pushNativeFloatingOverlay(
    ActiveDhikrAlert alert,
    AzkariSettingsConfig config,
  ) async {
    await hideBlackOverlayCompletely();
  }

  static Future<void> init({
    void Function(String routeName)? onNavigate,
  }) async {
    if (onNavigate != null) {
      onNavigateToRoute = onNavigate;
    }

    if (!_initialized) {
      tz.initializeTimeZones();
      try {
        final String localName = tz.local.name;
        if (localName.isEmpty || localName == 'UTC') {
          tz.setLocalLocation(tz.getLocation('Asia/Aden'));
        }
      } catch (_) {
        try {
          tz.setLocalLocation(tz.getLocation('UTC'));
        } catch (_) {}
      }

      const AndroidInitializationSettings androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const DarwinInitializationSettings darwinSettings =
          DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true,
      );

      const InitializationSettings initSettings = InitializationSettings(
        android: androidSettings,
        iOS: darwinSettings,
      );

      await _plugin.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _handleNotificationResponse,
        onDidReceiveBackgroundNotificationResponse:
            _handleBackgroundNotificationResponse,
      );

      final IOSFlutterLocalNotificationsPlugin? iosPlugin =
          _plugin.resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin>();
      if (iosPlugin != null) {
        try {
          await iosPlugin.requestPermissions(
            alert: true,
            badge: true,
            sound: true,
          );
        } catch (_) {}
      }

      final AndroidFlutterLocalNotificationsPlugin? androidPlugin =
          _plugin.resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>();

      if (androidPlugin != null) {
        try {
          await androidPlugin.requestNotificationsPermission();
        } catch (_) {}
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _audioChannelId,
            'مشغل الصوت الخارجي',
            description: 'التحكم بتشغيل وايقاف صوت الاذكار من شريط الاشعارات',
            importance: Importance.low,
            playSound: false,
            enableVibration: false,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _periodChannelId,
            'اذكار الصباح والمساء',
            description: 'تنبيهات اذكار الصباح والمساء في وقتها',
            importance: Importance.max,
            playSound: true,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _wirdChannelId,
            'الورد اليومي',
            description: 'اشعارات الورد اليومي',
            importance: Importance.high,
            playSound: true,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _periodicChannelId,
            'الاشعارات',
            description: 'اشعارات الاذكار',
            importance: Importance.high,
            playSound: true,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _prayerChannelId,
            'اوقات الصلوات',
            description: 'تنبيهات اوقات الصلوات',
            importance: Importance.high,
            playSound: false,
            enableVibration: true,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _quranWirdChannelId,
            'ورد القرآن اليومي',
            description: 'تذكير بارز لمتابعة ورد القرآن الكريم مع زر تأجيل ساعة',
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
            enableLights: true,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _launcherChannelId,
            'تشغيل اذكارى',
            description: 'اشعار سريع لفتح التطبيق',
            importance: Importance.low,
            playSound: false,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _fridaySalawatChannelId,
            'ساعة الجمعة والصلاة على النبي',
            description: 'تذكير لطيف يوم الجمعة بالإكثار من الصلاة على النبي ﷺ قبل المغرب',
            importance: Importance.high,
            playSound: true,
          ),
        );
        await androidPlugin.createNotificationChannel(
          const AndroidNotificationChannel(
            _qiyamQuietChannelId,
            'تذكير قيام الليل الهادئ',
            description: 'تذكير صامت بدون صوت أو اهتزاز لقيام الليل حتى لا يزعج النوم',
            importance: Importance.low,
            playSound: false,
            enableVibration: false,
            enableLights: false,
          ),
        );
      }

      try {
        final launchDetails = await _plugin.getNotificationAppLaunchDetails();
        if (launchDetails?.didNotificationLaunchApp == true &&
            launchDetails?.notificationResponse != null) {
          final resp = launchDetails!.notificationResponse!;
          if (resp.actionId == _actionQuranWirdSnooze1h) {
            unawaited(snoozeQuranWirdOneHour());
          } else {
            final launchPayload = resp.payload ?? '';
            if (launchPayload.startsWith('route:') ||
                launchPayload.startsWith('dismiss_route:') ||
                resp.actionId == _actionQuranWirdOpen) {
              String route = launchPayload
                  .replaceFirst('dismiss_route:', '')
                  .replaceFirst('route:', '');
              if (resp.actionId == _actionQuranWirdOpen &&
                  !route.startsWith('/quran')) {
                route = '/quran';
              }
              final parsed = _parseQuranRoute(route);
              _pendingLaunchRoute = parsed.route;
              if (parsed.page != null) {
                _pendingQuranPage = parsed.page;
              }
            }
          }
        }
      } catch (_) {}

      _initialized = true;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      if (!prefs.containsKey(_soundEnabledKey)) {
        await prefs.setBool(_soundEnabledKey, true);
      }
      if (!prefs.containsKey(_vibrationEnabledKey)) {
        await prefs.setBool(_vibrationEnabledKey, true);
      }
      if (!prefs.containsKey(_colorNameKey)) {
        await prefs.setString(_colorNameKey, 'زمردي');
      }
      if (!prefs.containsKey('intervalMinutes')) {
        await prefs.setInt('intervalMinutes', 10);
      }
      if (!prefs.containsKey(serenityMotionEnabledKey)) {
        await prefs.setBool(serenityMotionEnabledKey, true);
      }
      if (!prefs.containsKey(serenityHapticEnabledKey)) {
        await prefs.setBool(serenityHapticEnabledKey, true);
      }
      if (!prefs.containsKey(dhikrTapEffectStyleKey)) {
        await prefs.setString(dhikrTapEffectStyleKey, 'auto');
      }
    } catch (_) {}

    await ensureWirdCountdownInitialized();
    await rescheduleAll();
  }

  static ({String route, int? page}) _parseQuranRoute(String raw) {
    if (raw.startsWith('/quran:')) {
      final pageStr = raw.replaceFirst('/quran:', '');
      final page = int.tryParse(pageStr);
      return (route: '/quran', page: page);
    }
    return (route: raw, page: null);
  }

  @pragma('vm:entry-point')
  static void _handleBackgroundNotificationResponse(
      NotificationResponse response) {
    if (response.actionId == _actionQuranWirdSnooze1h) {
      unawaited(snoozeQuranWirdOneHour());
      return;
    }
    if (response.actionId == _actionToggleAudio) {
      unawaited(pauseOrResumeAudioTrack());
    } else if (response.actionId == _actionStopAudio) {
      unawaited(dismissAllAlertsAndAudioNow());
    } else if (response.actionId == _actionDismissCircle) {
      if (response.id != null) {
        unawaited(_plugin.cancel(response.id!));
      }
    }
  }

  static void _handleNotificationResponse(NotificationResponse response) {
    if (response.actionId == _actionQuranWirdSnooze1h) {
      if (response.id != null) {
        unawaited(_plugin.cancel(response.id!));
      }
      unawaited(snoozeQuranWirdOneHour());
      return;
    }
    if (response.actionId == _actionQuranWirdOpen) {
      if (response.id != null) {
        unawaited(_plugin.cancel(response.id!));
      }
      final String rawPayload = response.payload ?? 'route:/quran';
      final String clean = rawPayload
          .replaceFirst('dismiss_route:', '')
          .replaceFirst('route:', '');
      final parsed =
          _parseQuranRoute(clean.startsWith('/quran') ? clean : '/quran');
      if (parsed.page != null) {
        _pendingQuranPage = parsed.page;
      }
      navigateTo(parsed.route);
      return;
    }
    if (response.actionId == _actionToggleAudio) {
      unawaited(pauseOrResumeAudioTrack());
      return;
    }
    if (response.actionId == _actionStopAudio) {
      unawaited(dismissAllAlertsAndAudioNow());
      return;
    }
    if (response.actionId == _actionDismissCircle) {
      dismissCurrentAlert();
      if (response.id != null) {
        unawaited(_plugin.cancel(response.id!));
      }
      return;
    }

    final String payload = response.payload ?? '';
    if (payload.startsWith('dismiss_route:')) {
      final String targetRoute = payload.replaceFirst('dismiss_route:', '');
      dismissCurrentAlert();
      if (response.id != null) {
        unawaited(_plugin.cancel(response.id!));
      }
      final parsed = _parseQuranRoute(targetRoute);
      if (parsed.page != null) _pendingQuranPage = parsed.page;
      navigateTo(parsed.route);
      return;
    }

    if (payload.startsWith('route:')) {
      final String targetRoute = payload.replaceFirst('route:', '');
      if (response.id != null) {
        unawaited(_plugin.cancel(response.id!));
      }
      final parsed = _parseQuranRoute(targetRoute);
      if (parsed.page != null) _pendingQuranPage = parsed.page;
      navigateTo(parsed.route);
    }
  }

  static void navigateTo(String routeName) {
    dismissCurrentAlert();
    final parsed = _parseQuranRoute(routeName);
    if (parsed.page != null) {
      _pendingQuranPage = parsed.page;
    }
    if (_routeListeners.isEmpty) {
      _pendingLaunchRoute = parsed.route;
    }
    _navigationStreamController.add(parsed.route);
    if (onNavigateToRoute != null) {
      onNavigateToRoute!(parsed.route);
    }
    for (final listener in List.of(_routeListeners)) {
      listener(parsed.route);
    }
  }

  static void dismissCurrentAlert() {
    _autoHideAlertTimer?.cancel();
    _autoHideAlertTimer = null;
    _currentAlert = null;
    _alertStreamController.add(null);
    for (final listener in List.of(_alertListeners)) {
      listener(null);
    }
  }

  static Future<String> triggerPeriodicDhikrAlert() async {
    _reappearTimer?.cancel();
    _reappearTimer = null;
    await hideBlackOverlayCompletely();
    final cfg = await getSettingsConfig();
    if (cfg.vibrationEnabled) {
      HapticFeedback.mediumImpact();
    }
    if (cfg.soundEnabled) {
      SystemSound.play(SystemSoundType.click);
    }

    final String nextDhikr = await getNextMyNotificationDhikr();
    final alert = ActiveDhikrAlert(
      id: 'periodic_${DateTime.now().millisecondsSinceEpoch}',
      routeTarget: '/my_adhkar',
      categoryTitle: '',
      title: '',
      body: nextDhikr,
      isWirdReminder: false,
      allowLater: false,
      dismissOnTap: true,
      isMorningEveningCircle: false,
      circleLabel: '',
    );

    _currentAlert = alert;
    _alertStreamController.add(alert);
    for (final listener in List.of(_alertListeners)) {
      listener(alert);
    }
    _scheduleAutoDismissAfterConfiguredDuration();
    return nextDhikr;
  }

  static Future<void> triggerWirdReminderAlert({
    String? customWirdText,
    int? customTargetCount,
  }) async {
    _autoHideAlertTimer?.cancel();
    _autoHideAlertTimer = null;
    _reappearTimer?.cancel();
    _reappearTimer = null;
    await hideBlackOverlayCompletely();
    final cfg = await getSettingsConfig();
    if (cfg.vibrationEnabled) {
      HapticFeedback.mediumImpact();
    }
    if (cfg.soundEnabled) {
      SystemSound.play(SystemSoundType.click);
    }

    WirdCountdownState state = await ensureWirdCountdownInitialized();
    if (customWirdText != null && customWirdText.trim().isNotEmpty) {
      final int target = _safeInt(
        customTargetCount ?? state.targetCount,
        state.targetCount,
        1,
        10000,
      );
      state = state.copyWith(
        text: customWirdText.trim(),
        targetCount: target,
        remainingCount:
            state.remainingCount > target ? target : state.remainingCount,
        updatedAt: DateTime.now(),
      );
      await _persistAndPublishWirdState(state, showCountdownNotif: false);
    }

    final alert = ActiveDhikrAlert(
      id: 'wird_${DateTime.now().millisecondsSinceEpoch}',
      routeTarget: '/wird',
      categoryTitle: 'ورد اليوم',
      title: 'ورد اليوم',
      body: state.text,
      remainingWird: state.remainingCount,
      targetWird: state.targetCount,
      isWirdReminder: true,
      allowLater: true,
      dismissOnTap: false,
      isMorningEveningCircle: false,
      circleLabel: '',
    );

    _currentAlert = alert;
    _alertStreamController.add(alert);
    for (final listener in List.of(_alertListeners)) {
      listener(alert);
    }
  }

  static Future<void> triggerStyledAlert(ActiveDhikrAlert alert) async {
    if (alert.isWirdReminder || alert.remainingWird != null) {
      await triggerWirdReminderAlert(
        customWirdText: alert.body,
        customTargetCount: alert.targetWird,
      );
    } else {
      await triggerPeriodicDhikrAlert();
    }
  }

  static Future<AzkariSettingsConfig> getSettingsConfig() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final String presetStr = prefs.getString(_stylePresetKey) ??
        NotificationStylePreset.masculineRoyal.name;
    final String anchorStr =
        prefs.getString(_anchorPosKey) ?? OverlayAnchorPosition.top.name;
    final String sideStr =
        prefs.getString(_sideAlignKey) ?? OverlaySideAlignment.center.name;
    final String sizeStr =
        prefs.getString(_cardSizeKey) ?? OverlayCardSize.standard.name;

    final rawScalePref =
        _safeDouble(prefs.get(_cardScaleKey), 0.72, 0.1, 100.0);
    final double normalizedRawScale = rawScalePref > 1.02
        ? (0.55 +
                ((rawScalePref.clamp(0.82, 1.28) - 0.82) / (1.28 - 0.82)) *
                    0.45)
            .clamp(0.55, 1.0)
        : rawScalePref.clamp(0.55, 1.0);

    Map<String, dynamic>? settingsTabMap;
    final String? settingsTabRaw =
        prefs.getString('azkari_settings_tab_state_v1');
    if (settingsTabRaw != null && settingsTabRaw.isNotEmpty) {
      try {
        final decoded = json.decode(settingsTabRaw);
        if (decoded is Map<String, dynamic>) settingsTabMap = decoded;
      } catch (_) {}
    }

    return AzkariSettingsConfig(
      stylePreset: NotificationStylePreset.values.firstWhere(
        (e) => e.name == presetStr,
        orElse: () => NotificationStylePreset.masculineRoyal,
      ),
      anchorPosition: OverlayAnchorPosition.values.firstWhere(
        (e) => e.name == anchorStr,
        orElse: () => OverlayAnchorPosition.top,
      ),
      sideAlignment: OverlaySideAlignment.values.firstWhere(
        (e) => e.name == sideStr,
        orElse: () => OverlaySideAlignment.center,
      ),
      cardSize: OverlayCardSize.values.firstWhere(
        (e) => e.name == sizeStr,
        orElse: () => OverlayCardSize.standard,
      ),
      cardScaleFactor: normalizedRawScale,
      colorName: (prefs.getString(_colorNameKey) ?? 'زمردي').isNotEmpty
          ? (prefs.getString(_colorNameKey) ?? 'زمردي')
          : 'زمردي',
      iconShapeName: (prefs.getString(_iconShapeKey) ?? 'هلال').isNotEmpty
          ? (prefs.getString(_iconShapeKey) ?? 'هلال')
          : 'هلال',
      showOrnaments: prefs.getBool(_showOrnamentsKey) ?? false,
      progressiveHighlightEnabled:
          prefs.getBool(_progressiveHighlightKey) ?? true,
      showAboveApps: prefs.getBool(_showAboveAppsKey) ?? false,
      soundEnabled: prefs.getBool(_soundEnabledKey) ?? true,
      vibrationEnabled: prefs.getBool(_vibrationEnabledKey) ?? true,
      customPrimaryColor: prefs.getInt(_customPrimaryKey) ?? 0xFF0F766E,
      customSecondaryColor: prefs.getInt(_customSecondaryKey) ?? 0xFFD97706,
      customSurfaceStartColor: prefs.getInt(_customSurfStartKey) ?? 0xFFFFFFFF,
      customSurfaceEndColor: prefs.getInt(_customSurfEndKey) ?? 0xFFF0FDFA,
      customBorderColor: prefs.getInt(_customBorderKey) ?? 0xFF2DD4BF,
      customTextColor: prefs.getInt(_customTextKey) ?? 0xFF102A27,
      customIconColor: prefs.getInt(_customIconKey) ?? 0xFF14B8A6,
      customAlignmentX:
          _safeDouble(prefs.get(_customAlignXKey), 0.0, -1.0, 1.0),
      customAlignmentY:
          _safeDouble(prefs.get(_customAlignYKey), -0.75, -1.0, 1.0),
      useCustomAlignment: prefs.getBool(_useCustomAlignKey) ?? false,
      themeMode: () {
        final direct = prefs.getString('appThemeMode')?.trim();
        if (direct != null && direct.isNotEmpty) return direct;
        final rawSettings = prefs.getString('azkari_settings_tab_state_v1');
        if (rawSettings != null && rawSettings.isNotEmpty) {
          try {
            final decoded = json.decode(rawSettings);
            if (decoded is Map && decoded['themeMode'] is String) {
              final m = (decoded['themeMode'] as String).trim();
              if (m.isNotEmpty) return m;
            }
          } catch (_) {}
        }
        return 'dark';
      }(),
      fontFamily: () {
        final f = (prefs.getString(_fontFamilyKey) ?? 'Cairo').trim();
        return (f.isEmpty || f == 'Arial') ? 'Cairo' : f;
      }(),
      alertFontFamily: () {
        final f = (prefs.getString(_alertFontFamilyKey) ?? 'Cairo').trim();
        return (f.isEmpty || f == 'Arial') ? 'Cairo' : f;
      }(),
      appFontScale: _safeDouble(prefs.get(_appFontScaleKey), 1.0, 0.85, 1.35),
      compassAutoCalibrate: prefs.getBool(_compassCalibrateKey) ?? true,
      prayerTimesReminderEnabled: prefs.getBool(_prayerReminderKey) ?? true,
      prayerReminderMinutesBefore:
          _safeInt(prefs.get(_prayerBeforeMinKey), 10, 0, 60),
      tasbihHapticEnabled: prefs.getBool(_tasbihHapticKey) ?? true,
      tasbihDefaultTarget: _safeInt(prefs.get(_tasbihTargetKey), 33, 1, 10000),
      generalNotifications: prefs.getBool('generalNotifications') ?? true,
      morningNotifications: prefs.getBool('morningNotifications') ?? true,
      eveningNotifications: prefs.getBool('eveningNotifications') ?? true,
      wirdNotifications: prefs.getBool(_wirdEnabledKey) ?? true,
      periodicNotifications: prefs.getBool('periodicNotifications') ?? true,
      backgroundWorkEnabled: prefs.getBool('backgroundWorkEnabled') ?? true,
      morningHour: _safeInt(
          prefs.get('morningHour') ?? settingsTabMap?['morningHour'], 6, 0, 23),
      morningMinute: _safeInt(
          prefs.get('morningMinute') ?? settingsTabMap?['morningMinute'],
          0,
          0,
          59),
      eveningHour: _safeInt(
          prefs.get('eveningHour') ?? settingsTabMap?['eveningHour'],
          16,
          0,
          23),
      eveningMinute: _safeInt(
          prefs.get('eveningMinute') ?? settingsTabMap?['eveningMinute'],
          30,
          0,
          59),
      wirdHour: _safeInt(prefs.get(_wirdHourKey), 20, 0, 23),
      wirdMinute: _safeInt(prefs.get(_wirdMinuteKey), 0, 0, 59),
      wirdTargetCount: _safeInt(prefs.get('wirdTargetCount'), 100, 1, 10000),
      wirdSnoozeMinutes:
          _safeInt(prefs.get(_wirdSnoozeMinutesKey), 60, 15, 180),
      intervalMinutes: _safeInt(prefs.get('intervalMinutes'), 10, 1, 240),
    );
  }

  static Future<AzkariSettingsConfig> getAppearanceConfig() =>
      getSettingsConfig();

  static Future<void> saveSettingsConfig(AzkariSettingsConfig config) async {
    final safeConfig = config.copyWith(
      cardScaleFactor: config.cardScaleFactor.clamp(0.55, 1.0),
    );
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_stylePresetKey, safeConfig.stylePreset.name);
    await prefs.setString(_anchorPosKey, safeConfig.anchorPosition.name);
    await prefs.setString(_sideAlignKey, safeConfig.sideAlignment.name);
    await prefs.setString(_cardSizeKey, safeConfig.cardSize.name);
    await prefs.setDouble(_cardScaleKey, safeConfig.cardScaleFactor);
    await prefs.setString(_colorNameKey, safeConfig.colorName);
    await prefs.setString(_iconShapeKey, safeConfig.iconShapeName);
    await prefs.setBool(_showOrnamentsKey, safeConfig.showOrnaments);
    await prefs.setBool(
      _progressiveHighlightKey,
      safeConfig.progressiveHighlightEnabled,
    );
    await prefs.setBool(_showAboveAppsKey, safeConfig.showAboveApps);
    await prefs.setBool(_soundEnabledKey, safeConfig.soundEnabled);
    await prefs.setBool(_vibrationEnabledKey, safeConfig.vibrationEnabled);
    await prefs.setInt(_customPrimaryKey, safeConfig.customPrimaryColor);
    await prefs.setInt(_customSecondaryKey, safeConfig.customSecondaryColor);
    await prefs.setInt(_customSurfStartKey, safeConfig.customSurfaceStartColor);
    await prefs.setInt(_customSurfEndKey, safeConfig.customSurfaceEndColor);
    await prefs.setInt(_customBorderKey, safeConfig.customBorderColor);
    await prefs.setInt(_customTextKey, safeConfig.customTextColor);
    await prefs.setInt(_customIconKey, safeConfig.customIconColor);
    await prefs.setDouble(_customAlignXKey, safeConfig.customAlignmentX);
    await prefs.setDouble(_customAlignYKey, safeConfig.customAlignmentY);
    await prefs.setBool(_useCustomAlignKey, safeConfig.useCustomAlignment);
    await prefs.setString('appThemeMode', safeConfig.themeMode);
    await prefs.setString(_fontFamilyKey, safeConfig.fontFamily);
    await prefs.setString(_alertFontFamilyKey, safeConfig.alertFontFamily);
    await prefs.setDouble(_appFontScaleKey, safeConfig.safeFontScale);
    await prefs.setBool(_compassCalibrateKey, safeConfig.compassAutoCalibrate);
    await prefs.setBool(
        _prayerReminderKey, safeConfig.prayerTimesReminderEnabled);
    await prefs.setInt(
        _prayerBeforeMinKey, safeConfig.prayerReminderMinutesBefore);
    await prefs.setBool(_tasbihHapticKey, safeConfig.tasbihHapticEnabled);
    await prefs.setInt(_tasbihTargetKey, safeConfig.tasbihDefaultTarget);

    await prefs.setBool(
        'generalNotifications', safeConfig.generalNotifications);
    await prefs.setBool(
        'morningNotifications', safeConfig.morningNotifications);
    await prefs.setBool(
        'eveningNotifications', safeConfig.eveningNotifications);
    await prefs.setBool(_wirdEnabledKey, safeConfig.wirdNotifications);
    await prefs.setBool(
        'periodicNotifications', safeConfig.periodicNotifications);
    await prefs.setBool(
        'backgroundWorkEnabled', safeConfig.backgroundWorkEnabled);
    await prefs.setInt('morningHour', safeConfig.morningHour);
    await prefs.setInt('morningMinute', safeConfig.morningMinute);
    await prefs.setInt('eveningHour', safeConfig.eveningHour);
    await prefs.setInt('eveningMinute', safeConfig.eveningMinute);
    await prefs.setInt(_wirdHourKey, safeConfig.wirdHour);
    await prefs.setInt(_wirdMinuteKey, safeConfig.wirdMinute);
    await prefs.setInt('wirdTargetCount', safeConfig.wirdTargetCount);
    await prefs.setInt(_wirdSnoozeMinutesKey, safeConfig.wirdSnoozeMinutes);
    await prefs.setInt('intervalMinutes', safeConfig.intervalMinutes);

    _settingsStreamController.add(safeConfig);
    for (final listener in List.of(_settingsListeners)) {
      listener(safeConfig);
    }
    scheduleRescheduleDebounced(force: true);
  }

  static Future<void> saveAppearanceConfig(AzkariSettingsConfig config) =>
      saveSettingsConfig(config);

  static Future<List<WirdItem>> _loadCombinedWirdList() async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<WirdItem> list = List<WirdItem>.from(initialWirdItems);
    final String? raw = prefs.getString(_customWirdKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = json.decode(raw);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              list.add(
                WirdItem(
                  id: (item['id'] ?? 'w_custom_${list.length}').toString(),
                  title: 'ورد اليوم',
                  text: (item['text'] ?? 'سبحان الله').toString(),
                  targetCount: _safeInt(item['targetCount'], 100, 1, 10000),
                  isCustom: true,
                ),
              );
            }
          }
        }
      } catch (_) {}
    }

    final String? orderRaw = prefs.getString(_wirdCustomOrderKey);
    if (orderRaw != null && orderRaw.isNotEmpty) {
      try {
        final decodedOrder = json.decode(orderRaw);
        if (decodedOrder is List && decodedOrder.isNotEmpty) {
          final orderTexts =
              decodedOrder.map((e) => e.toString().trim()).toList();
          list.sort((a, b) {
            final idxA = orderTexts.indexOf(a.text.trim());
            final idxB = orderTexts.indexOf(b.text.trim());
            if (idxA == -1 && idxB == -1) return 0;
            if (idxA == -1) return 1;
            if (idxB == -1) return -1;
            return idxA.compareTo(idxB);
          });
        }
      } catch (_) {}
    }

    return list;
  }

  static Future<WirdCountdownState> ensureWirdCountdownInitialized({
    String? preferredItemId,
  }) async {
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    try {
      await prefs.reload();
    } catch (_) {}
    final List<WirdItem> items = await _loadCombinedWirdList();
    final WirdItem selected = preferredItemId != null
        ? items.firstWhere(
            (w) => w.id == preferredItemId,
            orElse: () => items.first,
          )
        : items.first;

    final String? rawState = prefs.getString(_wirdStateKey);
    if (rawState != null && rawState.isNotEmpty) {
      try {
        final decoded = json.decode(rawState);
        if (decoded is Map<String, dynamic>) {
          final state = WirdCountdownState.fromJson(decoded);
          if (preferredItemId == null || state.itemId == selected.id) {
            return state;
          }
        }
      } catch (_) {}
    }

    final initialState = WirdCountdownState(
      itemId: selected.id,
      title: 'ورد اليوم',
      text: selected.text,
      remainingCount: selected.targetCount,
      targetCount: selected.targetCount,
      updatedAt: DateTime.now(),
    );
    await _persistAndPublishWirdState(initialState, showCountdownNotif: false);
    return initialState;
  }

  static Future<void> _persistAndPublishWirdState(
    WirdCountdownState state, {
    bool showCountdownNotif = true,
  }) async {
    final safeState = state.copyWith(title: 'ورد اليوم');
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    await prefs.setString(_wirdStateKey, json.encode(safeState.toJson()));
    _wirdStreamController.add(safeState);
    for (final listener in List.of(_wirdListeners)) {
      listener(safeState);
    }

    if (showCountdownNotif && _initialized) {
      const AndroidNotificationDetails details = AndroidNotificationDetails(
        _wirdChannelId,
        'الورد اليومي',
        channelDescription: 'اشعارات الورد اليومي',
        importance: Importance.high,
        priority: Priority.high,
        onlyAlertOnce: true,
      );

      try {
        await _plugin.show(
          _wirdCountdownNotifId,
          'ورد اليوم • ${safeState.text}',
          'المتبقي: ${safeState.remainingCount}',
          _buildNotificationDetails(details),
          payload: 'route:/wird',
        );
      } catch (_) {}
    }
  }

  static Future<WirdCountdownState> decrementWirdOnTap({
    bool openAlertCard = false,
    bool updateActiveAlert = true,
  }) async {
    final WirdCountdownState current = await ensureWirdCountdownInitialized();
    final bool completed = current.remainingCount <= 1;
    WirdCountdownState updated;

    if (!completed) {
      updated = current.copyWith(
        title: 'ورد اليوم',
        remainingCount: current.remainingCount - 1,
        updatedAt: DateTime.now(),
      );
    } else {
      final List<WirdItem> items = await _loadCombinedWirdList();
      if (items.isNotEmpty) {
        final int currentIdx = items.indexWhere((w) => w.id == current.itemId);
        final int nextIdx =
            currentIdx >= 0 ? (currentIdx + 1) % items.length : 0;
        final WirdItem nextItem = items[nextIdx];
        final int nextTarget = _safeInt(nextItem.targetCount, 100, 1, 10000);
        updated = WirdCountdownState(
          itemId: nextItem.id,
          title: 'ورد اليوم',
          text: nextItem.text,
          remainingCount: nextTarget,
          targetCount: nextTarget,
          updatedAt: DateTime.now(),
        );
      } else {
        updated = current.copyWith(
          title: 'ورد اليوم',
          remainingCount: 0,
          updatedAt: DateTime.now(),
        );
      }
    }

    await _persistAndPublishWirdState(updated, showCountdownNotif: false);
    await AzkariHubService.recordWirdCompleted(delta: 1);

    if (openAlertCard) {
      await triggerWirdReminderAlert(
        customWirdText: updated.text,
        customTargetCount: updated.targetCount,
      );
    } else if (updateActiveAlert && _currentAlert != null) {
      final refreshed = _currentAlert!.copyWith(
        title: 'ورد اليوم',
        categoryTitle: 'ورد اليوم',
        body: updated.text,
        remainingWird: updated.remainingCount,
        targetWird: updated.targetCount,
        isWirdReminder: true,
        allowLater: true,
        dismissOnTap: false,
      );
      _currentAlert = refreshed;
      _alertStreamController.add(refreshed);
      for (final listener in List.of(_alertListeners)) {
        listener(refreshed);
      }
    }

    return updated;
  }

  static Future<WirdCountdownState> resetWirdCountdown() async {
    final WirdCountdownState current = await ensureWirdCountdownInitialized();
    final WirdCountdownState resetState = current.copyWith(
      title: 'ورد اليوم',
      remainingCount: current.targetCount,
      updatedAt: DateTime.now(),
    );
    await _persistAndPublishWirdState(resetState, showCountdownNotif: false);
    return resetState;
  }

  static Future<WirdCountdownState> selectWirdItem(WirdItem item) async {
    final WirdCountdownState state = WirdCountdownState(
      itemId: item.id,
      title: 'ورد اليوم',
      text: item.text,
      remainingCount: item.targetCount,
      targetCount: item.targetCount,
      updatedAt: DateTime.now(),
    );
    await _persistAndPublishWirdState(state, showCountdownNotif: false);
    return state;
  }

  static Future<void> snoozeWirdReminder({int minutes = 60}) async {
    if (!_initialized) await init();
    dismissCurrentAlert();
    await _plugin.cancel(_wirdCountdownNotifId);
    await _plugin.cancel(_wirdScheduledId);

    final int safeMinutes = minutes.clamp(15, 180);
    final WirdCountdownState state = await ensureWirdCountdownInitialized();

    bool nativeSnoozed = false;
    if (_isAndroid) {
      try {
        nativeSnoozed = await _overlayChannel.invokeMethod<bool>(
              'scheduleWirdSnooze',
              {'minutes': safeMinutes},
            ) ==
            true;
      } catch (_) {}
    }

    if (!nativeSnoozed) {
      final tz.TZDateTime snoozeTime =
          tz.TZDateTime.now(tz.local).add(Duration(minutes: safeMinutes));

      const AndroidNotificationDetails details = AndroidNotificationDetails(
        _wirdChannelId,
        'الورد اليومي',
        channelDescription: 'اشعارات الورد اليومي',
        importance: Importance.high,
        priority: Priority.high,
      );

      await _zonedScheduleSafe(
        id: _wirdScheduledId,
        title: 'ورد اليوم • ${state.text}',
        body: 'المتبقي: ${state.remainingCount}',
        scheduledDate: snoozeTime,
        androidDetails: details,
        payload: 'route:/wird',
      );
    }

    _reappearTimer?.cancel();
    _reappearTimer = Timer(Duration(minutes: safeMinutes), () {
      unawaited(triggerWirdReminderAlert());
    });
  }

  static Future<void> laterWirdReminder({int minutes = 60}) async {
    await snoozeWirdReminder(minutes: minutes);
  }
  static Future<void> showPeriodicDhikrAlertNow({
    bool showSystemNotif = true,
  }) async {
    if (!_initialized) await init();
    final String shownDhikr = await triggerPeriodicDhikrAlert();

    if (showSystemNotif) {
      const AndroidNotificationDetails details = AndroidNotificationDetails(
        _periodicChannelId,
        'الاشعارات',
        channelDescription: 'اشعارات الاذكار',
        importance: Importance.high,
        priority: Priority.high,
        autoCancel: true,
      );
      await _plugin.show(
        _periodicBaseId,
        shownDhikr,
        '',
        _buildNotificationDetails(details),
        payload: 'dismiss_route:/my_adhkar',
      );
    }
  }

  static Future<void> showWirdAlertNow({bool showSystemNotif = true}) async {
    if (!_initialized) await init();
    final WirdCountdownState state = await ensureWirdCountdownInitialized();
    await triggerWirdReminderAlert(
      customWirdText: state.text,
      customTargetCount: state.targetCount,
    );

    if (showSystemNotif) {
      const AndroidNotificationDetails details = AndroidNotificationDetails(
        _wirdChannelId,
        'الورد اليومي',
        channelDescription: 'اشعارات الورد اليومي',
        importance: Importance.high,
        priority: Priority.high,
      );
      await _plugin.show(
        _wirdCountdownNotifId,
        'ورد اليوم • ${state.text}',
        'المتبقي: ${state.remainingCount}',
        _buildNotificationDetails(details),
        payload: 'route:/wird',
      );
    }
  }

  static Future<void> showMorningAdhkarCircleAlertNow({
    bool showSystemNotif = true,
  }) async {
    if (!_initialized) await init();
    _autoHideAlertTimer?.cancel();
    _autoHideAlertTimer = null;
    const String morningMessage =
        'حان وقت أذكار الصباح — اضغط لقراءة أذكار الصباح أو الاستماع لها';
    final alert = ActiveDhikrAlert(
      id: 'morning_circle_alert',
      routeTarget: '/morning',
      categoryTitle: 'أذكار الصباح',
      title: 'أذكار الصباح',
      body: morningMessage,
      allowLater: false,
      dismissOnTap: false,
      isMorningEveningCircle: true,
      isEvening: false,
      circleLabel: 'أذكار الصباح',
    );
    _currentAlert = alert;
    _alertStreamController.add(alert);
    for (final listener in List.of(_alertListeners)) {
      listener(alert);
    }
    if (showSystemNotif) {
      const AndroidNotificationDetails details = AndroidNotificationDetails(
        _periodChannelId,
        'اذكار الصباح والمساء',
        channelDescription: 'تنبيهات اذكار الصباح والمساء في وقتها',
        importance: Importance.max,
        priority: Priority.max,
        visibility: NotificationVisibility.public,
        ongoing: true,
        autoCancel: false,
        category: AndroidNotificationCategory.reminder,
        actions: <AndroidNotificationAction>[
          AndroidNotificationAction(
            _actionDismissCircle,
            'إلغاء',
            showsUserInterface: false,
            cancelNotification: true,
          ),
        ],
      );
      await _plugin.show(
        _morningId,
        'أذكار الصباح',
        morningMessage,
        _buildNotificationDetails(details),
        payload: 'dismiss_route:/morning',
      );
    }
  }

  static Future<void> showEveningAdhkarCircleAlertNow({
    bool showSystemNotif = true,
  }) async {
    if (!_initialized) await init();
    _autoHideAlertTimer?.cancel();
    _autoHideAlertTimer = null;
    const String eveningMessage =
        'حان وقت أذكار المساء — اضغط لقراءة أذكار المساء أو الاستماع لها';
    final alert = ActiveDhikrAlert(
      id: 'evening_circle_alert',
      routeTarget: '/evening',
      categoryTitle: 'أذكار المساء',
      title: 'أذكار المساء',
      body: eveningMessage,
      allowLater: false,
      dismissOnTap: false,
      isMorningEveningCircle: true,
      isEvening: true,
      circleLabel: 'أذكار المساء',
    );
    _currentAlert = alert;
    _alertStreamController.add(alert);
    for (final listener in List.of(_alertListeners)) {
      listener(alert);
    }
    if (showSystemNotif) {
      const AndroidNotificationDetails details = AndroidNotificationDetails(
        _periodChannelId,
        'اذكار الصباح والمساء',
        channelDescription: 'تنبيهات اذكار الصباح والمساء في وقتها',
        importance: Importance.max,
        priority: Priority.max,
        visibility: NotificationVisibility.public,
        ongoing: true,
        autoCancel: false,
        category: AndroidNotificationCategory.reminder,
        actions: <AndroidNotificationAction>[
          AndroidNotificationAction(
            _actionDismissCircle,
            'إلغاء',
            showsUserInterface: false,
            cancelNotification: true,
          ),
        ],
      );
      await _plugin.show(
        _eveningId,
        'أذكار المساء',
        eveningMessage,
        _buildNotificationDetails(details),
        payload: 'dismiss_route:/evening',
      );
    }
  }

  static Future<void> showMorningAdhkarAlertNow({
    bool showSystemNotif = true,
  }) async {
    await showMorningAdhkarCircleAlertNow(showSystemNotif: showSystemNotif);
  }

  static Future<void> showEveningAdhkarAlertNow({
    bool showSystemNotif = true,
  }) async {
    await showEveningAdhkarCircleAlertNow(showSystemNotif: showSystemNotif);
  }

  static Future<void> showDismissibleRegularNotification({
    int id = _testNotifId,
    required String title,
    required String body,
    String routeTarget = '/my_adhkar',
  }) async {
    if (!_initialized) await init();
    final String shownDhikr = await triggerPeriodicDhikrAlert();

    const AndroidNotificationDetails details = AndroidNotificationDetails(
      _periodicChannelId,
      'الاشعارات',
      channelDescription: 'اشعارات الاذكار',
      importance: Importance.high,
      priority: Priority.high,
      autoCancel: true,
    );

    await _plugin.show(
      id,
      shownDhikr,
      '',
      _buildNotificationDetails(details),
      payload: 'dismiss_route:$routeTarget',
    );
  }

  static Future<void> showImmediateTestNotification({
    String title = '',
    String body = '',
    String routeTarget = '/my_adhkar',
  }) async {
    await showDismissibleRegularNotification(
      id: _testNotifId,
      title: title,
      body: body,
      routeTarget: routeTarget,
    );
  }

  static Future<void> _syncPersistentLauncherNotification({
    required bool generalEnabled,
    required bool backgroundEnabled,
  }) async {
    if (!_isAndroid || !generalEnabled || !backgroundEnabled) {
      await _plugin.cancel(_persistentLauncherId);
      return;
    }

    const AndroidNotificationDetails details = AndroidNotificationDetails(
      _launcherChannelId,
      'تشغيل اذكارى',
      channelDescription: 'اشعار سريع لفتح التطبيق',
      importance: Importance.low,
      priority: Priority.low,
      ongoing: true,
      autoCancel: false,
      showWhen: false,
    );

    await _plugin.show(
      _persistentLauncherId,
      'اذكارى',
      '',
      _buildNotificationDetails(details),
      payload: 'route:/home',
    );
  }

  static tz.TZDateTime _nextInstanceOfTime(int hour, int minute) {
    final safeH = _safeInt(hour, 8, 0, 23);
    final safeM = _safeInt(minute, 0, 0, 59);
    final tz.TZDateTime now = tz.TZDateTime.now(tz.local);
    tz.TZDateTime scheduled = tz.TZDateTime(
      tz.local,
      now.year,
      now.month,
      now.day,
      safeH,
      safeM,
    );
    if (scheduled.isBefore(now)) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  static tz.TZDateTime _nextInstanceOfWeekdayTime(
    int weekday,
    int hour,
    int minute,
  ) {
    tz.TZDateTime scheduled = _nextInstanceOfTime(hour, minute);
    while (scheduled.weekday != weekday) {
      scheduled = scheduled.add(const Duration(days: 1));
    }
    return scheduled;
  }

  static Future<List<String>> _syncNativePeriodicPool(
    SharedPreferences prefs,
  ) async {
    final List<String> currentPool = _loadMyAdhkarOnlyPool(
      prefs,
      maxLength: 420,
    );
    if (currentPool.isEmpty) {
      await prefs.setString(_nativePeriodicPoolKey, json.encode(<String>[]));
      await prefs.setString(
        _nativePeriodicPoolSigKey,
        _computePoolSignature(currentPool),
      );
      await prefs.setInt(_nativePeriodicIndexKey, 0);
      return <String>[];
    }

    final Set<String> currentSet = currentPool.toSet();
    final String newSig = _computePoolSignature(currentPool);
    final List<String> savedPool = _decodeStringListPref(
      prefs.getString(_nativePeriodicPoolKey),
    );
    final String? savedSig = prefs.getString(_nativePeriodicPoolSigKey);
    final int savedIdx = prefs.getInt(_nativePeriodicIndexKey) ?? 0;

    if (savedPool.isNotEmpty &&
        savedSig == newSig &&
        savedPool.length == currentPool.length) {
      return savedPool;
    }

    final Set<String> savedSet = savedPool.toSet();
    final int clampedIdx = savedIdx.clamp(0, savedPool.length);
    final List<String> remaining = <String>[];
    final Set<String> inNext = <String>{};

    for (int i = clampedIdx; i < savedPool.length; i++) {
      final String item = savedPool[i];
      if (currentSet.contains(item) && inNext.add(item)) {
        remaining.add(item);
      }
    }

    final List<String> added = <String>[];
    for (final item in currentPool) {
      if (!savedSet.contains(item) && inNext.add(item)) {
        added.add(item);
      }
    }

    final List<String> nextCycle;
    if (savedPool.isEmpty) {
      nextCycle = _buildShuffledBag(currentPool);
    } else if (remaining.isEmpty && added.isEmpty) {
      final String? lastShown =
          clampedIdx > 0 ? savedPool[clampedIdx - 1] : savedPool.last;
      nextCycle = _buildShuffledBag(currentPool, avoidFirst: lastShown);
    } else {
      nextCycle = List<String>.from(remaining);
      final math.Random rng = math.Random();
      for (final item in added) {
        final int insertAt =
            nextCycle.isEmpty ? 0 : rng.nextInt(nextCycle.length + 1);
        nextCycle.insert(insertAt, item);
      }
    }

    await prefs.setString(_nativePeriodicPoolKey, json.encode(nextCycle));
    await prefs.setString(_nativePeriodicPoolSigKey, newSig);
    await prefs.setInt(_nativePeriodicIndexKey, 0);
    return nextCycle;
  }

  static int _resolveAccentInt(String colorName) {
    switch (colorName) {
      case 'برتقالي عصري':
        return 0xFF9A4E22;
      case 'بنفسجي سوسني':
        return 0xFF5B3A78;
      case 'رمادي ثلجي نيوني':
        return 0xFF3E4C5E;
      case 'بني متوهج':
        return 0xFF633B24;
      case 'نيون مبيض':
        return 0xFF334155;
      case 'دم الغزال':
        return 0xFF6B2735;
      case 'زمردي':
        return 0xFF10B981;
      case 'فيروزي':
        return 0xFF14B8A6;
      case 'كحلي':
        return 0xFF2563EB;
      case 'ذهبي':
        return 0xFFF59E0B;
      default:
        return 0xFF10B981;
    }
  }

  static Future<void> scheduleDailyPrayers({
    required Map<String, TimeOfDay> prayerTimes,
    int minutesBefore = 10,
  }) async {
    if (_isSchedulingPrayers) return;
    _isSchedulingPrayers = true;
    try {
      final AzkariSettingsConfig cfg = await getSettingsConfig();
      if (!cfg.generalNotifications || !cfg.prayerTimesReminderEnabled) {
        await UnifiedAdhanEngine.cancelAll();
        return;
      }
      await UnifiedAdhanEngine.rescheduleAll(explicitTimes: prayerTimes);
    } finally {
      _isSchedulingPrayers = false;
    }
  }

  static Future<Map<String, dynamic>> _loadNotificationTabOptions() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('azkari_notif_tab_state_v1');
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = json.decode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return <String, dynamic>{};
  }

  static Future<void> rescheduleAll({bool force = false}) async {
    if (_isRescheduling) return;
    _isRescheduling = true;
    try {
      final AzkariSettingsConfig cfg = await getSettingsConfig();
      final tabOptions = await _loadNotificationTabOptions();
      final List<WirdItem> nativeWirdItems =
          List<WirdItem>.from(await _loadCombinedWirdList());
      final Set<String> nativeWirdTexts =
          nativeWirdItems.map((item) => item.text).toSet();
      final int customTarget = _safeInt(
        tabOptions['wirdTargetCount'],
        cfg.wirdTargetCount,
        1,
        10000,
      );
      final dynamic rawCustomWirds = tabOptions['customWirds'];
      if (rawCustomWirds is List) {
        for (var i = 0; i < rawCustomWirds.length; i++) {
          final text = rawCustomWirds[i].toString().trim();
          if (text.isNotEmpty && nativeWirdTexts.add(text)) {
            nativeWirdItems.add(WirdItem(
              id: 'tab_custom_$i',
              title: 'ورد مخصص',
              text: text,
              targetCount: customTarget,
              isCustom: true,
            ));
          }
        }
      }
      final String savedSelection =
          (tabOptions['selectedWirdText'] ?? '').toString().trim();
      if (savedSelection.isNotEmpty && nativeWirdTexts.add(savedSelection)) {
        nativeWirdItems.insert(
          0,
          WirdItem(
            id: 'tab_selected_legacy',
            title: 'الورد المختار',
            text: savedSelection,
            targetCount: customTarget,
            isCustom: true,
          ),
        );
      }
      final SharedPreferences sharedPrefs =
          await SharedPreferences.getInstance();
      await sharedPrefs.setString(
        'wird_items_sync_v1',
        json.encode(nativeWirdItems
            .map((item) => {
                  'id': item.id,
                  'text': item.text,
                  'targetCount': item.targetCount,
                })
            .toList()),
      );

      final bool periodicMasterEnabled =
          cfg.generalNotifications && cfg.periodicNotifications;
      await sharedPrefs.setBool(
        'azkari_notifications_enabled_v1',
        periodicMasterEnabled,
      );
      final List<String> periodicPool =
          await _syncNativePeriodicPool(sharedPrefs);
      final String periodicPoolSig = _computePoolSignature(periodicPool);

      final String colorName =
          (tabOptions['colorName'] ?? cfg.colorName).toString();
      final int accentBorderInt = _resolveAccentInt(colorName);
      final int templateColorInt = (tabOptions['templateColorValue'] as int?) ??
          cfg.customSurfaceStartColor;
      final int textColorInt =
          (tabOptions['textColorValue'] as int?) ?? cfg.customTextColor;
      final int iconColorInt =
          (tabOptions['iconColorValue'] as int?) ?? accentBorderInt;
      final String sideAlignment =
          (tabOptions['sideAlignment'] ?? 'وسط').toString();
      final String resolvedAlertFont =
          (tabOptions['alertFontFamily'] ?? cfg.alertFontFamily).toString();
      final int snoozeMins = _safeInt(
        tabOptions['wirdSnoozeMinutes'],
        cfg.wirdSnoozeMinutes,
        15,
        180,
      );
      final String placement =
          (tabOptions['placement'] ?? 'أعلى الشاشة').toString();
      final int shapeIndex = _safeInt(tabOptions['shapeIndex'], 0, 0, 4);
      final String iconShapeName =
          (tabOptions['iconShapeName'] ?? cfg.iconShapeName).toString();
      final bool decoration = tabOptions['notifDecoration'] != false;
      final bool progressiveHighlight =
          (tabOptions['progressiveHighlightEnabled'] as bool?) ??
              cfg.progressiveHighlightEnabled;
      final int highlightColorInt =
          (tabOptions['highlightColorValue'] as int?) ??
              (sharedPrefs.getInt('highlightColorValue') ?? 0);
      final int highlightSpeedMs = _safeInt(
        tabOptions['highlightSpeedMs'] ??
            sharedPrefs.getInt('highlightSpeedMs'),
        220,
        100,
        450,
      );
      final int borderLineStyle = _safeInt(
        tabOptions['borderLineStyle'] ?? sharedPrefs.getInt('borderLineStyle'),
        1,
        0,
        2,
      );
      final double balancedScale = computeBalancedAlertScale(
        _safeDouble(tabOptions['notifSizeScale'], 0.72, 0.1, 1.0),
      );
      final int durationSecs =
          _safeInt(tabOptions['wirdDisplaySeconds'], 12, 4, 300);

      final int intervalMins =
          _safeInt(tabOptions['intervalMinutes'], cfg.intervalMinutes, 5, 180);
      final String morningAudio = _resolveAudioAssetOrUrlForSection(
        sharedPrefs,
        'morning',
        'audio/morning_adhkar.mp3',
      );
      final String eveningAudio = _resolveAudioAssetOrUrlForSection(
        sharedPrefs,
        'evening',
        'audio/evening_adhkar.mp3',
      );
      final String fridayAudio = _resolveAudioAssetOrUrlForSection(
        sharedPrefs,
        'friday_kahf',
        'audio/kahf_dibrov.mp3',
      );
      final bool quranWirdEnabled =
          sharedPrefs.getBool('quran_wird_reminder_enabled_v1') ?? false;
      final int qwHour =
          sharedPrefs.getInt('quran_wird_reminder_hour_v1') ?? 21;
      final int qwMinute =
          sharedPrefs.getInt('quran_wird_reminder_minute_v1') ?? 0;
      final String qwGoal =
          sharedPrefs.getString('quran_wird_reminder_goal_v1') ?? 'صفحة يومياً';
      final int qwPage =
          sharedPrefs.getInt('quran_bookmark_page_v1') ??
          sharedPrefs.getInt('quran_last_page_v1') ??
          1;
      final bool serenityMotionEnabled =
          sharedPrefs.getBool(serenityMotionEnabledKey) ?? true;
      final bool serenityHapticEnabled =
          sharedPrefs.getBool(serenityHapticEnabledKey) ?? true;
      final String dhikrTapEffectStyle =
          sharedPrefs.getString(dhikrTapEffectStyleKey) ?? 'auto';
      final String dhikrEntranceStyle =
          sharedPrefs.getString(dhikrEntranceStyleKey) ?? 'none';
      final bool fridayKahfEnabled =
          sharedPrefs.getBool(fridayKahfEnabledKey) ?? true;
      final int fridayKahfHour =
          _safeInt(sharedPrefs.getInt(fridayKahfHourKey), 8, 0, 23);
      final int fridayKahfMinute =
          _safeInt(sharedPrefs.getInt(fridayKahfMinuteKey), 0, 0, 59);
      final bool fridaySalawatEnabled =
          sharedPrefs.getBool(fridaySalawatEnabledKey) ?? true;
      final int fridaySalawatHour =
          _safeInt(sharedPrefs.getInt(fridaySalawatHourKey), 16, 0, 23);
      final int fridaySalawatMinute =
          _safeInt(sharedPrefs.getInt(fridaySalawatMinuteKey), 0, 0, 59);
      final bool qiyamEnabled =
          sharedPrefs.getBool(qiyamEnabledKey) ?? true;
      final int qiyamHour =
          _safeInt(sharedPrefs.getInt(qiyamHourKey), 23, 0, 23);
      final int qiyamMinute =
          _safeInt(sharedPrefs.getInt(qiyamMinuteKey), 0, 0, 59);

      final String schedSig = [
        cfg.generalNotifications,
        cfg.backgroundWorkEnabled,
        cfg.periodicNotifications,
        intervalMins,
        periodicPoolSig,
        cfg.morningNotifications,
        cfg.morningHour,
        cfg.morningMinute,
        morningAudio,
        cfg.eveningNotifications,
        cfg.eveningHour,
        cfg.eveningMinute,
        eveningAudio,
        fridayAudio,
        serenityMotionEnabled,
        serenityHapticEnabled,
        dhikrTapEffectStyle,
        dhikrEntranceStyle,
        fridayKahfEnabled,
        fridayKahfHour,
        fridayKahfMinute,
        fridaySalawatEnabled,
        fridaySalawatHour,
        fridaySalawatMinute,
        qiyamEnabled,
        qiyamHour,
        qiyamMinute,
        cfg.wirdNotifications,
        cfg.wirdHour,
        cfg.wirdMinute,
        savedSelection,
        customTarget,
        snoozeMins,
        quranWirdEnabled,
        qwHour,
        qwMinute,
        qwGoal,
        qwPage,
        colorName,
        templateColorInt,
        textColorInt,
        iconColorInt,
        sideAlignment,
        resolvedAlertFont,
        placement,
        shapeIndex,
        iconShapeName,
        decoration,
        progressiveHighlight,
        highlightColorInt,
        highlightSpeedMs,
        borderLineStyle,
        balancedScale.toStringAsFixed(2),
        durationSecs,
      ].join('|');

      await _syncPersistentLauncherNotification(
        generalEnabled: cfg.generalNotifications,
        backgroundEnabled: cfg.backgroundWorkEnabled,
      );

      const String schedSigKey = 'azkari_notif_sched_sig_v2';
      if (!force && sharedPrefs.getString(schedSigKey) == schedSig) {
        return;
      }

      await _plugin.cancel(_morningId);
      await _plugin.cancel(_eveningId);
      await _plugin.cancel(_fridayId);
      await _plugin.cancel(_fridaySalawatId);
      await _plugin.cancel(_fridaySalawatClosingId);
      await _plugin.cancel(_qiyamId);
      await _plugin.cancel(_wirdScheduledId);
      if (_isAndroid) {
        try {
          await _overlayChannel.invokeMethod<void>('cancelDailyWirdOverlay');
        } catch (_) {}
        try {
          await _overlayChannel.invokeMethod<void>('cancelPeriodicOverlay');
        } catch (_) {}
        for (final id in const [8151, 8152, 8153, 8256]) {
          try {
            await _overlayChannel.invokeMethod<void>(
              'cancelCircularOverlay',
              <String, dynamic>{'id': id},
            );
          } catch (_) {}
        }
        try {
          await _overlayChannel.invokeMethod<void>('cancelQuranWirdOverlay');
        } catch (_) {}
      }
      for (int i = 0; i < 16; i++) {
        await _plugin.cancel(_periodicBaseId + i);
      }

      if (!cfg.generalNotifications) {
        await sharedPrefs.setString(schedSigKey, schedSig);
        return;
      }

      if (cfg.periodicNotifications) {
        bool periodicScheduled = false;
        if (_isAndroid) {
          try {
            periodicScheduled = await _overlayChannel.invokeMethod<bool>(
                  'schedulePeriodicOverlay',
                  <String, dynamic>{
                    'intervalMinutes': intervalMins,
                    'shapeIndex': shapeIndex,
                    'placement': placement,
                    'sideAlignment': sideAlignment,
                    'colorName': colorName,
                    'iconShapeName': iconShapeName,
                    'fontFamily': resolvedAlertFont,
                    'primaryColor': accentBorderInt,
                    'templateColor': templateColorInt,
                    'borderColor': accentBorderInt,
                    'textColor': textColorInt,
                    'iconColor': iconColorInt,
                    'decoration': decoration,
                    'borderLineStyle': borderLineStyle,
                    'progressiveHighlight': progressiveHighlight,
                    'highlightColor': highlightColorInt,
                    'highlightSpeedMs': highlightSpeedMs,
                    'scale': balancedScale,
                    'durationSeconds': durationSecs,
                    'serenityMotionEnabled': serenityMotionEnabled,
                    'serenityHapticEnabled': serenityHapticEnabled,
                    'dhikrTapEffectStyle': dhikrTapEffectStyle,
                    'dhikrEntranceStyle': dhikrEntranceStyle,
                  },
                ) ==
                true;
          } catch (_) {}
        }

        if (!periodicScheduled && !_isAndroid) {
          final tz.TZDateTime nowTz = tz.TZDateTime.now(tz.local);
          const AndroidNotificationDetails periodicDetails =
              AndroidNotificationDetails(
            'azkari_periodic_quiet_v2',
            'الأذكار الدورية (هادئة)',
            channelDescription: 'تذكير هادئ بالأذكار بدون إيقاظ الهاتف أثناء النوم',
            importance: Importance.low,
            priority: Priority.low,
            playSound: false,
            enableVibration: false,
            autoCancel: true,
          );
          for (int i = 0; i < 4; i++) {
            final dhikrText = periodicPool.isNotEmpty
                ? periodicPool[i % periodicPool.length]
                : 'سبحان الله وبحمده، سبحان الله العظيم';
            final triggerTime =
                nowTz.add(Duration(minutes: intervalMins * (i + 1)));
            await _zonedScheduleSafe(
              id: _periodicBaseId + i,
              title: 'ذكر الله',
              body: dhikrText,
              scheduledDate: triggerTime,
              androidDetails: periodicDetails,
              payload: 'dismiss_route:/my_adhkar',
              allowWhileIdle: false,
            );
          }
        }
      }

      if (cfg.morningNotifications) {
        const String morningText =
            'حان وقت أذكار الصباح — اضغط لقراءة أذكار الصباح أو الاستماع لها';
        final tz.TZDateTime morningTime =
            _nextInstanceOfTime(cfg.morningHour, cfg.morningMinute);
        bool circleScheduled = false;
        if (_isAndroid) {
          try {
            circleScheduled = await _overlayChannel.invokeMethod<bool>(
                  'scheduleCircularOverlay',
                  <String, dynamic>{
                    'id': 8151,
                    'hour': cfg.morningHour,
                    'minute': cfg.morningMinute,
                    'title': 'أذكار الصباح',
                    'body': morningText,
                    'overlayType': 'circle',
                    'sectionKey': 'morning',
                    'audioAsset': morningAudio,
                    'durationSeconds': 0,
                    'persistent': true,
                    'placement': placement,
                    'sideAlignment': sideAlignment,
                    'shapeIndex': shapeIndex,
                    'iconShapeName': iconShapeName,
                    'fontFamily': resolvedAlertFont,
                    'templateColor': templateColorInt,
                    'borderColor': accentBorderInt,
                    'textColor': textColorInt,
                    'iconColor': iconColorInt,
                    'scale': balancedScale,
                    'decoration': decoration,
                    'progressiveHighlight': progressiveHighlight,
                    'colorName': colorName,
                  },
                ) ==
                true;
          } catch (_) {}
        }
        const AndroidNotificationDetails morningDetails =
            AndroidNotificationDetails(
          _periodChannelId,
          'اذكار الصباح والمساء',
          channelDescription: 'تنبيهات اذكار الصباح والمساء في وقتها',
          importance: Importance.max,
          priority: Priority.max,
          visibility: NotificationVisibility.public,
          ongoing: true,
          autoCancel: false,
          actions: <AndroidNotificationAction>[
            AndroidNotificationAction(
              _actionDismissCircle,
              'إلغاء',
              showsUserInterface: false,
              cancelNotification: true,
            ),
          ],
        );
        if (!circleScheduled) {
          await _zonedScheduleSafe(
            id: _morningId,
            title: 'أذكار الصباح',
            body: morningText,
            scheduledDate: morningTime,
            androidDetails: morningDetails,
            matchDateTimeComponents: DateTimeComponents.time,
            payload: 'dismiss_route:/morning',
          );
        }
      }

      if (cfg.eveningNotifications) {
        const String eveningText =
            'حان وقت أذكار المساء — اضغط لقراءة أذكار المساء أو الاستماع لها';
        final tz.TZDateTime eveningTime =
            _nextInstanceOfTime(cfg.eveningHour, cfg.eveningMinute);
        bool circleScheduled = false;
        if (_isAndroid) {
          try {
            circleScheduled = await _overlayChannel.invokeMethod<bool>(
                  'scheduleCircularOverlay',
                  <String, dynamic>{
                    'id': 8152,
                    'hour': cfg.eveningHour,
                    'minute': cfg.eveningMinute,
                    'title': 'أذكار المساء',
                    'body': eveningText,
                    'overlayType': 'circle',
                    'sectionKey': 'evening',
                    'audioAsset': eveningAudio,
                    'durationSeconds': 0,
                    'persistent': true,
                    'placement': placement,
                    'sideAlignment': sideAlignment,
                    'shapeIndex': shapeIndex,
                    'iconShapeName': iconShapeName,
                    'fontFamily': resolvedAlertFont,
                    'templateColor': templateColorInt,
                    'borderColor': accentBorderInt,
                    'textColor': textColorInt,
                    'iconColor': iconColorInt,
                    'scale': balancedScale,
                    'decoration': decoration,
                    'progressiveHighlight': progressiveHighlight,
                    'colorName': colorName,
                  },
                ) ==
                true;
          } catch (_) {}
        }
        const AndroidNotificationDetails eveningDetails =
            AndroidNotificationDetails(
          _periodChannelId,
          'اذكار الصباح والمساء',
          channelDescription: 'تنبيهات اذكار الصباح والمساء في وقتها',
          importance: Importance.max,
          priority: Priority.max,
          visibility: NotificationVisibility.public,
          ongoing: true,
          autoCancel: false,
          actions: <AndroidNotificationAction>[
            AndroidNotificationAction(
              _actionDismissCircle,
              'إلغاء',
              showsUserInterface: false,
              cancelNotification: true,
            ),
          ],
        );
        if (!circleScheduled) {
          await _zonedScheduleSafe(
            id: _eveningId,
            title: 'أذكار المساء',
            body: eveningText,
            scheduledDate: eveningTime,
            androidDetails: eveningDetails,
            matchDateTimeComponents: DateTimeComponents.time,
            payload: 'dismiss_route:/evening',
          );
        }
      }

      if (fridayKahfEnabled) {
        final tz.TZDateTime fridayTime = _nextInstanceOfWeekdayTime(
          DateTime.friday,
          fridayKahfHour,
          fridayKahfMinute,
        );
        bool fridayCircleScheduled = false;
        if (_isAndroid) {
          try {
            fridayCircleScheduled = await _overlayChannel.invokeMethod<bool>(
                  'scheduleCircularOverlay',
                  <String, dynamic>{
                    'id': _fridayId,
                    'hour': fridayKahfHour,
                    'minute': fridayKahfMinute,
                    'dayOfWeek': 6,
                    'weeklyOnly': true,
                    'title': 'يوم الجمعة',
                    'body': 'أكثروا من الصلاة على النبي ﷺ، واقرأ سورة الكهف',
                    'overlayType': 'circle',
                    'sectionKey': 'friday',
                    'audioAsset': fridayAudio,
                    'durationSeconds': 0,
                    'persistent': true,
                    'placement': placement,
                    'sideAlignment': sideAlignment,
                    'shapeIndex': shapeIndex,
                    'iconShapeName': iconShapeName,
                    'fontFamily': resolvedAlertFont,
                    'templateColor': templateColorInt,
                    'borderColor': accentBorderInt,
                    'textColor': textColorInt,
                    'iconColor': iconColorInt,
                    'scale': balancedScale,
                    'decoration': decoration,
                    'progressiveHighlight': progressiveHighlight,
                    'colorName': colorName,
                  },
                ) ==
                true;
          } catch (_) {}
        }
        if (!fridayCircleScheduled) {
          const AndroidNotificationDetails fridayDetails =
              AndroidNotificationDetails(
            _periodChannelId,
            'الجمعة وسورة الكهف',
            channelDescription: 'تذكير أسبوعي بسورة الكهف',
            importance: Importance.high,
            priority: Priority.high,
            visibility: NotificationVisibility.public,
            ongoing: true,
            autoCancel: false,
            actions: <AndroidNotificationAction>[
              AndroidNotificationAction(
                _actionDismissCircle,
                'إلغاء',
                showsUserInterface: false,
                cancelNotification: true,
              ),
            ],
          );
          await _zonedScheduleSafe(
            id: _fridayId,
            title: 'يوم الجمعة',
            body: 'أكثروا من الصلاة على النبي ﷺ، واقرأ سورة الكهف',
            scheduledDate: fridayTime,
            androidDetails: fridayDetails,
            matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
            payload: 'dismiss_route:/friday',
          );
        }
      }

      if (fridaySalawatEnabled) {
        const AndroidNotificationDetails salawatDetails =
            AndroidNotificationDetails(
          _fridaySalawatChannelId,
          'ساعة الجمعة والصلاة على النبي',
          channelDescription:
              'تذكير لطيف يوم الجمعة بالإكثار من الصلاة على النبي ﷺ قبل المغرب',
          importance: Importance.high,
          priority: Priority.high,
          visibility: NotificationVisibility.public,
          ongoing: false,
          autoCancel: true,
        );
        final tz.TZDateTime salawatStartTime = _nextInstanceOfWeekdayTime(
          DateTime.friday,
          fridaySalawatHour,
          fridaySalawatMinute,
        );
        await _zonedScheduleSafe(
          id: _fridaySalawatId,
          title: 'ساعة الجمعة • الصلاة على النبي ﷺ',
          body: 'اللهم صلّ وسلّم وبارك على نبينا محمد ﷺ — اغتنم الدعاء حتى المغرب.',
          scheduledDate: salawatStartTime,
          androidDetails: salawatDetails,
          matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
          payload: 'route:/friday',
        );

        try {
          final dynamic prayersMap = await AzkariHubService.loadPrayerTimes();
          final dynamic maghribVal =
              prayersMap is Map ? prayersMap['المغرب'] : null;
          if (maghribVal is TimeOfDay) {
            final int maghribTotal = maghribVal.hour * 60 + maghribVal.minute;
            final int closingTotal = maghribTotal - 25;
            final int startTotal = fridaySalawatHour * 60 + fridaySalawatMinute;
            if (closingTotal > startTotal + 10 &&
                closingTotal >= 0 &&
                closingTotal < 24 * 60) {
              final tz.TZDateTime closingTime = _nextInstanceOfWeekdayTime(
                DateTime.friday,
                closingTotal ~/ 60,
                closingTotal % 60,
              );
              await _zonedScheduleSafe(
                id: _fridaySalawatClosingId,
                title: 'آخر ساعة الجمعة قبل المغرب',
                body: 'دقائق قليلة قبل أذان المغرب — أكثر من الصلاة على النبي ﷺ والدعاء.',
                scheduledDate: closingTime,
                androidDetails: salawatDetails,
                matchDateTimeComponents: DateTimeComponents.dayOfWeekAndTime,
                payload: 'route:/friday',
              );
            }
          }
        } catch (_) {}
      }

      if (qiyamEnabled) {
        // 1) إشعار صامت في القائمة المنسدلة (لا يوقظ النائم)
        const AndroidNotificationDetails qiyamDetails =
            AndroidNotificationDetails(
          _qiyamQuietChannelId,
          'تذكير قيام الليل الهادئ',
          channelDescription:
              'تذكير صامت بدون صوت أو اهتزاز لقيام الليل حتى لا يزعج النوم',
          importance: Importance.low,
          priority: Priority.low,
          playSound: false,
          enableVibration: false,
          enableLights: false,
          visibility: NotificationVisibility.public,
          ongoing: false,
          autoCancel: true,
        );
        final tz.TZDateTime qiyamTime =
            _nextInstanceOfTime(qiyamHour, qiyamMinute);
        await _zonedScheduleSafe(
          id: _qiyamId,
          title: 'قيام الليل • ولو ركعتين',
          body: 'أفضل الصلاة بعد الفريضة صلاة الليل — ركعتان والوتر.',
          scheduledDate: qiyamTime,
          androidDetails: qiyamDetails,
          matchDateTimeComponents: DateTimeComponents.time,
          payload: 'route:/notif',
          allowWhileIdle: false,
        );

        // 2) إشعار خارجي عائم صامت بنفس شكل بطاقتك (يظهر فقط إذا كان الهاتف مفتوحاً بيدك!)
        if (_isAndroid) {
          try {
            await _overlayChannel.invokeMethod<bool>(
              'scheduleCircularOverlay',
              <String, dynamic>{
                'id': _qiyamId,
                'hour': qiyamHour,
                'minute': qiyamMinute,
                'dayOfWeek': 0,
                'weeklyOnly': false,
                'title': 'قيام الليل',
                'body': 'قيام الليل ولو ركعتين والوتر',
                'overlayType': 'compact',
                'sectionKey': 'qiyam',
                'durationSeconds': 18,
                'persistent': false,
                'placement': placement,
                'sideAlignment': sideAlignment,
                'shapeIndex': shapeIndex,
                'iconShapeName': iconShapeName,
                'fontFamily': resolvedAlertFont,
                'templateColor': templateColorInt,
                'borderColor': accentBorderInt,
                'textColor': textColorInt,
                'iconColor': iconColorInt,
                'scale': balancedScale,
                'decoration': decoration,
                'progressiveHighlight': progressiveHighlight,
                'colorName': colorName,
              },
            );
          } catch (_) {}
        }
      }

      if (cfg.wirdNotifications) {
        final configuredText = savedSelection;
        final target = customTarget;
        final existingState = await ensureWirdCountdownInitialized();
        final selectedText =
            configuredText.isNotEmpty ? configuredText : existingState.text;
        WirdItem? selectedItem;
        for (final item in nativeWirdItems) {
          if (item.text == selectedText) {
            selectedItem = item;
            break;
          }
        }
        final remaining = _safeInt(
          tabOptions['wirdRemainingCount'],
          existingState.remainingCount,
          0,
          target,
        );
        final wirdState = existingState.copyWith(
          itemId: selectedItem?.id ?? existingState.itemId,
          text: selectedText,
          targetCount: target,
          remainingCount:
              selectedText == existingState.text ? remaining : target,
          updatedAt: DateTime.now(),
        );
        if (wirdState.text != existingState.text ||
            wirdState.targetCount != existingState.targetCount ||
            wirdState.remainingCount != existingState.remainingCount) {
          await _persistAndPublishWirdState(
            wirdState,
            showCountdownNotif: false,
          );
        }
        final tz.TZDateTime wirdTime =
            _nextInstanceOfTime(cfg.wirdHour, cfg.wirdMinute);
        final body =
            '${wirdState.text}\nالمتبقي: ${wirdState.remainingCount} من ${wirdState.targetCount}';
        bool floatingScheduled = false;
        if (_isAndroid) {
          try {
            floatingScheduled = await _overlayChannel.invokeMethod<bool>(
                  'scheduleDailyWirdOverlay',
                  <String, dynamic>{
                    'hour': cfg.wirdHour,
                    'minute': cfg.wirdMinute,
                    'body': body,
                    'shapeIndex': shapeIndex,
                    'placement': placement,
                    'sideAlignment': sideAlignment,
                    'colorName': colorName,
                    'iconShapeName': iconShapeName,
                    'fontFamily': resolvedAlertFont,
                    'primaryColor': accentBorderInt,
                    'templateColor': templateColorInt,
                    'borderColor': accentBorderInt,
                    'textColor': textColorInt,
                    'iconColor': iconColorInt,
                    'decoration': decoration,
                    'borderLineStyle': borderLineStyle,
                    'progressiveHighlight': progressiveHighlight,
                    'highlightColor': highlightColorInt,
                    'highlightSpeedMs': highlightSpeedMs,
                    'scale': balancedScale,
                    'durationSeconds': durationSecs,
                    'snoozeMinutes': snoozeMins,
                  },
                ) ==
                true;
          } catch (_) {}
        }

        if (!floatingScheduled) {
          const AndroidNotificationDetails wirdDetails =
              AndroidNotificationDetails(
            _wirdChannelId,
            'الورد اليومي',
            channelDescription: 'اشعارات الورد اليومي',
            importance: Importance.high,
            priority: Priority.high,
            ongoing: true,
            autoCancel: false,
            actions: <AndroidNotificationAction>[
              AndroidNotificationAction(
                _actionDismissCircle,
                'إلغاء',
                showsUserInterface: false,
                cancelNotification: true,
              ),
            ],
          );
          await _zonedScheduleSafe(
            id: _wirdScheduledId,
            title: 'ورد اليوم',
            body: body,
            scheduledDate: wirdTime,
            androidDetails: wirdDetails,
            matchDateTimeComponents: DateTimeComponents.time,
            payload: 'route:/wird',
          );
        }
      }

      if (quranWirdEnabled) {
        await scheduleQuranWirdReminder(
          enabled: true,
          hour: qwHour,
          minute: qwMinute,
          goal: qwGoal,
          page: qwPage,
        );
      }

      await sharedPrefs.setString(schedSigKey, schedSig);
    } finally {
      _isRescheduling = false;
    }
  }

  static Future<void> scheduleFastingReminder({
    required int id,
    required int hour,
    required int minute,
    required String title,
    required String body,
  }) async {
    if (!_initialized) {
      try {
        await init();
      } catch (_) {}
    }
    try {
      await _plugin.cancel(id);
    } catch (_) {}
    final tz.TZDateTime triggerTime = _nextInstanceOfTime(hour, minute);
    const AndroidNotificationDetails details = AndroidNotificationDetails(
      _periodChannelId,
      'رفيق الصيام والسحور',
      channelDescription: 'تذكير لطيف بالسحور والقيام والوتر للصائم',
      importance: Importance.high,
      priority: Priority.high,
      autoCancel: true,
    );
    await _zonedScheduleSafe(
      id: id,
      title: title,
      body: body,
      scheduledDate: triggerTime,
      androidDetails: details,
      matchDateTimeComponents: DateTimeComponents.time,
      payload: 'route:/fasting',
    );
  }

  static Future<void> cancelFastingReminder(int id) async {
    try {
      await _plugin.cancel(id);
    } catch (_) {}
  }

  static AndroidNotificationDetails _buildQuranWirdAndroidDetails({
    required String goal,
    required int page,
    int colorValue = 0xFF2B6E57,
    bool isSnoozed = false,
  }) {
    final String summaryLine = isSnoozed
        ? 'تذكير مؤجّل — توقفت عند صفحة $page'
        : 'هدفك اليومي: $goal — صفحة $page';
    final String bigBody =
        'قال الله تعالى: ﴿إِنَّ هَٰذَا الْقُرْآنَ يَهْدِي لِلَّتِي هِيَ أَقْوَمُ﴾\n'
        '$summaryLine\n'
        'اضغط «قراءة الورد الآن» للفتح مباشرة على مكان توقفك، أو «لاحقاً (ساعة)» للتأجيل.';
    return AndroidNotificationDetails(
      _quranWirdChannelId,
      'ورد القرآن اليومي',
      channelDescription: 'تذكير بارز لمتابعة ورد القرآن الكريم مع زر تأجيل ساعة',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
      color: Color(colorValue),
      playSound: true,
      enableVibration: true,
      enableLights: true,
      ongoing: true,
      autoCancel: false,
      styleInformation: BigTextStyleInformation(
        bigBody,
        contentTitle: isSnoozed
            ? '📖 تذكير مؤجّل بورد القرآن الكريم'
            : '📖 موعد ورد القرآن الكريم',
        summaryText: 'صفحة $page • $goal',
      ),
      actions: const <AndroidNotificationAction>[
        AndroidNotificationAction(
          _actionQuranWirdOpen,
          'قراءة الورد الآن',
          showsUserInterface: true,
          cancelNotification: true,
        ),
        AndroidNotificationAction(
          _actionQuranWirdSnooze1h,
          'لاحقاً (ساعة)',
          showsUserInterface: false,
          cancelNotification: true,
        ),
        AndroidNotificationAction(
          _actionDismissCircle,
          'إلغاء',
          showsUserInterface: false,
          cancelNotification: true,
        ),
      ],
    );
  }

  static Future<void> snoozeQuranWirdOneHour() async {
    try {
      tz.initializeTimeZones();
      final prefs = await SharedPreferences.getInstance();
      final goal =
          prefs.getString('quran_wird_reminder_goal_v1') ?? 'صفحة يومياً';
      final page = prefs.getInt('quran_bookmark_page_v1') ??
          prefs.getInt('quran_last_page_v1') ??
          1;
      try {
        await _plugin.cancel(_quranWirdNotifId);
        await _plugin.cancel(_quranWirdSnoozeNotifId);
      } catch (_) {}

      if (!_initialized) {
        try {
          const AndroidInitializationSettings androidSettings =
              AndroidInitializationSettings('@mipmap/ic_launcher');
          await _plugin.initialize(
            const InitializationSettings(android: androidSettings),
          );
        } catch (_) {}
      }

      final tz.TZDateTime triggerTime =
          tz.TZDateTime.now(tz.local).add(const Duration(hours: 1));
      final details = _buildQuranWirdAndroidDetails(
        goal: goal,
        page: page,
        isSnoozed: true,
      );
      await _zonedScheduleSafe(
        id: _quranWirdSnoozeNotifId,
        title: '📖 تذكير مؤجّل بورد القرآن الكريم',
        body: 'حان وقت وردك اليومي ($goal) — توقفت عند صفحة $page',
        scheduledDate: triggerTime,
        androidDetails: details,
        payload: 'route:/quran:$page',
        allowWhileIdle: true,
      );
    } catch (_) {}
  }

  static Future<void> scheduleQuranWirdReminder({
    required bool enabled,
    required int hour,
    required int minute,
    required String goal,
    required int page,
    int colorValue = 0xFF2B6E57,
  }) async {
    if (!_initialized) {
      try {
        await init();
      } catch (_) {}
    }
    try {
      await _plugin.cancel(_quranWirdNotifId);
      await _plugin.cancel(_quranWirdSnoozeNotifId);
    } catch (_) {}
    if (_isAndroid) {
      try {
        await _overlayChannel.invokeMethod<void>('cancelQuranWirdOverlay');
      } catch (_) {}
    }
    if (!enabled) return;

    if (_isAndroid) {
      try {
        final prefs = await SharedPreferences.getInstance();
        final cfg = await getSettingsConfig();
        final tabOptions = await _loadNotificationTabOptions();
        final String colorName =
            (tabOptions['colorName'] ?? cfg.colorName).toString();
        final int accentBorderInt = _resolveAccentInt(colorName);
        final int templateColorInt =
            (tabOptions['templateColorValue'] as int?) ??
                cfg.customSurfaceStartColor;
        final int textColorInt =
            (tabOptions['textColorValue'] as int?) ?? cfg.customTextColor;
        final int iconColorInt =
            (tabOptions['iconColorValue'] as int?) ?? accentBorderInt;
        final String sideAlignment =
            (tabOptions['sideAlignment'] ?? 'وسط').toString();
        final String resolvedAlertFont =
            (tabOptions['alertFontFamily'] ?? cfg.alertFontFamily).toString();
        final String placement =
            (tabOptions['placement'] ?? 'أعلى الشاشة').toString();
        final int shapeIndex = _safeInt(tabOptions['shapeIndex'], 0, 0, 4);
        final String iconShapeName =
            (tabOptions['iconShapeName'] ?? cfg.iconShapeName).toString();
        final bool decoration = tabOptions['notifDecoration'] != false;
        final bool progressiveHighlight =
            (tabOptions['progressiveHighlightEnabled'] as bool?) ??
                cfg.progressiveHighlightEnabled;
        final int highlightColorInt =
            (tabOptions['highlightColorValue'] as int?) ??
                (prefs.getInt('highlightColorValue') ?? 0);
        final int highlightSpeedMs = _safeInt(
          tabOptions['highlightSpeedMs'] ?? prefs.getInt('highlightSpeedMs'),
          220,
          100,
          450,
        );
        final int borderLineStyle = _safeInt(
          tabOptions['borderLineStyle'] ?? prefs.getInt('borderLineStyle'),
          1,
          0,
          2,
        );
        final double balancedScale = computeBalancedAlertScale(
          _safeDouble(tabOptions['notifSizeScale'], 0.78, 0.1, 1.0),
        );
        final int durationSecs =
            _safeInt(tabOptions['wirdDisplaySeconds'], 35, 25, 300);

        final ok = await _overlayChannel.invokeMethod<bool>(
          'scheduleQuranWirdOverlay',
          <String, dynamic>{
            'hour': hour,
            'minute': minute,
            'goal': goal,
            'quranPage': page,
            'shapeIndex': shapeIndex,
            'placement': placement,
            'sideAlignment': sideAlignment,
            'colorName': colorName,
            'iconShapeName': iconShapeName,
            'fontFamily': resolvedAlertFont,
            'primaryColor': accentBorderInt,
            'templateColor': templateColorInt,
            'borderColor': accentBorderInt,
            'textColor': textColorInt,
            'iconColor': iconColorInt,
            'decoration': decoration,
            'borderLineStyle': borderLineStyle,
            'progressiveHighlight': progressiveHighlight,
            'highlightColor': highlightColorInt,
            'highlightSpeedMs': highlightSpeedMs,
            'scale': balancedScale,
            'durationSeconds': durationSecs,
            'snoozeMinutes': 60,
          },
        );
        if (ok == true) return;
      } catch (_) {}
    }

    try {
      if (_isAndroid) {
        final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>();
        await androidPlugin?.requestNotificationsPermission();
        await androidPlugin?.createNotificationChannel(
          const AndroidNotificationChannel(
            _quranWirdChannelId,
            'ورد القرآن اليومي',
            description: 'تذكير بارز لمتابعة ورد القرآن الكريم مع زر تأجيل ساعة',
            importance: Importance.max,
            playSound: true,
            enableVibration: true,
            enableLights: true,
          ),
        );
      }
    } catch (_) {}

    final tz.TZDateTime triggerTime = _nextInstanceOfTime(hour, minute);
    final AndroidNotificationDetails details = _buildQuranWirdAndroidDetails(
      goal: goal,
      page: page,
      colorValue: colorValue,
    );
    await _zonedScheduleSafe(
      id: _quranWirdNotifId,
      title: '📖 موعد ورد القرآن الكريم',
      body: 'حان وقت وردك اليومي ($goal) — توقفت عند صفحة $page',
      scheduledDate: triggerTime,
      androidDetails: details,
      matchDateTimeComponents: DateTimeComponents.time,
      payload: 'route:/quran:$page',
      allowWhileIdle: true,
    );
  }
}

/// أداة عرض تأثيرات النقر التسعة (العملات الذهبية، النجوم، الأهلة، المسبحة، غبار الذهب، الأزهار، الهالات، +1، تلقائي)
/// مع مضاعفة بصرية ×10 للصلاة على النبي ﷺ — مشتركة بين تبويب الإشعارات والشاشة الرئيسية.
class DhikrEffectBurstWidget extends StatefulWidget {
  final String styleKey;
  final bool isSalawat;
  final double width;
  final double height;
  final VoidCallback? onCompleted;

  const DhikrEffectBurstWidget({
    super.key,
    required this.styleKey,
    required this.isSalawat,
    this.width = 240,
    this.height = 200,
    this.onCompleted,
  });

  @override
  State<DhikrEffectBurstWidget> createState() => _DhikrEffectBurstWidgetState();
}

class _DhikrEffectBurstWidgetState extends State<DhikrEffectBurstWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.isSalawat ? 1150 : 1020),
    )..addStatusListener((st) {
        if (st == AnimationStatus.completed) {
          widget.onCompleted?.call();
        }
      });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) => CustomPaint(
            painter: _DhikrEffectBurstPainterShared(
              progress: Curves.easeOut.transform(_ctrl.value),
              styleKey: widget.styleKey,
              isSalawat: widget.isSalawat,
            ),
          ),
        ),
      ),
    );
  }
}

class _DhikrEffectBurstPainterShared extends CustomPainter {
  final double progress;
  final String styleKey;
  final bool isSalawat;

  static const List<double> _fanAngles = <double>[
    -1.57, -1.28, -1.86, -0.98, -2.16,
    -0.68, -2.46, -1.42, -1.72, -1.12,
  ];
  static const List<double> _fanSpeeds = <double>[
    1.00, 0.90, 0.92, 0.84, 0.86,
    0.76, 0.78, 0.68, 0.72, 0.80,
  ];

  const _DhikrEffectBurstPainterShared({
    required this.progress,
    required this.styleKey,
    required this.isSalawat,
  });

  void _drawStar(Canvas canvas, Offset c, double outerR, int points, Color col, double op) {
    if (op <= 0.02 || outerR <= 0.5) return;
    final double innerR = outerR * (points >= 8 ? 0.42 : 0.30);
    final Path path = Path();
    final int total = points * 2;
    for (int i = 0; i < total; i++) {
      final double r = i.isEven ? outerR : innerR;
      final double ang = i * (math.pi / points) - (math.pi / 2.0);
      final Offset p = Offset(c.dx + math.cos(ang) * r, c.dy + math.sin(ang) * r);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = col.withOpacity(op.clamp(0.0, 1.0)));
  }

  void _drawCoin(Canvas canvas, Offset c, double r, double spin, double op) {
    final double a = op.clamp(0.0, 1.0);
    if (a <= 0.02 || r <= 1.0) return;
    final double scaleX = math.cos(spin).abs().clamp(0.18, 1.0);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.drawCircle(
      Offset.zero,
      r * 1.75,
      Paint()
        ..shader = RadialGradient(
          colors: [const Color(0xFFFDE047).withOpacity(0.36 * a), const Color(0xFFFDE047).withOpacity(0)],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: r * 1.75)),
    );
    canvas.scale(scaleX, 1.0);
    canvas.drawCircle(
      Offset.zero,
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFFFEF08A).withOpacity(a),
            const Color(0xFFF59E0B).withOpacity(a),
            const Color(0xFFB45309).withOpacity(a),
          ],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: r)),
    );
    final double innerR = r * 0.76;
    canvas.drawCircle(
      Offset.zero,
      innerR,
      Paint()
        ..shader = RadialGradient(
          colors: [const Color(0xFFFEF9C3).withOpacity(a), const Color(0xFFF59E0B).withOpacity(a)],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: innerR)),
    );
    _drawStar(canvas, Offset.zero, innerR * 0.50, 4, const Color(0xFFFEF08A), 0.9 * a);
    canvas.restore();
  }

  void _drawCrescent(Canvas canvas, Offset c, double r, double op) {
    final double a = op.clamp(0.0, 1.0);
    if (a <= 0.02 || r <= 1.0) return;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-0.38);
    final Path outer = Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r));
    final Path cut = Path()..addOval(Rect.fromCircle(center: Offset(r * 0.36, -r * 0.14), radius: r * 0.80));
    final Path moon = Path.combine(PathOperation.difference, outer, cut);
    canvas.drawPath(moon, Paint()..color = const Color(0xFFFEF08A).withOpacity(a));
    canvas.restore();
  }

  void _drawPearl(Canvas canvas, Offset c, double r, double op) {
    final double a = op.clamp(0.0, 1.0);
    if (a <= 0.02 || r <= 0.8) return;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.32, -0.32),
          colors: [
            Colors.white.withOpacity(a),
            const Color(0xFFE2E8F0).withOpacity(a),
            const Color(0xFF94A3B8).withOpacity(0.88 * a),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFFD4AF37).withOpacity(0.45 * a),
    );
  }

  void _drawPetal(Canvas canvas, Offset c, double r, double rot, Color col, double op) {
    final double a = op.clamp(0.0, 1.0);
    if (a <= 0.02 || r <= 1.0) return;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(rot);
    final Path p = Path()
      ..moveTo(0, -r)
      ..cubicTo(r * 0.72, -r * 0.4, r * 0.65, r * 0.7, 0, r)
      ..cubicTo(-r * 0.65, r * 0.7, -r * 0.72, -r * 0.4, 0, -r)
      ..close();
    canvas.drawPath(p, Paint()..color = col.withOpacity(a));
    canvas.restore();
  }

  void _drawHalo(Canvas canvas, Offset c, double r, Color col, double op) {
    final double a = op.clamp(0.0, 1.0);
    if (a <= 0.02 || r <= 1.0) return;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = col.withOpacity(a),
    );
  }

  void _drawPlusOne(Canvas canvas, Offset c, double size, double op) {
    final double a = op.clamp(0.0, 1.0);
    if (a <= 0.02) return;
    final Rect rect = Rect.fromCenter(center: c, width: size * 2.1, height: size * 1.35);
    final RRect rr = RRect.fromRectAndRadius(rect, Radius.circular(size * 0.7));
    canvas.drawRRect(rr, Paint()..color = const Color(0xFFFEF9C3).withOpacity(0.94 * a));
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = const Color(0xFFD4AF37).withOpacity(0.85 * a),
    );
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: '+1',
        style: TextStyle(fontSize: size * 0.82, fontWeight: FontWeight.bold, color: const Color(0xFF92400E).withOpacity(a)),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - tp.height / 2));
  }

  void _drawSingle(Canvas canvas, Offset c, double r, double spin, int idx, double op) {
    switch (styleKey) {
      case 'coins':
        _drawCoin(canvas, c, r, spin, op);
        break;
      case 'stars':
        _drawStar(canvas, c, r, idx.isEven ? 4 : 8, idx.isEven ? const Color(0xFFFEF08A) : Colors.white, op);
        break;
      case 'crescents':
        _drawCrescent(canvas, c, r * 0.95, op);
        break;
      case 'tasbih':
        _drawPearl(canvas, c, r * 0.72, op);
        break;
      case 'dust':
        _drawStar(canvas, c, r * 0.56, 4, idx.isEven ? const Color(0xFFFEF08A) : Colors.white, op);
        break;
      case 'petals':
        _drawPetal(canvas, c, r * 0.90, spin * 0.5 + idx * 0.6, idx.isEven ? const Color(0xFFFDF2F8) : const Color(0xFF6EE7B7), op);
        break;
      case 'halos':
        _drawHalo(canvas, c, r * 0.85, idx.isEven ? const Color(0xFFFDE68A) : const Color(0xFF5EEAD4), op);
        break;
      case 'plus_one':
        _drawPlusOne(canvas, c, r * 1.15, op);
        break;
      default:
        if (idx.isEven) {
          _drawCoin(canvas, c, r * 0.92, spin, op);
        } else {
          _drawStar(canvas, c, r * 0.82, 4, const Color(0xFFFEF08A), op);
        }
        break;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double cx = size.width / 2.0;
    final double baseY = size.height * 0.68;
    final double t = progress.clamp(0.0, 1.0);
    const double heroR = 16.5;

    if (isSalawat) {
      if (t < 0.18) {
        final double p = t / 0.18;
        final double ease = 1.0 - (1.0 - p) * (1.0 - p);
        _drawSingle(canvas, Offset(cx, baseY - 22.0 * ease), heroR * (0.55 + 0.58 * ease), p * 3.0, 0, 1.0);
      } else {
        final double bp = ((t - 0.18) / 0.82).clamp(0.0, 1.0);
        final double originY = baseY - 22.0;
        final double fade = bp < 0.58 ? 1.0 : (1.0 - (bp - 0.58) / 0.42);
        final double easeOut = 1.0 - (1.0 - bp) * (1.0 - bp);
        for (int i = 0; i < 10; i++) {
          final double ang = _fanAngles[i];
          final double spd = _fanSpeeds[i];
          final double dist = 80.0 * spd * easeOut;
          final Offset pos = Offset(
            cx + math.cos(ang) * dist * 1.06,
            originY + math.sin(ang) * dist * 0.90 + (36.0 * bp * bp),
          );
          _drawSingle(canvas, pos, (9.2 + (i % 3) * 1.1) * (1.0 - bp * 0.22), bp * 6.0 + i * 0.5, i, fade);
        }
        final double badgeA = bp < 0.22 ? bp / 0.22 : (1.0 - (bp - 0.22) / 0.78);
        final double badgeY = originY - (52.0 * easeOut) - 10.0;
        final RRect rr = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, badgeY), width: 44, height: 24),
          const Radius.circular(12),
        );
        canvas.drawRRect(rr, Paint()..color = const Color(0xFF0F172A).withOpacity(0.74 * badgeA));
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3
            ..color = const Color(0xFFD4AF37).withOpacity(0.92 * badgeA),
        );
        final TextPainter tp = TextPainter(
          text: TextSpan(
            text: '×10',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: const Color(0xFFFEF08A).withOpacity(badgeA)),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(cx - tp.width / 2, badgeY - tp.height / 2));
      }
      return;
    }

    final double riseEase = 1.0 - (1.0 - t) * (1.0 - t);
    if (styleKey == 'halos') {
      for (int i = 0; i < 3; i++) {
        final double local = ((t - i * 0.14) / 0.72).clamp(0.0, 1.0);
        if (local > 0) {
          _drawHalo(canvas, Offset(cx, baseY - 30.0 * local), 16.0 + 46.0 * local, i.isEven ? const Color(0xFFD4AF37) : const Color(0xFF5EEAD4), (1.0 - local) * 0.85);
        }
      }
    } else if (styleKey == 'dust') {
      final double fade = t < 0.45 ? 1.0 : (1.0 - (t - 0.45) / 0.55);
      for (int i = 0; i < 12; i++) {
        final double ang = i * (2.0 * math.pi / 12.0);
        final double dist = (12.0 + 54.0 * riseEase * (0.7 + (i % 3) * 0.15));
        _drawStar(canvas, Offset(cx + math.cos(ang) * dist, baseY - 28.0 * riseEase + math.sin(ang) * dist * 0.6), 4.2 + (i % 2) * 1.4, 4, i.isEven ? const Color(0xFFFEF08A) : Colors.white, fade * 0.88);
      }
    } else if (styleKey == 'tasbih') {
      final double fade = t < 0.55 ? 1.0 : (1.0 - (t - 0.55) / 0.45);
      final double orbit = t < 0.45 ? (t / 0.45) : (1.0 - (t - 0.45) * 0.35);
      for (int i = 0; i < 7; i++) {
        final double ang = i * (2.0 * math.pi / 7.0) + t * 1.1;
        final double dist = 34.0 * orbit;
        _drawPearl(canvas, Offset(cx + math.cos(ang) * dist, baseY - 26.0 * riseEase + math.sin(ang) * dist * 0.72), 5.8, fade);
      }
    } else if (styleKey == 'plus_one') {
      final double fade = t < 0.45 ? 1.0 : (1.0 - (t - 0.45) / 0.55);
      _drawPlusOne(canvas, Offset(cx, baseY - 50.0 * riseEase), 14.0, fade);
    } else {
      if (t < 0.48) {
        final double p = t / 0.48;
        final double ease = 1.0 - (1.0 - p) * (1.0 - p);
        _drawSingle(canvas, Offset(cx, baseY - 48.0 * ease), heroR * (0.58 + 0.46 * ease), p * 6.0, 0, 1.0);
      } else {
        final double bp = ((t - 0.48) / 0.52).clamp(0.0, 1.0);
        final double y0 = baseY - 48.0;
        final double fade = (1.0 - bp * bp).clamp(0.0, 1.0);
        for (int i = 0; i < 7; i++) {
          final double ang = i * (2.0 * math.pi / 7.0);
          final double dist = 10.0 + 50.0 * (1.0 - (1.0 - bp) * (1.0 - bp));
          _drawSingle(canvas, Offset(cx + math.cos(ang) * dist, y0 + math.sin(ang) * dist - 8.0 * bp), 7.6, bp * 4.5 + i, i + 1, fade);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DhikrEffectBurstPainterShared oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.styleKey != styleKey || oldDelegate.isSalawat != isSalawat;
}

