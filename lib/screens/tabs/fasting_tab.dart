import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/azkari_hub_service.dart';
import '../../services/fasting_service.dart';
import '../../services/notification_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/hijri_date_helper.dart';

enum _FastingAtmosphere {
  suhoor,
  morning,
  day,
  sunset,
  night,
}

class _AtmospherePalette {
  final Color bgTop;
  final Color bgMid;
  final Color bgBottom;
  final Color card;
  final Color cardBorder;
  final Color accent;
  final Color onBg;
  final Color onBgMuted;
  final String label;
  final String goldenMomentText;
  final IconData moodIcon;
  final bool isCelestialDark;

  const _AtmospherePalette({
    required this.bgTop,
    required this.bgMid,
    required this.bgBottom,
    required this.card,
    required this.cardBorder,
    required this.accent,
    required this.onBg,
    required this.onBgMuted,
    required this.label,
    required this.goldenMomentText,
    required this.moodIcon,
    required this.isCelestialDark,
  });
}

class FastingTab extends StatefulWidget {
  final String fontFamily;
  final double appFontScale;
  final void Function(int categoryIndex) onOpenAdhkarSection;
  final Future<void> Function() onStatsChanged;
  final VoidCallback onArchiveFastingTab;

  const FastingTab({
    super.key,
    required this.fontFamily,
    required this.appFontScale,
    required this.onOpenAdhkarSection,
    required this.onStatsChanged,
    required this.onArchiveFastingTab,
  });

  @override
  State<FastingTab> createState() => _FastingTabState();
}

class _FastingTabState extends State<FastingTab>
    with SingleTickerProviderStateMixin {
  final GlobalKey _shareCardKey = GlobalKey();
  late final AnimationController _glowCtrl;

  FastingCompanionState _state = const FastingCompanionState();
  Map<String, TimeOfDay> _prayers =
      Map<String, TimeOfDay>.from(AzkariHubService.defaultPrayerTimesForToday());
  HijriDateInfo _hijri = HijriDateHelper.computeForDate();

  Timer? _clockTimer;
  DateTime _now = DateTime.now();
  StreamSubscription<ExternalAudioSession?>? _audioSub;
  ExternalAudioSession? _audioSession;
  bool _loading = true;
  bool _sharingCard = false;

  @override
  void initState() {
    super.initState();
    _glowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat(reverse: true);
    _audioSession = NotificationService.currentAudioSession;
    _audioSub = NotificationService.audioSessionStream.listen((session) {
      if (mounted) setState(() => _audioSession = session);
    });
    _initAll();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
  }

  Future<void> _initAll() async {
    final offset = await HijriDateHelper.loadSavedOffset();
    final hijri = HijriDateHelper.computeForDate(dayOffset: offset);
    final prayers = await AzkariHubService.loadPrayerTimes();
    final isRamadan = hijri.month == 9;
    final loaded = await FastingService.loadState(
      isHijriRamadan: isRamadan,
      hijriRamadanDay: isRamadan ? hijri.day : 1,
    );
    if (!mounted) return;
    setState(() {
      _hijri = hijri;
      _prayers = prayers;
      _state = loaded;
      _loading = false;
    });
  }

  @override
  void dispose() {
    _glowCtrl.dispose();
    _clockTimer?.cancel();
    _audioSub?.cancel();
    super.dispose();
  }

  Future<void> _save(
    FastingCompanionState next, {
    bool syncAlarms = false,
  }) async {
    setState(() => _state = next);
    await FastingService.saveState(next);
    if (syncAlarms) {
      await FastingService.syncReminders(next, _prayers);
    }
  }

  DateTime _dateTimeForTod(TimeOfDay tod, {int dayDelta = 0}) {
    final d = _now.add(Duration(days: dayDelta));
    return DateTime(d.year, d.month, d.day, tod.hour, tod.minute);
  }

  _FastingAtmosphere _resolveAtmosphere() {
    final fajrTod = _prayers['الفجر'] ?? const TimeOfDay(hour: 4, minute: 45);
    final dhuhrTod = _prayers['الظهر'] ?? const TimeOfDay(hour: 12, minute: 10);
    final asrTod = _prayers['العصر'] ?? const TimeOfDay(hour: 15, minute: 30);
    final maghribTod =
        _prayers['المغرب'] ?? const TimeOfDay(hour: 18, minute: 15);

    final fajrDt = _dateTimeForTod(fajrTod);
    final dhuhrDt = _dateTimeForTod(dhuhrTod);
    final preSunsetDt = _dateTimeForTod(asrTod).add(const Duration(minutes: 60));
    final maghribDt = _dateTimeForTod(maghribTod);
    final postIftarDt = maghribDt.add(const Duration(minutes: 30));

    if (_now.isBefore(fajrDt)) {
      return _FastingAtmosphere.suhoor;
    } else if (_now.isBefore(dhuhrDt)) {
      return _FastingAtmosphere.morning;
    } else if (_now.isBefore(preSunsetDt) &&
        _now.isBefore(maghribDt.subtract(const Duration(minutes: 45)))) {
      return _FastingAtmosphere.day;
    } else if (_now.isBefore(postIftarDt)) {
      return _FastingAtmosphere.sunset;
    } else {
      return _FastingAtmosphere.night;
    }
  }

  _AtmospherePalette _paletteFor(_FastingAtmosphere mood, bool appIsDark) {
    switch (mood) {
      case _FastingAtmosphere.suhoor:
        // سحور هادئ: نيلي عميق وأزرق ليل مع لمسة ذهبية دافئة
        return const _AtmospherePalette(
          bgTop: Color(0xFF070C1C),
          bgMid: Color(0xFF0F1B38),
          bgBottom: Color(0xFF192952),
          card: Color(0xE0111D3A),
          cardBorder: Color(0x70E5B95C),
          accent: Color(0xFFE5B95C),
          onBg: Color(0xFFF8FAFC),
          onBgMuted: Color(0xFFB3C3E0),
          label: 'وقت السحور والأسحار',
          goldenMomentText:
              'اللحظة الذهبية: وقت السحر والاستغفار — «وَبِالْأَسْحَارِ هُمْ يَسْتَغْفِرُونَ»',
          moodIcon: Icons.nights_stay_rounded,
          isCelestialDark: true,
        );
      case _FastingAtmosphere.morning:
        if (appIsDark) {
          return const _AtmospherePalette(
            bgTop: Color(0xFF091B22),
            bgMid: Color(0xFF102C37),
            bgBottom: Color(0xFF183C49),
            card: Color(0xE0112732),
            cardBorder: Color(0x6038D9C6),
            accent: Color(0xFF38D9C6),
            onBg: Color(0xFFF1FDFB),
            onBgMuted: Color(0xFFA3CCC7),
            label: 'إشراقة الصباح والذكر',
            goldenMomentText:
                'اللحظة الذهبية: استفتح يوم صيامك بأذكار الصباح وورد الفجر',
            moodIcon: Icons.wb_twilight_rounded,
            isCelestialDark: true,
          );
        }
        return const _AtmospherePalette(
          bgTop: Color(0xFFFFFCF5),
          bgMid: Color(0xFFFAF0D7),
          bgBottom: Color(0xFFF1E0B8),
          card: Color(0xF8FFFFFF),
          cardBorder: Color(0x70C59337),
          accent: Color(0xFF0E746B),
          onBg: Color(0xFF172622),
          onBgMuted: Color(0xFF5A6D67),
          label: 'إشراقة الصباح والذكر',
          goldenMomentText:
              'اللحظة الذهبية: استفتح يوم صيامك بأذكار الصباح وورد الفجر',
          moodIcon: Icons.wb_sunny_rounded,
          isCelestialDark: false,
        );
      case _FastingAtmosphere.day:
        if (appIsDark) {
          return const _AtmospherePalette(
            bgTop: Color(0xFF0C1A21),
            bgMid: Color(0xFF132933),
            bgBottom: Color(0xFF193640),
            card: Color(0xE0152B35),
            cardBorder: Color(0x60D4AF37),
            accent: Color(0xFFD9B24C),
            onBg: Color(0xFFF4F8F7),
            onBgMuted: Color(0xFFA3BFC4),
            label: 'نهار الصيام والسكينة',
            goldenMomentText:
                'اللحظة الذهبية: رطّب لسانك بالذكر والتسبيح في سكون النهار',
            moodIcon: Icons.light_mode_rounded,
            isCelestialDark: true,
          );
        }
        return const _AtmospherePalette(
          bgTop: Color(0xFFFCF8EE),
          bgMid: Color(0xFFF4EBD4),
          bgBottom: Color(0xFFE8D9B8),
          card: Color(0xFAFFFFFF),
          cardBorder: Color(0x70B78428),
          accent: Color(0xFFA84E08),
          onBg: Color(0xFF1E1811),
          onBgMuted: Color(0xFF695B4B),
          label: 'نهار الصيام والسكينة',
          goldenMomentText:
              'اللحظة الذهبية: رطّب لسانك بالذكر والتسبيح في سكون النهار',
          moodIcon: Icons.wb_sunny_outlined,
          isCelestialDark: false,
        );
      case _FastingAtmosphere.sunset:
        // غروب ذهبي دافئ يليق بانتظار الإفطار
        return const _AtmospherePalette(
          bgTop: Color(0xFF260F14),
          bgMid: Color(0xFF562116),
          bgBottom: Color(0xFF883E14),
          card: Color(0xE2361611),
          cardBorder: Color(0x90FBBF24),
          accent: Color(0xFFFBBF24),
          onBg: Color(0xFFFFF9F0),
          onBgMuted: Color(0xFFE9C9AA),
          label: 'شفق الغروب وقرب الإفطار',
          goldenMomentText:
              'اللحظة الذهبية: للصائم عند فطره دعوة لا تُرد — ألحّ في الدعاء الآن',
          moodIcon: Icons.wb_twilight_rounded,
          isCelestialDark: true,
        );
      case _FastingAtmosphere.night:
        // ليل وقيام: زمردي عميق مع بريق ذهبي هادئ
        return const _AtmospherePalette(
          bgTop: Color(0xFF061218),
          bgMid: Color(0xFF0B2229),
          bgBottom: Color(0xFF113238),
          card: Color(0xE00D2228),
          cardBorder: Color(0x70D4AF37),
          accent: Color(0xFFD9B24C),
          onBg: Color(0xFFF4F9F8),
          onBgMuted: Color(0xFF9EC0C5),
          label: 'ليالي القيام والتهجد',
          goldenMomentText:
              'اللحظة الذهبية: من قام رمضان إيماناً واحتساباً غُفر له ما تقدم من ذنبه',
          moodIcon: Icons.auto_awesome_rounded,
          isCelestialDark: true,
        );
    }
  }

  ({
    String targetLabel,
    Duration remaining,
    double dayProgress,
    String ctaTitle,
    IconData ctaIcon,
    int adhkarSectionIndex,
  }) _countdownInfo() {
    final fajrTod = _prayers['الفجر'] ?? const TimeOfDay(hour: 4, minute: 45);
    final maghribTod =
        _prayers['المغرب'] ?? const TimeOfDay(hour: 18, minute: 15);
    final fajrToday = _dateTimeForTod(fajrTod);
    final maghribToday = _dateTimeForTod(maghribTod);

    if (_now.isAfter(fajrToday) && _now.isBefore(maghribToday)) {
      final totalSecs =
          maghribToday.difference(fajrToday).inSeconds.clamp(1, 86400);
      final elapsedSecs =
          _now.difference(fajrToday).inSeconds.clamp(0, totalSecs);
      final rem = maghribToday.difference(_now);
      final nearMaghrib = rem.inMinutes <= 90;
      return (
        targetLabel: 'المتبقي على أذان المغرب (الإفطار)',
        remaining: rem,
        dayProgress: (elapsedSecs / totalSecs).clamp(0.0, 1.0),
        ctaTitle: nearMaghrib
            ? 'أذكار المساء والدعاء عند الإفطار'
            : 'أذكار الصباح وورد اليوم',
        ctaIcon: nearMaghrib ? Icons.nights_stay_rounded : Icons.wb_sunny_rounded,
        adhkarSectionIndex: nearMaghrib ? 2 : 1,
      );
    }

    final nextFajr = _now.isBefore(fajrToday)
        ? fajrToday
        : _dateTimeForTod(fajrTod, dayDelta: 1);
    final prevMaghrib = _now.isAfter(maghribToday)
        ? maghribToday
        : _dateTimeForTod(maghribTod, dayDelta: -1);
    final nightTotal =
        nextFajr.difference(prevMaghrib).inSeconds.clamp(1, 86400);
    final nightElapsed =
        _now.difference(prevMaghrib).inSeconds.clamp(0, nightTotal);
    final rem = nextFajr.difference(_now);

    return (
      targetLabel: 'المتبقي على الإمساك وأذان الفجر',
      remaining: rem,
      dayProgress: (nightElapsed / nightTotal).clamp(0.0, 1.0),
      ctaTitle: 'أذكار المساء والقيام',
      ctaIcon: Icons.nights_stay_rounded,
      adhkarSectionIndex: 2,
    );
  }

  String _formatCountdown(Duration d) {
    final total = d.inSeconds.clamp(0, 86400 * 2);
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  String _format12(TimeOfDay t) {
    final suffix = t.hour >= 12 ? 'م' : 'ص';
    var h12 = t.hour % 12;
    if (h12 == 0) h12 = 12;
    return '${h12.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} $suffix';
  }

  TextStyle _font(
    double size, {
    FontWeight weight = FontWeight.normal,
    Color? color,
    double height = 1.4,
  }) {
    return AppTheme.resolveFontStyle(
      widget.fontFamily,
      fontSize: size * widget.appFontScale,
      fontWeight: weight,
      color: color,
      height: height,
    );
  }

  Future<void> _toggleStep(String stepId) async {
    final nextSteps = Set<String>.from(_state.todayStepsDone);
    final adding = !nextSteps.contains(stepId);
    if (adding) {
      nextSteps.add(stepId);
      HapticFeedback.lightImpact();
    } else {
      nextSteps.remove(stepId);
    }

    final nextDays = Set<int>.from(_state.completedDays);
    if (nextSteps.length >= 4) {
      nextDays.add(_state.activeDay);
    }

    await _save(
      _state.copyWith(
        stepsDateKey: FastingService.todayDateKey(),
        todayStepsDone: nextSteps,
        completedDays: nextDays,
      ),
    );

    if (adding) {
      await AzkariHubService.recordWirdCompleted(delta: 1);
      await widget.onStatsChanged();
    }
  }

  Future<void> _incrementFastingTasbih() async {
    HapticFeedback.selectionClick();
    await _save(
      _state.copyWith(tasbihCount: _state.tasbihCount + 1),
    );
    await AzkariHubService.incrementTasbih(phrase: _state.tasbihPhrase);
    await widget.onStatsChanged();
  }

  void _openZenTasbihOverlay(_AtmospherePalette palette) {
    showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final progress = (_state.tasbihCount % _state.tasbihTarget) /
              _state.tasbihTarget.clamp(1, 10000);
          return Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              backgroundColor: const Color(0xFF070D19),
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                foregroundColor: Colors.white,
                title: Text(
                  'السبحة الرمضانية — وضع التركيز',
                  style: _font(15, weight: FontWeight.bold, color: Colors.white),
                ),
                actions: [
                  IconButton(
                    tooltip: 'تصفير العداد',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: () async {
                      await _save(_state.copyWith(tasbihCount: 0));
                      setDialogState(() {});
                    },
                  ),
                ],
              ),
              body: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () async {
                  await _incrementFastingTasbih();
                  if (ctx.mounted) setDialogState(() {});
                },
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      DropdownButton<String>(
                        value: FastingService.tasbihPhrases
                                .contains(_state.tasbihPhrase)
                            ? _state.tasbihPhrase
                            : FastingService.tasbihPhrases.first,
                        isExpanded: true,
                        dropdownColor: const Color(0xFF132038),
                        underline: const SizedBox.shrink(),
                        style: _font(14,
                            weight: FontWeight.bold,
                            color: const Color(0xFFFDE68A)),
                        items: FastingService.tasbihPhrases
                            .map((p) => DropdownMenuItem(
                                  value: p,
                                  child: Text(p, overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (v) async {
                          if (v != null) {
                            await _save(_state.copyWith(tasbihPhrase: v));
                            setDialogState(() {});
                          }
                        },
                      ),
                      const SizedBox(height: 28),
                      SizedBox(
                        width: 220,
                        height: 220,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox(
                              width: 210,
                              height: 210,
                              child: CircularProgressIndicator(
                                value: progress == 0 && _state.tasbihCount > 0
                                    ? 1.0
                                    : progress,
                                strokeWidth: 9,
                                backgroundColor: Colors.white12,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  palette.accent,
                                ),
                              ),
                            ),
                            Container(
                              width: 174,
                              height: 174,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF111C33),
                                border: Border.all(
                                  color: palette.accent.withOpacity(0.55),
                                  width: 1.8,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${_state.tasbihCount}',
                                    style: _font(
                                      38,
                                      weight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                  Text(
                                    'الهدف: ${_state.tasbihTarget}',
                                    style: _font(
                                      12.5,
                                      color: const Color(0xFFFDE68A),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 26),
                      Text(
                        _state.tasbihPhrase,
                        textAlign: TextAlign.center,
                        style: _font(
                          18,
                          weight: FontWeight.bold,
                          color: const Color(0xFFF3F6FB),
                          height: 1.6,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'انقر في أي مكان على الشاشة للتسبيح بهدوء',
                        style: _font(12, color: Colors.white60),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _shareArtCard() async {
    if (_sharingCard) return;
    setState(() => _sharingCard = true);
    try {
      final boundary = _shareCardKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return;
      final ui.Image image = await boundary.toImage(pixelRatio: 2.5);
      final ByteData? byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;

      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/azkari_ramadan_day_${_state.activeDay}.png',
      );
      await file.writeAsBytes(byteData.buffer.asUint8List());
      await Share.shareXFiles(
        [XFile(file.path)],
        text:
            'تقبّل الله صيامنا وقيامنا • اليوم ${_state.activeDay} • ${_hijri.fullArabic}',
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تعذر تصدير البطاقة الآن')),
      );
    } finally {
      if (mounted) setState(() => _sharingCard = false);
    }
  }

  Future<void> _archiveTabWithConfirm() async {
    await FastingService.setFastingTabVisible(false);
    await _save(_state.copyWith(showFastingTab: false, promptDismissed: true));
    widget.onArchiveFastingTab();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final appIsDark = Theme.of(context).brightness == Brightness.dark;
    final mood = _resolveAtmosphere();
    final palette = _paletteFor(mood, appIsDark);
    final countdown = _countdownInfo();
    final buttonFg =
        palette.accent.computeLuminance() > 0.45 ? Colors.black87 : Colors.white;

    final fajrTod = _prayers['الفجر'] ?? const TimeOfDay(hour: 4, minute: 45);
    final maghribTod =
        _prayers['المغرب'] ?? const TimeOfDay(hour: 18, minute: 15);
    final fajrMins = fajrTod.hour * 60 + fajrTod.minute;
    final imsakMins = ((fajrMins - 10) % 1440 + 1440) % 1440;
    final imsakTod = TimeOfDay(hour: imsakMins ~/ 60, minute: imsakMins % 60);

    final double stepFraction = FastingService.dailySteps.isEmpty
        ? 0.0
        : (_state.todayStepsDone.length / FastingService.dailySteps.length)
            .clamp(0.0, 1.0);

    final suhoorTargetMins =
        ((fajrMins - _state.suhoorMinutesBeforeFajr) % 1440 + 1440) % 1440;
    final suhoorTod =
        TimeOfDay(hour: suhoorTargetMins ~/ 60, minute: suhoorTargetMins % 60);

    final double tasbihFrac = _state.tasbihTarget <= 0
        ? 0.0
        : ((_state.tasbihCount % _state.tasbihTarget) / _state.tasbihTarget)
            .clamp(0.0, 1.0);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 900),
      curve: Curves.easeInOutCubic,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.bgTop, palette.bgMid, palette.bgBottom],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _IslamicGeometryBgPainter(
                  color: palette.accent.withOpacity(
                    palette.isCelestialDark ? 0.09 : 0.075,
                  ),
                  accentColor: palette.accent,
                  mood: mood,
                ),
              ),
            ),
          ),
          ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 30),
            children: [
              // ==================== شريط الحالة والأجواء ====================
              AnimatedContainer(
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeInOut,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: palette.card,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: palette.cardBorder),
                ),
                child: _state.ramadanActive
                    ? Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: palette.accent.withOpacity(0.16),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              palette.moodIcon,
                              color: palette.accent,
                              size: 18,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'اليوم ${_state.activeDay} من ٣٠ • ${_hijri.fullArabic}',
                                  style: _font(
                                    12.5,
                                    weight: FontWeight.bold,
                                    color: palette.onBg,
                                  ),
                                ),
                                Text(
                                  palette.label,
                                  style: _font(
                                    11,
                                    weight: FontWeight.w600,
                                    color: palette.accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: _archiveTabWithConfirm,
                            child: Text(
                              'أرشفة',
                              style: _font(
                                11.5,
                                weight: FontWeight.bold,
                                color: palette.onBgMuted,
                              ),
                            ),
                          ),
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(palette.moodIcon,
                                  color: palette.accent, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'هل بدأ رمضان؟ فعّل وضع الشهر الكريم أو أرشف القسم',
                                  style: _font(
                                    12.5,
                                    weight: FontWeight.bold,
                                    color: palette.onBg,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: palette.accent,
                                    foregroundColor: buttonFg,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  onPressed: () => _save(
                                    _state.copyWith(
                                      ramadanActive: true,
                                      promptDismissed: true,
                                    ),
                                  ),
                                  icon: const Icon(Icons.check_circle_outline,
                                      size: 18),
                                  label: Text(
                                    'نعم، فعّل رمضان',
                                    style: _font(12,
                                        weight: FontWeight.bold,
                                        color: buttonFg),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: palette.onBgMuted,
                                  side: BorderSide(
                                    color: palette.onBgMuted.withOpacity(0.35),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: _archiveTabWithConfirm,
                                child: Text(
                                  'أرشفة القسم',
                                  style: _font(12, color: palette.onBgMuted),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 12),

              // ==================== 1. بطاقة الصائم اليومية + اللحظة الذهبية + الفانوس ====================
              AnimatedContainer(
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeInOut,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: palette.card,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: palette.cardBorder, width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: palette.accent.withOpacity(0.16),
                      blurRadius: 18,
                      offset: const Offset(0, 6),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: palette.accent.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: palette.accent.withOpacity(0.35),
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.auto_awesome_rounded,
                              color: palette.accent, size: 15),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              palette.goldenMomentText,
                              style: _font(
                                11.2,
                                weight: FontWeight.w700,
                                color: palette.accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'بطاقة الصائم اليومية',
                                style: _font(
                                  16,
                                  weight: FontWeight.bold,
                                  color: palette.accent,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                countdown.targetLabel,
                                style: _font(11.8, color: palette.onBgMuted),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _formatCountdown(countdown.remaining),
                                style: _font(
                                  31,
                                  weight: FontWeight.bold,
                                  color: palette.onBg,
                                  height: 1.15,
                                ).copyWith(
                                  fontFeatures: const [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _miniTimeChip(
                                    'الإمساك ${_format12(imsakTod)}',
                                    palette,
                                  ),
                                  _miniTimeChip(
                                    'الفجر ${_format12(fajrTod)}',
                                    palette,
                                  ),
                                  _miniTimeChip(
                                    'المغرب ${_format12(maghribTod)}',
                                    palette,
                                    highlight: true,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        AnimatedBuilder(
                          animation: _glowCtrl,
                          builder: (context, _) {
                            return Column(
                              children: [
                                SizedBox(
                                  width: 76,
                                  height: 102,
                                  child: CustomPaint(
                                    painter: _ProgressLanternPainter(
                                      fillFraction: stepFraction,
                                      accentColor: palette.accent,
                                      frameColor:
                                          palette.onBg.withOpacity(0.55),
                                      pulse: _glowCtrl.value,
                                    ),
                                  ),
                                ),
                                Text(
                                  stepFraction >= 1.0
                                      ? 'مكتمل ✨'
                                      : 'إنجاز ${(stepFraction * 100).round()}%',
                                  style: _font(
                                    11,
                                    weight: FontWeight.bold,
                                    color: palette.accent,
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: LinearProgressIndicator(
                        value: countdown.dayProgress,
                        minHeight: 7,
                        backgroundColor: palette.onBg.withOpacity(0.1),
                        valueColor:
                            AlwaysStoppedAnimation<Color>(palette.accent),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: palette.accent,
                        foregroundColor: buttonFg,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: () => widget
                          .onOpenAdhkarSection(countdown.adhkarSectionIndex),
                      icon: Icon(countdown.ctaIcon),
                      label: Text(
                        countdown.ctaTitle,
                        style: _font(
                          13.5,
                          weight: FontWeight.bold,
                          color: buttonFg,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ==================== 2. مسبحة وورد رمضان (30 يوماً) ====================
              AnimatedContainer(
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeInOut,
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: palette.card,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: palette.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.auto_stories_rounded, color: palette.accent),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'ورد رمضان الميسّر (٣٠ يوماً)',
                            style: _font(
                              15.5,
                              weight: FontWeight.bold,
                              color: palette.onBg,
                            ),
                          ),
                        ),
                        Text(
                          '${_state.completedDays.length} / 30',
                          style: _font(
                            13,
                            weight: FontWeight.bold,
                            color: palette.accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value:
                            (_state.completedDays.length / 30.0).clamp(0.0, 1.0),
                        minHeight: 8,
                        backgroundColor: palette.onBg.withOpacity(0.1),
                        valueColor:
                            AlwaysStoppedAnimation<Color>(palette.accent),
                      ),
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 40,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: 30,
                        separatorBuilder: (_, __) => const SizedBox(width: 6),
                        itemBuilder: (_, idx) {
                          final day = idx + 1;
                          final isSelected = _state.activeDay == day;
                          final isDone = _state.completedDays.contains(day);
                          final isLastTen = day >= 21;
                          return InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () =>
                                _save(_state.copyWith(activeDay: day)),
                            child: Container(
                              width: 42,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? palette.accent
                                    : (isDone
                                        ? palette.accent.withOpacity(0.22)
                                        : palette.onBg.withOpacity(0.06)),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isLastTen
                                      ? palette.accent.withOpacity(0.75)
                                      : palette.onBg.withOpacity(0.14),
                                ),
                              ),
                              child: Text(
                                '$day',
                                style: _font(
                                  12.5,
                                  weight: FontWeight.bold,
                                  color: isSelected
                                      ? buttonFg
                                      : (isDone ? palette.accent : palette.onBg),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (_state.activeDay >= 21) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: palette.accent.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                              color: palette.accent.withOpacity(0.45)),
                        ),
                        child: Text(
                          'العشر الأواخر • ليلة ${_state.activeDay}: اللَّهُمَّ إِنَّكَ عَفُوٌّ تُحِبُّ الْعَفْوَ فَاعْفُ عَنِّي',
                          textAlign: TextAlign.center,
                          style: _font(
                            12.5,
                            weight: FontWeight.bold,
                            color: palette.accent,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      'الختمة اليومية — الجزء ${_state.activeDay} (خطوات تملأ الفانوس):',
                      style: _font(12, color: palette.onBgMuted),
                    ),
                    const SizedBox(height: 8),
                    for (final step in FastingService.dailySteps) ...[
                      InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => _toggleStep(step.id),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 7),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          decoration: BoxDecoration(
                            color: _state.todayStepsDone.contains(step.id)
                                ? palette.accent.withOpacity(0.15)
                                : palette.onBg.withOpacity(0.05),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _state.todayStepsDone.contains(step.id)
                                  ? palette.accent
                                  : palette.onBg.withOpacity(0.1),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                _state.todayStepsDone.contains(step.id)
                                    ? Icons.check_circle_rounded
                                    : step.icon,
                                color: _state.todayStepsDone.contains(step.id)
                                    ? palette.accent
                                    : palette.onBgMuted,
                                size: 22,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      step.title,
                                      style: _font(
                                        13,
                                        weight: FontWeight.bold,
                                        color: palette.onBg,
                                      ),
                                    ),
                                    Text(
                                      step.subtitle,
                                      style: _font(
                                        11,
                                        color: palette.onBgMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: palette.onBg.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(18),
                        border:
                            Border.all(color: palette.accent.withOpacity(0.35)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Icon(Icons.fingerprint_rounded,
                                  color: palette.accent),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'السبحة الرمضانية (${_state.tasbihCount} / ${_state.tasbihTarget})',
                                  style: _font(
                                    13.5,
                                    weight: FontWeight.bold,
                                    color: palette.onBg,
                                  ),
                                ),
                              ),
                              DropdownButton<int>(
                                value: const [33, 100, 300, 1000]
                                        .contains(_state.tasbihTarget)
                                    ? _state.tasbihTarget
                                    : 100,
                                underline: const SizedBox.shrink(),
                                dropdownColor: palette.card,
                                style: _font(
                                  12,
                                  weight: FontWeight.bold,
                                  color: palette.accent,
                                ),
                                items: const [33, 100, 300, 1000]
                                    .map((t) => DropdownMenuItem(
                                          value: t,
                                          child: Text('الهدف $t'),
                                        ))
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    _save(_state.copyWith(tasbihTarget: v));
                                  }
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          SizedBox(
                            height: 34,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: FastingService.tasbihPhrases.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 6),
                              itemBuilder: (_, idx) {
                                final ph = FastingService.tasbihPhrases[idx];
                                final sel = ph == _state.tasbihPhrase;
                                return ChoiceChip(
                                  label: Text(
                                    ph,
                                    style: _font(
                                      11,
                                      color: sel
                                          ? buttonFg
                                          : palette.onBgMuted,
                                    ),
                                  ),
                                  selected: sel,
                                  selectedColor: palette.accent,
                                  onSelected: (_) => _save(
                                    _state.copyWith(tasbihPhrase: ph),
                                  ),
                                );
                              },
                            ),
                          ),
                          const SizedBox(height: 8),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              value: tasbihFrac,
                              minHeight: 5,
                              backgroundColor: palette.onBg.withOpacity(0.1),
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(palette.accent),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: palette.accent,
                                    foregroundColor: buttonFg,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  onPressed: _incrementFastingTasbih,
                                  icon: const Icon(Icons.touch_app_rounded),
                                  label: Text(
                                    'تسبيح (+1)',
                                    style: _font(
                                      13,
                                      weight: FontWeight.bold,
                                      color: buttonFg,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: palette.accent,
                                  side: BorderSide(
                                    color: palette.accent.withOpacity(0.55),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                                onPressed: () =>
                                    _openZenTasbihOverlay(palette),
                                icon: const Icon(Icons.center_focus_strong,
                                    size: 18),
                                label: Text(
                                  'تركيز هادئ',
                                  style: _font(12,
                                      weight: FontWeight.bold,
                                      color: palette.accent),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ==================== 3. رفيق السحور والقيام والاستماع ====================
              AnimatedContainer(
                duration: const Duration(milliseconds: 600),
                curve: Curves.easeInOut,
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: palette.card,
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(color: palette.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.notifications_paused_rounded,
                            color: palette.accent),
                        const SizedBox(width: 8),
                        Text(
                          'رفيق السحور والقيام',
                          style: _font(
                            15.5,
                            weight: FontWeight.bold,
                            color: palette.onBg,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'تنبيهات لطيفة ومتحكم بها بالكامل كي لا تزعجك الإشعارات الكثيرة',
                      style: _font(11.5, color: palette.onBgMuted),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeColor: palette.accent,
                      title: Text(
                        'تنبيه السحور قبل الفجر (${_format12(suhoorTod)})',
                        style: _font(13.5,
                            weight: FontWeight.bold, color: palette.onBg),
                      ),
                      subtitle: Text(
                        'قبل أذان الفجر بـ ${_state.suhoorMinutesBeforeFajr} دقيقة',
                        style: _font(11.5, color: palette.onBgMuted),
                      ),
                      value: _state.suhoorReminderEnabled,
                      onChanged: (v) => _save(
                        _state.copyWith(suhoorReminderEnabled: v),
                        syncAlarms: true,
                      ),
                    ),
                    if (_state.suhoorReminderEnabled)
                      Wrap(
                        spacing: 8,
                        children: [20, 35, 45, 60].map((m) {
                          final sel = _state.suhoorMinutesBeforeFajr == m;
                          return ChoiceChip(
                            label: Text('قبل $m د', style: _font(11.5)),
                            selected: sel,
                            onSelected: (_) => _save(
                              _state.copyWith(suhoorMinutesBeforeFajr: m),
                              syncAlarms: true,
                            ),
                          );
                        }).toList(),
                      ),
                    const Divider(height: 1),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeColor: palette.accent,
                      title: Text(
                        'تذكير الوتر وقيام الليل (${_format12(_state.qiyamTime)})',
                        style: _font(13.5,
                            weight: FontWeight.bold, color: palette.onBg),
                      ),
                      subtitle: Text(
                        'انقر لاختيار وقت القيام المناسب لك',
                        style: _font(11.5, color: palette.onBgMuted),
                      ),
                      value: _state.qiyamReminderEnabled,
                      onChanged: (v) => _save(
                        _state.copyWith(qiyamReminderEnabled: v),
                        syncAlarms: true,
                      ),
                    ),
                    if (_state.qiyamReminderEnabled)
                      Align(
                        alignment: Alignment.centerRight,
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            final picked = await showTimePicker(
                              context: context,
                              initialTime: _state.qiyamTime,
                            );
                            if (picked != null) {
                              await _save(
                                _state.copyWith(qiyamTime: picked),
                                syncAlarms: true,
                              );
                            }
                          },
                          icon: Icon(Icons.schedule_rounded,
                              color: palette.accent, size: 18),
                          label: Text(
                            'تغيير وقت القيام (${_format12(_state.qiyamTime)})',
                            style: _font(12, color: palette.accent),
                          ),
                        ),
                      ),
                    const Divider(height: 1),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeColor: palette.accent,
                      title: Text(
                        'تنبيه لطيف قبل الإفطار بـ ١٠ دقائق',
                        style: _font(13.5,
                            weight: FontWeight.bold, color: palette.onBg),
                      ),
                      value: _state.iftarDuaReminderEnabled,
                      onChanged: (v) => _save(
                        _state.copyWith(iftarDuaReminderEnabled: v),
                        syncAlarms: true,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'قائمة استماع هادئة للصائم:',
                      style: _font(13,
                          weight: FontWeight.bold, color: palette.accent),
                    ),
                    const SizedBox(height: 8),
                    for (final track in FastingService.audioTracks) ...[
                      Builder(
                        builder: (_) {
                          final isThis = _audioSession?.id == track.id;
                          final isPlaying =
                              isThis && _audioSession?.isPlaying == true;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 7),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isThis
                                  ? palette.accent.withOpacity(0.16)
                                  : palette.onBg.withOpacity(0.05),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  icon: Icon(
                                    isPlaying
                                        ? Icons.pause_circle_filled_rounded
                                        : Icons.play_circle_fill_rounded,
                                    color: palette.accent,
                                    size: 32,
                                  ),
                                  onPressed: () async {
                                    if (isThis) {
                                      await NotificationService
                                          .pauseOrResumeAudioTrack();
                                    } else {
                                      await NotificationService.playAudioTrack(
                                        id: track.id,
                                        title: track.title,
                                        assetPath: track.assetPath,
                                      );
                                    }
                                  },
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        track.title,
                                        style: _font(
                                          13,
                                          weight: FontWeight.bold,
                                          color: palette.onBg,
                                        ),
                                      ),
                                      Text(
                                        track.subtitle,
                                        style: _font(
                                          11,
                                          color: palette.onBgMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (isThis)
                                  IconButton(
                                    icon: Icon(Icons.stop_rounded,
                                        color: palette.onBgMuted),
                                    onPressed: () =>
                                        NotificationService.stopAudioTrack(),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ==================== بطاقة المشاركة الفنية ====================
              RepaintBoundary(
                key: _shareCardKey,
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [Color(0xFF0B132B), Color(0xFF1C2541)],
                    ),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: const Color(0xFFD4AF37),
                      width: 2,
                    ),
                  ),
                  child: Column(
                    children: [
                      const Text(
                        '✦ ☾ ✦',
                        style: TextStyle(
                          color: Color(0xFFD4AF37),
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'اليوم ${_state.activeDay} • ${_hijri.fullArabic}',
                        style: _font(
                          13,
                          weight: FontWeight.bold,
                          color: const Color(0xFFFDE68A),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        FastingService.duaForDay(_state.activeDay),
                        textAlign: TextAlign.center,
                        style: _font(
                          15,
                          weight: FontWeight.bold,
                          color: Colors.white,
                          height: 1.65,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'إنجاز الورد اليومي: ${_state.todayStepsDone.length} / ${FastingService.dailySteps.length} • تطبيق أذكاري',
                        style: _font(11.5, color: const Color(0xFFA5B4CF)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.accent,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  side: BorderSide(color: palette.accent.withOpacity(0.6)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                onPressed: _sharingCard ? null : _shareArtCard,
                icon: Icon(
                  _sharingCard
                      ? Icons.hourglass_top_rounded
                      : Icons.share_rounded,
                ),
                label: Text(
                  _sharingCard
                      ? 'جاري تجهيز البطاقة...'
                      : 'مشاركة بطاقة الصائم كصورة',
                  style: _font(13.5,
                      weight: FontWeight.bold, color: palette.accent),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _miniTimeChip(
    String text,
    _AtmospherePalette palette, {
    bool highlight = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlight
            ? palette.accent.withOpacity(0.16)
            : palette.onBg.withOpacity(0.06),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlight
              ? palette.accent.withOpacity(0.45)
              : palette.onBg.withOpacity(0.12),
        ),
      ),
      child: Text(
        text,
        style: _font(
          11,
          weight: highlight ? FontWeight.bold : FontWeight.w600,
          color: highlight ? palette.accent : palette.onBgMuted,
        ),
      ),
    );
  }
}

class _ProgressLanternPainter extends CustomPainter {
  final double fillFraction;
  final Color accentColor;
  final Color frameColor;
  final double pulse;

  const _ProgressLanternPainter({
    required this.fillFraction,
    required this.accentColor,
    required this.frameColor,
    this.pulse = 0.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;

    final stroke = Paint()
      ..color = frameColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeJoin = StrokeJoin.round;

    canvas.drawCircle(Offset(cx, h * 0.08), w * 0.08, stroke);

    final capPath = Path()
      ..moveTo(cx - w * 0.14, h * 0.24)
      ..lineTo(cx, h * 0.13)
      ..lineTo(cx + w * 0.14, h * 0.24)
      ..close();
    canvas.drawPath(capPath, stroke);

    final bodyPath = Path()
      ..moveTo(cx - w * 0.28, h * 0.25)
      ..lineTo(cx + w * 0.28, h * 0.25)
      ..lineTo(cx + w * 0.36, h * 0.56)
      ..lineTo(cx + w * 0.22, h * 0.84)
      ..lineTo(cx - w * 0.22, h * 0.84)
      ..lineTo(cx - w * 0.36, h * 0.56)
      ..close();

    final safeFill = fillFraction.clamp(0.05, 1.0);
    canvas.save();
    canvas.clipPath(bodyPath);
    final fillTop = h * 0.84 - (h * 0.59 * safeFill);
    final glowPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          accentColor.withOpacity(0.95),
          accentColor.withOpacity(0.45),
        ],
      ).createShader(Rect.fromLTRB(0, fillTop, w, h * 0.84));
    canvas.drawRect(Rect.fromLTRB(0, fillTop, w, h * 0.85), glowPaint);
    canvas.restore();

    canvas.drawPath(bodyPath, stroke);

    if (fillFraction > 0) {
      final double pulseBoost = 0.08 * pulse;
      final centerGlow = Paint()
        ..color = accentColor.withOpacity(
            (0.22 + 0.32 * fillFraction + pulseBoost).clamp(0.0, 0.85))
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 13);
      canvas.drawCircle(Offset(cx, h * 0.55), w * (0.25 + 0.04 * pulse), centerGlow);
    }

    final basePath = Path()
      ..moveTo(cx - w * 0.24, h * 0.85)
      ..lineTo(cx + w * 0.24, h * 0.85)
      ..lineTo(cx + w * 0.30, h * 0.94)
      ..lineTo(cx - w * 0.30, h * 0.94)
      ..close();
    canvas.drawPath(basePath, stroke);
  }

  @override
  bool shouldRepaint(covariant _ProgressLanternPainter oldDelegate) {
    return oldDelegate.fillFraction != fillFraction ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.pulse != pulse;
  }
}

class _IslamicGeometryBgPainter extends CustomPainter {
  final Color color;
  final Color accentColor;
  final _FastingAtmosphere mood;

  const _IslamicGeometryBgPainter({
    required this.color,
    required this.accentColor,
    required this.mood,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    const step = 96.0;
    for (double y = step / 2; y < size.height; y += step) {
      for (double x = step / 2; x < size.width; x += step) {
        _drawEightPointStar(canvas, Offset(x, y), 24, paint);
      }
    }

    if (mood == _FastingAtmosphere.suhoor ||
        mood == _FastingAtmosphere.night ||
        mood == _FastingAtmosphere.sunset) {
      final starPaint = Paint()
        ..color = accentColor.withOpacity(0.28)
        ..style = PaintingStyle.fill;
      const starPts = [
        Offset(0.14, 0.08),
        Offset(0.28, 0.14),
        Offset(0.76, 0.07),
        Offset(0.88, 0.16),
        Offset(0.62, 0.12),
        Offset(0.18, 0.22),
      ];
      for (int i = 0; i < starPts.length; i++) {
        final p = starPts[i];
        canvas.drawCircle(
          Offset(size.width * p.dx, size.height * p.dy),
          i.isEven ? 2.1 : 1.4,
          starPaint,
        );
      }
      final moonCenter = Offset(size.width * 0.12, 54);
      final moonPaint = Paint()
        ..color = accentColor.withOpacity(0.18)
        ..style = PaintingStyle.fill;
      final outer = Path()
        ..addOval(Rect.fromCircle(center: moonCenter, radius: 22));
      final cutout = Path()
        ..addOval(Rect.fromCircle(
            center: moonCenter.translate(8, -5), radius: 19));
      final crescent = Path.combine(PathOperation.difference, outer, cutout);
      canvas.drawPath(crescent, moonPaint);
    } else {
      final sunGlow = Paint()
        ..color = accentColor.withOpacity(0.10)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 28);
      canvas.drawCircle(Offset(size.width * 0.15, 48), 42, sunGlow);
    }
  }

  void _drawEightPointStar(
    Canvas canvas,
    Offset center,
    double r,
    Paint paint,
  ) {
    final path = Path();
    for (int i = 0; i < 8; i++) {
      final angle = (i * math.pi / 4);
      final pt = Offset(
        center.dx + r * math.cos(angle),
        center.dy + r * math.sin(angle),
      );
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(math.pi / 4);
    canvas.drawRect(
      Rect.fromCenter(center: Offset.zero, width: r * 1.15, height: r * 1.15),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _IslamicGeometryBgPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.mood != mood ||
        oldDelegate.accentColor != accentColor;
  }
}
