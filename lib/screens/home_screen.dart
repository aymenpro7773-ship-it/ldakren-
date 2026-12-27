import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/adhan_service.dart';
import '../services/azkari_hub_service.dart';
import '../services/fasting_service.dart';
import '../services/notification_service.dart';
import '../theme/app_theme.dart';
import 'settings_screen.dart';
import 'tabs/adhkar_tab.dart';
import 'tabs/fasting_tab.dart';
import 'tabs/notification_tab.dart';
import 'tabs/qibla_tab.dart';
import 'tabs/quran_tab.dart';
import 'tabs/settings_tab.dart';
import 'tabs/tasbih_tab.dart';
import 'tabs/today_tab.dart';

class _PrimaryAlertBannerData {
  final String title;
  final String body;
  final bool isWird;
  final int remainingWird;
  final int targetWird;
  final int durationSeconds;
  final bool isMorningEveningCircle;
  final bool isEvening;
  final bool isFriday;
  final String audioAsset;
  final String circleLabel;

  const _PrimaryAlertBannerData({
    required this.title,
    required this.body,
    required this.isWird,
    required this.durationSeconds,
    this.remainingWird = 0,
    this.targetWird = 100,
    this.isMorningEveningCircle = false,
    this.isEvening = false,
    this.isFriday = false,
    this.audioAsset = '',
    this.circleLabel = '',
  });
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  static const MethodChannel _overlayChannel =
      MethodChannel('muslim_adhkar/overlay_channel');

  int _tabIndex = 0;
  int _adhkarSectionIndex = 0;
  bool _showFastingTab = true;
  final Set<String> _mountedTabKeys = <String>{'today'};

  AppSettingsState _appSettings = const AppSettingsState();
  NotificationConfigState _notifConfig = const NotificationConfigState();

  Map<String, int> _stats = const {
    'adhkarCompleted': 0,
    'tasbihCount': 0,
    'wirdCompleted': 0,
    'storiesRead': 0,
    'activeDays': 1,
  };

  _PrimaryAlertBannerData? _primaryAlert;
  Timer? _alertAutoHideTimer;
  Timer? _periodicReminderTimer;
  Timer? _periodWatchTimer;
  Timer? _alertHighlightTimer;
  Timer? _circleProgressTimer;
  Timer? _configSyncDebounceTimer;
  List<RegExpMatch> _alertWordMatches = const [];
  int _alertActiveWordIndex = -1;
  double _circleAudioProgress = 0.0;
  static const String _morningTriggeredDayPref = 'azkari_last_morning_circle_day_v1';
  static const String _eveningTriggeredDayPref = 'azkari_last_evening_circle_day_v1';
  static const String _morningDismissedDayPref = 'azkari_dismissed_morning_circle_day_v1';
  static const String _eveningDismissedDayPref = 'azkari_dismissed_evening_circle_day_v1';
  static const String _fridayTriggeredDayPref = 'azkari_last_friday_circle_day_v1';
  static const String _fridaySalawatTriggeredDayPref = 'azkari_last_friday_salawat_day_v1';
  static const String _qiyamTriggeredDayPref = 'azkari_last_qiyam_day_v1';

  String? _lastTriggeredMorningDayKey;
  String? _lastTriggeredEveningDayKey;
  String? _dismissedMorningDayKey;
  String? _dismissedEveningDayKey;
  String? _lastTriggeredFridayDayKey;
  String? _lastTriggeredFridaySalawatDayKey;
  String? _lastTriggeredQiyamDayKey;
  bool _serenityMotionEnabled = true;
  bool _serenityHapticEnabled = true;
  bool _fridayKahfEnabled = true;
  int _fridayKahfHour = 8;
  int _fridayKahfMinute = 0;
  bool _fridaySalawatEnabled = true;
  int _fridaySalawatHour = 16;
  int _fridaySalawatMinute = 0;
  bool _qiyamEnabled = true;
  int _qiyamHour = 23;
  int _qiyamMinute = 0;
  VoidCallback? _serenityPrefsListener;
  bool _initialSettingsLoaded = false;
  bool _generalNotifsEnabled = true;
  bool _morningNotifsEnabled = true;
  bool _eveningNotifsEnabled = true;
  bool _isAppForeground = true;
  int _statsRefreshSeq = 0;

  ({
    String title,
    String message,
    String actionLabel,
    IconData icon,
    Future<void> Function() onAction,
  })? _cloudPrompt;

  StreamSubscription<AdhanAlertPayload?>? _adhanSub;
  StreamSubscription? _historySub;
  StreamSubscription<ExternalAudioSession?>? _audioSub;
  StreamSubscription<bool>? _fastingVisibleSub;
  ExternalAudioSession? _audioSession;
  AdhanAlertPayload? _activeAdhanPayload;

  int _quranJumpSeq = 0;
  int? _quranJumpPage;

  int get _notifTabIndex => _showFastingTab ? 6 : 5;

  void _onExternalRoute(String routeName) {
    if (!mounted) return;
    setState(() {
      if (routeName == '/quran') {
        final targetPage = NotificationService.consumePendingQuranPage();
        if (targetPage != null) {
          _quranJumpPage = targetPage;
          _quranJumpSeq++;
        } else {
          _quranJumpPage = null;
          _quranJumpSeq++;
        }
        _tabIndex = 4;
      } else if (routeName == '/fasting') {
        if (!_showFastingTab) {
          _showFastingTab = true;
          unawaited(FastingService.setFastingTabVisible(true));
        }
        _tabIndex = 5;
      } else if (routeName == '/morning') {
        _adhkarSectionIndex = 1;
        _tabIndex = 1;
      } else if (routeName == '/evening') {
        _adhkarSectionIndex = 2;
        _tabIndex = 1;
      } else if (routeName == '/friday') {
        _adhkarSectionIndex = 5;
        _tabIndex = 1;
      } else if (routeName == '/qibla') {
        _tabIndex = 3;
      } else if (routeName == '/notif' ||
          routeName == '/wird' ||
          routeName == '/my_adhkar') {
        _tabIndex = _notifTabIndex;
      }
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NotificationService.addRouteListener(_onExternalRoute);
    _serenityPrefsListener = () {
      if (mounted) {
        unawaited(_reloadSerenityAndSchedulePrefs());
      }
    };
    NotificationService.serenityPrefsRevision.addListener(_serenityPrefsListener!);
    FastingService.isFastingTabVisible().then((visible) {
      if (mounted && visible != _showFastingTab) {
        setState(() {
          _showFastingTab = visible;
          if (!visible && _tabIndex >= 6) _tabIndex = 5;
        });
      }
    });
    _fastingVisibleSub = FastingService.tabVisibleStream.listen((visible) {
      if (!mounted) return;
      setState(() {
        final wasShowing = _showFastingTab;
        _showFastingTab = visible;
        if (wasShowing && !visible) {
          if (_tabIndex == 5) {
            _tabIndex = 0;
          } else if (_tabIndex > 5) {
            _tabIndex = (_tabIndex - 1).clamp(0, 5);
          }
        } else if (!wasShowing && visible && _tabIndex >= 5) {
          _tabIndex = (_tabIndex + 1).clamp(0, 6);
        }
      });
    });

    _overlayChannel.setMethodCallHandler((call) async {
      if (call.method == 'openQuranPage' && mounted) {
        final args = call.arguments as Map<dynamic, dynamic>?;
        final page = (args?['page'] as num?)?.toInt();
        setState(() {
          _quranJumpPage = (page != null && page >= 1 && page <= 604) ? page : null;
          _quranJumpSeq++;
          _tabIndex = 4;
        });
      } else if (call.method == 'openAdhkarSection' && mounted) {
        final args = call.arguments as Map<dynamic, dynamic>?;
        final category = (args?['categoryIndex'] as num?)?.toInt() ?? 0;
        if (category == 999) {
          final page = (args?['page'] as num?)?.toInt();
          setState(() {
            _quranJumpPage = (page != null && page >= 1 && page <= 604) ? page : null;
            _quranJumpSeq++;
            _tabIndex = 4;
          });
        } else {
          setState(() {
            _adhkarSectionIndex = category.clamp(0, 20);
            _tabIndex = 1;
          });
        }
      } else if (call.method == 'openWirdSection' && mounted) {
        setState(() {
          _tabIndex = _notifTabIndex;
        });
      } else if (call.method == 'overlayPermissionGranted') {
        NotificationService.scheduleRescheduleDebounced(
          delay: const Duration(milliseconds: 250),
        );
        if (mounted) {
          setState(() => _cloudPrompt = null);
          unawaited(_promptForCriticalPermissions());
        }
      }
    });
    _suppressBlackBar();
    _refreshStats();
    _loadInitialAppSettings();
    _reschedulePeriodicAlert();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _consumePendingSection();
      final pendingLaunch = NotificationService.consumePendingLaunchRoute();
      if (pendingLaunch != null && pendingLaunch.isNotEmpty) {
        _onExternalRoute(pendingLaunch);
      }
      Future<void>.delayed(const Duration(milliseconds: 550), () {
        if (mounted) _showStartupMessages();
      });
    });

    _activeAdhanPayload = AdhanNotificationController.currentAlert;
    _adhanSub = AdhanNotificationController.activeAlertStream.listen((payload) {
      if (!mounted) return;
      if (!_appSettings.adhanNotificationEnabled && payload != null) {
        AdhanNotificationController.dismissActiveAlert(stopAudio: true);
        return;
      }
      setState(() => _activeAdhanPayload = payload);
    });

    _audioSession = NotificationService.currentAudioSession;
    _audioSub = NotificationService.audioSessionStream.listen((session) {
      if (!mounted) return;
      setState(() => _audioSession = session);
      _syncCircleProgressPolling();
    });

    _historySub = AzkariHubService.historyStream.listen((_) {
      _refreshStats();
    });

    AdhanNotificationController.startBackgroundWatch(
      loadPrayerTimesFn: _loadPrayerSlots,
    );
  }

  Future<void> _consumePendingSection() async {
    try {
      final idx =
          await _overlayChannel.invokeMethod<int>('consumePendingSection') ??
              -1;
      if (idx == 999 && mounted) {
        final qPage =
            await _overlayChannel.invokeMethod<int>('consumePendingQuranPage') ??
                -1;
        setState(() {
          _quranJumpPage = (qPage >= 1 && qPage <= 604) ? qPage : null;
          _quranJumpSeq++;
          _tabIndex = 4;
        });
        return;
      }
      if (idx == 888 && mounted) {
        setState(() {
          _tabIndex = _notifTabIndex;
        });
        return;
      }
      if (idx >= 0 && mounted) {
        setState(() {
          _adhkarSectionIndex = idx.clamp(0, 20);
          _tabIndex = 1;
        });
      }
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final isNowForeground = state == AppLifecycleState.resumed;
    _isAppForeground = isNowForeground;
    if (isNowForeground) {
      unawaited(_refreshStats());
      unawaited(_loadInitialAppSettings());
      _reschedulePeriodicAlert();
      _startMorningEveningWatch();
    } else {
      _periodicReminderTimer?.cancel();
      _periodWatchTimer?.cancel();
    }
  }

  @override
  void dispose() {
    if (_serenityPrefsListener != null) {
      NotificationService.serenityPrefsRevision.removeListener(_serenityPrefsListener!);
      _serenityPrefsListener = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    NotificationService.removeRouteListener(_onExternalRoute);
    _alertAutoHideTimer?.cancel();
    _periodicReminderTimer?.cancel();
    _periodWatchTimer?.cancel();
    _alertHighlightTimer?.cancel();
    _circleProgressTimer?.cancel();
    _configSyncDebounceTimer?.cancel();
    _adhanSub?.cancel();
    _audioSub?.cancel();
    _fastingVisibleSub?.cancel();
    _historySub?.cancel();
    super.dispose();
  }

  Future<String> _nextRotatingDhikr() async {
    return NotificationService.getNextMyNotificationDhikr();
  }

  Future<void> _loadInitialAppSettings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('azkari_settings_tab_state_v1');
      final rawSound = prefs.getBool('notifSoundEnabled');
      final rawVibration = prefs.getBool('notifVibrationEnabled');
      final bool generalEnabled = prefs.getBool('generalNotifications') ?? true;
      final bool morningEnabled = prefs.getBool('morningNotifications') ?? true;
      final bool eveningEnabled = prefs.getBool('eveningNotifications') ?? true;
      final String? savedTriggeredMorning =
          prefs.getString(_morningTriggeredDayPref);
      final String? savedTriggeredEvening =
          prefs.getString(_eveningTriggeredDayPref);
      final String? savedDismissedMorning =
          prefs.getString(_morningDismissedDayPref);
      final String? savedDismissedEvening =
          prefs.getString(_eveningDismissedDayPref);
      final String? savedTriggeredFriday =
          prefs.getString(_fridayTriggeredDayPref);
      final String? savedTriggeredFridaySalawat =
          prefs.getString(_fridaySalawatTriggeredDayPref);
      final String? savedTriggeredQiyam =
          prefs.getString(_qiyamTriggeredDayPref);
      final bool serenityMotion =
          prefs.getBool(NotificationService.serenityMotionEnabledKey) ?? true;
      final bool serenityHaptic =
          prefs.getBool(NotificationService.serenityHapticEnabledKey) ?? true;
      final bool kahfEnabled =
          prefs.getBool(NotificationService.fridayKahfEnabledKey) ?? true;
      final int kahfHour =
          (prefs.getInt(NotificationService.fridayKahfHourKey) ?? 8).clamp(0, 23);
      final int kahfMinute =
          (prefs.getInt(NotificationService.fridayKahfMinuteKey) ?? 0).clamp(0, 59);
      final bool salawatEnabled =
          prefs.getBool(NotificationService.fridaySalawatEnabledKey) ?? true;
      final int salawatHour =
          (prefs.getInt(NotificationService.fridaySalawatHourKey) ?? 16).clamp(0, 23);
      final int salawatMinute =
          (prefs.getInt(NotificationService.fridaySalawatMinuteKey) ?? 0).clamp(0, 59);
      final bool qiyamEnabled =
          prefs.getBool(NotificationService.qiyamEnabledKey) ?? true;
      final int qiyamHour =
          (prefs.getInt(NotificationService.qiyamHourKey) ?? 23).clamp(0, 23);
      final int qiyamMinute =
          (prefs.getInt(NotificationService.qiyamMinuteKey) ?? 0).clamp(0, 59);

      final String? topThemeMode = prefs.getString('appThemeMode');
      final String? notifRaw = prefs.getString('azkari_notif_tab_state_v1');
      final String? topColorName = prefs.getString('colorName');
      var next = _appSettings.copyWith(
        themeMode: (topThemeMode != null && topThemeMode.isNotEmpty)
            ? topThemeMode
            : _appSettings.themeMode,
        notifSoundEnabled: rawSound ?? _appSettings.notifSoundEnabled,
        notifVibrationEnabled:
            rawVibration ?? _appSettings.notifVibrationEnabled,
      );
      NotificationConfigState nextNotifCfg = _notifConfig;
      if (topColorName != null && topColorName.isNotEmpty) {
        nextNotifCfg = nextNotifCfg.copyWith(colorName: topColorName);
      }
      if (notifRaw != null && notifRaw.isNotEmpty) {
        try {
          final nDecoded = jsonDecode(notifRaw);
          if (nDecoded is Map<String, dynamic>) {
            nextNotifCfg = nextNotifCfg.copyWith(
              colorName: (nDecoded['colorName'] as String?) ??
                  nextNotifCfg.colorName,
              shapeIndex: (nDecoded['shapeIndex'] as int?) ??
                  nextNotifCfg.shapeIndex,
              placement: (nDecoded['placement'] as String?) ??
                  nextNotifCfg.placement,
              sideAlignment: (nDecoded['sideAlignment'] as String?) ??
                  nextNotifCfg.sideAlignment,
              iconShapeName: (nDecoded['iconShapeName'] as String?) ??
                  nextNotifCfg.iconShapeName,
              alertFontFamily: (nDecoded['alertFontFamily'] as String?) ??
                  nextNotifCfg.alertFontFamily,
              intervalMinutes: (nDecoded['intervalMinutes'] as int?) ??
                  nextNotifCfg.intervalMinutes,
              notifEnabled: (nDecoded['notifEnabled'] as bool?) ??
                  nextNotifCfg.notifEnabled,
            );
          }
        } catch (_) {}
      }
      if (raw != null && raw.isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          next = next.copyWith(
            themeMode: (decoded['themeMode'] as String?) ??
                topThemeMode ??
                next.themeMode,
            fontFamily: (decoded['fontFamily'] as String?) ?? next.fontFamily,
            appFontScale:
                ((decoded['appFontScale'] as num?) ?? next.appFontScale)
                    .toDouble(),
            largeTextScale:
                ((decoded['largeTextScale'] as num?) ?? next.largeTextScale)
                    .toDouble(),
            smallTextScale:
                ((decoded['smallTextScale'] as num?) ?? next.smallTextScale)
                    .toDouble(),
            showOrnamentation: (decoded['showOrnamentation'] as bool?) ??
                next.showOrnamentation,
            notifSoundEnabled: (decoded['notifSoundEnabled'] as bool?) ??
                rawSound ??
                next.notifSoundEnabled,
            notifVibrationEnabled:
                (decoded['notifVibrationEnabled'] as bool?) ??
                    rawVibration ??
                    next.notifVibrationEnabled,
            morningAdhkarTime: TimeOfDay(
              hour: (decoded['morningHour'] as int?) ??
                  next.morningAdhkarTime.hour,
              minute: (decoded['morningMinute'] as int?) ??
                  next.morningAdhkarTime.minute,
            ),
            eveningAdhkarTime: TimeOfDay(
              hour: (decoded['eveningHour'] as int?) ??
                  next.eveningAdhkarTime.hour,
              minute: (decoded['eveningMinute'] as int?) ??
                  next.eveningAdhkarTime.minute,
            ),
          );
        }
      }
      if (!mounted) return;
      setState(() {
        _appSettings = next;
        _notifConfig = nextNotifCfg;
        _generalNotifsEnabled = generalEnabled;
        _morningNotifsEnabled = morningEnabled;
        _eveningNotifsEnabled = eveningEnabled;
        _lastTriggeredMorningDayKey ??= savedTriggeredMorning;
        _lastTriggeredEveningDayKey ??= savedTriggeredEvening;
        _dismissedMorningDayKey ??= savedDismissedMorning;
        _dismissedEveningDayKey ??= savedDismissedEvening;
        _lastTriggeredFridayDayKey ??= savedTriggeredFriday;
        _lastTriggeredFridaySalawatDayKey ??= savedTriggeredFridaySalawat;
        _lastTriggeredQiyamDayKey ??= savedTriggeredQiyam;
        _serenityMotionEnabled = serenityMotion;
        _serenityHapticEnabled = serenityHaptic;
        _fridayKahfEnabled = kahfEnabled;
        _fridayKahfHour = kahfHour;
        _fridayKahfMinute = kahfMinute;
        _fridaySalawatEnabled = salawatEnabled;
        _fridaySalawatHour = salawatHour;
        _fridaySalawatMinute = salawatMinute;
        _qiyamEnabled = qiyamEnabled;
        _qiyamHour = qiyamHour;
        _qiyamMinute = qiyamMinute;
        _initialSettingsLoaded = true;
      });
      _startMorningEveningWatch();
    } catch (_) {
      if (mounted) {
        _initialSettingsLoaded = true;
        _startMorningEveningWatch();
      }
    }
  }

  Future<void> _reloadSerenityAndSchedulePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _serenityMotionEnabled =
            prefs.getBool(NotificationService.serenityMotionEnabledKey) ?? true;
        _serenityHapticEnabled =
            prefs.getBool(NotificationService.serenityHapticEnabledKey) ?? true;
        _fridayKahfEnabled =
            prefs.getBool(NotificationService.fridayKahfEnabledKey) ?? true;
        _fridayKahfHour =
            (prefs.getInt(NotificationService.fridayKahfHourKey) ?? 8)
                .clamp(0, 23);
        _fridayKahfMinute =
            (prefs.getInt(NotificationService.fridayKahfMinuteKey) ?? 0)
                .clamp(0, 59);
        _fridaySalawatEnabled =
            prefs.getBool(NotificationService.fridaySalawatEnabledKey) ?? true;
        _fridaySalawatHour =
            (prefs.getInt(NotificationService.fridaySalawatHourKey) ?? 16)
                .clamp(0, 23);
        _fridaySalawatMinute =
            (prefs.getInt(NotificationService.fridaySalawatMinuteKey) ?? 0)
                .clamp(0, 59);
        _qiyamEnabled =
            prefs.getBool(NotificationService.qiyamEnabledKey) ?? true;
        _qiyamHour =
            (prefs.getInt(NotificationService.qiyamHourKey) ?? 23).clamp(0, 23);
        _qiyamMinute =
            (prefs.getInt(NotificationService.qiyamMinuteKey) ?? 0)
                .clamp(0, 59);
      });
    } catch (_) {}
  }

  Future<void> _persistCircleDayKey(String prefKey, String dayKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefKey, dayKey);
    } catch (_) {}
  }

  bool _isEveningScheduleWindow(int nowMin, int morningMin, int eveningMin) {
    if (morningMin < eveningMin) {
      return nowMin >= eveningMin || nowMin < morningMin;
    } else if (eveningMin < morningMin) {
      return nowMin >= eveningMin && nowMin < morningMin;
    }
    return nowMin >= (16 * 60 + 30);
  }

  void _checkMorningEveningSchedule() {
    if (!mounted || !_initialSettingsLoaded) return;
    final now = DateTime.now();
    final dayKey = '${now.year}-${now.month}-${now.day}';
    final nowMinutes = now.hour * 60 + now.minute;

    final mTime = _appSettings.morningAdhkarTime;
    final mMinutes = mTime.hour * 60 + mTime.minute;
    final eTime = _appSettings.eveningAdhkarTime;
    final eMinutes = eTime.hour * 60 + eTime.minute;

    final bool inEveningWindow =
        _isEveningScheduleWindow(nowMinutes, mMinutes, eMinutes);
    final bool atMorningMinute =
        nowMinutes >= mMinutes && nowMinutes <= (mMinutes + 1);
    final bool atEveningMinute =
        nowMinutes >= eMinutes && nowMinutes <= (eMinutes + 1);

    if (inEveningWindow) {
      if (_primaryAlert?.isMorningEveningCircle == true &&
          !_primaryAlert!.isEvening &&
          !_primaryAlert!.isFriday) {
        setState(() => _primaryAlert = null);
      }
      if (_generalNotifsEnabled &&
          _eveningNotifsEnabled &&
          atEveningMinute &&
          _lastTriggeredEveningDayKey != dayKey &&
          _dismissedEveningDayKey != dayKey) {
        _lastTriggeredEveningDayKey = dayKey;
        unawaited(_persistCircleDayKey(_eveningTriggeredDayPref, dayKey));
        showEveningAdhkarCircleAlert();
      }
    } else {
      if (_primaryAlert?.isMorningEveningCircle == true &&
          _primaryAlert!.isEvening &&
          !_primaryAlert!.isFriday) {
        setState(() => _primaryAlert = null);
      }
      if (_generalNotifsEnabled &&
          _morningNotifsEnabled &&
          atMorningMinute &&
          _lastTriggeredMorningDayKey != dayKey &&
          _dismissedMorningDayKey != dayKey) {
        _lastTriggeredMorningDayKey = dayKey;
        unawaited(_persistCircleDayKey(_morningTriggeredDayPref, dayKey));
        showMorningAdhkarCircleAlert();
      }
    }

    final int kahfMinutes = _fridayKahfHour * 60 + _fridayKahfMinute;
    if (_generalNotifsEnabled &&
        _fridayKahfEnabled &&
        now.weekday == DateTime.friday &&
        nowMinutes >= kahfMinutes &&
        nowMinutes <= (kahfMinutes + 1) &&
        _lastTriggeredFridayDayKey != dayKey) {
      _lastTriggeredFridayDayKey = dayKey;
      unawaited(_persistCircleDayKey(_fridayTriggeredDayPref, dayKey));
      showFridayAdhkarCircleAlert();
    }

    final int salawatMinutes = _fridaySalawatHour * 60 + _fridaySalawatMinute;
    if (_generalNotifsEnabled &&
        _fridaySalawatEnabled &&
        _isAppForeground &&
        now.weekday == DateTime.friday &&
        nowMinutes >= salawatMinutes &&
        nowMinutes <= (salawatMinutes + 1) &&
        _lastTriggeredFridaySalawatDayKey != dayKey) {
      _lastTriggeredFridaySalawatDayKey = dayKey;
      unawaited(_persistCircleDayKey(_fridaySalawatTriggeredDayPref, dayKey));
      unawaited(
        _showPrimaryAlert(
          title: 'ساعة الجمعة • الصلاة على النبي ﷺ',
          body: 'اللهم صلّ وسلّم وبارك على نبينا محمد ﷺ — اغتنم هذه الساعة المباركة قبل المغرب بالدعاء.',
          isWird: false,
          durationSeconds: 18,
          isSimulation: false,
        ),
      );
    }

    final int qiyamMinutes = _qiyamHour * 60 + _qiyamMinute;
    if (_generalNotifsEnabled &&
        _qiyamEnabled &&
        _isAppForeground &&
        nowMinutes >= qiyamMinutes &&
        nowMinutes <= (qiyamMinutes + 1) &&
        _lastTriggeredQiyamDayKey != dayKey) {
      _lastTriggeredQiyamDayKey = dayKey;
      unawaited(_persistCircleDayKey(_qiyamTriggeredDayPref, dayKey));
      unawaited(
        _showPrimaryAlert(
          title: 'قيام الليل',
          body: 'أفضل الصلاة بعد الفريضة صلاة الليل — ولو ركعتين خفيفتين والوتر.',
          isWird: false,
          durationSeconds: 18,
          isSimulation: false,
        ),
      );
    }
  }

  void _startMorningEveningWatch() {
    _periodWatchTimer?.cancel();
    if (!_isAppForeground) return;
    _checkMorningEveningSchedule();
    _periodWatchTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!_isAppForeground) return;
      _checkMorningEveningSchedule();
      unawaited(AzkariHubService.syncNativePendingStats());
    });
  }

  void _syncCircleProgressPolling() {
    _circleProgressTimer?.cancel();
    if (_primaryAlert?.isMorningEveningCircle != true) {
      if (_circleAudioProgress != 0.0 && mounted) {
        setState(() => _circleAudioProgress = 0.0);
      }
      return;
    }
    _circleProgressTimer =
        Timer.periodic(const Duration(milliseconds: 500), (_) async {
      if (!mounted || _primaryAlert?.isMorningEveningCircle != true) {
        _circleProgressTimer?.cancel();
        return;
      }
      final snap = await NotificationService.getAudioProgress();
      if (!mounted) return;
      if (snap != null) {
        final pos = snap['positionMs'] ?? 0;
        final dur = snap['durationMs'] ?? 0;
        final nextFrac = dur > 0 ? (pos / dur).clamp(0.0, 1.0) : 0.0;
        if ((nextFrac - _circleAudioProgress).abs() > 0.005) {
          setState(() => _circleAudioProgress = nextFrac);
        }
      } else if (_circleAudioProgress != 0.0) {
        setState(() => _circleAudioProgress = 0.0);
      }
    });
  }

  int _computeSyncedHighlightStepMs(int wordCount, int durationSeconds) {
    final safePref = _notifConfig.highlightSpeedMs.clamp(90, 650);
    if (wordCount <= 0) return safePref;
    final totalMs = durationSeconds.clamp(4, 300) * 1000;
    const leadMs = 150;
    final holdMs = math.min(1600, math.max(500, (totalMs * 0.22).round()));
    final budgetMs = math.max(600, totalMs - leadMs - holdMs);
    final rawTotalMs = wordCount * safePref;
    if (rawTotalMs > budgetMs) {
      return (budgetMs / wordCount).round().clamp(55, safePref);
    }
    if (rawTotalMs < (budgetMs * 0.45).round() && totalMs >= 6000) {
      final targetSpan = (budgetMs * 0.65).round();
      return math.min(520, math.max(safePref, (targetSpan / wordCount).round()));
    }
    return safePref;
  }

  void _startAlertProgressiveHighlight(
    String body, {
    int durationSeconds = 12,
  }) {
    _alertHighlightTimer?.cancel();
    _alertWordMatches = RegExp(r'\S+').allMatches(body).toList();
    _alertActiveWordIndex = -1;
    if (!_notifConfig.progressiveHighlightEnabled || _alertWordMatches.isEmpty) {
      return;
    }
    final ms =
        _computeSyncedHighlightStepMs(_alertWordMatches.length, durationSeconds);
    int step = 0;
    _alertHighlightTimer = Timer.periodic(Duration(milliseconds: ms), (timer) {
      if (!mounted ||
          _primaryAlert == null ||
          !_notifConfig.progressiveHighlightEnabled) {
        timer.cancel();
        return;
      }
      if (step < _alertWordMatches.length) {
        setState(() => _alertActiveWordIndex = step);
        step++;
      } else {
        timer.cancel();
        setState(() => _alertActiveWordIndex = -1);
      }
    });
  }

  void _armAlertAutoHide(int durationSeconds) {
    _alertAutoHideTimer?.cancel();
    final safeSeconds = durationSeconds.clamp(4, 180);
    _alertAutoHideTimer = Timer(Duration(seconds: safeSeconds), () {
      if (mounted) {
        _alertHighlightTimer?.cancel();
        setState(() {
          _primaryAlert = null;
          _alertWordMatches = const [];
          _alertActiveWordIndex = -1;
        });
      }
    });
  }

  void showMorningAdhkarCircleAlert({int durationSeconds = 45}) {
    if (!mounted) return;
    if (_appSettings.notifVibrationEnabled) {
      HapticFeedback.mediumImpact();
    }
    if (_appSettings.notifSoundEnabled) {
      SystemSound.play(SystemSoundType.click);
    }
    setState(() {
      _circleAudioProgress = 0.0;
      _primaryAlert = _PrimaryAlertBannerData(
        title: 'أذكار الصباح',
        body: '',
        isWird: false,
        durationSeconds: durationSeconds,
        isMorningEveningCircle: true,
        isEvening: false,
        isFriday: false,
        audioAsset: 'audio/morning_adhkar.mp3',
        circleLabel: 'أذكار الصباح',
      );
    });
    _syncCircleProgressPolling();
  }

  void showEveningAdhkarCircleAlert({int durationSeconds = 45}) {
    if (!mounted) return;
    if (_appSettings.notifVibrationEnabled) {
      HapticFeedback.mediumImpact();
    }
    if (_appSettings.notifSoundEnabled) {
      SystemSound.play(SystemSoundType.click);
    }
    setState(() {
      _circleAudioProgress = 0.0;
      _primaryAlert = _PrimaryAlertBannerData(
        title: 'أذكار المساء',
        body: '',
        isWird: false,
        durationSeconds: durationSeconds,
        isMorningEveningCircle: true,
        isEvening: true,
        isFriday: false,
        audioAsset: 'audio/evening_adhkar.mp3',
        circleLabel: 'أذكار المساء',
      );
    });
    _syncCircleProgressPolling();
  }

  void showFridayAdhkarCircleAlert({int durationSeconds = 60}) {
    if (!mounted) return;
    if (_appSettings.notifVibrationEnabled) {
      HapticFeedback.mediumImpact();
    }
    if (_appSettings.notifSoundEnabled) {
      SystemSound.play(SystemSoundType.click);
    }
    setState(() {
      _circleAudioProgress = 0.0;
      _primaryAlert = _PrimaryAlertBannerData(
        title: 'يوم الجمعة',
        body: '',
        isWird: false,
        durationSeconds: durationSeconds,
        isMorningEveningCircle: true,
        isEvening: false,
        isFriday: true,
        audioAsset: 'audio/kahf_dibrov.mp3',
        circleLabel: 'سورة الكهف والجمعة',
      );
    });
    _syncCircleProgressPolling();
  }

  Future<void> _suppressBlackBar() async {
    for (final method in const [
      'hideFloatingDhikr',
      'hideOverlay',
      'stopOverlayService',
    ]) {
      try {
        await _overlayChannel.invokeMethod(method);
      } catch (_) {}
    }
  }

  Future<List<PrayerSlot>> _loadPrayerSlots() async {
    final map = await AzkariHubService.loadPrayerTimes();
    final entries = <PrayerSlot>[];
    if (map is Map) {
      map.forEach((k, v) {
        if (v is TimeOfDay) {
          entries.add(PrayerSlot(k.toString(), v));
        }
      });
    }
    return entries;
  }

  int _readInt(Map<dynamic, dynamic>? map, String key, int fallback) {
    if (map == null) return fallback;
    final dynamic value = map[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    return fallback;
  }

  Future<void> _refreshStats() async {
    final int reqSeq = ++_statsRefreshSeq;
    final results = await Future.wait<dynamic>([
      AzkariHubService.getTotalStats(),
      AzkariHubService.getTasbihCount(),
    ]);
    if (!mounted || reqSeq != _statsRefreshSeq) return;
    final dynamic total = results[0];
    final dynamic tasbih = results[1];
    final Map<dynamic, dynamic>? totalMap = total is Map ? total : null;
    final int fromHistory = _readInt(totalMap, 'tasbihCount', 0);
    final int tasbihInt = tasbih is int ? tasbih : 0;
    final Map<String, int> safeStats = {
      'adhkarCompleted': _readInt(totalMap, 'adhkarCompleted', 0),
      'tasbihCount': fromHistory > tasbihInt ? fromHistory : tasbihInt,
      'wirdCompleted': _readInt(totalMap, 'wirdCompleted', 0),
      'storiesRead': _readInt(totalMap, 'storiesRead', 0),
      'activeDays': _readInt(totalMap, 'activeDays', 1),
    };
    setState(() {
      _stats = safeStats;
    });
  }

  void _reschedulePeriodicAlert() {
    _periodicReminderTimer?.cancel();
    if (!_notifConfig.notifEnabled || !_isAppForeground) return;

    final intervalMins = _notifConfig.intervalMinutes.clamp(5, 180);
    _periodicReminderTimer = Timer.periodic(
      Duration(minutes: intervalMins),
      (_) async {
        if (!mounted || !_isAppForeground) return;
        final prefs = await SharedPreferences.getInstance();
        final nowMs = DateTime.now().millisecondsSinceEpoch;
        final lastMs = prefs.getInt('azkari_last_periodic_ms_v1') ?? 0;
        if (lastMs > 0 && (nowMs - lastMs) < 45000) {
          return;
        }
        await prefs.setInt('azkari_last_periodic_ms_v1', nowMs);
        final dhikr = await _nextRotatingDhikr();
        if (!mounted || !_isAppForeground || _primaryAlert?.isWird == true) return;
        await _showPrimaryAlert(
          title: '',
          body: dhikr,
          isWird: false,
          durationSeconds: _notifConfig.wirdDisplaySeconds,
          isSimulation: false,
        );
      },
    );
  }

  Future<void> _showPrimaryAlert({
    required String title,
    required String body,
    required bool isWird,
    required int durationSeconds,
    bool isSimulation = true,
  }) async {
    if (!_isAppForeground && !isSimulation) return;
    await _suppressBlackBar();

    if (_appSettings.notifVibrationEnabled && _isAppForeground) {
      HapticFeedback.mediumImpact();
    } else if (_serenityHapticEnabled && !isWird && _isAppForeground) {
      HapticFeedback.selectionClick();
    }
    if (_appSettings.notifSoundEnabled && _isAppForeground) {
      SystemSound.play(SystemSoundType.click);
    }

    final bool cleanPeriodic = !isWird;
    final String resolvedBody = cleanPeriodic
        ? (body.trim().isNotEmpty ? body : await _nextRotatingDhikr())
        : body;

    int remainingWird = _notifConfig.wirdTargetCount.clamp(1, 10000);
    int targetWird = _notifConfig.wirdTargetCount.clamp(1, 10000);
    if (isWird) {
      final wirdState =
          await NotificationService.ensureWirdCountdownInitialized();
      remainingWird = wirdState.remainingCount;
      targetWird = wirdState.targetCount;
    }

    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final int accentColorValue = _resolveAccentColor(isDark).value;

    bool shownNative = false;
    try {
      shownNative = await _overlayChannel.invokeMethod<bool>(
            'showSmallNotification',
            {
              'title': cleanPeriodic ? '' : title,
              'body': resolvedBody,
              'isCompact': true,
              'style': 'compact',
              'shapeIndex': _notifConfig.shapeIndex,
              'placement': _notifConfig.placement,
              'sideAlignment': _notifConfig.sideAlignment,
              'colorName': _notifConfig.colorName,
              'iconShapeName': _notifConfig.iconShapeName,
              'fontFamily': _notifConfig.alertFontFamily,
              'primaryColor': accentColorValue,
              'borderColor': accentColorValue,
              'templateColor': _notifConfig.templateColorValue,
              'textColor': _notifConfig.textColorValue,
              'iconColor': _notifConfig.iconColorValue,
              'sizeScale': computeBalancedAlertScale(_notifConfig.notifSizeScale),
              'decoration': _notifConfig.notifDecoration,
              'borderLineStyle': _notifConfig.borderLineStyle,
              'progressiveHighlight':
                  _notifConfig.progressiveHighlightEnabled,
              'highlightColor': _notifConfig.highlightColorValue,
              'highlightSpeedMs': _notifConfig.highlightSpeedMs,
              'isWird': isWird,
              'cleanDhikrOnly': cleanPeriodic,
              'allowLater': isWird,
              'snoozeMinutes': _notifConfig.wirdSnoozeMinutes,
              'durationSeconds': durationSeconds,
              'soundEnabled': _appSettings.notifSoundEnabled,
              'vibrationEnabled': _appSettings.notifVibrationEnabled,
            },
          ) ??
          false;
    } catch (_) {}

    if (!mounted) return;
    if (shownNative) {
      return;
    }
    setState(() {
      _primaryAlert = _PrimaryAlertBannerData(
        title: isWird ? 'ورد اليوم' : '',
        body: resolvedBody,
        isWird: isWird,
        remainingWird: remainingWird,
        targetWird: targetWird,
        durationSeconds: durationSeconds,
      );
    });
    if (!isWird) {
      _startAlertProgressiveHighlight(
        resolvedBody,
        durationSeconds: durationSeconds,
      );
      _armAlertAutoHide(durationSeconds);
    } else {
      _startAlertProgressiveHighlight(
        resolvedBody,
        durationSeconds: durationSeconds,
      );
      _armAlertAutoHide(durationSeconds);
    }
  }

  Future<void> _requestOverlayAccess() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _overlayChannel.invokeMethod('requestOverlayPermission');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'افتح إعدادات الهاتف > التطبيقات > أذكاري > الظهور فوق التطبيقات',
          ),
        ),
      );
    }
  }

  Future<void> _requestExactAlarmAccess() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _overlayChannel.invokeMethod('requestExactAlarmPermission');
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('تعذر فتح إعدادات المنبه الدقيق لهذا التطبيق.')),
      );
    }
  }

  Future<void> _promptForCriticalPermissions() async {
    if (!mounted || defaultTargetPlatform != TargetPlatform.android) return;
    bool hasPermission = false;
    try {
      hasPermission =
          await _overlayChannel.invokeMethod<bool>('hasOverlayPermission') ??
              false;
    } catch (_) {
      return;
    }
    if (!mounted) return;
    if (!hasPermission) {
      setState(() {
        _cloudPrompt = (
          title: 'الظهور فوق التطبيقات',
          message:
              'فعّل الظهور فوق التطبيقات لتظهر الأذكار والمشغّل الدائري بسلاسة فوق الشاشة.',
          actionLabel: 'تفعيل الآن',
          icon: Icons.layers_rounded,
          onAction: () async {
            setState(() => _cloudPrompt = null);
            await _requestOverlayAccess();
          },
        );
      });
      return;
    }

    bool hasExactAlarm = true;
    try {
      hasExactAlarm =
          await _overlayChannel.invokeMethod<bool>('hasExactAlarmPermission') ??
              false;
    } catch (_) {
      return;
    }
    if (!hasExactAlarm && mounted) {
      setState(() {
        _cloudPrompt = (
          title: 'دقة مواقيت الأذكار والأذان',
          message:
              'السماح بالمنبهات الدقيقة يضمن وصول الأذان والأذكار في وقتها تماماً دون تأخير.',
          actionLabel: 'تفعيل الدقة',
          icon: Icons.alarm_on_rounded,
          onAction: () async {
            setState(() => _cloudPrompt = null);
            await _requestExactAlarmAccess();
          },
        );
      });
      return;
    }

    bool isIgnoringBattery = true;
    bool batteryPromptDismissed = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      batteryPromptDismissed =
          prefs.getBool('azkari_battery_cloud_dismissed_v1') ?? false;
      if (!batteryPromptDismissed) {
        isIgnoringBattery = await _overlayChannel
                .invokeMethod<bool>('isIgnoringBatteryOptimizations') ??
            true;
      }
    } catch (_) {
      isIgnoringBattery = true;
    }
    if (!batteryPromptDismissed && !isIgnoringBattery && mounted) {
      setState(() {
        _cloudPrompt = (
          title: 'استمرار الأذكار والأذان',
          message:
              'لضمان وصول الأذان والأذكار في وقتها دون أن يوقفها النظام، يمكنك السماح بالعمل بالخلفية اختيارياً.',
          actionLabel: 'سماح',
          icon: Icons.battery_saver_rounded,
          onAction: () async {
            try {
              final prefs = await SharedPreferences.getInstance();
              await prefs.setBool('azkari_battery_cloud_dismissed_v1', true);
            } catch (_) {}
            if (mounted) setState(() => _cloudPrompt = null);
            await NotificationService.requestIgnoreBatteryOptimizationsIfNeeded();
          },
        );
      });
      return;
    } else if (mounted && _cloudPrompt != null) {
      setState(() => _cloudPrompt = null);
    }
  }

  Future<void> _showStartupMessages() async {
    if (!mounted) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool('azkari_first_launch_welcome_shown') != true) {
        await prefs.setBool('azkari_first_launch_welcome_shown', true);
        if (!mounted) return;
        await showDialog<void>(
          context: context,
          barrierDismissible: true,
          builder: (dialogContext) => Directionality(
            textDirection: TextDirection.rtl,
            child: Dialog(
              backgroundColor: Colors.transparent,
              insetPadding:
                  const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
              child: Container(
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [
                      Color(0xFFFFFDF8),
                      Color(0xFFF3FBF8),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(28),
                  border: Border.all(
                    color: const Color(0xFFD9B25F),
                    width: 2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF0F766E).withOpacity(0.22),
                      blurRadius: 26,
                      offset: const Offset(0, 12),
                    ),
                  ],
                ),
                padding: const EdgeInsets.fromLTRB(22, 22, 22, 18),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 62,
                      height: 62,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0F766E), Color(0xFF14B8A6)],
                        ),
                        border: Border.all(
                          color: const Color(0xFFFDE68A),
                          width: 2.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFF14B8A6).withOpacity(0.32),
                            blurRadius: 14,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.nights_stay_rounded,
                        color: Color(0xFFFFFBEB),
                        size: 32,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'رسالة التطبيق',
                      textAlign: TextAlign.center,
                      style: AppTheme.resolveFontStyle(
                        _appSettings.fontFamily,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF0F766E),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFFFF),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: const Color(0xFF99F6E4),
                          width: 1.2,
                        ),
                      ),
                      child: Text(
                        'تم إنشاء التطبيق لسبب وحيد وهو الوضع الذي نحن فيه ولن ينتهي إلا بذكر الله والاستغفار والتعلق بالله، وما كان الله معذبهم وهم يستغفرون، ولن يستطيع كائن من كان أن يرفع ضرنا ويكشف كربنا إلا الله، والله ولي التوفيق.',
                        textAlign: TextAlign.center,
                        style: AppTheme.resolveFontStyle(
                          _appSettings.fontFamily,
                          fontSize: 15,
                          height: 1.65,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF132A22),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0F766E),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                          elevation: 2,
                        ),
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        icon: const Icon(Icons.check_circle_outline_rounded),
                        label: Text(
                          'متابعة بذكر الله',
                          style: AppTheme.resolveFontStyle(
                            _appSettings.fontFamily,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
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
    } catch (_) {}
    if (mounted) await _promptForCriticalPermissions();
  }

  Color _resolveAccentColor(bool isDark) {
    switch (_notifConfig.colorName) {
      case 'برتقالي عصري':
        return isDark ? const Color(0xFFD99460) : const Color(0xFFB56235);
      case 'بنفسجي سوسني':
        return isDark ? const Color(0xFFA991CE) : const Color(0xFF6B4E93);
      case 'رمادي ثلجي نيوني':
        return isDark ? const Color(0xFFB9C4D0) : const Color(0xFF4B5B6B);
      case 'بني متوهج':
        return isDark ? const Color(0xFFCFA168) : const Color(0xFF93622F);
      case 'نيون مبيض':
        return isDark ? const Color(0xFFD6DDE4) : const Color(0xFF334150);
      case 'دم الغزال':
        return isDark ? const Color(0xFFD08592) : const Color(0xFF964252);
      case 'زمردي':
        return isDark ? const Color(0xFF62A890) : const Color(0xFF2B6E57);
      case 'فيروزي':
        return isDark ? const Color(0xFF5FA8A6) : const Color(0xFF2E7370);
      case 'كحلي':
        return isDark ? const Color(0xFF7B9FC4) : const Color(0xFF3A5F85);
      case 'ذهبي':
      default:
        return isDark ? AppColors.darkGold : AppColors.warmGold;
    }
  }

  TextStyle _resolveAlertBodyStyle(double fontSize, Color color) {
    return AppTheme.resolveFontStyle(
      _notifConfig.alertFontFamily,
      fontSize: fontSize,
      height: 1.4,
      color: color,
      fontWeight: FontWeight.w700,
    );
  }

  Widget _buildMorningEveningCircleAlert(_PrimaryAlertBannerData alert) {
    final bool evening = alert.isEvening;
    final bool friday = alert.isFriday;
    final Color neonColor = friday
        ? const Color(0xFF10B981)
        : (evening ? const Color(0xFF38BDF8) : const Color(0xFF00F5D4));
    final String label = alert.circleLabel.isNotEmpty
        ? alert.circleLabel
        : (friday
            ? 'الجمعة والكهف'
            : (evening ? 'أذكار المساء' : 'أذكار الصباح'));
    final String trackId = friday
        ? 'friday_kahf_circle'
        : (evening ? 'evening_circle' : 'morning_circle');
    final String resolvedAsset = alert.audioAsset.isNotEmpty
        ? alert.audioAsset
        : (friday
            ? 'audio/kahf_dibrov.mp3'
            : (evening
                ? 'audio/evening_adhkar.mp3'
                : 'audio/morning_adhkar.mp3'));
    final bool thisPlaying =
        _audioSession?.id == trackId && _audioSession?.isPlaying == true;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 84,
          height: 84,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xEE0B1220),
            boxShadow: [
              BoxShadow(
                color: neonColor.withOpacity(0.50),
                blurRadius: 18,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: 78,
                height: 78,
                child: CircularProgressIndicator(
                  value: _circleAudioProgress.clamp(0.0, 1.0),
                  strokeWidth: 4.5,
                  backgroundColor: neonColor.withOpacity(0.22),
                  valueColor: AlwaysStoppedAnimation<Color>(neonColor),
                ),
              ),
              InkWell(
                onTap: () async {
                  if (_audioSession?.id == trackId) {
                    await NotificationService.pauseOrResumeAudioTrack();
                  } else {
                    await NotificationService.playAudioTrack(
                      id: trackId,
                      title: label,
                      assetPath: resolvedAsset,
                    );
                  }
                },
                customBorder: const CircleBorder(),
                child: Container(
                  width: 54,
                  height: 54,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: neonColor,
                    border: Border.all(color: Colors.white, width: 1.5),
                    boxShadow: [
                      BoxShadow(
                        color: neonColor.withOpacity(0.55),
                        blurRadius: 10,
                      ),
                    ],
                  ),
                  child: Icon(
                    thisPlaying
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    color: const Color(0xFF07111E),
                    size: 32,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: () {
            _alertAutoHideTimer?.cancel();
            _circleProgressTimer?.cancel();
            setState(() {
              _primaryAlert = null;
              _adhkarSectionIndex = friday ? 5 : (evening ? 2 : 1);
              _tabIndex = 1;
            });
          },
          borderRadius: BorderRadius.circular(18),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xEE0B1220),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: neonColor, width: 1.2),
            ),
            child: Text(
              label,
              style: AppTheme.resolveFontStyle(
                _appSettings.fontFamily,
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
                color: neonColor,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        InkWell(
          onTap: () {
            _alertAutoHideTimer?.cancel();
            _circleProgressTimer?.cancel();
            final now = DateTime.now();
            final dayKey = '${now.year}-${now.month}-${now.day}';
            setState(() {
              if (!friday && evening) {
                _dismissedEveningDayKey = dayKey;
              } else if (!friday) {
                _dismissedMorningDayKey = dayKey;
              }
              _primaryAlert = null;
            });
            if (!friday && evening) {
              unawaited(_persistCircleDayKey(_eveningDismissedDayPref, dayKey));
            } else if (!friday) {
              unawaited(_persistCircleDayKey(_morningDismissedDayPref, dayKey));
            }
          },
          customBorder: const CircleBorder(),
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: const Color(0xEE0B1220),
              shape: BoxShape.circle,
              border: Border.all(color: neonColor, width: 1.2),
            ),
            child: const Icon(
              Icons.close_rounded,
              size: 16,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPrimarySelectedAlertWidget(_PrimaryAlertBannerData alert) {
    if (alert.isMorningEveningCircle) {
      return _buildMorningEveningCircleAlert(alert);
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = _resolveAccentColor(isDark);
    final customSurf = Color(_notifConfig.templateColorValue);
    final customInk = Color(_notifConfig.textColorValue);
    final customIcon = Color(_notifConfig.iconColorValue);

    if (alert.isWird) {
      return WirdAlertCardWidget(
        wirdText: alert.body,
        remainingCount: alert.remainingWird,
        targetCount: alert.targetWird,
        fontFamily: _notifConfig.alertFontFamily,
        fontScale: _appSettings.appFontScale,
        accentColor: accent,
        surfaceColor: customSurf,
        textColor: customInk,
        iconColor: customIcon,
        snoozeMinutes: _notifConfig.wirdSnoozeMinutes,
        onLater: () async {
          _alertAutoHideTimer?.cancel();
          await NotificationService.snoozeWirdReminder(
            minutes: _notifConfig.wirdSnoozeMinutes,
          );
          if (!mounted) return;
          setState(() => _primaryAlert = null);
        },
        onDecrement: () async {
          _armAlertAutoHide(
            _primaryAlert?.durationSeconds ?? _notifConfig.wirdDisplaySeconds,
          );
          final updated =
              await NotificationService.ensureWirdCountdownInitialized();
          await _refreshStats();
          if (!mounted) return;
          setState(() {
            _primaryAlert = _primaryAlert?.copyWith(
              body: updated.text,
              remainingWird: updated.remainingCount,
              targetWird: updated.targetCount,
            );
          });
        },
        onClose: () {
          _alertAutoHideTimer?.cancel();
          setState(() => _primaryAlert = null);
        },
      );
    }

    final s = computeBalancedAlertScale(_notifConfig.notifSizeScale);
    final idx = _notifConfig.shapeIndex.clamp(0, 4);
    final dec = _notifConfig.notifDecoration;
    final borderStyle = _notifConfig.borderLineStyle.clamp(0, 2);
    final highlightColor = _notifConfig.highlightColorValue == 0
        ? const Color(0xFFE11D48)
        : Color(_notifConfig.highlightColorValue);

    IconData alertIconData;
    switch (_notifConfig.iconShapeName) {
      case 'نجمة':
        alertIconData = Icons.star_rounded;
        break;
      case 'مسبحة':
        alertIconData = Icons.fingerprint_rounded;
        break;
      case 'جرس':
        alertIconData = Icons.notifications_active_rounded;
        break;
      case 'مسجد':
        alertIconData = Icons.mosque_rounded;
        break;
      case 'قلب':
        alertIconData = Icons.favorite_rounded;
        break;
      case 'هلال':
      default:
        alertIconData = Icons.nights_stay_rounded;
        break;
    }

    final Color iconContrastInk = customIcon.computeLuminance() > 0.56
        ? const Color(0xFF0F172A)
        : Colors.white;
    final double bodyFontSize = (15.6 * s).clamp(12.5, 21.5);
    final double syncedBadgeSize = (bodyFontSize * 1.90).clamp(24.0, 42.0);
    final double syncedIconSize = (syncedBadgeSize * 0.56).clamp(13.0, 23.0);

    final BorderRadius radius = switch (idx) {
      0 => BorderRadius.circular(999),
      1 => BorderRadius.circular(18),
      2 => BorderRadius.circular(10),
      3 => BorderRadius.circular(999),
      _ => BorderRadius.circular(20),
    };

    final double hPad = (13.0 * s).clamp(9.0, 18.0);
    final double vPad = (7.0 * s).clamp(5.0, 12.0);
    final double screenW = MediaQuery.sizeOf(context).width;
    final double screenH = MediaQuery.sizeOf(context).height;
    final double maxCardWidth = ((idx == 0 ? 310.0 : 325.0) * s)
        .clamp(200.0, (screenW - 24.0).clamp(210.0, 385.0));

    Widget buildRichBody({
      required TextAlign align,
      required int maxLines,
      required double fontSize,
    }) {
      if (_notifConfig.progressiveHighlightEnabled &&
          _alertActiveWordIndex >= 0 &&
          _alertActiveWordIndex < _alertWordMatches.length &&
          _alertWordMatches.isNotEmpty) {
        final match = _alertWordMatches[_alertActiveWordIndex];
        final wStart = match.start.clamp(0, alert.body.length);
        final wEnd = match.end.clamp(wStart, alert.body.length);
        final beforePart = alert.body.substring(0, wStart);
        final activeWord = alert.body.substring(wStart, wEnd);
        final afterPart = alert.body.substring(wEnd);
        return RichText(
          textAlign: align,
          maxLines: maxLines,
          overflow: TextOverflow.ellipsis,
          text: TextSpan(
            style: _resolveAlertBodyStyle(fontSize, customInk),
            children: [
              if (beforePart.isNotEmpty) TextSpan(text: beforePart),
              if (activeWord.isNotEmpty)
                TextSpan(
                  text: activeWord,
                  style: _resolveAlertBodyStyle(fontSize, highlightColor),
                ),
              if (afterPart.isNotEmpty) TextSpan(text: afterPart),
            ],
          ),
        );
      }
      return Text(
        alert.body,
        textAlign: align,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: _resolveAlertBodyStyle(fontSize, customInk),
      );
    }

    final double borderWidth =
        borderStyle == 2 ? 2.6 : (borderStyle == 1 ? 2.0 : (dec ? 1.8 : 1.1));

    if (idx == 3) {
      final double circleSize = (142.0 * s).clamp(120.0, 184.0);
      final double circleFont = (bodyFontSize *
              (alert.body.length > 70
                  ? 0.80
                  : (alert.body.length > 42 ? 0.88 : 0.94)))
          .clamp(11.0, 16.5);
      return GestureDetector(
        onTap: () {
          _alertAutoHideTimer?.cancel();
          setState(() => _primaryAlert = null);
        },
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.72, end: 1.0),
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutBack,
          builder: (context, val, child) =>
              Transform.scale(scale: val, child: child),
          child: Material(
            elevation: 8,
            shape: const CircleBorder(),
            color: Colors.transparent,
            child: Container(
              width: circleSize,
              height: circleSize,
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: customSurf,
                shape: BoxShape.circle,
                border: Border.all(color: accent, width: borderWidth),
                boxShadow: [
                  BoxShadow(
                    color: accent.withOpacity(dec ? 0.30 : 0.16),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Container(
                decoration: borderStyle == 1
                    ? BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: accent.withOpacity(0.38),
                          width: 1.0,
                        ),
                      )
                    : null,
                padding: const EdgeInsets.all(6),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: (13.0 * s).clamp(10.0, 18.0),
                      backgroundColor: customIcon,
                      child: Icon(
                        alertIconData,
                        color: iconContrastInk,
                        size: syncedIconSize,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Flexible(
                      child: buildRichBody(
                        align: TextAlign.center,
                        maxLines: 4,
                        fontSize: circleFont,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    final double cordHeight = switch (_notifConfig.placement) {
      'وسط الشاشة' => (screenH * 0.20).clamp(60.0, 180.0),
      'أسفل الشاشة' => (screenH * 0.42).clamp(120.0, 340.0),
      _ => 24.0,
    };

    Widget cardBody = Material(
      elevation: 8,
      color: Colors.transparent,
      borderRadius: radius,
      child: Container(
        constraints: BoxConstraints(maxWidth: maxCardWidth),
        padding: EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
        decoration: BoxDecoration(
          color: customSurf,
          borderRadius: radius,
          border: Border.all(color: accent, width: borderWidth),
          boxShadow: [
            BoxShadow(
              color: accent.withOpacity(
                  borderStyle == 2 ? 0.36 : (dec ? 0.24 : 0.12)),
              blurRadius: borderStyle == 2 ? 14 : (dec ? 11 : 6),
              spreadRadius: 0,
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: syncedBadgeSize,
              height: syncedBadgeSize,
              decoration: BoxDecoration(
                color: customIcon,
                shape: idx == 2 ? BoxShape.rectangle : BoxShape.circle,
                borderRadius: idx == 2 ? BorderRadius.circular(7) : null,
              ),
              child: Icon(
                alertIconData,
                color: iconContrastInk,
                size: syncedIconSize,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: buildRichBody(
                align: TextAlign.right,
                maxLines: 3,
                fontSize: bodyFontSize,
              ),
            ),
          ],
        ),
      ),
    );

    if (idx == 4) {
      cardBody = TweenAnimationBuilder<double>(
        tween: Tween(begin: 0.0, end: 1.0),
        duration: const Duration(milliseconds: 1500),
        builder: (context, t, child) {
          final angle = math.sin(t * math.pi * 4) * (1.0 - t) * 0.07;
          return Transform.rotate(
            angle: angle,
            alignment: Alignment.topCenter,
            child: child,
          );
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 4,
              decoration: BoxDecoration(
                color: accent,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            Container(
              width: 2.5,
              height: cordHeight,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [accent, customIcon],
                ),
              ),
            ),
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: customIcon,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.2),
              ),
            ),
            cardBody,
          ],
        ),
      );
    }

    return GestureDetector(
      onTap: () {
        _alertAutoHideTimer?.cancel();
        setState(() => _primaryAlert = null);
      },
      child: _wrapWithSerenityEffect(cardBody, alert),
    );
  }

  Widget _wrapWithSerenityEffect(
    Widget child,
    _PrimaryAlertBannerData alert,
  ) {
    if (!_serenityMotionEnabled || alert.isMorningEveningCircle || alert.isWird) {
      return child;
    }
    final SerenityDhikrMeta meta =
        NotificationService.classifySerenityDhikr('${alert.title} ${alert.body}');
    final Color tint = Color(meta.colorValue);
    final String effectKey = '${alert.title}|${alert.body}|${meta.key}';
    return Stack(
      clipBehavior: Clip.none,
      alignment: Alignment.center,
      children: [
        TweenAnimationBuilder<double>(
          key: ValueKey('hs_halo_$effectKey'),
          tween: Tween<double>(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 900),
          builder: (context, t, _) {
            final double fade =
                t < 0.38 ? (t / 0.38) : (1.0 - (t - 0.38) / 0.62);
            return Positioned.fill(
              child: IgnorePointer(
                child: Transform.scale(
                  scale: 0.98 + (t * 0.05),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: tint.withOpacity((0.26 * fade).clamp(0.0, 0.28)),
                          blurRadius: 18,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
        TweenAnimationBuilder<double>(
          key: ValueKey('hs_in_$effectKey'),
          tween: Tween<double>(begin: 0.0, end: 1.0),
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          builder: (context, t, inner) => Opacity(
            opacity: t.clamp(0.0, 1.0),
            child: Transform.translate(
              offset: Offset(0, (1.0 - t) * 12.0),
              child: inner,
            ),
          ),
          child: child,
        ),
        Positioned(
          top: -6,
          child: IgnorePointer(
            child: TweenAnimationBuilder<double>(
              key: ValueKey('hs_sym_$effectKey'),
              tween: Tween<double>(begin: 0.0, end: 1.0),
              duration: const Duration(milliseconds: 1450),
              curve: Curves.easeOut,
              builder: (context, t, symChild) {
                final double op =
                    t < 0.25 ? (t / 0.25) : (1.0 - (t - 0.25) / 0.75);
                return Transform.translate(
                  offset: Offset(0, -30.0 * t),
                  child: Opacity(
                    opacity: op.clamp(0.0, 1.0),
                    child: symChild,
                  ),
                );
              },
              child: Text(
                meta.symbol,
                style: TextStyle(fontSize: 22, color: tint),
              ),
            ),
          ),
        ),
      ],
    );
  }

  ThemeData _buildAppTheme(BuildContext context) {
    final platformDark =
        MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final useDark = _appSettings.themeMode == 'dark' ||
        (_appSettings.themeMode == 'system' && platformDark);

    final scale = _appSettings.appFontScale.clamp(0.85, 1.45);
    final base = useDark
        ? AppTheme.darkTheme(scale, fontFamily: _appSettings.fontFamily)
        : AppTheme.lightTheme(scale, fontFamily: _appSettings.fontFamily);

    return base.copyWith(
      colorScheme: base.colorScheme.copyWith(
        primary: _resolveAccentColor(useDark),
      ),
    );
  }

  void _openSettingsPage() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (routeCtx) {
          AppSettingsState localState = _appSettings;
          bool localShowFasting = _showFastingTab;
          return StatefulBuilder(
            builder: (ctx, setRouteState) {
              final routeTheme = _buildAppTheme(ctx);
              final routeDark = routeTheme.brightness == Brightness.dark;
              final routePrimary = routeTheme.colorScheme.primary;
              return MediaQuery(
                data: MediaQuery.of(ctx).copyWith(
                  textScaler: TextScaler.linear(
                    localState.appFontScale.clamp(0.85, 1.45),
                  ),
                ),
                child: Theme(
                  data: routeTheme,
                  child: Directionality(
                    textDirection: TextDirection.rtl,
                    child: Scaffold(
                      backgroundColor: routeTheme.scaffoldBackgroundColor,
                      appBar: AppBar(
                        elevation: 0,
                        backgroundColor:
                            routeDark ? const Color(0xFF151E2B) : routePrimary,
                        foregroundColor: Colors.white,
                        title: Text(
                          'الإعدادات',
                          style: AppTheme.resolveFontStyle(
                            localState.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 18 * localState.appFontScale,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      body: SettingsTab(
                        state: localState,
                        showFastingTab: localShowFasting,
                        onToggleFastingTab: (visible) async {
                          await FastingService.setFastingTabVisible(visible);
                          setRouteState(() {
                            localShowFasting = visible;
                          });
                        },
                        onStateChanged: (nextState) async {
                          final bool morningChanged =
                              _appSettings.morningAdhkarTime !=
                                  nextState.morningAdhkarTime;
                          final bool eveningChanged =
                              _appSettings.eveningAdhkarTime !=
                                  nextState.eveningAdhkarTime;
                          if (mounted) {
                            setState(() {
                              _appSettings = nextState;
                              if (morningChanged) {
                                _lastTriggeredMorningDayKey = null;
                                _dismissedMorningDayKey = null;
                              }
                              if (eveningChanged) {
                                _lastTriggeredEveningDayKey = null;
                                _dismissedEveningDayKey = null;
                              }
                            });
                          }
                          setRouteState(() {
                            localState = nextState;
                          });
                          if (morningChanged || eveningChanged) {
                            try {
                              final prefs =
                                  await SharedPreferences.getInstance();
                              if (morningChanged) {
                                await prefs.remove(_morningTriggeredDayPref);
                                await prefs.remove(_morningDismissedDayPref);
                              }
                              if (eveningChanged) {
                                await prefs.remove(_eveningTriggeredDayPref);
                                await prefs.remove(_eveningDismissedDayPref);
                              }
                            } catch (_) {}
                          }
                          if (_initialSettingsLoaded) {
                            _startMorningEveningWatch();
                          }
                          if (!nextState.adhanNotificationEnabled) {
                            await AdhanNotificationController
                                .dismissActiveAlert(
                              stopAudio: true,
                            );
                          } else {
                            await AdhanNotificationController
                                .syncAndCheckPrayers(
                              loadPrayerTimesFn: _loadPrayerSlots,
                            );
                          }
                        },
                        onOpenDetailedSettings: () {
                          Navigator.push(
                            ctx,
                            MaterialPageRoute(
                              builder: (_) => const SettingsScreen(),
                            ),
                          ).then((_) async {
                            await _loadInitialAppSettings();
                            await _refreshStats();
                            if (mounted) {
                              setRouteState(() {
                                localState = _appSettings;
                                localShowFasting = _showFastingTab;
                              });
                            }
                          });
                        },
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = _buildAppTheme(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final cardColor = theme.cardColor;
    final bgColor = theme.scaffoldBackgroundColor;

    final tabKeys = <String>[
      'today',
      'adhkar',
      'tasbih',
      'qibla',
      'quran',
      if (_showFastingTab) 'fasting',
      'notif',
    ];
    final int safeTabIndex = _tabIndex.clamp(0, tabKeys.length - 1);
    final String activeTabKey = tabKeys[safeTabIndex];
    _mountedTabKeys.add(activeTabKey);

    bool isMounted(String key) => _mountedTabKeys.contains(key);

    final tabs = <Widget>[
      isMounted('today')
          ? TodayTab(
              stats: _stats,
              fontFamily: _appSettings.fontFamily,
              appFontScale: _appSettings.appFontScale,
              largeTextScale: _appSettings.largeTextScale,
              smallTextScale: _appSettings.smallTextScale,
              showOrnamentation: _appSettings.showOrnamentation,
              isTabActive: _tabIndex == 0,
              morningAdhkarTime: _appSettings.morningAdhkarTime,
              eveningAdhkarTime: _appSettings.eveningAdhkarTime,
              onOpenAdhkarSection: (idx) {
                setState(() {
                  _adhkarSectionIndex = idx;
                  _tabIndex = 1;
                });
              },
              onOpenTasbih: () => setState(() => _tabIndex = 2),
              onOpenQibla: () => setState(() => _tabIndex = 3),
              onOpenQuran: () => setState(() => _tabIndex = 4),
              onOpenWird: () {
                setState(() {
                  _adhkarSectionIndex = 11;
                  _tabIndex = 1;
                });
              },
              onOpenNotif: () => setState(() => _tabIndex = _notifTabIndex),
              onOpenSettings: _openSettingsPage,
              onStoryRead: () async {
                await AzkariHubService.recordDailyActivity(storiesDelta: 1);
                await _refreshStats();
              },
            )
          : const SizedBox.shrink(),
      isMounted('adhkar')
          ? AdhkarTab(
              initialCategoryIndex: _adhkarSectionIndex,
              fontFamily: _appSettings.fontFamily,
              appFontScale: _appSettings.appFontScale,
              onDhikrDone: () async {
                await AzkariHubService.recordDailyActivity(adhkarDelta: 1);
                await _refreshStats();
              },
            )
          : const SizedBox.shrink(),
      isMounted('tasbih')
          ? TasbihTab(
              fontFamily: _appSettings.fontFamily,
              appFontScale: _appSettings.appFontScale,
              onTasbihUpdated: (_) => _refreshStats(),
            )
          : const SizedBox.shrink(),
      isMounted('qibla')
          ? QiblaTab(
              fontFamily: _appSettings.fontFamily,
              appFontScale: _appSettings.appFontScale,
              isActive: _tabIndex == 3,
            )
          : const SizedBox.shrink(),
      isMounted('quran')
          ? QuranScreen(
              fontFamily: _appSettings.fontFamily,
              appFontScale: _appSettings.appFontScale,
              isEmbeddedTab: true,
              jumpToPage: _quranJumpPage,
              jumpSeq: _quranJumpSeq,
            )
          : const SizedBox.shrink(),
      if (_showFastingTab)
        isMounted('fasting')
            ? FastingTab(
                fontFamily: _appSettings.fontFamily,
                appFontScale: _appSettings.appFontScale,
                onOpenAdhkarSection: (idx) {
                  setState(() {
                    _adhkarSectionIndex = idx;
                    _tabIndex = 1;
                  });
                },
                onStatsChanged: _refreshStats,
                onArchiveFastingTab: () {
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'تمت أرشفة قسم الصيام — يمكنك إظهاره مجدداً من الإعدادات',
                      ),
                    ),
                  );
                },
              )
            : const SizedBox.shrink(),
      isMounted('notif')
          ? NotificationTab(
              fontFamily: _appSettings.fontFamily,
              appFontScale: _appSettings.appFontScale,
              config: _notifConfig,
              onConfigChanged: (nextCfg) {
                setState(() {
                  _notifConfig = nextCfg;
                });
                _configSyncDebounceTimer?.cancel();
                _configSyncDebounceTimer = Timer(
                  const Duration(milliseconds: 450),
                  () {
                    if (!mounted) return;
                    _reschedulePeriodicAlert();
                    AdhanNotificationController.syncAndCheckPrayers(
                      loadPrayerTimesFn: _loadPrayerSlots,
                    );
                  },
                );
              },
              onTriggerPrimarySimulation: ({
                required String title,
                required String body,
                required bool isWird,
                required int durationSeconds,
              }) {
                _showPrimaryAlert(
                  title: title,
                  body: body,
                  isWird: isWird,
                  durationSeconds: durationSeconds,
                );
              },
              onRequestOverlayPermission: _requestOverlayAccess,
            )
          : const SizedBox.shrink(),
    ];

    final bool isHangingBanner = _primaryAlert != null &&
        !_primaryAlert!.isMorningEveningCircle &&
        _notifConfig.shapeIndex == 4;

    double alignY = 0.0;
    if (isHangingBanner) {
      alignY = -1.0;
    } else if (_notifConfig.placement == 'أعلى الشاشة') {
      alignY = -0.82;
    } else if (_notifConfig.placement == 'أسفل الشاشة') {
      alignY = 0.82;
    }
    double alignX = 0.0;
    if (_notifConfig.sideAlignment == 'يمين') {
      alignX = 0.85;
    } else if (_notifConfig.sideAlignment == 'يسار') {
      alignX = -0.85;
    }
    final Alignment alertAlignment =
        (_primaryAlert?.isMorningEveningCircle == true)
            ? (_notifConfig.sideAlignment == 'يسار'
                ? Alignment.centerLeft
                : Alignment.centerRight)
            : Alignment(alignX, alignY);

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(_appSettings.appFontScale.clamp(0.85, 1.45)),
      ),
      child: Theme(
        data: theme,
        child: DefaultTextStyle.merge(
          style: AppTheme.resolveFontStyle(
            _appSettings.fontFamily,
            fontSize: 14 * _appSettings.appFontScale,
          ),
          child: PopScope(
            canPop: safeTabIndex == 0,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && safeTabIndex != 0 && mounted) {
                setState(() => _tabIndex = 0);
              }
            },
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                backgroundColor: bgColor,
                appBar: AppBar(
                  elevation: 0,
                  backgroundColor: isDark ? const Color(0xFF151E2B) : primary,
                  foregroundColor: Colors.white,
                  title: Text(
                    'أذكاري',
                    style: AppTheme.resolveFontStyle(
                      _appSettings.fontFamily,
                      fontWeight: FontWeight.bold,
                      fontSize: 19 *
                          _appSettings.appFontScale *
                          _appSettings.largeTextScale,
                      color: Colors.white,
                    ),
                  ),
                actions: [
                  IconButton(
                    tooltip: 'المصحف الشريف',
                    icon: const Icon(Icons.auto_stories_rounded),
                    onPressed: () => setState(() => _tabIndex = 4),
                  ),
                  IconButton(
                    tooltip: 'القبلة',
                    icon: const Icon(Icons.explore_outlined),
                    onPressed: () => setState(() => _tabIndex = 3),
                  ),
                  IconButton(
                    tooltip: 'الإعدادات',
                    icon: const Icon(Icons.settings_outlined),
                    onPressed: _openSettingsPage,
                  ),
                ],
              ),
              body: Stack(
                children: [
                  IndexedStack(
                    index: safeTabIndex,
                    children: tabs,
                  ),
                  if (_activeAdhanPayload != null &&
                      _appSettings.adhanNotificationEnabled)
                    Positioned(
                      top: 12,
                      left: 12,
                      right: 12,
                      child: AdhanBannerCard(
                        alert: _activeAdhanPayload!,
                        onDismissOnly: () =>
                            AdhanNotificationController.dismissActiveAlert(
                          stopAudio: true,
                        ),
                        onDisablePrayer: () => AdhanNotificationController
                            .disableThisPrayerFromAlert(
                          _activeAdhanPayload!.prayerName,
                        ),
                        onOpenTasbihOrDhikr: () async {
                          await AdhanNotificationController.dismissActiveAlert(
                            stopAudio: true,
                          );
                          if (mounted) {
                            setState(() {
                              _adhkarSectionIndex = 6;
                              _tabIndex = 1;
                            });
                          }
                        },
                      ),
                    ),
                  if (_cloudPrompt != null)
                    Positioned(
                      top: 10,
                      left: 14,
                      right: 14,
                      child: Material(
                        color: Colors.transparent,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topRight,
                              end: Alignment.bottomLeft,
                              colors: [
                                Color(0xFFFFFFFF),
                                Color(0xFFECFDF5),
                              ],
                            ),
                            borderRadius: BorderRadius.circular(30),
                            border: Border.all(
                              color: const Color(0xFF5EEAD4),
                              width: 1.5,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF0F766E).withOpacity(0.18),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: const Color(0xFFCCFBF1),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: const Color(0xFF2DD4BF),
                                  ),
                                ),
                                child: Icon(
                                  _cloudPrompt!.icon,
                                  color: const Color(0xFF0F766E),
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _cloudPrompt!.title,
                                      style: AppTheme.resolveFontStyle(
                                        _appSettings.fontFamily,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.bold,
                                        color: const Color(0xFF0F766E),
                                      ),
                                    ),
                                    Text(
                                      _cloudPrompt!.message,
                                      style: AppTheme.resolveFontStyle(
                                        _appSettings.fontFamily,
                                        fontSize: 12,
                                        height: 1.35,
                                        color: const Color(0xFF1F3B36),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: const Color(0xFF0F766E),
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(18),
                                  ),
                                  elevation: 0,
                                ),
                                onPressed: () =>
                                    unawaited(_cloudPrompt!.onAction()),
                                child: Text(
                                  _cloudPrompt!.actionLabel,
                                  style: AppTheme.resolveFontStyle(
                                    _appSettings.fontFamily,
                                    fontSize: 12 * _appSettings.appFontScale,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                  minWidth: 28,
                                  minHeight: 28,
                                ),
                                icon: const Icon(
                                  Icons.close_rounded,
                                  size: 18,
                                  color: Color(0xFF4B6B65),
                                ),
                                onPressed: () {
                                  if (_cloudPrompt?.icon ==
                                      Icons.battery_saver_rounded) {
                                    unawaited(
                                      SharedPreferences.getInstance().then(
                                        (p) => p.setBool(
                                          'azkari_battery_cloud_dismissed_v1',
                                          true,
                                        ),
                                      ),
                                    );
                                  }
                                  setState(() => _cloudPrompt = null);
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (_primaryAlert != null)
                    Align(
                      alignment: alertAlignment,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          12,
                          isHangingBanner ? 0 : 12,
                          12,
                          12,
                        ),
                        child: _buildPrimarySelectedAlertWidget(_primaryAlert!),
                      ),
                    ),
                ],
              ),
              bottomNavigationBar: BottomNavigationBar(
                currentIndex: safeTabIndex,
                type: BottomNavigationBarType.fixed,
                backgroundColor: isDark ? const Color(0xFF151E2B) : cardColor,
                selectedItemColor: primary,
                unselectedItemColor:
                    isDark ? AppColors.darkSubtext : AppColors.lightSubtext,
                selectedLabelStyle: AppTheme.resolveFontStyle(
                  _appSettings.fontFamily,
                  fontWeight: FontWeight.bold,
                  fontSize: (_showFastingTab ? 9.8 : 11.0) *
                      _appSettings.appFontScale *
                      _appSettings.smallTextScale,
                ),
                unselectedLabelStyle: AppTheme.resolveFontStyle(
                  _appSettings.fontFamily,
                  fontSize: (_showFastingTab ? 9.3 : 10.5) *
                      _appSettings.appFontScale *
                      _appSettings.smallTextScale,
                ),
                onTap: (i) {
                  setState(() => _tabIndex = i);
                  if (i == 0) {
                    unawaited(_refreshStats());
                  }
                },
                items: [
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.home_outlined),
                    activeIcon: Icon(Icons.home_rounded),
                    label: 'اليوم',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.menu_book_outlined),
                    activeIcon: Icon(Icons.menu_book_rounded),
                    label: 'الأذكار',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.fingerprint),
                    activeIcon: Icon(Icons.fingerprint),
                    label: 'المسبحة',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.explore_outlined),
                    activeIcon: Icon(Icons.explore_rounded),
                    label: 'القبلة',
                  ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.auto_stories_outlined),
                    activeIcon: Icon(Icons.auto_stories_rounded),
                    label: 'المصحف',
                  ),
                  if (_showFastingTab)
                    const BottomNavigationBarItem(
                      icon: Icon(Icons.nights_stay_outlined),
                      activeIcon: Icon(Icons.nights_stay_rounded),
                      label: 'الصيام',
                    ),
                  const BottomNavigationBarItem(
                    icon: Icon(Icons.notifications_none_rounded),
                    activeIcon: Icon(Icons.notifications_rounded),
                    label: 'الإشعار',
                  ),
                ],
              ),
            ),
            ),
          ),
        ),
      ),
    );
  }
}

extension on _PrimaryAlertBannerData {
  _PrimaryAlertBannerData copyWith({
    String? title,
    String? body,
    bool? isWird,
    int? remainingWird,
    int? targetWird,
    int? durationSeconds,
    bool? isMorningEveningCircle,
    bool? isEvening,
    bool? isFriday,
    String? audioAsset,
    String? circleLabel,
  }) {
    return _PrimaryAlertBannerData(
      title: title ?? this.title,
      body: body ?? this.body,
      isWird: isWird ?? this.isWird,
      remainingWird: remainingWird ?? this.remainingWird,
      targetWird: targetWird ?? this.targetWird,
      durationSeconds: durationSeconds ?? this.durationSeconds,
      isMorningEveningCircle:
          isMorningEveningCircle ?? this.isMorningEveningCircle,
      isEvening: isEvening ?? this.isEvening,
      isFriday: isFriday ?? this.isFriday,
      audioAsset: audioAsset ?? this.audioAsset,
      circleLabel: circleLabel ?? this.circleLabel,
    );
  }
}
