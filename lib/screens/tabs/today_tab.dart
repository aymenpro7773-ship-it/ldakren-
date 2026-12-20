import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/hijri_events_data.dart';
import '../../services/adhan_service.dart';
import '../../services/azkari_hub_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/hijri_date_helper.dart';

class TodayHijriEvent {
  final int hijriMonth;
  final int hijriDay;
  final String title;
  final String summary;

  const TodayHijriEvent({
    required this.hijriMonth,
    required this.hijriDay,
    required this.title,
    required this.summary,
  });
}

class TodayStoryData {
  final String title;
  final String excerpt;
  final String fullText;
  final String lesson;

  const TodayStoryData({
    required this.title,
    required this.excerpt,
    required this.fullText,
    required this.lesson,
  });
}

class TodayTab extends StatefulWidget {
  final Map<String, int> stats;
  final String fontFamily;
  final double appFontScale;
  final double largeTextScale;
  final double smallTextScale;
  final bool showOrnamentation;
  final bool isTabActive;
  final TimeOfDay morningAdhkarTime;
  final TimeOfDay eveningAdhkarTime;
  final void Function(int sectionIndex) onOpenAdhkarSection;
  final VoidCallback onOpenTasbih;
  final VoidCallback onOpenQibla;
  final VoidCallback? onOpenQuran;
  final VoidCallback? onOpenWird;
  final VoidCallback onOpenNotif;
  final VoidCallback? onOpenSettings;
  final Future<void> Function() onStoryRead;

  const TodayTab({
    super.key,
    required this.stats,
    required this.fontFamily,
    required this.appFontScale,
    required this.largeTextScale,
    required this.smallTextScale,
    required this.showOrnamentation,
    this.isTabActive = true,
    this.morningAdhkarTime = const TimeOfDay(hour: 6, minute: 0),
    this.eveningAdhkarTime = const TimeOfDay(hour: 16, minute: 30),
    required this.onOpenAdhkarSection,
    required this.onOpenTasbih,
    required this.onOpenQibla,
    this.onOpenQuran,
    this.onOpenWird,
    required this.onOpenNotif,
    this.onOpenSettings,
    required this.onStoryRead,
  });

  @override
  State<TodayTab> createState() => _TodayTabState();
}

class _TodayTabState extends State<TodayTab> with WidgetsBindingObserver {
  static const String _adhanVolumesPrefKey = 'azkari_adhan_volumes_v1';
  static const String _manualPrayersModeKey = 'azkari_manual_prayers_mode_v1';

  static const List<String> _adhanPrayers = [
    'الفجر',
    'الظهر',
    'العصر',
    'المغرب',
    'العشاء',
  ];

  String _locationLabel = 'توقيت اليوم';
  bool _isRefreshingPrayers = false;
  bool _isManualPrayerMode = false;
  bool _locationUnavailable = false;
  int _hijriDayOffset = 0;
  int _animSessionId = 0;
  int _lastAnimTriggerMs = 0;
  int _statsFetchSeq = 0;
  int _quranAyahsRead = 0;
  int _quranPagesRead = 0;
  int _quranKhatmahCount = 0;
  int _quranLifetimePagesRead = 0;
  Map<String, int> _liveStats = <String, int>{};
  StreamSubscription<dynamic>? _historySub;
  Timer? _clockRefreshTimer;

  Map<String, double> _adhanVolumes = {
    'الفجر': 0.75,
    'الظهر': 0.85,
    'العصر': 0.85,
    'المغرب': 0.90,
    'العشاء': 0.85,
  };

  Map<String, TimeOfDay> _prayerTimes = Map<String, TimeOfDay>.from(
    AzkariHubService.defaultPrayerTimesForToday(),
  );

  static const List<TodayStoryData> _stories = [
    TodayStoryData(
      title: 'الاستغفار ومفاتيح الفرج',
      excerpt:
          'قال تعالى: (فَقُلْتُ اسْتَغْفِرُوا رَبَّكُمْ إِنَّهُ كَانَ غَفَّارًا).',
      fullText:
          'جاء رجل إلى الحسن البصري يشكو الجدب وقلة المطر، فقال له: استغفر الله. وجاء آخر يشكو الفقر فقال: استغفر الله. وجاء ثالث يشكو تأخر الولد فقال: استغفر الله. ثم ذكر قوله تعالى عن نوح عليه السلام: فقلت استغفروا ربكم إنه كان غفارا يرسل السماء عليكم مدرارا.',
      lesson: 'المداومة على الاستغفار سبب للطهارة والفرج وسعة الرزق.',
    ),
    TodayStoryData(
      title: 'الذكر حياة القلوب',
      excerpt: 'قال تعالى: (أَلَا بِذِكْرِ اللَّهِ تَطْمَئِنُّ الْقُلُوبُ).',
      fullText:
          'كان السلف الصالح يجدون في ذكر الله أنساً وحفظاً وطمأنينة، فإذا ضاق أمر أو عظمت حاجة لجؤوا إلى الذكر والتلاوة والاستغفار فشرح الله صدورهم.',
      lesson: 'اجعل لسانك رطباً بذكر الله في كل حين.',
    ),
    TodayStoryData(
      title: 'الصلاة على النبي ﷺ',
      excerpt: 'من صلى على النبي ﷺ صلاةً واحدة صلى عليه بها عشراً.',
      fullText:
          'سأل أبيّ بن كعب رضي الله عنه النبي ﷺ عن كثرة الصلاة عليه، فقال النبي ﷺ: إذن تُكفى همّك ويُغفر ذنبك.',
      lesson:
          'الإكثار من الصلاة والسلام على رسول الله ﷺ كفاية للهم ومغفرة للذنب.',
    ),
  ];

  Map<String, int> _mergeMonotonicStats(
    Map<String, int> base,
    Map<String, int> incoming,
  ) {
    final merged = Map<String, int>.from(base);
    incoming.forEach((key, val) {
      final prev = merged[key] ?? 0;
      merged[key] = val > prev ? val : prev;
    });
    return merged;
  }

  void _startFreshStatsAnimation({
    Map<String, int>? overrideStats,
    bool force = false,
  }) {
    if (!mounted) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final bool allowBump = force || (nowMs - _lastAnimTriggerMs) > 280;
    if (allowBump) {
      _lastAnimTriggerMs = nowMs;
    }
    setState(() {
      if (overrideStats != null) {
        _liveStats = _mergeMonotonicStats(_liveStats, overrideStats);
      }
      if (allowBump) {
        _animSessionId++;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _liveStats = Map<String, int>.from(widget.stats);
    _lastAnimTriggerMs = DateTime.now().millisecondsSinceEpoch;
    _animSessionId++;
    _loadHijriOffset();
    _loadAdhanVolumes();
    _refreshAllStatsFromHub(triggerAnim: false);
    _historySub = AzkariHubService.historyStream.listen((_) {
      _refreshAllStatsFromHub(triggerAnim: false);
    });
    _clockRefreshTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && widget.isTabActive) {
        setState(() {});
      }
    });
    unawaited(AzkariHubService.loadCalculationMethodId());
    _loadPrayersAndLocation(forceAutoCompute: false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.isTabActive) {
      unawaited(_refreshAllStatsFromHub(triggerAnim: true));
    }
  }

  @override
  void didUpdateWidget(covariant TodayTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool enteredTab = !oldWidget.isTabActive && widget.isTabActive;
    final bool statsChanged = !mapEquals(widget.stats, oldWidget.stats);
    if (statsChanged || enteredTab) {
      _startFreshStatsAnimation(
        overrideStats: widget.stats,
        force: enteredTab,
      );
      unawaited(_refreshAllStatsFromHub(triggerAnim: enteredTab));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _historySub?.cancel();
    _clockRefreshTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshAllStatsFromHub({bool triggerAnim = false}) async {
    final int seq = ++_statsFetchSeq;
    try {
      final results = await Future.wait<dynamic>([
        AzkariHubService.getTotalStats(),
        AzkariHubService.getTasbihCount(),
        SharedPreferences.getInstance(),
      ]);
      if (!mounted || seq != _statsFetchSeq) return;

      final Map<String, int> totalMap = results[0] is Map<String, int>
          ? (results[0] as Map<String, int>)
          : Map<String, int>.from(
              (results[0] as Map).map(
                (k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0),
              ),
            );
      final int directTasbih = (results[1] as int?) ?? 0;
      final int historyTasbih = totalMap['tasbihCount'] ?? 0;
      final prefs = results[2] as SharedPreferences;
      final int quranAyahs = prefs.getInt('quran_total_ayahs_read_v1') ?? 0;
      final int quranPages =
          (prefs.getStringList('quran_pages_read_set_v1') ?? const []).length;
      final int quranKhatmahs = prefs.getInt('quran_khatmah_count_v1') ?? 0;
      final int quranLifetimePages =
          prefs.getInt('quran_lifetime_pages_read_v1') ??
              (quranKhatmahs * 604 + quranPages);

      final mergedIncoming = <String, int>{
        ...widget.stats,
        ...totalMap,
        'tasbihCount':
            historyTasbih > directTasbih ? historyTasbih : directTasbih,
        'quranAyahsRead': quranAyahs,
        'quranPagesRead': quranPages,
        'quranKhatmahCount': quranKhatmahs,
        'quranLifetimePagesRead': quranLifetimePages,
      };

      final nextStats = _mergeMonotonicStats(_liveStats, mergedIncoming);
      final changed = !mapEquals(_liveStats, nextStats) ||
          _quranAyahsRead != quranAyahs ||
          _quranPagesRead != quranPages ||
          _quranKhatmahCount != quranKhatmahs ||
          _quranLifetimePagesRead != quranLifetimePages;
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final bool shouldBumpAnim =
          triggerAnim && (nowMs - _lastAnimTriggerMs) > 280;

      setState(() {
        _liveStats = nextStats;
        _quranAyahsRead = quranAyahs;
        _quranPagesRead = quranPages;
        _quranKhatmahCount = quranKhatmahs;
        _quranLifetimePagesRead = quranLifetimePages;
        if (shouldBumpAnim || (changed && _animSessionId == 0)) {
          _lastAnimTriggerMs = nowMs;
          _animSessionId++;
        }
      });
    } catch (_) {}
  }

  String _volumeLevelLabel(double value) {
    final pct = (value * 100).round();
    if (pct <= 0) return 'صامت (0%)';
    if (pct < 35) return 'منخفض ($pct%)';
    if (pct < 75) return 'متوسط ($pct%)';
    return 'مرتفع ($pct%)';
  }

  IconData _volumeIcon(double value) {
    final pct = (value * 100).round();
    if (pct <= 0) return Icons.volume_off_rounded;
    if (pct < 40) return Icons.volume_down_rounded;
    return Icons.volume_up_rounded;
  }

  Future<void> _loadAdhanVolumes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final updated = Map<String, double>.from(_adhanVolumes);
      for (final p in _adhanPrayers) {
        final v = prefs.getDouble('${_adhanVolumesPrefKey}_$p');
        if (v != null) {
          updated[p] = v.clamp(0.0, 1.0);
        }
      }
      if (mounted) {
        setState(() => _adhanVolumes = updated);
      }
    } catch (_) {}
  }

  Future<void> _setAdhanVolume(String prayerName, double value) async {
    final clamped = value.clamp(0.0, 1.0);
    if (mounted) {
      setState(() {
        _adhanVolumes = {
          ..._adhanVolumes,
          prayerName: clamped,
        };
      });
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setDouble('${_adhanVolumesPrefKey}_$prayerName', clamped);
    } catch (_) {}
    await _syncAdhanWithMap(_prayerTimes);
  }

  Future<void> _loadHijriOffset() async {
    final saved = await HijriDateHelper.loadSavedOffset();
    if (mounted) {
      setState(() => _hijriDayOffset = saved);
    }
  }

  void _openHijriOffsetSheet(
    Color primary,
    Color cardColor,
    Color textColor,
    Color subColor,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final previewInfo = HijriDateHelper.computeForDate(
            gregorianDate: DateTime.now(),
            dayOffset: _hijriDayOffset,
          );
          const options = <({int offset, String label})>[
            (offset: -2, label: '-٢ يوم'),
            (offset: -1, label: '-١ يوم'),
            (offset: 0, label: 'تلقائي (0)'),
            (offset: 1, label: '+١ يوم'),
            (offset: 2, label: '+٢ يوم'),
          ];
          return Directionality(
            textDirection: TextDirection.rtl,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.withOpacity(0.35),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'ضبط التاريخ الهجري حسب رؤية الهلال',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontWeight: FontWeight.bold,
                      fontSize: 16 * widget.appFontScale * widget.largeTextScale,
                      color: textColor,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'التاريخ الحالي: ${previewInfo.fullArabic}',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontWeight: FontWeight.bold,
                      fontSize: 14 * widget.appFontScale,
                      color: primary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: options.map((opt) {
                      final selected = _hijriDayOffset == opt.offset;
                      return ChoiceChip(
                        label: Text(
                          opt.label,
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5 * widget.appFontScale,
                            color: selected ? Colors.white : textColor,
                          ),
                        ),
                        selected: selected,
                        selectedColor: primary,
                        onSelected: (_) async {
                          final saved =
                              await HijriDateHelper.saveOffset(opt.offset);
                          if (!mounted) return;
                          setState(() => _hijriDayOffset = saved);
                          if (sheetCtx.mounted) {
                            setSheetState(() {});
                          }
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                    ),
                    child: Text(
                      'حفظ وإغلاق',
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _enableGpsAndRefresh() async {
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        await Geolocator.openLocationSettings();
      } else {
        var permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
        }
        if (permission == LocationPermission.deniedForever) {
          await Geolocator.openAppSettings();
        }
      }
    } catch (_) {}
    await _loadPrayersAndLocation(forceAutoCompute: true);
  }

  Future<void> _setManualPrayerMode(bool manual) async {
    if (mounted) {
      setState(() => _isManualPrayerMode = manual);
    }
    await AzkariHubService.setManualPrayerMode(manual);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_manualPrayersModeKey, manual);
    } catch (_) {}
  }

  Future<void> _syncAdhanWithMap(Map<String, TimeOfDay> times) async {
    final slots = times.entries
        .map((e) => PrayerSlot(e.key, e.value))
        .toList(growable: false);
    await AdhanNotificationController.syncAndCheckPrayers(slots: slots);
  }

  Future<void> _applyManualPrayerTimes(
    Map<String, TimeOfDay> updatedMap, {
    String label = 'تعديل يدوي',
  }) async {
    await _setManualPrayerMode(true);
    if (!mounted) return;
    setState(() {
      _prayerTimes = Map<String, TimeOfDay>.from(updatedMap);
      _locationLabel = label;
    });
    await AzkariHubService.syncPrayerReminders(customTimes: updatedMap);
    await _syncAdhanWithMap(updatedMap);
  }

  Future<void> _pickSinglePrayerTime(
    String prayerName,
    StateSetter setSheetState,
  ) async {
    final current =
        _prayerTimes[prayerName] ?? const TimeOfDay(hour: 12, minute: 0);
    final picked = await showTimePicker(
      context: context,
      initialTime: current,
      helpText: 'تعديل وقت $prayerName',
    );
    if (picked == null) return;

    final updated = Map<String, TimeOfDay>.from(_prayerTimes);
    updated[prayerName] = picked;

    setSheetState(() {
      _prayerTimes = updated;
    });
    await _applyManualPrayerTimes(updated, label: 'تعديل يدوي');
  }

  void _openManualPrayersSheet(
    Color primary,
    Color cardColor,
    Color textColor,
    Color subColor,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          final entries = _prayerTimes.entries.toList();
          return Directionality(
            textDirection: TextDirection.rtl,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.withOpacity(0.35),
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Icon(Icons.edit_calendar_rounded, color: primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'تعديل الأذان ومستوى الصوت لكل صلاة',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontWeight: FontWeight.bold,
                              fontSize: 16 *
                                  widget.appFontScale *
                                  widget.largeTextScale,
                              color: textColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'اختر طريقة الحساب المناسبة لبلدك أو اضغط على الوقت لتعديله يدوياً.',
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontSize: 12 * widget.appFontScale,
                        color: subColor,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: primary.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: primary.withOpacity(0.25)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          value: AzkariHubService.selectedCalculationMethodId,
                          isExpanded: true,
                          icon: Icon(
                            Icons.keyboard_arrow_down_rounded,
                            color: primary,
                          ),
                          items: AzkariHubService.calculationMethods
                              .map(
                                (m) => DropdownMenuItem<String>(
                                  value: m.id,
                                  child: Text(
                                    m.label,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 12.5 * widget.appFontScale,
                                      fontWeight: FontWeight.w600,
                                      color: textColor,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (val) async {
                            if (val == null) return;
                            await AzkariHubService.setCalculationMethodId(val);
                            final refreshed =
                                AzkariHubService.calculatePrayerTimesForDate(
                              latitude: AzkariHubService.userLatitude,
                              longitude: AzkariHubService.userLongitude,
                              date: DateTime.now(),
                              timeZoneOffsetHours:
                                  AzkariHubService.customTimeZoneOffsetHours,
                            );
                            if (sheetCtx.mounted) {
                              setSheetState(() {
                                _prayerTimes = refreshed;
                              });
                            }
                            if (mounted) {
                              setState(() {
                                _prayerTimes = refreshed;
                              });
                            }
                            unawaited(
                              _loadPrayersAndLocation(forceAutoCompute: true),
                            );
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    ...entries.map((entry) {
                      final hasVolume = _adhanVolumes.containsKey(entry.key);
                      final vol = _adhanVolumes[entry.key] ?? 0.85;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: primary.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: primary.withOpacity(0.22)),
                        ),
                        child: Column(
                          children: [
                            InkWell(
                              onTap: () =>
                                  _pickSinglePrayerTime(entry.key, setSheetState),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      entry.key,
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14 * widget.appFontScale,
                                        color: textColor,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _formatTimeFull(entry.value),
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5 * widget.appFontScale,
                                      color: primary,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(
                                    Icons.edit_rounded,
                                    size: 18,
                                    color: primary,
                                  ),
                                ],
                              ),
                            ),
                            if (hasVolume) ...[
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Icon(
                                    _volumeIcon(vol),
                                    size: 18,
                                    color: primary,
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Slider(
                                      value: vol,
                                      min: 0.0,
                                      max: 1.0,
                                      divisions: 20,
                                      activeColor: primary,
                                      onChanged: (v) async {
                                        setSheetState(() {
                                          _adhanVolumes = {
                                            ..._adhanVolumes,
                                            entry.key: v,
                                          };
                                        });
                                        await _setAdhanVolume(entry.key, v);
                                      },
                                    ),
                                  ),
                                  Text(
                                    _volumeLevelLabel(vol),
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 11.5 * widget.appFontScale,
                                      color: primary,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () async {
                              Navigator.pop(ctx);
                              await _loadPrayersAndLocation(
                                forceAutoCompute: true,
                              );
                            },
                            icon: const Icon(Icons.my_location_rounded, size: 18),
                            label: Text(
                              'حساب تلقائي',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton(
                            onPressed: () => Navigator.pop(ctx),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primary,
                              foregroundColor: Colors.white,
                            ),
                            child: Text(
                              'تم',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _loadPrayersAndLocation({bool forceAutoCompute = true}) async {
    if (_isRefreshingPrayers) return;
    if (mounted) setState(() => _isRefreshingPrayers = true);

    try {
      await AzkariHubService.loadSavedLocation();
      await AzkariHubService.loadCalculationMethodId();
      final prefs = await SharedPreferences.getInstance();
      final bool wasManual = forceAutoCompute
          ? false
          : (prefs.getBool(_manualPrayersModeKey) ?? _isManualPrayerMode);

      if (forceAutoCompute) {
        await _setManualPrayerMode(false);
      }

      if (wasManual && !forceAutoCompute) {
        final saved = await AzkariHubService.loadPrayerTimes();
        if (mounted) {
          setState(() {
            _prayerTimes = saved;
            _isManualPrayerMode = true;
            _locationLabel = 'تعديل يدوي';
          });
        }
        await _syncAdhanWithMap(saved);
        return;
      }

      final cachedBeforeSync =
          await AzkariHubService.getCachedOnlineTimesForDate(DateTime.now());
      final initialLocalTimes = cachedBeforeSync ??
          AzkariHubService.calculatePrayerTimesForDate(
            latitude: AzkariHubService.userLatitude,
            longitude: AzkariHubService.userLongitude,
            date: DateTime.now(),
            timeZoneOffsetHours: AzkariHubService.customTimeZoneOffsetHours,
          );
      if (mounted) {
        setState(() {
          _prayerTimes = Map<String, TimeOfDay>.from(initialLocalTimes);
          if (cachedBeforeSync != null) {
            _locationLabel =
                'مواقيت محفوظة (${AzkariHubService.resolveEffectiveMethod().label})';
          }
        });
      }

      Position? resolvedPos;
      bool missingGps = false;
      try {
        final serviceEnabled = await Geolocator.isLocationServiceEnabled();
        if (!serviceEnabled) {
          missingGps = true;
        } else {
          var permission = await Geolocator.checkPermission();
          if (permission == LocationPermission.denied && forceAutoCompute) {
            permission = await Geolocator.requestPermission();
          }

          if (permission == LocationPermission.always ||
              permission == LocationPermission.whileInUse) {
            Position? lastKnown;
            try {
              lastKnown = await Geolocator.getLastKnownPosition();
            } catch (_) {}
            try {
              resolvedPos = await Geolocator.getCurrentPosition(
                desiredAccuracy: LocationAccuracy.medium,
                timeLimit: const Duration(seconds: 6),
              );
            } catch (_) {
              resolvedPos = lastKnown;
            }
          } else {
            missingGps = true;
          }
        }
      } catch (_) {
        missingGps = true;
      }

      final double lat = resolvedPos?.latitude ?? AzkariHubService.userLatitude;
      final double lng = resolvedPos?.longitude ?? AzkariHubService.userLongitude;

      if (resolvedPos != null) {
        missingGps = false;
        await AzkariHubService.setUserLocation(
          latitude: resolvedPos.latitude,
          longitude: resolvedPos.longitude,
          overrideManual: forceAutoCompute,
        );
      }

      final bool syncedFromNet =
          await AzkariHubService.syncPrayerTimesFromInternet(
        force: forceAutoCompute,
      );
      final onlineToday =
          await AzkariHubService.getCachedOnlineTimesForDate(DateTime.now());

      final computedFallback = AzkariHubService.calculatePrayerTimesForDate(
        latitude: lat,
        longitude: lng,
        date: DateTime.now(),
        timeZoneOffsetHours: AzkariHubService.customTimeZoneOffsetHours,
      );

      final activeTimes = Map<String, TimeOfDay>.from(
        onlineToday ?? computedFallback,
      );
      if (!activeTimes.containsKey('الشروق') &&
          computedFallback['الشروق'] != null) {
        activeTimes['الشروق'] = computedFallback['الشروق']!;
      }

      await _setManualPrayerMode(false);
      await AzkariHubService.savePrayerTimes(activeTimes, markAsManual: false);
      await _syncAdhanWithMap(activeTimes);

      if (!mounted) return;
      final bool gotOnline = syncedFromNet || onlineToday != null;
      final String methodName =
          AzkariHubService.resolveEffectiveMethod(latitude: lat, longitude: lng)
              .label;
      setState(() {
        _prayerTimes = activeTimes;
        _locationUnavailable = missingGps;
        if (gotOnline && resolvedPos != null) {
          _locationLabel =
              'محدّث من الإنترنت • $methodName (${resolvedPos.latitude.toStringAsFixed(2)}°، ${resolvedPos.longitude.toStringAsFixed(2)}°)';
        } else if (gotOnline) {
          _locationLabel = 'محدّث من الإنترنت • $methodName';
        } else if (resolvedPos != null) {
          _locationLabel =
              'تلقائي ($methodName • ${resolvedPos.latitude.toStringAsFixed(2)}°، ${resolvedPos.longitude.toStringAsFixed(2)}°)';
        } else {
          _locationLabel = AzkariHubService.hasRealLocation
              ? 'حساب تلقائي للموقع المحفوظ ($methodName)'
              : 'حساب فلكي تلقائي — فعّل GPS لدقة الأذان ($methodName)';
        }
      });
    } catch (e) {
      debugPrint('تعذر تحديث مواقيت الصلاة: $e');
    } finally {
      if (mounted) setState(() => _isRefreshingPrayers = false);
    }
  }

  TodayHijriEvent _eventForHijriDay(int month, int day, String monthName) {
    final ev = HijriEventsRepository.eventForDay(
      month: month,
      day: day,
      monthName: monthName,
    );
    return TodayHijriEvent(
      hijriMonth: ev.hijriMonth,
      hijriDay: ev.hijriDay,
      title: ev.title,
      summary: ev.summary,
    );
  }

  String _formatTimeDigits(TimeOfDay tod) {
    var h12 = tod.hour % 12;
    if (h12 == 0) h12 = 12;
    return '${h12.toString().padLeft(2, '0')}:${tod.minute.toString().padLeft(2, '0')}';
  }

  String _formatTimeFull(TimeOfDay tod) {
    final period = tod.hour >= 12 ? 'م' : 'ص';
    return '${_formatTimeDigits(tod)} $period';
  }

  String _nextPrayerKey() {
    final now = TimeOfDay.now();
    final nowMins = now.hour * 60 + now.minute;
    for (final name in _adhanPrayers) {
      final t = _prayerTimes[name];
      if (t == null) continue;
      if ((t.hour * 60 + t.minute) > nowMins) return name;
    }
    return 'الفجر';
  }

  IconData _prayerIcon(String name) {
    switch (name) {
      case 'الفجر':
        return Icons.wb_twilight_rounded;
      case 'الظهر':
        return Icons.wb_sunny_rounded;
      case 'العصر':
        return Icons.cloud_rounded;
      case 'المغرب':
        return Icons.nights_stay_outlined;
      default:
        return Icons.dark_mode_rounded;
    }
  }

  int _statValue(List<String> keys, {int fallback = 0}) {
    for (final k in keys) {
      final val = _liveStats[k] ?? widget.stats[k];
      if (val != null && val > 0) return val;
    }
    for (final k in keys) {
      final val = _liveStats[k] ?? widget.stats[k];
      if (val != null) return val;
    }
    return fallback;
  }

  double _dynamicRingTargetProgress(int count, int baseGoal) {
    if (count <= 0) return 0.12;
    double scaleGoal = baseGoal <= 0 ? 100.0 : baseGoal.toDouble();
    final double val = count.toDouble();
    while (val > scaleGoal && scaleGoal < 1e15) {
      scaleGoal *= 10.0;
    }
    final ratio = (val / scaleGoal).clamp(0.0, 1.0);
    return (0.18 + (ratio * 0.80)).clamp(0.18, 0.98);
  }

  static String _formatCompactCount(int value) {
    if (value < 0) return '0';
    if (value >= 1000000000) {
      return '${(value / 1000000000).toStringAsFixed(1)}B';
    }
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    }
    if (value >= 100000) {
      return '${(value / 1000).round()}K';
    }
    if (value >= 10000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return '$value';
  }

  int _readStatFromMap(
    Map<String, int> map,
    List<String> keys, {
    int fallback = 0,
  }) {
    for (final k in keys) {
      final v = map[k];
      if (v != null && v > 0) return v;
    }
    return fallback;
  }

  void _openStatsSheet(
    Color primary,
    Color gold,
    Color cardColor,
    Color textColor,
    Color subColor,
  ) {
    _startFreshStatsAnimation(force: true);
    final int sheetSession = _animSessionId;
    var isSheetDisposed = false;
    final sheetStatsNotifier = ValueNotifier<Map<String, int>>(
      _mergeMonotonicStats(widget.stats, _liveStats),
    );
    unawaited(
      _refreshAllStatsFromHub(triggerAnim: false).then((_) {
        if (mounted && !isSheetDisposed) {
          sheetStatsNotifier.value =
              _mergeMonotonicStats(widget.stats, _liveStats);
        }
      }),
    );

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: ValueListenableBuilder<Map<String, int>>(
          valueListenable: sheetStatsNotifier,
          builder: (_, sheetMap, __) {
            final dhikrCount = _readStatFromMap(
              sheetMap,
              const ['adhkarCompleted', 'adhkar', 'dhikr', 'totalAdhkar'],
            );
            final tasbihCount = _readStatFromMap(
              sheetMap,
              const ['tasbihCount', 'tasbih', 'subhanallah'],
            );
            final storiesCount = _readStatFromMap(
              sheetMap,
              const ['storiesRead', 'stories', 'storyRead'],
            );
            final wirdCount = _readStatFromMap(
              sheetMap,
              const ['wirdCompleted', 'wird', 'wirdCount'],
            );
            final activeDays = _readStatFromMap(
              sheetMap,
              const ['activeDays'],
              fallback: 1,
            );
            final quranAyahs = _readStatFromMap(
              sheetMap,
              const ['quranAyahsRead'],
              fallback: _quranAyahsRead,
            );
            final quranPages = _readStatFromMap(
              sheetMap,
              const ['quranPagesRead'],
              fallback: _quranPagesRead,
            );
            final quranKhatmahs = _readStatFromMap(
              sheetMap,
              const ['quranKhatmahCount'],
              fallback: _quranKhatmahCount,
            );
            final quranLifetimePages = _readStatFromMap(
              sheetMap,
              const ['quranLifetimePagesRead'],
              fallback: _quranLifetimePagesRead,
            );
            final totalAll = dhikrCount + tasbihCount + storiesCount + wirdCount;

            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 26),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.withOpacity(0.35),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: primary.withOpacity(0.14),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(Icons.insights_rounded, color: primary),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'إحصائيات الذكر والتسبيح',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontWeight: FontWeight.bold,
                                fontSize: 17 *
                                    widget.appFontScale *
                                    widget.largeTextScale,
                                color: textColor,
                              ),
                            ),
                            Text(
                              'مجموع التفاعل: $totalAll • أيام النشاط: $activeDays',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 12.5 * widget.appFontScale,
                                color: subColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _buildStatRowTile(
                    icon: Icons.auto_awesome_rounded,
                    color: primary,
                    label: 'عدد الأذكار المكتملة',
                    value: dhikrCount,
                    textColor: textColor,
                    sessionId: sheetSession,
                  ),
                  _buildStatRowTile(
                    icon: Icons.fingerprint_rounded,
                    color: gold,
                    label: 'التسبيح',
                    value: tasbihCount,
                    textColor: textColor,
                    sessionId: sheetSession,
                  ),
                  _buildStatRowTile(
                    icon: Icons.spa_rounded,
                    color: const Color(0xFF0D9488),
                    label: 'قراءة الورد',
                    value: wirdCount,
                    textColor: textColor,
                    sessionId: sheetSession,
                    onTap: () {
                      Navigator.of(ctx).pop();
                      if (widget.onOpenWird != null) {
                        widget.onOpenWird!();
                      } else {
                        widget.onOpenNotif();
                      }
                    },
                  ),
                  _buildStatRowTile(
                    icon: Icons.menu_book_rounded,
                    color: const Color(0xFF6B7BA4),
                    label: 'قراءة القصص',
                    value: storiesCount,
                    textColor: textColor,
                    sessionId: sheetSession,
                  ),
                  _buildStatRowTile(
                    icon: Icons.auto_stories_rounded,
                    color: const Color(0xFFB55D66),
                    label: quranKhatmahs > 0
                        ? 'آيات القرآن • $quranKhatmahs ختمة ($quranLifetimePages ص إجمالاً)'
                        : 'آيات القرآن المقروءة ($quranPages / 604 صفحة)',
                    value: quranAyahs,
                    textColor: textColor,
                    sessionId: sheetSession,
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      widget.onOpenTasbih();
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    icon: const Icon(Icons.fingerprint_rounded),
                    label: Text(
                      'الانتقال إلى المسبحة الذكية',
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ).whenComplete(() {
      isSheetDisposed = true;
      sheetStatsNotifier.dispose();
    });
  }

  Widget _buildStatRowTile({
    required IconData icon,
    required Color color,
    required String label,
    required int value,
    required Color textColor,
    required int sessionId,
    VoidCallback? onTap,
  }) {
    final tile = Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.22)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                fontWeight: FontWeight.w700,
                fontSize: 13.5 * widget.appFontScale,
                color: textColor,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            decoration: BoxDecoration(
              color: color.withOpacity(0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: _AnimatedNumberLabel(
              value: value,
              animKey: 'sheet-$sessionId-$label-$value',
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                fontWeight: FontWeight.bold,
                fontSize: 14 * widget.appFontScale,
                color: color,
              ).copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 6),
            Icon(Icons.chevron_left_rounded, color: color, size: 18),
          ],
        ],
      ),
    );
    if (onTap == null) return tile;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: tile,
    );
  }

  void _openStorySheet(
    TodayStoryData story,
    Color primary,
    Color cardColor,
  ) async {
    await widget.onStoryRead();
    await _refreshAllStatsFromHub(triggerAnim: true);
    if (!mounted) return;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: cardColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 28),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.grey.withOpacity(0.4),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  story.title,
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontWeight: FontWeight.bold,
                    fontSize: 18 * widget.appFontScale * widget.largeTextScale,
                    color: primary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  story.fullText,
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 14.5 * widget.appFontScale,
                    height: 1.8,
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: primary.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    'الفائدة: ${story.lesson}',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5 * widget.appFontScale,
                      color: primary,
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

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final nowMinutes = now.hour * 60 + now.minute;
    final mMinutes =
        widget.morningAdhkarTime.hour * 60 + widget.morningAdhkarTime.minute;
    final eMinutes =
        widget.eveningAdhkarTime.hour * 60 + widget.eveningAdhkarTime.minute;
    final bool isMorning = mMinutes < eMinutes
        ? (nowMinutes >= mMinutes && nowMinutes < eMinutes)
        : (eMinutes < mMinutes
            ? !(nowMinutes >= eMinutes && nowMinutes < mMinutes)
            : (now.hour >= 3 && now.hour < 16));
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final Color pageBg = theme.scaffoldBackgroundColor;
    final Color cardBg = isDark ? AppColors.darkCard : AppColors.lightCard;
    final Color borderColor = isDark
        ? Colors.white.withOpacity(0.08)
        : Colors.black.withOpacity(0.06);
    final Color accent = theme.colorScheme.primary;
    final Color secondaryAccent =
        isDark ? AppColors.darkGold : AppColors.warmGold;
    final Color textColor = isDark ? AppColors.darkText : AppColors.lightText;
    final Color subColor =
        isDark ? AppColors.darkSubtext : AppColors.lightSubtext;

    final hijriInfo = HijriDateHelper.computeForDate(
      gregorianDate: now,
      dayOffset: _hijriDayOffset,
    );
    final hijriEvent = _eventForHijriDay(
      hijriInfo.month,
      hijriInfo.day,
      hijriInfo.monthName,
    );

    final dayIndex = DateUtils.dateOnly(now).millisecondsSinceEpoch ~/
        const Duration(days: 1).inMilliseconds;
    final todayStory = _stories[dayIndex % _stories.length];

    final dhikrCount =
        _statValue(['adhkarCompleted', 'adhkar', 'dhikr', 'totalAdhkar']);
    final tasbihCount = _statValue(['tasbihCount', 'tasbih', 'subhanallah']);
    final wirdCount = _statValue(['wirdCompleted', 'wird', 'wirdCount']);
    final storiesCount = _statValue(['storiesRead', 'stories', 'storyRead']);
    final wirdAndStoriesCount = wirdCount + storiesCount;

    final nextPrayer = _nextPrayerKey();
    final sunriseTime = _prayerTimes['الشروق'];

    final services = <({
      String title,
      String sub,
      IconData icon,
      Color color,
      VoidCallback onTap,
    })>[
      (
        title: 'الأذكار',
        sub: 'حصن المسلم',
        icon: Icons.auto_awesome_rounded,
        color: accent,
        onTap: () => widget.onOpenAdhkarSection(0),
      ),
      (
        title: 'المسبحة',
        sub: 'إلكترونية',
        icon: Icons.fingerprint_rounded,
        color: const Color(0xFF10B981),
        onTap: widget.onOpenTasbih,
      ),
      (
        title: 'القبلة',
        sub: 'تحديد دقيق',
        icon: Icons.explore_rounded,
        color: const Color(0xFF38BDF8),
        onTap: widget.onOpenQibla,
      ),
      (
        title: 'أذكار الصباح',
        sub: 'بداية اليوم',
        icon: Icons.wb_sunny_rounded,
        color: secondaryAccent,
        onTap: () => widget.onOpenAdhkarSection(1),
      ),
      (
        title: 'أذكار المساء',
        sub: 'سكينة المساء',
        icon: Icons.nights_stay_rounded,
        color: const Color(0xFF818CF8),
        onTap: () => widget.onOpenAdhkarSection(2),
      ),
      (
        title: 'الرقية الشرعية',
        sub: 'تحصين وشفاء',
        icon: Icons.shield_rounded,
        color: const Color(0xFF34D399),
        onTap: () => widget.onOpenAdhkarSection(3),
      ),
      (
        title: 'الجمعة',
        sub: 'الكهف والدخان',
        icon: Icons.mosque_rounded,
        color: secondaryAccent,
        onTap: () => widget.onOpenAdhkarSection(5),
      ),
      (
        title: 'بعد الصلاة',
        sub: 'أوراد الفريضة',
        icon: Icons.menu_book_rounded,
        color: const Color(0xFFFB7185),
        onTap: () => widget.onOpenAdhkarSection(6),
      ),
      (
        title: 'أدعية مأثورة',
        sub: 'جوامع الدعاء',
        icon: Icons.favorite_rounded,
        color: accent,
        onTap: () => widget.onOpenAdhkarSection(4),
      ),
      (
        title: 'الاستخارة',
        sub: 'الدعاء والنية',
        icon: Icons.lightbulb_outline_rounded,
        color: secondaryAccent,
        onTap: () => widget.onOpenAdhkarSection(7),
      ),
      (
        title: 'دعاء السفر',
        sub: 'سنن الطريق',
        icon: Icons.flight_takeoff_rounded,
        color: const Color(0xFF06B6D4),
        onTap: () => widget.onOpenAdhkarSection(8),
      ),
      if (widget.onOpenQuran != null)
        (
          title: 'المصحف الشريف',
          sub: 'قراءة بلا نت',
          icon: Icons.auto_stories_rounded,
          color: const Color(0xFFB55D66),
          onTap: widget.onOpenQuran!,
        ),
      (
        title: 'الإشعارات',
        sub: 'الورد والأذان',
        icon: Icons.notifications_active_rounded,
        color: const Color(0xFF8C7DB5),
        onTap: widget.onOpenNotif,
      ),
      if (widget.onOpenSettings != null)
        (
          title: 'الإعدادات',
          sub: 'المظهر والصوت',
          icon: Icons.settings_rounded,
          color: const Color(0xFF5A6D7E),
          onTap: widget.onOpenSettings!,
        ),
    ];

    return Container(
      color: pageBg,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  isMorning ? 'صباح الخير والبركة' : 'مساء النور والسكينة',
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontWeight: FontWeight.bold,
                    fontSize: 16 * widget.appFontScale * widget.largeTextScale,
                    color: textColor,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _openHijriOffsetSheet(
                  accent,
                  cardBg,
                  textColor,
                  subColor,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withOpacity(0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: accent.withOpacity(0.28)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        hijriInfo.fullArabic,
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 11.5 * widget.appFontScale,
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.tune_rounded, size: 14, color: accent),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _buildHeroCard(
                  badge: isMorning ? 'الصباح' : 'المساء',
                  title: isMorning ? 'أذكار الصباح' : 'أذكار المساء',
                  subtitle: 'تخصيص الوقت من الإعدادات',
                  actionText: 'ابدأ الآن',
                  icon: isMorning
                      ? Icons.wb_sunny_rounded
                      : Icons.nights_stay_rounded,
                  colors: [accent, accent.withOpacity(0.72)],
                  onTap: () => widget.onOpenAdhkarSection(isMorning ? 1 : 2),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildHeroCard(
                  badge: 'تفاعل اليوم',
                  title: 'المسبحة والورد',
                  subtitle: 'التسبيح: $tasbihCount • الورد: $wirdCount',
                  actionText: 'سبّح الآن',
                  icon: Icons.fingerprint_rounded,
                  colors: [
                    secondaryAccent,
                    isDark ? const Color(0xFF1E293B) : const Color(0xFF146C43),
                  ],
                  onTap: widget.onOpenTasbih,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Icon(Icons.access_time_filled_rounded, color: accent, size: 18),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'مواقيت الصلاة اليوم',
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontWeight: FontWeight.bold,
                    fontSize: 15 * widget.appFontScale,
                    color: textColor,
                  ),
                ),
              ),
              if (sunriseTime != null)
                Text(
                  'الشروق ${_formatTimeFull(sunriseTime)}',
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 11 * widget.appFontScale,
                    color: subColor,
                  ),
                ),
              const SizedBox(width: 4),
              InkWell(
                onTap: () => _openManualPrayersSheet(
                  accent,
                  cardBg,
                  textColor,
                  subColor,
                ),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: Icon(Icons.edit_rounded, size: 17, color: accent),
                ),
              ),
              InkWell(
                onTap: _isRefreshingPrayers
                    ? null
                    : () => _loadPrayersAndLocation(forceAutoCompute: true),
                borderRadius: BorderRadius.circular(10),
                child: Padding(
                  padding: const EdgeInsets.all(5),
                  child: _isRefreshingPrayers
                      ? SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: accent,
                          ),
                        )
                      : Icon(Icons.refresh_rounded, size: 18, color: accent),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  _locationLabel,
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 11 * widget.appFontScale,
                    color: _locationUnavailable ? secondaryAccent : subColor,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: _isRefreshingPrayers ? null : _enableGpsAndRefresh,
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: accent.withOpacity(0.35)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.my_location_rounded, size: 13, color: accent),
                      const SizedBox(width: 4),
                      Text(
                        _locationUnavailable ? 'تفعيل GPS' : 'تحديث GPS',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 10.5 * widget.appFontScale,
                          fontWeight: FontWeight.bold,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: _adhanPrayers.map((name) {
              final tod = _prayerTimes[name] ??
                  const TimeOfDay(hour: 12, minute: 0);
              final isNext = name == nextPrayer;
              final period = tod.hour >= 12 ? 'م' : 'ص';
              return Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2.5),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => _openManualPrayersSheet(
                      accent,
                      cardBg,
                      textColor,
                      subColor,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        vertical: 11,
                        horizontal: 4,
                      ),
                      decoration: BoxDecoration(
                        color: isNext ? accent : cardBg,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: isNext ? accent : borderColor,
                          width: isNext ? 1.4 : 1.0,
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            _prayerIcon(name),
                            size: 16,
                            color: isNext ? Colors.white : accent,
                          ),
                          const SizedBox(height: 5),
                          Text(
                            name,
                            maxLines: 1,
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontWeight: FontWeight.bold,
                              fontSize: 11.5 * widget.appFontScale,
                              color: isNext ? Colors.white : textColor,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _formatTimeDigits(tod),
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontWeight: FontWeight.bold,
                              fontSize: 12 * widget.appFontScale,
                              color: isNext ? Colors.white : textColor,
                            ),
                          ),
                          Text(
                            period,
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 10 * widget.appFontScale,
                              color: isNext
                                  ? Colors.white.withOpacity(0.85)
                                  : subColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _openStatsSheet(
              accent,
              secondaryAccent,
              cardBg,
              textColor,
              subColor,
            ),
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 18),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: borderColor),
                boxShadow: [
                  BoxShadow(
                    color: isDark
                        ? Colors.black.withOpacity(0.32)
                        : Colors.black.withOpacity(0.06),
                    blurRadius: 12,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.insights_rounded, color: accent, size: 19),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'إحصائيات الذكر والتسبيح',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 14 * widget.appFontScale,
                            color: textColor,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: () => _openStatsSheet(
                          accent,
                          secondaryAccent,
                          cardBg,
                          textColor,
                          subColor,
                        ),
                        child: Text(
                          'تفاصيل',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 12 * widget.appFontScale,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Column(
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: _buildGlowingStatRing(
                              label: 'الأذكار',
                              count: dhikrCount,
                              baseGoal: 100,
                              diameter: 102,
                              withTicks: false,
                              icon: Icons.auto_awesome_rounded,
                              color: const Color(0xFF7E5BA6),
                              textColor: textColor,
                              isDark: isDark,
                              onTap: () => widget.onOpenAdhkarSection(0),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _buildGlowingStatRing(
                              label: 'تسبيح',
                              count: tasbihCount,
                              baseGoal: 100,
                              diameter: 102,
                              withTicks: true,
                              icon: Icons.fingerprint_rounded,
                              color: secondaryAccent,
                              textColor: textColor,
                              isDark: isDark,
                              onTap: widget.onOpenTasbih,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: _buildGlowingStatRing(
                              label: 'الورد والقصص',
                              count: wirdAndStoriesCount,
                              baseGoal: 100,
                              diameter: 102,
                              withTicks: false,
                              icon: Icons.menu_book_rounded,
                              color: const Color(0xFF4F8E72),
                              textColor: textColor,
                              isDark: isDark,
                              onTap: () {
                                if (widget.onOpenWird != null) {
                                  widget.onOpenWird!();
                                } else {
                                  widget.onOpenNotif();
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _buildGlowingStatRing(
                              label: _quranKhatmahCount > 0
                                  ? 'القرآن • خ$_quranKhatmahCount'
                                  : 'القرآن',
                              subLabel: '$_quranPagesRead / 604 ص',
                              count: _quranAyahsRead,
                              baseGoal: 6236,
                              customProgress: _quranPagesRead <= 0
                                  ? 0.0
                                  : (_quranPagesRead / 604.0).clamp(0.03, 1.0),
                              diameter: 102,
                              withTicks: true,
                              icon: Icons.auto_stories_rounded,
                              color: const Color(0xFFB55D66),
                              textColor: textColor,
                              isDark: isDark,
                              onTap: () {
                                if (widget.onOpenQuran != null) {
                                  widget.onOpenQuran!();
                                } else {
                                  _openStatsSheet(
                                    accent,
                                    secondaryAccent,
                                    cardBg,
                                    textColor,
                                    subColor,
                                  );
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Icon(Icons.grid_view_rounded, color: accent, size: 18),
              const SizedBox(width: 6),
              Text(
                'خدمات أذكاري',
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontWeight: FontWeight.bold,
                  fontSize: 15 * widget.appFontScale,
                  color: textColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: services.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 9,
              crossAxisSpacing: 9,
              childAspectRatio: 0.96,
            ),
            itemBuilder: (_, idx) {
              final item = services[idx];
              return InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: item.onTap,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderColor),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: item.color.withOpacity(0.15),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(item.icon, color: item.color, size: 22),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontWeight: FontWeight.bold,
                          fontSize: 12 * widget.appFontScale,
                          color: textColor,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 10 * widget.appFontScale,
                          color: subColor,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: accent.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.calendar_month_rounded,
                        color: accent,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'في مثل هذا التاريخ (${hijriInfo.day} ${hijriInfo.monthName})',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5 * widget.appFontScale,
                          color: textColor,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip:
                          'ضبط التاريخ (${_hijriDayOffset >= 0 ? '+$_hijriDayOffset' : '$_hijriDayOffset'} يوم)',
                      icon: Icon(Icons.tune_rounded, color: accent, size: 19),
                      onPressed: () => _openHijriOffsetSheet(
                        accent,
                        cardBg,
                        textColor,
                        subColor,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  hijriEvent.title,
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5 * widget.appFontScale,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  hijriEvent.summary,
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 12.5 * widget.appFontScale,
                    height: 1.6,
                    color: subColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_stories_rounded, color: accent, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'قصة اليوم: ${todayStory.title}',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontWeight: FontWeight.bold,
                          fontSize: 14.5 * widget.appFontScale,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  todayStory.excerpt,
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 16.5 * widget.appFontScale,
                    height: 1.7,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'فائدة: ${todayStory.lesson}',
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 12.5 * widget.appFontScale,
                    color: subColor,
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _openStorySheet(
                      todayStory,
                      accent,
                      cardBg,
                    ),
                    icon: Icon(Icons.menu_book_rounded, color: accent, size: 18),
                    label: Text(
                      'قراءة القصة كاملة',
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontWeight: FontWeight.bold,
                        color: accent,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHeroCard({
    required String badge,
    required String title,
    required String subtitle,
    required String actionText,
    required IconData icon,
    required List<Color> colors,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(13),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topRight,
            end: Alignment.bottomLeft,
            colors: colors,
          ),
          borderRadius: BorderRadius.circular(20),
          border: widget.showOrnamentation
              ? Border.all(color: Colors.white.withOpacity(0.18), width: 1.1)
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    badge,
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 10 * widget.appFontScale,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                const Spacer(),
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: Colors.white, size: 17),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                fontWeight: FontWeight.bold,
                fontSize: 15.5 * widget.appFontScale,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                fontSize: 11 * widget.appFontScale,
                color: Colors.white.withOpacity(0.84),
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.22),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      actionText,
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontSize: 11 * widget.appFontScale,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                  const Icon(
                    Icons.chevron_left_rounded,
                    color: Colors.white,
                    size: 16,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGlowingStatRing({
    required String label,
    String? subLabel,
    required int count,
    required int baseGoal,
    double? customProgress,
    required double diameter,
    required bool withTicks,
    required IconData icon,
    required Color color,
    required Color textColor,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final safeCount = count < 0 ? 0 : count;
    final double targetProgress =
        customProgress ?? _dynamicRingTargetProgress(safeCount, baseGoal);
    final int animDurationMs =
        safeCount == 0 ? 450 : (safeCount * 15).clamp(750, 1450);
    return RepaintBoundary(
      child: InkWell(
        borderRadius: BorderRadius.circular(99),
        onTap: onTap,
        child: Center(
          child: Container(
            width: diameter,
            height: diameter,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: color.withOpacity(isDark ? 0.24 : 0.14),
                  blurRadius: 14,
                  spreadRadius: 0.5,
                ),
              ],
            ),
            child: TweenAnimationBuilder<double>(
              key: ValueKey<String>(
                'ring_${_animSessionId}_${label}_$safeCount',
              ),
              tween: Tween<double>(begin: 0.0, end: 1.0),
              duration: Duration(milliseconds: animDurationMs),
              curve: Curves.easeOutCubic,
              builder: (context, t, _) {
                final animatedProgress = targetProgress * t;
                final animatedCount = (safeCount * t).round();
                return CustomPaint(
                  painter: _StatGlowRingPainter(
                    progress: animatedProgress,
                    color: color,
                    isDark: isDark,
                    withTicks: withTicks,
                  ),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: color.withOpacity(0.18),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(icon, size: 14, color: color),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              _formatCompactCount(animatedCount),
                              maxLines: 1,
                              softWrap: false,
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontWeight: FontWeight.w800,
                                fontSize: 16.5 * widget.appFontScale,
                                height: 1.08,
                                color: isDark ? Colors.white : textColor,
                              ).copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontWeight: FontWeight.w700,
                              fontSize: 9.8 * widget.appFontScale,
                              height: 1.1,
                              color: color,
                            ),
                          ),
                          if (subLabel != null && subLabel.isNotEmpty)
                            Text(
                              subLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontWeight: FontWeight.w600,
                                fontSize: 8.6 * widget.appFontScale,
                                height: 1.08,
                                color: isDark
                                    ? Colors.white70
                                    : textColor.withOpacity(0.68),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _StatGlowRingPainter extends CustomPainter {
  final double progress;
  final Color color;
  final bool isDark;
  final bool withTicks;

  const _StatGlowRingPainter({
    required this.progress,
    required this.color,
    required this.isDark,
    required this.withTicks,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 6;

    final fillPaint = Paint()
      ..color = isDark
          ? Color.alphaBlend(color.withOpacity(0.11), const Color(0xFF101B2E))
          : Color.alphaBlend(color.withOpacity(0.08), Colors.white);
    canvas.drawCircle(center, radius, fillPaint);

    if (withTicks) {
      final tickPaint = Paint()
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round
        ..color = color.withOpacity(isDark ? 0.30 : 0.25);
      const tickCount = 24;
      for (int i = 0; i < tickCount; i++) {
        final angle = (2 * math.pi * i) / tickCount;
        final p1 = Offset(
          center.dx + (radius - 7) * math.cos(angle),
          center.dy + (radius - 7) * math.sin(angle),
        );
        final p2 = Offset(
          center.dx + (radius - 4) * math.cos(angle),
          center.dy + (radius - 4) * math.sin(angle),
        );
        canvas.drawLine(p1, p2, tickPaint);
      }
    }

    final trackPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5.5
      ..color = color.withOpacity(isDark ? 0.16 : 0.12);
    canvas.drawCircle(center, radius, trackPaint);

    final safeProgress = progress.clamp(0.0, 1.0);
    if (safeProgress > 0.01) {
      final glowPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 8.5
        ..strokeCap = StrokeCap.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5.0)
        ..color = color.withOpacity(0.55);

      final arcPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5.5
        ..strokeCap = StrokeCap.round
        ..color = color;

      final rect = Rect.fromCircle(center: center, radius: radius);
      final sweep = 2 * math.pi * safeProgress;
      canvas.drawArc(rect, -math.pi / 2, sweep, false, glowPaint);
      canvas.drawArc(rect, -math.pi / 2, sweep, false, arcPaint);

      final endAngle = (-math.pi / 2) + sweep;
      final tipCenter = Offset(
        center.dx + radius * math.cos(endAngle),
        center.dy + radius * math.sin(endAngle),
      );
      canvas.drawCircle(
        tipCenter,
        4.0,
        Paint()..color = Colors.white.withOpacity(0.92),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StatGlowRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.color != color ||
        oldDelegate.isDark != isDark ||
        oldDelegate.withTicks != withTicks;
  }
}

class _AnimatedNumberLabel extends StatelessWidget {
  final int value;
  final String animKey;
  final TextStyle style;

  const _AnimatedNumberLabel({
    required this.value,
    required this.animKey,
    required this.style,
  });

  @override
  Widget build(BuildContext context) {
    final safeTarget = value < 0 ? 0 : value;
    final durationMs =
        safeTarget == 0 ? 450 : (safeTarget * 15).clamp(750, 1450);

    return TweenAnimationBuilder<double>(
      key: ValueKey<String>(animKey),
      tween: Tween<double>(begin: 0, end: safeTarget.toDouble()),
      duration: Duration(milliseconds: durationMs),
      curve: Curves.easeOutCubic,
      builder: (context, animatedVal, _) {
        final displayInt = animatedVal.round();
        return Text(
          '$displayInt',
          maxLines: 1,
          softWrap: false,
          overflow: TextOverflow.fade,
          style: style,
        );
      },
    );
  }
}
