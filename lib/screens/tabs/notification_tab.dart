import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/adhkar/wird_items.dart';
import '../../services/adhan_service.dart';
import '../../services/azkari_hub_service.dart';
import '../../services/notification_service.dart';
import '../../services/unified_adhan_engine.dart';
import '../../theme/app_theme.dart';

class NotificationConfigState {
  final bool notifEnabled;
  final int intervalMinutes; // من 5 دقائق ومضاعفاتها
  final int shapeIndex; // 0..4 (دائري، أسطواني، مربع مزخرف، دائرة تفاعلية، نازل بخيط)
  final String placement; // أعلى الشاشة | وسط الشاشة | أسفل الشاشة
  final String sideAlignment; // يمين | وسط | يسار
  final String colorName;
  final String iconShapeName; // هلال | نجمة | مسبحة | جرس | مسجد
  final String alertFontFamily; // Amiri | Cairo | Tajawal | Almarai | Readex Pro | Noto Naskh Arabic
  final double notifSizeScale; // 0.55 .. 1.0
  final bool notifDecoration; // زخرفة الإشعار
  final int borderLineStyle; // 0 مفرد | 1 خط مزدوج | 2 خط بارز
  final bool progressiveHighlightEnabled; // التلوين التدريجي الجمالي للنص
  final int highlightColorValue; // 0 تلقائي أو لون محدد
  final int highlightSpeedMs; // 100 .. 450 مللي ثانية لكل كلمة
  final int templateColorValue;
  final int textColorValue;
  final int iconColorValue;

  // إشعار الورد (يتنقص بكل نقرة مع خيار "لاحقاً")
  final bool wirdAlertEnabled;
  final TimeOfDay wirdStartTime;
  final TimeOfDay wirdEndTime;
  final int wirdDisplaySeconds;
  final int wirdTargetCount;
  final int wirdRemainingCount;
  final int wirdSnoozeMinutes;
  final String selectedWirdText;
  final List<String> customWirds;
  final List<String> wirdOrder;

  const NotificationConfigState({
    this.notifEnabled = true,
    this.intervalMinutes = 10,
    this.shapeIndex = 0,
    this.placement = 'أعلى الشاشة',
    this.sideAlignment = 'وسط',
    this.colorName = 'زمردي',
    this.iconShapeName = 'هلال',
    this.alertFontFamily = 'Cairo',
    this.notifSizeScale = 0.80,
    this.notifDecoration = true,
    this.borderLineStyle = 1,
    this.progressiveHighlightEnabled = true,
    this.highlightColorValue = 0xFFE11D48,
    this.highlightSpeedMs = 220,
    this.templateColorValue = 0xFFFFFFFF,
    this.textColorValue = 0xFF0A192F,
    this.iconColorValue = 0xFF14B8A6,
    this.wirdAlertEnabled = true,
    this.wirdStartTime = const TimeOfDay(hour: 20, minute: 0),
    this.wirdEndTime = const TimeOfDay(hour: 23, minute: 0),
    this.wirdDisplaySeconds = 12,
    this.wirdTargetCount = 100,
    this.wirdRemainingCount = 100,
    this.wirdSnoozeMinutes = 60,
    this.selectedWirdText =
        'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ، سُبْحَانَ اللَّهِ الْعَظِيمِ',
    this.customWirds = const [],
    this.wirdOrder = const [],
  });

  NotificationConfigState copyWith({
    bool? notifEnabled,
    int? intervalMinutes,
    int? shapeIndex,
    String? placement,
    String? sideAlignment,
    String? colorName,
    String? iconShapeName,
    String? alertFontFamily,
    double? notifSizeScale,
    bool? notifDecoration,
    int? borderLineStyle,
    bool? progressiveHighlightEnabled,
    int? highlightColorValue,
    int? highlightSpeedMs,
    int? templateColorValue,
    int? textColorValue,
    int? iconColorValue,
    bool? wirdAlertEnabled,
    TimeOfDay? wirdStartTime,
    TimeOfDay? wirdEndTime,
    int? wirdDisplaySeconds,
    int? wirdTargetCount,
    int? wirdRemainingCount,
    int? wirdSnoozeMinutes,
    String? selectedWirdText,
    List<String>? customWirds,
    List<String>? wirdOrder,
  }) {
    final nextTarget =
        (wirdTargetCount ?? this.wirdTargetCount).clamp(1, 10000);
    final nextRem =
        (wirdRemainingCount ?? this.wirdRemainingCount).clamp(0, nextTarget);

    return NotificationConfigState(
      notifEnabled: notifEnabled ?? this.notifEnabled,
      intervalMinutes: intervalMinutes ?? this.intervalMinutes,
      shapeIndex: shapeIndex ?? this.shapeIndex,
      placement: placement ?? this.placement,
      sideAlignment: sideAlignment ?? this.sideAlignment,
      colorName: colorName ?? this.colorName,
      iconShapeName: iconShapeName ?? this.iconShapeName,
      alertFontFamily: alertFontFamily ?? this.alertFontFamily,
      notifSizeScale: (notifSizeScale ?? this.notifSizeScale).clamp(0.55, 1.0),
      notifDecoration: notifDecoration ?? this.notifDecoration,
      borderLineStyle: (borderLineStyle ?? this.borderLineStyle).clamp(0, 2),
      progressiveHighlightEnabled:
          progressiveHighlightEnabled ?? this.progressiveHighlightEnabled,
      highlightColorValue: highlightColorValue ?? this.highlightColorValue,
      highlightSpeedMs:
          (highlightSpeedMs ?? this.highlightSpeedMs).clamp(100, 450),
      templateColorValue: templateColorValue ?? this.templateColorValue,
      textColorValue: textColorValue ?? this.textColorValue,
      iconColorValue: iconColorValue ?? this.iconColorValue,
      wirdAlertEnabled: wirdAlertEnabled ?? this.wirdAlertEnabled,
      wirdStartTime: wirdStartTime ?? this.wirdStartTime,
      wirdEndTime: wirdEndTime ?? this.wirdEndTime,
      wirdDisplaySeconds: wirdDisplaySeconds ?? this.wirdDisplaySeconds,
      wirdTargetCount: nextTarget,
      wirdRemainingCount: nextRem,
      wirdSnoozeMinutes: wirdSnoozeMinutes ?? this.wirdSnoozeMinutes,
      selectedWirdText: selectedWirdText ?? this.selectedWirdText,
      customWirds: customWirds ?? this.customWirds,
      wirdOrder: wirdOrder ?? this.wirdOrder,
    );
  }
}

class NotificationTab extends StatefulWidget {
  final String fontFamily;
  final double appFontScale;
  final NotificationConfigState config;
  final ValueChanged<NotificationConfigState> onConfigChanged;
  final void Function({
    required String title,
    required String body,
    required bool isWird,
    required int durationSeconds,
  }) onTriggerPrimarySimulation;
  final VoidCallback onRequestOverlayPermission;

  const NotificationTab({
    super.key,
    required this.fontFamily,
    required this.appFontScale,
    required this.config,
    required this.onConfigChanged,
    required this.onTriggerPrimarySimulation,
    required this.onRequestOverlayPermission,
  });

  @override
  State<NotificationTab> createState() => _NotificationTabState();
}

class _NotificationTabState extends State<NotificationTab> {
  static const String _storageKey = 'azkari_notif_tab_state_v1';

  static const List<int> _minuteMultiples = [
    5,
    10,
    15,
    20,
    25,
    30,
    35,
    40,
    45,
    50,
    55,
    60,
    90,
    120,
    180,
  ];

  static const List<int> _wirdCountOptions = [
    1,
    3,
    7,
    10,
    33,
    50,
    70,
    100,
    200,
    500,
    1000,
  ];

  static const List<String> _fiveShapes = [
    '1. كبسولة عائمة أنيقة',
    '2. بطاقة ناعمة مدمجة',
    '3. مربع مزخرف بإطار',
    '4. دائرة أنيقة تفاعلية',
    '5. نازل بخيط متأرجح',
  ];

  static const List<String> _borderLineStyles = [
    'خط مفرد ناعم',
    'خط مزدوج مزخرف',
    'خط بارز متوهج',
  ];

  // الألوان الستة العصرية + الألوان الأساسية
  static const List<String> _colorOptions = [
    'برتقالي عصري',
    'بنفسجي سوسني',
    'رمادي ثلجي نيوني',
    'بني متوهج',
    'نيون مبيض',
    'دم الغزال',
    'ذهبي',
    'زمردي',
    'فيروزي',
    'كحلي',
  ];

  static const List<String> _iconShapeOptions = [
    'هلال',
    'نجمة',
    'مسبحة',
    'جرس',
    'مسجد',
  ];

  static const List<String> _placementOptions = [
    'أعلى الشاشة',
    'وسط الشاشة',
    'أسفل الشاشة',
  ];

  static const List<String> _sideOptions = [
    'يمين',
    'وسط',
    'يسار',
  ];

  static const List<String> _alertFontOptions = [
    'Cairo',
    'Amiri',
    'Tajawal',
    'Almarai',
    'Readex Pro',
    'Noto Naskh Arabic',
  ];

  static const List<int> _templateSwatches = [
    0xFFFFFFFF,
    0xFFFDF8EE,
    0xFFECFDF5,
    0xFF0F172A,
    0xFF1E293B,
  ];

  static const List<int> _textSwatches = [
    0xFF0A192F,
    0xFF064E3B,
    0xFF78350F,
    0xFFFFFFFF,
    0xFFFDE68A,
  ];

  static const List<int> _iconSwatches = [
    0xFF14B8A6,
    0xFFF59E0B,
    0xFF10B981,
    0xFF3B82F6,
    0xFFE11D48,
  ];

  static const List<int> _highlightSwatches = [
    0,
    0xFFE11D48,
    0xFF0D9488,
    0xFFD97706,
    0xFF2563EB,
    0xFF7C3AED,
    0xFF059669,
  ];

  static const List<int> _snoozeOptions = [30, 60];

  static const List<String> _adhanAudioCandidates = [
    AdhanAudioRegistry.adhanPlayerSourcePath,
    'audio/adhan.mp3',
    'audio/adhan_makkah.mp3',
    'audio/adhan_madinah.mp3',
  ];

  AudioPlayer? _adhanAudioPlayer;
  StreamSubscription<void>? _adhanCompleteSub;
  StreamSubscription<WirdCountdownState>? _wirdSub;
  Timer? _previewHighlightTimer;
  Timer? _pushServiceDebounceTimer;
  int _previewWordCount = 0;

  bool _adhanEnabled = true;
  bool _adhanAudioEnabled = true;
  bool _notifSoundEnabled = true;
  bool _notifVibrationEnabled = true;

  // تأثيرات الحركة والنقر — غير مفعّلة افتراضياً (المستخدم يفعّلها بنفسه)
  bool _serenityMotionEnabled = false;
  bool _serenityHapticEnabled = false;
  String _dhikrTapEffectStyle = 'coins';
  String _dhikrEntranceStyle = 'bounce';

  // مواعيد الجمعة والقيام الإضافية
  bool _fridayKahfEnabled = true;
  TimeOfDay _fridayKahfTime = const TimeOfDay(hour: 8, minute: 0);
  bool _fridaySalawatEnabled = true;
  TimeOfDay _fridaySalawatTime = const TimeOfDay(hour: 16, minute: 0);
  bool _qiyamEnabled = true;
  TimeOfDay _qiyamTime = const TimeOfDay(hour: 23, minute: 0);
  bool _playingAdhanAudio = false;
  bool _requestingBatteryExemption = false;
  String _activeAdhanSourceLabel = AdhanAudioRegistry.adhanAssetPath;
  Set<String> _disabledPrayers = <String>{};
  Map<String, TimeOfDay> _prayers = Map<String, TimeOfDay>.from(
      AzkariHubService.defaultPrayerTimesForToday());

  TextStyle _font(
    double size, {
    FontWeight weight = FontWeight.normal,
    Color? color,
    double? height,
  }) {
    return AppTheme.resolveFontStyle(
      widget.fontFamily,
      fontSize: size * widget.appFontScale,
      fontWeight: weight,
      color: color,
      height: height,
    );
  }

  Color _resolveAccentColor(String colorName, bool isDark) {
    switch (colorName) {
      case 'برتقالي عصري':
        return isDark ? const Color(0xFFFB923C) : const Color(0xFFEA580C);
      case 'بنفسجي سوسني':
        return isDark ? const Color(0xFFC084FC) : const Color(0xFF7E22CE);
      case 'رمادي ثلجي نيوني':
        return isDark ? const Color(0xFFE2E8F0) : const Color(0xFF475569);
      case 'بني متوهج':
        return isDark ? const Color(0xFFF59E0B) : const Color(0xFFB45309);
      case 'نيون مبيض':
        return isDark ? const Color(0xFFF8FAFC) : const Color(0xFF1E293B);
      case 'دم الغزال':
        return isDark ? const Color(0xFFFB7185) : const Color(0xFFBE123C);
      case 'فيروزي':
        return isDark ? const Color(0xFF2DD4BF) : const Color(0xFF14B8A6);
      case 'كحلي':
        return isDark ? const Color(0xFF60A5FA) : const Color(0xFF3B82F6);
      case 'ذهبي':
        return isDark ? AppColors.darkGold : AppColors.warmGold;
      case 'زمردي':
      default:
        return isDark ? const Color(0xFF62A890) : const Color(0xFF10B981);
    }
  }

  static const MethodChannel _overlayChannel =
      MethodChannel('muslim_adhkar/overlay_channel');
  StreamSubscription<void>? _adhanStopSub;

  AudioPlayer _ensureAdhanPlayer() {
    final existing = _adhanAudioPlayer;
    if (existing != null) return existing;
    final created = AudioPlayer();
    _adhanCompleteSub = created.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playingAdhanAudio = false);
    });
    _adhanAudioPlayer = created;
    return created;
  }

  Future<void> _handleExternalAdhanStop() async {
    try {
      await _adhanAudioPlayer?.stop();
    } catch (_) {}
    if (mounted) {
      setState(() => _playingAdhanAudio = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pushServiceDebounceTimer?.cancel();
    _pushServiceDebounceTimer = Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      unawaited(_pushToNotificationService(widget.config));
    });
  }

  @override
  void initState() {
    super.initState();
    _loadSavedStateSilently();
    _startPreviewHighlightLoop();
    AdhanNotificationController.registerExtraAudioStopCallback(
      _handleExternalAdhanStop,
    );
    _adhanStopSub = UnifiedAdhanEngine.onAdhanStoppedStream.listen((_) {
      unawaited(_handleExternalAdhanStop());
    });
    _wirdSub = NotificationService.wirdStateStream.listen((wirdState) {
      if (!mounted) return;
      final synced = widget.config.copyWith(
        wirdTargetCount: wirdState.targetCount,
        wirdRemainingCount: wirdState.remainingCount,
        selectedWirdText: wirdState.text.trim().isNotEmpty
            ? wirdState.text.trim()
            : widget.config.selectedWirdText,
      );
      widget.onConfigChanged(synced);
    });
  }

  void _startPreviewHighlightLoop() {
    _previewHighlightTimer?.cancel();
    _previewWordCount = 0;
    if (!widget.config.progressiveHighlightEnabled) {
      if (mounted) setState(() => _previewWordCount = 0);
      return;
    }
    final words =
        RegExp(r'\S+').allMatches(widget.config.selectedWirdText).toList();
    final totalWords = words.length.clamp(1, 120);
    final totalMs = widget.config.wirdDisplaySeconds.clamp(4, 300) * 1000;
    final holdMs = math.min(1600, math.max(500, (totalMs * 0.22).round()));
    final budgetMs = math.max(600, totalMs - 150 - holdMs);
    final safePref = widget.config.highlightSpeedMs.clamp(90, 650);
    final rawTotalMs = totalWords * safePref;
    final int ms;
    if (rawTotalMs > budgetMs) {
      ms = (budgetMs / totalWords).round().clamp(55, safePref);
    } else if (rawTotalMs < (budgetMs * 0.45).round() && totalMs >= 6000) {
      final targetSpan = (budgetMs * 0.65).round();
      ms = math.min(520, math.max(safePref, (targetSpan / totalWords).round()));
    } else {
      ms = safePref;
    }
    int step = 0;
    _previewHighlightTimer =
        Timer.periodic(Duration(milliseconds: ms), (timer) {
      if (!mounted || !widget.config.progressiveHighlightEnabled) {
        timer.cancel();
        return;
      }
      step++;
      if (step <= totalWords) {
        setState(() => _previewWordCount = step);
      } else {
        timer.cancel();
        setState(() => _previewWordCount = 0);
      }
    });
  }

  @override
  void didUpdateWidget(covariant NotificationTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.config.progressiveHighlightEnabled !=
            widget.config.progressiveHighlightEnabled ||
        oldWidget.config.selectedWirdText != widget.config.selectedWirdText ||
        oldWidget.config.highlightSpeedMs != widget.config.highlightSpeedMs ||
        oldWidget.config.wirdDisplaySeconds !=
            widget.config.wirdDisplaySeconds ||
        oldWidget.config.highlightColorValue !=
            widget.config.highlightColorValue) {
      _startPreviewHighlightLoop();
    }
  }

  @override
  void dispose() {
    _previewHighlightTimer?.cancel();
    _pushServiceDebounceTimer?.cancel();
    _wirdSub?.cancel();
    _adhanCompleteSub?.cancel();
    _adhanStopSub?.cancel();
    AdhanNotificationController.unregisterExtraAudioStopCallback(
      _handleExternalAdhanStop,
    );
    try {
      _adhanAudioPlayer?.stop();
      _adhanAudioPlayer?.dispose();
    } catch (_) {}
    super.dispose();
  }

  TextStyle _resolveAlertTextStyle(
    String fontName, {
    required double fontSize,
    required Color color,
  }) {
    return AppTheme.resolveFontStyle(
      fontName,
      fontSize: fontSize,
      height: 1.4,
      fontWeight: FontWeight.w700,
      color: color,
    );
  }

  String _speedLabel(int ms) {
    if (ms <= 150) return 'سريع جداً';
    if (ms <= 220) return 'سريع';
    if (ms <= 310) return 'متوسط';
    return 'بطيء هادئ';
  }

  OverlayAnchorPosition _mapPlacementToAnchor(String placement) {
    if (placement == 'أعلى الشاشة') return OverlayAnchorPosition.top;
    if (placement == 'أسفل الشاشة') return OverlayAnchorPosition.bottom;
    return OverlayAnchorPosition.center;
  }

  OverlaySideAlignment _mapSideAlignment(String side) {
    if (side == 'يمين') return OverlaySideAlignment.right;
    if (side == 'يسار') return OverlaySideAlignment.left;
    return OverlaySideAlignment.center;
  }

  Future<void> _pushToNotificationService(
    NotificationConfigState state,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final isDark = mounted && Theme.of(context).brightness == Brightness.dark;
      final accentVal = _resolveAccentColor(state.colorName, isDark).value;
      await prefs.setInt('highlightColorValue', state.highlightColorValue);
      await prefs.setInt('highlightSpeedMs', state.highlightSpeedMs);
      await prefs.setInt('borderLineStyle', state.borderLineStyle);
      await prefs.setInt('primaryColorValue', accentVal);
      await prefs.setInt('templateColorValue', state.templateColorValue);
      await prefs.setInt('textColorValue', state.textColorValue);
      await prefs.setInt('iconColorValue', state.iconColorValue);
      await prefs.setString('alertFontFamily', state.alertFontFamily);
      await prefs.setString('colorName', state.colorName);
      await prefs.setString('iconShapeName', state.iconShapeName);
      await prefs.setInt(
        'wirdDisplaySeconds',
        state.wirdDisplaySeconds.clamp(4, 60),
      );
      await prefs.setDouble(
        'notifSizeScale',
        state.notifSizeScale.clamp(0.55, 1.0),
      );
      if (state.wirdOrder.isNotEmpty) {
        await prefs.setString(
          'wird_custom_order_v1',
          jsonEncode(state.wirdOrder),
        );
      }
      final currentCfg = await NotificationService.getSettingsConfig();
      final updatedCfg = currentCfg.copyWith(
        generalNotifications: true,
        periodicNotifications: state.notifEnabled,
        intervalMinutes: state.intervalMinutes.clamp(5, 240),
        stylePreset:
            NotificationStylePreset.values[state.shapeIndex.clamp(0, 4)],
        anchorPosition: _mapPlacementToAnchor(state.placement),
        sideAlignment: _mapSideAlignment(state.sideAlignment),
        colorName: state.colorName,
        iconShapeName: state.iconShapeName,
        alertFontFamily: state.alertFontFamily,
        cardScaleFactor: state.notifSizeScale.clamp(0.55, 1.0),
        showOrnaments: state.notifDecoration,
        progressiveHighlightEnabled: state.progressiveHighlightEnabled,
        customSurfaceStartColor: state.templateColorValue,
        customTextColor: state.textColorValue,
        customIconColor: state.iconColorValue,
        wirdNotifications: state.wirdAlertEnabled,
        wirdHour: state.wirdStartTime.hour,
        wirdMinute: state.wirdStartTime.minute,
        wirdTargetCount: state.wirdTargetCount.clamp(1, 10000),
        wirdSnoozeMinutes: state.wirdSnoozeMinutes,
        soundEnabled: _notifSoundEnabled,
        vibrationEnabled: _notifVibrationEnabled,
      );
      await NotificationService.saveSettingsConfig(updatedCfg);
    } catch (_) {}
  }

  Future<void> _toggleNotificationAudioVibration({
    bool? sound,
    bool? vibration,
  }) async {
    final nextSound = sound ?? _notifSoundEnabled;
    final nextVibration = vibration ?? _notifVibrationEnabled;
    if (mounted) {
      setState(() {
        _notifSoundEnabled = nextSound;
        _notifVibrationEnabled = nextVibration;
      });
    } else {
      _notifSoundEnabled = nextSound;
      _notifVibrationEnabled = nextVibration;
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('notifSoundEnabled', nextSound);
      await prefs.setBool('notifVibrationEnabled', nextVibration);

      final tabRaw = prefs.getString('azkari_settings_tab_state_v1');
      if (tabRaw != null && tabRaw.isNotEmpty) {
        try {
          final decoded = jsonDecode(tabRaw);
          if (decoded is Map<String, dynamic>) {
            decoded['notifSoundEnabled'] = nextSound;
            decoded['notifVibrationEnabled'] = nextVibration;
            await prefs.setString(
              'azkari_settings_tab_state_v1',
              jsonEncode(decoded),
            );
          }
        } catch (_) {}
      }

      final userPrefsRaw = prefs.getString('azkari_user_prefs_v2');
      if (userPrefsRaw != null && userPrefsRaw.isNotEmpty) {
        try {
          final decoded = jsonDecode(userPrefsRaw);
          if (decoded is Map<String, dynamic>) {
            decoded['soundEnabled'] = nextSound;
            decoded['vibrationEnabled'] = nextVibration;
            await prefs.setString('azkari_user_prefs_v2', jsonEncode(decoded));
          }
        } catch (_) {}
      }

      final currentCfg = await NotificationService.getSettingsConfig();
      await NotificationService.saveSettingsConfig(
        currentCfg.copyWith(
          soundEnabled: nextSound,
          vibrationEnabled: nextVibration,
        ),
      );
    } catch (_) {}
  }

  Future<void> _requestBatteryOptimizationExemption() async {
    if (_requestingBatteryExemption) return;
    setState(() => _requestingBatteryExemption = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('battery_optimization_exempt_requested', true);
      try {
        await AdhanNotificationController.setMasterEnabled(_adhanEnabled);
      } catch (_) {}

      bool alreadyExempt = false;
      bool launchedDialog = false;
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        try {
          alreadyExempt = await _overlayChannel.invokeMethod<bool>(
                'isIgnoringBatteryOptimizations',
              ) ??
              false;
          if (!alreadyExempt) {
            launchedDialog = await _overlayChannel.invokeMethod<bool>(
                  'requestIgnoreBatteryOptimizations',
                ) ??
                false;
          }
        } catch (_) {}
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            alreadyExempt
                ? 'التطبيق مستثنى بالفعل من توفير البطارية وسيعمل الأذان في الخلفية بانتظام.'
                : launchedDialog
                    ? 'اختر «السماح» في نافذة استثناء البطارية لضمان عمل الأذان دائماً بدون فتح التطبيق.'
                    : 'تم تسجيل الطلب — افتح إعدادات الهاتف ← البطارية ← أذكاري واختر «عدم التقييد».',
            style: _font(13, color: Colors.white),
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'افتح إعدادات الهاتف ← البطارية ← أذكاري واختر «عدم التقييد» أو «غير مقيّد».',
            style: _font(13, color: Colors.white),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _requestingBatteryExemption = false);
    }
  }

  Future<void> _loadSavedStateSilently() async {
    final prayersMap = await AzkariHubService.loadPrayerTimes();
    final masterAdhan = await AdhanNotificationController.isMasterEnabled();
    final audioAdhan = await AdhanNotificationController.isAdhanAudioEnabled();
    final disabled = await AdhanNotificationController.getDisabledPrayers();

    final prefs = await SharedPreferences.getInstance();
    bool loadedSound = prefs.getBool('notifSoundEnabled') ?? true;
    bool loadedVibration = prefs.getBool('notifVibrationEnabled') ?? true;
    const String migrationKey = 'awwab_notif_defaults_v2_migrated';
    final bool migrated = prefs.getBool(migrationKey) ?? false;
    final bool loadedMotion = prefs.getBool('serenityMotionEnabled') ?? false;
    final bool loadedHaptic = prefs.getBool('serenityHapticEnabled') ?? false;
    final String loadedTapStyle = migrated
        ? (prefs.getString('dhikrTapEffectStyle') ?? 'coins')
        : 'coins';
    final String loadedEntranceStyle = migrated
        ? (prefs.getString('dhikrEntranceStyle') ?? 'bounce')
        : 'bounce';
    final bool loadedKahfEnabled = prefs.getBool('fridayKahfEnabled') ?? true;
    final TimeOfDay loadedKahfTime = TimeOfDay(
      hour: (prefs.getInt('fridayKahfHour') ?? 8).clamp(0, 23),
      minute: (prefs.getInt('fridayKahfMinute') ?? 0).clamp(0, 59),
    );
    final bool loadedSalawatEnabled = prefs.getBool('fridaySalawatEnabled') ?? true;
    final TimeOfDay loadedSalawatTime = TimeOfDay(
      hour: (prefs.getInt('fridaySalawatHour') ?? 16).clamp(0, 23),
      minute: (prefs.getInt('fridaySalawatMinute') ?? 0).clamp(0, 59),
    );
    final bool loadedQiyamEnabled = prefs.getBool('qiyamEnabled') ?? true;
    final TimeOfDay loadedQiyamTime = TimeOfDay(
      hour: (prefs.getInt('qiyamHour') ?? 23).clamp(0, 23),
      minute: (prefs.getInt('qiyamMinute') ?? 0).clamp(0, 59),
    );
    final settingsRaw = prefs.getString('azkari_settings_tab_state_v1');
    if (settingsRaw != null && settingsRaw.isNotEmpty) {
      try {
        final sMap = jsonDecode(settingsRaw);
        if (sMap is Map<String, dynamic>) {
          if (!prefs.containsKey('notifSoundEnabled') &&
              sMap['notifSoundEnabled'] is bool) {
            loadedSound = sMap['notifSoundEnabled'] as bool;
          }
          if (!prefs.containsKey('notifVibrationEnabled') &&
              sMap['notifVibrationEnabled'] is bool) {
            loadedVibration = sMap['notifVibrationEnabled'] as bool;
          }
        }
      } catch (_) {}
    }

    final raw = prefs.getString(_storageKey);
    NotificationConfigState loaded = widget.config.copyWith(
      notifSizeScale: widget.config.notifSizeScale.clamp(0.55, 1.0),
    );

    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final customList = (decoded['customWirds'] is List)
              ? (decoded['customWirds'] as List)
                  .map((e) => e.toString().trim())
                  .where((e) => e.isNotEmpty)
                  .toList()
              : loaded.customWirds;
          final orderList = (decoded['wirdOrder'] is List)
              ? (decoded['wirdOrder'] as List)
                  .map((e) => e.toString().trim())
                  .where((e) => e.isNotEmpty)
                  .toList()
              : loaded.wirdOrder;

          final savedTarget =
              ((decoded['wirdTargetCount'] as int?) ?? loaded.wirdTargetCount)
                  .clamp(1, 10000);
          final savedRem =
              ((decoded['wirdRemainingCount'] as int?) ?? savedTarget)
                  .clamp(0, savedTarget);

          loaded = loaded.copyWith(
            notifEnabled:
                (decoded['notifEnabled'] as bool?) ?? loaded.notifEnabled,
            intervalMinutes:
                (decoded['intervalMinutes'] as int?) ?? loaded.intervalMinutes,
            shapeIndex: ((decoded['shapeIndex'] as int?) ?? loaded.shapeIndex)
                .clamp(0, 4),
            placement: (decoded['placement'] as String?) ?? loaded.placement,
            sideAlignment:
                (decoded['sideAlignment'] as String?) ?? loaded.sideAlignment,
            colorName: migrated ? ((decoded['colorName'] as String?) ?? 'زمردي') : 'زمردي',
            iconShapeName:
                (decoded['iconShapeName'] as String?) ?? loaded.iconShapeName,
            alertFontFamily: (decoded['alertFontFamily'] as String?) ??
                loaded.alertFontFamily,
            notifSizeScale:
                (((decoded['notifSizeScale'] as num?) ?? loaded.notifSizeScale)
                        .toDouble())
                    .clamp(0.55, 1.0),
            notifDecoration:
                (decoded['notifDecoration'] as bool?) ?? loaded.notifDecoration,
            borderLineStyle:
                (decoded['borderLineStyle'] as int?) ?? loaded.borderLineStyle,
            progressiveHighlightEnabled:
                (decoded['progressiveHighlightEnabled'] as bool?) ??
                    loaded.progressiveHighlightEnabled,
            highlightColorValue: (decoded['highlightColorValue'] as int?) ??
                loaded.highlightColorValue,
            highlightSpeedMs:
                (decoded['highlightSpeedMs'] as int?) ?? loaded.highlightSpeedMs,
            templateColorValue:
                (decoded['templateColorValue'] as int?) ??
                    loaded.templateColorValue,
            textColorValue:
                (decoded['textColorValue'] as int?) ?? loaded.textColorValue,
            iconColorValue:
                (decoded['iconColorValue'] as int?) ?? loaded.iconColorValue,
            wirdAlertEnabled: (decoded['wirdAlertEnabled'] as bool?) ??
                loaded.wirdAlertEnabled,
            wirdStartTime: TimeOfDay(
              hour: (decoded['wirdStartHour'] as int?) ??
                  loaded.wirdStartTime.hour,
              minute: (decoded['wirdStartMinute'] as int?) ??
                  loaded.wirdStartTime.minute,
            ),
            wirdEndTime: TimeOfDay(
              hour: (decoded['wirdEndHour'] as int?) ?? loaded.wirdEndTime.hour,
              minute: (decoded['wirdEndMinute'] as int?) ??
                  loaded.wirdEndTime.minute,
            ),
            wirdDisplaySeconds: (decoded['wirdDisplaySeconds'] as int?) ??
                loaded.wirdDisplaySeconds,
            wirdTargetCount: savedTarget,
            wirdRemainingCount: savedRem,
            wirdSnoozeMinutes: (decoded['wirdSnoozeMinutes'] as int?) ??
                loaded.wirdSnoozeMinutes,
            selectedWirdText: (decoded['selectedWirdText'] as String?) ??
                loaded.selectedWirdText,
            customWirds: customList,
            wirdOrder: orderList,
          );
        }
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() {
      _prayers = prayersMap;
      _adhanEnabled = masterAdhan;
      _adhanAudioEnabled = audioAdhan;
      _notifSoundEnabled = loadedSound;
      _notifVibrationEnabled = loadedVibration;
      _serenityMotionEnabled = loadedMotion;
      _serenityHapticEnabled = loadedHaptic;
      _dhikrTapEffectStyle = loadedTapStyle;
      _dhikrEntranceStyle = loadedEntranceStyle;
      _fridayKahfEnabled = loadedKahfEnabled;
      _fridayKahfTime = loadedKahfTime;
      _fridaySalawatEnabled = loadedSalawatEnabled;
      _fridaySalawatTime = loadedSalawatTime;
      _qiyamEnabled = loadedQiyamEnabled;
      _qiyamTime = loadedQiyamTime;
      _disabledPrayers = disabled;
    });
    if (!migrated) {
      await prefs.setBool(migrationKey, true);
      await prefs.setString('dhikrTapEffectStyle', 'coins');
      await prefs.setString('dhikrEntranceStyle', 'bounce');
      await prefs.setString('colorName', 'زمردي');
      await _updateConfig(loaded, syncToService: true);
    }
    widget.onConfigChanged(loaded);
  }

  Future<void> _updateConfig(
    NotificationConfigState next, {
    bool syncToService = true,
  }) async {
    final normalized = next.copyWith(
      notifSizeScale: next.notifSizeScale.clamp(0.55, 1.0),
    );
    if (mounted) setState(() {});
    widget.onConfigChanged(normalized);

    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('highlightColorValue', normalized.highlightColorValue);
    await prefs.setInt('highlightSpeedMs', normalized.highlightSpeedMs);
    await prefs.setInt('borderLineStyle', normalized.borderLineStyle);
    await prefs.setString(
      _storageKey,
      jsonEncode({
        'notifEnabled': normalized.notifEnabled,
        'intervalMinutes': normalized.intervalMinutes,
        'shapeIndex': normalized.shapeIndex,
        'placement': normalized.placement,
        'sideAlignment': normalized.sideAlignment,
        'colorName': normalized.colorName,
        'iconShapeName': normalized.iconShapeName,
        'alertFontFamily': normalized.alertFontFamily,
        'notifSizeScale': normalized.notifSizeScale,
        'notifDecoration': normalized.notifDecoration,
        'borderLineStyle': normalized.borderLineStyle,
        'progressiveHighlightEnabled': normalized.progressiveHighlightEnabled,
        'highlightColorValue': normalized.highlightColorValue,
        'highlightSpeedMs': normalized.highlightSpeedMs,
        'templateColorValue': normalized.templateColorValue,
        'textColorValue': normalized.textColorValue,
        'iconColorValue': normalized.iconColorValue,
        'wirdAlertEnabled': normalized.wirdAlertEnabled,
        'wirdStartHour': normalized.wirdStartTime.hour,
        'wirdStartMinute': normalized.wirdStartTime.minute,
        'wirdEndHour': normalized.wirdEndTime.hour,
        'wirdEndMinute': normalized.wirdEndTime.minute,
        'wirdDisplaySeconds': normalized.wirdDisplaySeconds,
        'wirdTargetCount': normalized.wirdTargetCount,
        'wirdRemainingCount': normalized.wirdRemainingCount,
        'wirdSnoozeMinutes': normalized.wirdSnoozeMinutes,
        'selectedWirdText': normalized.selectedWirdText,
        'customWirds': normalized.customWirds,
        'wirdOrder': normalized.wirdOrder,
      }),
    );

    if (syncToService) {
      _pushServiceDebounceTimer?.cancel();
      _pushServiceDebounceTimer = Timer(
        const Duration(milliseconds: 450),
        () {
          if (!mounted) return;
          unawaited(_pushToNotificationService(normalized));
        },
      );
    }
  }

  Future<void> _onWirdTapDecrement(NotificationConfigState cfg) async {
    final int currentRem = cfg.wirdRemainingCount > 0
        ? cfg.wirdRemainingCount
        : cfg.wirdTargetCount;
    final int nextRem = currentRem > 0 ? currentRem - 1 : 0;

    final nextCfg = cfg.copyWith(wirdRemainingCount: nextRem);
    await _updateConfig(nextCfg, syncToService: false);

    try {
      await NotificationService.decrementWirdOnTap(
        openAlertCard: false,
        updateActiveAlert: true,
      );
    } catch (_) {}
  }

  Future<void> _onResetWirdCount(NotificationConfigState cfg) async {
    final nextCfg = cfg.copyWith(wirdRemainingCount: cfg.wirdTargetCount);
    await _updateConfig(nextCfg, syncToService: false);
    try {
      await NotificationService.resetWirdCountdown();
    } catch (_) {}
  }

  Future<void> _onChangeWirdTarget(
    NotificationConfigState cfg,
    int newTarget,
  ) async {
    final clampedTarget = newTarget.clamp(1, 10000);
    final nextCfg = cfg.copyWith(
      wirdTargetCount: clampedTarget,
      wirdRemainingCount: clampedTarget,
    );
    await _updateConfig(nextCfg, syncToService: true);
  }

  Future<void> _onTapDismissRegularNotification() async {
    try {
      NotificationService.dismissCurrentAlert();
      await NotificationService.hideOverlayCard();
    } catch (_) {}
  }

  Future<void> _pickTime({
    required TimeOfDay initial,
    required ValueChanged<TimeOfDay> onPicked,
  }) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (picked != null) {
      onPicked(picked);
    }
  }

  Future<void> _openAddCustomWirdDialog() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: Text(
            'إضافة ورد جديد من عندك',
            style: _font(16, weight: FontWeight.bold),
          ),
          content: TextField(
            controller: ctrl,
            maxLines: 3,
            style: _font(14),
            decoration: InputDecoration(
              labelText: 'اكتب نص الورد أو الذكر',
              labelStyle: _font(13),
              border: const OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('إلغاء', style: _font(13.5)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('حفظ واختيار', style: _font(13.5, weight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );

    if (ok != true) return;
    final clean = ctrl.text.trim();
    if (clean.isEmpty) return;

    final updatedList = List<String>.from(widget.config.customWirds);
    if (!updatedList.contains(clean)) {
      updatedList.add(clean);
    }

    await _updateConfig(
      widget.config.copyWith(
        customWirds: updatedList,
        selectedWirdText: clean,
      ),
    );
  }

  (String prayerName, TimeOfDay time, String remaining) _nextPrayerInfo() {
    final now = DateTime.now();
    final nowMinutes = now.hour * 60 + now.minute;

    const order = ['الفجر', 'الظهر', 'العصر', 'المغرب', 'العشاء'];
    for (final name in order) {
      final t = _prayers[name];
      if (t == null) continue;
      final mins = t.hour * 60 + t.minute;
      if (mins > nowMinutes) {
        final diff = mins - nowMinutes;
        final h = diff ~/ 60;
        final m = diff % 60;
        return (name, t, 'متبقي ${h}س و${m}د');
      }
    }

    final fajr = _prayers['الفجر'] ?? const TimeOfDay(hour: 5, minute: 0);
    final fajrMins = fajr.hour * 60 + fajr.minute;
    final diffTomorrow = (24 * 60 - nowMinutes) + fajrMins;
    final h = diffTomorrow ~/ 60;
    final m = diffTomorrow % 60;
    return ('الفجر', fajr, 'متبقي ${h}س و${m}د');
  }

  String _formatClock12(TimeOfDay t) {
    final suffix = t.hour >= 12 ? 'م' : 'ص';
    var h12 = t.hour % 12;
    if (h12 == 0) h12 = 12;
    return '${h12.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} $suffix';
  }

  Future<void> _toggleAdhanAudioFromAssets({bool simulateAlert = false}) async {
    if (_playingAdhanAudio && !simulateAlert) {
      try {
        await _adhanAudioPlayer?.stop();
      } catch (_) {}
      await AdhanNotificationController.dismissActiveAlert(stopAudio: true);
      if (mounted) setState(() => _playingAdhanAudio = false);
      return;
    }

    if (simulateAlert) {
      final nextPrayer = _nextPrayerInfo();
      try {
        await _adhanAudioPlayer?.stop();
      } catch (_) {}
      await AdhanNotificationController.stopAdhanAudio();
      await AdhanNotificationController.triggerAdhanAlert(
        prayerName: nextPrayer.$1,
        scheduledTimeLabel: _formatClock12(nextPrayer.$2),
      );
      if (!mounted) return;
      if (!_adhanAudioEnabled) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تم إيقاف صوت الأذان من الإعدادات',
              style: _font(13, color: Colors.white),
            ),
          ),
        );
        return;
      }
      setState(() {
        _playingAdhanAudio = true;
        _activeAdhanSourceLabel = AdhanAudioRegistry.adhanAssetPath;
      });
      return;
    }

    if (!_adhanAudioEnabled) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تم إيقاف صوت الأذان من الإعدادات',
            style: _font(13, color: Colors.white),
          ),
        ),
      );
      return;
    }

    await AdhanNotificationController.stopAdhanAudio();
    final player = _ensureAdhanPlayer();
    for (final assetPath in _adhanAudioCandidates) {
      try {
        await player.stop();
        await player.play(AssetSource(assetPath));
        if (!mounted) return;
        setState(() {
          _playingAdhanAudio = true;
          _activeAdhanSourceLabel = 'assets/$assetPath';
        });
        return;
      } catch (_) {}
    }

    if (!mounted) return;
    setState(() => _playingAdhanAudio = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'لم يُعثر على ملف صوت الأذان داخل مجلد أوديو (assets/audio/)',
          style: _font(13, color: Colors.white),
        ),
      ),
    );
  }

  BoxDecoration _themedSectionDecoration({
    required Color cardBg,
    required Color accent,
    required bool isDark,
    double radius = 20,
    bool prominent = false,
  }) {
    return BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: [
          cardBg,
          Color.alphaBlend(
            accent.withOpacity(isDark ? 0.07 : 0.04),
            cardBg,
          ),
        ],
      ),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: accent.withOpacity(prominent ? 0.65 : (isDark ? 0.34 : 0.28)),
        width: prominent ? 1.6 : 1.25,
      ),
      boxShadow: [
        BoxShadow(
          color: accent.withOpacity(isDark ? 0.16 : 0.08),
          blurRadius: 14,
          offset: const Offset(0, 5),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final pageTop = theme.scaffoldBackgroundColor;
    final pageBottom =
        isDark ? const Color(0xFF0A1120) : const Color(0xFFEAF0EC);
    final cardBg = isDark ? AppColors.darkCard : AppColors.lightCard;
    final fieldBg = isDark ? const Color(0xFF1D2B45) : AppColors.softEmerald;
    final textPrimary = isDark ? AppColors.darkText : AppColors.lightText;
    final textSecondary =
        isDark ? AppColors.darkSubtext : AppColors.lightSubtext;
    final fieldBorder = isDark
        ? Colors.white.withOpacity(0.14)
        : Colors.black.withOpacity(0.10);

    final cfg = widget.config;
    final clampedScale = cfg.notifSizeScale.clamp(0.55, 1.0);
    final dynamicScale = computeBalancedAlertScale(clampedScale);
    final effectiveFontScale = widget.appFontScale;

    final accent = _resolveAccentColor(cfg.colorName, isDark);
    final onAccent = accent.computeLuminance() > 0.45
        ? const Color(0xFF0B1220)
        : Colors.white;

    final safeInterval = _minuteMultiples.contains(cfg.intervalMinutes)
        ? cfg.intervalMinutes
        : 10;

    final allWirds = <String>[
      ...initialWirdItems.map((item) => item.text),
      ...cfg.customWirds,
      if (!initialWirdItems.any((item) => item.text == cfg.selectedWirdText) &&
          !cfg.customWirds.contains(cfg.selectedWirdText))
        cfg.selectedWirdText,
    ];
    if (cfg.wirdOrder.isNotEmpty) {
      allWirds.sort((a, b) {
        final idxA = cfg.wirdOrder.indexOf(a);
        final idxB = cfg.wirdOrder.indexOf(b);
        if (idxA == -1 && idxB == -1) return 0;
        if (idxA == -1) return 1;
        if (idxB == -1) return -1;
        return idxA.compareTo(idxB);
      });
    }
    final safeWird = allWirds.contains(cfg.selectedWirdText)
        ? cfg.selectedWirdText
        : allWirds.first;

    final nextPrayer = _nextPrayerInfo();
    final Color templateColor = Color(cfg.templateColorValue);
    final Color inkColor = Color(cfg.textColorValue);
    final Color iconColor = Color(cfg.iconColorValue);
    final Color activeHighlightColor = cfg.highlightColorValue == 0
        ? const Color(0xFFE11D48)
        : Color(cfg.highlightColorValue);

    final wordMatches = RegExp(r'\S+').allMatches(safeWird).toList();
    final bool hasActiveWord = cfg.progressiveHighlightEnabled &&
        _previewWordCount > 0 &&
        _previewWordCount <= wordMatches.length &&
        wordMatches.isNotEmpty;
    final RegExpMatch? activeMatch =
        hasActiveWord ? wordMatches[_previewWordCount - 1] : null;
    final int wStart = activeMatch != null
        ? activeMatch.start.clamp(0, safeWird.length)
        : 0;
    final int wEnd = activeMatch != null
        ? activeMatch.end.clamp(wStart, safeWird.length)
        : 0;
    final String beforePart =
        activeMatch != null ? safeWird.substring(0, wStart) : safeWird;
    final String activeWordPart =
        activeMatch != null ? safeWird.substring(wStart, wEnd) : '';
    final String afterPart =
        activeMatch != null ? safeWird.substring(wEnd) : '';

    IconData previewIconData;
    switch (cfg.iconShapeName) {
      case 'نجمة':
        previewIconData = Icons.star_rounded;
        break;
      case 'مسبحة':
        previewIconData = Icons.fingerprint_rounded;
        break;
      case 'جرس':
        previewIconData = Icons.notifications_active_rounded;
        break;
      case 'مسجد':
        previewIconData = Icons.mosque_rounded;
        break;
      case 'قلب':
        previewIconData = Icons.favorite_rounded;
        break;
      case 'هلال':
      default:
        previewIconData = Icons.nights_stay_rounded;
        break;
    }
    final Color previewIconInk = iconColor.computeLuminance() > 0.56
        ? const Color(0xFF0F172A)
        : Colors.white;
    final double previewBodyFont = (15.6 * dynamicScale).clamp(12.5, 21.5);
    final double previewCircleFont = (13.0 * dynamicScale).clamp(10.5, 17.5);
    final double previewBadgeDim = (previewBodyFont * 1.90).clamp(24.0, 42.0);
    final double previewIconDim = (previewBadgeDim * 0.56).clamp(13.0, 23.0);

    Alignment horizontalPreviewAlign = Alignment.center;
    if (cfg.sideAlignment == 'يمين') {
      horizontalPreviewAlign = Alignment.centerRight;
    } else if (cfg.sideAlignment == 'يسار') {
      horizontalPreviewAlign = Alignment.centerLeft;
    }

    final bool isInteractiveCircle = cfg.shapeIndex == 3;
    final BorderRadius shapeRadius = switch (cfg.shapeIndex.clamp(0, 4)) {
      0 => BorderRadius.circular(999),
      1 => BorderRadius.circular(18),
      2 => BorderRadius.circular(10),
      3 => BorderRadius.circular(999),
      _ => BorderRadius.circular(20),
    };

    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [pageTop, pageBottom],
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 28),
        children: [
          // ==================== معاينة حية للشكل والخط والألوان والتلوين التدريجي ====================
          Container(
            padding: const EdgeInsets.all(12),
            decoration: _themedSectionDecoration(
              cardBg: cardBg,
              accent: accent,
              isDark: isDark,
              radius: 18,
              prominent: true,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      color: accent,
                      size: 18 * effectiveFontScale.clamp(0.9, 1.5),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'معاينة حية • ${_fiveShapes[cfg.shapeIndex.clamp(0, 4)]} • ${cfg.placement} (${cfg.sideAlignment})',
                        style: _font(
                          12,
                          weight: FontWeight.bold,
                          color: accent,
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: _startPreviewHighlightLoop,
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.play_circle_outline_rounded,
                          color: accent,
                          size: 19 * effectiveFontScale.clamp(0.9, 1.5),
                        ),
                      ),
                    ),
                    InkWell(
                      onTap: _onTapDismissRegularNotification,
                      borderRadius: BorderRadius.circular(12),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          color: textSecondary,
                          size: 18 * effectiveFontScale.clamp(0.9, 1.5),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: horizontalPreviewAlign,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (cfg.shapeIndex == 4) ...[
                        Container(
                          width: 2.5,
                          height: 22,
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [accent, iconColor],
                            ),
                          ),
                        ),
                        Container(
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: iconColor,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 1.2),
                          ),
                        ),
                      ],
                      InkWell(
                        onTap: _startPreviewHighlightLoop,
                        borderRadius: shapeRadius,
                        child: isInteractiveCircle
                            ? Container(
                                width: (126 * dynamicScale).clamp(108.0, 154.0),
                                height:
                                    (126 * dynamicScale).clamp(108.0, 154.0),
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: templateColor,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: accent,
                                    width: cfg.borderLineStyle == 2 ? 2.8 : 2.0,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: accent.withOpacity(0.32),
                                      blurRadius: 14,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Container(
                                  decoration: cfg.borderLineStyle == 1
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
                                        radius: previewBadgeDim * 0.5,
                                        backgroundColor: iconColor,
                                        child: Icon(
                                          previewIconData,
                                          color: previewIconInk,
                                          size: previewIconDim,
                                        ),
                                      ),
                                      const SizedBox(height: 5),
                                      Flexible(
                                        child: RichText(
                                          textAlign: TextAlign.center,
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis,
                                          text: TextSpan(
                                            style: _resolveAlertTextStyle(
                                              cfg.alertFontFamily,
                                              fontSize: previewCircleFont,
                                              color: inkColor,
                                            ),
                                            children: [
                                              if (beforePart.isNotEmpty)
                                                TextSpan(text: beforePart),
                                              if (activeWordPart.isNotEmpty)
                                                TextSpan(
                                                  text: activeWordPart,
                                                  style: TextStyle(
                                                    color: activeHighlightColor,
                                                  ),
                                                ),
                                              if (afterPart.isNotEmpty)
                                                TextSpan(text: afterPart),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            : Container(
                                constraints: BoxConstraints(
                                  maxWidth:
                                      320 * dynamicScale.clamp(0.82, 1.15),
                                ),
                                padding: EdgeInsets.symmetric(
                                  horizontal:
                                      13 * dynamicScale.clamp(0.85, 1.15),
                                  vertical:
                                      7 * dynamicScale.clamp(0.85, 1.15),
                                ),
                                decoration: BoxDecoration(
                                  color: templateColor,
                                  borderRadius: shapeRadius,
                                  border: Border.all(
                                    color: accent,
                                    width: cfg.borderLineStyle == 2
                                        ? 2.6
                                        : (cfg.borderLineStyle == 1
                                            ? 2.0
                                            : (cfg.notifDecoration ? 1.8 : 1.1)),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: accent.withOpacity(
                                        cfg.borderLineStyle == 2 ? 0.40 : 0.22,
                                      ),
                                      blurRadius:
                                          cfg.borderLineStyle == 2 ? 14 : 8,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Container(
                                      width: previewBadgeDim,
                                      height: previewBadgeDim,
                                      decoration: BoxDecoration(
                                        color: iconColor,
                                        shape: cfg.shapeIndex == 2
                                            ? BoxShape.rectangle
                                            : BoxShape.circle,
                                        borderRadius: cfg.shapeIndex == 2
                                            ? BorderRadius.circular(7)
                                            : null,
                                      ),
                                      child: Icon(
                                        previewIconData,
                                        color: previewIconInk,
                                        size: previewIconDim,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Flexible(
                                      child: RichText(
                                        textAlign: TextAlign.right,
                                        text: TextSpan(
                                          style: _resolveAlertTextStyle(
                                            cfg.alertFontFamily,
                                            fontSize: previewBodyFont,
                                            color: inkColor,
                                          ),
                                          children: [
                                            if (beforePart.isNotEmpty)
                                              TextSpan(text: beforePart),
                                            if (activeWordPart.isNotEmpty)
                                              TextSpan(
                                                text: activeWordPart,
                                                style: TextStyle(
                                                  color: activeHighlightColor,
                                                ),
                                              ),
                                            if (afterPart.isNotEmpty)
                                              TextSpan(text: afterPart),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // ==================== الإشعار الدوري والقالب والألوان ====================
          Container(
            padding: const EdgeInsets.all(14),
            decoration: _themedSectionDecoration(
              cardBg: cardBg,
              accent: accent,
              isDark: isDark,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  title: Text(
                    'تفعيل الإشعار الدوري (الأذكار)',
                    style: _font(
                      15,
                      weight: FontWeight.bold,
                      color: textPrimary,
                    ),
                  ),
                  value: cfg.notifEnabled,
                  onChanged: (v) =>
                      _updateConfig(cfg.copyWith(notifEnabled: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  secondary: Icon(Icons.volume_up_rounded, color: accent),
                  title: Text(
                    'صوت الإشعارات',
                    style: _font(
                      14,
                      weight: FontWeight.bold,
                      color: textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'تشغيل نغمة لطيفة عند ظهور إشعارات الأذكار',
                    style: _font(11.5, color: textSecondary),
                  ),
                  value: _notifSoundEnabled,
                  onChanged: (v) =>
                      _toggleNotificationAudioVibration(sound: v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  secondary: Icon(Icons.vibration_rounded, color: accent),
                  title: Text(
                    'اهتزاز الإشعارات',
                    style: _font(
                      14,
                      weight: FontWeight.bold,
                      color: textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'اهتزاز خفيف عند تنبيه الذكر والورد',
                    style: _font(11.5, color: textSecondary),
                  ),
                  value: _notifVibrationEnabled,
                  onChanged: (v) =>
                      _toggleNotificationAudioVibration(vibration: v),
                ),
                const SizedBox(height: 8),
                _labeledBox(
                  label: 'الوقت / التكرار (من 5 دقائق ومضاعفاتها)',
                  bg: fieldBg,
                  textColor: textPrimary,
                  subTextColor: textSecondary,
                  borderColor: fieldBorder,
                  fontScale: effectiveFontScale,
                  child: DropdownButton<int>(
                    value: safeInterval,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    dropdownColor: fieldBg,
                    style: _font(
                      14,
                      weight: FontWeight.bold,
                      color: textPrimary,
                    ),
                    items: _minuteMultiples
                        .map(
                          (m) => DropdownMenuItem<int>(
                            value: m,
                            child: Text('كل $m دقيقة', style: _font(14, weight: FontWeight.bold, color: textPrimary)),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        _updateConfig(cfg.copyWith(intervalMinutes: v));
                      }
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: _labeledBox(
                        label: 'شكل الإشعار (5 أشكال)',
                        bg: fieldBg,
                        textColor: textPrimary,
                        subTextColor: textSecondary,
                        borderColor: fieldBorder,
                        fontScale: effectiveFontScale,
                        child: DropdownButton<int>(
                          value: cfg.shapeIndex.clamp(0, 4),
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                          dropdownColor: fieldBg,
                          style: _font(
                            13,
                            weight: FontWeight.bold,
                            color: textPrimary,
                          ),
                          items: List.generate(
                            _fiveShapes.length,
                            (i) => DropdownMenuItem<int>(
                              value: i,
                              child: Text(_fiveShapes[i], style: _font(13, weight: FontWeight.bold, color: textPrimary)),
                            ),
                          ),
                          onChanged: (v) {
                            if (v != null) {
                              _updateConfig(cfg.copyWith(shapeIndex: v));
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: _labeledBox(
                        label: 'خطوط الإطار',
                        bg: fieldBg,
                        textColor: textPrimary,
                        subTextColor: textSecondary,
                        borderColor: fieldBorder,
                        fontScale: effectiveFontScale,
                        child: DropdownButton<int>(
                          value: cfg.borderLineStyle.clamp(0, 2),
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                          dropdownColor: fieldBg,
                          style: _font(
                            12.5,
                            weight: FontWeight.bold,
                            color: textPrimary,
                          ),
                          items: List.generate(
                            _borderLineStyles.length,
                            (i) => DropdownMenuItem<int>(
                              value: i,
                              child: Text(_borderLineStyles[i], style: _font(12.5, weight: FontWeight.bold, color: textPrimary)),
                            ),
                          ),
                          onChanged: (v) {
                            if (v != null) {
                              _updateConfig(cfg.copyWith(borderLineStyle: v));
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _labeledBox(
                        label: 'الموضع العمودي',
                        bg: fieldBg,
                        textColor: textPrimary,
                        subTextColor: textSecondary,
                        borderColor: fieldBorder,
                        fontScale: effectiveFontScale,
                        child: DropdownButton<String>(
                          value: _placementOptions.contains(cfg.placement)
                              ? cfg.placement
                              : _placementOptions.first,
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                          dropdownColor: fieldBg,
                          style: _font(
                            13,
                            weight: FontWeight.bold,
                            color: textPrimary,
                          ),
                          items: _placementOptions
                              .map(
                                (p) => DropdownMenuItem<String>(
                                  value: p,
                                  child: Text(p, style: _font(13, weight: FontWeight.bold, color: textPrimary)),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              _updateConfig(cfg.copyWith(placement: v));
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _labeledBox(
                        label: 'الموضع الجانبي',
                        bg: fieldBg,
                        textColor: textPrimary,
                        subTextColor: textSecondary,
                        borderColor: fieldBorder,
                        fontScale: effectiveFontScale,
                        child: DropdownButton<String>(
                          value: _sideOptions.contains(cfg.sideAlignment)
                              ? cfg.sideAlignment
                              : 'وسط',
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                          dropdownColor: fieldBg,
                          style: _font(
                            13,
                            weight: FontWeight.bold,
                            color: textPrimary,
                          ),
                          items: _sideOptions
                              .map(
                                (s) => DropdownMenuItem<String>(
                                  value: s,
                                  child: Text(s, style: _font(13, weight: FontWeight.bold, color: textPrimary)),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              _updateConfig(cfg.copyWith(sideAlignment: v));
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _labeledBox(
                  label: 'لون الإطار والسمة',
                  bg: fieldBg,
                  textColor: textPrimary,
                  subTextColor: textSecondary,
                  borderColor: accent.withOpacity(0.80),
                  fontScale: effectiveFontScale,
                  child: DropdownButton<String>(
                    value: _colorOptions.contains(cfg.colorName)
                        ? cfg.colorName
                        : _colorOptions.first,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    dropdownColor: fieldBg,
                    style: _font(
                      14,
                      weight: FontWeight.bold,
                      color: textPrimary,
                    ),
                    items: _colorOptions
                        .map(
                          (c) => DropdownMenuItem<String>(
                            value: c,
                            child: Row(
                              children: [
                                Container(
                                  width: 14,
                                  height: 14,
                                  decoration: BoxDecoration(
                                    color: _resolveAccentColor(c, isDark),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: textPrimary.withOpacity(0.35),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(c, style: _font(14, weight: FontWeight.bold, color: textPrimary)),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        _updateConfig(cfg.copyWith(colorName: v));
                      }
                    },
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _labeledBox(
                        label: 'شكل الأيقونة',
                        bg: fieldBg,
                        textColor: textPrimary,
                        subTextColor: textSecondary,
                        borderColor: fieldBorder,
                        fontScale: effectiveFontScale,
                        child: DropdownButton<String>(
                          value: _iconShapeOptions.contains(cfg.iconShapeName)
                              ? cfg.iconShapeName
                              : _iconShapeOptions.first,
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                          dropdownColor: fieldBg,
                          style: _font(
                            13,
                            weight: FontWeight.bold,
                            color: textPrimary,
                          ),
                          items: _iconShapeOptions
                              .map(
                                (ic) => DropdownMenuItem<String>(
                                  value: ic,
                                  child: Text(ic, style: _font(13, weight: FontWeight.bold, color: textPrimary)),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              _updateConfig(cfg.copyWith(iconShapeName: v));
                            }
                          },
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _labeledBox(
                        label: 'الخط في الإشعار',
                        bg: fieldBg,
                        textColor: textPrimary,
                        subTextColor: textSecondary,
                        borderColor: fieldBorder,
                        fontScale: effectiveFontScale,
                        child: DropdownButton<String>(
                          value: _alertFontOptions.contains(cfg.alertFontFamily)
                              ? cfg.alertFontFamily
                              : _alertFontOptions.first,
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                          dropdownColor: fieldBg,
                          style: _font(
                            13,
                            weight: FontWeight.bold,
                            color: textPrimary,
                          ),
                          items: _alertFontOptions
                              .map(
                                (f) => DropdownMenuItem<String>(
                                  value: f,
                                  child: Text(
                                    f,
                                    style: _resolveAlertTextStyle(
                                      f,
                                      fontSize: 13 * effectiveFontScale,
                                      color: textPrimary,
                                    ),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              _updateConfig(cfg.copyWith(alertFontFamily: v));
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _swatchRow(
                  label: 'لون القالب',
                  swatches: _templateSwatches,
                  selected: cfg.templateColorValue,
                  accent: accent,
                  bg: fieldBg,
                  textColor: textPrimary,
                  borderColor: fieldBorder,
                  fontScale: effectiveFontScale,
                  onPick: (c) =>
                      _updateConfig(cfg.copyWith(templateColorValue: c)),
                ),
                const SizedBox(height: 8),
                _swatchRow(
                  label: 'لون خط الإشعار',
                  swatches: _textSwatches,
                  selected: cfg.textColorValue,
                  accent: accent,
                  bg: fieldBg,
                  textColor: textPrimary,
                  borderColor: fieldBorder,
                  fontScale: effectiveFontScale,
                  onPick: (c) => _updateConfig(cfg.copyWith(textColorValue: c)),
                ),
                const SizedBox(height: 8),
                _swatchRow(
                  label: 'لون الأيقونة',
                  swatches: _iconSwatches,
                  selected: cfg.iconColorValue,
                  accent: accent,
                  bg: fieldBg,
                  textColor: textPrimary,
                  borderColor: fieldBorder,
                  fontScale: effectiveFontScale,
                  onPick: (c) => _updateConfig(cfg.copyWith(iconColorValue: c)),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  title: Text(
                    'زخرفة الإشعار',
                    style: _font(
                      14,
                      weight: FontWeight.bold,
                      color: textPrimary,
                    ),
                  ),
                  value: cfg.notifDecoration,
                  onChanged: (v) =>
                      _updateConfig(cfg.copyWith(notifDecoration: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  title: Text(
                    'التلوين التدريجي (كلمة بكلمة)',
                    style: _font(
                      14,
                      weight: FontWeight.bold,
                      color: textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    'يمر التلوين كلمة بكلمة مرة واحدة ثم يعود للونه الأصلي',
                    style: _font(
                      11.5,
                      color: textSecondary,
                    ),
                  ),
                  value: cfg.progressiveHighlightEnabled,
                  onChanged: (v) {
                    _updateConfig(
                      cfg.copyWith(progressiveHighlightEnabled: v),
                    );
                  },
                ),
                if (cfg.progressiveHighlightEnabled) ...[
                  _swatchRow(
                    label: 'لون التلوين',
                    swatches: _highlightSwatches,
                    selected: cfg.highlightColorValue,
                    accent: accent,
                    bg: fieldBg,
                    textColor: textPrimary,
                    borderColor: fieldBorder,
                    fontScale: effectiveFontScale,
                    onPick: (c) =>
                        _updateConfig(cfg.copyWith(highlightColorValue: c)),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'سرعة التلوين: ${_speedLabel(cfg.highlightSpeedMs)} (${cfg.highlightSpeedMs} ms/كلمة)',
                    style: _font(
                      13,
                      weight: FontWeight.bold,
                      color: textPrimary,
                    ),
                  ),
                  Slider(
                    activeColor: accent,
                    inactiveColor: accent.withOpacity(0.18),
                    value: cfg.highlightSpeedMs.clamp(100, 450).toDouble(),
                    min: 100,
                    max: 450,
                    divisions: 7,
                    onChanged: (v) => _updateConfig(
                      cfg.copyWith(highlightSpeedMs: v.round()),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                Text(
                  'مدة بقاء الإشعار على الشاشة: ${cfg.wirdDisplaySeconds} ثانية',
                  style: _font(
                    13.5,
                    weight: FontWeight.bold,
                    color: textPrimary,
                  ),
                ),
                Slider(
                  activeColor: accent,
                  inactiveColor: accent.withOpacity(0.18),
                  value: cfg.wirdDisplaySeconds.clamp(4, 60).toDouble(),
                  min: 4,
                  max: 60,
                  divisions: 14,
                  onChanged: (v) => _updateConfig(
                    cfg.copyWith(wirdDisplaySeconds: v.round()),
                  ),
                ),
                Text(
                  'حجم الإشعار والخط والقالب: ${(clampedScale * 100).round()}% (55% عادي - 100% مكبّر)',
                  style: _font(
                    13.5,
                    weight: FontWeight.bold,
                    color: textPrimary,
                  ),
                ),
                Slider(
                  activeColor: accent,
                  inactiveColor: accent.withOpacity(0.18),
                  value: clampedScale,
                  min: 0.55,
                  max: 1.0,
                  onChanged: (v) => _updateConfig(
                    cfg.copyWith(notifSizeScale: v.clamp(0.55, 1.0)),
                  ),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: onAccent,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(28),
                    ),
                  ),
                  onPressed: () => widget.onTriggerPrimarySimulation(
                    title: 'إشعار أذكاري • كل $safeInterval دقيقة',
                    body: safeWird,
                    isWird: false,
                    durationSeconds: cfg.wirdDisplaySeconds,
                  ),
                  icon: const Icon(Icons.remove_red_eye_rounded),
                  label: Text(
                    'محاكاة ظهور الإشعار',
                    style: _font(
                      14.5,
                      weight: FontWeight.bold,
                      color: onAccent,
                    ),
                  ),
                ),
                if (!kIsWeb &&
                    defaultTargetPlatform == TargetPlatform.android) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: textPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                      ),
                      side: BorderSide(color: accent.withOpacity(0.45)),
                    ),
                    onPressed: widget.onRequestOverlayPermission,
                    icon: Icon(Icons.layers_rounded, color: accent),
                    label: Text(
                      'صلاحية الظهور فوق التطبيقات',
                      style: _font(
                        14,
                        weight: FontWeight.bold,
                        color: textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: textPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                      ),
                      side: BorderSide(color: accent.withOpacity(0.45)),
                    ),
                    onPressed: _requestingBatteryExemption
                        ? null
                        : _requestBatteryOptimizationExemption,
                    icon: Icon(
                      _requestingBatteryExemption
                          ? Icons.hourglass_top_rounded
                          : Icons.battery_charging_full_rounded,
                      color: accent,
                    ),
                    label: Text(
                      _requestingBatteryExemption
                          ? 'جاري تجهيز استثناء البطارية...'
                          : 'استثناء البطارية (عدم تقييد الخلفية)',
                      style: _font(
                        14,
                        weight: FontWeight.bold,
                        color: textPrimary,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ==================== إشعار الورد ====================
          Container(
            padding: const EdgeInsets.all(14),
            decoration: _themedSectionDecoration(
              cardBg: cardBg,
              accent: accent,
              isDark: isDark,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'إشعار الورد اليومي (عداد دائري + لاحقاً)',
                  style: _font(
                    15,
                    weight: FontWeight.bold,
                    color: accent,
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  title: Text(
                    'تفعيل إشعار الورد اليومي في موعده',
                    style: _font(
                      13.5,
                      weight: FontWeight.w700,
                      color: textPrimary,
                    ),
                  ),
                  value: cfg.wirdAlertEnabled,
                  onChanged: (v) =>
                      _updateConfig(cfg.copyWith(wirdAlertEnabled: v)),
                ),
                const SizedBox(height: 6),
                _labeledBox(
                  label: 'العدد المختار للورد',
                  bg: fieldBg,
                  textColor: textPrimary,
                  subTextColor: textSecondary,
                  borderColor: fieldBorder,
                  fontScale: effectiveFontScale,
                  child: DropdownButton<int>(
                    value: _wirdCountOptions.contains(cfg.wirdTargetCount)
                        ? cfg.wirdTargetCount
                        : _wirdCountOptions[2],
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    dropdownColor: fieldBg,
                    style: _font(
                      14,
                      weight: FontWeight.bold,
                      color: textPrimary,
                    ),
                    items: _wirdCountOptions
                        .map(
                          (cnt) => DropdownMenuItem<int>(
                            value: cnt,
                            child: Text('$cnt مرة', style: _font(14, weight: FontWeight.bold, color: textPrimary)),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        _onChangeWirdTarget(cfg, v);
                      }
                    },
                  ),
                ),
                const SizedBox(height: 10),
                _labeledBox(
                  label: 'مهلة زر "لاحقاً" في إشعار الورد',
                  bg: fieldBg,
                  textColor: textPrimary,
                  subTextColor: textSecondary,
                  borderColor: fieldBorder,
                  fontScale: effectiveFontScale,
                  child: DropdownButton<int>(
                    value: _snoozeOptions.contains(cfg.wirdSnoozeMinutes)
                        ? cfg.wirdSnoozeMinutes
                        : 60,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    dropdownColor: fieldBg,
                    style: _font(
                      14,
                      weight: FontWeight.bold,
                      color: textPrimary,
                    ),
                    items: _snoozeOptions
                        .map(
                          (m) => DropdownMenuItem<int>(
                            value: m,
                            child: Text(
                              m == 30
                                  ? 'بعد نصف ساعة (30 دقيقة)'
                                  : 'بعد ساعة كاملة (60 دقيقة)',
                              style: _font(14, weight: FontWeight.bold, color: textPrimary),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        _updateConfig(cfg.copyWith(wirdSnoozeMinutes: v));
                      }
                    },
                  ),
                ),
                const SizedBox(height: 10),
                InkWell(
                  onTap: () => _onWirdTapDecrement(cfg),
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: fieldBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: accent.withOpacity(0.50)),
                    ),
                    child: Row(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: (36 +
                                  (cfg.wirdRemainingCount /
                                          cfg.wirdTargetCount.clamp(1, 10000)) *
                                      18)
                              .clamp(34.0, 54.0),
                          height: (36 +
                                  (cfg.wirdRemainingCount /
                                          cfg.wirdTargetCount.clamp(1, 10000)) *
                                      18)
                              .clamp(34.0, 54.0),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent.withOpacity(0.18),
                            border: Border.all(color: accent, width: 1.8),
                          ),
                          child: Text(
                            '${cfg.wirdRemainingCount}',
                            style: _font(
                              13,
                              weight: FontWeight.bold,
                              color: accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'المتبقي في الورد: ${cfg.wirdRemainingCount} / ${cfg.wirdTargetCount}',
                                style: _font(
                                  14,
                                  weight: FontWeight.bold,
                                  color: textPrimary,
                                ),
                              ),
                              Text(
                                'انقر للتسبيح (-1) وتصغير الدائرة',
                                style: _font(
                                  11.5,
                                  color: textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'إعادة ضبط العدد',
                          onPressed: () => _onResetWirdCount(cfg),
                          icon: Icon(Icons.refresh_rounded, color: accent),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: textPrimary,
                    side: BorderSide(color: accent.withOpacity(0.45)),
                  ),
                  onPressed: () => _pickTime(
                    initial: cfg.wirdStartTime,
                    onPicked: (t) =>
                        _updateConfig(cfg.copyWith(wirdStartTime: t)),
                  ),
                  icon: Icon(Icons.schedule_rounded, color: accent, size: 18),
                  label: Text(
                    'موعد ظهور الورد يوميًا: ${_formatClock12(cfg.wirdStartTime)}',
                    style: _font(13.5, weight: FontWeight.bold, color: textPrimary),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'مهلة بقاء الورد عند ظهوره: ${cfg.wirdDisplaySeconds} ثانية',
                  style: _font(
                    13,
                    weight: FontWeight.bold,
                    color: textPrimary,
                  ),
                ),
                Slider(
                  activeColor: accent,
                  inactiveColor: accent.withOpacity(0.18),
                  value: cfg.wirdDisplaySeconds.clamp(5, 60).toDouble(),
                  min: 5,
                  max: 60,
                  divisions: 11,
                  onChanged: (v) => _updateConfig(
                    cfg.copyWith(wirdDisplaySeconds: v.round()),
                  ),
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'اختر ورد اليوم أو أضف ورداً من عندك:',
                      style: _font(
                        12.5,
                        weight: FontWeight.bold,
                        color: textSecondary,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _openAddCustomWirdDialog,
                      icon: Icon(Icons.add_circle_outline,
                          color: accent, size: 18),
                      label: Text(
                        'إضافة ورد',
                        style: _font(
                          13,
                          weight: FontWeight.bold,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
                _labeledBox(
                  label: 'الورد المختار',
                  bg: fieldBg,
                  textColor: textPrimary,
                  subTextColor: textSecondary,
                  borderColor: fieldBorder,
                  fontScale: effectiveFontScale,
                  child: DropdownButton<String>(
                    value: safeWird,
                    isExpanded: true,
                    underline: const SizedBox.shrink(),
                    dropdownColor: fieldBg,
                    style: _font(
                      13,
                      color: textPrimary,
                    ),
                    items: allWirds
                        .map(
                          (w) => DropdownMenuItem<String>(
                            value: w,
                            child: Text(
                              w,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _font(13, color: textPrimary),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        _updateConfig(cfg.copyWith(selectedWirdText: v));
                      }
                    },
                  ),
                ),
                const SizedBox(height: 10),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  collapsedIconColor: accent,
                  iconColor: accent,
                  title: Text(
                    'ترتيب أوراد اليوم (${allWirds.length})',
                    style: _font(
                      13,
                      weight: FontWeight.bold,
                      color: textSecondary,
                    ),
                  ),
                  children: [
                    for (int i = 0; i < allWirds.length; i++)
                      Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: fieldBg,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: accent.withOpacity(0.22)),
                        ),
                        child: Row(
                          children: [
                            Text(
                              '${i + 1}. ',
                              style: _font(
                                12,
                                weight: FontWeight.bold,
                                color: accent,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                allWirds[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: _font(
                                  12,
                                  color: textPrimary,
                                ),
                              ),
                            ),
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              icon: Icon(
                                Icons.arrow_upward_rounded,
                                size: 17,
                                color: i > 0
                                    ? accent
                                    : textSecondary.withOpacity(0.3),
                              ),
                              onPressed: i > 0
                                  ? () {
                                      final nextOrder =
                                          List<String>.from(allWirds);
                                      final item = nextOrder.removeAt(i);
                                      nextOrder.insert(i - 1, item);
                                      _updateConfig(
                                        cfg.copyWith(wirdOrder: nextOrder),
                                      );
                                    }
                                  : null,
                            ),
                            IconButton(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 28,
                                minHeight: 28,
                              ),
                              icon: Icon(
                                Icons.arrow_downward_rounded,
                                size: 17,
                                color: i < allWirds.length - 1
                                    ? accent
                                    : textSecondary.withOpacity(0.3),
                              ),
                              onPressed: i < allWirds.length - 1
                                  ? () {
                                      final nextOrder =
                                          List<String>.from(allWirds);
                                      final item = nextOrder.removeAt(i);
                                      nextOrder.insert(i + 1, item);
                                      _updateConfig(
                                        cfg.copyWith(wirdOrder: nextOrder),
                                      );
                                    }
                                  : null,
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: accent,
                    foregroundColor: onAccent,
                    padding: const EdgeInsets.symmetric(vertical: 11),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  onPressed: () => widget.onTriggerPrimarySimulation(
                    title:
                        'الورد • متبقي ${cfg.wirdRemainingCount} من ${cfg.wirdTargetCount}',
                    body: safeWird,
                    isWird: true,
                    durationSeconds: cfg.wirdDisplaySeconds,
                  ),
                  icon: const Icon(Icons.auto_awesome_rounded),
                  label: Text(
                    'محاكاة إشعار الورد الآن',
                    style: _font(
                      14,
                      weight: FontWeight.bold,
                      color: onAccent,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // ==================== التحكم بالأذان ====================
          Container(
            padding: const EdgeInsets.all(14),
            decoration: _themedSectionDecoration(
              cardBg: cardBg,
              accent: accent,
              isDark: isDark,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'الأذان ومكان الاستماع والمحاكاة',
                  style: _font(
                    15,
                    weight: FontWeight.bold,
                    color: textPrimary,
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  title: Text(
                    'تفعيل الأذان',
                    style: _font(
                      14,
                      weight: FontWeight.bold,
                      color: textPrimary,
                    ),
                  ),
                  value: _adhanEnabled,
                  onChanged: (v) async {
                    await AdhanNotificationController.setMasterEnabled(v);
                    if (mounted) setState(() => _adhanEnabled = v);
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  title: Text(
                    'تشغيل صوت الأذان من ملف الأوديو',
                    style: _font(
                      14,
                      weight: FontWeight.bold,
                      color: textPrimary,
                    ),
                  ),
                  value: _adhanAudioEnabled,
                  onChanged: (v) async {
                    await AdhanNotificationController.setAdhanAudioEnabled(v);
                    if (mounted) setState(() => _adhanAudioEnabled = v);
                  },
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withOpacity(0.10),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: accent.withOpacity(0.32)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.gps_fixed_rounded, size: 17, color: accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'لضبط مواقيت الأذان بدقة، فعّل خدمة الموقع (GPS) وحدّث المواقيت من تبويب اليوم، ويمكنك تغيير أوقات أذكار الصباح والمساء من الإعدادات.',
                          style: _font(
                            11.5,
                            color: textSecondary,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: fieldBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: accent.withOpacity(0.50)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: accent.withOpacity(0.18),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(Icons.mosque_rounded, color: accent),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'الموعد القادم: ${nextPrayer.$1}',
                              style: _font(
                                14,
                                weight: FontWeight.bold,
                                color: textPrimary,
                              ),
                            ),
                            Text(
                              'الوقت: ${_formatClock12(nextPrayer.$2)} • ${nextPrayer.$3}',
                              style: _font(
                                12,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: AdhanAudioRegistry.fivePrayers.map((p) {
                    final activePrayer = !_disabledPrayers.contains(p);
                    return FilterChip(
                      label: Text(
                        p,
                        style: _font(
                          12.5,
                          weight: FontWeight.bold,
                          color: activePrayer ? onAccent : textSecondary,
                        ),
                      ),
                      selected: activePrayer,
                      selectedColor: accent,
                      backgroundColor: fieldBg,
                      onSelected: (sel) async {
                        await AdhanNotificationController.setPrayerEnabled(
                          p,
                          sel,
                        );
                        final d = await AdhanNotificationController
                            .getDisabledPrayers();
                        if (mounted) setState(() => _disabledPrayers = d);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: fieldBg,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: accent.withOpacity(0.28)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            _playingAdhanAudio
                                ? Icons.graphic_eq_rounded
                                : Icons.audiotrack_rounded,
                            color: accent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _playingAdhanAudio
                                  ? 'يشتغل الآن: $_activeAdhanSourceLabel'
                                  : 'ملف الأذان: $_activeAdhanSourceLabel',
                              style: _font(
                                12,
                                color: textPrimary,
                              ),
                            ),
                          ),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _playingAdhanAudio
                                  ? Colors.red.shade700
                                  : accent,
                              foregroundColor: _playingAdhanAudio
                                  ? Colors.white
                                  : onAccent,
                            ),
                            onPressed: () =>
                                _toggleAdhanAudioFromAssets(simulateAlert: false),
                            icon: Icon(
                              _playingAdhanAudio
                                  ? Icons.stop_rounded
                                  : Icons.play_arrow_rounded,
                            ),
                            label: Text(
                              _playingAdhanAudio ? 'إيقاف' : 'تشغيل',
                              style: _font(
                                12.5,
                                weight: FontWeight.bold,
                                color: _playingAdhanAudio ? Colors.white : onAccent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: accent,
                          side: BorderSide(color: accent.withOpacity(0.55)),
                        ),
                        onPressed: () =>
                            _toggleAdhanAudioFromAssets(simulateAlert: true),
                        icon: const Icon(Icons.notifications_active_rounded),
                        label: Text(
                          'محاكاة تشغيل الأذان (${nextPrayer.$1})',
                          style: _font(
                            13,
                            weight: FontWeight.bold,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _buildEffectsAndSchedulesCard(
            cardBg: cardBg,
            accent: accent,
            isDark: isDark,
            textPrimary: textPrimary,
            subText: textSecondary,
            onAccent: onAccent,
          ),
        ],
      ),
    );
  }

  static const List<Map<String, Object>> _tapEffectOptions = <Map<String, Object>>[
    {'key': 'auto', 'label': 'تلقائي حسب الذكر', 'icon': Icons.auto_awesome_rounded},
    {'key': 'coins', 'label': 'القطع الذهبية', 'icon': Icons.monetization_on_rounded},
    {'key': 'stars', 'label': 'نجوم النور', 'icon': Icons.star_rounded},
    {'key': 'crescents', 'label': 'أهلة الهداية', 'icon': Icons.nightlight_round},
    {'key': 'tasbih', 'label': 'لآلئ المسبحة', 'icon': Icons.grain_rounded},
    {'key': 'dust', 'label': 'غبار الذهب', 'icon': Icons.blur_on_rounded},
    {'key': 'petals', 'label': 'أزهار وريحان', 'icon': Icons.spa_rounded},
    {'key': 'halos', 'label': 'هالات النور', 'icon': Icons.radio_button_unchecked_rounded},
    {'key': 'plus_one', 'label': 'شارات +1', 'icon': Icons.exposure_plus_1_rounded},
  ];

  static const List<Map<String, Object>> _entranceEffectOptions = <Map<String, Object>>[
    {'key': 'none', 'label': 'عادي (متوقف)', 'icon': Icons.block_rounded},
    {'key': 'bounce', 'label': 'ارتداد كالكرة', 'icon': Icons.sports_basketball_rounded},
    {'key': 'slide_side', 'label': 'انزلاق جانبي', 'icon': Icons.swipe_left_rounded},
    {'key': 'zoom_soft', 'label': 'تكبير ناعم', 'icon': Icons.zoom_in_rounded},
    {'key': 'rise_calm', 'label': 'صعود هادئ', 'icon': Icons.arrow_upward_rounded},
    {'key': 'swing_gentle', 'label': 'تأرجح لطيف', 'icon': Icons.waves_rounded},
  ];

  bool _isSalawatText(String text) {
    final t = text.trim();
    return t.contains('صلّ') ||
        t.contains('صل على') ||
        t.contains('صل وسلم') ||
        t.contains('صلى الله') ||
        t.contains('النبي') ||
        t.contains('رسول الله');
  }

  Future<void> _saveEffectsAndExtraPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('serenityMotionEnabled', _serenityMotionEnabled);
    await prefs.setBool('serenityHapticEnabled', _serenityHapticEnabled);
    await prefs.setString('dhikrTapEffectStyle', _dhikrTapEffectStyle);
    await prefs.setString('dhikrEntranceStyle', _dhikrEntranceStyle);
    await prefs.setBool('fridayKahfEnabled', _fridayKahfEnabled);
    await prefs.setInt('fridayKahfHour', _fridayKahfTime.hour);
    await prefs.setInt('fridayKahfMinute', _fridayKahfTime.minute);
    await prefs.setBool('fridaySalawatEnabled', _fridaySalawatEnabled);
    await prefs.setInt('fridaySalawatHour', _fridaySalawatTime.hour);
    await prefs.setInt('fridaySalawatMinute', _fridaySalawatTime.minute);
    await prefs.setBool('qiyamEnabled', _qiyamEnabled);
    await prefs.setInt('qiyamHour', _qiyamTime.hour);
    await prefs.setInt('qiyamMinute', _qiyamTime.minute);
    NotificationService.scheduleRescheduleDebounced(force: true);
  }

  String _formatExtraArabicTime(TimeOfDay t) {
    final bool isPm = t.hour >= 12;
    final int h12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
    final String mm = t.minute.toString().padLeft(2, '0');
    return '$h12:$mm ${isPm ? "م" : "ص"}';
  }

  Future<void> _pickExtraScheduleTime({
    required TimeOfDay current,
    required ValueChanged<TimeOfDay> onPicked,
  }) async {
    final picked = await showTimePicker(context: context, initialTime: current);
    if (picked == null || !mounted) return;
    setState(() => onPicked(picked));
    await _saveEffectsAndExtraPrefs();
  }

  IconData _previewIconForShapeName(String name) {
    switch (name) {
      case 'نجمة':
        return Icons.star_rounded;
      case 'مسبحة':
        return Icons.grain_rounded;
      case 'جرس':
        return Icons.notifications_rounded;
      case 'مسجد':
        return Icons.mosque_rounded;
      default:
        return Icons.nightlight_round;
    }
  }

  Widget _buildStyledPreviewShapeCard({
    required String text,
    required NotificationConfigState cfg,
    required Color accent,
    required bool isDark,
  }) {
    final Color surf = Color(cfg.templateColorValue);
    final Color ink = Color(cfg.textColorValue);
    final Color iconBg = Color(cfg.iconColorValue);
    final Color iconInk =
        iconBg.computeLuminance() > 0.55 ? const Color(0xFF0F172A) : Colors.white;
    final int idx = cfg.shapeIndex.clamp(0, 4);
    final Color softGoldBorder = const Color(0xFFD4AF37).withOpacity(isDark ? 0.48 : 0.62);
    final Color softShadow =
        isDark ? Colors.black.withOpacity(0.32) : const Color(0xFFD4AF37).withOpacity(0.18);
    final double borderW = cfg.borderLineStyle == 2
        ? 2.2
        : (cfg.borderLineStyle == 1 ? 1.8 : 1.2);
    final BorderRadius radius = switch (idx) {
      0 => BorderRadius.circular(999),
      1 => BorderRadius.circular(18),
      2 => BorderRadius.circular(10),
      3 => BorderRadius.circular(999),
      _ => BorderRadius.circular(20),
    };
    final TextStyle textStyle = AppTheme.resolveFontStyle(
      cfg.alertFontFamily,
      fontSize: idx == 3 ? 13.5 : 15.0,
      fontWeight: FontWeight.bold,
      color: ink,
      height: 1.45,
    );
    final Widget iconWidget = Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: iconBg,
        shape: idx == 2 ? BoxShape.rectangle : BoxShape.circle,
        borderRadius: idx == 2 ? BorderRadius.circular(8) : null,
      ),
      child: Icon(_previewIconForShapeName(cfg.iconShapeName), size: 17, color: iconInk),
    );

    if (idx == 3) {
      return Container(
        width: 158,
        height: 158,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: surf,
          shape: BoxShape.circle,
          border: Border.all(color: isDark ? accent : softGoldBorder, width: borderW),
          boxShadow: [BoxShadow(color: softShadow, blurRadius: 12, offset: const Offset(0, 3))],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            iconWidget,
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center, maxLines: 4, overflow: TextOverflow.ellipsis, style: textStyle),
          ],
        ),
      );
    }

    final Widget baseCard = Container(
      constraints: const BoxConstraints(maxWidth: 275),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: surf,
        borderRadius: radius,
        border: Border.all(color: isDark ? accent : softGoldBorder, width: borderW),
        boxShadow: [BoxShadow(color: softShadow, blurRadius: 12, offset: const Offset(0, 3))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          iconWidget,
          const SizedBox(width: 10),
          Flexible(
            child: Text(text, textAlign: TextAlign.right, maxLines: 3, overflow: TextOverflow.ellipsis, style: textStyle),
          ),
        ],
      ),
    );

    if (idx == 4) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 8, height: 4, decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(99))),
          Container(
            width: 2.2,
            height: 20,
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [accent, iconBg]),
            ),
          ),
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.1)),
          ),
          baseCard,
        ],
      );
    }
    return baseCard;
  }

  Widget _applyPreviewEntrance({
    required Widget child,
    required String style,
    required int tick,
  }) {
    if (style == 'none') return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey('ent_${style}_$tick'),
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: Duration(milliseconds: style == 'swing_gentle' ? 1100 : (style == 'bounce' ? 580 : 420)),
      curve: style == 'bounce' ? Curves.bounceOut : Curves.easeOutCubic,
      builder: (context, t, inner) {
        switch (style) {
          case 'bounce':
            return Opacity(opacity: t.clamp(0.0, 1.0), child: Transform.translate(offset: Offset(0, -48.0 * (1.0 - t)), child: inner));
          case 'slide_side':
            return Opacity(opacity: t.clamp(0.0, 1.0), child: Transform.translate(offset: Offset(90.0 * (1.0 - t), 0), child: inner));
          case 'zoom_soft':
            return Opacity(opacity: t.clamp(0.0, 1.0), child: Transform.scale(scale: 0.80 + 0.20 * t, child: inner));
          case 'rise_calm':
            return Opacity(opacity: t.clamp(0.0, 1.0), child: Transform.translate(offset: Offset(0, 34.0 * (1.0 - t)), child: inner));
          case 'swing_gentle':
            final angle = math.sin(t * math.pi * 3.5) * (1.0 - t) * 0.065;
            return Transform.rotate(angle: angle, alignment: Alignment.topCenter, child: inner);
          default:
            return inner ?? child;
        }
      },
      child: child,
    );
  }

  Future<void> _showIsolatedEffectsPreviewDialog({String? overrideTapStyle, String? overrideEntranceStyle}) async {
    const List<String> samples = <String>[
      'اللهم صلّ وسلّم وبارك على نبينا محمد ﷺ',
      'سبحان الله وبحمده، سبحان الله العظيم',
      'أستغفر الله العظيم وأتوب إليه',
      'حسبنا الله ونعم الوكيل',
      'رضيت بالله رباً، وبالإسلام ديناً، وبمحمد ﷺ نبياً',
    ];
    int idx = 0;
    bool isAnimating = false;
    int burstKey = 0;
    int entranceTick = 0;
    final NotificationConfigState cfg = widget.config;
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = _resolveAccentColor(cfg.colorName, isDark);
    final String activeTapStyle = overrideTapStyle ?? _dhikrTapEffectStyle;
    final String activeEntrance = overrideEntranceStyle ?? _dhikrEntranceStyle;

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withOpacity(0.28),
      builder: (dlgCtx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            final String text = samples[idx % samples.length];
            final bool salawat = _isSalawatText(text);

            void triggerBurst() {
              if (isAnimating) return;
              if (_serenityHapticEnabled) {
                HapticFeedback.mediumImpact(); // تأكيد ملموس VIBRATE-1
              }
              setDlgState(() {
                isAnimating = true;
                burstKey++;
              });
            }

            return Directionality(
              textDirection: TextDirection.rtl,
              child: Dialog(
                backgroundColor: Colors.transparent,
                elevation: 0,
                insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: BackdropFilter(
                    filter: ui.ImageFilter.blur(sigmaX: 7, sigmaY: 7),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
                      decoration: BoxDecoration(
                        color: isDark
                            ? const Color(0xFF0F172A).withOpacity(0.78)
                            : Colors.white.withOpacity(0.84),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: const Color(0xFFD4AF37).withOpacity(isDark ? 0.45 : 0.62),
                          width: 1.4,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: isDark
                                ? Colors.black.withOpacity(0.28)
                                : const Color(0xFFD4AF37).withOpacity(0.14),
                            blurRadius: 18,
                            offset: const Offset(0, 6),
                          ),
                        ],
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            salawat ? 'معاينة معزولة • الصلاة على النبي (1 ← 10)' : 'معاينة معزولة على شكل إشعارك',
                            style: _font(12.5, weight: FontWeight.bold, color: isDark ? Colors.white : const Color(0xFF1E293B)),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 215,
                            width: double.infinity,
                            child: Stack(
                              alignment: Alignment.center,
                              children: [
                                if (!isAnimating)
                                  GestureDetector(
                                    onTap: triggerBurst,
                                    child: _applyPreviewEntrance(
                                      style: activeEntrance,
                                      tick: entranceTick,
                                      child: _buildStyledPreviewShapeCard(
                                        text: text,
                                        cfg: cfg,
                                        accent: accent,
                                        isDark: isDark,
                                      ),
                                    ),
                                  )
                                else
                                  _DhikrEffectBurstWidget(
                                    key: ValueKey('dlg_burst_$burstKey'),
                                    styleKey: activeTapStyle,
                                    isSalawat: salawat,
                                    width: 260,
                                    height: 205,
                                    onCompleted: () {
                                      if (!dlgCtx.mounted) return;
                                      setDlgState(() {
                                        isAnimating = false;
                                        idx = (idx + 1) % samples.length;
                                        entranceTick++;
                                      });
                                    },
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          // تعطيل الأزرار الخلفية أثناء تشغيل الحركة لمنع التداخل البصري
                          IgnorePointer(
                            ignoring: isAnimating,
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 180),
                              opacity: isAnimating ? 0.42 : 1.0,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: accent,
                                      foregroundColor: Colors.white,
                                      elevation: 0,
                                    ),
                                    onPressed: isAnimating ? null : triggerBurst,
                                    child: Text(
                                      salawat ? 'معاينة ×10' : 'تشغيل النقر',
                                      style: _font(12, weight: FontWeight.bold, color: Colors.white),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton(
                                    onPressed: isAnimating
                                        ? null
                                        : () {
                                            setDlgState(() {
                                              idx = (idx + 1) % samples.length;
                                              entranceTick++;
                                            });
                                          },
                                    child: Text('الذكر التالي', style: _font(12, weight: FontWeight.bold, color: isDark ? Colors.white : const Color(0xFF334155))),
                                  ),
                                  const SizedBox(width: 8),
                                  TextButton(
                                    onPressed: isAnimating ? null : () => Navigator.of(dlgCtx).pop(),
                                    child: Text('إغلاق', style: _font(12, weight: FontWeight.bold, color: isDark ? Colors.white70 : const Color(0xFF64748B))),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildEffectsAndSchedulesCard({
    required Color cardBg,
    required Color accent,
    required bool isDark,
    required Color textPrimary,
    required Color subText,
    required Color onAccent,
  }) {
    final Color goldSoft = const Color(0xFFD4AF37).withOpacity(isDark ? 0.42 : 0.55);
    final Color softBoxBg =
        isDark ? Colors.white.withOpacity(0.05) : Colors.black.withOpacity(0.028);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: goldSoft, width: 1.3),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withOpacity(0.22)
                : const Color(0xFFD4AF37).withOpacity(0.11),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome_rounded, color: accent, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'تأثيرات الظهور والنقر وتذكيرات الجمعة والقيام',
                  style: _font(14.5, weight: FontWeight.bold, color: textPrimary),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'متوقفة افتراضياً — فعّل ما يعجبك فقط، وتُسجّل الصلاة على النبي ﷺ كصلاة واحدة مع أثر بصري ×10 تلقائياً فوق أي شكل.',
            style: _font(11.5, color: subText, height: 1.4),
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeColor: accent,
            title: Text('تفعيل تأثير النقر فوق الإشعار', style: _font(13.5, weight: FontWeight.bold, color: textPrimary)),
            subtitle: Text('عند النقر يختفي الإشعار ويظهر الأثر الذي اخترته بالأسفل.', style: _font(11.5, color: subText)),
            value: _serenityMotionEnabled,
            onChanged: (val) async {
              setState(() => _serenityMotionEnabled = val);
              await _saveEffectsAndExtraPrefs();
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            activeColor: accent,
            title: Text('تأكيد لمسي خفيف (VIBRATE-1)', style: _font(13.5, weight: FontWeight.bold, color: textPrimary)),
            subtitle: Text('ذبذبة قصيرة جداً (~190ms) تعطي إحساس إتمام ملموس.', style: _font(11.5, color: subText)),
            value: _serenityHapticEnabled,
            onChanged: (val) async {
              setState(() => _serenityHapticEnabled = val);
              await _saveEffectsAndExtraPrefs();
            },
          ),
          const SizedBox(height: 8),
          Text('شكل تأثير النقر (9 خيارات):', style: _font(13, weight: FontWeight.bold, color: textPrimary)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.18,
            children: _tapEffectOptions.map((opt) {
              final String key = opt['key'] as String;
              final String label = opt['label'] as String;
              final IconData icon = opt['icon'] as IconData;
              final bool selected = _dhikrTapEffectStyle == key;
              return InkWell(
                borderRadius: BorderRadius.circular(13),
                onTap: () async {
                  setState(() => _dhikrTapEffectStyle = key);
                  await _saveEffectsAndExtraPrefs();
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  decoration: BoxDecoration(
                    color: selected ? accent.withOpacity(isDark ? 0.22 : 0.12) : softBoxBg,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: selected ? const Color(0xFFD4AF37) : (isDark ? Colors.white12 : Colors.black12),
                      width: selected ? 1.8 : 1.0,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 22, color: selected ? const Color(0xFFD4AF37) : accent),
                      const SizedBox(height: 5),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _font(10.8, weight: selected ? FontWeight.bold : FontWeight.normal, color: textPrimary, height: 1.15),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          Text('حركة ظهور الإشعار (منفصلة عن النقر):', style: _font(13, weight: FontWeight.bold, color: textPrimary)),
          const SizedBox(height: 8),
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            childAspectRatio: 1.25,
            children: _entranceEffectOptions.map((opt) {
              final String key = opt['key'] as String;
              final String label = opt['label'] as String;
              final IconData icon = opt['icon'] as IconData;
              final bool selected = _dhikrEntranceStyle == key;
              return InkWell(
                borderRadius: BorderRadius.circular(13),
                onTap: () async {
                  setState(() => _dhikrEntranceStyle = key);
                  await _saveEffectsAndExtraPrefs();
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  decoration: BoxDecoration(
                    color: selected ? accent.withOpacity(isDark ? 0.22 : 0.12) : softBoxBg,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: selected ? const Color(0xFFD4AF37) : (isDark ? Colors.white12 : Colors.black12),
                      width: selected ? 1.8 : 1.0,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 20, color: selected ? const Color(0xFFD4AF37) : accent),
                      const SizedBox(height: 4),
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: _font(10.8, weight: selected ? FontWeight.bold : FontWeight.normal, color: textPrimary, height: 1.15),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: accent,
              foregroundColor: onAccent,
              elevation: 0,
              padding: const EdgeInsets.symmetric(vertical: 11),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => _showIsolatedEffectsPreviewDialog(),
            icon: Icon(Icons.play_arrow_rounded, size: 20, color: onAccent),
            label: Text('معاينة سريعة فوق البطاقة', style: _font(13, weight: FontWeight.bold, color: onAccent)),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: softBoxBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: goldSoft.withOpacity(0.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  title: Text('ورد الجمعة • سورة الكهف', style: _font(13.5, weight: FontWeight.bold, color: textPrimary)),
                  subtitle: Text('الوقت الافتراضي 8:00 ص — اختر الوقت الذي يناسبك.', style: _font(11.5, color: subText)),
                  value: _fridayKahfEnabled,
                  onChanged: (val) async {
                    setState(() => _fridayKahfEnabled = val);
                    await _saveEffectsAndExtraPrefs();
                  },
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: _fridayKahfEnabled ? () => _pickExtraScheduleTime(current: _fridayKahfTime, onPicked: (t) => _fridayKahfTime = t) : null,
                    icon: Icon(Icons.schedule_rounded, size: 17, color: accent),
                    label: Text('وقت العرض: ${_formatExtraArabicTime(_fridayKahfTime)}', style: _font(12.5, weight: FontWeight.bold, color: textPrimary)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: softBoxBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: goldSoft.withOpacity(0.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  title: Text('ساعة الجمعة • الصلاة على النبي ﷺ', style: _font(13.5, weight: FontWeight.bold, color: textPrimary)),
                  subtitle: Text('تذكير عند بداية الوقت (الافتراضي 4:00 م) + تذكير لطيف قبل المغرب بـ 25 دقيقة.', style: _font(11.5, color: subText, height: 1.35)),
                  value: _fridaySalawatEnabled,
                  onChanged: (val) async {
                    setState(() => _fridaySalawatEnabled = val);
                    await _saveEffectsAndExtraPrefs();
                  },
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: _fridaySalawatEnabled ? () => _pickExtraScheduleTime(current: _fridaySalawatTime, onPicked: (t) => _fridaySalawatTime = t) : null,
                    icon: Icon(Icons.schedule_rounded, size: 17, color: accent),
                    label: Text('وقت البداية: ${_formatExtraArabicTime(_fridaySalawatTime)}', style: _font(12.5, weight: FontWeight.bold, color: textPrimary)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: softBoxBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: goldSoft.withOpacity(0.5)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  activeColor: accent,
                  title: Text('تذكير قيام الليل اليومي (صامت)', style: _font(13.5, weight: FontWeight.bold, color: textPrimary)),
                  subtitle: Text('إشعار صامت في القائمة المنسدلة + عائم بنفس شكل بطاقتك إذا كان الهاتف بيدك.', style: _font(11.5, color: subText, height: 1.35)),
                  value: _qiyamEnabled,
                  onChanged: (val) async {
                    setState(() => _qiyamEnabled = val);
                    await _saveEffectsAndExtraPrefs();
                  },
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    onPressed: _qiyamEnabled ? () => _pickExtraScheduleTime(current: _qiyamTime, onPicked: (t) => _qiyamTime = t) : null,
                    icon: Icon(Icons.nights_stay_rounded, size: 17, color: accent),
                    label: Text('وقت التذكير: ${_formatExtraArabicTime(_qiyamTime)}', style: _font(12.5, weight: FontWeight.bold, color: textPrimary)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _labeledBox({
    required String label,
    required Color bg,
    required Color textColor,
    required Color subTextColor,
    required Color borderColor,
    required double fontScale,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 1.2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: AppTheme.resolveFontStyle(
              widget.fontFamily,
              fontSize: 11.5 * fontScale,
              color: subTextColor,
            ),
          ),
          child,
        ],
      ),
    );
  }

  Widget _swatchRow({
    required String label,
    required List<int> swatches,
    required int selected,
    required Color accent,
    required Color bg,
    required Color textColor,
    required Color borderColor,
    required double fontScale,
    required ValueChanged<int> onPick,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        children: [
          Text(
            label,
            style: AppTheme.resolveFontStyle(
              widget.fontFamily,
              fontSize: 12.5 * fontScale,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const Spacer(),
          for (final hex in swatches) ...[
            GestureDetector(
              onTap: () => onPick(hex),
              child: Container(
                width: 24,
                height: 24,
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(
                  color: hex == 0 ? Colors.transparent : Color(hex),
                  gradient: hex == 0
                      ? const LinearGradient(
                          colors: [
                            Color(0xFFE11D48),
                            Color(0xFF0D9488),
                            Color(0xFFD97706),
                          ],
                        )
                      : null,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected == hex ? accent : textColor.withOpacity(0.35),
                    width: selected == hex ? 2.4 : 1.0,
                  ),
                ),
                child: selected == hex
                    ? Icon(
                        Icons.check,
                        size: 13,
                        color: hex != 0 && Color(hex).computeLuminance() > 0.5
                            ? Colors.black
                            : Colors.white,
                      )
                    : null,
              ),
            ),
          ],
        ],
      ),
    );
  }
}


class _DhikrEffectBurstWidget extends StatefulWidget {
  final String styleKey;
  final bool isSalawat;
  final double width;
  final double height;
  final VoidCallback? onCompleted;

  const _DhikrEffectBurstWidget({
    super.key,
    required this.styleKey,
    required this.isSalawat,
    this.width = 240,
    this.height = 200,
    this.onCompleted,
  });

  @override
  State<_DhikrEffectBurstWidget> createState() => _DhikrEffectBurstWidgetState();
}

class _DhikrEffectBurstWidgetState extends State<_DhikrEffectBurstWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.isSalawat ? 1150 : 1020),
    )..addStatusListener((st) {
        if (st == AnimationStatus.completed) {
          widget.onCompleted?.call();
        }
      });
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: SizedBox(
        width: widget.width,
        height: widget.height,
        child: AnimatedBuilder(
          animation: _ctrl,
          builder: (context, _) => CustomPaint(
            painter: _DhikrEffectBurstPainter(
              progress: Curves.easeOut.transform(_ctrl.value),
              styleKey: widget.styleKey,
              isSalawat: widget.isSalawat,
            ),
          ),
        ),
      ),
    );
  }
}

class _DhikrEffectBurstPainter extends CustomPainter {
  final double progress;
  final String styleKey;
  final bool isSalawat;

  static const List<double> _fanAngles = <double>[
    -1.57, -1.28, -1.86, -0.98, -2.16,
    -0.68, -2.46, -1.42, -1.72, -1.12,
  ];
  static const List<double> _fanSpeeds = <double>[
    1.00, 0.90, 0.92, 0.84, 0.86,
    0.76, 0.78, 0.68, 0.72, 0.80,
  ];

  const _DhikrEffectBurstPainter({
    required this.progress,
    required this.styleKey,
    required this.isSalawat,
  });

  void _drawStar(Canvas canvas, Offset c, double outerR, int points, Color col, double op) {
    if (op <= 0.02 || outerR <= 0.5) return;
    final double innerR = outerR * (points >= 8 ? 0.42 : 0.30);
    final Path path = Path();
    final int total = points * 2;
    for (int i = 0; i < total; i++) {
      final double r = i.isEven ? outerR : innerR;
      final double ang = i * (math.pi / points) - (math.pi / 2.0);
      final Offset p = Offset(c.dx + math.cos(ang) * r, c.dy + math.sin(ang) * r);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        path.lineTo(p.dx, p.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = col.withOpacity(op.clamp(0.0, 1.0)));
  }

  void _drawCoin(Canvas canvas, Offset c, double r, double spin, double op) {
    final double a = op.clamp(0.0, 1.0);
    if (a <= 0.02 || r <= 1.0) return;
    final double scaleX = math.cos(spin).abs().clamp(0.18, 1.0);
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.drawCircle(
      Offset.zero,
      r * 1.75,
      Paint()
        ..shader = RadialGradient(
          colors: [const Color(0xFFFDE047).withOpacity(0.36 * a), const Color(0xFFFDE047).withOpacity(0)],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: r * 1.75)),
    );
    canvas.scale(scaleX, 1.0);
    canvas.drawCircle(
      Offset.zero,
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFFFEF08A).withOpacity(a),
            const Color(0xFFF59E0B).withOpacity(a),
            const Color(0xFFB45309).withOpacity(a),
          ],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: r)),
    );
    final double innerR = r * 0.76;
    canvas.drawCircle(
      Offset.zero,
      innerR,
      Paint()
        ..shader = RadialGradient(
          colors: [const Color(0xFFFEF9C3).withOpacity(a), const Color(0xFFF59E0B).withOpacity(a)],
        ).createShader(Rect.fromCircle(center: Offset.zero, radius: innerR)),
    );
    _drawStar(canvas, Offset.zero, innerR * 0.50, 4, const Color(0xFFFEF08A), 0.9 * a);
    canvas.restore();
  }

  void _drawCrescent(Canvas canvas, Offset c, double r, double op) {
    final double a = op.clamp(0.0, 1.0);
    if (a <= 0.02 || r <= 1.0) return;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-0.38);
    final Path outer = Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r));
    final Path cut = Path()..addOval(Rect.fromCircle(center: Offset(r * 0.36, -r * 0.14), radius: r * 0.80));
    final Path moon = Path.combine(PathOperation.difference, outer, cut);
    canvas.drawPath(moon, Paint()..color = const Color(0xFFFEF08A).withOpacity(a));
    canvas.restore();
  }

  void _drawPearl(Canvas canvas, Offset c, double r, double op) {
    final double a = op.clamp(0.0, 1.0);
    if (a <= 0.02 || r <= 0.8) return;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.32, -0.32),
          colors: [
            Colors.white.withOpacity(a),
            const Color(0xFFE2E8F0).withOpacity(a),
            const Color(0xFF94A3B8).withOpacity(0.88 * a),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = const Color(0xFFD4AF37).withOpacity(0.45 * a),
    );
  }

  void _drawPetal(Canvas canvas, Offset c, double r, double rot, Color col, double op) {
    final double a = op.clamp(0.0, 1.0);
    if (a <= 0.02 || r <= 1.0) return;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(rot);
    final Path p = Path()
      ..moveTo(0, -r)
      ..cubicTo(r * 0.72, -r * 0.4, r * 0.65, r * 0.7, 0, r)
      ..cubicTo(-r * 0.65, r * 0.7, -r * 0.72, -r * 0.4, 0, -r)
      ..close();
    canvas.drawPath(p, Paint()..color = col.withOpacity(a));
    canvas.restore();
  }

  void _drawHalo(Canvas canvas, Offset c, double r, Color col, double op) {
    final double a = op.clamp(0.0, 1.0);
    if (a <= 0.02 || r <= 1.0) return;
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = col.withOpacity(a),
    );
  }

  void _drawPlusOne(Canvas canvas, Offset c, double size, double op) {
    final double a = op.clamp(0.0, 1.0);
    if (a <= 0.02) return;
    final Rect rect = Rect.fromCenter(center: c, width: size * 2.1, height: size * 1.35);
    final RRect rr = RRect.fromRectAndRadius(rect, Radius.circular(size * 0.7));
    canvas.drawRRect(rr, Paint()..color = const Color(0xFFFEF9C3).withOpacity(0.94 * a));
    canvas.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = const Color(0xFFD4AF37).withOpacity(0.85 * a),
    );
    final TextPainter tp = TextPainter(
      text: TextSpan(
        text: '+1',
        style: TextStyle(fontSize: size * 0.82, fontWeight: FontWeight.bold, color: const Color(0xFF92400E).withOpacity(a)),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(c.dx - tp.width / 2, c.dy - tp.height / 2));
  }

  void _drawSingle(Canvas canvas, Offset c, double r, double spin, int idx, double op) {
    switch (styleKey) {
      case 'coins':
        _drawCoin(canvas, c, r, spin, op);
        break;
      case 'stars':
        _drawStar(canvas, c, r, idx.isEven ? 4 : 8, idx.isEven ? const Color(0xFFFEF08A) : Colors.white, op);
        break;
      case 'crescents':
        _drawCrescent(canvas, c, r * 0.95, op);
        break;
      case 'tasbih':
        _drawPearl(canvas, c, r * 0.72, op);
        break;
      case 'dust':
        _drawStar(canvas, c, r * 0.56, 4, idx.isEven ? const Color(0xFFFEF08A) : Colors.white, op);
        break;
      case 'petals':
        _drawPetal(canvas, c, r * 0.90, spin * 0.5 + idx * 0.6, idx.isEven ? const Color(0xFFFDF2F8) : const Color(0xFF6EE7B7), op);
        break;
      case 'halos':
        _drawHalo(canvas, c, r * 0.85, idx.isEven ? const Color(0xFFFDE68A) : const Color(0xFF5EEAD4), op);
        break;
      case 'plus_one':
        _drawPlusOne(canvas, c, r * 1.15, op);
        break;
      default:
        if (idx.isEven) {
          _drawCoin(canvas, c, r * 0.92, spin, op);
        } else {
          _drawStar(canvas, c, r * 0.82, 4, const Color(0xFFFEF08A), op);
        }
        break;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final double cx = size.width / 2.0;
    final double baseY = size.height * 0.68;
    final double t = progress.clamp(0.0, 1.0);
    const double heroR = 16.5;

    if (isSalawat) {
      if (t < 0.18) {
        final double p = t / 0.18;
        final double ease = 1.0 - (1.0 - p) * (1.0 - p);
        _drawSingle(canvas, Offset(cx, baseY - 22.0 * ease), heroR * (0.55 + 0.58 * ease), p * 3.0, 0, 1.0);
      } else {
        final double bp = ((t - 0.18) / 0.82).clamp(0.0, 1.0);
        final double originY = baseY - 22.0;
        final double fade = bp < 0.58 ? 1.0 : (1.0 - (bp - 0.58) / 0.42);
        final double easeOut = 1.0 - (1.0 - bp) * (1.0 - bp);
        for (int i = 0; i < 10; i++) {
          final double ang = _fanAngles[i];
          final double spd = _fanSpeeds[i];
          final double dist = 80.0 * spd * easeOut;
          final Offset pos = Offset(
            cx + math.cos(ang) * dist * 1.06,
            originY + math.sin(ang) * dist * 0.90 + (36.0 * bp * bp),
          );
          _drawSingle(canvas, pos, (9.2 + (i % 3) * 1.1) * (1.0 - bp * 0.22), bp * 6.0 + i * 0.5, i, fade);
        }
        final double badgeA = bp < 0.22 ? bp / 0.22 : (1.0 - (bp - 0.22) / 0.78);
        final double badgeY = originY - (52.0 * easeOut) - 10.0;
        final RRect rr = RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(cx, badgeY), width: 44, height: 24),
          const Radius.circular(12),
        );
        canvas.drawRRect(rr, Paint()..color = const Color(0xFF0F172A).withOpacity(0.74 * badgeA));
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.3
            ..color = const Color(0xFFD4AF37).withOpacity(0.92 * badgeA),
        );
        final TextPainter tp = TextPainter(
          text: TextSpan(
            text: '×10',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: const Color(0xFFFEF08A).withOpacity(badgeA)),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(cx - tp.width / 2, badgeY - tp.height / 2));
      }
      return;
    }

    final double riseEase = 1.0 - (1.0 - t) * (1.0 - t);
    if (styleKey == 'halos') {
      for (int i = 0; i < 3; i++) {
        final double local = ((t - i * 0.14) / 0.72).clamp(0.0, 1.0);
        if (local > 0) {
          _drawHalo(canvas, Offset(cx, baseY - 30.0 * local), 16.0 + 46.0 * local, i.isEven ? const Color(0xFFD4AF37) : const Color(0xFF5EEAD4), (1.0 - local) * 0.85);
        }
      }
    } else if (styleKey == 'dust') {
      final double fade = t < 0.45 ? 1.0 : (1.0 - (t - 0.45) / 0.55);
      for (int i = 0; i < 12; i++) {
        final double ang = i * (2.0 * math.pi / 12.0);
        final double dist = (12.0 + 54.0 * riseEase * (0.7 + (i % 3) * 0.15));
        _drawStar(canvas, Offset(cx + math.cos(ang) * dist, baseY - 28.0 * riseEase + math.sin(ang) * dist * 0.6), 4.2 + (i % 2) * 1.4, 4, i.isEven ? const Color(0xFFFEF08A) : Colors.white, fade * 0.88);
      }
    } else if (styleKey == 'tasbih') {
      final double fade = t < 0.55 ? 1.0 : (1.0 - (t - 0.55) / 0.45);
      final double orbit = t < 0.45 ? (t / 0.45) : (1.0 - (t - 0.45) * 0.35);
      for (int i = 0; i < 7; i++) {
        final double ang = i * (2.0 * math.pi / 7.0) + t * 1.1;
        final double dist = 34.0 * orbit;
        _drawPearl(canvas, Offset(cx + math.cos(ang) * dist, baseY - 26.0 * riseEase + math.sin(ang) * dist * 0.72), 5.8, fade);
      }
    } else if (styleKey == 'plus_one') {
      final double fade = t < 0.45 ? 1.0 : (1.0 - (t - 0.45) / 0.55);
      _drawPlusOne(canvas, Offset(cx, baseY - 50.0 * riseEase), 14.0, fade);
    } else {
      if (t < 0.48) {
        final double p = t / 0.48;
        final double ease = 1.0 - (1.0 - p) * (1.0 - p);
        _drawSingle(canvas, Offset(cx, baseY - 48.0 * ease), heroR * (0.58 + 0.46 * ease), p * 6.0, 0, 1.0);
      } else {
        final double bp = ((t - 0.48) / 0.52).clamp(0.0, 1.0);
        final double y0 = baseY - 48.0;
        final double fade = (1.0 - bp * bp).clamp(0.0, 1.0);
        for (int i = 0; i < 7; i++) {
          final double ang = i * (2.0 * math.pi / 7.0);
          final double dist = 10.0 + 50.0 * (1.0 - (1.0 - bp) * (1.0 - bp));
          _drawSingle(canvas, Offset(cx + math.cos(ang) * dist, y0 + math.sin(ang) * dist - 8.0 * bp), 7.6, bp * 4.5 + i, i + 1, fade);
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DhikrEffectBurstPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.styleKey != styleKey || oldDelegate.isSalawat != isSalawat;
}
