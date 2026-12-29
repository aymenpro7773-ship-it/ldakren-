part of '../quran_tab.dart';

// رسّامات الزخارف الإسلامية، فاصل الآيات، ترويسة السورة، والفاصل ثلاثي الأبعاد

class _AyahMarkerPainter extends CustomPainter {
  final Color color;
  final String numberText;
  final bool isMadinah;

  const _AyahMarkerPainter({
    required this.color,
    required this.numberText,
    this.isMadinah = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.46;

    final outerStrokeColor =
        isMadinah ? _madinahFrameDark : color.withOpacity(0.86);
    final fillTint = isMadinah
        ? _madinahFrameTint
        : color.withOpacity(0.12);
    final innerRingColor = isMadinah
        ? _madinahFrameGold
        : const Color(0xFFB59449).withOpacity(0.75);
    final centerPaper =
        isMadinah ? const Color(0xFFFFFDF7) : const Color(0xFFFAF6EE).withOpacity(0.85);

    final rosette = Path();
    const lobes = 8;
    for (int i = 0; i < lobes * 2; i++) {
      final radius = i.isEven ? r : r * 0.80;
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
        ..strokeWidth = isMadinah ? 1.15 : 1.15,
    );

    canvas.drawCircle(
      center,
      r * 0.64,
      Paint()
        ..color = centerPaper
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      r * 0.64,
      Paint()
        ..color = innerRingColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );

    if (isMadinah) {
      final dotPaint = Paint()..color = outerStrokeColor;
      for (int i = 0; i < 8; i++) {
        final angle = -math.pi / 2 + i * (math.pi / 4);
        final dx = center.dx + (r * 0.89) * math.cos(angle);
        final dy = center.dy + (r * 0.89) * math.sin(angle);
        canvas.drawCircle(Offset(dx, dy), 0.72, dotPaint);
      }
    }

    final tp = TextPainter(
      text: TextSpan(
        text: numberText,
        style: TextStyle(
          fontSize: (size.height * 0.34).clamp(8.5, 13.5),
          fontWeight: FontWeight.bold,
          color: isMadinah ? _madinahFrameDeep : const Color(0xFF1F2220),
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
      old.isMadinah != isMadinah;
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

/// إطار مصحف المدينة المزخرف الكلاسيكي — ثابت اللون دائماً ولا يتغير مع سمة التطبيق
class _MadinahClassicFramePainter extends CustomPainter {
  final bool isOpeningPage;

  const _MadinahClassicFramePainter({
    this.isOpeningPage = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final darkStroke = Paint()
      ..color = _madinahFrameDark
      ..style = PaintingStyle.stroke
      ..strokeWidth = isOpeningPage ? 2.4 : 1.9;
    final deepStroke = Paint()
      ..color = _madinahFrameDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    final goldStroke = Paint()
      ..color = _madinahFrameGold
      ..style = PaintingStyle.stroke
      ..strokeWidth = isOpeningPage ? 1.8 : 1.3;
    final softBandPaint = Paint()
      ..color = _madinahFrameTint
      ..style = PaintingStyle.stroke
      ..strokeWidth = isOpeningPage ? 7.5 : 5.0;

    // شريط خلفي عاجي هادئ بين الإطارين
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(5.5, 5.5, w - 11, h - 11),
        const Radius.circular(9),
      ),
      softBandPaint,
    );

    // الإطار الخارجي الزمردي
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(2.0, 2.0, w - 4, h - 4),
        const Radius.circular(10),
      ),
      darkStroke,
    );

    // خط ذهبي أوسط
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(5.5, 5.5, w - 11, h - 11),
        const Radius.circular(8),
      ),
      goldStroke,
    );

    // الإطار الداخلي الرفيع
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(9.2, 9.2, w - 18.4, h - 18.4),
        const Radius.circular(6),
      ),
      deepStroke,
    );

    // زخرفة هندسية نقطية متكررة بين الإطارين
    final dotGold = Paint()..color = _madinahFrameGold.withOpacity(0.85);
    final dotEmerald = Paint()..color = _madinahFrameDark.withOpacity(0.75);
    final double step = isOpeningPage ? 10.0 : 12.0;
    bool alt = false;
    for (double x = 18; x < w - 18; x += step) {
      final p = alt ? dotGold : dotEmerald;
      canvas.drawCircle(Offset(x, 5.5), isOpeningPage ? 1.25 : 0.95, p);
      canvas.drawCircle(Offset(x, h - 5.5), isOpeningPage ? 1.25 : 0.95, p);
      alt = !alt;
    }
    alt = false;
    for (double y = 18; y < h - 18; y += step) {
      final p = alt ? dotGold : dotEmerald;
      canvas.drawCircle(Offset(5.5, y), isOpeningPage ? 1.25 : 0.95, p);
      canvas.drawCircle(Offset(w - 5.5, y), isOpeningPage ? 1.25 : 0.95, p);
      alt = !alt;
    }

    // ميداليات الزوايا الأربع المزخرفة
    final cornerFill = Paint()..color = _madinahFrameGoldSoft;
    final double cr = isOpeningPage ? 7.2 : 5.4;
    for (final pt in <Offset>[
      const Offset(8.5, 8.5),
      Offset(w - 8.5, 8.5),
      Offset(8.5, h - 8.5),
      Offset(w - 8.5, h - 8.5),
    ]) {
      final diamond = Path()
        ..moveTo(pt.dx, pt.dy - cr)
        ..lineTo(pt.dx + cr, pt.dy)
        ..lineTo(pt.dx, pt.dy + cr)
        ..lineTo(pt.dx - cr, pt.dy)
        ..close();
      canvas.drawPath(diamond, cornerFill);
      canvas.drawPath(diamond, darkStroke..strokeWidth = 1.0);
      canvas.drawCircle(pt, cr * 0.36, Paint()..color = _madinahFrameGold);
      canvas.drawCircle(pt, cr * 0.16, Paint()..color = _madinahPaper);
    }

    // إطار داخلي إضافي خاص بصفحتي الفاتحة وأول البقرة
    if (isOpeningPage) {
      final innerCardRect = RRect.fromRectAndRadius(
        Rect.fromLTWH(16, 46, w - 32, h - 88),
        const Radius.circular(18),
      );
      canvas.drawRRect(
        innerCardRect,
        Paint()
          ..color = _madinahFrameGold.withOpacity(0.10)
          ..style = PaintingStyle.fill,
      );
      canvas.drawRRect(
        innerCardRect,
        Paint()
          ..color = _madinahFrameGold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(20, 50, w - 40, h - 96),
          const Radius.circular(15),
        ),
        Paint()
          ..color = _madinahFrameDark.withOpacity(0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _MadinahClassicFramePainter old) =>
      old.isOpeningPage != isOpeningPage;
}

/// برواز عنوان السورة الكلاسيكي لمصحف المدينة (ثابت اللون لا يتغير مع السمة)
class _MadinahSurahBannerPainter extends CustomPainter {
  const _MadinahSurahBannerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final midY = h / 2;

    final outer = RRect.fromRectAndRadius(
      Rect.fromLTWH(1.5, 1.5, w - 3, h - 3),
      const Radius.circular(6),
    );
    canvas.drawRRect(outer, Paint()..color = _madinahFrameTint);
    canvas.drawRRect(
      outer,
      Paint()
        ..color = _madinahFrameDark
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(4.0, 4.0, w - 8, h - 8),
        const Radius.circular(4),
      ),
      Paint()
        ..color = _madinahFrameGold
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.95,
    );

    final double medallionXOffset = math.min(26.0, w * 0.11);
    final double mr = math.min(h * 0.34, 11.0);
    for (final cx in <double>[medallionXOffset, w - medallionXOffset]) {
      final path = Path()
        ..moveTo(cx, midY - mr)
        ..lineTo(cx + mr, midY)
        ..lineTo(cx, midY + mr)
        ..lineTo(cx - mr, midY)
        ..close();
      canvas.drawPath(path, Paint()..color = _madinahFrameGoldSoft);
      canvas.drawPath(
        path,
        Paint()
          ..color = _madinahFrameDark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.95,
      );
      canvas.drawCircle(Offset(cx, midY), mr * 0.34, Paint()..color = _madinahFrameGold);
      canvas.drawCircle(Offset(cx, midY), mr * 0.16, Paint()..color = _madinahFrameDeep);
    }

    final centerInset = math.min(48.0, w * 0.20);
    final centerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(centerInset, 3.0, w - centerInset * 2, h - 6.0),
      const Radius.circular(5),
    );
    canvas.drawRRect(centerRect, Paint()..color = _madinahPaper);
    canvas.drawRRect(
      centerRect,
      Paint()
        ..color = _madinahFrameGold.withOpacity(0.85)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant _MadinahSurahBannerPainter old) => false;
}

