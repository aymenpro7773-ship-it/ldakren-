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
  final bool triggeredByNative;

  const AdhanRingEvent({
    required this.prayerName,
    required this.timeLabel,
    required this.playAudio,
    this.triggeredByNative = false,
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

  static const MethodChannel _adhanChannel =
      MethodChannel('muslim_adhkar/adhan_channel');

  static const List<String> fivePrayers = <String>[
    'Ø§Ù„ÙØ¬Ø±',
    'Ø§Ù„Ø¸Ù‡Ø±',
    'Ø§Ù„Ø¹ØµØ±',
    'Ø§Ù„Ù…ØºØ±Ø¨',
    'Ø§Ù„Ø¹Ø´Ø§Ø¡',
  ];

  static bool _initialized = false;
  static bool _isScheduling = false;
  static bool _isStopping = false;
  static StreamSubscription<dynamic>? _ringSub;
  static Set<int> _activeRingingIds = <int>{};
  static Timer? _autoStopRingingTimer;
  static String? _lastNativeRingKey;
  static DateTime? _lastNativeRingAt;

  static final StreamController<AdhanRingEvent> _ringEventController =
      StreamController<AdhanRingEvent>.broadcast();

  static final StreamController<void> _stopEventController =
      StreamController<void>.broadcast();

  static Stream<AdhanRingEvent> get onAdhanRingStream =>
      _ringEventController.stream;

  static Stream<void> get onAdhanStoppedStream =>
      _stopEventController.stream;

  static bool get hasActiveRingingAdhan => _activeRingingIds.isNotEmpty;

  static String _format24(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static String _prayerNameFromAlarmId(int id) {
    final idx = (id - _alarmIdBase) % 10;
    if (idx >= 0 && idx < fivePrayers.length) {
      return fivePrayers[idx];
    }
    return 'Ø§Ù„ØµÙ„Ø§Ø©';
  }

  static bool _isAdhanAlarmId(int id) =>
      id >= _alarmIdBase && id < _alarmIdBase + 500;

  static Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
      _adhanChannel.setMethodCallHandler((call) async {
        switch (call.method) {
          case 'onNativeAdhanStarted':
            final args = call.arguments as Map<dynamic, dynamic>?;
            final prayerName = args?['prayerName']?.toString() ?? 'Ø§Ù„ØµÙ„Ø§Ø©';
            final prayerTime = args?['prayerTime']?.toString() ?? '';
            final playAudio = args?['playAudio'] as bool? ?? true;
            final key = '$prayerName|$prayerTime';
            final now = DateTime.now();
            final isDup = _lastNativeRingKey == key &&
                _lastNativeRingAt != null &&
                now.difference(_lastNativeRingAt!) < const Duration(seconds: 30);
            if (!isDup) {
              _lastNativeRingKey = key;
              _lastNativeRingAt = now;
              _ringEventController.add(
                AdhanRingEvent(
                  prayerName: prayerName,
                  timeLabel: prayerTime,
                  playAudio: playAudio,
                  triggeredByNative: true,
                ),
              );
              _autoStopRingingTimer?.cancel();
              _autoStopRingingTimer = Timer(const Duration(minutes: 4), () {
                unawaited(stopRingingAdhan(notifyNative: true));
              });
            }
            break;
          case 'volumeStopAdhanRequested':
          case 'stopAdhan':
          case 'stopAdhanAudio':
          case 'onAdhanDismissed':
            await stopRingingAdhan(notifyNative: false);
            break;
          default:
            break;
        }
      });

      if (Platform.isAndroid) {
        // Ø¹Ù„Ù‰ Ø£Ù†Ø¯Ø±ÙˆÙŠØ¯ Ù†Ø¹ØªÙ…Ø¯ Ø­ØµØ±ÙŠØ§Ù‹ Ø¹Ù„Ù‰ Ù…Ø­Ø±Ùƒ Android Native Ø¯ÙˆÙ† ØªÙ‡ÙŠØ¦Ø© Ù…ÙƒØªØ¨Ø© alarm Ù„ØªØ³Ø±ÙŠØ¹ Ø§Ù„ÙØªØ­
        unawaited(_ringSub?.cancel() ?? Future<void>.value());
        _ringSub = null;
      } else {
        await Alarm.init();
        _ringSub?.cancel();
        _ringSub = Alarm.ringing.listen((alarmSet) {
          final nextIds = <int>{};
          for (final item in alarmSet.alarms) {
            if (_isAdhanAlarmId(item.id)) {
              nextIds.add(item.id);
              if (!_activeRingingIds.contains(item.id)) {
                final prayerName = _prayerNameFromAlarmId(item.id);
                final timeLabel =
                    _format24(TimeOfDay.fromDateTime(item.dateTime));
                final vol = item.volumeSettings.volume ?? 0.85;
                _ringEventController.add(
                  AdhanRingEvent(
                    prayerName: prayerName,
                    timeLabel: timeLabel,
                    playAudio: vol > 0.0,
                    triggeredByNative: false,
                  ),
                );
                _autoStopRingingTimer?.cancel();
                _autoStopRingingTimer = Timer(const Duration(minutes: 4), () {
                  unawaited(stopRingingAdhan());
                });
              }
            }
          }
          final bool hadActive = _activeRingingIds.isNotEmpty;
          _activeRingingIds = nextIds;
          if (hadActive && _activeRingingIds.isEmpty) {
            _autoStopRingingTimer?.cancel();
            _autoStopRingingTimer = null;
            if (!_isStopping) {
              unawaited(stopRingingAdhan(notifyNative: true));
            }
          } else if (_activeRingingIds.isEmpty) {
            _autoStopRingingTimer?.cancel();
            _autoStopRingingTimer = null;
          }
        });
      }
    }

    await AzkariHubService.loadSavedLocation();
    await rescheduleAll();
    unawaited(AzkariHubService.syncPrayerTimesFromInternet(force: false));
  }

  /// ÙŠÙ…ÙƒÙ† Ø§Ø³ØªØ¯Ø¹Ø§Ø¤Ù‡Ø§ Ø¹Ù†Ø¯ Ø¶ØºØ· Ø£Ø²Ø±Ø§Ø± Ø§Ù„ØµÙˆØª ÙÙŠ Flutter Ù„Ø¥ÙŠÙ‚Ø§Ù Ø§Ù„Ø£Ø°Ø§Ù† Ø¥Ø°Ø§ ÙƒØ§Ù† ÙŠØ±Ù†
  static Future<bool> handleVolumeButtonPressed() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return false;
    final bool ringingNow = await isAnyAdhanCurrentlyRinging();
    if (!ringingNow) return false;
    await stopRingingAdhan(notifyNative: true);
    return true;
  }

  static Future<bool> isAnyAdhanCurrentlyRinging() async {
    if (_activeRingingIds.isNotEmpty) return true;
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final nativePlaying =
            await _adhanChannel.invokeMethod<bool>('isNativeAdhanPlaying') ??
                false;
        return nativePlaying;
      } catch (_) {
        return false;
      }
    }
    try {
      final existing = await Alarm.getAlarms();
      for (final item in existing) {
        if (_isAdhanAlarmId(item.id) && await Alarm.isRinging(item.id)) {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  static Future<void> cancelAll() async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    try {
      if (Platform.isAndroid) {
        try {
          await _adhanChannel.invokeMethod<void>('cancelPrayerTimes');
        } catch (_) {}
        return;
      }
      final existing = await Alarm.getAlarms();
      for (final item in existing) {
        if (_isAdhanAlarmId(item.id)) {
          final isRingingNow = _activeRingingIds.contains(item.id) ||
              await Alarm.isRinging(item.id);
          if (!isRingingNow) {
            await Alarm.stop(item.id);
          }
        }
      }
    } catch (_) {}
  }

  static Future<void> stopRingingAdhan({bool notifyNative = true}) async {
    if (kIsWeb || (!Platform.isAndroid && !Platform.isIOS)) return;
    if (_isStopping) {
      if (notifyNative && Platform.isAndroid) {
        try {
          await _adhanChannel.invokeMethod<void>('stopNativeAdhanAndOverlay');
        } catch (_) {}
      }
      return;
    }
    _isStopping = true;

    _autoStopRingingTimer?.cancel();
    _autoStopRingingTimer = null;
    _lastNativeRingKey = null;
    _lastNativeRingAt = null;

    try {
      if (Platform.isAndroid) {
        _activeRingingIds.clear();
        if (notifyNative) {
          try {
            await _adhanChannel.invokeMethod<void>('stopNativeAdhanAndOverlay');
          } catch (_) {}
        }
        if (!_stopEventController.isClosed) {
          _stopEventController.add(null);
        }
        return;
      }

      final now = DateTime.now();
      final existing = await Alarm.getAlarms();

      for (final item in existing) {
        if (!_isAdhanAlarmId(item.id)) continue;
        final bool isActive = _activeRingingIds.contains(item.id) ||
            await Alarm.isRinging(item.id) ||
            !item.dateTime.isAfter(now);
        if (isActive) {
          try {
            await Alarm.stop(item.id);
          } catch (_) {}
        }
      }

      for (final id in List<int>.from(_activeRingingIds)) {
        try {
          await Alarm.stop(id);
        } catch (_) {}
      }

      _activeRingingIds.clear();

      if (!_stopEventController.isClosed) {
        _stopEventController.add(null);
      }
    } catch (e) {
      debugPrint('UnifiedAdhanEngine stopRingingAdhan error: $e');
    } finally {
      _isStopping = false;
    }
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
        if (Platform.isIOS) {
          await Alarm.init();
        }
        _initialized = true;
      }

      await AzkariHubService.loadSavedLocation();

      final prefs = await SharedPreferences.getInstance();
      final masterEnabled = prefs.getBool(_masterEnabledKey) ?? true;

      if (Platform.isAndroid) {
        if (!masterEnabled) {
          try {
            await _adhanChannel.invokeMethod<void>('cancelPrayerTimes');
          } catch (_) {}
          return true;
        }

        final manualMode = await AzkariHubService.isManualPrayerModeEnabled();
        final fallbackTimes =
            explicitTimes ?? await AzkariHubService.loadPrayerTimes();
        final now = DateTime.now();
        final todayDate = DateTime(now.year, now.month, now.day);

        final Map<String, TimeOfDay> todayTimes;
        if (explicitTimes != null) {
          todayTimes = explicitTimes;
        } else if (manualMode) {
          todayTimes = fallbackTimes;
        } else {
          final cachedOnline =
              await AzkariHubService.getCachedOnlineTimesForDate(todayDate);
          todayTimes = cachedOnline ??
              AzkariHubService.calculatePrayerTimesForDate(
                latitude: AzkariHubService.userLatitude,
                longitude: AzkariHubService.userLongitude,
                date: todayDate,
                timeZoneOffsetHours: AzkariHubService.customTimeZoneOffsetHours,
              );
        }

        final nativeList = <Map<String, dynamic>>[];
        for (final name in fivePrayers) {
          final tod = todayTimes[name] ?? fallbackTimes[name];
          if (tod != null) {
            nativeList.add(<String, dynamic>{
              'name': name,
              'hour': tod.hour,
              'minute': tod.minute,
            });
          }
        }
        if (nativeList.length == fivePrayers.length) {
          try {
            await _adhanChannel.invokeMethod<bool>('schedulePrayerTimes', {
              'prayers': nativeList,
            });
          } catch (e) {
            debugPrint('UnifiedAdhanEngine native schedulePrayerTimes error: $e');
          }
        }
        return true;
      }

      // Ù…Ø³Ø§Ø± iOS: Ø¬Ø¯ÙˆÙ„Ø© 30 ÙŠÙˆÙ…Ø§Ù‹ Ø¹Ø¨Ø± Ù…ÙƒØªØ¨Ø© alarm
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
            androidFullScreenIntent: false,
            volumeSettings: VolumeSettings.fixed(
              volume: audioEnabled ? savedVol : 0.0,
              volumeEnforced: audioEnabled,
            ),
            notificationSettings: NotificationSettings(
              title: 'Ø­Ø§Ù† Ø§Ù„Ø¢Ù† Ù…ÙˆØ¹Ø¯ Ø£Ø°Ø§Ù† $prayerName ($timeLabel)',
              body:
                  'Ø­ÙŽÙŠÙŽÙ‘ Ø¹ÙŽÙ„ÙŽÙ‰ Ø§Ù„ØµÙŽÙ‘Ù„ÙŽØ§Ø©Ù â€¢ Ø­ÙŽÙŠÙŽÙ‘ Ø¹ÙŽÙ„ÙŽÙ‰ Ø§Ù„Ù’ÙÙŽÙ„ÙŽØ§Ø­Ù\nØ§Ø³ØªØ¹Ø¯ Ù„Ù„ØµÙ„Ø§Ø© ÙˆØ§ØºØªÙ†Ù… Ø£Ø¬Ø± Ø§Ù„ÙˆÙ‚Øª ÙˆØ§Ù„Ø°ÙƒØ±',
              stopButton: 'Ø¥ÙŠÙ‚Ø§Ù Ø§Ù„Ø£Ø°Ø§Ù†',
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
