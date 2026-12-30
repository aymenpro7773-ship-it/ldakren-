part of '../quran_tab.dart';

// رسّامات الزخارف الإسلامية، فاصل الآيات، ترويسة السورة، والفاصل ثلاثي الأبعاد

class _AyahMarkerPainter extends CustomPainter {
  final Color color;
  final String numberText;
  final bool isMadinah;
  final bool darkMode;

  const _AyahMarkerPainter({
    required this.color,
    required this.numberText,
    this.isMadinah = false,
    this.darkMode = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.46;

    final pal = _mushafThemePalette(color, darkMode: darkMode);
    final outerStrokeColor =
        isMadinah ? pal.deep : (darkMode ? pal.gold : color.withOpacity(0.86));
    final fillTint = isMadinah
        ? pal.mid.withOpacity(darkMode ? 0.65 : 0.88)
        : (darkMode ? pal.mid.withOpacity(0.45) : color.withOpacity(0.12));
    final innerRingColor = isMadinah
        ? pal.gold
        : const Color(0xFFB59449).withOpacity(0.75);
    final centerPaper = darkMode
        ? const Color(0xFF141C22)
        : (isMadinah ? const Color(0xFFFFFDF6) : const Color(0xFFFAF6EE).withOpacity(0.85));

    final rosette = Path();
    const lobes = 8;
    for (int i = 0; i < lobes * 2; i++) {
      final radius = i.isEven ? r : r * 0.78;
      final angle = -math.pi / 2 + i * (math.pi / lobes);
      final x = center.dx + radius * math.cos(angle);
      final y = center.dy + radius * math.sin(angle);
      if (i == 0) {
        rosette.moveTo(x, y);
      } else {
        rosette.lineTo(x, y);
      }
    }
    rosette.close();

    canvas.drawPath(
      rosette,
      Paint()
        ..color = fillTint
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      rosette,
      Paint()
        ..color = outerStrokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = isMadinah ? 1.05 : 1.15,
    );

    canvas.drawCircle(
      center,
      r * 0.62,
      Paint()
        ..color = centerPaper
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      r * 0.62,
      Paint()
        ..color = innerRingColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = isMadinah ? 1.0 : 0.85,
    );

    if (isMadinah) {
      final dotPaint = Paint()..color = pal.goldLight;
      for (int i = 0; i < 8; i++) {
        final angle = -math.pi / 2 + i * (math.pi / 4);
        final dx = center.dx + (r * 0.84) * math.cos(angle);
        final dy = center.dy + (r * 0.84) * math.sin(angle);
        canvas.drawCircle(Offset(dx, dy), r * 0.085, dotPaint);
      }
    }

    final tp = TextPainter(
      text: TextSpan(
        text: numberText,
        style: TextStyle(
          fontSize: (size.height * 0.36).clamp(8.5, 15.0),
          fontWeight: FontWeight.bold,
          color: darkMode
              ? const Color(0xFFF8FAFC)
              : (isMadinah ? pal.deep : const Color(0xFF1F2220)),
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout();
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _AyahMarkerPainter old) =>
      old.color != color ||
      old.numberText != numberText ||
      old.isMadinah != isMadinah ||
      old.darkMode != darkMode;
}

/// إطار صفحة مصحف مزخرف وأنيق بنمط أزرق سماوي/ذهبي هادئ (يشبه مصحف الحرمين المنظّم)
class _MushafPageFramePainter extends CustomPainter {
  final Color outerColor;
  final Color innerColor;
  final Color dotColor;

  const _MushafPageFramePainter({
    required this.outerColor,
    required this.innerColor,
    required this.dotColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // إطار خارجي ناعم
    final outerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(1.5, 1.5, w - 3, h - 3),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      outerRect,
      Paint()
        ..color = outerColor.withOpacity(0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    // شريط نقاط زخرفي دقيق بين الإطارين
    final dotPaint = Paint()..color = dotColor.withOpacity(0.55);
    const double step = 10.0;
    for (double x = 14; x < w - 14; x += step) {
      canvas.drawCircle(Offset(x, 5.2), 1.0, dotPaint);
      canvas.drawCircle(Offset(x, h - 5.2), 1.0, dotPaint);
    }
    for (double y = 14; y < h - 14; y += step) {
      canvas.drawCircle(Offset(5.2, y), 1.0, dotPaint);
      canvas.drawCircle(Offset(w - 5.2, y), 1.0, dotPaint);
    }

    // إطار داخلي رفيع
    final innerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(8.5, 8.5, w - 17, h - 17),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      innerRect,
      Paint()
        ..color = innerColor.withOpacity(0.65)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );

    // زخارف الزوايا الأربع
    final cornerStroke = Paint()
      ..color = outerColor.withOpacity(0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    final cornerFill = Paint()..color = dotColor.withOpacity(0.28);
    for (final pt in <Offset>[
      const Offset(8.5, 8.5),
      Offset(w - 8.5, 8.5),
      Offset(8.5, h - 8.5),
      Offset(w - 8.5, h - 8.5),
    ]) {
      canvas.drawCircle(pt, 4.2, cornerFill);
      canvas.drawCircle(pt, 4.2, cornerStroke);
      canvas.drawCircle(pt, 1.5, Paint()..color = outerColor);
    }
  }

  @override
  bool shouldRepaint(covariant _MushafPageFramePainter old) =>
      old.outerColor != outerColor ||
      old.innerColor != innerColor ||
      old.dotColor != dotColor;
}

/// ميدالية رقم الآية الدائرية الهادئة لشاشة التسميع البيضاء و"اختبر حفظك"
class _BlankReciteAyahBadgePainter extends CustomPainter {
  final String numberText;
  final Color strokeColor;
  final Color fillColor;

  const _BlankReciteAyahBadgePainter({
    required this.numberText,
    this.strokeColor = const Color(0xFF475569),
    this.fillColor = const Color(0xFFFFFFFF),
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.44;

    canvas.drawCircle(center, r, Paint()..color = fillColor);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = strokeColor.withOpacity(0.68)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
    canvas.drawCircle(
      center,
      r * 0.80,
      Paint()
        ..color = strokeColor.withOpacity(0.32)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75,
    );

    // تاج علوي دقيق يماثل مصحف التلاوة
    final dotPaint = Paint()..color = strokeColor.withOpacity(0.68);
    canvas.drawCircle(Offset(center.dx - 2.6, center.dy - r - 0.5), 1.0, dotPaint);
    canvas.drawCircle(Offset(center.dx + 2.6, center.dy - r - 0.5), 1.0, dotPaint);

    final tp = TextPainter(
      text: TextSpan(
        text: numberText,
        style: TextStyle(
          fontSize: (size.height * 0.34).clamp(9.0, 13.0),
          fontWeight: FontWeight.w700,
          color: const Color(0xFF1E293B),
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout();
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _BlankReciteAyahBadgePainter old) =>
      old.numberText != numberText ||
      old.strokeColor != strokeColor ||
      old.fillColor != fillColor;
}

class _SurahHeaderBannerPainter extends CustomPainter {
  final Color primary;
  final Color accent;
  final Color paperColor;

  const _SurahHeaderBannerPainter({
    required this.primary,
    required this.accent,
    this.paperColor = const Color(0xFFFAF6EE),
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final midY = h / 2;

    final bgRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(2, 3, w - 4, h - 6),
      const Radius.circular(8),
    );
    canvas.drawRRect(bgRect, Paint()..color = primary.withOpacity(0.10));
    canvas.drawRRect(
      bgRect,
      Paint()
        ..color = primary.withOpacity(0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(5, 6, w - 10, h - 12),
        const Radius.circular(6),
      ),
      Paint()
        ..color = accent.withOpacity(0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );

    for (final cx in <double>[28, w - 28]) {
      final path = Path()
        ..moveTo(cx, midY - 12)
        ..lineTo(cx + 12, midY)
        ..lineTo(cx, midY + 12)
        ..lineTo(cx - 12, midY)
        ..close();
      canvas.drawPath(path, Paint()..color = accent.withOpacity(0.85));
      canvas.drawPath(
        path,
        Paint()
          ..color = primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.05,
      );
      canvas.drawCircle(Offset(cx, midY), 4.0, Paint()..color = paperColor);
      canvas.drawCircle(Offset(cx, midY), 2.1, Paint()..color = primary);
    }

    final centerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(50, 5, w - 100, h - 10),
      const Radius.circular(6),
    );
    canvas.drawRRect(centerRect, Paint()..color = paperColor);
    canvas.drawRRect(
      centerRect,
      Paint()
        ..color = primary.withOpacity(0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );
  }

  @override
  bool shouldRepaint(covariant _SurahHeaderBannerPainter old) =>
      old.primary != primary ||
      old.accent != accent ||
      old.paperColor != paperColor;
}

class _AnimatedHangingBookmark3D extends StatefulWidget {
  final _BookmarkShape shape;
  final Color primary;
  final double restHeight;

  const _AnimatedHangingBookmark3D({
    super.key,
    required this.shape,
    required this.primary,
    required this.restHeight,
  });

  @override
  State<_AnimatedHangingBookmark3D> createState() =>
      _AnimatedHangingBookmark3DState();
}

class _AnimatedHangingBookmark3DState extends State<_AnimatedHangingBookmark3D>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    )..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          final t = _ctrl.value;
          final dropT = Curves.easeOutCubic.transform(t);
          final sway = math.sin(t * math.pi * 3.5) * (1.0 - t) * 0.085;
          final currentHeight = (46.0 + (widget.restHeight - 46.0) * dropT);
          return Transform.rotate(
            angle: sway,
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: 30,
              height: currentHeight,
              child: CustomPaint(
                painter: _HangingBookmark3DPainter(
                  shape: widget.shape,
                  primary: widget.primary,
                  longCord: true,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _HangingBookmark3DPainter extends CustomPainter {
  final _BookmarkShape shape;
  final Color primary;
  final bool longCord;

  const _HangingBookmark3DPainter({
    required this.shape,
    required this.primary,
    this.longCord = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final darkShade = Color.lerp(primary, Colors.black, 0.36)!;
    final lightShade = Color.lerp(primary, Colors.white, 0.42)!;
    final gold = const Color(0xFFC5A254);

    final cordBottom = longCord ? math.max(18.0, h - 40.0) : h * 0.40;
    canvas.drawLine(
      Offset(cx + 1.5, 4),
      Offset(cx + 1.5, cordBottom),
      Paint()
        ..color = Colors.black.withOpacity(0.24)
        ..strokeWidth = 2.7
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      Offset(cx, 2),
      Offset(cx, cordBottom),
      Paint()
        ..shader = LinearGradient(
          colors: <Color>[lightShade, primary, darkShade],
        ).createShader(Rect.fromLTWH(cx - 2, 0, 4, cordBottom))
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawCircle(
      Offset(cx, cordBottom),
      3.8,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[const Color(0xFFFFF3C4), gold, const Color(0xFF7D6224)],
        ).createShader(Rect.fromCircle(center: Offset(cx, cordBottom), radius: 3.8)),
    );

    final topY = cordBottom + 2;
    final charmH = h - topY - 4;
    final charmCenter = Offset(cx, topY + charmH * 0.48);
    final charmR = math.min(w * 0.42, charmH * 0.48);

    final bodyShader = LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: <Color>[lightShade, primary, darkShade],
      stops: const <double>[0.0, 0.5, 1.0],
    );

    void drawWithShadow(Path path) {
      canvas.drawShadow(path, Colors.black.withOpacity(0.58), 4.5, true);
      canvas.drawPath(
        path,
        Paint()..shader = bodyShader.createShader(path.getBounds()),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = gold.withOpacity(0.82)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.95,
      );
    }

    switch (shape) {
      case _BookmarkShape.ribbon:
        final rw = w * 0.62;
        final path = Path()
          ..moveTo(cx - rw / 2, topY)
          ..lineTo(cx + rw / 2, topY)
          ..lineTo(cx + rw / 2, h - 4)
          ..lineTo(cx, h - 13)
          ..lineTo(cx - rw / 2, h - 4)
          ..close();
        drawWithShadow(path);
        canvas.drawLine(
          Offset(cx - rw * 0.12, topY + 2),
          Offset(cx - rw * 0.12, h - 15),
          Paint()
            ..color = Colors.white.withOpacity(0.32)
            ..strokeWidth = 2.1,
        );
        break;
      case _BookmarkShape.tassel:
        final headRect = Rect.fromCenter(
          center: Offset(cx, topY + 6),
          width: charmR * 0.95,
          height: charmR * 0.72,
        );
        drawWithShadow(Path()..addOval(headRect));
        final tasselTop = topY + 11;
        final tasselBottom = h - 3;
        final tasselPath = Path()
          ..moveTo(cx - 5, tasselTop)
          ..lineTo(cx + 5, tasselTop)
          ..lineTo(cx + charmR * 0.92, tasselBottom)
          ..quadraticBezierTo(cx, tasselBottom + 3, cx - charmR * 0.92, tasselBottom)
          ..close();
        drawWithShadow(tasselPath);
        for (int i = -2; i <= 2; i++) {
          final bx = cx + i * (charmR * 0.30);
          canvas.drawLine(
            Offset(cx + i * 1.4, tasselTop + 1),
            Offset(bx, tasselBottom - 1),
            Paint()
              ..color = i.isEven
                  ? Colors.white.withOpacity(0.30)
                  : Colors.black.withOpacity(0.20)
              ..strokeWidth = 0.95,
          );
        }
        canvas.drawRect(
          Rect.fromCenter(center: Offset(cx, tasselTop + 1), width: 11, height: 3.0),
          Paint()..color = gold,
        );
        break;
      case _BookmarkShape.crescent:
        final outer = Path()
          ..addOval(Rect.fromCircle(center: charmCenter, radius: charmR));
        final inner = Path()
          ..addOval(
            Rect.fromCircle(
              center: Offset(charmCenter.dx - charmR * 0.34, charmCenter.dy - charmR * 0.14),
              radius: charmR * 0.80,
            ),
          );
        drawWithShadow(Path.combine(PathOperation.difference, outer, inner));
        canvas.drawCircle(
          Offset(charmCenter.dx + charmR * 0.12, charmCenter.dy - charmR * 0.1),
          2.2,
          Paint()..color = const Color(0xFFFFEBA8),
        );
        break;
      case _BookmarkShape.star:
        final path = Path();
        final outerR = charmR * 1.05;
        final innerR = charmR * 0.56;
        for (int i = 0; i < 16; i++) {
          final r = i.isEven ? outerR : innerR;
          final a = -math.pi / 2 + i * math.pi / 8;
          final x = charmCenter.dx + r * math.cos(a);
          final y = charmCenter.dy + r * math.sin(a);
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        path.close();
        drawWithShadow(path);
        canvas.drawCircle(
          charmCenter,
          charmR * 0.28,
          Paint()
            ..shader = RadialGradient(
              colors: <Color>[Colors.white.withOpacity(0.92), gold],
            ).createShader(Rect.fromCircle(center: charmCenter, radius: charmR * 0.28)),
        );
        break;
      case _BookmarkShape.lantern:
        final path = Path()
          ..moveTo(cx, topY)
          ..lineTo(cx + charmR * 0.92, charmCenter.dy)
          ..lineTo(cx, h - 4)
          ..lineTo(cx - charmR * 0.92, charmCenter.dy)
          ..close();
        drawWithShadow(path);
        final facet = Path()
          ..moveTo(cx, topY + 2)
          ..lineTo(cx + charmR * 0.5, charmCenter.dy)
          ..lineTo(cx, h - 6)
          ..lineTo(cx - charmR * 0.25, charmCenter.dy)
          ..close();
        canvas.drawPath(facet, Paint()..color = Colors.white.withOpacity(0.24));
        canvas.drawCircle(
          charmCenter,
          3.3,
          Paint()..color = const Color(0xFFFFF3C4),
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _HangingBookmark3DPainter old) =>
      old.shape != shape || old.primary != primary || old.longCord != longCord;
}

/// لوحة ألوان برواز المصحف المزخرف — تتلون تلقائياً مع سمة التطبيق مع الحفاظ على فخامة الذهب والعاج
class _MushafThemePalette {
  final Color deep;
  final Color mid;
  final Color soft;
  final Color accent;
  final Color accentSoft;
  final Color gold;
  final Color goldLight;
  final Color ivory;
  final Color paper;

  const _MushafThemePalette({
    required this.deep,
    required this.mid,
    required this.soft,
    required this.accent,
    required this.accentSoft,
    required this.gold,
    required this.goldLight,
    required this.ivory,
    required this.paper,
  });
}

_MushafThemePalette _mushafThemePalette(Color primary, {bool darkMode = false}) {
  final hsl = HSLColor.fromColor(primary);
  final double baseHue = hsl.hue;
  final double sat = hsl.saturation.clamp(0.32, 0.78);
  // لون نباتي مكمل هادئ يضيف تبايناً زخرفياً شبيهاً بمصحف التجويد ويتبع السمة تلقائياً
  final double compHue = (baseHue + 148.0) % 360.0;
  if (darkMode) {
    final midDark = HSLColor.fromAHSL(1.0, baseHue, (sat * 0.65).clamp(0.24, 0.52), 0.30).toColor();
    final accentDark = HSLColor.fromAHSL(1.0, compHue, (sat * 0.55).clamp(0.20, 0.44), 0.36).toColor();
    return _MushafThemePalette(
      deep: const Color(0xFFE7D39B),
      mid: midDark,
      soft: const Color(0xFF1B272E),
      accent: accentDark,
      accentSoft: const Color(0xFF1E2A32),
      gold: const Color(0xFFD4AF5A),
      goldLight: const Color(0xFF473A20),
      ivory: const Color(0xFF151E24),
      paper: const Color(0xFF0E1418),
    );
  }
  final mid = HSLColor.fromAHSL(1.0, baseHue, sat, hsl.lightness.clamp(0.30, 0.46)).toColor();
  final deep = HSLColor.fromAHSL(1.0, baseHue, (sat + 0.08).clamp(0.35, 0.85), 0.22).toColor();
  final soft = HSLColor.fromAHSL(1.0, baseHue, (sat * 0.55).clamp(0.18, 0.45), 0.88).toColor();
  final accent = HSLColor.fromAHSL(1.0, compHue, (sat * 0.82).clamp(0.30, 0.62), 0.54).toColor();
  final accentSoft = HSLColor.fromAHSL(1.0, compHue, (sat * 0.60).clamp(0.22, 0.48), 0.85).toColor();
  return _MushafThemePalette(
    deep: deep,
    mid: mid,
    soft: soft,
    accent: accent,
    accentSoft: accentSoft,
    gold: const Color(0xFFC99A34),
    goldLight: const Color(0xFFEDD697),
    ivory: const Color(0xFFFBF7EC),
    paper: const Color(0xFFFFFDF7),
  );
}

/// برواز مصحف مزخرف متعدد الطبقات — يتلون تلقائياً بلون السمة مع شريط هندسي نباتي وميداليات أركان إسلامية
class _MadinahClassicFramePainter extends CustomPainter {
  final Color primary;
  final bool isOpeningPage;
  final bool darkMode;

  const _MadinahClassicFramePainter({
    required this.primary,
    this.isOpeningPage = false,
    this.darkMode = false,
  });

  void _drawEightPointStar(
    Canvas canvas,
    Offset center,
    double outerR,
    double innerR,
    Paint fill,
    Paint? stroke,
    double rotation,
  ) {
    final path = Path();
    const int points = 8;
    for (int i = 0; i < points * 2; i++) {
      final double r = i.isEven ? outerR : innerR;
      final double a = rotation + i * (math.pi / points);
      final double x = center.dx + r * math.cos(a);
      final double y = center.dy + r * math.sin(a);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    path.close();
    canvas.drawPath(path, fill);
    if (stroke != null) canvas.drawPath(path, stroke);
  }

  void _drawChainMotif(
    Canvas canvas,
    Offset c,
    double size,
    bool horizontal,
    bool alt,
    _MushafThemePalette pal,
    Paint strokeDeep,
  ) {
    final double a = size * (horizontal ? 0.56 : 0.42);
    final double b = size * (horizontal ? 0.42 : 0.56);
    final diamond = Path()
      ..moveTo(c.dx, c.dy - b)
      ..quadraticBezierTo(c.dx + a * 0.55, c.dy - b * 0.55, c.dx + a, c.dy)
      ..quadraticBezierTo(c.dx + a * 0.55, c.dy + b * 0.55, c.dx, c.dy + b)
      ..quadraticBezierTo(c.dx - a * 0.55, c.dy + b * 0.55, c.dx - a, c.dy)
      ..quadraticBezierTo(c.dx - a * 0.55, c.dy - b * 0.55, c.dx, c.dy - b)
      ..close();
    canvas.drawPath(
      diamond,
      Paint()..color = alt ? pal.mid : pal.accent,
    );
    canvas.drawPath(diamond, strokeDeep);

    // زهرة داخلية ذهبية وعاجية
    final double r = math.min(a, b) * 0.52;
    canvas.drawCircle(c, r, Paint()..color = pal.ivory);
    canvas.drawCircle(
      c,
      r * 0.62,
      Paint()..color = alt ? pal.gold : pal.mid,
    );
    canvas.drawCircle(c, r * 0.28, Paint()..color = pal.ivory);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final pal = _mushafThemePalette(primary, darkMode: darkMode);

    final double band = isOpeningPage
        ? (w * 0.044).clamp(16.0, 22.0)
        : (w * 0.036).clamp(13.0, 18.0);
    final double outerInset = 1.5;
    final double innerInset = outerInset + band + 4.5;

    // 1. خلفية عاجية دافئة لسمك البرواز
    final bandOuterRect = Rect.fromLTWH(outerInset, outerInset, w - outerInset * 2, h - outerInset * 2);
    final bandInnerRect = Rect.fromLTWH(innerInset, innerInset, w - innerInset * 2, h - innerInset * 2);

    final frameBgPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(RRect.fromRectAndRadius(bandOuterRect, const Radius.circular(6)))
      ..addRRect(RRect.fromRectAndRadius(bandInnerRect, const Radius.circular(4)));
    canvas.drawPath(frameBgPath, Paint()..color = pal.ivory);

    // 2. شريط لوني ناعم تحت الزخرفة الهندسية
    final midTrackOuter = outerInset + 2.6;
    final midTrackInner = innerInset - 2.6;
    final trackPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Rect.fromLTWH(midTrackOuter, midTrackOuter, w - midTrackOuter * 2, h - midTrackOuter * 2))
      ..addRect(Rect.fromLTWH(midTrackInner, midTrackInner, w - midTrackInner * 2, h - midTrackInner * 2));
    canvas.drawPath(trackPath, Paint()..color = pal.goldLight.withOpacity(0.45));

    // 3. حدود خارجية مزدوجة (داكن + ذهبي)
    canvas.drawRRect(
      RRect.fromRectAndRadius(bandOuterRect, const Radius.circular(6)),
      Paint()
        ..color = pal.deep
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawRect(
      Rect.fromLTWH(midTrackOuter, midTrackOuter, w - midTrackOuter * 2, h - midTrackOuter * 2),
      Paint()
        ..color = pal.gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25,
    );

    // 4. شريط السلسلة الهندسية والنباتية المتواصلة على الجهات الأربع
    final double cxCenterTop = outerInset + band / 2 + 2.25;
    final double motifSize = (band * 0.78).clamp(9.5, 14.5);
    final double step = motifSize * 1.48;
    final strokeDeep = Paint()
      ..color = pal.deep.withOpacity(0.82)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.75;

    final double cornerClear = innerInset + 10.0;
    final double hSpan = math.max(0.0, (w - cornerClear * 2));
    final int hCount = math.max(1, (hSpan / step).floor());
    final double hActualStep = hCount > 1 ? hSpan / (hCount - 1) : 0;

    bool alt = false;
    for (int i = 0; i < hCount; i++) {
      final double x = cornerClear + (hCount > 1 ? i * hActualStep : hSpan / 2);
      _drawChainMotif(canvas, Offset(x, cxCenterTop), motifSize, true, alt, pal, strokeDeep);
      _drawChainMotif(canvas, Offset(x, h - cxCenterTop), motifSize, true, alt, pal, strokeDeep);
      alt = !alt;
    }

    final double vSpan = math.max(0.0, (h - cornerClear * 2));
    final int vCount = math.max(1, (vSpan / step).floor());
    final double vActualStep = vCount > 1 ? vSpan / (vCount - 1) : 0;

    alt = false;
    for (int i = 0; i < vCount; i++) {
      final double y = cornerClear + (vCount > 1 ? i * vActualStep : vSpan / 2);
      _drawChainMotif(canvas, Offset(cxCenterTop, y), motifSize, false, alt, pal, strokeDeep);
      _drawChainMotif(canvas, Offset(w - cxCenterTop, y), motifSize, false, alt, pal, strokeDeep);
      alt = !alt;
    }

    // 5. حدود داخلية مذهبة تفصل البرواز عن نص المصحف بدقة
    canvas.drawRect(
      Rect.fromLTWH(midTrackInner, midTrackInner, w - midTrackInner * 2, h - midTrackInner * 2),
      Paint()
        ..color = pal.gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.25,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(bandInnerRect, const Radius.circular(4)),
      Paint()
        ..color = pal.deep
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.15,
    );

    // 6. ميداليات الأركان الأربع المزخرفة بنجمة إسلامية ثمانية (خاتم)
    final double cr = band * 0.68;
    for (final pt in <Offset>[
      Offset(cxCenterTop, cxCenterTop),
      Offset(w - cxCenterTop, cxCenterTop),
      Offset(cxCenterTop, h - cxCenterTop),
      Offset(w - cxCenterTop, h - cxCenterTop),
    ]) {
      canvas.drawCircle(pt, cr * 1.12, Paint()..color = pal.ivory);
      canvas.drawCircle(
        pt,
        cr * 1.12,
        Paint()
          ..color = pal.deep
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.0,
      );
      _drawEightPointStar(
        canvas,
        pt,
        cr * 0.96,
        cr * 0.62,
        Paint()..color = pal.mid,
        Paint()
          ..color = pal.deep
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.75,
        0,
      );
      _drawEightPointStar(
        canvas,
        pt,
        cr * 0.58,
        cr * 0.34,
        Paint()..color = pal.accent,
        null,
        math.pi / 8,
      );
      canvas.drawCircle(pt, cr * 0.24, Paint()..color = pal.goldLight);
      canvas.drawCircle(pt, cr * 0.12, Paint()..color = pal.deep);
    }

    // 7. إطار داخلي خاص بصفحتي الفاتحة وأول البقرة
    if (isOpeningPage) {
      final double cardLeft = innerInset + 8;
      final double cardTop = innerInset + 42;
      final double cardW = w - (innerInset + 8) * 2;
      final double cardH = h - cardTop - innerInset - 40;
      if (cardW > 40 && cardH > 60) {
        final innerCardRect = RRect.fromRectAndRadius(
          Rect.fromLTWH(cardLeft, cardTop, cardW, cardH),
          const Radius.circular(20),
        );
        canvas.drawRRect(
          innerCardRect,
          Paint()
            ..color = pal.goldLight.withOpacity(0.16)
            ..style = PaintingStyle.fill,
        );
        canvas.drawRRect(
          innerCardRect,
          Paint()
            ..color = pal.mid
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cardLeft + 5, cardTop + 5, cardW - 10, cardH - 10),
            const Radius.circular(16),
          ),
          Paint()
            ..color = pal.gold
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.15,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MadinahClassicFramePainter old) =>
      old.isOpeningPage != isOpeningPage ||
      old.primary != primary ||
      old.darkMode != darkMode;
}

/// برواز عنوان السورة المزخرف المستوحى من مصحف التجويد (مع دوائر ترتيبها / آياتها يتلون بالسمة)
class _MadinahSurahBannerPainter extends CustomPainter {
  final Color primary;
  final bool darkMode;

  const _MadinahSurahBannerPainter({
    required this.primary,
    this.darkMode = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final midY = h / 2;
    final pal = _mushafThemePalette(primary, darkMode: darkMode);

    // 1. خلفية عاجية وإطار خارجي داكن
    final outer = RRect.fromRectAndRadius(
      Rect.fromLTWH(1.0, 1.0, w - 2.0, h - 2.0),
      const Radius.circular(5),
    );
    canvas.drawRRect(outer, Paint()..color = pal.ivory);

    // 2. جناحا الزخرفة النباتية باليمين واليسار بلون السمة واللون المكمّل
    final double wingW = math.min(w * 0.25, h * 3.1).clamp(44.0, 140.0);
    for (final isLeft in <bool>[true, false]) {
      canvas.save();
      if (!isLeft) {
        canvas.translate(w, 0);
        canvas.scale(-1, 1);
      }
      final wingRect = Rect.fromLTWH(2.5, 2.5, wingW, h - 5.0);
      canvas.drawRRect(
        RRect.fromRectAndRadius(wingRect, const Radius.circular(4)),
        Paint()..color = pal.accentSoft.withOpacity(0.85),
      );

      // شريط متموج رئيسي بلون السمة
      final wave = Path()
        ..moveTo(4, midY)
        ..quadraticBezierTo(wingW * 0.30, 3.5, wingW * 0.62, midY * 0.42)
        ..quadraticBezierTo(wingW * 0.85, midY * 0.10, wingW, midY * 0.55)
        ..lineTo(wingW, h - midY * 0.55)
        ..quadraticBezierTo(wingW * 0.85, h - midY * 0.10, wingW * 0.62, h - midY * 0.42)
        ..quadraticBezierTo(wingW * 0.30, h - 3.5, 4, midY)
        ..close();
      canvas.drawPath(wave, Paint()..color = pal.mid);
      canvas.drawPath(
        wave,
        Paint()
          ..color = pal.deep
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.85,
      );

      // بتلات ذهبية داخل الجناح
      final double dotR = (h * 0.08).clamp(1.6, 3.2);
      canvas.drawCircle(Offset(wingW * 0.24, midY), dotR, Paint()..color = pal.goldLight);
      canvas.drawCircle(Offset(wingW * 0.38, midY - h * 0.20), dotR * 0.85, Paint()..color = pal.gold);
      canvas.drawCircle(Offset(wingW * 0.38, midY + h * 0.20), dotR * 0.85, Paint()..color = pal.gold);
      canvas.drawCircle(Offset(wingW * 0.52, midY), dotR * 0.9, Paint()..color = pal.ivory);

      // الدائرة الجانبية الخاصة بترتيبها / آياتها
      final double mr = math.min(h * 0.40, 17.5);
      final double cx = math.min(wingW * 0.78, w * 0.22);
      canvas.drawCircle(Offset(cx, midY), mr, Paint()..color = pal.ivory);
      canvas.drawCircle(
        Offset(cx, midY),
        mr,
        Paint()
          ..color = pal.deep
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      canvas.drawCircle(
        Offset(cx, midY),
        mr - 2.2,
        Paint()
          ..color = pal.gold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.95,
      );
      canvas.restore();
    }

    // 3. اللوحة الوسطى المذهبة الحاضنة لاسم السورة
    final double centerInset = (wingW * 0.94).clamp(48.0, w * 0.28);
    final centerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(centerInset, 2.5, math.max(20.0, w - centerInset * 2), h - 5.0),
      Radius.circular(h * 0.35),
    );
    canvas.drawRRect(centerRect, Paint()..color = pal.paper);
    canvas.drawRRect(
      centerRect,
      Paint()
        ..color = pal.gold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(centerInset + 2.5, 4.5, math.max(15.0, w - (centerInset + 2.5) * 2), h - 9.0),
        Radius.circular(h * 0.30),
      ),
      Paint()
        ..color = pal.mid.withOpacity(0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.75,
    );

    // 4. الإطار الخارجي النهائي للبرواز
    canvas.drawRRect(
      outer,
      Paint()
        ..color = pal.deep
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35,
    );
  }

  @override
  bool shouldRepaint(covariant _MadinahSurahBannerPainter old) =>
      old.primary != primary || old.darkMode != darkMode;
}


