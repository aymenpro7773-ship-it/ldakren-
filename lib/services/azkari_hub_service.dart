import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'unified_adhan_engine.dart';

class DailyActivityRecord {
  final String dateKey;
  final int tasbihCount;
  final int storiesRead;
  final int adhkarCompleted;
  final int wirdCompleted;

  const DailyActivityRecord({
    required this.dateKey,
    this.tasbihCount = 0,
    this.storiesRead = 0,
    this.adhkarCompleted = 0,
    this.wirdCompleted = 0,
  });

  DailyActivityRecord copyWith({
    String? dateKey,
    int? tasbihCount,
    int? storiesRead,
    int? adhkarCompleted,
    int? wirdCompleted,
  }) {
    return DailyActivityRecord(
      dateKey: dateKey ?? this.dateKey,
      tasbihCount: tasbihCount ?? this.tasbihCount,
      storiesRead: storiesRead ?? this.storiesRead,
      adhkarCompleted: adhkarCompleted ?? this.adhkarCompleted,
      wirdCompleted: wirdCompleted ?? this.wirdCompleted,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'dateKey': dateKey,
      'tasbihCount': tasbihCount,
      'storiesRead': storiesRead,
      'adhkarCompleted': adhkarCompleted,
      'wirdCompleted': wirdCompleted,
    };
  }

  factory DailyActivityRecord.fromMap(Map<dynamic, dynamic> map) {
    final dynamic rawTasbih = map['tasbihCount'];
    final dynamic rawStories = map['storiesRead'];
    final dynamic rawAdhkar = map['adhkarCompleted'];
    final dynamic rawWird = map['wirdCompleted'];

    return DailyActivityRecord(
      dateKey: (map['dateKey'] ?? '').toString(),
      tasbihCount: rawTasbih is num ? rawTasbih.toInt() : 0,
      storiesRead: rawStories is num ? rawStories.toInt() : 0,
      adhkarCompleted: rawAdhkar is num ? rawAdhkar.toInt() : 0,
      wirdCompleted: rawWird is num ? rawWird.toInt() : 0,
    );
  }
}

class CompassMotionState {
  final double rawHeadingDeg;
  final double qiblaBearingDeg;
  final double needleAngleDeg;
  final double tiltDeg;
  final String statusMessage;

  const CompassMotionState({
    required this.rawHeadingDeg,
    required this.qiblaBearingDeg,
    required this.needleAngleDeg,
    this.tiltDeg = 0.0,
    this.statusMessage = 'يتم تحديد اتجاه القبلة تلقائياً',
  });
}

class PrayerCalculationMethod {
  final String id;
  final String label;
  final int aladhanMethodId;
  final double fajrAngle;
  final double ishaAngle;
  final int ishaFixedMinutesAfterMaghrib;

  const PrayerCalculationMethod({
    required this.id,
    required this.label,
    required this.aladhanMethodId,
    required this.fajrAngle,
    required this.ishaAngle,
    this.ishaFixedMinutesAfterMaghrib = 0,
  });
}

class AzkariHubService {
  static const String _tasbihCountKey = 'azkari_tasbih_count_v1';
  static const String _tasbihPhraseKey = 'azkari_tasbih_phrase_v1';
  static const String _historyKey = 'azkari_daily_history_v1';
  static const String _totalsMirrorKey = 'azkari_stats_totals_mirror_v1';
  static const String _prayerTimesKey = 'azkari_prayer_times_v1';
  static const String _manualPrayersKey = 'azkari_manual_prayers_mode_v1';
  static const String _locationKey = 'azkari_user_location_v1';
  static const String _onlineCacheKey = 'azkari_online_prayer_cache_v1';
  static const String _calculationMethodKey = 'azkari_prayer_calc_method_v1';
  static const String _nativeWirdPendingKey =
      'azkari_native_wird_completed_pending_v1';

  static const List<PrayerCalculationMethod> calculationMethods =
      <PrayerCalculationMethod>[
    PrayerCalculationMethod(
      id: 'auto',
      label: 'تلقائي حسب الموقع (موصى به)',
      aladhanMethodId: 3,
      fajrAngle: 18.0,
      ishaAngle: 17.0,
    ),
    PrayerCalculationMethod(
      id: 'egypt',
      label: 'الهيئة المصرية (اليمن، مصر، الشام، أفريقيا)',
      aladhanMethodId: 5,
      fajrAngle: 19.5,
      ishaAngle: 17.5,
    ),
    PrayerCalculationMethod(
      id: 'mwl',
      label: 'رابطة العالم الإسلامي',
      aladhanMethodId: 3,
      fajrAngle: 18.0,
      ishaAngle: 17.0,
    ),
    PrayerCalculationMethod(
      id: 'makkah',
      label: 'أم القرى (السعودية)',
      aladhanMethodId: 4,
      fajrAngle: 18.5,
      ishaAngle: 0.0,
      ishaFixedMinutesAfterMaghrib: 90,
    ),
    PrayerCalculationMethod(
      id: 'dubai',
      label: 'الإمارات (دبي)',
      aladhanMethodId: 16,
      fajrAngle: 18.2,
      ishaAngle: 18.2,
    ),
    PrayerCalculationMethod(
      id: 'kuwait',
      label: 'الكويت',
      aladhanMethodId: 9,
      fajrAngle: 18.0,
      ishaAngle: 17.5,
    ),
    PrayerCalculationMethod(
      id: 'qatar',
      label: 'قطر',
      aladhanMethodId: 10,
      fajrAngle: 18.0,
      ishaAngle: 0.0,
      ishaFixedMinutesAfterMaghrib: 90,
    ),
    PrayerCalculationMethod(
      id: 'turkey',
      label: 'تركيا (الشؤون الدينية)',
      aladhanMethodId: 13,
      fajrAngle: 18.0,
      ishaAngle: 17.0,
    ),
    PrayerCalculationMethod(
      id: 'karachi',
      label: 'كراتشي (باكستان، الهند)',
      aladhanMethodId: 1,
      fajrAngle: 18.0,
      ishaAngle: 18.0,
    ),
    PrayerCalculationMethod(
      id: 'isna',
      label: 'أمريكا الشمالية (ISNA)',
      aladhanMethodId: 2,
      fajrAngle: 15.0,
      ishaAngle: 15.0,
    ),
  ];

  static const List<String> _fivePrayerNames = <String>[
    'الفجر',
    'الظهر',
    'العصر',
    'المغرب',
    'العشاء',
  ];

  static const double _kaabaLat = 21.422487;
  static const double _kaabaLng = 39.826206;

  static double _userLat = 21.4225;
  static double _userLng = 39.8262;
  static String _selectedMethodId = 'auto';

  static double? _customTimeZoneOffsetHours;
  static bool _hasRealLocation = false;
  static bool _isSyncingOnline = false;

  static double _lastAccelX = 0.0;
  static double _lastAccelY = 0.0;
  static double _lastAccelZ = 9.8;

  static CompassMotionState _latestCompassState =
      const CompassMotionState(
    rawHeadingDeg: 0.0,
    qiblaBearingDeg: 0.0,
    needleAngleDeg: 0.0,
  );

  static final StreamController<CompassMotionState>
      _compassController =
      StreamController<CompassMotionState>.broadcast();

  static final StreamController<List<DailyActivityRecord>>
      _historyController =
      StreamController<List<DailyActivityRecord>>.broadcast();

  static Future<void> _mutationQueue = Future<void>.value();

  static Future<T> _runSerializedMutation<T>(
    Future<T> Function() action,
  ) {
    final completer = Completer<T>();
    _mutationQueue = _mutationQueue.then((_) async {
      try {
        final result = await action();
        if (!completer.isCompleted) {
          completer.complete(result);
        }
      } catch (e, st) {
        if (!completer.isCompleted) {
          completer.completeError(e, st);
        }
      }
    });
    return completer.future;
  }

  static Stream<CompassMotionState> get compassStream =>
      _compassController.stream;

  static Stream<List<DailyActivityRecord>> get historyStream =>
      _historyController.stream;

  static CompassMotionState get currentCompassState =>
      _latestCompassState;

  static bool get hasRealLocation => _hasRealLocation;

  static double get userLatitude => _userLat;

  static double get userLongitude => _userLng;

  static double? get customTimeZoneOffsetHours =>
      _customTimeZoneOffsetHours;

  static String get selectedCalculationMethodId => _selectedMethodId;

  static PrayerCalculationMethod _methodById(String id) {
    for (final m in calculationMethods) {
      if (m.id == id) return m;
    }
    return calculationMethods.firstWhere((m) => m.id == 'mwl');
  }

  static PrayerCalculationMethod resolveEffectiveMethod({
    double? latitude,
    double? longitude,
    String? overrideId,
  }) {
    final String requested = overrideId ?? _selectedMethodId;
    if (requested != 'auto') {
      return _methodById(requested);
    }

    final double lat = latitude ?? _userLat;
    final double lng = longitude ?? _userLng;

    // الإمارات
    if (lat >= 22.0 && lat <= 26.5 && lng >= 51.0 && lng <= 56.5) {
      return _methodById('dubai');
    }
    // الكويت
    if (lat >= 28.5 && lat <= 30.2 && lng >= 46.5 && lng <= 48.7) {
      return _methodById('kuwait');
    }
    // قطر
    if (lat >= 24.4 && lat <= 26.3 && lng >= 50.7 && lng <= 51.7) {
      return _methodById('qatar');
    }
    // اليمن وعمان والشام والعراق ومصر والسودان وليبيا (عشاء على زاوية 17.5° تقريباً)
    if ((lat >= 12.0 && lat <= 19.0 && lng >= 42.5 && lng <= 54.0) ||
        (lat >= 16.6 && lat <= 26.4 && lng >= 52.0 && lng <= 60.0) ||
        (lat >= 29.2 && lat <= 37.5 && lng >= 34.2 && lng <= 48.6) ||
        (lat >= 8.0 && lat <= 32.0 && lng >= 10.0 && lng <= 37.0)) {
      return _methodById('egypt');
    }
    // السعودية
    if (lat >= 16.5 && lat <= 32.2 && lng >= 34.5 && lng <= 55.7) {
      return _methodById('makkah');
    }
    // تركيا والبلقان
    if (lat >= 35.8 && lat <= 42.5 && lng >= 25.5 && lng <= 45.0) {
      return _methodById('turkey');
    }
    // باكستان والهند وبنغلاديش وأفغانستان
    if (lat >= 5.0 && lat <= 37.5 && lng >= 60.5 && lng <= 97.5) {
      return _methodById('karachi');
    }
    // أمريكا الشمالية
    if (lng < -30.0) {
      return _methodById('isna');
    }
    return _methodById('mwl');
  }

  static Future<String> loadCalculationMethodId() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_calculationMethodKey);
      if (saved != null &&
          calculationMethods.any((m) => m.id == saved)) {
        _selectedMethodId = saved;
      }
    } catch (_) {}
    return _selectedMethodId;
  }

  static Future<void> setCalculationMethodId(String id) async {
    final valid = calculationMethods.any((m) => m.id == id) ? id : 'auto';
    _selectedMethodId = valid;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_calculationMethodKey, valid);
      await prefs.remove(_onlineCacheKey);
    } catch (_) {}
  }

  static Future<bool> isManualPrayerModeEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_manualPrayersKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setManualPrayerMode(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_manualPrayersKey, enabled);
    } catch (_) {}
  }

  static String _dateKey(DateTime dt) {
    final String y = dt.year.toString().padLeft(4, '0');
    final String m = dt.month.toString().padLeft(2, '0');
    final String d = dt.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String _todayKey() => _dateKey(DateTime.now());

  static Future<void> setUserLocation({
    required double latitude,
    required double longitude,
    double? timeZoneOffsetHours,
    bool rescheduleAdhan = false,
    bool overrideManual = false,
  }) async {
    _userLat = latitude.clamp(-90.0, 90.0).toDouble();

    _userLng =
        ((longitude + 180.0) % 360.0 + 360.0) % 360.0 - 180.0;

    _customTimeZoneOffsetHours = timeZoneOffsetHours;
    _hasRealLocation = true;

    try {
      final SharedPreferences prefs =
          await SharedPreferences.getInstance();

      final Map<String, dynamic> payload =
          <String, dynamic>{
        'lat': _userLat,
        'lng': _userLng,
      };

      if (timeZoneOffsetHours != null) {
        payload['tz'] = timeZoneOffsetHours;
      }

      await prefs.setString(
        _locationKey,
        jsonEncode(payload),
      );
    } catch (_) {}

    final bool manualMode =
        await isManualPrayerModeEnabled();

    final Map<String, TimeOfDay> prayersToUse =
        (!manualMode || overrideManual)
            ? calculatePrayerTimesForDate(
                latitude: _userLat,
                longitude: _userLng,
                date: DateTime.now(),
                timeZoneOffsetHours:
                    _customTimeZoneOffsetHours,
              )
            : await loadPrayerTimes();

    if (!manualMode || overrideManual) {
      if (overrideManual) {
        await setManualPrayerMode(false);
      }

      await savePrayerTimes(
        prayersToUse,
        markAsManual: false,
      );
    }

    if (rescheduleAdhan) {
      await scheduleNativeAdhan(prayersToUse);
    }

    updateCompassWithPhoneMotion(
      headingDegrees:
          _latestCompassState.rawHeadingDeg,
      accelX: _lastAccelX,
      accelY: _lastAccelY,
      accelZ: _lastAccelZ,
    );
  }

  static Future<void> loadSavedLocation() async {
    try {
      await loadCalculationMethodId();
      final SharedPreferences prefs =
          await SharedPreferences.getInstance();

      final String? raw = prefs.getString(_locationKey);

      if (raw == null || raw.isEmpty) {
        return;
      }

      final dynamic decoded = jsonDecode(raw);

      if (decoded is Map) {
        final dynamic lat = decoded['lat'];
        final dynamic lng = decoded['lng'];
        final dynamic tz = decoded['tz'];

        if (lat is num && lng is num) {
          _userLat =
              lat.toDouble().clamp(-90.0, 90.0).toDouble();

          _userLng =
              ((lng.toDouble() + 180.0) % 360.0 + 360.0) %
                  360.0 -
              180.0;

          _customTimeZoneOffsetHours =
              tz is num ? tz.toDouble() : null;

          _hasRealLocation = true;
        }
      }
    } catch (_) {}
  }

  static TimeOfDay? _parseHhMm(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }

    final match =
        RegExp(r'(\d{1,2})\s*:\s*(\d{2})')
            .firstMatch(raw);

    if (match == null) {
      return null;
    }

    final int? h = int.tryParse(match.group(1)!);
    final int? m = int.tryParse(match.group(2)!);

    if (h == null ||
        m == null ||
        h < 0 ||
        h > 23 ||
        m < 0 ||
        m > 59) {
      return null;
    }

    return TimeOfDay(hour: h, minute: m);
  }

  // FIX: إرجاع نوع أوقات الصلاة مع التحقق من الموقع وطريقة الحساب.
  static Future<Map<String, TimeOfDay>?>
      getCachedOnlineTimesForDate(
    DateTime date,
  ) async {
    try {
      await loadCalculationMethodId();
      final prefs = await SharedPreferences.getInstance();

      final raw = prefs.getString(_onlineCacheKey);

      if (raw == null || raw.isEmpty) {
        return null;
      }

      final decoded = jsonDecode(raw);

      if (decoded is! Map) {
        return null;
      }

      final int expectedMethod =
          resolveEffectiveMethod().aladhanMethodId;
      final dynamic cachedMethod = decoded['method'];
      if (cachedMethod is num &&
          cachedMethod.toInt() != expectedMethod) {
        return null;
      }

      final cachedLat = decoded['lat'];
      final cachedLng = decoded['lng'];

      if (cachedLat is! num || cachedLng is! num) {
        return null;
      }

      final dist =
          (cachedLat.toDouble() - _userLat).abs() +
              (cachedLng.toDouble() - _userLng).abs();

      if (dist > 0.25) {
        return null;
      }

      final daysMap = decoded['days'];

      if (daysMap is! Map) {
        return null;
      }

      final dayEntry = daysMap[_dateKey(date)];

      if (dayEntry is! Map) {
        return null;
      }

      final result = <String, TimeOfDay>{};

      for (final name in _fivePrayerNames) {
        final parsed =
            _parseHhMm(dayEntry[name]?.toString());

        if (parsed == null) {
          return null;
        }

        result[name] = parsed;
      }

      final sunrise = _parseHhMm(dayEntry['الشروق']?.toString());
      if (sunrise != null) {
        result['الشروق'] = sunrise;
      }

      return result;
    } catch (_) {
      return null;
    }
  }

  static Future<bool> syncPrayerTimesFromInternet({
    bool force = false,
  }) async {
    if (_isSyncingOnline) {
      return false;
    }

    if (await isManualPrayerModeEnabled()) {
      return false;
    }

    _isSyncingOnline = true;

    HttpClient? client;

    try {
      await loadSavedLocation();
      final prefs = await SharedPreferences.getInstance();

      final now = DateTime.now();
      final todayStr = _dateKey(now);
      final PrayerCalculationMethod activeMethod =
          resolveEffectiveMethod();
      final int methodCode = activeMethod.aladhanMethodId;

      if (!force) {
        final existingRaw =
            prefs.getString(_onlineCacheKey);

        if (existingRaw != null &&
            existingRaw.isNotEmpty) {
          final decoded = jsonDecode(existingRaw);

          if (decoded is Map &&
              decoded['fetchedDate'] == todayStr &&
              decoded['method'] == methodCode &&
              decoded['days'] is Map &&
              decoded['lat'] is num &&
              decoded['lng'] is num) {
            final dist =
                ((decoded['lat'] as num).toDouble() -
                        _userLat)
                    .abs() +
                    ((decoded['lng'] as num).toDouble() -
                            _userLng)
                        .abs();

            if (dist <= 0.25) {
              return true;
            }
          }
        }
      }

      final double tzHours =
          _customTimeZoneOffsetHours ??
              (now.timeZoneOffset.inMinutes / 60.0);

      client = HttpClient()
        ..connectionTimeout =
            const Duration(seconds: 6);

      final List<(int year, int month)> monthsToFetch = <(int, int)>[
        (now.year, now.month),
      ];
      final DateTime after30Days = now.add(const Duration(days: 30));
      if (after30Days.month != now.month || after30Days.year != now.year) {
        monthsToFetch.add((after30Days.year, after30Days.month));
      }

      final daysPayload = <String, dynamic>{};
      Map<String, TimeOfDay>? todayTimes;

      for (final (year, month) in monthsToFetch) {
        final effectiveUri = Uri.https(
          'api.aladhan.com',
          '/v1/calendar/$year/$month',
          <String, String>{
            'latitude': _userLat.toString(),
            'longitude': _userLng.toString(),
            'method': methodCode.toString(),
          },
        );

        final request = await client
            .getUrl(effectiveUri)
            .timeout(const Duration(seconds: 6));

        final response = await request
            .close()
            .timeout(const Duration(seconds: 6));

        if (response.statusCode != 200) {
          if (year == now.year && month == now.month) {
            return false;
          }
          continue;
        }

        final bodyStr = await response
            .transform(utf8.decoder)
            .join()
            .timeout(const Duration(seconds: 6));

        final jsonBody = jsonDecode(bodyStr);

        if (jsonBody is! Map ||
            jsonBody['data'] is! List) {
          if (year == now.year && month == now.month) {
            return false;
          }
          continue;
        }

        for (final dayObj in jsonBody['data'] as List) {
          if (dayObj is! Map) {
            continue;
          }

          final timings = dayObj['timings'];

          final gregorianDate = dayObj['date']?['gregorian']
                  ?['date']
              ?.toString();

          if (timings is! Map ||
              gregorianDate == null) {
            continue;
          }

          final parts = gregorianDate.split('-');

          if (parts.length != 3) {
            continue;
          }

          final dateKey =
              '${parts[2]}-${parts[1]}-${parts[0]}';

          final fajr =
              _parseHhMm(timings['Fajr']?.toString());
          final sunrise =
              _parseHhMm(timings['Sunrise']?.toString());
          final dhuhr =
              _parseHhMm(timings['Dhuhr']?.toString());
          final asr =
              _parseHhMm(timings['Asr']?.toString());
          final maghrib =
              _parseHhMm(timings['Maghrib']?.toString());
          final isha =
              _parseHhMm(timings['Isha']?.toString());

          if (fajr == null ||
              dhuhr == null ||
              asr == null ||
              maghrib == null ||
              isha == null) {
            continue;
          }

          final dayMap = <String, TimeOfDay>{
            'الفجر': fajr,
            if (sunrise != null) 'الشروق': sunrise,
            'الظهر': dhuhr,
            'العصر': asr,
            'المغرب': maghrib,
            'العشاء': isha,
          };

          daysPayload[dateKey] = <String, String>{
            for (final entry in dayMap.entries)
              entry.key:
                  '${entry.value.hour.toString().padLeft(2, '0')}:'
                  '${entry.value.minute.toString().padLeft(2, '0')}',
          };

          if (dateKey == todayStr) {
            todayTimes = dayMap;
          }
        }
      }

      if (daysPayload.isEmpty || todayTimes == null) {
        return false;
      }

      await prefs.setString(
        _onlineCacheKey,
        jsonEncode(<String, dynamic>{
          'fetchedDate': todayStr,
          'method': methodCode,
          'methodId': activeMethod.id,
          'lat': _userLat,
          'lng': _userLng,
          'tz': tzHours,
          'days': daysPayload,
        }),
      );

      await savePrayerTimes(
        todayTimes,
        markAsManual: false,
      );

      await UnifiedAdhanEngine.rescheduleAll(
        explicitTimes: todayTimes,
      );

      return true;
    } catch (_) {
      return false;
    } finally {
      client?.close(force: true);
      _isSyncingOnline = false;
    }
  }

  static double calculateQiblaBearing({
    required double latitude,
    required double longitude,
  }) {
    final double phi1 = latitude * math.pi / 180.0;
    final double phi2 = _kaabaLat * math.pi / 180.0;

    final double deltaLambda =
        (_kaabaLng - longitude) * math.pi / 180.0;

    final double y =
        math.sin(deltaLambda) * math.cos(phi2);

    final double x =
        math.cos(phi1) * math.sin(phi2) -
            math.sin(phi1) *
                math.cos(phi2) *
                math.cos(deltaLambda);

    return (math.atan2(y, x) * 180.0 / math.pi +
            360.0) %
        360.0;
  }

  static CompassMotionState updateCompassWithPhoneMotion({
    required double headingDegrees,
    double accelX = 0.0,
    double accelY = 0.0,
    double accelZ = 9.8,
  }) {
    _lastAccelX = accelX;
    _lastAccelY = accelY;
    _lastAccelZ = accelZ;

    final double normalizedHeading =
        (headingDegrees % 360.0 + 360.0) % 360.0;

    final double qibla = calculateQiblaBearing(
      latitude: _userLat,
      longitude: _userLng,
    );

    final double gNorm = math.sqrt(
      accelX * accelX +
          accelY * accelY +
          accelZ * accelZ,
    );

    double tilt = 0.0;

    if (gNorm > 0.001) {
      final double cosTilt =
          (accelZ.abs() / gNorm)
              .clamp(0.0, 1.0)
              .toDouble();

      tilt = math.acos(cosTilt) * 180.0 / math.pi;
    }

    final double needle =
        (qibla - normalizedHeading + 360.0) % 360.0;

    final bool aligned =
        needle <= 5.0 || needle >= 355.0;

    String status;

    if (!_hasRealLocation) {
      status =
          'جارٍ التقاط موقع الهاتف تلقائياً لتحديد القبلة...';
    } else if (aligned) {
      status = 'أنت الآن باتجاه القبلة مباشرة بإذن الله';
    } else {
      status =
          'حرّك الهاتف حتى يشير السهم إلى الأعلى نحو القبلة';
    }

    _latestCompassState = CompassMotionState(
      rawHeadingDeg: normalizedHeading,
      qiblaBearingDeg: qibla,
      needleAngleDeg: needle,
      tiltDeg: tilt,
      statusMessage: status,
    );

    if (!_compassController.isClosed) {
      _compassController.add(_latestCompassState);
    }

    return _latestCompassState;
  }

  static Future<int> getTasbihCount() async {
    final SharedPreferences prefs =
        await SharedPreferences.getInstance();

    return prefs.getInt(_tasbihCountKey) ?? 0;
  }

  static Future<String> getTasbihPhrase() async {
    final SharedPreferences prefs =
        await SharedPreferences.getInstance();

    return prefs.getString(_tasbihPhraseKey) ??
        'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ';
  }

  static Future<void> setTasbihPhrase(
      String phrase) async {
    final SharedPreferences prefs =
        await SharedPreferences.getInstance();

    await prefs.setString(_tasbihPhraseKey, phrase);
  }

  static Future<int> incrementTasbih({
    String? phrase,
  }) {
    return incrementTasbihBy(1, phrase: phrase);
  }

  static Future<int> incrementTasbihBy(
    int delta, {
    String? phrase,
  }) {
    if (delta <= 0) {
      return getTasbihCount();
    }
    return _runSerializedMutation<int>(() async {
      final SharedPreferences prefs =
          await SharedPreferences.getInstance();

      if (phrase != null && phrase.trim().isNotEmpty) {
        await prefs.setString(
          _tasbihPhraseKey,
          phrase.trim(),
        );
      }

      final int next =
          (prefs.getInt(_tasbihCountKey) ?? 0) + delta;

      await prefs.setInt(_tasbihCountKey, next);

      await _recordDailyActivityUnlocked(
        prefs: prefs,
        tasbihDelta: delta,
      );

      return next;
    });
  }

  static Future<void> resetTasbih() {
    return _runSerializedMutation<void>(() async {
      final SharedPreferences prefs =
          await SharedPreferences.getInstance();

      await prefs.setInt(_tasbihCountKey, 0);
    });
  }

  static Future<List<DailyActivityRecord>>
      _loadHistoryUnlocked({
    SharedPreferences? prefs,
  }) async {
    final SharedPreferences sp =
        prefs ?? await SharedPreferences.getInstance();

    final String? raw = sp.getString(_historyKey);

    final List<DailyActivityRecord> records =
        <DailyActivityRecord>[];

    if (raw != null && raw.isNotEmpty) {
      try {
        final dynamic decoded = jsonDecode(raw);

        if (decoded is List) {
          for (final dynamic item in decoded) {
            if (item is Map) {
              records.add(
                DailyActivityRecord.fromMap(item),
              );
            }
          }
        }
      } catch (_) {}
    }

    if (records.isEmpty) {
      final List<DailyActivityRecord> initial =
          <DailyActivityRecord>[
        DailyActivityRecord(dateKey: _todayKey()),
      ];

      await _saveHistory(initial, prefs: sp);

      return initial;
    }

    return records;
  }

  static Future<List<DailyActivityRecord>>
      loadHistory() async {
    return _loadHistoryUnlocked();
  }

  static Future<void> _saveHistory(
    List<DailyActivityRecord> list, {
    SharedPreferences? prefs,
  }) async {
    final SharedPreferences sp =
        prefs ?? await SharedPreferences.getInstance();

    final String encoded =
        jsonEncode(list.map((e) => e.toMap()).toList());

    await sp.setString(_historyKey, encoded);

    if (!_historyController.isClosed) {
      _historyController.add(
        List<DailyActivityRecord>.unmodifiable(list),
      );
    }
  }

  static Future<DailyActivityRecord>
      getTodayRecord() async {
    final List<DailyActivityRecord> list =
        await loadHistory();

    final String today = _todayKey();

    for (final DailyActivityRecord r in list) {
      if (r.dateKey == today) {
        return r;
      }
    }

    return DailyActivityRecord(dateKey: today);
  }

  static Future<void> _recordDailyActivityUnlocked({
    required SharedPreferences prefs,
    int tasbihDelta = 0,
    int storiesDelta = 0,
    int adhkarDelta = 0,
    int wirdDelta = 0,
  }) async {
    final List<DailyActivityRecord> list =
        List<DailyActivityRecord>.from(
      await _loadHistoryUnlocked(prefs: prefs),
    );

    final String today = _todayKey();

    int foundIndex = -1;

    for (int i = 0; i < list.length; i++) {
      if (list[i].dateKey == today) {
        foundIndex = i;
        break;
      }
    }

    if (foundIndex >= 0) {
      final DailyActivityRecord existing =
          list[foundIndex];

      list[foundIndex] = existing.copyWith(
        tasbihCount: math.max(
          0,
          existing.tasbihCount + tasbihDelta,
        ).toInt(),
        storiesRead: math.max(
          0,
          existing.storiesRead + storiesDelta,
        ).toInt(),
        adhkarCompleted: math.max(
          0,
          existing.adhkarCompleted + adhkarDelta,
        ).toInt(),
        wirdCompleted: math.max(
          0,
          existing.wirdCompleted + wirdDelta,
        ).toInt(),
      );
    } else {
      list.insert(
        0,
        DailyActivityRecord(
          dateKey: today,
          tasbihCount: math.max(0, tasbihDelta).toInt(),
          storiesRead: math.max(0, storiesDelta).toInt(),
          adhkarCompleted: math.max(0, adhkarDelta).toInt(),
          wirdCompleted: math.max(0, wirdDelta).toInt(),
        ),
      );
    }

    await _saveHistory(list, prefs: prefs);
    await _syncTotalsMirror(
      prefs,
      list: list,
      tasbihDelta: tasbihDelta,
      storiesDelta: storiesDelta,
      adhkarDelta: adhkarDelta,
      wirdDelta: wirdDelta,
    );
  }

  static Map<String, int> _readTotalsMirrorMap(SharedPreferences prefs) {
    final result = <String, int>{
      'adhkarCompleted': 0,
      'tasbihCount': 0,
      'wirdCompleted': 0,
      'storiesRead': 0,
      'activeDays': 1,
    };
    final String? raw = prefs.getString(_totalsMirrorKey);
    if (raw == null || raw.isEmpty) return result;
    try {
      final dynamic decoded = jsonDecode(raw);
      if (decoded is Map) {
        for (final k in result.keys) {
          final dynamic val = decoded[k];
          if (val is num && val.toInt() > result[k]!) {
            result[k] = val.toInt();
          }
        }
      }
    } catch (_) {}
    return result;
  }

  static Future<void> _syncTotalsMirror(
    SharedPreferences prefs, {
    required List<DailyActivityRecord> list,
    int tasbihDelta = 0,
    int storiesDelta = 0,
    int adhkarDelta = 0,
    int wirdDelta = 0,
  }) async {
    int sumTasbih = 0;
    int sumStories = 0;
    int sumAdhkar = 0;
    int sumWird = 0;
    for (final DailyActivityRecord rec in list) {
      sumTasbih += rec.tasbihCount;
      sumStories += rec.storiesRead;
      sumAdhkar += rec.adhkarCompleted;
      sumWird += rec.wirdCompleted;
    }

    final prev = _readTotalsMirrorMap(prefs);
    final int directTasbih = prefs.getInt(_tasbihCountKey) ?? 0;
    final int daysCount = list.isEmpty ? 1 : list.length;

    final nextMirror = <String, int>{
      'adhkarCompleted': math.max(
        sumAdhkar,
        math.max(0, (prev['adhkarCompleted'] ?? 0) + math.max(0, adhkarDelta)),
      ),
      'tasbihCount': math.max(
        math.max(sumTasbih, directTasbih),
        math.max(0, (prev['tasbihCount'] ?? 0) + math.max(0, tasbihDelta)),
      ),
      'wirdCompleted': math.max(
        sumWird,
        math.max(0, (prev['wirdCompleted'] ?? 0) + math.max(0, wirdDelta)),
      ),
      'storiesRead': math.max(
        sumStories,
        math.max(0, (prev['storiesRead'] ?? 0) + math.max(0, storiesDelta)),
      ),
      'activeDays': math.max(daysCount, prev['activeDays'] ?? 1),
    };

    await prefs.setString(_totalsMirrorKey, jsonEncode(nextMirror));
  }

  static Future<void> recordDailyActivity({
    int tasbihDelta = 0,
    int storiesDelta = 0,
    int adhkarDelta = 0,
    int wirdDelta = 0,
  }) {
    return _runSerializedMutation<void>(() async {
      final SharedPreferences prefs =
          await SharedPreferences.getInstance();
      await _recordDailyActivityUnlocked(
        prefs: prefs,
        tasbihDelta: tasbihDelta,
        storiesDelta: storiesDelta,
        adhkarDelta: adhkarDelta,
        wirdDelta: wirdDelta,
      );
    });
  }

  static Future<void> recordStoryRead({
    int delta = 1,
  }) async {
    await recordDailyActivity(storiesDelta: delta);
  }

  static Future<void> recordDhikrCompleted({
    int delta = 1,
  }) async {
    await recordDailyActivity(adhkarDelta: delta);
  }

  static Future<void> recordWirdCompleted({
    int delta = 1,
  }) async {
    await recordDailyActivity(wirdDelta: delta);
  }

  static Future<void> syncNativePendingStats() {
    return _runSerializedMutation<void>(() async {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      try {
        await prefs.reload();
      } catch (_) {}
      final dynamic rawPending = prefs.get(_nativeWirdPendingKey);
      int pending = 0;
      if (rawPending is int) {
        pending = rawPending;
      } else if (rawPending is num) {
        pending = rawPending.toInt();
      } else if (rawPending is String) {
        pending = int.tryParse(rawPending.trim()) ?? 0;
      }
      if (pending > 0) {
        await prefs.setInt(_nativeWirdPendingKey, 0);
        await _recordDailyActivityUnlocked(
          prefs: prefs,
          wirdDelta: pending,
        );
      }
    });
  }

  // FIX: تحديد نوع Future حتى يستطيع Dart استنتاج
  // نوع Map الذي تستخدمه شاشة الإحصائيات.
  static Future<Map<String, int>> getTodayStats() async {
    await syncNativePendingStats();
    final DailyActivityRecord rec =
        await getTodayRecord();

    return <String, int>{
      'adhkarCompleted': rec.adhkarCompleted,
      'tasbihCount': rec.tasbihCount,
      'wirdCompleted': rec.wirdCompleted,
      'storiesRead': rec.storiesRead,
    };
  }

  // FIX: إرجاع Map<String, int> صراحة.
  static Future<Map<String, int>> getTotalStats() async {
    await syncNativePendingStats();
    final SharedPreferences prefs = await SharedPreferences.getInstance();
    final List<DailyActivityRecord> list =
        await _loadHistoryUnlocked(prefs: prefs);

    int totalTasbih = 0;
    int totalStories = 0;
    int totalAdhkar = 0;
    int totalWird = 0;

    for (final DailyActivityRecord rec in list) {
      totalTasbih += rec.tasbihCount;
      totalStories += rec.storiesRead;
      totalAdhkar += rec.adhkarCompleted;
      totalWird += rec.wirdCompleted;
    }

    final int directTasbih = prefs.getInt(_tasbihCountKey) ?? 0;
    final int activeDays = list.isEmpty ? 1 : list.length;
    final prevMirror = _readTotalsMirrorMap(prefs);

    final merged = <String, int>{
      'adhkarCompleted': math.max(totalAdhkar, prevMirror['adhkarCompleted'] ?? 0),
      'tasbihCount': math.max(
        math.max(totalTasbih, directTasbih),
        prevMirror['tasbihCount'] ?? 0,
      ),
      'wirdCompleted': math.max(totalWird, prevMirror['wirdCompleted'] ?? 0),
      'storiesRead': math.max(totalStories, prevMirror['storiesRead'] ?? 0),
      'activeDays': math.max(activeDays, prevMirror['activeDays'] ?? 1),
    };

    if (merged['adhkarCompleted'] != prevMirror['adhkarCompleted'] ||
        merged['tasbihCount'] != prevMirror['tasbihCount'] ||
        merged['wirdCompleted'] != prevMirror['wirdCompleted'] ||
        merged['storiesRead'] != prevMirror['storiesRead'] ||
        merged['activeDays'] != prevMirror['activeDays']) {
      await prefs.setString(_totalsMirrorKey, jsonEncode(merged));
    }

    return merged;
  }

  static Map<String, TimeOfDay>
      calculatePrayerTimesForDate({
    required double latitude,
    required double longitude,
    DateTime? date,
    double? timeZoneOffsetHours,
    String? calculationMethodId,
  }) {
    final DateTime targetDate = date ?? DateTime.now();

    final double tzHours =
        timeZoneOffsetHours ??
            _customTimeZoneOffsetHours ??
            (targetDate.timeZoneOffset.inMinutes / 60.0);

    final DateTime startOfYear =
        DateTime(targetDate.year, 1, 1);

    final int dayOfYear =
        targetDate.difference(startOfYear).inDays + 1;

    double deg2rad(double deg) =>
        deg * math.pi / 180.0;

    double rad2deg(double rad) =>
        rad * 180.0 / math.pi;

    final double g =
        (2.0 * math.pi / 365.0) * (dayOfYear - 1);

    final double eqTime = 229.18 *
        (0.000075 +
            0.001868 * math.cos(g) -
            0.032077 * math.sin(g) -
            0.014615 * math.cos(2.0 * g) -
            0.040849 * math.sin(2.0 * g));

    final double decl = 0.006918 -
        0.399912 * math.cos(g) +
        0.070257 * math.sin(g) -
        0.006758 * math.cos(2.0 * g) +
        0.000907 * math.sin(2.0 * g) -
        0.002697 * math.cos(3.0 * g) +
        0.00148 * math.sin(3.0 * g);

    final double solarNoonMin =
        720.0 -
            4.0 * longitude -
            eqTime +
            (tzHours * 60.0);

    double hourAngleMinutes(double zenithDeg) {
      final double latRad = deg2rad(latitude);
      final double denom = math.cos(latRad) * math.cos(decl);
      if (denom.abs() < 1e-9) return 0.0;

      final double cosH =
          (math.cos(deg2rad(zenithDeg)) -
                  math.sin(latRad) * math.sin(decl)) /
              denom;

      final double clamped =
          cosH.clamp(-1.0, 1.0).toDouble();

      return rad2deg(math.acos(clamped)) * 4.0;
    }

    final PrayerCalculationMethod method = resolveEffectiveMethod(
      latitude: latitude,
      longitude: longitude,
      overrideId: calculationMethodId,
    );

    final int fajrMin =
        (solarNoonMin -
                hourAngleMinutes(90.0 + method.fajrAngle))
            .round();

    final int sunriseMin =
        (solarNoonMin - hourAngleMinutes(90.833))
            .round();

    final int dhuhrMin = solarNoonMin.round();

    final double latRad = deg2rad(latitude);

    final double tanAsr =
        1.0 /
            (1.0 +
                math.tan((latRad - decl).abs()));

    final double asrAltRad = math.atan(tanAsr);

    final double cosAsrH =
        (math.sin(asrAltRad) -
                math.sin(latRad) * math.sin(decl)) /
            (math.cos(latRad) * math.cos(decl));

    final int asrMin =
        (solarNoonMin +
                rad2deg(
                      math.acos(
                        cosAsrH.clamp(-1.0, 1.0),
                      ),
                    ) *
                    4.0)
            .round();

    final int maghribMin =
        (solarNoonMin + hourAngleMinutes(90.833))
            .round();

    final int ishaMin = method.ishaFixedMinutesAfterMaghrib > 0
        ? maghribMin + method.ishaFixedMinutesAfterMaghrib
        : (solarNoonMin + hourAngleMinutes(90.0 + method.ishaAngle))
            .round();

    TimeOfDay toTimeOfDay(int mins) {
      final int normalized =
          ((mins % 1440) + 1440) % 1440;

      return TimeOfDay(
        hour: normalized ~/ 60,
        minute: normalized % 60,
      );
    }

    return <String, TimeOfDay>{
      'الفجر': toTimeOfDay(fajrMin),
      'الشروق': toTimeOfDay(sunriseMin),
      'الظهر': toTimeOfDay(dhuhrMin),
      'العصر': toTimeOfDay(asrMin),
      'المغرب': toTimeOfDay(maghribMin),
      'العشاء': toTimeOfDay(ishaMin),
    };
  }

  static Map<String, TimeOfDay>
      defaultPrayerTimesForToday() {
    return calculatePrayerTimesForDate(
      latitude: _userLat,
      longitude: _userLng,
      date: DateTime.now(),
      timeZoneOffsetHours:
          _customTimeZoneOffsetHours,
    );
  }

  // FIX: تحديد نوع Future وإرجاع خريطة أوقات الصلاة.
  static Future<Map<String, TimeOfDay>> loadPrayerTimes() async {
    final SharedPreferences prefs =
        await SharedPreferences.getInstance();

    final String? raw =
        prefs.getString(_prayerTimesKey);

    final Map<String, TimeOfDay> defaults =
        Map<String, TimeOfDay>.from(
      defaultPrayerTimesForToday(),
    );

    if (raw == null || raw.isEmpty) {
      return defaults;
    }

    try {
      final dynamic decoded = jsonDecode(raw);

      if (decoded is Map) {
        decoded.forEach(
          (dynamic key, dynamic value) {
            if (value is String &&
                value.contains(':')) {
              final List<String> parts =
                  value.split(':');

              if (parts.length >= 2) {
                final int? h =
                    int.tryParse(parts[0]);

                final int? m =
                    int.tryParse(parts[1]);

                if (h != null &&
                    m != null &&
                    h >= 0 &&
                    h <= 23 &&
                    m >= 0 &&
                    m <= 59) {
                  defaults[key.toString()] =
                      TimeOfDay(hour: h, minute: m);
                }
              }
            }
          },
        );
      }
    } catch (_) {}

    return defaults;
  }

  static Future<void> savePrayerTimes(
    Map<String, TimeOfDay> times, {
    bool markAsManual = true,
  }) async {
    final SharedPreferences prefs =
        await SharedPreferences.getInstance();

    final Map<String, String> serialized =
        <String, String>{};

    times.forEach((String name, TimeOfDay tod) {
      serialized[name] =
          '${tod.hour.toString().padLeft(2, '0')}:'
          '${tod.minute.toString().padLeft(2, '0')}';
    });

    await prefs.setString(
      _prayerTimesKey,
      jsonEncode(serialized),
    );

    if (markAsManual) {
      await prefs.setBool(
        _manualPrayersKey,
        true,
      );
    }
  }

  static Future<bool> scheduleNativeAdhan(
    Map<String, TimeOfDay> times,
  ) async {
    for (final String name in _fivePrayerNames) {
      if (times[name] == null) {
        debugPrint(
          'Adhan: وقت صلاة $name غير موجود.',
        );
        return false;
      }
    }

    try {
      return await UnifiedAdhanEngine.rescheduleAll(
        explicitTimes: times,
      );
    } catch (e) {
      debugPrint(
        'Adhan: تعذر جدولة الأذان عبر المحرك الموحّد: $e',
      );

      return false;
    }
  }

  static Future<void> cancelNativeAdhan() async {
    try {
      await UnifiedAdhanEngine.cancelAll();
    } catch (e) {
      debugPrint(
        'Adhan: تعذر إلغاء الأذان عبر المحرك الموحّد: $e',
      );
    }
  }

  static Future<void> syncPrayerReminders({
    Map<String, TimeOfDay>? customTimes,
  }) async {
    final Map<String, TimeOfDay> times =
        customTimes ?? await loadPrayerTimes();

    await savePrayerTimes(
      times,
      markAsManual: customTimes != null,
    );

    await scheduleNativeAdhan(times);
  }
}
