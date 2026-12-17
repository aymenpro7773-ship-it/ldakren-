
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:alarm/alarm.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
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
  static const int _daysAhead = 60;
  static const int _idSpan = _daysAhead * 100;

  static const String _adhanAssetPath =
      'assets/audio/adhan_call.mp3';

  static const String _masterEnabledKey =
      'azkari_adhan_master_enabled_v1';

  static const String _audioEnabledKey =
      'azkari_adhan_audio_enabled_v1';

  static const String _disabledPrayersKey =
      'azkari_adhan_disabled_prayers_v1';

  static const String _volumePrefix =
      'azkari_adhan_volumes_v1_';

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

  static final StreamController<AdhanRingEvent>
      _ringEventController =
      StreamController<AdhanRingEvent>.broadcast();

  static Stream<AdhanRingEvent> get onAdhanRingStream =>
      _ringEventController.stream;

  static bool get isInitialized => _initialized;

  static String _format24(TimeOfDay time) {
    return '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}';
  }

  static bool get _isSupportedPlatform {
    return !kIsWeb &&
        (Platform.isAndroid || Platform.isIOS);
  }

  static String _prayerNameFromAlarmId(int id) {
    final int idx = (id - _alarmIdBase) % 100;

    if (idx >= 0 && idx < fivePrayers.length) {
      return fivePrayers[idx];
    }

    return 'الصلاة';
  }

  // ==========================================
  // تهيئة محرك الأذان
  // ==========================================

  static Future<void> init() async {
    if (_initialized) return;

    if (!_isSupportedPlatform) return;

    try {
      await Alarm.init();

      _initialized = true;

      _ringSub?.cancel();

      _ringSub = Alarm.ringing.listen(
        (alarmSet) async {
          try {
            final Set<int> nextIds = <int>{};

            final prefs =
                await SharedPreferences.getInstance();

            final bool audioEnabled =
                prefs.getBool(_audioEnabledKey) ?? true;

            for (final item in alarmSet.alarms) {
              if (item.id >= _alarmIdBase &&
                  item.id < _alarmIdBase + _idSpan) {
                nextIds.add(item.id);

                if (!_activeRingingIds.contains(item.id)) {
                  final String prayerName =
                      _prayerNameFromAlarmId(item.id);

                  final String timeLabel = _format24(
                    TimeOfDay.fromDateTime(item.dateTime),
                  );

                  final double? configuredVolume =
                      item.volumeSettings.volume;

                  final double volume =
                      configuredVolume ??
                          (audioEnabled ? 0.85 : 0.0);

                  if (!_ringEventController.isClosed) {
                    _ringEventController.add(
                      AdhanRingEvent(
                        prayerName: prayerName,
                        timeLabel: timeLabel,
                        playAudio:
                            audioEnabled && volume > 0.0,
                      ),
                    );
                  }
                }
              }
            }

            _activeRingingIds = nextIds;
          } catch (e) {
            debugPrint(
              'UnifiedAdhanEngine ringing error: $e',
            );
          }
        },
      );
    } catch (e) {
      debugPrint(
        'UnifiedAdhanEngine init alarm warning: $e',
      );
    }

    try {
      await AzkariHubService.loadSavedLocation();

      await rescheduleAll();

      unawaited(
        () async {
          try {
            await AzkariHubService
                .syncPrayerTimesFromInternet();
          } catch (e) {
            debugPrint(
              'UnifiedAdhanEngine online sync warning: $e',
            );
          }
        }(),
      );
    } catch (e) {
      debugPrint(
        'UnifiedAdhanEngine startup warning: $e',
      );
    }
  }

  // ==========================================
  // إلغاء جميع مواعيد الأذان
  // ==========================================

  static Future<void> cancelAll() async {
    if (!_isSupportedPlatform) return;

    try {
      if (!_initialized) {
        await Alarm.init();
        _initialized = true;
      }

      final existing = await Alarm.getAlarms();

      for (final item in existing) {
        if (item.id >= _alarmIdBase &&
            item.id < _alarmIdBase + _idSpan) {
          await Alarm.stop(item.id);
        }
      }

      _activeRingingIds.clear();
    } catch (e) {
      debugPrint(
        'UnifiedAdhanEngine cancelAll warning: $e',
      );
    }
  }

  // ==========================================
  // إيقاف الأذان الجاري فقط
  // ==========================================

  static Future<void> stopRingingAdhan() async {
    if (!_isSupportedPlatform) return;

    try {
      final List<int> ringingIds =
          _activeRingingIds.toList();

      for (final int id in ringingIds) {
        await Alarm.stop(id);
      }

      _activeRingingIds.clear();
    } catch (e) {
      debugPrint(
        'UnifiedAdhanEngine stopRinging warning: $e',
      );
    }
  }

  // ==========================================
  // الصلوات المعطلة
  // ==========================================

  static Future<Set<String>> _getDisabledPrayers(
    SharedPreferences prefs,
  ) async {
    final String? raw =
        prefs.getString(_disabledPrayersKey);

    if (raw == null || raw.isEmpty) {
      return <String>{};
    }

    try {
      final dynamic decoded = jsonDecode(raw);

      if (decoded is List) {
        return decoded
            .map((dynamic item) => item.toString())
            .toSet();
      }
    } catch (e) {
      debugPrint(
        'UnifiedAdhanEngine disabled prayers parse warning: $e',
      );
    }

    return <String>{};
  }

  // ==========================================
  // مستوى صوت الصلاة
  // ==========================================

  static double _resolveSavedVolume(
    SharedPreferences prefs,
    String prayerName,
  ) {
    final dynamic raw =
        prefs.get('$_volumePrefix$prayerName');

    if (raw is num && raw.isFinite) {
      return raw.toDouble().clamp(0.05, 1.0).toDouble();
    }

    if (raw is String) {
      final double? parsed =
          double.tryParse(raw.trim());

      if (parsed != null && parsed.isFinite) {
        return parsed.clamp(0.05, 1.0).toDouble();
      }
    }

    return 0.85;
  }

  // ==========================================
  // جدولة جميع الصلوات
  // ==========================================

  static Future<bool> rescheduleAll({
    Map<String, TimeOfDay>? explicitTimes,
  }) async {
    if (!_isSupportedPlatform) return false;

    if (_isScheduling) return false;

    _isScheduling = true;

    try {
      if (!_initialized) {
        await Alarm.init();
        _initialized = true;
      }

      final SharedPreferences prefs =
          await SharedPreferences.getInstance();

      final bool masterEnabled =
          prefs.getBool(_masterEnabledKey) ?? true;

      await cancelAll();

      if (!masterEnabled) {
        return true;
      }

      final bool audioEnabled =
          prefs.getBool(_audioEnabledKey) ?? true;

      final Set<String> disabled =
          await _getDisabledPrayers(prefs);

      final bool manualMode =
          await AzkariHubService
              .isManualPrayerModeEnabled();

      final Map<String, TimeOfDay> fallbackTimes =
          explicitTimes ??
              await AzkariHubService.loadPrayerTimes();

      final DateTime now = DateTime.now();

      for (int dayOffset = 0;
          dayOffset < _daysAhead;
          dayOffset++) {
        final DateTime targetDate =
            DateTime(now.year, now.month, now.day)
                .add(Duration(days: dayOffset));

        final Map<String, TimeOfDay> dayTimes;

        if (explicitTimes != null && dayOffset == 0) {
          dayTimes = explicitTimes;
        } else if (manualMode ||
            !AzkariHubService.hasRealLocation) {
          dayTimes = fallbackTimes;
        } else {
          final Map<String, TimeOfDay>? cachedOnline =
              await AzkariHubService
                  .getCachedOnlineTimesForDate(targetDate);

          dayTimes = cachedOnline ??
              AzkariHubService.calculatePrayerTimesForDate(
                latitude:
                    AzkariHubService.userLatitude,
                longitude:
                    AzkariHubService.userLongitude,
                date: targetDate,
                timeZoneOffsetHours:
                    AzkariHubService
                        .customTimeZoneOffsetHours,
              );
        }

        for (int prayerIdx = 0;
            prayerIdx < fivePrayers.length;
            prayerIdx++) {
          final String prayerName =
              fivePrayers[prayerIdx];

          if (disabled.contains(prayerName)) {
            continue;
          }

          final TimeOfDay? tod =
              dayTimes[prayerName] ??
                  fallbackTimes[prayerName];

          if (tod == null) {
            continue;
          }

          final DateTime triggerDateTime = DateTime(
            targetDate.year,
            targetDate.month,
            targetDate.day,
            tod.hour,
            tod.minute,
          );

          if (!triggerDateTime.isAfter(
            now.add(const Duration(seconds: 2)),
          )) {
            continue;
          }

          final int alarmId =
              _alarmIdBase +
                  (dayOffset * 100) +
                  prayerIdx;

          final String timeLabel = _format24(tod);

          final double savedVol =
              _resolveSavedVolume(prefs, prayerName);

          final double alarmVolume =
              audioEnabled ? savedVol : 0.0;

          final AlarmSettings settings = AlarmSettings(
            id: alarmId,
            dateTime: triggerDateTime,
            assetAudioPath: _adhanAssetPath,
            loopAudio: false,
            vibrate: true,
            warningNotificationOnKill: Platform.isIOS,
            androidFullScreenIntent: true,
            volumeSettings: VolumeSettings.fixed(
              volume: alarmVolume,
              volumeEnforced: audioEnabled,
            ),
            notificationSettings: NotificationSettings(
              title:
                  'حان الآن موعد أذان $prayerName ($timeLabel)',
              body:
                  'حَيَّ عَلَى الصَّلَاةِ • حَيَّ عَلَى الْفَلَاحِ\n'
                  'استعد للصلاة واغتنم أجر الوقت والذكر',
              stopButton: 'إيقاف الأذان',
            ),
          );

          await Alarm.set(
            alarmSettings: settings,
          );
        }
      }

      debugPrint(
        'UnifiedAdhanEngine: تم جدولة الأذان بنجاح لمدة $_daysAhead يومًا',
      );

      return true;
    } catch (e, stackTrace) {
      debugPrint(
        'UnifiedAdhanEngine reschedule error: $e',
      );

      debugPrint(stackTrace.toString());

      return false;
    } finally {
      _isScheduling = false;
    }
  }
}
