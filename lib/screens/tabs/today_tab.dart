import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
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
  final void Function(int sectionIndex) onOpenAdhkarSection;
  final VoidCallback onOpenTasbih;
  final VoidCallback onOpenQibla;
  final VoidCallback onOpenNotif;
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
    required this.onOpenAdhkarSection,
    required this.onOpenTasbih,
    required this.onOpenQibla,
    required this.onOpenNotif,
    required this.onStoryRead,
  });

  @override
  State<TodayTab> createState() => _TodayTabState();
}

class _TodayTabState extends State<TodayTab> {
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
  int _hijriDayOffset = 0;
  int _animSessionId = 0;
  Map<String, int> _liveStats = <String, int>{};
  StreamSubscription<dynamic>? _historySub;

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
      excerpt: 'من صلى على النبي ﷺ صلاةً واحدة صلى الله عليه بها عشراً.',
      fullText:
          'سأل أبيّ بن كعب رضي الله عنه النبي ﷺ عن كثرة الصلاة عليه، فقال النبي ﷺ: إذن تُكفى همّك ويُغفر ذنبك.',
      lesson:
          'الإكثار من الصلاة والسلام على رسول الله ﷺ كفاية للهم ومغفرة للذنب.',
    ),
  ];

  @override
  void initState() {
    super.initState();
    _liveStats = Map<String, int>.from(widget.stats);
    _animSessionId++;
    _loadHijriOffset();
    _loadAdhanVolumes();
    _refreshTasbihFromHub(triggerAnim: true);
    _historySub = AzkariHubService.historyStream.listen((_) {
      _refreshTasbihFromHub(triggerAnim: true);
    });
    _loadPrayersAndLocation(forceAutoCompute: false);
  }

  @override
  void didUpdateWidget(covariant TodayTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    final bool enteredTab = !oldWidget.isTabActive && widget.isTabActive;
    if (widget.stats != oldWidget.stats || enteredTab) {
      setState(() {
        _liveStats = {
          ..._liveStats,
          ...widget.stats,
        };
        _animSessionId++;
      });
    }
  }

  @override
  void dispose() {
    _historySub?.cancel();
    super.dispose();
  }

  Future<void> _refreshTasbihFromHub({bool triggerAnim = false}) async {
    try {
      final rawTotal = await AzkariHubService.getTasbihCount();
      final int tasbihTotal = rawTotal is int ? rawTotal : 0;
      if (!mounted) return;
      final current =
          _liveStats['tasbihCount'] ?? widget.stats['tasbihCount'] ?? 0;
      final nextTasbih = tasbihTotal > current ? tasbihTotal : current;
      setState(() {
        _liveStats = {
          ..._liveStats,
          ...widget.stats,
          'tasbihCount': nextTasbih,
        };
        if (triggerAnim) {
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

  Future<void> _cycleHijriOffset() async {
    final int nextOffset = _hijriDayOffset == 0
        ? 1
        : (_hijriDayOffset == 1 ? -1 : 0);
    final saved = await HijriDateHelper.saveOffset(nextOffset);
    if (mounted) {
      setState(() => _hijriDayOffset = saved);
    }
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
                            style: TextStyle(
                              fontFamily: widget.fontFamily,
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
                      'اضغط على الوقت لتعديله، واسحب المقياس لتحديد مستوى صوت كل أذان.',
                      style: TextStyle(
                        fontFamily: widget.fontFamily,
                        fontSize: 12 * widget.appFontScale,
                        color: subColor,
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
                                      style: TextStyle(
                                        fontFamily: widget.fontFamily,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14 * widget.appFontScale,
                                        color: textColor,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    _formatTimeFull(entry.value),
                                    style: TextStyle(
                                      fontFamily: widget.fontFamily,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5 * widget.appFontScale,
                                      color: primary,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Icon(Icons.edit_rounded, size: 18, color: primary),
                                ],
                              ),
                            ),
                            if (hasVolume) ...[
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Icon(_volumeIcon(vol), size: 18, color: primary),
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
                                    style: TextStyle(
                                      fontFamily: widget.fontFamily,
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
                              style: TextStyle(
                                fontFamily: widget.fontFamily,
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
                              style: TextStyle(
                                fontFamily: widget.fontFamily,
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
      final prefs = await SharedPreferences.getInstance();
      final bool wasManual = forceAutoCompute
          ? false
          : (prefs.getBool(_manualPrayersModeKey) ?? _isManualPrayerMode);

      if (forceAutoCompute) {
        await _setManualPrayerMode(false);
      }

      final saved = await AzkariHubService.loadPrayerTimes();
      if (mounted) {
        setState(() {
          _prayerTimes = saved;
          _isManualPrayerMode = wasManual;
          _locationLabel = wasManual ? 'تعديل يدوي' : 'المواقيت المحفوظة';
        });
      }
      await _syncAdhanWithMap(saved);

      if (wasManual && !forceAutoCompute) return;

      Position? resolvedPos;
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (serviceEnabled) {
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
        }
      }

      if (resolvedPos != null) {
        await AzkariHubService.setUserLocation(
          latitude: resolvedPos.latitude,
          longitude: resolvedPos.longitude,
          overrideManual: forceAutoCompute,
        );
        await AzkariHubService.syncPrayerTimesFromInternet(force: forceAutoCompute);
        final onlineToday =
            await AzkariHubService.getCachedOnlineTimesForDate(DateTime.now());
        final computed = onlineToday ??
            AzkariHubService.calculatePrayerTimesForDate(
              latitude: resolvedPos.latitude,
              longitude: resolvedPos.longitude,
              date: DateTime.now(),
            );
        final sunriseOnly = _computePrayers(
          resolvedPos.latitude,
          resolvedPos.longitude,
        )['الشروق'];
        final merged = Map<String, TimeOfDay>.from(computed);
        if (sunriseOnly != null) {
          merged['الشروق'] = sunriseOnly;
        }
        await _setManualPrayerMode(false);
        await AzkariHubService.syncPrayerReminders(customTimes: merged);
        await _syncAdhanWithMap(merged);
        if (!mounted) return;
        setState(() {
          _locationLabel =
              '(${resolvedPos!.latitude.toStringAsFixed(2)}°، ${resolvedPos.longitude.toStringAsFixed(2)}°)';
          _prayerTimes = merged;
        });
        return;
      }

      final syncedFromNet = await AzkariHubService.syncPrayerTimesFromInternet(
        force: forceAutoCompute,
      );
      final cachedOnline =
          await AzkariHubService.getCachedOnlineTimesForDate(DateTime.now());
      final fallbackComputed = AzkariHubService.calculatePrayerTimesForDate(
        latitude: AzkariHubService.userLatitude,
        longitude: AzkariHubService.userLongitude,
        date: DateTime.now(),
        timeZoneOffsetHours: AzkariHubService.customTimeZoneOffsetHours,
      );
      final activeTimes = Map<String, TimeOfDay>.from(
        cachedOnline ?? fallbackComputed,
      );
      final sunriseOnly = _computePrayers(
        AzkariHubService.userLatitude,
        AzkariHubService.userLongitude,
      )['الشروق'];
      if (sunriseOnly != null) {
        activeTimes['الشروق'] = sunriseOnly;
      }

      await AzkariHubService.syncPrayerReminders(customTimes: activeTimes);
      await _syncAdhanWithMap(activeTimes);

      if (!mounted) return;
      setState(() {
        _prayerTimes = activeTimes;
        _locationLabel = syncedFromNet || cachedOnline != null
            ? 'محدّث من الإنترنت (GPS متوقف)'
            : (AzkariHubService.hasRealLocation
                ? 'حساب تلقائي للموقع المحفوظ (GPS متوقف)'
                : 'GPS متوقف • التوقيت الافتراضي');
      });
    } catch (e) {
      debugPrint('تعذر تحديث مواقيت الصلاة: $e');
    } finally {
      if (mounted) setState(() => _isRefreshingPrayers = false);
    }
  }

  double _degToRad(double deg) => deg * math.pi / 180.0;
  double _radToDeg(double rad) => rad * 180.0 / math.pi;

  TimeOfDay _hoursToTimeOfDay(double hours) {
    final norm = ((hours % 24.0) + 24.0) % 24.0;
    var h = norm.floor();
    var m = ((norm - h) * 60.0).round();
    if (m == 60) {
      m = 0;
      h = (h + 1) % 24;
    }
    return TimeOfDay(hour: h, minute: m);
  }

  double _hourAngleForAltitude(
    double latRad,
    double declRad,
    double altitudeDeg,
  ) {
    final altRad = _degToRad(altitudeDeg);
    final denom = math.cos(latRad) * math.cos(declRad);
    if (denom.abs() < 1e-9) return 0.0;
    final cosHa = ((math.sin(altRad) - math.sin(latRad) * math.sin(declRad)) /
            denom)
        .clamp(-1.0, 1.0);
    return _radToDeg(math.acos(cosHa)) / 15.0;
  }

  double _resolveTimezoneOffsetHours(DateTime date, double lng) {
    final offsetMins = date.timeZoneOffset.inMinutes;
    if (offsetMins != 0) return offsetMins / 60.0;
    return (lng / 15.0).roundToDouble();
  }

  (double eqTimeMinutes, double declRad) _solarCoordsForDayFraction(
    int doy,
    double approxLocalHour,
    double tzHours,
    double lng,
  ) {
    final utcHour = approxLocalHour - tzHours;
    final g = (2.0 * math.pi / 365.0) * ((doy - 1) + ((utcHour - 12.0) / 24.0));
    final eqTimeMinutes = 229.18 *
        (0.000075 +
            0.001868 * math.cos(g) -
            0.032077 * math.sin(g) -
            0.014615 * math.cos(2.0 * g) -
            0.040849 * math.sin(2.0 * g));
    final declRad = 0.006918 -
        0.399912 * math.cos(g) +
        0.070257 * math.sin(g) -
        0.006758 * math.cos(2.0 * g) +
        0.000907 * math.sin(2.0 * g) -
        0.002697 * math.cos(3.0 * g) +
        0.00148 * math.sin(3.0 * g);
    return (eqTimeMinutes, declRad);
  }

  Map<String, TimeOfDay> _computePrayers(
    double lat,
    double lng, {
    DateTime? date,
  }) {
    final targetDate = date ?? DateTime.now();
    final doy = DateTime.utc(targetDate.year, targetDate.month, targetDate.day)
            .difference(DateTime.utc(targetDate.year, 1, 1))
            .inDays +
        1;
    final latRad = _degToRad(lat);
    final tzHours = _resolveTimezoneOffsetHours(targetDate, lng);

    final (eqDhuhr, _) = _solarCoordsForDayFraction(doy, 12.0, tzHours, lng);
    final dhuhr = 12.0 + tzHours - (lng / 15.0) - (eqDhuhr / 60.0);

    final (eqSunrise, declSunrise) =
        _solarCoordsForDayFraction(doy, 6.0, tzHours, lng);
    final dhuhrSunrise = 12.0 + tzHours - (lng / 15.0) - (eqSunrise / 60.0);
    final sunrise =
        dhuhrSunrise - _hourAngleForAltitude(latRad, declSunrise, -0.833);

    final (eqFajr, declFajr) =
        _solarCoordsForDayFraction(doy, 5.0, tzHours, lng);
    final dhuhrFajr = 12.0 + tzHours - (lng / 15.0) - (eqFajr / 60.0);
    final fajr = dhuhrFajr - _hourAngleForAltitude(latRad, declFajr, -18.5);

    final (eqAsr, declAsr) =
        _solarCoordsForDayFraction(doy, 15.5, tzHours, lng);
    final dhuhrAsr = 12.0 + tzHours - (lng / 15.0) - (eqAsr / 60.0);
    final zenithDistRad = (latRad - declAsr).abs();
    final asrAltitudeRad = math.atan(1.0 / (1.0 + math.tan(zenithDistRad)));
    final asr = dhuhrAsr +
        _hourAngleForAltitude(latRad, declAsr, _radToDeg(asrAltitudeRad));

    final (eqSunset, declSunset) =
        _solarCoordsForDayFraction(doy, 18.0, tzHours, lng);
    final dhuhrSunset = 12.0 + tzHours - (lng / 15.0) - (eqSunset / 60.0);
    final sunset =
        dhuhrSunset + _hourAngleForAltitude(latRad, declSunset, -0.833);
    final maghrib = sunset + (2.0 / 60.0);

    final isha = maghrib + 1.5;

    return {
      'الفجر': _hoursToTimeOfDay(fajr),
      'الشروق': _hoursToTimeOfDay(sunrise),
      'الظهر': _hoursToTimeOfDay(dhuhr),
      'العصر': _hoursToTimeOfDay(asr),
      'المغرب': _hoursToTimeOfDay(maghrib),
      'العشاء': _hoursToTimeOfDay(isha),
    };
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

  void _openStatsSheet(
    Color primary,
    Color gold,
    Color cardColor,
    Color textColor,
    Color subColor,
  ) {
    _refreshTasbihFromHub(triggerAnim: true);
    final dhikrCount =
        _statValue(['adhkarCompleted', 'adhkar', 'dhikr', 'totalAdhkar']);
    final tasbihCount = _statValue(['tasbihCount', 'tasbih', 'subhanallah']);
    final storiesCount = _statValue(['storiesRead', 'stories', 'storyRead']);
    final wirdCount = _statValue(['wirdCompleted', 'wird', 'wirdCount']);
    final activeDays = _statValue(['activeDays'], fallback: 1);
    final totalAll = dhikrCount + tasbihCount + storiesCount + wirdCount;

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
                          style: TextStyle(
                            fontFamily: widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize:
                                17 * widget.appFontScale * widget.largeTextScale,
                            color: textColor,
                          ),
                        ),
                        Text(
                          'مجموع التفاعل: $totalAll • أيام النشاط: $activeDays',
                          style: TextStyle(
                            fontFamily: widget.fontFamily,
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
              ),
              _buildStatRowTile(
                icon: Icons.fingerprint_rounded,
                color: gold,
                label: 'التسبيح',
                value: tasbihCount,
                textColor: textColor,
              ),
              _buildStatRowTile(
                icon: Icons.spa_rounded,
                color: const Color(0xFF0D9488),
                label: 'الورد المكتمل',
                value: wirdCount,
                textColor: textColor,
              ),
              _buildStatRowTile(
                icon: Icons.menu_book_rounded,
                color: const Color(0xFF6366F1),
                label: 'القصص المقروءة',
                value: storiesCount,
                textColor: textColor,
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
                  style: TextStyle(
                    fontFamily: widget.fontFamily,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStatRowTile({
    required IconData icon,
    required Color color,
    required String label,
    required int value,
    required Color textColor,
  }) {
    return Container(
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
              style: TextStyle(
                fontFamily: widget.fontFamily,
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
              animKey: '$_animSessionId-$label-$value',
              style: TextStyle(
                fontFamily: widget.fontFamily,
                fontWeight: FontWeight.bold,
                fontSize: 14 * widget.appFontScale,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openStorySheet(
    TodayStoryData story,
    Color primary,
    Color cardColor,
  ) async {
    await widget.onStoryRead();
    await _refreshTasbihFromHub(triggerAnim: true);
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
                  style: TextStyle(
                    fontFamily: widget.fontFamily,
                    fontWeight: FontWeight.bold,
                    fontSize: 18 * widget.appFontScale * widget.largeTextScale,
                    color: primary,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  story.fullText,
                  style: TextStyle(
                    fontFamily: widget.fontFamily,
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
                    style: TextStyle(
                      fontFamily: widget.fontFamily,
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
    final isMorning = now.hour >= 3 && now.hour < 15;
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
      (
        title: 'الإشعارات',
        sub: 'الورد والأذان',
        icon: Icons.notifications_active_rounded,
        color: const Color(0xFFA78BFA),
        onTap: widget.onOpenNotif,
      ),
    ];

    return Container(
      color: pageBg,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
        children: [
          Row(
            children: [
              Text(
                isMorning ? 'صباح الخير والبركة' : 'مساء النور والسكينة',
                style: TextStyle(
                  fontFamily: widget.fontFamily,
                  fontWeight: FontWeight.bold,
                  fontSize: 16 * widget.appFontScale * widget.largeTextScale,
                  color: textColor,
                ),
              ),
              const Spacer(),
              Text(
                hijriInfo.fullArabic,
                style: TextStyle(
                  fontFamily: widget.fontFamily,
                  fontSize: 12 * widget.appFontScale,
                  fontWeight: FontWeight.w600,
                  color: accent,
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
                  subtitle: 'القراءة والصوت بدون نت',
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
                  style: TextStyle(
                    fontFamily: widget.fontFamily,
                    fontWeight: FontWeight.bold,
                    fontSize: 15 * widget.appFontScale,
                    color: textColor,
                  ),
                ),
              ),
              if (sunriseTime != null)
                Text(
                  'الشروق ${_formatTimeFull(sunriseTime)}',
                  style: TextStyle(
                    fontFamily: widget.fontFamily,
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
          Text(
            _locationLabel,
            style: TextStyle(
              fontFamily: widget.fontFamily,
              fontSize: 11 * widget.appFontScale,
              color: subColor,
            ),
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
                            style: TextStyle(
                              fontFamily: widget.fontFamily,
                              fontWeight: FontWeight.bold,
                              fontSize: 11.5 * widget.appFontScale,
                              color: isNext ? Colors.white : textColor,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            _formatTimeDigits(tod),
                            style: TextStyle(
                              fontFamily: widget.fontFamily,
                              fontWeight: FontWeight.bold,
                              fontSize: 12 * widget.appFontScale,
                              color: isNext ? Colors.white : textColor,
                            ),
                          ),
                          Text(
                            period,
                            style: TextStyle(
                              fontFamily: widget.fontFamily,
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

          // ==================== 3. إحصائيات الذكر والتسبيح (حلقات دائرية متوهجة أنيقة تبدأ من 0) ====================
          Container(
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
                        style: TextStyle(
                          fontFamily: widget.fontFamily,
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
                        style: TextStyle(
                          fontFamily: widget.fontFamily,
                          fontWeight: FontWeight.bold,
                          fontSize: 12 * widget.appFontScale,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: _buildGlowingStatRing(
                        label: 'الأذكار',
                        count: dhikrCount,
                        goal: 30,
                        diameter: 96,
                        withTicks: false,
                        icon: Icons.auto_awesome_rounded,
                        color: const Color(0xFF9333EA),
                        textColor: textColor,
                        isDark: isDark,
                        onTap: () => widget.onOpenAdhkarSection(0),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildGlowingStatRing(
                        label: 'تسبيح',
                        count: tasbihCount,
                        goal: 100,
                        diameter: 104,
                        withTicks: true,
                        icon: Icons.fingerprint_rounded,
                        color: secondaryAccent,
                        textColor: textColor,
                        isDark: isDark,
                        onTap: widget.onOpenTasbih,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _buildGlowingStatRing(
                        label: 'ورد وقصص',
                        count: wirdCount + storiesCount,
                        goal: 10,
                        diameter: 96,
                        withTicks: false,
                        icon: Icons.spa_rounded,
                        color: const Color(0xFF10B981),
                        textColor: textColor,
                        isDark: isDark,
                        onTap: () => _openStatsSheet(
                          accent,
                          secondaryAccent,
                          cardBg,
                          textColor,
                          subColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),

          Row(
            children: [
              Icon(Icons.grid_view_rounded, color: accent, size: 18),
              const SizedBox(width: 6),
              Text(
                'خدمات أذكاري',
                style: TextStyle(
                  fontFamily: widget.fontFamily,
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
                        style: TextStyle(
                          fontFamily: widget.fontFamily,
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
                        style: TextStyle(
                          fontFamily: widget.fontFamily,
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
                      child: Icon(Icons.calendar_month_rounded,
                          color: accent, size: 19),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'في مثل هذا التاريخ (${hijriInfo.day} ${hijriInfo.monthName})',
                        style: TextStyle(
                          fontFamily: widget.fontFamily,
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
                      onPressed: _cycleHijriOffset,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  hijriEvent.title,
                  style: TextStyle(
                    fontFamily: widget.fontFamily,
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5 * widget.appFontScale,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  hijriEvent.summary,
                  style: TextStyle(
                    fontFamily: widget.fontFamily,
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
                        style: TextStyle(
                          fontFamily: widget.fontFamily,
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
                  style: GoogleFonts.amiri(
                    fontSize: 18 * widget.appFontScale,
                    height: 1.7,
                    color: textColor,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'فائدة: ${todayStory.lesson}',
                  style: TextStyle(
                    fontFamily: widget.fontFamily,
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
                      style: TextStyle(
                        fontFamily: widget.fontFamily,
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
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    badge,
                    style: TextStyle(
                      fontFamily: widget.fontFamily,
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
              style: TextStyle(
                fontFamily: widget.fontFamily,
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
              style: TextStyle(
                fontFamily: widget.fontFamily,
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
                      style: TextStyle(
                        fontFamily: widget.fontFamily,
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
    required int count,
    required int goal,
    required double diameter,
    required bool withTicks,
    required IconData icon,
    required Color color,
    required Color textColor,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final double targetProgress =
        count <= 0 ? 0.14 : (count / goal).clamp(0.18, 1.0);

    return InkWell(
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
                color: color.withOpacity(isDark ? 0.28 : 0.18),
                blurRadius: 18,
                spreadRadius: 1,
              ),
            ],
          ),
          child: TweenAnimationBuilder<double>(
            key: ValueKey<String>('ring_${_animSessionId}_${label}_$count'),
            tween: Tween<double>(begin: 0.0, end: 1.0),
            duration: const Duration(milliseconds: 1150),
            curve: Curves.easeOutCubic,
            builder: (context, t, _) {
              final animatedProgress = targetProgress * t;
              final animatedCount = (count * t).round();
              return CustomPaint(
                painter: _StatGlowRingPainter(
                  progress: animatedProgress,
                  color: color,
                  isDark: isDark,
                  withTicks: withTicks,
                ),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: color.withOpacity(0.18),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(icon, size: 15, color: color),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '$animatedCount',
                        maxLines: 1,
                        softWrap: false,
                        style: GoogleFonts.cairo(
                          fontWeight: FontWeight.w800,
                          fontSize: 17.5 * widget.appFontScale,
                          height: 1.1,
                          color: isDark ? Colors.white : textColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: widget.fontFamily,
                          fontWeight: FontWeight.w700,
                          fontSize: 9.8 * widget.appFontScale,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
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
    final durationMs = safeTarget == 0
        ? 350
        : (safeTarget * 22).clamp(600, 1400);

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
```

---

### 2. `android/app/src/main/kotlin/com/example/muslim_adhkar/MainActivity.kt` (كامل — يضيف إيقاف الأذان بأزرار الصوت صعود/نزول عبر القناة الموحّدة)

```kotlin
package com.example.muslim_adhkar

import android.app.Activity
import android.app.AlarmManager
import android.content.Intent
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.PowerManager
import android.provider.Settings
import android.provider.OpenableColumns
import android.view.KeyEvent
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.abs

class MainActivity : FlutterActivity() {
    private val overlayChannel = "muslim_adhkar/overlay_channel"
    private val adhanChannel = "muslim_adhkar/adhan_channel"
    private val deviceAudioChannel = "azkari/device_audio_picker"

    private val AUDIO_PICKER_REQUEST = 7582
    private var pendingAudioResult: MethodChannel.Result? = null

    private var overlayMethodChannel: MethodChannel? = null
    private var adhanMethodChannel: MethodChannel? = null

    private var pendingOverlay: Map<*, *>? = null
    private var pendingCategoryIndex: Int = -1
    private var overlayPermissionOnPreviousResume: Boolean? = null
    private var exactAlarmOnPreviousResume: Boolean? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            deviceAudioChannel
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickAudio" -> {
                    if (pendingAudioResult != null) {
                        result.error(
                            "PICKER_BUSY",
                            "يوجد طلب اختيار صوت قيد التنفيذ",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    try {
                        pendingAudioResult = result

                        val pickerIntent = Intent(
                            Intent.ACTION_OPEN_DOCUMENT
                        ).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "audio/*"
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }

                        startActivityForResult(
                            pickerIntent,
                            AUDIO_PICKER_REQUEST
                        )
                    } catch (e: Exception) {
                        pendingAudioResult = null
                        result.error(
                            "AUDIO_PICKER_ERROR",
                            e.message,
                            null
                        )
                    }
                }

                else -> result.notImplemented()
            }
        }

        val overlayMethod = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            overlayChannel
        )
        overlayMethodChannel = overlayMethod
        overlayMethod.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasOverlayPermission" -> {
                    result.success(hasOverlayPermission())
                }

                "hasExactAlarmPermission" -> {
                    result.success(canScheduleExactAlarms())
                }

                "isIgnoringBatteryOptimizations" -> {
                    result.success(isIgnoringBatteryOptimizations())
                }

                "requestIgnoreBatteryOptimizations" -> {
                    result.success(requestIgnoreBatteryOptimizations())
                }

                "consumePendingSection" -> {
                    val idx = pendingCategoryIndex
                    pendingCategoryIndex = -1
                    result.success(idx)
                }

                "requestExactAlarmPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                        !canScheduleExactAlarms()
                    ) {
                        try {
                            startActivity(
                                Intent(
                                    Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                                    Uri.parse("package:$packageName")
                                )
                            )
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("EXACT_ALARM_SETTINGS_ERROR", e.message, null)
                        }
                    } else {
                        result.success(true)
                    }
                }

                "requestOverlayPermission" -> {
                    if (hasOverlayPermission()) {
                        result.success(true)
                    } else {
                        requestDrawOverlayPermission()
                        result.success(false)
                    }
                }

                "exportOwnApk" -> {
                    Thread {
                        try {
                            val srcPath = applicationInfo.sourceDir
                            if (srcPath.isNullOrBlank()) {
                                runOnUiThread {
                                    result.error("APK_NOT_FOUND", "مسار التطبيق غير متاح", null)
                                }
                                return@Thread
                            }
                            val srcApk = File(srcPath)
                            if (!srcApk.exists() || !srcApk.canRead()) {
                                runOnUiThread {
                                    result.error("APK_UNREADABLE", "تعذر قراءة ملف APK", null)
                                }
                                return@Thread
                            }
                            val shareDir = File(cacheDir, "share_plus").apply { mkdirs() }
                            val outApk = File(shareDir, "Azkari.apk")
                            srcApk.copyTo(outApk, overwrite = true)
                            runOnUiThread {
                                result.success(outApk.absolutePath)
                            }
                        } catch (e: Exception) {
                            runOnUiThread {
                                result.error("EXPORT_APK_ERROR", e.message, null)
                            }
                        }
                    }.start()
                }

                "scheduleDailyWirdOverlay" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.success(false)
                    } else {
                        val colorName = args["colorName"]?.toString() ?: "ذهبي"
                        val palette = resolveColorsFromName(colorName)
                        val primaryCol = parseColorArg(args["primaryColor"]) ?: palette[0]
                        val templateCol = parseColorArg(args["templateColor"])
                            ?: parseColorArg(args["surfaceColor"])
                            ?: palette[1]
                        val borderCol = parseColorArg(args["borderColor"]) ?: palette[2]
                        val textCol = parseColorArg(args["textColor"]) ?: palette[3]
                        val iconCol = parseColorArg(args["iconColor"]) ?: primaryCol
                        DhikrOverlayScheduler.schedule(
                            context = this,
                            id = DhikrOverlayScheduler.WIRD_ID,
                            hour = (args["hour"] as? Number)?.toInt() ?: 20,
                            minute = (args["minute"] as? Number)?.toInt() ?: 0,
                            title = "ورد اليوم",
                            body = args["body"]?.toString() ?: "سبحان الله",
                            primaryColor = primaryCol,
                            surfaceColor = templateCol,
                            borderColor = borderCol,
                            textColor = textCol,
                            iconColor = iconCol,
                            fontFamily = args["fontFamily"]?.toString() ?: "Amiri",
                            isCompact = true,
                            style = "compact",
                            placement = args["placement"]?.toString() ?: "أعلى الشاشة",
                            sideAlignment = args["sideAlignment"]?.toString() ?: "وسط",
                            shapeIndex = (args["shapeIndex"] as? Number)?.toInt() ?: 0,
                            iconShapeName = args["iconShapeName"]?.toString() ?: "هلال",
                            showOrnaments = args["decoration"] as? Boolean ?: true,
                            allowLater = false,
                            scale = (args["scale"] as? Number)?.toDouble() ?: 0.72,
                            durationSeconds = (args["durationSeconds"] as? Number)?.toInt() ?: 12,
                            isWird = true,
                            snoozeMinutes = (args["snoozeMinutes"] as? Number)?.toInt() ?: 30,
                            progressiveHighlight = args["progressiveHighlight"] as? Boolean ?: true,
                            borderLineStyle = (args["borderLineStyle"] as? Number)?.toInt() ?: 1,
                            highlightColor = parseColorArg(args["highlightColor"]) ?: 0,
                            highlightSpeedMs = (args["highlightSpeedMs"] as? Number)?.toInt() ?: 220
                        )
                        result.success(true)
                    }
                }

                "scheduleWirdSnooze" -> {
                    val minutes = (call.argument<Number>("minutes")?.toInt() ?: 30).coerceIn(5, 240)
                    DhikrOverlayScheduler.scheduleOneOff(this, DhikrOverlayScheduler.WIRD_ID, minutes)
                    result.success(true)
                }

                "schedulePeriodicOverlay" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.success(false)
                    } else {
                        val colorName = args["colorName"]?.toString() ?: "فيروزي"
                        val palette = resolveColorsFromName(colorName)
                        val primaryCol = parseColorArg(args["primaryColor"]) ?: palette[0]
                        val templateCol = parseColorArg(args["templateColor"])
                            ?: parseColorArg(args["surfaceColor"])
                            ?: palette[1]
                        val borderCol = parseColorArg(args["borderColor"]) ?: palette[2]
                        val textCol = parseColorArg(args["textColor"]) ?: palette[3]
                        val iconCol = parseColorArg(args["iconColor"]) ?: primaryCol
                        DhikrOverlayScheduler.schedulePeriodic(
                            context = this,
                            intervalMinutes = (args["intervalMinutes"] as? Number)?.toInt() ?: 15,
                            primaryColor = primaryCol,
                            surfaceColor = templateCol,
                            borderColor = borderCol,
                            textColor = textCol,
                            iconColor = iconCol,
                            placement = args["placement"]?.toString() ?: "أعلى الشاشة",
                            sideAlignment = args["sideAlignment"]?.toString() ?: "وسط",
                            shapeIndex = (args["shapeIndex"] as? Number)?.toInt() ?: 0,
                            iconShapeName = args["iconShapeName"]?.toString() ?: "هلال",
                            fontFamily = args["fontFamily"]?.toString() ?: "Amiri",
                            showOrnaments = args["decoration"] as? Boolean ?: true,
                            scale = (args["scale"] as? Number)?.toDouble() ?: 0.72,
                            durationSeconds = (args["durationSeconds"] as? Number)?.toInt() ?: 12,
                            progressiveHighlight = args["progressiveHighlight"] as? Boolean ?: true,
                            borderLineStyle = (args["borderLineStyle"] as? Number)?.toInt() ?: 1,
                            highlightColor = parseColorArg(args["highlightColor"]) ?: 0,
                            highlightSpeedMs = (args["highlightSpeedMs"] as? Number)?.toInt() ?: 220
                        )
                        result.success(true)
                    }
                }

                "cancelPeriodicOverlay" -> {
                    DhikrOverlayScheduler.cancel(this, DhikrOverlayScheduler.PERIODIC_ID)
                    result.success(true)
                }

                "scheduleCircularOverlay" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.success(false)
                    } else {
                        val kind = args["overlayType"]?.toString() ?: "circle"
                        val colorName = args["colorName"]?.toString() ?: "ذهبي"
                        val palette = resolveColorsFromName(colorName)
                        val primaryCol = parseColorArg(args["primaryColor"]) ?: palette[0]
                        val templateCol = parseColorArg(args["templateColor"])
                            ?: parseColorArg(args["surfaceColor"])
                            ?: palette[1]
                        val borderCol = parseColorArg(args["borderColor"]) ?: palette[2]
                        val textCol = parseColorArg(args["textColor"]) ?: palette[3]
                        val iconCol = parseColorArg(args["iconColor"]) ?: primaryCol
                        DhikrOverlayScheduler.schedule(
                            context = this,
                            id = (args["id"] as? Number)?.toInt() ?: 8151,
                            hour = (args["hour"] as? Number)?.toInt() ?: 8,
                            minute = (args["minute"] as? Number)?.toInt() ?: 0,
                            title = args["title"]?.toString() ?: "أذكار اليوم",
                            body = args["body"]?.toString() ?: "",
                            primaryColor = primaryCol,
                            surfaceColor = templateCol,
                            borderColor = borderCol,
                            textColor = textCol,
                            iconColor = iconCol,
                            fontFamily = args["fontFamily"]?.toString() ?: "Amiri",
                            isCompact = false,
                            style = kind,
                            placement = args["placement"]?.toString() ?: "أعلى الشاشة",
                            sideAlignment = args["sideAlignment"]?.toString() ?: "وسط",
                            shapeIndex = (args["shapeIndex"] as? Number)?.toInt() ?: 0,
                            iconShapeName = args["iconShapeName"]?.toString() ?: "هلال",
                            showOrnaments = args["decoration"] as? Boolean ?: false,
                            allowLater = false,
                            scale = (args["scale"] as? Number)?.toDouble() ?: 0.95,
                            durationSeconds = (args["durationSeconds"] as? Number)?.toInt() ?: 0,
                            overlayType = kind,
                            sectionKey = args["sectionKey"]?.toString() ?: "",
                            audioAsset = args["audioAsset"]?.toString() ?: "",
                            dayOfWeek = (args["dayOfWeek"] as? Number)?.toInt() ?: 0,
                            progressiveHighlight = args["progressiveHighlight"] as? Boolean ?: true
                        )
                        result.success(true)
                    }
                }

                "cancelCircularOverlay" -> {
                    val id = (call.argument<Number>("id")?.toInt() ?: 8151)
                    DhikrOverlayScheduler.cancel(this, id)
                    result.success(true)
                }

                "cancelDailyWirdOverlay" -> {
                    DhikrOverlayScheduler.cancel(this, DhikrOverlayScheduler.WIRD_ID)
                    result.success(true)
                }

                "playDhikrAudio" -> {
                    val args = call.arguments as? Map<*, *>
                    val assetPath = args?.get("assetPath")?.toString().orEmpty()
                    if (assetPath.isBlank()) {
                        result.success(false)
                    } else {
                        val intent = Intent(this, DhikrMediaPlaybackService::class.java).apply {
                            action = DhikrMediaPlaybackService.ACTION_PLAY
                            putExtra("assetPath", assetPath)
                            putExtra("title", args?.get("title")?.toString() ?: "مشغل الأذكار")
                            putExtra("trackId", args?.get("trackId")?.toString() ?: "")
                        }
                        try {
                            ContextCompat.startForegroundService(this, intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("AUDIO_START_ERROR", e.message, null)
                        }
                    }
                }

                "toggleDhikrAudio" -> {
                    val intent = Intent(this, DhikrMediaPlaybackService::class.java).apply {
                        action = DhikrMediaPlaybackService.ACTION_TOGGLE
                    }
                    try {
                        ContextCompat.startForegroundService(this, intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("AUDIO_TOGGLE_ERROR", e.message, null)
                    }
                }

                "stopDhikrAudio" -> {
                    val intent = Intent(this, DhikrMediaPlaybackService::class.java).apply {
                        action = DhikrMediaPlaybackService.ACTION_STOP
                    }
                    try { startService(intent) } catch (_: Exception) {}
                    result.success(true)
                }

                "getDhikrAudioProgress" -> {
                    result.success(DhikrMediaPlaybackService.readProgress())
                }

                "seekDhikrAudio" -> {
                    val positionMs = call.argument<Number>("positionMs")?.toInt() ?: 0
                    result.success(DhikrMediaPlaybackService.seekTo(positionMs))
                }

                "didDhikrAudioFail" -> {
                    result.success(DhikrMediaPlaybackService.didLastPlaybackFail())
                }

                "showCompactNotification",
                "showSmallNotification",
                "showPrimaryNotification",
                "showFloatingDhikr",
                "showAdhanOverlay",
                "showFloatingAdhan",
                "showOverlayAlert" -> {
                    val args = call.arguments as? Map<*, *>
                    if (args == null) {
                        result.error(
                            "INVALID_ARGUMENTS",
                            "بيانات الذكر غير صحيحة",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    val enrichedArgs = args.toMutableMap().apply {
                        if (call.method == "showAdhanOverlay" || call.method == "showFloatingAdhan") {
                            put("isAdhan", true)
                        } else {
                            putIfAbsent("isCompact", true)
                            putIfAbsent("style", "compact")
                        }
                    }

                    if (!hasOverlayPermission()) {
                        pendingOverlay = enrichedArgs
                        result.success(false)
                    } else {
                        dispatchOverlay(enrichedArgs)
                        result.success(true)
                    }
                }

                "hideFloatingDhikr",
                "hideOverlay",
                "stopOverlayService",
                "hideAdhanOverlay",
                "hideFloatingAdhan" -> {
                    hideFloatingService()
                    DhikrOverlayReceiver.hideOverlay()
                    pendingOverlay = null
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }

        val adhanMethod = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            adhanChannel
        )
        adhanMethodChannel = adhanMethod
        adhanMethod.setMethodCallHandler { call, result ->
            when (call.method) {
                "playAdhan", "playAdhanAudio" -> {
                    val prayerName =
                        call.argument<String>("prayerName") ?: "الصلاة"
                    val prayerTime =
                        call.argument<String>("prayerTime") ?: ""
                    val volume = (call.argument<Number>("volume")?.toDouble() ?: 0.85)
                        .coerceIn(0.0, 1.0)

                    val intent = Intent(
                        this,
                        AdhanPlaybackService::class.java
                    ).apply {
                        action = AdhanPlaybackService.ACTION_PLAY
                        putExtra(AdhanPlaybackService.EXTRA_PRAYER_NAME, prayerName)
                        putExtra(AdhanPlaybackService.EXTRA_PRAYER_TIME, prayerTime)
                        putExtra("volume", volume)
                    }

                    try {
                        ContextCompat.startForegroundService(this, intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("ADHAN_START_ERROR", e.message, null)
                    }
                }

                "stopAdhan", "stopAdhanAudio", "onAdhanDismissed" -> {
                    stopAdhanServiceAndOverlay()
                    result.success(true)
                }

                "onAdhanTriggered" -> {
                    result.success(true)
                }

                "schedulePrayerTimes" -> {
                    val rawList = call.argument<List<*>>("prayers")
                    if (rawList == null || rawList.size != 5) {
                        result.error(
                            "INVALID_PRAYERS",
                            "يجب إرسال مواقيت الصلوات الخمس",
                            null
                        )
                        return@setMethodCallHandler
                    }

                    try {
                        val prayers = rawList.map { rawItem ->
                            val item = rawItem as? Map<*, *>
                                ?: throw IllegalArgumentException("بيانات صلاة غير صحيحة")
                            val name = item["name"] as? String
                                ?: throw IllegalArgumentException("اسم الصلاة غير موجود")
                            val hour = (item["hour"] as? Number)?.toInt()
                                ?: throw IllegalArgumentException("ساعة الصلاة غير صحيحة")
                            val minute = (item["minute"] as? Number)?.toInt()
                                ?: throw IllegalArgumentException("دقيقة الصلاة غير صحيحة")
                            require(hour in 0..23 && minute in 0..59)
                            PrayerAlarmEntry(
                                name = name,
                                hour = hour,
                                minute = minute
                            )
                        }

                        AdhanScheduler.cancelAll(this)
                        AdhanScheduler.scheduleAll(this, prayers)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("SCHEDULE_ERROR", e.message, null)
                    }
                }

                "cancelPrayerTimes" -> {
                    stopAdhanServiceAndOverlay()
                    AdhanScheduler.cancelAll(this)
                    result.success(true)
                }

                else -> result.notImplemented()
            }
        }

        dispatchOpenSection(intent)
    }

    private fun stopAdhanServiceAndOverlay() {
        val intent = Intent(
            this,
            AdhanPlaybackService::class.java
        ).apply {
            action = AdhanPlaybackService.ACTION_STOP
        }
        try { startService(intent) } catch (_: Exception) {}
        try { DhikrOverlayService.hideActiveOverlay() } catch (_: Exception) {}
    }

    private fun importSelectedAudio(uri: Uri): Map<String, String> {
        var originalName = "audio_${System.currentTimeMillis()}.mp3"

        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME),
                null,
                null,
                null
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(
                        OpenableColumns.DISPLAY_NAME
                    )
                    if (index >= 0) {
                        originalName =
                            cursor.getString(index) ?: originalName
                    }
                }
            }
        } catch (_: Exception) {
        }

        val safeName = originalName
            .replace(Regex("[^\\p{L}\\p{N}._ -]"), "_")
            .trim()
            .ifEmpty { "audio.mp3" }

        val extension = safeName
            .substringAfterLast(".", "mp3")
            .lowercase()
            .takeIf { it.matches(Regex("[a-z0-9]{1,10}")) }
            ?: "mp3"

        val audioDirectory = File(filesDir, "imported_audio")

        if (!audioDirectory.exists() && !audioDirectory.mkdirs()) {
            throw Exception("تعذر إنشاء مجلد الملفات الصوتية")
        }

        val destination = File(
            audioDirectory,
            "audio_${System.currentTimeMillis()}.$extension"
        )

        contentResolver.openInputStream(uri)?.use { input ->
            destination.outputStream().use { output ->
                input.copyTo(output)
            }
        } ?: throw Exception("تعذر قراءة الملف الصوتي")

        return mapOf(
            "path" to destination.absolutePath,
            "name" to safeName
        )
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(
        requestCode: Int,
        resultCode: Int,
        data: Intent?
    ) {
        super.onActivityResult(requestCode, resultCode, data)

        if (requestCode != AUDIO_PICKER_REQUEST) return

        val callback = pendingAudioResult
        pendingAudioResult = null

        if (callback == null) return

        if (resultCode != Activity.RESULT_OK || data?.data == null) {
            callback.success(null)
            return
        }

        try {
            val importedAudio = importSelectedAudio(data.data!!)
            callback.success(importedAudio)
        } catch (e: Exception) {
            callback.error(
                "AUDIO_IMPORT_ERROR",
                e.message ?: "تعذر استيراد الملف الصوتي",
                null
            )
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent?): Boolean {
        if (keyCode == KeyEvent.KEYCODE_VOLUME_UP || keyCode == KeyEvent.KEYCODE_VOLUME_DOWN) {
            if (AdhanPlaybackService.isPlayingNow) {
                stopAdhanServiceAndOverlay()
                return true
            }
            adhanMethodChannel?.invokeMethod("volumeStopAdhanRequested", null)
        }
        return super.onKeyDown(keyCode, event)
    }

    private fun hasOverlayPermission(): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
            Settings.canDrawOverlays(this)
    }

    private fun canScheduleExactAlarms(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        val alarmManager = getSystemService(ALARM_SERVICE) as AlarmManager
        return alarmManager.canScheduleExactAlarms()
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val pm = getSystemService(POWER_SERVICE) as PowerManager
        return pm.isIgnoringBatteryOptimizations(packageName)
    }

    private fun requestIgnoreBatteryOptimizations(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        if (isIgnoringBatteryOptimizations()) return true
        return try {
            val intent = Intent(
                Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                Uri.parse("package:$packageName")
            )
            startActivity(intent)
            true
        } catch (_: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                true
            } catch (_: Exception) {
                false
            }
        }
    }

    private fun requestDrawOverlayPermission() {
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            !Settings.canDrawOverlays(this)
        ) {
            val intent = Intent(
                Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                Uri.parse("package:$packageName")
            )
            startActivity(intent)
        }
    }

    private fun parseColorArg(raw: Any?): Int? {
        if (raw == null) return null
        return when (raw) {
            is Number -> {
                val v = raw.toInt()
                if (v != 0) v else null
            }
            is String -> {
                val s = raw.trim()
                if (s.isEmpty()) return null
                try {
                    if (s.startsWith("#")) {
                        Color.parseColor(s)
                    } else if (s.startsWith("0x", ignoreCase = true)) {
                        val clean = s.substring(2)
                        val parsed = clean.toLong(16)
                        if (clean.length <= 6) (0xFF000000L or parsed).toInt() else parsed.toInt()
                    } else {
                        s.toLongOrNull()?.toInt()
                    }
                } catch (_: Exception) {
                    null
                }
            }
            else -> null
        }
    }

    private fun buildPaletteForAccent(accent: Int, darkText: Int): IntArray {
        return intArrayOf(
            accent,
            0xFFFFFFFF.toInt(),
            accent,
            darkText
        )
    }

    private fun resolveColorsFromName(colorName: String): IntArray {
        parseColorArg(colorName)?.let { parsed ->
            return buildPaletteForAccent(parsed, 0xFF111827.toInt())
        }

        return when (colorName.trim().lowercase()) {
            "زمردي", "emerald" -> buildPaletteForAccent(0xFF10B981.toInt(), 0xFF062E22.toInt())
            "فيروزي", "teal" -> buildPaletteForAccent(0xFF14B8A6.toInt(), 0xFF0F2926.toInt())
            "كحلي", "navy", "أزرق", "blue" -> buildPaletteForAccent(0xFF2563EB.toInt(), 0xFF0F172A.toInt())
            "ذهبي", "gold", "عنبر", "amber" -> buildPaletteForAccent(0xFFF59E0B.toInt(), 0xFF1E1B12.toInt())
            "بنفسجي", "أرجواني", "purple", "violet" -> buildPaletteForAccent(0xFF8B5CF6.toInt(), 0xFF23153C.toInt())
            "وردي", "زهري", "pink", "rose" -> buildPaletteForAccent(0xFFEC4899.toInt(), 0xFF3B1026.toInt())
            "سماوي", "cyan", "sky" -> buildPaletteForAccent(0xFF0EA5E9.toInt(), 0xFF0C2738.toInt())
            "أخضر", "green" -> buildPaletteForAccent(0xFF22C55E.toInt(), 0xFF0D2E1A.toInt())
            "برتقالي", "orange" -> buildPaletteForAccent(0xFFF97316.toInt(), 0xFF331808.toInt())
            "أحمر", "red" -> buildPaletteForAccent(0xFFEF4444.toInt(), 0xFF331010.toInt())
            "نيلي", "indigo" -> buildPaletteForAccent(0xFF6366F1.toInt(), 0xFF18193B.toInt())
            "بني", "دافئ", "brown", "warm" -> buildPaletteForAccent(0xFF9A6B43.toInt(), 0xFF291B10.toInt())
            else -> {
                val accents = intArrayOf(
                    0xFF10B981.toInt(),
                    0xFF14B8A6.toInt(),
                    0xFF2563EB.toInt(),
                    0xFFF59E0B.toInt(),
                    0xFF8B5CF6.toInt(),
                    0xFFEC4899.toInt(),
                    0xFF0EA5E9.toInt(),
                    0xFFF97316.toInt(),
                    0xFF22C55E.toInt(),
                    0xFF6366F1.toInt()
                )
                val idx = abs(colorName.hashCode()) % accents.size
                buildPaletteForAccent(accents[idx], 0xFF111827.toInt())
            }
        }
    }

    private fun dispatchOverlay(args: Map<*, *>) {
        if (args["isAdhan"] == true) {
            showFloatingService(args)
        } else {
            showCompactReceiver(args)
        }
    }

    private fun showCompactReceiver(args: Map<*, *>) {
        val colorName = args["colorName"]?.toString() ?: "فيروزي"
        val palette = resolveColorsFromName(colorName)
        val rawScale = (args["sizeScale"] as? Number)?.toFloat()
            ?: (args["scale"] as? Number)?.toFloat()
            ?: 0.72f

        val primaryCol = parseColorArg(args["primaryColor"]) ?: palette[0]
        val templateCol = parseColorArg(args["templateColor"])
            ?: parseColorArg(args["surfaceColor"])
            ?: palette[1]
        val borderCol = parseColorArg(args["borderColor"]) ?: palette[2]
        val textCol = parseColorArg(args["textColor"]) ?: palette[3]
        val iconCol = parseColorArg(args["iconColor"]) ?: primaryCol

        val intent = Intent(this, DhikrOverlayReceiver::class.java).apply {
            putExtra("title", args["title"]?.toString() ?: "ذكر الله")
            putExtra("body", args["body"]?.toString() ?: "")
            putExtra("shapeIndex", (args["shapeIndex"] as? Number)?.toInt() ?: 0)
            putExtra("placement", args["placement"]?.toString() ?: "أعلى الشاشة")
            putExtra("sideAlignment", args["sideAlignment"]?.toString() ?: "وسط")
            putExtra("colorName", colorName)
            putExtra("iconShapeName", args["iconShapeName"]?.toString() ?: "هلال")
            putExtra("fontFamily", args["fontFamily"]?.toString() ?: "Amiri")
            putExtra("sizeScale", rawScale)
            putExtra("scale", rawScale.toDouble())
            putExtra(
                "decoration",
                (args["decoration"] as? Boolean)
                    ?: (args["showOrnaments"] as? Boolean)
                    ?: true
            )
            putExtra(
                "progressiveHighlight",
                args["progressiveHighlight"] as? Boolean ?: true
            )
            putExtra("borderLineStyle", (args["borderLineStyle"] as? Number)?.toInt() ?: 1)
            putExtra("highlightColor", parseColorArg(args["highlightColor"]) ?: 0)
            putExtra("highlightSpeedMs", (args["highlightSpeedMs"] as? Number)?.toInt() ?: 220)
            putExtra(
                "durationSeconds",
                (args["durationSeconds"] as? Number)?.toInt() ?: 12
            )
            putExtra("overlayType", args["overlayType"]?.toString() ?: "compact")
            putExtra("sectionKey", args["sectionKey"]?.toString() ?: "")
            putExtra("audioAsset", args["audioAsset"]?.toString() ?: "")
            putExtra("isWird", args["isWird"] as? Boolean ?: false)
            putExtra("snoozeMinutes", (args["snoozeMinutes"] as? Number)?.toInt() ?: 30)
            putExtra("primaryColor", primaryCol)
            putExtra("surfaceColor", templateCol)
            putExtra("templateColor", templateCol)
            putExtra("borderColor", borderCol)
            putExtra("textColor", textCol)
            putExtra("iconColor", iconCol)
        }

        sendBroadcast(intent)
    }

    private fun showFloatingService(args: Map<*, *>) {
        val colorName = args["colorName"]?.toString() ?: "ذهبي"
        val palette = resolveColorsFromName(colorName)

        val rawScale = (args["sizeScale"] as? Number)?.toDouble()
            ?: (args["scale"] as? Number)?.toDouble()
            ?: 1.0

        val intent = Intent(this, DhikrOverlayService::class.java).apply {
            action = DhikrOverlayService.ACTION_SHOW
            putExtra("isAdhan", args["isAdhan"] as? Boolean ?: false)
            putExtra("title", args["title"]?.toString() ?: "ذكر الله")
            putExtra("body", args["body"]?.toString() ?: "")
            putExtra("shapeIndex", (args["shapeIndex"] as? Number)?.toInt() ?: 0)
            putExtra("placement", args["placement"]?.toString() ?: "أعلى الشاشة")
            putExtra("colorName", colorName)
            putExtra("iconShapeName", args["iconShapeName"]?.toString() ?: "مسجد")
            putExtra("fontFamily", args["fontFamily"]?.toString() ?: "Amiri")
            putExtra("scale", rawScale)
            putExtra(
                "showOrnaments",
                (args["decoration"] as? Boolean)
                    ?: (args["showOrnaments"] as? Boolean)
                    ?: true
            )
            putExtra(
                "primaryColor",
                parseColorArg(args["primaryColor"]) ?: palette[0]
            )
            putExtra(
                "surfaceColor",
                parseColorArg(args["templateColor"])
                    ?: parseColorArg(args["surfaceColor"])
                    ?: palette[1]
            )
            putExtra(
                "borderColor",
                parseColorArg(args["borderColor"]) ?: palette[2]
            )
            putExtra(
                "textColor",
                parseColorArg(args["textColor"]) ?: palette[3]
            )
        }

        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(intent)
            } else {
                startService(intent)
            }
        } catch (_: Exception) {
        }
    }

    private fun hideFloatingService() {
        DhikrOverlayService.hideActiveOverlay()
    }

    override fun onResume() {
        super.onResume()
        val overlayPermissionNow = hasOverlayPermission()
        val overlayPermissionBefore = overlayPermissionOnPreviousResume
        overlayPermissionOnPreviousResume = overlayPermissionNow

        val exactAlarmNow = canScheduleExactAlarms()
        val exactAlarmBefore = exactAlarmOnPreviousResume
        exactAlarmOnPreviousResume = exactAlarmNow

        if (overlayPermissionBefore == false && overlayPermissionNow) {
            overlayMethodChannel?.invokeMethod("overlayPermissionGranted", null)
        }
        if (exactAlarmBefore == false && exactAlarmNow) {
            AdhanScheduler.rescheduleSaved(this)
            overlayMethodChannel?.invokeMethod("exactAlarmPermissionGranted", null)
        }
        if (overlayPermissionNow) {
            pendingOverlay?.let {
                dispatchOverlay(it)
                pendingOverlay = null
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        dispatchOpenSection(intent)
    }

    private fun dispatchOpenSection(source: Intent?) {
        val categoryIndex = source?.getIntExtra("categoryIndex", -1) ?: -1
        if (categoryIndex < 0) return
        pendingCategoryIndex = categoryIndex
        Handler(mainLooper).postDelayed({
            overlayMethodChannel?.invokeMethod(
                "openAdhkarSection",
                mapOf("categoryIndex" to categoryIndex)
            )
        }, 700L)
    }
}
```

---

### 3. `lib/services/unified_adhan_engine.dart` (كامل — يستقبل أمر إيقاف الأذان بأزرار الصوت من `MainActivity.kt`)

```dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alarm/alarm.dart';
import 'package:alarm/model/volume_settings.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'azkari_hub_service.dart';

class AdhanRingEvent {
  final String prayerName;
  final String timeLabel;
  final bool playAudio;

  const AdhanRingEvent({
    required this.prayerName,
    required this.timeLabel,
    required this.playAudio,
  });
}

class UnifiedAdhanEngine {
  UnifiedAdhanEngine._();

  static const int _alarmIdBase = 8500;
  static const int _daysAhead = 30;
  static const String _adhanAssetPath = 'assets/audio/adhan_call.mp3';

  static const String _masterEnabledKey = 'azkari_adhan_master_enabled_v1';
  static const String _audioEnabledKey = 'azkari_adhan_audio_enabled_v1';
  static const String _disabledPrayersKey = 'azkari_adhan_disabled_prayers_v1';
  static const String _volumePrefix = 'azkari_adhan_volumes_v1_';

  static const List<String> fivePrayers = <String>[
    'الفجر',
    'الظهر',
    'العصر',
    'المغرب',
    'العشاء',
  ];

  static bool _initialized = false;
  static bool _isScheduling = false;
  static StreamSubscription<dynamic>? _ringSub;
  static Set<int> _activeRingingIds = <int>{};
  static Timer? _autoStopRingingTimer;

  static final StreamController<AdhanRingEvent> _ringEventController =
      StreamController<AdhanRingEvent>.broadcast();

  static Stream<AdhanRingEvent> get onAdhanRingStream =>
      _ringEventController.stream;

  static String _format24(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static String _prayerNameFromAlarmId(int id) {
    final idx = (id - _alarmIdBase) % 10;
    if (idx >= 0 && idx < fivePrayers.length) {
      return fivePrayers[idx];
    }
    return 'الصلاة';
  }

  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      const MethodChannel('muslim_adhkar/adhan_channel')
          .setMethodCallHandler((call) async {
        if (call.method == 'volumeStopAdhanRequested') {
          await stopRingingAdhan();
        }
      });

      await Alarm.init();
      _ringSub?.cancel();
      _ringSub = Alarm.ringing.listen((alarmSet) {
        final nextIds = <int>{};
        for (final item in alarmSet.alarms) {
          if (item.id >= _alarmIdBase && item.id < _alarmIdBase + 500) {
            nextIds.add(item.id);
            if (!_activeRingingIds.contains(item.id)) {
              final prayerName = _prayerNameFromAlarmId(item.id);
              final timeLabel = _format24(TimeOfDay.fromDateTime(item.dateTime));
              final vol = item.volumeSettings.volume ?? 0.85;
              _ringEventController.add(
                AdhanRingEvent(
                  prayerName: prayerName,
                  timeLabel: timeLabel,
                  playAudio: vol > 0.0,
                ),
              );
              _autoStopRingingTimer?.cancel();
              _autoStopRingingTimer = Timer(const Duration(minutes: 4), () {
                unawaited(stopRingingAdhan());
              });
            }
          }
        }
        _activeRingingIds = nextIds;
        if (_activeRingingIds.isEmpty) {
          _autoStopRingingTimer?.cancel();
          _autoStopRingingTimer = null;
        }
      });
    }

    await AzkariHubService.loadSavedLocation();
    await rescheduleAll();
  }

  static Future<void> cancelAll() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      final existing = await Alarm.getAlarms();
      for (final item in existing) {
        if (item.id >= _alarmIdBase && item.id < _alarmIdBase + 500) {
          final isRingingNow = _activeRingingIds.contains(item.id) ||
              await Alarm.isRinging(item.id);
          if (!isRingingNow) {
            await Alarm.stop(item.id);
          }
        }
      }
    } catch (_) {}
  }

  static Future<void> stopRingingAdhan() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    _autoStopRingingTimer?.cancel();
    _autoStopRingingTimer = null;
    try {
      final existing = await Alarm.getAlarms();
      for (final item in existing) {
        if (item.id >= _alarmIdBase && item.id < _alarmIdBase + 500) {
          if (_activeRingingIds.contains(item.id) ||
              await Alarm.isRinging(item.id)) {
            await Alarm.stop(item.id);
          }
        }
      }
      _activeRingingIds.clear();
    } catch (_) {}
  }

  static Future<Set<String>> _getDisabledPrayers(SharedPreferences prefs) async {
    final raw = prefs.getString(_disabledPrayersKey);
    if (raw == null || raw.isEmpty) return <String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.map((e) => e.toString()).toSet();
      }
    } catch (_) {}
    return <String>{};
  }

  static double _resolveSavedVolume(
    SharedPreferences prefs,
    String prayerName,
  ) {
    final raw = prefs.get('$_volumePrefix$prayerName');
    if (raw is num && raw.isFinite) {
      return raw.toDouble().clamp(0.05, 1.0);
    }
    if (raw is String) {
      final parsed = double.tryParse(raw.trim());
      if (parsed != null && parsed.isFinite) {
        return parsed.clamp(0.05, 1.0);
      }
    }
    return 0.85;
  }

  static Future<bool> rescheduleAll({
    Map<String, TimeOfDay>? explicitTimes,
  }) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return false;
    if (_isScheduling) return false;
    _isScheduling = true;

    try {
      if (!_initialized) {
        await Alarm.init();
        _initialized = true;
      }

      await AzkariHubService.loadSavedLocation();

      final prefs = await SharedPreferences.getInstance();
      final masterEnabled = prefs.getBool(_masterEnabledKey) ?? true;

      await cancelAll();
      if (!masterEnabled) return true;

      final audioEnabled = prefs.getBool(_audioEnabledKey) ?? true;
      final disabled = await _getDisabledPrayers(prefs);
      final manualMode = await AzkariHubService.isManualPrayerModeEnabled();
      final fallbackTimes =
          explicitTimes ?? await AzkariHubService.loadPrayerTimes();

      final now = DateTime.now();

      for (int dayOffset = 0; dayOffset < _daysAhead; dayOffset++) {
        final targetDate = DateTime(now.year, now.month, now.day)
            .add(Duration(days: dayOffset));

        final Map<String, TimeOfDay> dayTimes;
        if (explicitTimes != null && dayOffset == 0) {
          dayTimes = explicitTimes;
        } else if (manualMode) {
          dayTimes = fallbackTimes;
        } else {
          final cachedOnline =
              await AzkariHubService.getCachedOnlineTimesForDate(targetDate);
          dayTimes = cachedOnline ??
              AzkariHubService.calculatePrayerTimesForDate(
                latitude: AzkariHubService.userLatitude,
                longitude: AzkariHubService.userLongitude,
                date: targetDate,
                timeZoneOffsetHours: AzkariHubService.customTimeZoneOffsetHours,
              );
        }

        for (int prayerIdx = 0; prayerIdx < fivePrayers.length; prayerIdx++) {
          final prayerName = fivePrayers[prayerIdx];
          if (disabled.contains(prayerName)) continue;

          final tod = dayTimes[prayerName] ?? fallbackTimes[prayerName];
          if (tod == null) continue;

          final triggerDateTime = DateTime(
            targetDate.year,
            targetDate.month,
            targetDate.day,
            tod.hour,
            tod.minute,
          );
          if (!triggerDateTime.isAfter(now.add(const Duration(seconds: 2)))) {
            continue;
          }

          final alarmId = _alarmIdBase + (dayOffset * 10) + prayerIdx;
          final timeLabel = _format24(tod);
          final savedVol = _resolveSavedVolume(prefs, prayerName);

          final settings = AlarmSettings(
            id: alarmId,
            dateTime: triggerDateTime,
            assetAudioPath: _adhanAssetPath,
            loopAudio: false,
            vibrate: true,
            warningNotificationOnKill: Platform.isIOS,
            androidFullScreenIntent: true,
            volumeSettings: VolumeSettings.fixed(
              volume: audioEnabled ? savedVol : 0.0,
              volumeEnforced: audioEnabled,
            ),
            notificationSettings: NotificationSettings(
              title: 'حان الآن موعد أذان $prayerName ($timeLabel)',
              body:
                  'حَيَّ عَلَى الصَّلَاةِ • حَيَّ عَلَى الْفَلَاحِ\nاستعد للصلاة واغتنم أجر الوقت والذكر',
              stopButton: 'إيقاف الأذان',
            ),
          );

          await Alarm.set(alarmSettings: settings);
        }
      }

      return true;
    } catch (e) {
      debugPrint('UnifiedAdhanEngine reschedule error: $e');
      return false;
    } finally {
      _isScheduling = false;
    }
  }
}
