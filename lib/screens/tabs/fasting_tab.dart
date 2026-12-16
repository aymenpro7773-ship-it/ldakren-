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

enum _RamadanTimePhase {
  suhoor,
  morning,
  day,
  sunset,
  night,
}

class _OttomanThemePalette {
  final Color pageTop;
  final Color pageBottom;
  final Color cardSurface;
  final Color tileSurface;
  final Color primaryAccent;
  final Color secondaryAccent;
  final Color textPrimary;
  final Color textSecondary;
  final Color shadowTint;
  final String phaseBadge;
  final String phaseTitle;
  final String phaseQuote;
  final IconData phaseIcon;
  final bool isDark;

  const _OttomanThemePalette({
    required this.pageTop,
    required this.pageBottom,
    required this.cardSurface,
    required this.tileSurface,
    required this.primaryAccent,
    required this.secondaryAccent,
    required this.textPrimary,
    required this.textSecondary,
    required this.shadowTint,
    required this.phaseBadge,
    required this.phaseTitle,
    required this.phaseQuote,
    required this.phaseIcon,
    required this.isDark,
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
  late final AnimationController _animCtrl;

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

  // نقاط وتوسيع منسدل منظم دون كسر بنية الدولة
  int _bonusPoints = 0;
  int _selectedJuz = 1;
  final Set<int> _completedJuzSet = {1};
  double _zakatWealthInput = 0;

  bool _expandJuzDrawer = false;
  bool _expandZakatDrawer = false;
  bool _expandRemindersDrawer = false;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3000),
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
      _selectedJuz = loaded.activeDay.clamp(1, 30);
      _loading = false;
    });
  }

  @override
  void dispose() {
    _animCtrl.dispose();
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

  int get _totalPoints =>
      (_state.todayStepsDone.length * 15) +
      (_state.completedDays.length * 25) +
      (_state.tasbihCount ~/ 10) +
      (_completedJuzSet.length * 20) +
      _bonusPoints;

  DateTime _dateTimeForTod(TimeOfDay tod, {int dayDelta = 0}) {
    final d = _now.add(Duration(days: dayDelta));
    return DateTime(d.year, d.month, d.day, tod.hour, tod.minute);
  }

  _RamadanTimePhase _resolvePhase() {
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
      return _RamadanTimePhase.suhoor;
    } else if (_now.isBefore(dhuhrDt)) {
      return _RamadanTimePhase.morning;
    } else if (_now.isBefore(preSunsetDt) &&
        _now.isBefore(maghribDt.subtract(const Duration(minutes: 45)))) {
      return _RamadanTimePhase.day;
    } else if (_now.isBefore(postIftarDt)) {
      return _RamadanTimePhase.sunset;
    } else {
      return _RamadanTimePhase.night;
    }
  }

  _OttomanThemePalette _resolveOttomanPalette(
    BuildContext context,
    _RamadanTimePhase phase,
  ) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final appPrimary = theme.colorScheme.primary;
    final appGold = isDark ? AppColors.darkGold : AppColors.warmGold;
    final baseBg = theme.scaffoldBackgroundColor;
    final baseCard = isDark ? AppColors.darkCard : AppColors.lightCard;
    final baseTile = isDark
        ? Color.alphaBlend(appPrimary.withOpacity(0.14), AppColors.darkCard)
        : Color.alphaBlend(appPrimary.withOpacity(0.08), AppColors.softEmerald);
    final textPri = isDark ? AppColors.darkText : AppColors.lightText;
    final textSec = isDark ? AppColors.darkSubtext : AppColors.lightSubtext;
    final nowStr = _format12(TimeOfDay.fromDateTime(_now));

    switch (phase) {
      case _RamadanTimePhase.suhoor:
        return _OttomanThemePalette(
          pageTop: baseBg,
          pageBottom: Color.alphaBlend(
            appPrimary.withOpacity(isDark ? 0.16 : 0.09),
            baseBg,
          ),
          cardSurface: baseCard,
          tileSurface: baseTile,
          primaryAccent: appPrimary,
          secondaryAccent: appGold,
          textPrimary: textPri,
          textSecondary: textSec,
          shadowTint: appPrimary,
          phaseBadge: 'سحور وأسحار • $nowStr',
          phaseTitle: 'نفحات السحور والاستغفار',
          phaseQuote: '«وَبِالْأَسْحَارِ هُمْ يَسْتَغْفِرُونَ»',
          phaseIcon: Icons.nights_stay_rounded,
          isDark: isDark,
        );
      case _RamadanTimePhase.morning:
        return _OttomanThemePalette(
          pageTop: baseBg,
          pageBottom: Color.alphaBlend(
            appPrimary.withOpacity(isDark ? 0.16 : 0.10),
            baseBg,
          ),
          cardSurface: baseCard,
          tileSurface: baseTile,
          primaryAccent: appPrimary,
          secondaryAccent: appGold,
          textPrimary: textPri,
          textSecondary: textSec,
          shadowTint: appPrimary,
          phaseBadge: 'إشراقة وشروق • $nowStr',
          phaseTitle: 'إشراقة الصباح وتلاوة الورد',
          phaseQuote: '«فَاذْكُرُونِي أَذْكُرْكُمْ وَاشْكُرُوا لِي»',
          phaseIcon: Icons.wb_twilight_rounded,
          isDark: isDark,
        );
      case _RamadanTimePhase.day:
        return _OttomanThemePalette(
          pageTop: baseBg,
          pageBottom: Color.alphaBlend(
            appGold.withOpacity(isDark ? 0.14 : 0.08),
            baseBg,
          ),
          cardSurface: baseCard,
          tileSurface: baseTile,
          primaryAccent: appPrimary,
          secondaryAccent: appGold,
          textPrimary: textPri,
          textSecondary: textSec,
          shadowTint: appGold,
          phaseBadge: 'سكينة النهار • $nowStr',
          phaseTitle: 'وقار الصائم وطمأنينة القلب',
          phaseQuote: '«أَلَا بِذِكْرِ اللَّهِ تَطْمَئِنُّ الْقُلُوبُ»',
          phaseIcon: Icons.wb_sunny_rounded,
          isDark: isDark,
        );
      case _RamadanTimePhase.sunset:
        return _OttomanThemePalette(
          pageTop: baseBg,
          pageBottom: Color.alphaBlend(
            appGold.withOpacity(isDark ? 0.20 : 0.12),
            baseBg,
          ),
          cardSurface: baseCard,
          tileSurface: baseTile,
          primaryAccent: appGold,
          secondaryAccent: appPrimary,
          textPrimary: textPri,
          textSecondary: textSec,
          shadowTint: appGold,
          phaseBadge: 'غروب وإفطار • $nowStr',
          phaseTitle: 'موائد الرحمة ولحظات الإفطار',
          phaseQuote: '«ذَهَبَ الظَّمَأُ وَابْتَلَّتِ الْعُرُوقُ وَثَبَتَ الْأَجْرُ»',
          phaseIcon: Icons.auto_awesome_rounded,
          isDark: isDark,
        );
      case _RamadanTimePhase.night:
        return _OttomanThemePalette(
          pageTop: baseBg,
          pageBottom: Color.alphaBlend(
            appPrimary.withOpacity(isDark ? 0.18 : 0.09),
            baseBg,
          ),
          cardSurface: baseCard,
          tileSurface: baseTile,
          primaryAccent: appPrimary,
          secondaryAccent: appGold,
          textPrimary: textPri,
          textSecondary: textSec,
          shadowTint: appPrimary,
          phaseBadge: 'ليل وقيام • $nowStr',
          phaseTitle: 'أنوار الليل والذكر والقيام',
          phaseQuote: '«وَمِنَ اللَّيْلِ فَتَهَجَّدْ بِهِ نَافِلَةً لَّكَ»',
          phaseIcon: Icons.bedtime_rounded,
          isDark: isDark,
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

  void _openZenTasbihOverlay(_OttomanThemePalette palette) {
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
              backgroundColor: AppColors.darkBg,
              appBar: AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                foregroundColor: Colors.white,
                title: Text(
                  'السبحة — وضع التركيز',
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
                        dropdownColor: AppColors.darkCard,
                        underline: const SizedBox.shrink(),
                        style: _font(
                          14,
                          weight: FontWeight.bold,
                          color: palette.secondaryAccent,
                        ),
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
                        width: 224,
                        height: 224,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox(
                              width: 212,
                              height: 212,
                              child: CircularProgressIndicator(
                                value: progress == 0 && _state.tasbihCount > 0
                                    ? 1.0
                                    : progress,
                                strokeWidth: 8,
                                backgroundColor: Colors.white12,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  palette.primaryAccent,
                                ),
                              ),
                            ),
                            Container(
                              width: 176,
                              height: 176,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    Color.alphaBlend(
                                      palette.primaryAccent.withOpacity(0.28),
                                      AppColors.darkCard,
                                    ),
                                    AppColors.darkCard,
                                  ],
                                ),
                                border: Border.all(
                                  color: palette.secondaryAccent
                                      .withOpacity(0.75),
                                  width: 2,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color:
                                        palette.primaryAccent.withOpacity(0.32),
                                    blurRadius: 24,
                                    offset: const Offset(0, 10),
                                  ),
                                ],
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
                                      12,
                                      color: palette.secondaryAccent,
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
                          color: Colors.white,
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
        '${dir.path}/azkari_day_${_state.activeDay}.png',
      );
      await file.writeAsBytes(byteData.buffer.asUint8List());
      await Share.shareXFiles(
        [XFile(file.path)],
        text:
            'تقبّل الله طاعاتنا • اليوم ${_state.activeDay} • ${_hijri.fullArabic} • $_totalPoints نقطة',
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

  /// بطاقة ثلاثية الأبعاد بظلال ناعمة وإطار يتبع سمة التطبيق
  Widget _build3DCard({
    required _OttomanThemePalette palette,
    required Widget child,
    bool highlightGold = false,
    EdgeInsetsGeometry padding = const EdgeInsets.all(14),
  }) {
    final borderCol = highlightGold
        ? palette.secondaryAccent.withOpacity(0.58)
        : palette.primaryAccent.withOpacity(palette.isDark ? 0.30 : 0.22);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeInOut,
      padding: padding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            palette.cardSurface,
            Color.alphaBlend(
              palette.primaryAccent.withOpacity(palette.isDark ? 0.08 : 0.035),
              palette.cardSurface,
            ),
          ],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: borderCol, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: palette.shadowTint.withOpacity(palette.isDark ? 0.25 : 0.11),
            blurRadius: 16,
            offset: const Offset(0, 7),
          ),
          BoxShadow(
            color: palette.isDark
                ? Colors.black.withOpacity(0.42)
                : Colors.black.withOpacity(0.05),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }

  /// مربع بارز بعمق 3D للعدّادات والمواقيت والخطوات
  Widget _build3DTileBox({
    required _OttomanThemePalette palette,
    required Widget child,
    bool active = false,
    EdgeInsetsGeometry padding =
        const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      padding: padding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: active
              ? [
                  palette.primaryAccent.withOpacity(palette.isDark ? 0.28 : 0.17),
                  palette.primaryAccent.withOpacity(palette.isDark ? 0.13 : 0.08),
                ]
              : [
                  palette.tileSurface,
                  palette.cardSurface,
                ],
        ),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(
          color: active
              ? palette.secondaryAccent.withOpacity(0.78)
              : palette.primaryAccent.withOpacity(palette.isDark ? 0.22 : 0.16),
          width: active ? 1.3 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(palette.isDark ? 0.28 : 0.06),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }

  /// زر ورد هادئ بهت بلون السمة وينور ويضيء عند الضغط
  Widget _buildSoftGlowWirdButton({
    required _OttomanThemePalette palette,
    required String title,
    required String subtitle,
    required IconData icon,
    required bool checked,
    required VoidCallback onTap,
  }) {
    final softBase = Color.alphaBlend(
      palette.primaryAccent.withOpacity(palette.isDark ? 0.15 : 0.09),
      palette.cardSurface,
    );
    final glowColor = checked ? palette.secondaryAccent : palette.primaryAccent;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(15),
          splashColor: glowColor.withOpacity(0.38),
          highlightColor: glowColor.withOpacity(0.24),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topRight,
                end: Alignment.bottomLeft,
                colors: checked
                    ? [
                        Color.alphaBlend(
                          glowColor.withOpacity(palette.isDark ? 0.30 : 0.19),
                          softBase,
                        ),
                        softBase,
                      ]
                    : [
                        softBase,
                        palette.cardSurface,
                      ],
              ),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(
                color: checked
                    ? glowColor.withOpacity(0.88)
                    : palette.primaryAccent.withOpacity(0.25),
                width: checked ? 1.4 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: glowColor.withOpacity(checked ? 0.28 : 0.08),
                  blurRadius: checked ? 12 : 5,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: glowColor.withOpacity(checked ? 0.25 : 0.12),
                    border: Border.all(
                      color: glowColor.withOpacity(checked ? 0.75 : 0.3),
                    ),
                  ),
                  child: Icon(
                    checked ? Icons.check_circle_rounded : icon,
                    color: checked ? glowColor : palette.primaryAccent,
                    size: 19,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: _font(
                          13,
                          weight: FontWeight.bold,
                          color: palette.textPrimary,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: _font(
                          11,
                          color: palette.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: glowColor.withOpacity(0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '+15 نقطة',
                    style: _font(
                      10.5,
                      weight: FontWeight.bold,
                      color: glowColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// قسم منسدل مرتب يفتح ويغلق بسلاسة
  Widget _buildCollapsibleDrawerCard({
    required _OttomanThemePalette palette,
    required String title,
    required String badgeText,
    required IconData icon,
    required bool expanded,
    required VoidCallback onToggle,
    required Widget child,
  }) {
    return _build3DCard(
      palette: palette,
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Row(
                children: [
                  Icon(icon, color: palette.secondaryAccent, size: 21),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: _font(
                        14,
                        weight: FontWeight.bold,
                        color: palette.textPrimary,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                      color: palette.primaryAccent.withOpacity(0.15),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: palette.primaryAccent.withOpacity(0.35),
                      ),
                    ),
                    child: Text(
                      badgeText,
                      style: _font(
                        11,
                        weight: FontWeight.bold,
                        color: palette.primaryAccent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Icon(
                    expanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    color: palette.textSecondary,
                  ),
                ],
              ),
            ),
          ),
          AnimatedCrossFade(
            firstChild: const SizedBox.shrink(),
            secondChild: Padding(
              padding: const EdgeInsets.only(top: 12),
              child: child,
            ),
            crossFadeState: expanded
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 220),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final phase = _resolvePhase();
    final palette = _resolveOttomanPalette(context, phase);
    final countdown = _countdownInfo();
    final buttonFg = palette.primaryAccent.computeLuminance() > 0.45
        ? Colors.black87
        : Colors.white;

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

    final double zakatDue =
        _zakatWealthInput > 0 ? (_zakatWealthInput * 0.025) : 0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 600),
      curve: Curves.easeInOut,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [palette.pageTop, palette.pageBottom],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _animCtrl,
                builder: (_, __) => CustomPaint(
                  painter: _OttomanHeritageBackdropPainter(
                    primary: palette.primaryAccent,
                    gold: palette.secondaryAccent,
                    phase: phase,
                    isDark: palette.isDark,
                    pulse: _animCtrl.value,
                  ),
                ),
              ),
            ),
          ),
          ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
            children: [
              // ==================== 1. بطاقة مشهد الوقت الرمضانية العلوية ====================
              _build3DCard(
                palette: palette,
                highlightGold: true,
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox(
                        height: 132,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            AnimatedBuilder(
                              animation: _animCtrl,
                              builder: (_, __) => CustomPaint(
                                painter: _RamadanPhaseScenePainter(
                                  phase: phase,
                                  primary: palette.primaryAccent,
                                  gold: palette.secondaryAccent,
                                  pulse: _animCtrl.value,
                                ),
                              ),
                            ),
                            Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Colors.black.withOpacity(0.18),
                                    Colors.black.withOpacity(0.68),
                                  ],
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 9, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withOpacity(0.45),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: palette.secondaryAccent
                                                .withOpacity(0.7),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(palette.phaseIcon,
                                                size: 14,
                                                color: palette.secondaryAccent),
                                            const SizedBox(width: 5),
                                            Text(
                                              palette.phaseBadge,
                                              style: _font(
                                                10.5,
                                                weight: FontWeight.bold,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      const Spacer(),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 9, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withOpacity(0.45),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: palette.secondaryAccent
                                                .withOpacity(0.7),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(Icons.stars_rounded,
                                                size: 14,
                                                color: palette.secondaryAccent),
                                            const SizedBox(width: 4),
                                            Text(
                                              '$_totalPoints نقطة',
                                              style: _font(
                                                11,
                                                weight: FontWeight.bold,
                                                color: Colors.white,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                  Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _state.ramadanActive
                                            ? '${palette.phaseTitle} • اليوم ${_state.activeDay} (${_hijri.fullArabic})'
                                            : palette.phaseTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: _font(
                                          13.5,
                                          weight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        palette.phaseQuote,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: _font(
                                          11.5,
                                          color: Colors.white.withOpacity(0.9),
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
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: palette.primaryAccent,
                              foregroundColor: buttonFg,
                              elevation: 3,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(13),
                              ),
                            ),
                            onPressed: () => _save(
                              _state.copyWith(
                                ramadanActive: true,
                                promptDismissed: true,
                              ),
                            ),
                            icon: Icon(
                              _state.ramadanActive
                                  ? Icons.check_circle_rounded
                                  : Icons.check_circle_outline,
                              size: 17,
                            ),
                            label: Text(
                              _state.ramadanActive
                                  ? 'وضع الصيام مفعّل'
                                  : 'تفعيل وضع الصيام',
                              style: _font(
                                12,
                                weight: FontWeight.bold,
                                color: buttonFg,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.textSecondary,
                            side: BorderSide(
                              color: palette.textSecondary.withOpacity(0.35),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(13),
                            ),
                          ),
                          onPressed: _archiveTabWithConfirm,
                          child: Text(
                            'أرشفة القسم',
                            style: _font(12, color: palette.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ==================== 2. العد التنازلي + الإمساك والفطور + الفانوس الواقعي ====================
              _build3DCard(
                palette: palette,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                countdown.targetLabel,
                                style:
                                    _font(12, color: palette.textSecondary),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: palette.tileSurface,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: palette.secondaryAccent
                                        .withOpacity(0.45),
                                  ),
                                ),
                                child: Text(
                                  _formatCountdown(countdown.remaining),
                                  style: _font(
                                    28,
                                    weight: FontWeight.bold,
                                    color: palette.textPrimary,
                                    height: 1.15,
                                  ).copyWith(
                                    fontFeatures: const [
                                      ui.FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              _build3DTileBox(
                                palette: palette,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 8),
                                child: Column(
                                  children: [
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('الإمساك',
                                            style: _font(11,
                                                color: palette.textSecondary)),
                                        Text(_format12(imsakTod),
                                            style: _font(11.5,
                                                weight: FontWeight.bold,
                                                color: palette.textPrimary)),
                                      ],
                                    ),
                                    const Divider(height: 10),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('الفجر',
                                            style: _font(11,
                                                color: palette.textSecondary)),
                                        Text(_format12(fajrTod),
                                            style: _font(11.5,
                                                weight: FontWeight.bold,
                                                color: palette.textPrimary)),
                                      ],
                                    ),
                                    const Divider(height: 10),
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Text('المغرب (الإفطار)',
                                            style: _font(11,
                                                weight: FontWeight.bold,
                                                color:
                                                    palette.secondaryAccent)),
                                        Text(_format12(maghribTod),
                                            style: _font(11.5,
                                                weight: FontWeight.bold,
                                                color:
                                                    palette.secondaryAccent)),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        AnimatedBuilder(
                          animation: _animCtrl,
                          builder: (context, _) {
                            return _build3DTileBox(
                              palette: palette,
                              padding: const EdgeInsets.all(8),
                              child: Column(
                                children: [
                                  SizedBox(
                                    width: 84,
                                    height: 120,
                                    child: CustomPaint(
                                      painter: _Realistic4KLanternPainter(
                                        progress: stepFraction,
                                        primary: palette.primaryAccent,
                                        gold: palette.secondaryAccent,
                                        pulse: _animCtrl.value,
                                        isDark: palette.isDark,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    stepFraction >= 1.0
                                        ? 'مكتمل'
                                        : '${(stepFraction * 100).round()}%',
                                    style: _font(
                                      11.5,
                                      weight: FontWeight.bold,
                                      color: palette.secondaryAccent,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: countdown.dayProgress,
                        minHeight: 7,
                        backgroundColor:
                            palette.textPrimary.withOpacity(0.08),
                        valueColor: AlwaysStoppedAnimation<Color>(
                            palette.primaryAccent),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: palette.primaryAccent,
                        foregroundColor: buttonFg,
                        elevation: 4,
                        shadowColor: palette.primaryAccent.withOpacity(0.35),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => widget
                          .onOpenAdhkarSection(countdown.adhkarSectionIndex),
                      icon: Icon(countdown.ctaIcon, size: 19),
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

              // ==================== 3. الختمة وأزرار الورد (بهتة بلون السمة وتنور عند الضغط) ====================
              _build3DCard(
                palette: palette,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.auto_stories_rounded,
                            color: palette.secondaryAccent, size: 21),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'الختمة اليومية — اليوم ${_state.activeDay}',
                            style: _font(
                              15,
                              weight: FontWeight.bold,
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: palette.primaryAccent.withOpacity(0.16),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: palette.primaryAccent.withOpacity(0.35),
                            ),
                          ),
                          child: Text(
                            '${_state.completedDays.length} / 30 يوم',
                            style: _font(
                              11.5,
                              weight: FontWeight.bold,
                              color: palette.primaryAccent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 46,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: 30,
                        separatorBuilder: (_, __) => const SizedBox(width: 7),
                        itemBuilder: (_, idx) {
                          final day = idx + 1;
                          final selected = _state.activeDay == day;
                          final done = _state.completedDays.contains(day);
                          final isTen = day >= 21;
                          return InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () =>
                                _save(_state.copyWith(activeDay: day)),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: 46,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: selected
                                      ? [
                                          palette.primaryAccent,
                                          palette.primaryAccent.withOpacity(0.8),
                                        ]
                                      : [
                                          palette.tileSurface,
                                          palette.cardSurface,
                                        ],
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: selected
                                      ? palette.secondaryAccent
                                      : (isTen
                                          ? palette.secondaryAccent
                                              .withOpacity(0.6)
                                          : palette.primaryAccent
                                              .withOpacity(0.2)),
                                  width: selected ? 1.5 : 1.0,
                                ),
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    '$day',
                                    style: _font(
                                      13,
                                      weight: FontWeight.bold,
                                      height: 1.1,
                                      color: selected
                                          ? buttonFg
                                          : (done
                                              ? palette.primaryAccent
                                              : palette.textPrimary),
                                    ),
                                  ),
                                  if (done && !selected)
                                    Container(
                                      margin: const EdgeInsets.only(top: 2),
                                      width: 5,
                                      height: 5,
                                      decoration: BoxDecoration(
                                        color: palette.secondaryAccent,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (_state.activeDay >= 21) ...[
                      const SizedBox(height: 10),
                      _build3DTileBox(
                        palette: palette,
                        active: true,
                        child: Text(
                          'العشر الأواخر • ليلة ${_state.activeDay}: اللَّهُمَّ إِنَّكَ عَفُوٌّ تُحِبُّ الْعَفْوَ فَاعْفُ عَنِّي',
                          textAlign: TextAlign.center,
                          style: _font(
                            12.5,
                            weight: FontWeight.bold,
                            color: palette.secondaryAccent,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    for (final step in FastingService.dailySteps)
                      _buildSoftGlowWirdButton(
                        palette: palette,
                        title: step.title,
                        subtitle: step.subtitle,
                        icon: step.icon,
                        checked: _state.todayStepsDone.contains(step.id),
                        onTap: () => _toggleStep(step.id),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ==================== 4. السبحة ====================
              _build3DCard(
                palette: palette,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.fingerprint_rounded,
                            color: palette.secondaryAccent, size: 21),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'السبحة (${_state.tasbihCount} / ${_state.tasbihTarget})',
                            style: _font(
                              14.5,
                              weight: FontWeight.bold,
                              color: palette.textPrimary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          decoration: BoxDecoration(
                            color: palette.tileSurface,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: DropdownButton<int>(
                            value: const [33, 100, 300, 1000]
                                    .contains(_state.tasbihTarget)
                                ? _state.tasbihTarget
                                : 100,
                            underline: const SizedBox.shrink(),
                            dropdownColor: palette.cardSurface,
                            style: _font(
                              12,
                              weight: FontWeight.bold,
                              color: palette.secondaryAccent,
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
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 36,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: FastingService.tasbihPhrases.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 6),
                        itemBuilder: (_, idx) {
                          final ph = FastingService.tasbihPhrases[idx];
                          final sel = ph == _state.tasbihPhrase;
                          return ChoiceChip(
                            label: Text(
                              ph,
                              style: _font(
                                11,
                                color: sel ? buttonFg : palette.textSecondary,
                              ),
                            ),
                            selected: sel,
                            selectedColor: palette.primaryAccent,
                            backgroundColor: palette.tileSurface,
                            side: BorderSide(
                              color: sel
                                  ? palette.secondaryAccent
                                  : palette.primaryAccent.withOpacity(0.2),
                            ),
                            onSelected: (_) =>
                                _save(_state.copyWith(tasbihPhrase: ph)),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: tasbihFrac,
                        minHeight: 6,
                        backgroundColor:
                            palette.textPrimary.withOpacity(0.08),
                        valueColor: AlwaysStoppedAnimation<Color>(
                            palette.secondaryAccent),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: palette.primaryAccent,
                        foregroundColor: buttonFg,
                        elevation: 4,
                        shadowColor: palette.primaryAccent.withOpacity(0.35),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      onPressed: _incrementFastingTasbih,
                      icon: const Icon(Icons.touch_app_rounded, size: 18),
                      label: Text(
                        'تسبيح (+1)',
                        style: _font(
                          13,
                          weight: FontWeight.bold,
                          color: buttonFg,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.secondaryAccent,
                        side: BorderSide(
                          color: palette.secondaryAccent.withOpacity(0.6),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      onPressed: () => _openZenTasbihOverlay(palette),
                      icon: const Icon(Icons.center_focus_strong, size: 18),
                      label: Text(
                        'تركيز هادئ',
                        style: _font(
                          12,
                          weight: FontWeight.bold,
                          color: palette.secondaryAccent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ==================== 5. قوائم منسدلة إضافية: أجزاء القراءة، الزكاة، التنبيهات ====================
              _buildCollapsibleDrawerCard(
                palette: palette,
                title: 'أجزاء القراءة والختمة — الجزء $_selectedJuz',
                badgeText: '${_completedJuzSet.length} / 30',
                icon: Icons.menu_book_rounded,
                expanded: _expandJuzDrawer,
                onToggle: () =>
                    setState(() => _expandJuzDrawer = !_expandJuzDrawer),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: 30,
                        separatorBuilder: (_, __) => const SizedBox(width: 6),
                        itemBuilder: (_, i) {
                          final juz = i + 1;
                          final sel = _selectedJuz == juz;
                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => setState(() => _selectedJuz = juz),
                            child: Container(
                              width: 42,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: sel
                                    ? palette.primaryAccent
                                    : palette.tileSurface,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: sel
                                      ? palette.secondaryAccent
                                      : palette.primaryAccent.withOpacity(0.25),
                                ),
                              ),
                              child: Text(
                                '$juz',
                                style: _font(
                                  12.5,
                                  weight: FontWeight.bold,
                                  color:
                                      sel ? buttonFg : palette.textPrimary,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    _buildSoftGlowWirdButton(
                      palette: palette,
                      title: 'إتمام قراءة الجزء $_selectedJuz',
                      subtitle: 'إضافة ٢٠ نقطة لإنجاز الجزء',
                      icon: Icons.bookmark_added_rounded,
                      checked: _completedJuzSet.contains(_selectedJuz),
                      onTap: () {
                        setState(() {
                          if (_completedJuzSet.contains(_selectedJuz)) {
                            _completedJuzSet.remove(_selectedJuz);
                          } else {
                            _completedJuzSet.add(_selectedJuz);
                            _bonusPoints += 5;
                          }
                        });
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              _buildCollapsibleDrawerCard(
                palette: palette,
                title: 'حاسبة الزكاة والصدقة',
                badgeText: '٢.٥٪',
                icon: Icons.volunteer_activism_rounded,
                expanded: _expandZakatDrawer,
                onToggle: () =>
                    setState(() => _expandZakatDrawer = !_expandZakatDrawer),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      style: _font(13, color: palette.textPrimary),
                      decoration: InputDecoration(
                        labelText: 'أدخل إجمالي المال الخاضع للزكاة',
                        labelStyle: _font(12, color: palette.textSecondary),
                        filled: true,
                        fillColor: palette.tileSurface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onChanged: (v) {
                        final n = double.tryParse(v.trim()) ?? 0;
                        setState(() => _zakatWealthInput = n < 0 ? 0 : n);
                      },
                    ),
                    const SizedBox(height: 10),
                    _build3DTileBox(
                      palette: palette,
                      active: zakatDue > 0,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'مقدار الزكاة التقديري:',
                            style: _font(12.5,
                                weight: FontWeight.bold,
                                color: palette.textPrimary),
                          ),
                          Text(
                            zakatDue.toStringAsFixed(2),
                            style: _font(14,
                                weight: FontWeight.bold,
                                color: palette.secondaryAccent),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              _buildCollapsibleDrawerCard(
                palette: palette,
                title: 'تنبيهات السحور والقيام والاستماع',
                badgeText: 'مخصص',
                icon: Icons.notifications_paused_rounded,
                expanded: _expandRemindersDrawer,
                onToggle: () => setState(
                    () => _expandRemindersDrawer = !_expandRemindersDrawer),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _build3DTileBox(
                      palette: palette,
                      active: _state.suhoorReminderEnabled,
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        activeColor: palette.primaryAccent,
                        title: Text(
                          'تنبيه السحور قبل الفجر (${_format12(suhoorTod)})',
                          style: _font(13,
                              weight: FontWeight.bold,
                              color: palette.textPrimary),
                        ),
                        subtitle: Text(
                          'قبل أذان الفجر بـ ${_state.suhoorMinutesBeforeFajr} دقيقة',
                          style: _font(11, color: palette.textSecondary),
                        ),
                        value: _state.suhoorReminderEnabled,
                        onChanged: (v) => _save(
                          _state.copyWith(suhoorReminderEnabled: v),
                          syncAlarms: true,
                        ),
                      ),
                    ),
                    if (_state.suhoorReminderEnabled) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [20, 35, 45, 60].map((m) {
                          final sel = _state.suhoorMinutesBeforeFajr == m;
                          return ChoiceChip(
                            label: Text('قبل $m د', style: _font(11.5)),
                            selected: sel,
                            selectedColor: palette.primaryAccent,
                            onSelected: (_) => _save(
                              _state.copyWith(suhoorMinutesBeforeFajr: m),
                              syncAlarms: true,
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 8),
                    _build3DTileBox(
                      palette: palette,
                      active: _state.qiyamReminderEnabled,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            activeColor: palette.primaryAccent,
                            title: Text(
                              'تذكير الوتر وقيام الليل (${_format12(_state.qiyamTime)})',
                              style: _font(13,
                                  weight: FontWeight.bold,
                                  color: palette.textPrimary),
                            ),
                            value: _state.qiyamReminderEnabled,
                            onChanged: (v) => _save(
                              _state.copyWith(qiyamReminderEnabled: v),
                              syncAlarms: true,
                            ),
                          ),
                          if (_state.qiyamReminderEnabled)
                            OutlinedButton.icon(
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
                                  color: palette.secondaryAccent, size: 17),
                              label: Text(
                                'تغيير وقت القيام (${_format12(_state.qiyamTime)})',
                                style: _font(12,
                                    color: palette.secondaryAccent),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    _build3DTileBox(
                      palette: palette,
                      active: _state.iftarDuaReminderEnabled,
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        activeColor: palette.primaryAccent,
                        title: Text(
                          'تنبيه لطيف قبل الإفطار بـ ١٠ دقائق',
                          style: _font(13,
                              weight: FontWeight.bold,
                              color: palette.textPrimary),
                        ),
                        value: _state.iftarDuaReminderEnabled,
                        onChanged: (v) => _save(
                          _state.copyWith(iftarDuaReminderEnabled: v),
                          syncAlarms: true,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    for (final track in FastingService.audioTracks)
                      Builder(
                        builder: (_) {
                          final isThis = _audioSession?.id == track.id;
                          final isPlaying =
                              isThis && _audioSession?.isPlaying == true;
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _build3DTileBox(
                              palette: palette,
                              active: isThis,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Row(
                                children: [
                                  IconButton(
                                    icon: Icon(
                                      isPlaying
                                          ? Icons.pause_circle_filled_rounded
                                          : Icons.play_circle_fill_rounded,
                                      color: palette.primaryAccent,
                                      size: 32,
                                    ),
                                    onPressed: () async {
                                      if (isThis) {
                                        await NotificationService
                                            .pauseOrResumeAudioTrack();
                                      } else {
                                        await NotificationService
                                            .playAudioTrack(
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
                                            12.5,
                                            weight: FontWeight.bold,
                                            color: palette.textPrimary,
                                          ),
                                        ),
                                        Text(
                                          track.subtitle,
                                          style: _font(
                                            11,
                                            color: palette.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (isThis)
                                    IconButton(
                                      icon: Icon(Icons.stop_rounded,
                                          color: palette.textSecondary),
                                      onPressed: () => NotificationService
                                          .stopAudioTrack(),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ==================== 6. بطاقة المشاركة ====================
              RepaintBoundary(
                key: _shareCardKey,
                child: Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [
                        palette.cardSurface,
                        palette.tileSurface,
                        palette.primaryAccent.withOpacity(0.16),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(
                      color: palette.secondaryAccent.withOpacity(0.65),
                      width: 1.4,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: palette.shadowTint
                            .withOpacity(palette.isDark ? 0.30 : 0.14),
                        blurRadius: 18,
                        offset: const Offset(0, 8),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      Text(
                        '۞ ☾ ۞',
                        style: TextStyle(
                          color: palette.secondaryAccent,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'اليوم ${_state.activeDay} • ${_hijri.fullArabic}',
                        style: _font(
                          12.5,
                          weight: FontWeight.bold,
                          color: palette.secondaryAccent,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        FastingService.duaForDay(_state.activeDay),
                        textAlign: TextAlign.center,
                        style: _font(
                          14.5,
                          weight: FontWeight.bold,
                          color: palette.textPrimary,
                          height: 1.65,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'النقاط: $_totalPoints • الورد: ${_state.todayStepsDone.length} / ${FastingService.dailySteps.length}',
                        style: _font(11, color: palette.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: palette.secondaryAccent,
                  padding: const EdgeInsets.symmetric(vertical: 11.5),
                  side: BorderSide(
                      color: palette.secondaryAccent.withOpacity(0.55)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                ),
                onPressed: _sharingCard ? null : _shareArtCard,
                icon: Icon(
                  _sharingCard
                      ? Icons.hourglass_top_rounded
                      : Icons.share_rounded,
                  size: 18,
                ),
                label: Text(
                  _sharingCard
                      ? 'جاري تجهيز البطاقة...'
                      : 'مشاركة بطاقة اليوم كصورة',
                  style: _font(
                    13,
                    weight: FontWeight.bold,
                    color: palette.secondaryAccent,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// مشهد مصوّر رمضاني متغير بحسب الوقت (سحور، شروق، نهار، غروب، ليل)
class _RamadanPhaseScenePainter extends CustomPainter {
  final _RamadanTimePhase phase;
  final Color primary;
  final Color gold;
  final double pulse;

  const _RamadanPhaseScenePainter({
    required this.phase,
    required this.primary,
    required this.gold,
    required this.pulse,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final skyColors = switch (phase) {
      _RamadanTimePhase.suhoor => [
          const Color(0xFF0D1628),
          Color.alphaBlend(primary.withOpacity(0.45), const Color(0xFF1A2844)),
          gold.withOpacity(0.25),
        ],
      _RamadanTimePhase.morning => [
          Color.alphaBlend(primary.withOpacity(0.55), const Color(0xFF1B3A4B)),
          gold.withOpacity(0.45),
          const Color(0xFFF5D08A).withOpacity(0.35),
        ],
      _RamadanTimePhase.day => [
          Color.alphaBlend(primary.withOpacity(0.48), const Color(0xFF1F4E5F)),
          Color.alphaBlend(gold.withOpacity(0.25), const Color(0xFF3A7D8C)),
          gold.withOpacity(0.20),
        ],
      _RamadanTimePhase.sunset => [
          const Color(0xFF2B193D),
          gold.withOpacity(0.65),
          const Color(0xFFE07A5F).withOpacity(0.55),
        ],
      _RamadanTimePhase.night => [
          const Color(0xFF09101D),
          Color.alphaBlend(primary.withOpacity(0.42), const Color(0xFF132238)),
          gold.withOpacity(0.22),
        ],
    };

    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: skyColors,
        ).createShader(Rect.fromLTWH(0, 0, w, h)),
    );

    // قرص الشمس أو الهلال بحسب الفترة
    final orbPos = switch (phase) {
      _RamadanTimePhase.suhoor => Offset(w * 0.22, h * 0.34),
      _RamadanTimePhase.morning => Offset(w * 0.25, h * 0.62),
      _RamadanTimePhase.day => Offset(w * 0.25, h * 0.28),
      _RamadanTimePhase.sunset => Offset(w * 0.24, h * 0.72),
      _RamadanTimePhase.night => Offset(w * 0.22, h * 0.32),
    };

    final isMoon =
        phase == _RamadanTimePhase.suhoor || phase == _RamadanTimePhase.night;
    if (isMoon) {
      final moonPaint = Paint()
        ..color = gold.withOpacity(0.82 + 0.1 * pulse);
      final outer = Path()
        ..addOval(Rect.fromCircle(center: orbPos, radius: 18));
      final inner = Path()
        ..addOval(Rect.fromCircle(center: orbPos.translate(6, -3), radius: 15));
      canvas.drawPath(
        Path.combine(PathOperation.difference, outer, inner),
        moonPaint,
      );
    } else {
      canvas.drawCircle(
        orbPos,
        22 + 2 * pulse,
        Paint()
          ..shader = RadialGradient(
            colors: [
              Colors.white.withOpacity(0.85),
              gold.withOpacity(0.65),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: orbPos, radius: 34)),
      );
    }

    // أفق مسجد وقبة رمضانية صامتة
    final horizonPaint = Paint()
      ..color = Colors.black.withOpacity(0.42)
      ..style = PaintingStyle.fill;

    final domeCenter = Offset(w * 0.76, h * 0.76);
    final domePath = Path()
      ..moveTo(domeCenter.dx - 44, h)
      ..lineTo(domeCenter.dx - 44, domeCenter.dy)
      ..quadraticBezierTo(
        domeCenter.dx,
        domeCenter.dy - 36,
        domeCenter.dx + 44,
        domeCenter.dy,
      )
      ..lineTo(domeCenter.dx + 44, h)
      ..close();
    canvas.drawPath(domePath, horizonPaint);
    canvas.drawRect(Rect.fromLTWH(0, h * 0.86, w, h * 0.14), horizonPaint);
  }

  @override
  bool shouldRepaint(covariant _RamadanPhaseScenePainter oldDelegate) {
    return oldDelegate.phase != phase ||
        oldDelegate.primary != primary ||
        oldDelegate.gold != gold ||
        oldDelegate.pulse != pulse;
  }
}

/// فانوس شبه واقعي متعدد الطبقات والتدرجات والانعكاسات الضوئية
class _Realistic4KLanternPainter extends CustomPainter {
  final double progress;
  final Color primary;
  final Color gold;
  final double pulse;
  final bool isDark;

  const _Realistic4KLanternPainter({
    required this.progress,
    required this.primary,
    required this.gold,
    required this.pulse,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;

    final glowRadius = w * (0.34 + 0.05 * pulse);
    final auraPaint = Paint()
      ..shader = RadialGradient(
        colors: [
          gold.withOpacity(
              (0.28 + 0.22 * progress + 0.08 * pulse).clamp(0, 0.58)),
          primary.withOpacity(0.12),
          Colors.transparent,
        ],
      ).createShader(
          Rect.fromCircle(center: Offset(cx, h * 0.54), radius: glowRadius));
    canvas.drawCircle(Offset(cx, h * 0.54), glowRadius, auraPaint);

    final metalShader = LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: [
        gold.withOpacity(0.65),
        Colors.white.withOpacity(0.85),
        gold.withOpacity(0.95),
        primary.withOpacity(0.75),
      ],
    ).createShader(Rect.fromLTWH(0, 0, w, h));

    final metalStroke = Paint()
      ..shader = metalShader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final metalFill = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          gold.withOpacity(0.85),
          primary.withOpacity(0.72),
        ],
      ).createShader(Rect.fromLTWH(0, 0, w, h));

    canvas.drawLine(Offset(cx, 0), Offset(cx, h * 0.06), metalStroke);
    canvas.drawCircle(Offset(cx, h * 0.085), w * 0.055, metalStroke);

    final crown = Path()
      ..moveTo(cx - w * 0.22, h * 0.22)
      ..quadraticBezierTo(cx, h * 0.10, cx + w * 0.22, h * 0.22)
      ..close();
    canvas.drawPath(crown, metalFill);
    canvas.drawPath(crown, metalStroke);

    final lanternBody = Path()
      ..moveTo(cx - w * 0.24, h * 0.23)
      ..lineTo(cx + w * 0.24, h * 0.23)
      ..lineTo(cx + w * 0.34, h * 0.52)
      ..lineTo(cx + w * 0.21, h * 0.82)
      ..lineTo(cx - w * 0.21, h * 0.82)
      ..lineTo(cx - w * 0.34, h * 0.52)
      ..close();

    canvas.save();
    canvas.clipPath(lanternBody);

    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()
        ..color = isDark
            ? Colors.black.withOpacity(0.35)
            : Colors.white.withOpacity(0.45),
    );

    final safeP = progress.clamp(0.06, 1.0);
    final litTop = h * 0.82 - (h * 0.59 * safeP);
    canvas.drawRect(
      Rect.fromLTWH(0, litTop, w, h * 0.82 - litTop),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: [
            gold.withOpacity(0.95),
            Colors.amber.withOpacity(0.75),
            primary.withOpacity(0.35),
          ],
        ).createShader(Rect.fromLTWH(0, litTop, w, h * 0.82 - litTop)),
    );

    canvas.drawCircle(
      Offset(cx, h * 0.52),
      w * (0.11 + 0.025 * pulse),
      Paint()
        ..shader = RadialGradient(
          colors: [
            Colors.white.withOpacity(0.92),
            gold.withOpacity(0.45),
            Colors.transparent,
          ],
        ).createShader(
            Rect.fromCircle(center: Offset(cx, h * 0.52), radius: w * 0.16)),
    );

    final highlight = Path()
      ..moveTo(cx - w * 0.18, h * 0.25)
      ..lineTo(cx - w * 0.08, h * 0.25)
      ..lineTo(cx - w * 0.20, h * 0.78)
      ..lineTo(cx - w * 0.28, h * 0.78)
      ..close();
    canvas.drawPath(
      highlight,
      Paint()..color = Colors.white.withOpacity(0.16),
    );

    canvas.restore();
    canvas.drawPath(lanternBody, metalStroke);

    canvas.drawLine(
      Offset(cx - w * 0.11, h * 0.23),
      Offset(cx - w * 0.14, h * 0.82),
      Paint()
        ..color = gold.withOpacity(0.55)
        ..strokeWidth = 1.1,
    );
    canvas.drawLine(
      Offset(cx + w * 0.11, h * 0.23),
      Offset(cx + w * 0.14, h * 0.82),
      Paint()
        ..color = gold.withOpacity(0.55)
        ..strokeWidth = 1.1,
    );

    final baseRRect = RRect.fromRectAndRadius(
      Rect.fromLTRB(cx - w * 0.24, h * 0.83, cx + w * 0.24, h * 0.92),
      Radius.circular(w * 0.06),
    );
    canvas.drawRRect(baseRRect, metalFill);
    canvas.drawRRect(baseRRect, metalStroke);
  }

  @override
  bool shouldRepaint(covariant _Realistic4KLanternPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.primary != primary ||
        oldDelegate.gold != gold ||
        oldDelegate.pulse != pulse ||
        oldDelegate.isDark != isDark;
  }
}

class _OttomanHeritageBackdropPainter extends CustomPainter {
  final Color primary;
  final Color gold;
  final _RamadanTimePhase phase;
  final bool isDark;
  final double pulse;

  const _OttomanHeritageBackdropPainter({
    required this.primary,
    required this.gold,
    required this.phase,
    required this.isDark,
    required this.pulse,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final op = isDark ? 0.075 : 0.085;
    final archPaint = Paint()
      ..color = gold.withOpacity(op)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;

    final primaryArchPaint = Paint()
      ..color = primary.withOpacity(op)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    canvas.drawArc(
      Rect.fromLTWH(size.width * 0.08, 8, size.width * 0.84, 140),
      math.pi,
      math.pi,
      false,
      archPaint,
    );
    canvas.drawArc(
      Rect.fromLTWH(size.width * 0.16, 22, size.width * 0.68, 120),
      math.pi,
      math.pi,
      false,
      primaryArchPaint,
    );

    final cCenter = Offset(size.width * 0.86, 54);
    final moonPaint = Paint()
      ..color = gold.withOpacity((isDark ? 0.18 : 0.15) + 0.04 * pulse)
      ..style = PaintingStyle.fill;
    final outer = Path()
      ..addOval(Rect.fromCircle(center: cCenter, radius: 18));
    final inner = Path()
      ..addOval(
          Rect.fromCircle(center: cCenter.translate(6.5, -3.5), radius: 15));
    canvas.drawPath(
      Path.combine(PathOperation.difference, outer, inner),
      moonPaint,
    );

    final starCenter = Offset(size.width * 0.14, 56);
    _drawEightPointStar(
      canvas,
      starCenter,
      12 + 1.5 * pulse,
      Paint()
        ..color = primary.withOpacity(isDark ? 0.16 : 0.13)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1,
    );
  }

  void _drawEightPointStar(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint,
  ) {
    final r1 = Rect.fromCircle(center: center, radius: radius);
    canvas.drawRect(r1, paint);
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(math.pi / 4);
    canvas.drawRect(
      Rect.fromCenter(
          center: Offset.zero, width: radius * 2, height: radius * 2),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _OttomanHeritageBackdropPainter oldDelegate) {
    return oldDelegate.primary != primary ||
        oldDelegate.gold != gold ||
        oldDelegate.phase != phase ||
        oldDelegate.isDark != isDark ||
        oldDelegate.pulse != pulse;
  }
}
