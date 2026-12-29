import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'services/notification_service.dart';
import 'services/unified_adhan_engine.dart';
import 'theme/app_theme.dart';

final GlobalKey<NavigatorState> appNavigatorKey = GlobalKey<NavigatorState>();

Future<AzkariSettingsConfig> _preloadInitialConfigFast() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    String themeMode = prefs.getString('appThemeMode')?.trim() ?? '';
    String fontFamily = prefs.getString('fontFamily')?.trim() ?? 'Cairo';
    double appFontScale = (prefs.get('appFontScale') is num)
        ? (prefs.get('appFontScale') as num).toDouble().clamp(0.85, 1.35)
        : 1.0;
    String colorName = prefs.getString('colorName')?.trim() ?? '';

    final rawSettings = prefs.getString('azkari_settings_tab_state_v1');
    if (rawSettings != null && rawSettings.isNotEmpty) {
      final decoded = jsonDecode(rawSettings);
      if (decoded is Map<String, dynamic>) {
        if (themeMode.isEmpty && decoded['themeMode'] is String) {
          themeMode = (decoded['themeMode'] as String).trim();
        }
        if (decoded['fontFamily'] is String &&
            (decoded['fontFamily'] as String).trim().isNotEmpty) {
          fontFamily = (decoded['fontFamily'] as String).trim();
        }
        if (decoded['appFontScale'] is num) {
          appFontScale =
              (decoded['appFontScale'] as num).toDouble().clamp(0.85, 1.35);
        }
      }
    }

    final rawNotif = prefs.getString('azkari_notif_tab_state_v1');
    if (rawNotif != null && rawNotif.isNotEmpty) {
      final decoded = jsonDecode(rawNotif);
      if (decoded is Map<String, dynamic> &&
          decoded['colorName'] is String &&
          (decoded['colorName'] as String).trim().isNotEmpty) {
        colorName = (decoded['colorName'] as String).trim();
      }
    }

    return AzkariSettingsConfig(
      themeMode: themeMode.isNotEmpty ? themeMode : 'dark',
      fontFamily: fontFamily.isNotEmpty ? fontFamily : 'Cairo',
      appFontScale: appFontScale,
      colorName: colorName.isNotEmpty ? colorName : 'زمردي',
    );
  } catch (_) {
    return const AzkariSettingsConfig();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    debugPrint('FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    debugPrint('PlatformDispatcher error: $error');
    debugPrintStack(stackTrace: stack);
    return true;
  };
  final initialConfig = await _preloadInitialConfigFast();
  runApp(MuslimAdhkarApp(initialConfig: initialConfig));
  unawaited(_initializeNotificationsSafely());
}

Future<void> _initializeNotificationsSafely() async {
  try {
    await UnifiedAdhanEngine.init();
    await NotificationService.init(
      onNavigate: (routeName) {
        final nav = appNavigatorKey.currentState;
        if (nav == null) return;
        if (routeName == '/settings') {
          nav.pushNamed('/settings');
        } else {
          nav.popUntil((route) => route.isFirst);
        }
      },
    );
  } catch (error, stackTrace) {
    debugPrint('Notification initialization failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }
}

class MuslimAdhkarApp extends StatefulWidget {
  final AzkariSettingsConfig initialConfig;

  const MuslimAdhkarApp({
    super.key,
    this.initialConfig = const AzkariSettingsConfig(),
  });

  @override
  State<MuslimAdhkarApp> createState() => _MuslimAdhkarAppState();
}

class _MuslimAdhkarAppState extends State<MuslimAdhkarApp>
    with WidgetsBindingObserver {
  late AzkariSettingsConfig _config;
  ActiveDhikrAlert? _activeAlert;
  int _highlightColorValue = 0xFFE11D48;
  int _highlightSpeedMs = 220;
  int _wirdDisplaySeconds = 12;
  int _borderLineStyle = 1;
  StreamSubscription<AzkariSettingsConfig>? _settingsSub;
  StreamSubscription<ActiveDhikrAlert?>? _alertSub;

  @override
  void initState() {
    super.initState();
    _config = widget.initialConfig;
    WidgetsBinding.instance.addObserver(this);
    _loadInitialConfig();
    _settingsSub = NotificationService.settingsStream.listen((cfg) {
      unawaited(_refreshExtraDisplayPrefs(cfg));
    });
    _alertSub = NotificationService.activeAlertStream.listen((alert) async {
      await _refreshExtraDisplayPrefs(_config);
      if (!mounted) return;
      setState(() => _activeAlert = alert);
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_loadInitialConfig());
    }
  }

  Future<void> _refreshExtraDisplayPrefs(AzkariSettingsConfig cfg) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final hlColor = prefs.getInt('highlightColorValue') ?? 0xFFE11D48;
      final hlSpeed = prefs.getInt('highlightSpeedMs') ?? 220;
      final borderStyle = prefs.getInt('borderLineStyle') ?? 1;
      final displaySecs =
          await NotificationService.getNotificationDisplayDurationSeconds(
        fallbackSeconds: 12,
      );
      if (!mounted) return;
      setState(() {
        _config = cfg;
        _highlightColorValue = hlColor;
        _highlightSpeedMs = hlSpeed;
        _wirdDisplaySeconds = displaySecs;
        _borderLineStyle = borderStyle;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _config = cfg);
    }
  }

  Future<void> _loadInitialConfig() async {
    final cfg = await NotificationService.getSettingsConfig();
    await _refreshExtraDisplayPrefs(cfg);
  }

  ThemeMode _resolveThemeMode(AzkariSettingsConfig cfg) {
    final lower = cfg.themeMode.trim().toLowerCase();
    if (lower == 'dark' || lower.contains('داكن') || lower.contains('ليل')) {
      return ThemeMode.dark;
    }
    if (lower == 'light' || lower.contains('نهار') || lower.contains('أبيض')) {
      return ThemeMode.light;
    }
    return ThemeMode.system;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settingsSub?.cancel();
    _alertSub?.cancel();
    super.dispose();
  }

  Color _resolveCalmAppAccent(String name, bool isDark) {
    switch (name) {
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

  @override
  Widget build(BuildContext context) {
    final lightAccent = _resolveCalmAppAccent(_config.colorName, false);
    final darkAccent = _resolveCalmAppAccent(_config.colorName, true);
    final baseLight = AppTheme.lightTheme(
      _config.appFontScale,
      fontFamily: _config.fontFamily,
    );
    final baseDark = AppTheme.darkTheme(
      _config.appFontScale,
      fontFamily: _config.fontFamily,
    );
    return MaterialApp(
      navigatorKey: appNavigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'أذكاري',
      theme: baseLight.copyWith(
        colorScheme: baseLight.colorScheme.copyWith(primary: lightAccent),
      ),
      darkTheme: baseDark.copyWith(
        colorScheme: baseDark.colorScheme.copyWith(primary: darkAccent),
      ),
      themeMode: _resolveThemeMode(_config),
      routes: {
        '/': (context) => const HomeScreen(),
        '/home': (context) => const HomeScreen(),
        '/settings': (context) => const SettingsScreen(),
      },
      initialRoute: '/',
      builder: (context, child) {
        final alert = _activeAlert;
        final media = MediaQuery.of(context);
        final scaledMedia = media.copyWith(
          textScaler: TextScaler.linear(_config.safeFontScale),
        );
        return MediaQuery(
          data: scaledMedia,
          child: Stack(
            children: [
              if (child != null) child,
              if (alert != null)
                StyledDhikrOverlayBanner(
                  key: ValueKey(alert.id),
                  alert: alert,
                  config: _config,
                  highlightColorValue: _highlightColorValue,
                  highlightSpeedMs: _highlightSpeedMs,
                  durationSeconds: _wirdDisplaySeconds,
                  borderLineStyle: _borderLineStyle,
                  onDismiss: NotificationService.dismissCurrentAlert,
                  onLater: alert.allowLater
                      ? () async {
                          await NotificationService.snoozeWirdReminder(
                            minutes: _config.wirdSnoozeMinutes,
                          );
                        }
                      : null,
                  onTapDecrementWird: alert.remainingWird != null
                      ? () async {
                          await NotificationService.decrementWirdOnTap(
                            openAlertCard: false,
                            updateActiveAlert: true,
                          );
                        }
                      : null,
                  onOpenTarget: () {
                    final target = alert.routeTarget;
                    NotificationService.dismissCurrentAlert();
                    if (target == '/settings') {
                      appNavigatorKey.currentState?.pushNamed('/settings');
                    } else {
                      appNavigatorKey.currentState
                          ?.popUntil((route) => route.isFirst);
                      NotificationService.navigateTo(target);
                    }
                  },
                ),
            ],
          ),
        );
      },
    );
  }
}

class StyledDhikrOverlayBanner extends StatefulWidget {
  final ActiveDhikrAlert alert;
  final AzkariSettingsConfig config;
  final int highlightColorValue;
  final int highlightSpeedMs;
  final int durationSeconds;
  final int borderLineStyle;
  final VoidCallback onDismiss;
  final Future<void> Function()? onLater;
  final Future<void> Function()? onTapDecrementWird;
  final VoidCallback onOpenTarget;

  const StyledDhikrOverlayBanner({
    super.key,
    required this.alert,
    required this.config,
    this.highlightColorValue = 0xFFE11D48,
    this.highlightSpeedMs = 220,
    this.durationSeconds = 12,
    this.borderLineStyle = 1,
    required this.onDismiss,
    this.onLater,
    this.onTapDecrementWird,
    required this.onOpenTarget,
  });

  @override
  State<StyledDhikrOverlayBanner> createState() =>
      _StyledDhikrOverlayBannerState();
}

class _StyledDhikrOverlayBannerState extends State<StyledDhikrOverlayBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl;
  Timer? _wordTimer;
  List<RegExpMatch> _words = const [];
  int _activeWordIndex = -1;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..forward();
    _startWordByWordHighlight();
  }

  @override
  void didUpdateWidget(covariant StyledDhikrOverlayBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.alert.body != widget.alert.body ||
        oldWidget.config.progressiveHighlightEnabled !=
            widget.config.progressiveHighlightEnabled ||
        oldWidget.highlightSpeedMs != widget.highlightSpeedMs ||
        oldWidget.durationSeconds != widget.durationSeconds) {
      _startWordByWordHighlight();
    }
  }

  int _computeSyncedStepMs(int wordCount) {
    if (wordCount <= 0) return widget.highlightSpeedMs.clamp(90, 650);
    final totalMs = widget.durationSeconds.clamp(4, 300) * 1000;
    const leadMs = 150;
    final holdMs = math.min(1600, math.max(500, (totalMs * 0.22).round()));
    final budgetMs = math.max(600, totalMs - leadMs - holdMs);
    final safePref = widget.highlightSpeedMs.clamp(90, 650);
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

  void _startWordByWordHighlight() {
    _wordTimer?.cancel();
    _activeWordIndex = -1;
    final body = widget.alert.body;
    _words = RegExp(r'\S+').allMatches(body).toList();
    if (!widget.config.progressiveHighlightEnabled || _words.isEmpty) return;

    final ms = _computeSyncedStepMs(_words.length);
    int idx = 0;
    _wordTimer = Timer.periodic(Duration(milliseconds: ms), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (idx < _words.length) {
        setState(() => _activeWordIndex = idx);
        idx++;
      } else {
        timer.cancel();
        setState(() => _activeWordIndex = -1);
      }
    });
  }

  @override
  void dispose() {
    _wordTimer?.cancel();
    _animCtrl.dispose();
    super.dispose();
  }

  Color _accentFromName(String name) {
    switch (name) {
      case 'برتقالي عصري':
        return const Color(0xFFEA580C);
      case 'بنفسجي سوسني':
        return const Color(0xFF7E22CE);
      case 'رمادي ثلجي نيوني':
        return const Color(0xFF475569);
      case 'بني متوهج':
        return const Color(0xFFB45309);
      case 'نيون مبيض':
        return const Color(0xFF1E293B);
      case 'دم الغزال':
        return const Color(0xFFBE123C);
      case 'زمردي':
        return const Color(0xFF10B981);
      case 'فيروزي':
        return const Color(0xFF14B8A6);
      case 'كحلي':
        return const Color(0xFF3B82F6);
      case 'ذهبي':
      default:
        return const Color(0xFFF59E0B);
    }
  }

  Alignment _resolveAlignment({required bool forceTop}) {
    double x = 0.0;
    if (widget.config.sideAlignment == OverlaySideAlignment.right) {
      x = 0.85;
    } else if (widget.config.sideAlignment == OverlaySideAlignment.left) {
      x = -0.85;
    }
    if (forceTop) return Alignment(x, -1.0);

    double y = -0.85;
    if (widget.config.anchorPosition == OverlayAnchorPosition.center) {
      y = 0.0;
    } else if (widget.config.anchorPosition == OverlayAnchorPosition.bottom) {
      y = 0.85;
    }
    return Alignment(x, y);
  }

  IconData _resolveIcon() {
    switch (widget.config.iconShapeName) {
      case 'نجمة':
        return Icons.star_rounded;
      case 'مسبحة':
        return Icons.fingerprint_rounded;
      case 'جرس':
        return Icons.notifications_active_rounded;
      case 'مسجد':
        return Icons.mosque_rounded;
      case 'قلب':
        return Icons.favorite_rounded;
      case 'هلال':
      default:
        return Icons.nights_stay_rounded;
    }
  }

  Widget _buildWordHighlightText({
    required TextAlign textAlign,
    required TextStyle baseStyle,
    required Color highlightColor,
    int? maxLines,
  }) {
    final body = widget.alert.body;
    if (_activeWordIndex < 0 ||
        _activeWordIndex >= _words.length ||
        !widget.config.progressiveHighlightEnabled) {
      return Text(
        body,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: maxLines != null ? TextOverflow.ellipsis : null,
        style: baseStyle,
      );
    }
    final match = _words[_activeWordIndex];
    final wStart = match.start.clamp(0, body.length);
    final wEnd = match.end.clamp(wStart, body.length);
    final beforePart = body.substring(0, wStart);
    final activeWord = body.substring(wStart, wEnd);
    final afterPart = body.substring(wEnd);
    return RichText(
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: maxLines != null ? TextOverflow.ellipsis : TextOverflow.clip,
      text: TextSpan(
        style: baseStyle,
        children: [
          if (beforePart.isNotEmpty) TextSpan(text: beforePart),
          if (activeWord.isNotEmpty)
            TextSpan(
              text: activeWord,
              style: baseStyle.copyWith(color: highlightColor),
            ),
          if (afterPart.isNotEmpty) TextSpan(text: afterPart),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cfg = widget.config;
    final shapeIdx = cfg.stylePreset.index.clamp(0, 4);
    final isCircleMedallion = shapeIdx == 3;
    final isHangingThread = shapeIdx == 4;
    final scale = cfg.effectiveScale;

    final accent = _accentFromName(cfg.colorName);
    final surfaceColor = Color(cfg.customSurfaceStartColor);
    final textColor = Color(cfg.customTextColor);
    final iconColor = Color(cfg.customIconColor);
    final hlColor = widget.highlightColorValue == 0
        ? const Color(0xFFE11D48)
        : Color(widget.highlightColorValue);

    final double bodyTextSize = (15.6 * scale).clamp(12.5, 21.5);
    final double proportionalBadgeSize = (bodyTextSize * 1.90).clamp(24.0, 42.0);
    final double proportionalIconSize =
        (proportionalBadgeSize * 0.56).clamp(13.0, 23.0);

    final baseTextStyle = AppTheme.resolveFontStyle(
      cfg.alertFontFamily,
      fontSize: bodyTextSize,
      height: 1.38,
      fontWeight: FontWeight.w700,
      color: textColor,
    );

    final BorderRadius cardRadius = switch (shapeIdx) {
      0 => BorderRadius.circular(999),
      1 => BorderRadius.circular(18),
      2 => BorderRadius.circular(10),
      _ => BorderRadius.circular(20),
    };

    Widget cardWidget;
    if (isCircleMedallion) {
      final diameter = (138.0 * scale).clamp(114.0, 185.0);
      cardWidget = ScaleTransition(
        scale: CurvedAnimation(
          parent: _animCtrl,
          curve: const Interval(0.0, 0.35, curve: Curves.easeOutBack),
        ),
        child: Container(
          width: diameter,
          height: diameter,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: surfaceColor,
            shape: BoxShape.circle,
            border: Border.all(
              color: accent,
              width: widget.borderLineStyle == 2 ? 2.8 : 2.0,
            ),
            boxShadow: [
              BoxShadow(
                color: accent.withOpacity(0.32),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Container(
            decoration: widget.borderLineStyle == 1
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
                  radius: (proportionalBadgeSize * 0.45).clamp(11.5, 19.5),
                  backgroundColor: iconColor,
                  child: Icon(
                    _resolveIcon(),
                    color: iconColor.computeLuminance() > 0.56
                        ? const Color(0xFF0F172A)
                        : Colors.white,
                    size: proportionalIconSize,
                  ),
                ),
                const SizedBox(height: 5),
                Flexible(
                  child: _buildWordHighlightText(
                    textAlign: TextAlign.center,
                    baseStyle: baseTextStyle.copyWith(
                      fontSize: (13.2 * scale).clamp(10.8, 17.5),
                    ),
                    highlightColor: hlColor,
                    maxLines: 3,
                  ),
                ),
                if (widget.alert.remainingWird != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    '${widget.alert.remainingWird}',
                    style: baseTextStyle.copyWith(
                      fontSize: 11,
                      color: accent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    } else {
      cardWidget = Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.of(context).size.width * 0.90,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: (13 * scale).clamp(10.0, 18.0),
          vertical: (7 * scale).clamp(6.0, 12.0),
        ),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: cardRadius,
          border: Border.all(
            color: accent,
            width: widget.borderLineStyle == 2
                ? 2.6
                : (cfg.showOrnaments ? 1.8 : 1.2),
          ),
          boxShadow: [
            BoxShadow(
              color: accent.withOpacity(
                widget.borderLineStyle == 2 ? 0.36 : 0.20,
              ),
              blurRadius: widget.borderLineStyle == 2 ? 14 : 9,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: proportionalBadgeSize,
              height: proportionalBadgeSize,
              decoration: BoxDecoration(
                color: iconColor,
                shape: shapeIdx == 2 ? BoxShape.rectangle : BoxShape.circle,
                borderRadius: shapeIdx == 2 ? BorderRadius.circular(7) : null,
              ),
              child: Icon(
                _resolveIcon(),
                color: iconColor.computeLuminance() > 0.56
                    ? const Color(0xFF0F172A)
                    : Colors.white,
                size: proportionalIconSize,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: _buildWordHighlightText(
                textAlign: TextAlign.right,
                baseStyle: baseTextStyle,
                highlightColor: hlColor,
              ),
            ),
            if (widget.alert.remainingWird != null) ...[
              const SizedBox(width: 8),
              CircleAvatar(
                radius: 15,
                backgroundColor: accent.withOpacity(0.16),
                child: Text(
                  '${widget.alert.remainingWird}',
                  style: baseTextStyle.copyWith(
                    fontSize: 11.5,
                    color: accent,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    Widget interactiveCard = GestureDetector(
      onTap: widget.onTapDecrementWird != null
          ? () => widget.onTapDecrementWird!()
          : (widget.alert.dismissOnTap ? widget.onDismiss : widget.onOpenTarget),
      child: cardWidget,
    );

    if (widget.alert.isWirdReminder) {
      interactiveCard = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: interactiveCard),
          const SizedBox(width: 6),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.onLater != null)
                InkWell(
                  onTap: () => widget.onLater!(),
                  borderRadius: BorderRadius.circular(99),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: surfaceColor,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(color: accent, width: 1.4),
                    ),
                    child: Text(
                      'لاحقاً',
                      style: baseTextStyle.copyWith(
                        fontSize: 11.5,
                        color: accent,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 5),
              InkWell(
                onTap: widget.onDismiss,
                borderRadius: BorderRadius.circular(99),
                child: Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: surfaceColor,
                    shape: BoxShape.circle,
                    border: Border.all(color: accent.withOpacity(0.5)),
                  ),
                  child: Icon(Icons.close_rounded, size: 14, color: textColor),
                ),
              ),
            ],
          ),
        ],
      );
    }

    Widget finalOverlay = interactiveCard;
    if (isHangingThread) {
      final screenH = MediaQuery.of(context).size.height;
      final cordLen = switch (cfg.anchorPosition) {
        OverlayAnchorPosition.center => screenH * 0.24,
        OverlayAnchorPosition.bottom => screenH * 0.48,
        OverlayAnchorPosition.top => 24.0,
      };
      finalOverlay = AnimatedBuilder(
        animation: _animCtrl,
        builder: (context, child) {
          final t = _animCtrl.value;
          final angle = math.sin(t * math.pi * 4) * (1.0 - t) * 0.065;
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
              height: cordLen,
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
            interactiveCard,
          ],
        ),
      );
    }

    return SafeArea(
      child: Align(
        alignment: _resolveAlignment(forceTop: isHangingThread),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            10,
            isHangingThread ? 0 : 10,
            10,
            10,
          ),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Material(
              color: Colors.transparent,
              child: finalOverlay,
            ),
          ),
        ),
      ),
    );
  }
}
