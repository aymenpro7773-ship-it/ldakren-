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
