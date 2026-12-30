import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../services/notification_service.dart';
import '../../services/offline_quran_asr_service.dart';
import '../../theme/app_theme.dart';


part 'quran/quran_models.dart';
part 'quran/quran_data.dart';
part 'quran/quran_matching.dart';
part 'quran/quran_storage.dart';
part 'quran/quran_audio.dart';
part 'quran/quran_recite_engine.dart';
part 'quran/quran_recite_sheets.dart';
part 'quran/quran_sheets.dart';
part 'quran/quran_ui_builders.dart';
part 'quran/quran_painters.dart';

class QuranScreen extends StatefulWidget {
  final String fontFamily;
  final double appFontScale;
  final bool isEmbeddedTab;
  final int? jumpToPage;
  final int jumpSeq;

  const QuranScreen({
    super.key,
    required this.fontFamily,
    this.appFontScale = 1.0,
    this.isEmbeddedTab = false,
    this.jumpToPage,
    this.jumpSeq = 0,
  });

  @override
  State<QuranScreen> createState() => _QuranScreenState();
}


class _QuranScreenState extends State<QuranScreen> with WidgetsBindingObserver {

  /// جسر آمن لاستدعاء setState من ملفات الامتداد داخل نفس المكتبة
  void _applyState(VoidCallback fn) {
    if (!mounted) return;
    setState(fn);
  }

  PageController? _pageController;
  SharedPreferences? _prefs;
  final Map<int, List<_QuranAyah>> _pageMemoryCache = <int, List<_QuranAyah>>{};
  final Map<int, String> _pageErrors = <int, String>{};
  final Set<int> _loadingPages = <int>{};
  final Map<String, TapGestureRecognizer> _ayahRecognizers =
      <String, TapGestureRecognizer>{};
  final Map<String, TapGestureRecognizer> _wordRecognizers =
      <String, TapGestureRecognizer>{};
  final Map<String, LongPressGestureRecognizer> _ayahLongRecognizers =
      <String, LongPressGestureRecognizer>{};
  final Map<String, int> _ayahHighlights = <String, int>{};
  final Set<int> _pagesReadSet = <int>{};
  final Map<int, Offset> _activePointers = <int, Offset>{};

  // صوت الآيات والسور
  final AudioPlayer _ayahPlayer = AudioPlayer();
  StreamSubscription<void>? _ayahCompleteSub;
  StreamSubscription<ExternalAudioSession?>? _surahAudioSub;
  String _selectedReciterId = 'alafasy';
  String _lastAyahReciterId = 'husary_muallim';
  String _reciteReplyReciterId = 'husary_muallim';
  String? _playingAyahKey;
  _QuranAyah? _playingAyah;
  bool _isAyahPlaying = false;
  bool _isAyahLoading = false;
  int _ayahPlayToken = 0;
  final Map<String, String> _ayahAudioCachePaths = <String, String>{};
  final List<String> _ayahAudioCacheOrder = <String>[];
  final Set<String> _ayahAudioPrefetching = <String>{};
  final Set<String> _surahDownloadedKeys = <String>{};
  final Set<String> _surahDownloadingKeys = <String>{};
  final Map<String, double> _surahDownloadProgress = <String, double>{};
  final Set<String> _surahDownloadCancelKeys = <String>{};
  String? _surahDownloadsDirPath;
  final List<({String reciterId, int surahNumber})> _surahDownloadQueue =
      <({String reciterId, int surahNumber})>[];
  bool _surahDownloadWorkerRunning = false;
  final Set<VoidCallback> _downloadManagerListeners = <VoidCallback>{};
  int? _playingSurahNumber;
  bool _isSurahPlaying = false;
  bool _isSurahLoading = false;

  // حالة التسميع والتلقين والتصحيح الصوتي
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _speechInitialized = false;
  String _speechLocaleId = 'ar_SA';
  bool _isReciteMode = false;
  bool _isReciteListening = false;
  bool _reciteHideWords = true;
  bool _reciteMistakeStop = false;
  bool _reciteCorrectionPlaying = false;
  bool _reciteUserPaused = false;
  bool _reciteAutoCorrectOnMistake = true;
  bool _reciteAutoResumeAfterCorrect = true;
  bool _reciteAutoRestart = true;
  bool _reciteHintFirstLetter = false;
  _ReciteScopeMode _reciteScopeMode = _ReciteScopeMode.continuous;
  _ReciteHideMode _reciteHideMode = _ReciteHideMode.currentAyah;
  _ReciteHideMode _reciteLastNonZeroHideMode = _ReciteHideMode.currentAyah;
  int _reciteSessionId = 0;
  int _reciteRestartAttempts = 0;
  int _reciteTalqeenRepeats = 2;
  int _talqeenRemainingRepeats = 0;
  bool _talqeenAwaitingRepeat = false;
  bool _reciteTalqeenListenOnly = false;
  bool _recitePreferOffline = false;
  bool _speechTriedOfflineFallback = false;
  int _speechNetworkRetryCount = 0;
  double _reciteAudioRate = 1.0;
  Timer? _talqeenPauseTimer;
  Timer? _correctionClipTimer;
  bool _reciteFullAyahOnMistake = false;
  int _speechConsumedTokenCount = 0;
  int _speechAyahBaseMatched = 0;
  String? _utteranceAnchorAyahKey;
  int _utteranceAnchorWordIdx = 0;
  String? _speechOfflineStatusMsg;
  bool _speechCheckingLocales = false;
  bool _speechIsTransitioning = false;
  bool _speechUseSystemLocale = false;
  DateTime? _lastListenStartedAt;
  bool _reciteUseLocalAsr = false;
  bool _localAsrUserDisabled = false;
  bool _localAsrDownloaded = false;
  bool _localAsrActive = false;
  bool _localAsrDownloading = false;
  double _localAsrDownloadProgress = 0.0;
  int _localAsrReceivedBytes = 0;
  int _localAsrTotalBytes = OfflineQuranAsrService.totalModelBytes;
  String? _localAsrStatusMsg;
  static const MethodChannel _screenWakeChannel =
      MethodChannel('muslim_adhkar/overlay_channel');
  bool _screenWakeActive = false;
  void _setKeepScreenOn(bool keepOn) {
    if (_screenWakeActive == keepOn) return;
    _screenWakeActive = keepOn;
    if (!Platform.isAndroid) return;
    unawaited(
      _screenWakeChannel
          .invokeMethod<void>('setKeepScreenOn', <String, dynamic>{
            'enabled': keepOn,
          })
          .catchError((_) {}),
    );
  }
  _ReciteEngineState _reciteEngineState = _ReciteEngineState.idle;
  int _reciteMistakeStreak = 0;
  DateTime _reciteMistakeFreezeUntil = DateTime.fromMillisecondsSinceEpoch(0);
  final Set<int> _reciteRevealedIndices = <int>{};
  final Set<int> _reciteSlightDiffIndices = <int>{};
  Timer? _reciteRestartTimer;
  Timer? _fontSaveDebounce;
  Timer? _eyeDimSaveDebounce;
  final Set<String> _reciteCompletedKeys = <String>{};
  _QuranAyah? _reciteAyah;
  List<String> _reciteExpectedWords = const <String>[];
  int _reciteMatchedCount = 0;
  int? _reciteMistakeWordIndex;
  String _reciteStatusMsg = '';
  String _reciteLastHeardWords = '';
  int _reciteTotalPoints = 0;
  int _reciteSessionMistakes = 0;
  int _reciteSessionHints = 0;
  int _reciteAyahMistakes = 0;
  int _reciteSessionEarnedPoints = 0;
  final Set<String> _reciteAwardedKeys = <String>{};
  int _pointPopSeq = 0;
  String _pointPopText = '';
  bool _reciteBarAtTop = false;
  bool _reciteVibrateOnMistake = true;
  bool _reciteSilentCorrection = false;
  int _reciteAdvanceDelayMs = 550; // 0 فوري | 550 مريح | 1200 متمهّل | 2200 طويل
  int _reciteRepeatWaitMs = 2400; // 1500 قصير | 2400 متوسط | 4000 طويل | 6000 هادئ جداً
  bool _reciteManualNextAfterAyah = false; // انتظار زر التالية بعد كل آية
  bool _reciteBeepOnTurn = true; // إشارة خفيفة عند دورك للترديد في التلقين
  bool _reciteShowWhileListening = true; // إظهار النص أثناء استماع الشيخ وإخفاؤه عند الترديد
  bool _reciteLenientMode = true; // وضع التسهيل المتسامح مع المدود والوقفات البسيطة
  bool _reciteLessonDone = false;
  bool _reciteOfflineTtsFallback = true; // بديل الناطق الصوتي أوفلاين عند الخطأ بلا نت أو تحميل
  bool _ayahOfflineDownloading = false;
  bool _ayahOfflineCancel = false;
  double _ayahOfflineProgress = 0.0;
  int _ayahOfflineDoneCount = 0;
  int _ayahOfflineTotalCount = 0;
  String _ayahOfflineStatusMsg = '';
  String? _ayahOfflineDirPath;
  Map<String, int> _ayahOfflineReciterCounts = <String, int>{};
  int? _reciteLastPage;
  String? _reciteLastAyahKey;
  int? _reciteLastSurahNum;
  int? _reciteLastAyahNum;
  bool _wasTabTickerActive = true;
  bool _isAppForeground = true;

  // حالة شاشة التسميع البيضاء (Tarteel-style) ووضع "اختبر حفظك" و"القارئ المثالي"
  bool _isMemTestMode = false;
  final Set<String> _memTestRevealedAyahKeys = <String>{};
  Timer? _reciteElapsedTimer;
  int _reciteElapsedSeconds = 0;
  final List<String> _reciteMistakesLog = <String>[];
  bool _reciteActionBusy = false;
  int _lastLocalUtteranceSeq = -1;
  int _localSkipTokensForSeq = 0;
  bool _isIdealReaderActive = false;
  bool _idealReaderPaused = false;
  double _idealReaderSpeed = 1.0; // 0.5 بطيء | 1.0 متوسط | 1.8 سريع
  Timer? _idealReaderTimer;
  final Map<int, ScrollController> _pageScrollControllers = <int, ScrollController>{};
  ScrollController? _idealReaderListController;
  int _idealReaderStartPage = 1;
  ScrollController? _reciteOverlayScrollCtrl;

  String _reciteEngineLabel() {
    if (_localAsrActive) {
      final ver = OfflineQuranAsrService.instance.loadedSherpaVersion;
      return ver.isNotEmpty
          ? '🟢 يعمل الآن: المحرك القرآني المحلي (بنت وبدون نت • Sherpa $ver ✓)'
          : '🟢 يعمل الآن: المحرك القرآني المحلي (بنت وبدون نت ✓)';
    }
    if (_localAsrDownloaded && _reciteUseLocalAsr) {
      return '🟢 المحرك القرآني المحلي جاهز ومُفعّل (بنت وبدون نت ✓)';
    }
    return '⚠️ التعرّف الصوتي عبر خدمة الجهاز: لأفضل دقة بنت وبدون نت حمّل الحزمة القرآنية (~١٩ ميجا)';
  }

  double? _pinchBaseDist;
  double? _pinchBaseFont;
  bool _isPinching = false;

  int _currentPage = 1;
  int _totalAyahsRead = 0;
  int _khatmahCount = 0;
  int _lifetimePagesRead = 0;
  Timer? _readDwellTimer;
  int? _bookmarkPage;
  String? _bookmarkAyahKey;
  int? _wirdBookmarkPage;
  String? _wirdBookmarkAyahKey;
  _QuranAyah? _selectedAyah;
  _MushafStyle _mushafStyle = _MushafStyle.madinah;
  bool _mushafDarkMode = false;
  _BookmarkShape _bookmarkShape = _BookmarkShape.tassel;
  _TafsirSource _tafsirSource = _TafsirSource.muyassar;
  double _fontSize = 23.0;
  double _eyeDimLevel = 0.08;
  bool _showChrome = true;
  bool _prefsLoaded = false;
  bool _offlineReady = false;

  // مصحف واحد بذاكرة مستقلة لكل وضع من الأوضاع الستة
  _QuranReadingMode _activeReadingMode = _QuranReadingMode.normalReading;
  final Map<_QuranReadingMode, int> _modeLastPages = <_QuranReadingMode, int>{};
  final Map<_QuranReadingMode, int?> _modeMarkPages = <_QuranReadingMode, int?>{};
  final Map<_QuranReadingMode, String?> _modeMarkAyahKeys =
      <_QuranReadingMode, String?>{};
  bool _welcomeModeSheetShown = false;
  bool _launchedFromWirdNotif = false;

  // الأيقونة العائمة القابلة للسحب
  double _floatingBtnNormX = 0.04;
  double _floatingBtnNormY = 0.72;

  // مشغّل مصحف الأطفال المعلّم المستقل (لا يتعارض مع quran_audio.dart)
  final AudioPlayer _kidsPlayer = AudioPlayer();
  StreamSubscription<void>? _kidsCompleteSub;
  String _kidsReciterId = 'husary_muallim';
  int _kidsRepeats = 3;
  int _kidsCurrentRepeat = 0;
  bool _kidsIsPlaying = false;
  bool _kidsIsLoading = false;
  int _kidsAyahIndex = 0;
  int _kidsPlayToken = 0;

  // حالة المصحف المصوّر الملوّن المضغوط (~٤٣ ميجا للعمل بلا إنترنت)
  String? _officialPagesDirPath;
  final Set<int> _officialPagesCached = <int>{};
  final Set<int> _officialPagesInFlight = <int>{};
  bool _officialPagesDownloading = false;
  bool _officialPagesOfflinePaused = false;
  int _officialPagesDownloadedCount = 0;
  bool get _officialPagesAllDone => _officialPagesDownloadedCount >= _totalPages;

  bool _wirdEnabled = false;
  TimeOfDay _wirdTime = const TimeOfDay(hour: 7, minute: 30);
  String _wirdGoal = 'صفحتان يومياً';

  bool get _isMadinah => _mushafStyle == _MushafStyle.madinah;
  bool get _isOfficialPages => _mushafStyle == _MushafStyle.officialPages;
  bool get _isDarkNightStyle =>
      _mushafStyle == _MushafStyle.darkNight || _mushafDarkMode;
  Color get _activePaperColor => _isDarkNightStyle
      ? _darkNightPaper
      : (_isMadinah ? _madinahPaper : _mushafPaper);
  Color get _activeInkColor => _isDarkNightStyle
      ? _darkNightInk
      : (_isMadinah ? _madinahInk : _mushafInk);

  TextStyle _mushafTextStyle({
    required double size,
    Color? color,
    double? height,
    FontWeight? fontWeight,
  }) {
    if (_isMadinah) {
      return TextStyle(
        fontFamily: _madinahFontFamily,
        fontSize: size * 1.05,
        height: height ?? 1.88,
        color: color ?? _activeInkColor,
        fontWeight: fontWeight ?? FontWeight.normal,
      );
    }
    return GoogleFonts.amiri(
      fontSize: size,
      height: height ?? 1.98,
      color: color ?? _activeInkColor,
      fontWeight: fontWeight,
    );
  }


  _QuranReciter get _currentReciter {
    for (final r in _reciters) {
      if (r.id == _selectedReciterId) return r;
    }
    return _reciters.first;
  }


  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ayahCompleteSub = _ayahPlayer.onPlayerComplete.listen((_) {
      unawaited(_handleAyahCompleted());
    });
    _kidsCompleteSub = _kidsPlayer.onPlayerComplete.listen((_) {
      unawaited(_handleKidsAyahCompleted());
    });
    _surahAudioSub = NotificationService.audioSessionStream.listen((session) {
      if (!mounted) return;
      if (session != null && session.id.startsWith('quran_surah_')) {
        final sNum = int.tryParse(session.id.replaceFirst('quran_surah_', ''));
        setState(() {
          _playingSurahNumber = sNum;
          _isSurahPlaying = session.isPlaying;
          _isSurahLoading = false;
        });
      } else if (_playingSurahNumber != null) {
        setState(() {
          _playingSurahNumber = null;
          _isSurahPlaying = false;
          _isSurahLoading = false;
        });
      }
    });
    _initStateAsync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final routeCurrent = ModalRoute.of(context)?.isCurrent ?? true;
    final bool active = TickerMode.of(context) && routeCurrent;
    if (_wasTabTickerActive && !active) {
      _pauseRecitingOnLeave(updateUi: true);
    }
    _wasTabTickerActive = active;
  }

  @override
  void deactivate() {
    _pauseRecitingOnLeave(updateUi: false);
    super.deactivate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _isAppForeground = true;
      return;
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _isAppForeground = false;
      _pauseRecitingOnLeave(updateUi: true);
    }
  }


  @override
  void didUpdateWidget(covariant QuranScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.jumpSeq != oldWidget.jumpSeq && _prefsLoaded) {
      final target =
          widget.jumpToPage ?? _wirdBookmarkPage ?? _bookmarkPage ?? _currentPage;
      _launchedFromWirdNotif = true;
      _welcomeModeSheetShown = true;
      unawaited(
        _activateReadingMode(
          _QuranReadingMode.dailyWird,
          overridePage: target,
        ),
      );
    }
  }


  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _readDwellTimer?.cancel();
    _reciteRestartTimer?.cancel();
    _talqeenPauseTimer?.cancel();
    _correctionClipTimer?.cancel();
    _fontSaveDebounce?.cancel();
    _eyeDimSaveDebounce?.cancel();
    _reciteSessionId++;
    _setKeepScreenOn(false);
    _ayahCompleteSub?.cancel();
    _kidsCompleteSub?.cancel();
    _surahAudioSub?.cancel();
    unawaited(OfflineQuranAsrService.instance.stopListening());
    unawaited(_speech.cancel());
    _ayahPlayer.dispose();
    _kidsPlayer.dispose();
    for (final rec in _ayahRecognizers.values) {
      rec.dispose();
    }
    _ayahRecognizers.clear();
    for (final rec in _ayahLongRecognizers.values) {
      rec.dispose();
    }
    _ayahLongRecognizers.clear();
    for (final rec in _wordRecognizers.values) {
      rec.dispose();
    }
    _wordRecognizers.clear();
    _idealReaderTimer?.cancel();
    _reciteElapsedTimer?.cancel();
    for (final sc in _pageScrollControllers.values) {
      sc.dispose();
    }
    _pageScrollControllers.clear();
    _idealReaderListController?.dispose();
    _idealReaderListController = null;
    _reciteOverlayScrollCtrl?.dispose();
    _reciteOverlayScrollCtrl = null;
    _pageController?.dispose();
    super.dispose();
  }


  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = _calmThemeAccent(theme.colorScheme.primary);
    final barColor = _isDarkNightStyle
        ? _darkNightFrameDeep
        : (_isMadinah ? _madinahFrameDark : primary);
    final currentAyahs = _pageMemoryCache[_currentPage];
    final currentSurah = _surahForPage(_currentPage, currentAyahs);
    final isBookmarkedHere = _bookmarkPage == _currentPage ||
        _wirdBookmarkPage == _currentPage ||
        _modeMarkPages[_activeReadingMode] == _currentPage;
    final hasActiveAudio = _playingAyah != null || _playingSurahNumber != null;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _activePaperColor,
        body: SafeArea(
          child: Listener(
            onPointerDown: (e) {
              _activePointers[e.pointer] = e.position;
              if (_activePointers.length == 2) {
                final pts = _activePointers.values.toList();
                _pinchBaseDist = (pts[0] - pts[1]).distance;
                _pinchBaseFont = _fontSize;
                setState(() => _isPinching = true);
              }
            },
            onPointerMove: (e) {
              if (!_activePointers.containsKey(e.pointer)) return;
              _activePointers[e.pointer] = e.position;
              if (_activePointers.length == 2 &&
                  _pinchBaseDist != null &&
                  _pinchBaseFont != null &&
                  _pinchBaseDist! > 12) {
                final pts = _activePointers.values.toList();
                final dist = (pts[0] - pts[1]).distance;
                final nextSize = (_pinchBaseFont! * (dist / _pinchBaseDist!))
                    .clamp(17.0, 40.0);
                if ((nextSize - _fontSize).abs() > 0.25) {
                  setState(() => _fontSize = nextSize);
                }
              }
            },
            onPointerUp: (e) {
              _activePointers.remove(e.pointer);
              if (_activePointers.length < 2 && _isPinching) {
                _pinchBaseDist = null;
                _pinchBaseFont = null;
                setState(() => _isPinching = false);
                _fontSaveDebounce?.cancel();
                _prefs?.setDouble(_prefFontSize, _fontSize);
              }
            },
            onPointerCancel: (e) {
              _activePointers.remove(e.pointer);
              if (_activePointers.length < 2 && _isPinching) {
                _pinchBaseDist = null;
                _pinchBaseFont = null;
                setState(() => _isPinching = false);
                _fontSaveDebounce?.cancel();
                _prefs?.setDouble(_prefFontSize, _fontSize);
              }
            },
            child: Stack(
              children: [
                if (!_prefsLoaded || _pageController == null)
                  Center(child: CircularProgressIndicator(color: primary))
                else if (_isIdealReaderActive && !_isReciteMode && !_isMemTestMode)
                  _buildIdealReaderVerticalMushaf(primary)
                else
                  PageView.builder(
                    controller: _pageController,
                    physics: _isPinching
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    itemCount: _totalPages,
                    onPageChanged: (index) {
                      final p = index + 1;
                      setState(() {
                        _currentPage = p;
                        _selectedAyah = null;
                      });
                      _prefs?.setInt(_prefLastPage, p);
                      _recordModeProgress(p);
                      unawaited(_ensurePageLoaded(p));
                      if (p + 1 <= _totalPages) unawaited(_ensurePageLoaded(p + 1));
                      if (p - 1 >= 1) unawaited(_ensurePageLoaded(p - 1));
                      _disposeRecognizersOutsideWindow(p);
                      _schedulePageReadDwell(p);
                      if (_isReciteMode && _reciteAyah != null && _reciteAyah!.page != p) {
                        // عند تقليب الصفحة أثناء التسميع لا ينهار المستمع — نوقف مؤقتاً بهدوء أو ننتقل للآية الجديدة
                        _cancelReciteRestartTimer();
                        _cancelTalqeenPauseTimer();
                        _syncReciteToPageOnFlip(p);
                      }
                    },
                    itemBuilder: (_, index) => _buildMushafPage(index + 1, primary),
                  ),

                if (_eyeDimLevel > 0.001)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Container(
                        color: const Color(0xFF4A3820).withOpacity(_eyeDimLevel),
                      ),
                    ),
                  ),

                AnimatedPositioned(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  top: _showChrome ? 0 : -72,
                  left: 0,
                  right: 0,
                  child: Material(
                    color: barColor.withOpacity(0.96),
                    elevation: 3,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      child: Row(
                        children: [
                          if (!widget.isEmbeddedTab)
                            IconButton(
                              tooltip: 'رجوع',
                              icon: const Icon(Icons.arrow_forward_rounded, color: Colors.white),
                              onPressed: () => Navigator.of(context).pop(),
                            )
                          else
                            const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'سورة ${currentSurah.name}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.amiri(
                                    fontSize: 17,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                    height: 1.1,
                                  ),
                                ),
                                Text(
                                  _isReciteMode
                                      ? 'ص ${_toArabicDigits(_currentPage)} • جزء ${_toArabicDigits(_juzForPage(_currentPage))} • ${_reciteScopeMode == _ReciteScopeMode.talqeen ? 'تلقين' : 'تسميع'}'
                                      : 'ص ${_toArabicDigits(_currentPage)} • جزء ${_toArabicDigits(_juzForPage(_currentPage))} • ${_activeReadingMode.badgeLabel}',
                                  style: AppTheme.resolveFontStyle(
                                    widget.fontFamily,
                                    fontSize: 11,
                                    color: Colors.white.withOpacity(0.9),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _openReadingModeSheet(primary),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: _activeReadingMode.accent.withOpacity(0.28),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Colors.white.withOpacity(0.55),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _activeReadingMode.icon,
                                    size: 13.5,
                                    color: Colors.white,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _activeReadingMode.badgeLabel,
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 10.8,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'التسميع والتلقين',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.mic_rounded,
                              color: _isReciteMode
                                  ? const Color(0xFF6EE7B7)
                                  : Colors.white,
                            ),
                            onPressed: () => _openReciteSettingsSheet(primary),
                          ),
                          IconButton(
                            tooltip: 'القراء والاستماع',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              hasActiveAudio
                                  ? Icons.graphic_eq_rounded
                                  : Icons.headphones_rounded,
                              color: Colors.white,
                            ),
                            onPressed: () => _openAudioReciterSheet(primary),
                          ),
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              IconButton(
                                tooltip: 'التحميلات بلا نت',
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  _surahDownloadingKeys.isNotEmpty
                                      ? Icons.downloading_rounded
                                      : Icons.download_for_offline_rounded,
                                  color: _surahDownloadingKeys.isNotEmpty
                                      ? const Color(0xFFFDE68A)
                                      : Colors.white,
                                ),
                                onPressed: () => _openOfflineDownloadsSheet(primary),
                              ),
                              if (_surahDownloadingKeys.isNotEmpty ||
                                  _surahDownloadQueue.isNotEmpty)
                                Positioned(
                                  top: 4,
                                  right: 4,
                                  child: IgnorePointer(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 4,
                                        vertical: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFD97706),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                      child: Text(
                                        _toArabicDigits(
                                          _surahDownloadingKeys.length +
                                              _surahDownloadQueue.length,
                                        ),
                                        style: const TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                          height: 1.0,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          IconButton(
                            tooltip: 'بحث واختيار سورة',
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.search_rounded, color: Colors.white),
                            onPressed: () => _openMenuSheet(initialTab: 0),
                          ),
                          IconButton(
                            tooltip: 'العلامات (الورد والقراءة)',
                            icon: Icon(
                              isBookmarkedHere
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_border_rounded,
                              color: Colors.white,
                            ),
                            onPressed: () =>
                                _openBookmarkPickerSheet(_currentPage, null, primary),
                          ),
                          IconButton(
                            tooltip: 'الفهرس والضبط',
                            icon: const Icon(Icons.tune_rounded, color: Colors.white),
                            onPressed: () => _openMenuSheet(initialTab: 0),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                if (_activeReadingMode == _QuranReadingMode.kidsTeacher &&
                    !_isReciteMode &&
                    !_isMemTestMode &&
                    !_isIdealReaderActive)
                  Positioned(
                    bottom: _selectedAyah != null ? 76 : 12,
                    left: 12,
                    right: 12,
                    child: _buildKidsTeacherBar(primary),
                  )
                else if (_isIdealReaderActive && !_isReciteMode && !_isMemTestMode)
                  Positioned(
                    bottom: _selectedAyah != null ? 76 : 14,
                    left: 14,
                    right: 14,
                    child: _buildIdealReaderBar(primary),
                  )
                else if (hasActiveAudio && !_isReciteMode && !_isMemTestMode)
                  Positioned(
                    bottom: _selectedAyah != null ? 74 : 12,
                    left: 12,
                    right: 12,
                    child: _buildAudioMiniBar(primary),
                  ),

                if (_pointPopSeq > 0 && _pointPopText.isNotEmpty)
                  Positioned(
                    top: _reciteBarAtTop ? (_showChrome ? 196 : 148) : null,
                    bottom: _reciteBarAtTop ? null : (_selectedAyah != null ? 210 : 152),
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: Center(
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey<int>(_pointPopSeq),
                          tween: Tween<double>(begin: 0.0, end: 1.0),
                          duration: const Duration(milliseconds: 950),
                          curve: Curves.easeOutCubic,
                          builder: (context, t, child) {
                            final double opacity = t < 0.25
                                ? (t / 0.25)
                                : (1.0 - ((t - 0.25) / 0.75)).clamp(0.0, 1.0);
                            return Opacity(
                              opacity: opacity * 0.88,
                              child: Transform.translate(
                                offset: Offset(0, -46 * t),
                                child: Transform.scale(
                                  scale: 0.88 + 0.16 * (t < 0.35 ? t / 0.35 : 1.0),
                                  child: child,
                                ),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD97706).withOpacity(0.18),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: const Color(0xFFFDE68A).withOpacity(0.45),
                              ),
                            ),
                            child: Text(
                              _pointPopText,
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: const Color(0xFFD97706),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                if (_selectedAyah != null && !_isReciteMode && !_isMemTestMode)
                  Positioned(
                    bottom: 12,
                    left: 12,
                    right: 12,
                    child: Center(
                      child: _buildSelectedAyahActionBar(_selectedAyah!, primary),
                    ),
                  ),

                // شاشة التسميع / اختبر حفظك (تدعم الوضع الداكن أيضاً)
                if (_isReciteMode || _isMemTestMode)
                  Positioned.fill(
                    child: _buildPureWhiteReciteOverlay(primary),
                  ),

                // الأيقونة العائمة الصغيرة الذكية (قابلة للسحب لأي مكان على الشاشة)
                if (_prefsLoaded) _buildFloatingModeButton(primary),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
