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

class _RamadanPhaseTheme {
  final Color bgStart;
  final Color bgEnd;
  final Color surface;
  final Color elevatedSurface;
  final Color border;
  final Color accent;
  final Color glow;
  final Color textPrimary;
  final Color textSecondary;
  final String phaseTitle;
  final String phaseSubtitle;
  final String timeBadgeText;
  final IconData icon;
  final bool isDarkSurface;

  const _RamadanPhaseTheme({
    required this.bgStart,
    required this.bgEnd,
    required this.surface,
    required this.elevatedSurface,
    required this.border,
    required this.accent,
    required this.glow,
    required this.textPrimary,
    required this.textSecondary,
    required this.phaseTitle,
    required this.phaseSubtitle,
    required this.timeBadgeText,
    required this.icon,
    required this.isDarkSurface,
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
  late final AnimationController _pulseCtrl;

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
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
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
    _pulseCtrl.dispose();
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

  _RamadanPhaseTheme _themeForPhase(_RamadanTimePhase phase, bool isDark) {
    final nowFormatted = _format12(TimeOfDay.fromDateTime(_now));

    if (isDark) {
      switch (phase) {
        case _RamadanTimePhase.suhoor:
          return _RamadanPhaseTheme(
            bgStart: const Color(0xFF0A0A09),
            bgEnd: const Color(0xFF15120C),
            surface: const Color(0xFF171511),
            elevatedSurface: const Color(0xFF221E17),
            border: const Color(0x42E0B45C),
            accent: const Color(0xFFE0B45C),
            glow: const Color(0xFFF59E0B),
            textPrimary: const Color(0xFFF5F3EE),
            textSecondary: const Color(0xFFAEA697),
            phaseTitle: 'وقت السحور والأسحار',
            phaseSubtitle: '«وَبِالْأَسْحَارِ هُمْ يَسْتَغْفِرُونَ»',
            timeBadgeText: 'السحور • $nowFormatted',
            icon: Icons.nights_stay_rounded,
            isDarkSurface: true,
          );
        case _RamadanTimePhase.morning:
          return _RamadanPhaseTheme(
            bgStart: const Color(0xFF090C0B),
            bgEnd: const Color(0xFF111815),
            surface: const Color(0xFF151B18),
            elevatedSurface: const Color(0xFF1E2622),
            border: const Color(0x422CC4A3),
            accent: const Color(0xFF2CC4A3),
            glow: const Color(0xFF10B981),
            textPrimary: const Color(0xFFF3F7F5),
            textSecondary: const Color(0xFF9FB0AA),
            phaseTitle: 'إشراقة الصباح والورد',
            phaseSubtitle: 'استفتح يومك بذكر الله وتلاوة الورد',
            timeBadgeText: 'الصباح • $nowFormatted',
            icon: Icons.wb_twilight_rounded,
            isDarkSurface: true,
          );
        case _RamadanTimePhase.day:
          return _RamadanPhaseTheme(
            bgStart: const Color(0xFF0B0B0A),
            bgEnd: const Color(0xFF14120F),
            surface: const Color(0xFF161513),
            elevatedSurface: const Color(0xFF201E1B),
            border: const Color(0x3EC59B48),
            accent: const Color(0xFFC59B48),
            glow: const Color(0xFFD97706),
            textPrimary: const Color(0xFFF4F1EA),
            textSecondary: const Color(0xFFA79F8F),
            phaseTitle: 'سكينة نهار الصائم',
            phaseSubtitle: 'دوام الذكر والطمأنينة في قلب النهار',
            timeBadgeText: 'النهار • $nowFormatted',
            icon: Icons.wb_sunny_outlined,
            isDarkSurface: true,
          );
        case _RamadanTimePhase.sunset:
          return _RamadanPhaseTheme(
            bgStart: const Color(0xFF100B09),
            bgEnd: const Color(0xFF21140D),
            surface: const Color(0xFF1F1510),
            elevatedSurface: const Color(0xFF2D1E16),
            border: const Color(0x55F59E0B),
            accent: const Color(0xFFF59E0B),
            glow: const Color(0xFFEA580C),
            textPrimary: const Color(0xFFFFF8F0),
            textSecondary: const Color(0xFFD7BA9E),
            phaseTitle: 'لحظات الغروب والإفطار',
            phaseSubtitle: 'للصائم عند فطره دعوة لا تُرد',
            timeBadgeText: 'الغروب • $nowFormatted',
            icon: Icons.wb_twilight_rounded,
            isDarkSurface: true,
          );
        case _RamadanTimePhase.night:
          return _RamadanPhaseTheme(
            bgStart: const Color(0xFF090C0B),
            bgEnd: const Color(0xFF101815),
            surface: const Color(0xFF141A17),
            elevatedSurface: const Color(0xFF1C2420),
            border: const Color(0x42239B6E),
            accent: const Color(0xFF239B6E),
            glow: const Color(0xFF34D399),
            textPrimary: const Color(0xFFF3F7F5),
            textSecondary: const Color(0xFF9EB0AA),
            phaseTitle: 'ليالي رمضان والقيام',
            phaseSubtitle: 'أنوار التراويح والوتر والذكر',
            timeBadgeText: 'الليل • $nowFormatted',
            icon: Icons.auto_awesome_rounded,
            isDarkSurface: true,
          );
      }
    }

    switch (phase) {
      case _RamadanTimePhase.suhoor:
        return _RamadanPhaseTheme(
          bgStart: const Color(0xFFF4EFE4),
          bgEnd: const Color(0xFFE7DEC9),
          surface: const Color(0xFFFFFFFF),
          elevatedSurface: const Color(0xFFF8F4EB),
          border: const Color(0x489A6712),
          accent: const Color(0xFF9A6712),
          glow: const Color(0xFFD97706),
          textPrimary: const Color(0xFF181612),
          textSecondary: const Color(0xFF655D4F),
          phaseTitle: 'وقت السحور والأسحار',
          phaseSubtitle: '«وَبِالْأَسْحَارِ هُمْ يَسْتَغْفِرُونَ»',
          timeBadgeText: 'السحور • $nowFormatted',
          icon: Icons.nights_stay_rounded,
          isDarkSurface: false,
        );
      case _RamadanTimePhase.morning:
        return _RamadanPhaseTheme(
          bgStart: const Color(0xFFF1F7F5),
          bgEnd: const Color(0xFFE2EFE9),
          surface: const Color(0xFFFFFFFF),
          elevatedSurface: const Color(0xFFF4F9F7),
          border: const Color(0x480F766E),
          accent: const Color(0xFF0F766E),
          glow: const Color(0xFF14B8A6),
          textPrimary: const Color(0xFF13221F),
          textSecondary: const Color(0xFF566B65),
          phaseTitle: 'إشراقة الصباح والورد',
          phaseSubtitle: 'استفتح يومك بذكر الله وتلاوة الورد',
          timeBadgeText: 'الصباح • $nowFormatted',
          icon: Icons.wb_twilight_rounded,
          isDarkSurface: false,
        );
      case _RamadanTimePhase.day:
        return _RamadanPhaseTheme(
          bgStart: const Color(0xFFF7F4EC),
          bgEnd: const Color(0xFFECE4D2),
          surface: const Color(0xFFFFFFFF),
          elevatedSurface: const Color(0xFFFBF9F3),
          border: const Color(0x48B47B22),
          accent: const Color(0xFFB47B22),
          glow: const Color(0xFFF59E0B),
          textPrimary: const Color(0xFF1C1812),
          textSecondary: const Color(0xFF685D4C),
          phaseTitle: 'سكينة نهار الصائم',
          phaseSubtitle: 'دوام الذكر والطمأنينة في قلب النهار',
          timeBadgeText: 'النهار • $nowFormatted',
          icon: Icons.wb_sunny_outlined,
          isDarkSurface: false,
        );
      case _RamadanTimePhase.sunset:
        return _RamadanPhaseTheme(
          bgStart: const Color(0xFFFBF0E4),
          bgEnd: const Color(0xFFF1DBC2),
          surface: const Color(0xFFFFFFFF),
          elevatedSurface: const Color(0xFFFCF6EE),
          border: const Color(0x52C26118),
          accent: const Color(0xFFC26118),
          glow: const Color(0xFFF59E0B),
          textPrimary: const Color(0xFF24160D),
          textSecondary: const Color(0xFF755A44),
          phaseTitle: 'لحظات الغروب والإفطار',
          phaseSubtitle: 'للصائم عند فطره دعوة لا تُرد',
          timeBadgeText: 'الغروب • $nowFormatted',
          icon: Icons.wb_twilight_rounded,
          isDarkSurface: false,
        );
      case _RamadanTimePhase.night:
        return _RamadanPhaseTheme(
          bgStart: const Color(0xFFEFF6F3),
          bgEnd: const Color(0xFFDFECE6),
          surface: const Color(0xFFFFFFFF),
          elevatedSurface: const Color(0xFFF4F8F6),
          border: const Color(0x48167A56),
          accent: const Color(0xFF167A56),
          glow: const Color(0xFF10B981),
          textPrimary: const Color(0xFF12211B),
          textSecondary: const Color(0xFF536960),
          phaseTitle: 'ليالي رمضان والقيام',
          phaseSubtitle: 'أنوار التراويح والوتر والذكر',
          timeBadgeText: 'الليل • $nowFormatted',
          icon: Icons.auto_awesome_rounded,
          isDarkSurface: false,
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

  void _openZenTasbihOverlay(_RamadanPhaseTheme theme) {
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
              backgroundColor: const Color(0xFF0B0B0A),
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
                        dropdownColor: const Color(0xFF161513),
                        underline: const SizedBox.shrink(),
                        style: _font(14,
                            weight: FontWeight.bold, color: theme.accent),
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
                              width: 208,
                              height: 208,
                              child: CircularProgressIndicator(
                                value: progress == 0 && _state.tasbihCount > 0
                                    ? 1.0
                                    : progress,
                                strokeWidth: 8,
                                backgroundColor: Colors.white12,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  theme.accent,
                                ),
                              ),
                            ),
                            Container(
                              width: 172,
                              height: 172,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF161513),
                                border: Border.all(
                                  color: theme.accent.withOpacity(0.55),
                                  width: 1.6,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: theme.glow.withOpacity(0.24),
                                    blurRadius: 22,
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
                                    style: _font(12, color: theme.accent),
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

  Widget _buildCardBox({
    required _RamadanPhaseTheme theme,
    required Widget child,
    bool elevated = false,
  }) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 550),
      curve: Curves.easeInOut,
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: elevated ? theme.elevatedSurface : theme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: theme.border, width: 1.0),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final phase = _resolvePhase();
    final pTheme = _themeForPhase(phase, isDark);
    final countdown = _countdownInfo();
    final buttonFg = pTheme.accent.computeLuminance() > 0.45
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

    return AnimatedContainer(
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeInOut,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [pTheme.bgStart, pTheme.bgEnd],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _RamadanPhaseMotifPainter(
                  accent: pTheme.accent,
                  glow: pTheme.glow,
                  phase: phase,
                  isDark: pTheme.isDarkSurface,
                  pulse: _pulseCtrl.value,
                ),
              ),
            ),
          ),
          ListView(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
            children: [
              // ==================== 1. ترويسة الوقت الرمضاني وحالة الشهر ====================
              _buildCardBox(
                theme: pTheme,
                child: _state.ramadanActive
                    ? Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: pTheme.accent.withOpacity(0.14),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: pTheme.accent.withOpacity(0.32),
                              ),
                            ),
                            child: Icon(
                              pTheme.icon,
                              color: pTheme.accent,
                              size: 20,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        'اليوم ${_state.activeDay} من ٣٠ • ${_hijri.fullArabic}',
                                        overflow: TextOverflow.ellipsis,
                                        style: _font(
                                          12.8,
                                          weight: FontWeight.bold,
                                          color: pTheme.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 1.5),
                                      decoration: BoxDecoration(
                                        color: pTheme.accent.withOpacity(0.14),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        pTheme.timeBadgeText,
                                        style: _font(
                                          10.5,
                                          weight: FontWeight.bold,
                                          color: pTheme.accent,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        pTheme.phaseTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: _font(
                                          11.2,
                                          color: pTheme.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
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
                                color: pTheme.textSecondary,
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
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: pTheme.accent.withOpacity(0.14),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Icon(pTheme.icon,
                                    color: pTheme.accent, size: 19),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${pTheme.timeBadgeText} • ${pTheme.phaseTitle}',
                                      style: _font(
                                        11.2,
                                        weight: FontWeight.bold,
                                        color: pTheme.accent,
                                      ),
                                    ),
                                    Text(
                                      'هل بدأ رمضان؟ فعّل وضع الشهر الكريم أو أرشف القسم',
                                      style: _font(
                                        12.5,
                                        weight: FontWeight.bold,
                                        color: pTheme.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: pTheme.accent,
                                    foregroundColor: buttonFg,
                                    elevation: 0,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: () => _save(
                                    _state.copyWith(
                                      ramadanActive: true,
                                      promptDismissed: true,
                                    ),
                                  ),
                                  icon: const Icon(Icons.check_circle_outline,
                                      size: 17),
                                  label: Text(
                                    'نعم، فعّل رمضان',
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
                                  foregroundColor: pTheme.textSecondary,
                                  side: BorderSide(
                                    color: pTheme.textSecondary.withOpacity(0.3),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: _archiveTabWithConfirm,
                                child: Text(
                                  'أرشفة القسم',
                                  style: _font(12, color: pTheme.textSecondary),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
              ),
              const SizedBox(height: 12),

              // ==================== 2. العد التنازلي وفانوس الإنجاز ====================
              _buildCardBox(
                theme: pTheme,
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
                              Row(
                                children: [
                                  Icon(Icons.auto_awesome_rounded,
                                      size: 14, color: pTheme.accent),
                                  const SizedBox(width: 5),
                                  Expanded(
                                    child: Text(
                                      pTheme.phaseSubtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: _font(
                                        11.5,
                                        weight: FontWeight.bold,
                                        color: pTheme.accent,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                countdown.targetLabel,
                                style: _font(12, color: pTheme.textSecondary),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                _formatCountdown(countdown.remaining),
                                style: _font(
                                  32,
                                  weight: FontWeight.bold,
                                  color: pTheme.textPrimary,
                                  height: 1.15,
                                ).copyWith(
                                  fontFeatures: const [
                                    ui.FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 10),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _timePill(
                                    'الإمساك ${_format12(imsakTod)}',
                                    pTheme,
                                  ),
                                  _timePill(
                                    'الفجر ${_format12(fajrTod)}',
                                    pTheme,
                                  ),
                                  _timePill(
                                    'المغرب ${_format12(maghribTod)}',
                                    pTheme,
                                    accent: true,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        AnimatedBuilder(
                          animation: _pulseCtrl,
                          builder: (context, _) {
                            return Column(
                              children: [
                                SizedBox(
                                  width: 84,
                                  height: 116,
                                  child: CustomPaint(
                                    painter: _ModernLanternPainter(
                                      progress: stepFraction,
                                      accent: pTheme.accent,
                                      glow: pTheme.glow,
                                      pulse: _pulseCtrl.value,
                                      isDark: pTheme.isDarkSurface,
                                      phase: phase,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  stepFraction >= 1.0
                                      ? 'مكتمل'
                                      : '${(stepFraction * 100).round()}%',
                                  style: _font(
                                    11.5,
                                    weight: FontWeight.bold,
                                    color: pTheme.accent,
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
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: countdown.dayProgress,
                        minHeight: 6,
                        backgroundColor: pTheme.textPrimary.withOpacity(0.08),
                        valueColor:
                            AlwaysStoppedAnimation<Color>(pTheme.accent),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: pTheme.accent,
                        foregroundColor: buttonFg,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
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
              const SizedBox(height: 12),

              // ==================== 3. الختمة اليومية وتقويم الـ 30 يوماً ====================
              _buildCardBox(
                theme: pTheme,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.auto_stories_rounded,
                            color: pTheme.accent, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'الختمة اليومية — الجزء ${_state.activeDay}',
                            style: _font(
                              15,
                              weight: FontWeight.bold,
                              color: pTheme.textPrimary,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: pTheme.accent.withOpacity(0.14),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${_state.completedDays.length} / 30 يوم',
                            style: _font(
                              11.5,
                              weight: FontWeight.bold,
                              color: pTheme.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 44,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: 30,
                        separatorBuilder: (_, __) => const SizedBox(width: 6),
                        itemBuilder: (_, idx) {
                          final day = idx + 1;
                          final selected = _state.activeDay == day;
                          final done = _state.completedDays.contains(day);
                          final isTen = day >= 21;
                          return InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () =>
                                _save(_state.copyWith(activeDay: day)),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              width: 44,
                              decoration: BoxDecoration(
                                color: selected
                                    ? pTheme.accent
                                    : (done
                                        ? pTheme.accent.withOpacity(0.16)
                                        : pTheme.elevatedSurface),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: selected
                                      ? pTheme.accent
                                      : (isTen
                                          ? pTheme.accent.withOpacity(0.55)
                                          : pTheme.textPrimary
                                              .withOpacity(0.08)),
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
                                              ? pTheme.accent
                                              : pTheme.textPrimary),
                                    ),
                                  ),
                                  if (done && !selected)
                                    Container(
                                      margin: const EdgeInsets.only(top: 2),
                                      width: 5,
                                      height: 5,
                                      decoration: BoxDecoration(
                                        color: pTheme.accent,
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
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: pTheme.elevatedSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                              color: pTheme.accent.withOpacity(0.4)),
                        ),
                        child: Text(
                          'العشر الأواخر • ليلة ${_state.activeDay}: اللَّهُمَّ إِنَّكَ عَفُوٌّ تُحِبُّ الْعَفْوَ فَاعْفُ عَنِّي',
                          textAlign: TextAlign.center,
                          style: _font(
                            12.5,
                            weight: FontWeight.bold,
                            color: pTheme.accent,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    for (final step in FastingService.dailySteps)
                      Builder(
                        builder: (context) {
                          final checked =
                              _state.todayStepsDone.contains(step.id);
                          return InkWell(
                            borderRadius: BorderRadius.circular(12),
                            onTap: () => _toggleStep(step.id),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              margin: const EdgeInsets.only(bottom: 7),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                              decoration: BoxDecoration(
                                color: checked
                                    ? pTheme.accent.withOpacity(0.12)
                                    : pTheme.elevatedSurface,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: checked
                                      ? pTheme.accent.withOpacity(0.6)
                                      : pTheme.textPrimary.withOpacity(0.06),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    checked
                                        ? Icons.check_circle_rounded
                                        : step.icon,
                                    color: checked
                                        ? pTheme.accent
                                        : pTheme.textSecondary,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          step.title,
                                          style: _font(
                                            13,
                                            weight: FontWeight.bold,
                                            color: pTheme.textPrimary,
                                          ),
                                        ),
                                        Text(
                                          step.subtitle,
                                          style: _font(
                                            11,
                                            color: pTheme.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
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
              const SizedBox(height: 12),

              // ==================== 4. السبحة الرمضانية ====================
              _buildCardBox(
                theme: pTheme,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.fingerprint_rounded,
                            color: pTheme.accent, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'السبحة الرمضانية (${_state.tasbihCount} / ${_state.tasbihTarget})',
                            style: _font(
                              14.5,
                              weight: FontWeight.bold,
                              color: pTheme.textPrimary,
                            ),
                          ),
                        ),
                        DropdownButton<int>(
                          value: const [33, 100, 300, 1000]
                                  .contains(_state.tasbihTarget)
                              ? _state.tasbihTarget
                              : 100,
                          underline: const SizedBox.shrink(),
                          dropdownColor: pTheme.elevatedSurface,
                          style: _font(
                            12,
                            weight: FontWeight.bold,
                            color: pTheme.accent,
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
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 34,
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
                                color: sel ? buttonFg : pTheme.textSecondary,
                              ),
                            ),
                            selected: sel,
                            selectedColor: pTheme.accent,
                            backgroundColor: pTheme.elevatedSurface,
                            onSelected: (_) =>
                                _save(_state.copyWith(tasbihPhrase: ph)),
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
                        backgroundColor: pTheme.textPrimary.withOpacity(0.08),
                        valueColor:
                            AlwaysStoppedAnimation<Color>(pTheme.accent),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: pTheme.accent,
                              foregroundColor: buttonFg,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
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
                        ),
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: pTheme.accent,
                            side: BorderSide(
                              color: pTheme.accent.withOpacity(0.45),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () => _openZenTasbihOverlay(pTheme),
                          icon: const Icon(Icons.center_focus_strong, size: 18),
                          label: Text(
                            'تركيز هادئ',
                            style: _font(
                              12,
                              weight: FontWeight.bold,
                              color: pTheme.accent,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // ==================== 5. رفيق السحور والقيام والاستماع ====================
              _buildCardBox(
                theme: pTheme,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.notifications_paused_rounded,
                            color: pTheme.accent, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'رفيق السحور والقيام',
                          style: _font(
                            15,
                            weight: FontWeight.bold,
                            color: pTheme.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'تنبيهات متزنة يمكنك تخصيصها أو إيقافها بسهولة',
                      style: _font(11.5, color: pTheme.textSecondary),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeColor: pTheme.accent,
                      title: Text(
                        'تنبيه السحور قبل الفجر (${_format12(suhoorTod)})',
                        style: _font(13,
                            weight: FontWeight.bold,
                            color: pTheme.textPrimary),
                      ),
                      subtitle: Text(
                        'قبل أذان الفجر بـ ${_state.suhoorMinutesBeforeFajr} دقيقة',
                        style: _font(11, color: pTheme.textSecondary),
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
                            selectedColor: pTheme.accent,
                            onSelected: (_) => _save(
                              _state.copyWith(suhoorMinutesBeforeFajr: m),
                              syncAlarms: true,
                            ),
                          );
                        }).toList(),
                      ),
                    Divider(
                        height: 1,
                        color: pTheme.textPrimary.withOpacity(0.08)),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeColor: pTheme.accent,
                      title: Text(
                        'تذكير الوتر وقيام الليل (${_format12(_state.qiyamTime)})',
                        style: _font(13,
                            weight: FontWeight.bold,
                            color: pTheme.textPrimary),
                      ),
                      subtitle: Text(
                        'انقر لاختيار وقت القيام المناسب لك',
                        style: _font(11, color: pTheme.textSecondary),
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
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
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
                              color: pTheme.accent, size: 17),
                          label: Text(
                            'تغيير وقت القيام (${_format12(_state.qiyamTime)})',
                            style: _font(12, color: pTheme.accent),
                          ),
                        ),
                      ),
                    Divider(
                        height: 1,
                        color: pTheme.textPrimary.withOpacity(0.08)),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      activeColor: pTheme.accent,
                      title: Text(
                        'تنبيه لطيف قبل الإفطار بـ ١٠ دقائق',
                        style: _font(13,
                            weight: FontWeight.bold,
                            color: pTheme.textPrimary),
                      ),
                      value: _state.iftarDuaReminderEnabled,
                      onChanged: (v) => _save(
                        _state.copyWith(iftarDuaReminderEnabled: v),
                        syncAlarms: true,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'قائمة استماع هادئة للصائم:',
                      style: _font(12.5,
                          weight: FontWeight.bold, color: pTheme.accent),
                    ),
                    const SizedBox(height: 8),
                    for (final track in FastingService.audioTracks)
                      Builder(
                        builder: (_) {
                          final isThis = _audioSession?.id == track.id;
                          final isPlaying =
                              isThis && _audioSession?.isPlaying == true;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 7),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: isThis
                                  ? pTheme.accent.withOpacity(0.14)
                                  : pTheme.elevatedSurface,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  icon: Icon(
                                    isPlaying
                                        ? Icons.pause_circle_filled_rounded
                                        : Icons.play_circle_fill_rounded,
                                    color: pTheme.accent,
                                    size: 30,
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
                                          12.5,
                                          weight: FontWeight.bold,
                                          color: pTheme.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        track.subtitle,
                                        style: _font(
                                          11,
                                          color: pTheme.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (isThis)
                                  IconButton(
                                    icon: Icon(Icons.stop_rounded,
                                        color: pTheme.textSecondary),
                                    onPressed: () =>
                                        NotificationService.stopAudioTrack(),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // ==================== 6. بطاقة المشاركة ====================
              RepaintBoundary(
                key: _shareCardKey,
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topRight,
                      end: Alignment.bottomLeft,
                      colors: [
                        const Color(0xFF141311),
                        const Color(0xFF1E1B16),
                        pTheme.accent.withOpacity(0.18),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: pTheme.accent.withOpacity(0.55),
                      width: 1.2,
                    ),
                  ),
                  child: Column(
                    children: [
                      Text(
                        '✦ ☾ ✦',
                        style: TextStyle(
                          color: pTheme.accent,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'اليوم ${_state.activeDay} • ${_hijri.fullArabic}',
                        style: _font(
                          12.5,
                          weight: FontWeight.bold,
                          color: pTheme.accent,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        FastingService.duaForDay(_state.activeDay),
                        textAlign: TextAlign.center,
                        style: _font(
                          14.5,
                          weight: FontWeight.bold,
                          color: Colors.white,
                          height: 1.65,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'إنجاز الورد: ${_state.todayStepsDone.length} / ${FastingService.dailySteps.length} • أذكاري',
                        style: _font(11, color: const Color(0xFFB5AEA0)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: pTheme.accent,
                  padding: const EdgeInsets.symmetric(vertical: 11.5),
                  side: BorderSide(color: pTheme.accent.withOpacity(0.45)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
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
                    color: pTheme.accent,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _timePill(
    String text,
    _RamadanPhaseTheme theme, {
    bool accent = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.5),
      decoration: BoxDecoration(
        color: accent
            ? theme.accent.withOpacity(0.14)
            : theme.elevatedSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: accent
              ? theme.accent.withOpacity(0.45)
              : theme.textPrimary.withOpacity(0.08),
        ),
      ),
      child: Text(
        text,
        style: _font(
          11,
          weight: accent ? FontWeight.bold : FontWeight.w600,
          color: accent ? theme.accent : theme.textSecondary,
        ),
      ),
    );
  }
}

class _ModernLanternPainter extends CustomPainter {
  final double progress;
  final Color accent;
  final Color glow;
  final double pulse;
  final bool isDark;
  final _RamadanTimePhase phase;

  const _ModernLanternPainter({
    required this.progress,
    required this.accent,
    required this.glow,
    required this.pulse,
    required this.isDark,
    required this.phase,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;

    // هالة إضاءة ناعمة تتزايد مع التقدم والنبض
    final aura = Paint()
      ..color = glow.withOpacity(
        (0.11 + 0.18 * progress + 0.07 * pulse).clamp(0.0, 0.44),
      )
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16);
    canvas.drawCircle(Offset(cx, h * 0.56), w * (0.37 + 0.04 * pulse), aura);

    final metalStroke = Paint()
      ..color = accent.withOpacity(isDark ? 0.78 : 0.88)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // حلقة علوية
    canvas.drawCircle(Offset(cx, h * 0.07), w * 0.065, metalStroke);

    // تاج علوي مائل أنيق
    final crown = Path()
      ..moveTo(cx - w * 0.14, h * 0.22)
      ..lineTo(cx, h * 0.13)
      ..lineTo(cx + w * 0.14, h * 0.22)
      ..close();
    canvas.drawPath(crown, metalStroke);

    // جسم الفانوس بانسيابية معمارية حديثة
    final lanternBody = RRect.fromRectAndCorners(
      Rect.fromLTRB(cx - w * 0.27, h * 0.24, cx + w * 0.27, h * 0.83),
      topLeft: Radius.circular(w * 0.12),
      topRight: Radius.circular(w * 0.12),
      bottomLeft: Radius.circular(w * 0.22),
      bottomRight: Radius.circular(w * 0.22),
    );

    final glassRect = Rect.fromLTRB(
      cx - w * 0.22,
      h * 0.28,
      cx + w * 0.22,
      h * 0.79,
    );
    final glassPaint = Paint()
      ..color = isDark
          ? Colors.white.withOpacity(0.03)
          : Colors.black.withOpacity(0.025);
    canvas.drawRRect(
      RRect.fromRectAndRadius(glassRect, Radius.circular(w * 0.10)),
      glassPaint,
    );

    // تعبئة الإضاءة حسب نسبة الإنجاز
    final safeP = progress.clamp(0.03, 1.0);
    canvas.save();
    canvas.clipRRect(
      RRect.fromRectAndRadius(glassRect, Radius.circular(w * 0.10)),
    );
    final topY = glassRect.bottom - (glassRect.height * safeP);
    final fillShader = Paint()
      ..shader = LinearGradient(
        begin: Alignment.bottomCenter,
        end: Alignment.topCenter,
        colors: [
          glow.withOpacity(0.92),
          accent.withOpacity(0.58),
          glow.withOpacity(0.16),
        ],
      ).createShader(
        Rect.fromLTRB(glassRect.left, topY, glassRect.right, glassRect.bottom),
      );
    canvas.drawRect(
      Rect.fromLTRB(glassRect.left, topY, glassRect.right, glassRect.bottom),
      fillShader,
    );

    // شكل رمضاني داخلي متغير حسب الفترة الزمنية (هلال / شمس / نجمة)
    if (phase == _RamadanTimePhase.suhoor || phase == _RamadanTimePhase.night) {
      final crescentPaint = Paint()
        ..color = Colors.white.withOpacity(0.32 + 0.12 * pulse)
        ..style = PaintingStyle.fill;
      final cCenter = Offset(cx, h * 0.52);
      final outer = Path()
        ..addOval(Rect.fromCircle(center: cCenter, radius: w * 0.085));
      final cutout = Path()
        ..addOval(
            Rect.fromCircle(center: cCenter.translate(w * 0.035, -w * 0.02), radius: w * 0.072));
      canvas.drawPath(
        Path.combine(PathOperation.difference, outer, cutout),
        crescentPaint,
      );
    } else {
      final core = Paint()
        ..color = Colors.white.withOpacity(
          (0.18 + 0.25 * progress + 0.10 * pulse).clamp(0.0, 0.65),
        )
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9);
      canvas.drawCircle(
        Offset(cx, h * 0.54),
        w * (0.13 + 0.03 * pulse),
        core,
      );
    }
    canvas.restore();

    canvas.drawRRect(lanternBody, metalStroke);

    // خط عمودي خفيف في المنتصف
    canvas.drawLine(
      Offset(cx, h * 0.25),
      Offset(cx, h * 0.82),
      Paint()
        ..color = accent.withOpacity(0.25)
        ..strokeWidth = 1.0,
    );

    // قاعدة الفانوس
    final base = RRect.fromRectAndRadius(
      Rect.fromLTRB(cx - w * 0.24, h * 0.84, cx + w * 0.24, h * 0.92),
      Radius.circular(w * 0.06),
    );
    canvas.drawRRect(base, metalStroke);
  }

  @override
  bool shouldRepaint(covariant _ModernLanternPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.accent != accent ||
        oldDelegate.glow != glow ||
        oldDelegate.pulse != pulse ||
        oldDelegate.isDark != isDark ||
        oldDelegate.phase != phase;
  }
}

/// أشكال رمضانية متغيرة حسب وقت اليوم:
/// - السحور والليل: هلال ونجوم خفيفة
/// - الصباح والنهار: قوس مشرق وأشعة ناعمة
/// - الغروب: شفق دافئ وأقواس أفقية
class _RamadanPhaseMotifPainter extends CustomPainter {
  final Color accent;
  final Color glow;
  final _RamadanTimePhase phase;
  final bool isDark;
  final double pulse;

  const _RamadanPhaseMotifPainter({
    required this.accent,
    required this.glow,
    required this.phase,
    required this.isDark,
    required this.pulse,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final strokePaint = Paint()
      ..color = accent.withOpacity(isDark ? 0.07 : 0.08)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    // قوس محرابي رمضاني خفيف في الأعلى
    final archRect = Rect.fromLTWH(
      size.width * 0.14,
      12,
      size.width * 0.72,
      120,
    );
    canvas.drawArc(archRect, math.pi, math.pi, false, strokePaint);

    if (phase == _RamadanTimePhase.suhoor || phase == _RamadanTimePhase.night) {
      // هلال رمضاني أنيق في الزاوية العلوية
      final moonCenter = Offset(size.width * 0.15, 58);
      final moonPaint = Paint()
        ..color = accent.withOpacity(isDark ? 0.20 : 0.16)
        ..style = PaintingStyle.fill;
      final outer = Path()
        ..addOval(Rect.fromCircle(center: moonCenter, radius: 19));
      final cutout = Path()
        ..addOval(
            Rect.fromCircle(center: moonCenter.translate(7, -4), radius: 16));
      canvas.drawPath(
        Path.combine(PathOperation.difference, outer, cutout),
        moonPaint,
      );

      final starPaint = Paint()
        ..color = accent.withOpacity((isDark ? 0.22 : 0.16) + 0.06 * pulse)
        ..style = PaintingStyle.fill;
      const stars = [
        Offset(0.28, 0.055),
        Offset(0.74, 0.05),
        Offset(0.86, 0.11),
        Offset(0.62, 0.085),
        Offset(0.10, 0.14),
      ];
      for (int i = 0; i < stars.length; i++) {
        canvas.drawCircle(
          Offset(size.width * stars[i].dx, size.height * stars[i].dy),
          i.isEven ? 1.9 : 1.3,
          starPaint,
        );
      }
    } else if (phase == _RamadanTimePhase.sunset) {
      // شفق الغروب وأشعة أفقية دافئة
      final sunsetGlow = Paint()
        ..color = glow.withOpacity(isDark ? 0.12 : 0.14)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 36);
      canvas.drawCircle(
        Offset(size.width * 0.5, 42),
        48 + 5 * pulse,
        sunsetGlow,
      );
      final horizonLine = Paint()
        ..color = accent.withOpacity(0.12)
        ..strokeWidth = 1.0;
      canvas.drawLine(
        Offset(size.width * 0.18, 64),
        Offset(size.width * 0.82, 64),
        horizonLine,
      );
    } else {
      // إشراقة الصباح وسكينة النهار
      final sunGlow = Paint()
        ..color = glow.withOpacity(isDark ? 0.08 : 0.11)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 32);
      canvas.drawCircle(
        Offset(size.width * 0.16, 46),
        38 + 4 * pulse,
        sunGlow,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RamadanPhaseMotifPainter oldDelegate) {
    return oldDelegate.accent != accent ||
        oldDelegate.glow != glow ||
        oldDelegate.phase != phase ||
        oldDelegate.isDark != isDark ||
        oldDelegate.pulse != pulse;
  }
}
