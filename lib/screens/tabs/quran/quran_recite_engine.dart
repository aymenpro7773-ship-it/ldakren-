part of '../quran_tab.dart';

// محرك التسميع والتلقين والتصحيح الصوتي (المحلي Sherpa-ONNX + خدمة الجهاز)

extension _QuranReciteEngineExt on _QuranScreenState {
  void _pauseRecitingOnLeave({required bool updateUi}) {
    _cancelReciteRestartTimer();
    _cancelTalqeenPauseTimer();
    _correctionClipTimer?.cancel();
    _stopReciteWatchdog();
    _resumeAfterInterruption = false;
    if (!_isReciteMode &&
        !_isReciteListening &&
        !_speech.isListening &&
        !_localAsrActive &&
        !OfflineQuranAsrService.instance.isStreamAlive) {
      return;
    }
    _setKeepScreenOn(false);
    _reciteSessionId++;
    _speechIsTransitioning = false;
    _reciteActionBusy = false;
    _reciteUserPaused = true;
    _isReciteListening = false;
    _localAsrActive = false;
    if (_isReciteMode) {
      _reciteEngineState = _ReciteEngineState.paused;
    }
    _stopReciteElapsedTimer();
    // استخدام stopListening/cancel لإغلاق الميكروفون وإطفاء المؤشر الأخضر فوراً عند الخروج من التبويب!
    unawaited(OfflineQuranAsrService.instance.stopListening().catchError((_) {}));
    unawaited(_speech.cancel().catchError((_) {}));
    if (_reciteCorrectionPlaying) {
      _reciteCorrectionPlaying = false;
      unawaited(_ayahPlayer.stop().catchError((_) {}));
    }
    if (updateUi && mounted && _isReciteMode) {
      _applyState(() {
        _reciteStatusMsg = 'توقف الاستماع عند مغادرة الصفحة — اضغط 🎙️ للاستمرار';
      });
    }
  }


  // ===== مراقب الجلسة (Watchdog) =====

  /// هل الشاشة ظاهرة فعلاً؟ يغطي التبويبات المبنية بـ IndexedStack / Offstage / PageView
  bool _isScreenOnStage() {
    if (!mounted) return false;
    try {
      bool visible = true;
      context.visitAncestorElements((element) {
        final w = element.widget;
        if ((w is Offstage && w.offstage) ||
            (w is Visibility && !w.visible) ||
            (w is TickerMode && !w.enabled)) {
          visible = false;
          return false;
        }
        return true;
      });
      if (!visible) return false;
      final box = context.findRenderObject();
      final size = MediaQuery.maybeOf(context)?.size;
      if (size != null && box is RenderBox && box.attached && box.hasSize) {
        final dx = box.localToGlobal(Offset.zero).dx;
        if (dx >= size.width - 1 || dx + box.size.width <= 1) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  void _startReciteWatchdog() {
    if (_reciteWatchdogTimer?.isActive == true) return;
    _reciteWatchdogTimer = Timer.periodic(
      const Duration(milliseconds: 800),
      (_) => _onReciteWatchdogTick(),
    );
  }

  void _stopReciteWatchdog() {
    _reciteWatchdogTimer?.cancel();
    _reciteWatchdogTimer = null;
    _watchdogStallTicks = 0;
  }

  void _onReciteWatchdogTick() {
    if (!mounted || !_isReciteMode) {
      _stopReciteWatchdog();
      return;
    }
    if (!_isScreenOnStage()) {
      _pauseRecitingOnLeave(updateUi: true);
      return;
    }
    final state = _reciteEngineState;
    final int inStateMs =
        DateTime.now().difference(_watchdogStateSince).inMilliseconds;
    bool stalled = false;

    if (state == _ReciteEngineState.preparing) {
      // لا تبقَ في "جاري التجهيز" إلى الأبد
      if (inStateMs > 20000 && _talqeenPauseTimer?.isActive != true) {
        _reciteSessionId++;
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'تعذر بدء الاستماع — اضغط 🎙️ للمحاولة مجدداً',
        );
      }
      return;
    }
    if (state == _ReciteEngineState.listening) {
      if (_reciteRestartTimer?.isActive == true || _speechIsTransitioning) {
        return;
      }
      final asr = OfflineQuranAsrService.instance;
      if (_localAsrActive) {
        // انقطاع تدفق الصوت (مكالمة/إشعار/تطبيق آخر أخذ الميكروفون)
        stalled = !asr.isStreamAlive ||
            DateTime.now().difference(asr.lastChunkAt).inMilliseconds > 3500;
      } else {
        stalled = !_speech.isListening && inStateMs > 1500;
      }
    } else if (state == _ReciteEngineState.talqeenPlaying ||
        state == _ReciteEngineState.correctingMistake) {
      // انتهاء/مقاطعة صوت القارئ دون وصول حدث الاكتمال
      stalled = inStateMs > 7000 &&
          !_isAyahLoading &&
          _talqeenPauseTimer?.isActive != true &&
          _ayahPlayer.state != PlayerState.playing;
    }

    _watchdogStallTicks = stalled ? _watchdogStallTicks + 1 : 0;
    if (_watchdogStallTicks < 3) return;
    _watchdogStallTicks = 0;

    if (state != _ReciteEngineState.listening) {
      unawaited(_handleAyahCompleted());
      return;
    }
    _localAsrActive = false;
    if (!_reciteAutoRestart) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'توقف الميكروفون — اضغط 🎙️ للمتابعة',
      );
      return;
    }
    unawaited(() async {
      try {
        await OfflineQuranAsrService.instance.stopListening();
      } catch (_) {}
      _scheduleAutoRestartListen(
        delayMs: 300,
        statusHint: 'انقطع الميكروفون — جاري إعادة تشغيله...',
      );
    }());
  }

  Future<void> _resumeReciteAfterInterruption() async {
    _resumeAfterInterruption = false;
    if (DateTime.now().difference(_interruptedAt).inMinutes >= 2) return;
    // مهلة قصيرة ليعيد النظام تحرير الميكروفون بعد المقاطعة
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted ||
        !_isAppForeground ||
        !_isReciteMode ||
        _reciteEngineState != _ReciteEngineState.paused ||
        !_isScreenOnStage()) {
      return;
    }
    await _resumeReciteSession();
  }

  Future<void> _resumeReciteSession() async {
    final ayah = _reciteAyah;
    if (ayah == null) return;
    if (_reciteScopeMode == _ReciteScopeMode.talqeen &&
        !_talqeenAwaitingRepeat) {
      await _startRecitingFromAyah(ayah, keepCompletedSet: true);
      return;
    }
    _reciteRestartAttempts = 0;
    _transitionReciteState(
      _ReciteEngineState.preparing,
      statusMsg: 'جاري استئناف الاستماع...',
    );
    await _beginSpeechListen(isRestart: true);
  }

  /// يطبّق تغيير الوضع من ورقة الإعدادات على الجلسة الجارية فعلياً
  Future<void> _applyReciteSettingsAfterSheet({
    required _ReciteScopeMode scopeBefore,
    required bool listenOnlyBefore,
    required bool wasListening,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 400));
    final ayah = _reciteAyah;
    if (!mounted ||
        !_isReciteMode ||
        ayah == null ||
        _reciteEngineState != _ReciteEngineState.paused ||
        !_isScreenOnStage()) {
      return;
    }
    if (scopeBefore != _reciteScopeMode ||
        listenOnlyBefore != _reciteTalqeenListenOnly) {
      await _startRecitingFromAyah(ayah, keepCompletedSet: true);
    } else if (wasListening) {
      await _resumeReciteSession();
    }
  }

  // ===== التسميع والتلقين والتصحيح الصوتي المتواصل =====

  Future<void> _persistRecitePrefs() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    await prefs.setInt(_prefReciteScope, _reciteScopeMode.index);
    await prefs.setInt(_prefReciteHideMode, _reciteHideMode.index);
    await prefs.setBool(_prefReciteAutoCorrect, _reciteAutoCorrectOnMistake);
    await prefs.setBool(_prefReciteAutoResume, _reciteAutoResumeAfterCorrect);
    await prefs.setBool(_prefReciteAutoRestart, _reciteAutoRestart);
    await prefs.setBool(_prefReciteHintFirstLetter, _reciteHintFirstLetter);
    await prefs.setString(_prefAyahFallbackReciterId, _lastAyahReciterId);
    await prefs.setInt(_prefReciteTalqeenRepeats, _reciteTalqeenRepeats);
    await prefs.setBool(_prefReciteTalqeenListenOnly, _reciteTalqeenListenOnly);
    await prefs.setDouble(_prefReciteAudioRate, _reciteAudioRate);
    await prefs.setBool(_prefRecitePreferOffline, _recitePreferOffline);
    await prefs.setBool(_prefReciteFullAyahOnMistake, _reciteFullAyahOnMistake);
    await prefs.setBool(_prefReciteUseLocalAsr, _reciteUseLocalAsr);
    await prefs.setBool(_prefReciteLocalAsrUserDisabled, _localAsrUserDisabled);
    await prefs.setString(_prefReciteReplyReciterId, _reciteReplyReciterId);
    await prefs.setInt(_prefReciteTotalPoints, _reciteTotalPoints);
    await prefs.setBool(_prefReciteVibrateOnMistake, _reciteVibrateOnMistake);
    await prefs.setBool(_prefReciteSilentCorrection, _reciteSilentCorrection);
    await prefs.setInt(_prefReciteAdvanceDelayMs, _reciteAdvanceDelayMs);
    await prefs.setInt(_prefReciteRepeatWaitMs, _reciteRepeatWaitMs);
    await prefs.setBool(_prefReciteManualNextAfterAyah, _reciteManualNextAfterAyah);
    await prefs.setBool(_prefReciteBeepOnTurn, _reciteBeepOnTurn);
    await prefs.setBool(_prefReciteShowWhileListening, _reciteShowWhileListening);
    await prefs.setBool(_prefReciteLenientMode, _reciteLenientMode);
    await prefs.setBool(_prefReciteLessonDone, _reciteLessonDone);
    await prefs.setBool('quran_recite_offline_tts_fallback_v1', _reciteOfflineTtsFallback);
  }

  void _saveReciteResumeSpot(_QuranAyah ayah) {
    _reciteLastPage = ayah.page;
    _reciteLastAyahKey = ayah.key;
    _reciteLastSurahNum = ayah.surahNumber;
    _reciteLastAyahNum = ayah.numberInSurah;
    final prefs = _prefs;
    if (prefs != null) {
      unawaited(prefs.setInt(_prefReciteLastPage, ayah.page));
      unawaited(prefs.setString(_prefReciteLastAyahKey, ayah.key));
      unawaited(prefs.setInt(_prefReciteLastSurahNum, ayah.surahNumber));
      unawaited(prefs.setInt(_prefReciteLastAyahNum, ayah.numberInSurah));
    }
  }

  void _awardAyahPoint(_QuranAyah ayah) {
    if (_reciteAwardedKeys.contains(ayah.key)) return;
    _reciteAwardedKeys.add(ayah.key);
    final int earned = math.max(2, 10 - _reciteAyahMistakes * 3);
    _reciteAyahMistakes = 0;
    _reciteTotalPoints += earned;
    _reciteSessionEarnedPoints += earned;
    _pointPopSeq++;
    _pointPopText = '⭐ +${_toArabicDigits(earned)}';
    final prefs = _prefs;
    if (prefs != null) {
      unawaited(prefs.setInt(_prefReciteTotalPoints, _reciteTotalPoints));
    }
  }

  Future<void> _refreshLocalAsrAvailability() async {
    bool ready = false;
    try {
      ready = await OfflineQuranAsrService.instance.isModelDownloaded();
    } catch (_) {
      ready = false;
    }
    if (!mounted) return;
    if (ready) {
      final verify = await OfflineQuranAsrService.instance.verifyEngineHealth();
      if (!mounted) return;
      // بمجرد ثبوت سلامة الحزمة: فعّلها تلقائياً بنت وبدون نت ما لم يوقفها المستخدم يدوياً من الإعدادات!
      final bool autoEnable = verify.ok && !_localAsrUserDisabled;
      if (autoEnable && !_reciteUseLocalAsr) {
        _reciteUseLocalAsr = true;
        unawaited(_prefs?.setBool(_prefReciteUseLocalAsr, true));
      }
      _applyState(() {
        _localAsrDownloaded = verify.ok;
        if (autoEnable) _reciteUseLocalAsr = true;
        _localAsrStatusMsg = verify.summary;
      });
    } else {
      _applyState(() {
        _localAsrDownloaded = false;
        _localAsrStatusMsg = null;
      });
    }
  }

  Future<void> _startLocalAsrDownload(
    void Function(VoidCallback) setSheetState,
  ) async {
    if (_localAsrDownloading) return;
    void syncUi(VoidCallback fn) {
      if (mounted) {
        _applyState(fn);
      }
      try {
        setSheetState(() {});
      } catch (_) {}
    }

    syncUi(() {
      _localAsrDownloading = true;
      _localAsrDownloadProgress = 0.0;
      _localAsrReceivedBytes = 0;
      _localAsrTotalBytes = OfflineQuranAsrService.totalModelBytes;
      _localAsrStatusMsg = 'جاري الاتصال لتحميل النموذج القرآني...';
    });

    bool ok = false;
    try {
      ok = await OfflineQuranAsrService.instance.downloadModel(
        onProgress: (p) {
          syncUi(() {
            _localAsrDownloadProgress = p.progress;
            _localAsrReceivedBytes = p.receivedBytes;
            _localAsrTotalBytes = p.totalBytes;
            _localAsrStatusMsg = p.statusLabel;
          });
        },
        onError: (msg) {
          syncUi(() {
            _localAsrStatusMsg = msg;
          });
        },
      );
    } catch (_) {
      ok = false;
      syncUi(() {
        _localAsrStatusMsg = 'تعذر إكمال التحميل — تأكد من الإنترنت وحاول مجدداً';
      });
    }
    String verifiedMsg = 'تم التفعيل بنجاح — يعمل الآن بدون نت ✓';
    if (ok) {
      syncUi(() {
        _localAsrStatusMsg = 'جاري فحص سلامة الحزمة وتشغيل المحرك...';
      });
      final verify = await OfflineQuranAsrService.instance.verifyEngineHealth();
      if (!verify.ok) {
        ok = false;
        verifiedMsg = verify.summary;
      } else {
        verifiedMsg = verify.summary;
      }
    }
    syncUi(() {
      _localAsrDownloading = false;
      if (ok) {
        _localAsrDownloaded = true;
        _localAsrUserDisabled = false;
        _reciteUseLocalAsr = true;
        _localAsrDownloadProgress = 1.0;
        _localAsrStatusMsg = verifiedMsg;
      } else {
        _localAsrDownloaded = false;
        _localAsrStatusMsg = verifiedMsg;
      }
    });
    if (ok) {
      unawaited(_persistRecitePrefs());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF0F766E),
            content: Text(
              verifiedMsg,
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                color: Colors.white,
                fontSize: 13,
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _confirmDeleteLocalAsr(
    BuildContext ctx,
    void Function(VoidCallback) setSheetState,
  ) async {
    final confirmed = await showDialog<bool>(
      context: ctx,
      builder: (dCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف نموذج التسميع بدون نت؟'),
          content: Text(
            'سيتم تحرير ~${_toArabicDigits(OfflineQuranAsrService.totalModelMb.round())} ميجابايت من مساحة الهاتف، وسيستمر التسميع بالوضع القياسي عبر الإنترنت. يمكنك إعادة تحميله متى شئت.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text(
                'حذف',
                style: TextStyle(color: Colors.redAccent),
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    await OfflineQuranAsrService.instance.deleteModel();
    if (!mounted) return;
    _applyState(() {
      _localAsrDownloaded = false;
      _localAsrActive = false;
      _localAsrDownloadProgress = 0.0;
      _localAsrReceivedBytes = 0;
      _localAsrStatusMsg = null;
    });
    try {
      setSheetState(() {});
    } catch (_) {}
  }

  void _cancelReciteRestartTimer() {
    _reciteRestartTimer?.cancel();
    _reciteRestartTimer = null;
  }

  void _cancelTalqeenPauseTimer() {
    _talqeenPauseTimer?.cancel();
    _talqeenPauseTimer = null;
  }

  void _prefetchNextPageIfNeeded(_QuranAyah ayah) {
    final pageList = _pageMemoryCache[ayah.page];
    if (pageList == null || pageList.isEmpty) return;
    final idx = pageList.indexWhere((a) => a.key == ayah.key);
    if (idx != -1 && pageList.length - idx <= 6 && ayah.page + 1 <= _totalPages) {
      if (!_pageMemoryCache.containsKey(ayah.page + 1)) {
        unawaited(_ensurePageLoaded(ayah.page + 1));
      }
    }
  }

  _QuranAyah? _findNextAyahInCache(_QuranAyah current) {
    final pageList = _pageMemoryCache[current.page];
    if (pageList != null) {
      final idx = pageList.indexWhere((a) => a.key == current.key);
      if (idx != -1 && idx + 1 < pageList.length) {
        return pageList[idx + 1];
      }
    }
    final nextPage = current.page + 1;
    if (nextPage <= _totalPages) {
      final nextList = _pageMemoryCache[nextPage];
      if (nextList != null && nextList.isNotEmpty) {
        return nextList.first;
      }
    }
    return null;
  }

  /// دالة انتقال مركزية وحيدة لقفل الحالة (Single State Machine)
  /// تضبط جميع المؤشرات وبوابة كتم الصوت وتجميد عداد الأخطاء في مكان واحد.
  void _transitionReciteState(
    _ReciteEngineState next, {
    String? statusMsg,
    bool keepMistakeStop = false,
  }) {
    final prev = _reciteEngineState;
    _reciteEngineState = next;

    if (next != _ReciteEngineState.listening) {
      _cancelReciteRestartTimer();
      // تجميد عداد الأخطاء فوراً خارج وضع الاستماع الفعلي
      _reciteMistakeStreak = 0;
    }
    if (next == _ReciteEngineState.idle ||
        next == _ReciteEngineState.paused ||
        next == _ReciteEngineState.listening) {
      _cancelTalqeenPauseTimer();
      _correctionClipTimer?.cancel();
    }

    // بوابة كتم/استئناف فورية لنفس جلسة الميكروفون المحلية (صفر إطفاء/إعادة تشغيل!)
    if (OfflineQuranAsrService.instance.isStreamAlive) {
      if (next == _ReciteEngineState.listening) {
        final int graceMs =
            (prev == _ReciteEngineState.talqeenPlaying ||
                    prev == _ReciteEngineState.correctingMistake)
                ? 450
                : 120;
        OfflineQuranAsrService.instance.setCaptureMuted(
          false,
          unmuteGraceMs: graceMs,
        );
        _reciteMistakeFreezeUntil =
            DateTime.now().add(Duration(milliseconds: graceMs + 420));
        _localAsrActive = true;
      } else {
        OfflineQuranAsrService.instance.setCaptureMuted(true);
      }
    } else if (next == _ReciteEngineState.listening &&
        (prev == _ReciteEngineState.talqeenPlaying ||
            prev == _ReciteEngineState.correctingMistake)) {
      // تجميد قصير جداً بعد انتهاء صوت الشيخ حتى لا يسبب صدى السماعة خطأً وهمياً في أول كلمة
      _reciteMistakeFreezeUntil =
          DateTime.now().add(const Duration(milliseconds: 650));
    }

    if (prev != next) {
      _watchdogStateSince = DateTime.now();
      _watchdogStallTicks = 0;
    }
    if (next == _ReciteEngineState.idle || next == _ReciteEngineState.paused) {
      _stopReciteWatchdog();
      // الإيقاف يعني إغلاق الميكروفون فعلياً لا مجرد كتمه
      _localAsrActive = false;
      unawaited(
          OfflineQuranAsrService.instance.stopListening().catchError((_) {}));
      if (_speech.isListening) {
        unawaited(_speech.cancel().catchError((_) {}));
      }
    } else {
      _startReciteWatchdog();
    }

    final bool activeMode = next != _ReciteEngineState.idle;
    final bool keepAwake = next == _ReciteEngineState.preparing ||
        next == _ReciteEngineState.listening ||
        next == _ReciteEngineState.talqeenPlaying ||
        next == _ReciteEngineState.correctingMistake;
    _setKeepScreenOn(keepAwake);
    final bool listening = next == _ReciteEngineState.listening;
    final bool playingAudio = next == _ReciteEngineState.talqeenPlaying ||
        next == _ReciteEngineState.correctingMistake;
    final bool paused = next == _ReciteEngineState.paused;
    final bool mistakeFlag =
        next == _ReciteEngineState.correctingMistake || keepMistakeStop;

    void applyFlags() {
      _isReciteMode = activeMode;
      _isReciteListening = listening;
      _reciteCorrectionPlaying = playingAudio;
      _reciteUserPaused = paused;
      _reciteMistakeStop = mistakeFlag;
      if (statusMsg != null) {
        _reciteStatusMsg = statusMsg;
      }
    }

    if (next == _ReciteEngineState.listening) {
      _startReciteElapsedTimer();
    } else if (next == _ReciteEngineState.idle || next == _ReciteEngineState.paused) {
      _stopReciteElapsedTimer();
    }

    if (mounted) {
      _applyState(applyFlags);
    } else {
      applyFlags();
    }
  }

  void _onLocalAsrTranscript(String text, bool isFinal) {
    _onLocalAsrTranscriptWithSeq(text, isFinal, _lastLocalUtteranceSeq);
  }

  void _onLocalAsrTranscriptWithSeq(String text, bool isFinal, int utteranceSeq) {
    if (!mounted || !_wasTabTickerActive || !_isAppForeground || !_isReciteMode) {
      unawaited(OfflineQuranAsrService.instance.stopListening().catchError((_) {}));
      return;
    }
    if (_reciteEngineState != _ReciteEngineState.listening) return;
    if (utteranceSeq > 0 && utteranceSeq != _lastLocalUtteranceSeq) {
      _lastLocalUtteranceSeq = utteranceSeq;
      _localSkipTokensForSeq = 0;
      // مقطع صوتي جديد يبدأ دائماً من آخر كلمة مؤكدة
      _utteranceAnchorAyahKey = _reciteAyah?.key;
      _utteranceAnchorWordIdx = _reciteMatchedCount;
    }
    try {
      _processReciteTranscript(
        text,
        isFinal: isFinal,
        fromLocalAsr: true,
        sessionId: _reciteSessionId,
      );
    } catch (_) {}
  }

  void _onLocalAsrError(String errMsg) {
    if (!mounted || _reciteEngineState != _ReciteEngineState.listening) return;
    final bool shouldFallback = errMsg.contains('توقف') ||
        errMsg.contains('تعذر') ||
        errMsg.contains('غير متاح');
    if (shouldFallback && _localAsrActive) {
      _localAsrActive = false;
      _applyState(() {
        _reciteStatusMsg = errMsg;
      });
      if (_reciteAutoRestart &&
          !_reciteUserPaused &&
          !_reciteMistakeStop &&
          !_reciteCorrectionPlaying) {
        _scheduleAutoRestartListen(delayMs: 360, statusHint: errMsg);
      }
      return;
    }
    _applyState(() {
      _reciteStatusMsg = errMsg;
    });
  }

  void _scheduleAutoRestartListen({int delayMs = 420, String? statusHint}) {
    final bool isActiveEngine =
        _reciteEngineState == _ReciteEngineState.listening ||
        _reciteEngineState == _ReciteEngineState.preparing;
    if (!mounted ||
        !_wasTabTickerActive ||
        !_isAppForeground ||
        !_isReciteMode ||
        _localAsrActive ||
        !isActiveEngine ||
        _reciteUserPaused ||
        _reciteMistakeStop ||
        _reciteCorrectionPlaying ||
        !_reciteAutoRestart ||
        _reciteAyah == null ||
        (_reciteScopeMode == _ReciteScopeMode.talqeen && !_talqeenAwaitingRepeat)) {
      return;
    }
    if (_reciteRestartAttempts >= 8) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'تعذر سماعك بعد عدة محاولات — اقترب من الميكروفون ثم اضغط 🎙️',
      );
      return;
    }
    _cancelReciteRestartTimer();
    final int expectedSession = _reciteSessionId;
    if (statusHint != null && mounted) {
      _applyState(() => _reciteStatusMsg = statusHint);
    }
    _reciteRestartTimer = Timer(
        Duration(milliseconds: delayMs + _reciteRestartAttempts * 180), () {
      if (!mounted ||
          !_wasTabTickerActive ||
          !_isAppForeground ||
          expectedSession != _reciteSessionId ||
          !_isReciteMode ||
          _localAsrActive ||
          _reciteUserPaused ||
          _reciteMistakeStop ||
          _reciteCorrectionPlaying ||
          _reciteAyah == null) {
        return;
      }
      _reciteRestartAttempts++;
      unawaited(_beginSpeechListen(isRestart: true));
    });
  }

  String _maskWordForRecite(String token) {
    if (!_reciteHintFirstLetter) return '••••';
    final trimmed = token.trim();
    if (trimmed.isEmpty) return '••';
    final match = RegExp(r'[ء-يٱ]').firstMatch(trimmed);
    final first = match?.group(0) ?? String.fromCharCode(trimmed.runes.first);
    return '$first•••';
  }

  bool _shouldMaskWord({
    required _QuranAyah ayah,
    required int wordIdx,
    required int totalWords,
    required bool isActiveAyah,
    required int ayahIndexOnPage,
    required int pageAyahCount,
  }) {
    if (_reciteScopeMode == _ReciteScopeMode.guidedFollow) return false;
    if (_reciteHideMode == _ReciteHideMode.none) return false;
    if (_reciteCompletedKeys.contains(ayah.key) && !isActiveAyah) return false;
    if (isActiveAyah && _reciteRevealedIndices.contains(wordIdx)) return false;

    switch (_reciteHideMode) {
      case _ReciteHideMode.none:
        return false;
      case _ReciteHideMode.firstWordOnly:
        return wordIdx >= 1;
      case _ReciteHideMode.firstTwoWords:
        return wordIdx >= 2;
      case _ReciteHideMode.halfAyah:
        final int visibleCount = (totalWords + 1) ~/ 2;
        return wordIdx >= visibleCount;
      case _ReciteHideMode.currentAyah:
        return isActiveAyah;
      case _ReciteHideMode.halfPage:
        if (isActiveAyah) return true;
        final int halfPageIdx = (pageAyahCount / 2).floor();
        return ayahIndexOnPage >= halfPageIdx;
      case _ReciteHideMode.fullPage:
        return true;
    }
  }

  void _revealNextHintWord() {
    final ayah = _reciteAyah;
    if (ayah == null) return;
    if (_reciteScopeMode == _ReciteScopeMode.guidedFollow ||
        _reciteHideMode == _ReciteHideMode.none) {
      _applyState(() => _reciteStatusMsg = 'النص ظاهر بالكامل حالياً');
      return;
    }

    final pageList = _pageMemoryCache[ayah.page] ?? const <_QuranAyah>[];
    final int ayahIdxOnPage = pageList.indexWhere((a) => a.key == ayah.key);
    final int totalWords = _reciteExpectedWords.length;

    int? targetIdx;
    // ابحث عن أول كلمة مخفية فعلياً بدايةً من موضع القراءة الحالي
    for (int i = _reciteMatchedCount; i < totalWords; i++) {
      final stillHidden = _shouldMaskWord(
        ayah: ayah,
        wordIdx: i,
        totalWords: totalWords,
        isActiveAyah: true,
        ayahIndexOnPage: ayahIdxOnPage < 0 ? 0 : ayahIdxOnPage,
        pageAyahCount: pageList.length,
      );
      if (stillHidden) {
        targetIdx = i;
        break;
      }
    }
    // احتياطياً ابحث من بداية الآية
    if (targetIdx == null) {
      for (int i = 0; i < totalWords; i++) {
        final stillHidden = _shouldMaskWord(
          ayah: ayah,
          wordIdx: i,
          totalWords: totalWords,
          isActiveAyah: true,
          ayahIndexOnPage: ayahIdxOnPage < 0 ? 0 : ayahIdxOnPage,
          pageAyahCount: pageList.length,
        );
        if (stillHidden) {
          targetIdx = i;
          break;
        }
      }
    }

    if (targetIdx == null) {
      _applyState(() => _reciteStatusMsg = 'كل كلمات الآية ظاهرة الآن ✓');
      return;
    }

    HapticFeedback.selectionClick();
    final revealedWord = _reciteExpectedWords[targetIdx];
    _applyState(() {
      _reciteRevealedIndices.add(targetIdx!);
      _reciteSessionHints++;
      _reciteStatusMsg = 'تلميح: «$revealedWord»';
    });
  }

  List<_SurahInfo> _surahsOnPage(int page, List<_QuranAyah>? ayahs) {
    if (ayahs == null || ayahs.isEmpty) {
      return <_SurahInfo>[_surahForPage(page, ayahs)];
    }
    final seen = <int>{};
    final out = <_SurahInfo>[];
    for (final a in ayahs) {
      if (seen.add(a.surahNumber)) {
        out.add(_surahByNumber(a.surahNumber));
      }
    }
    return out.isEmpty ? <_SurahInfo>[_surahForPage(page, ayahs)] : out;
  }

  _QuranAyah? _firstAyahOfSurahOnPage(
    List<_QuranAyah>? ayahs,
    int surahNum, {
    bool allowFallbackToPageFirst = false,
  }) {
    if (ayahs == null || ayahs.isEmpty) return null;
    // الأولوية: الآية رقم 1 من السورة المختارة على الصفحة (حتى لو كانت أسفل الصفحة)
    for (final a in ayahs) {
      if (a.surahNumber == surahNum && a.numberInSurah == 1) return a;
    }
    for (final a in ayahs) {
      if (a.surahNumber == surahNum) return a;
    }
    return allowFallbackToPageFirst ? ayahs.first : null;
  }

  /// يعيد الآية الأولى الفعلية للسورة (سورة:1) بدقة عالية دون القفز للسورة السابقة أعلى الصفحة.
  Future<_QuranAyah?> _findExactSurahStartAyah(int surahNum) async {
    final sNum = surahNum.clamp(1, 114);
    final info = _surahByNumber(sNum);

    // 1) البحث المباشر في بيانات المصحف المحلي الكامل (أدق مصدر ولا يتأثر بتفاوت أرقام الصفحات)
    final offline = _offlineAllAyahs;
    if (offline != null && offline.isNotEmpty) {
      for (final a in offline) {
        if (a.surahNumber == sNum && a.numberInSurah == 1) return a;
      }
    }

    // 2) البحث في صفحة البداية والصفحات المجاورة لها عند الاعتماد على الشبكة
    final candidates = <int>[
      info.startPage,
      if (info.startPage + 1 <= _totalPages) info.startPage + 1,
      if (info.startPage - 1 >= 1) info.startPage - 1,
    ];
    for (final p in candidates) {
      await _ensurePageLoaded(p);
      final list = _pageMemoryCache[p];
      if (list == null) continue;
      for (final a in list) {
        if (a.surahNumber == sNum && a.numberInSurah == 1) return a;
      }
    }
    return _firstAyahOfSurahOnPage(_pageMemoryCache[info.startPage], sNum);
  }

  List<String> _extractReciteWords(_QuranAyah ayah) {
    final rawTokens = _cleanAyahText(ayah)
        .split(RegExp(r'\s+'))
        .where((t) => t.trim().isNotEmpty)
        .toList();
    return rawTokens
        .where((t) => _normalizeQuranWordForms(t).isNotEmpty)
        .toList(growable: false);
  }

  Future<bool> _ensureSpeechReady() async {
    if (_speechInitialized && _speech.isAvailable) return true;
    try {
      final ok = await _speech.initialize(
        onStatus: (status) {
          if (!mounted || !_wasTabTickerActive || !_isAppForeground) {
            if (status == 'listening') {
              unawaited(_speech.cancel().catchError((_) {}));
            }
            return;
          }
          if (!_isReciteMode || _reciteUserPaused) {
            if (status == 'listening') {
              unawaited(_speech.cancel().catchError((_) {}));
            }
            return;
          }
          if (status == 'listening') {
            _speechIsTransitioning = false;
            _lastListenStartedAt = DateTime.now();
            if (_reciteEngineState == _ReciteEngineState.preparing) {
              _transitionReciteState(
                _ReciteEngineState.listening,
                statusMsg: _reciteScopeMode == _ReciteScopeMode.talqeen
                    ? 'دورك الآن 🎙️ ردّد الآية'
                    : 'يستمع الآن... اقرأ براحتك',
              );
            } else if (!_isReciteListening && mounted) {
              _applyState(() => _isReciteListening = true);
            }
            return;
          }
          if (status == 'done' || status == 'notListening') {
            // حدث متأخر من جلسة قديمة بينما الجلسة الجديدة تعمل
            if (_speechIsTransitioning || _speech.isListening) return;
            final startedAt = _lastListenStartedAt;
            if (status == 'notListening' &&
                startedAt != null &&
                DateTime.now().difference(startedAt).inMilliseconds < 950) {
              return;
            }
            final bool shouldKeepGoing = _reciteAutoRestart &&
                !_reciteUserPaused &&
                !_reciteMistakeStop &&
                !_reciteCorrectionPlaying &&
                _reciteAyah != null &&
                (_reciteScopeMode != _ReciteScopeMode.talqeen ||
                    _talqeenAwaitingRepeat);
            if (shouldKeepGoing) {
              _scheduleAutoRestartListen(
                delayMs: 220,
                statusHint: 'يستمع... أكمل القراءة',
              );
            } else if (_isReciteListening) {
              _transitionReciteState(_ReciteEngineState.paused);
            }
          }
        },
        onError: (SpeechRecognitionError err) {
          try {
          if (!mounted || !_wasTabTickerActive || !_isAppForeground) {
            unawaited(_speech.cancel().catchError((_) {}));
            return;
          }
          if (!_isReciteMode || _reciteUserPaused) return;
          final msg = err.errorMsg.toLowerCase();
          final bool isFatalPermission = msg.contains('permission');
          final bool isNetworkErr = msg.contains('network');
          final bool isLanguageErr = msg.contains('language') ||
              msg.contains('locale') ||
              msg.contains('not_available');
          final bool isRecoverable = msg.contains('no_match') ||
              msg.contains('speech_timeout') ||
              msg.contains('timeout') ||
              msg.contains('busy') ||
              msg.contains('client') ||
              msg.contains('recognizer') ||
              msg.contains('audio');

          // إذا رفض الجهاز localeId محدد (شائع في بعض هواتف Samsung)، انتقل تلقائياً للغة النظام
          if (isLanguageErr && !_speechUseSystemLocale) {
            _speechUseSystemLocale = true;
            _scheduleAutoRestartListen(
              delayMs: 420,
              statusHint: 'جاري تشغيل الميكروفون بالوضع التلقائي...',
            );
            return;
          }

          // تبديل ذكي محافظ بين الإنترنت وبدون نت (محاولة واحدة فقط عند انقطاع الشبكة الفعلي)
          if (isNetworkErr && !_recitePreferOffline && !_speechTriedOfflineFallback) {
            _speechTriedOfflineFallback = true;
            _scheduleAutoRestartListen(
              delayMs: 450,
              statusHint: 'جاري الاستماع بالوضع المحلي المستقر...',
            );
            return;
          }
          if (isNetworkErr &&
              _recitePreferOffline &&
              _speechNetworkRetryCount < 1) {
            _speechNetworkRetryCount++;
            _scheduleAutoRestartListen(
              delayMs: 520,
              statusHint: 'إعادة محاولة الاستماع...',
            );
            return;
          }

          if (isRecoverable &&
              !_speechIsTransitioning &&
              _reciteAutoRestart &&
              !_reciteUserPaused &&
              !_reciteMistakeStop &&
              !_reciteCorrectionPlaying) {
            final bool isSilentRestart =
                msg.contains('no_match') || msg.contains('speech_timeout');
            final int waitMs =
                msg.contains('busy') ? 850 : (isSilentRestart ? 240 : 420);
            _scheduleAutoRestartListen(
              delayMs: waitMs,
              statusHint: isSilentRestart ? null : 'يستمع... اقرأ بهدوء',
            );
            return;
          }

          String friendly;
          if (isFatalPermission) {
            friendly = 'يرجى السماح بصلاحية الميكروفون للتسميع';
          } else if (isLanguageErr || msg.contains('recognizer')) {
            friendly =
                'تحقق من تحديث خدمات Google الصوتية وتثبيت حزمة اللغة العربية على الجهاز';
          } else if (isNetworkErr) {
            friendly =
                'يلزم اتصال إنترنت أو حزمة لغة عربية مثبتة للاستماع على هذا الجهاز';
          } else {
            friendly = 'توقف الميكروفون مؤقتاً — اضغط 🎙️ للاستمرار';
          }
          _speechIsTransitioning = false;
          _cancelReciteRestartTimer();
          if (isFatalPermission) {
            _transitionReciteState(
              _ReciteEngineState.paused,
              statusMsg: friendly,
            );
          } else {
            _transitionReciteState(
              _ReciteEngineState.paused,
              statusMsg: (!_reciteMistakeStop && !_reciteCorrectionPlaying)
                  ? friendly
                  : null,
              keepMistakeStop: _reciteMistakeStop,
            );
          }
          } catch (_) {
            _speechIsTransitioning = false;
          }
        },
      );
      _speechInitialized = ok;
      if (ok) {
        try {
          final locales = await _speech.locales();
          final arSa = locales.where(
            (l) => l.localeId.toLowerCase().replaceAll('-', '_') == 'ar_sa',
          );
          final anyAr = locales.where(
            (l) => l.localeId.toLowerCase().startsWith('ar'),
          );
          if (arSa.isNotEmpty) {
            _speechLocaleId = arSa.first.localeId;
            _speechUseSystemLocale = false;
          } else if (anyAr.isNotEmpty) {
            _speechLocaleId = anyAr.first.localeId;
            _speechUseSystemLocale = false;
          } else {
            // لا توجد عربية صريحة في locales() — اترك الخيار التلقائي عند الحاجة مع تجربة ar_SA أولاً
            _speechLocaleId = 'ar_SA';
          }
        } catch (_) {
          _speechLocaleId = 'ar_SA';
        }
      }
      return ok;
    } catch (_) {
      return false;
    }
  }

  Future<void> _startRecitingFromAyah(
    _QuranAyah ayah, {
    bool resetProgress = true,
    bool autoStartListen = true,
    bool keepCompletedSet = false,
    int startWordIdx = 0,
    bool skipOfflineCheck = false,
  }) async {
    _cancelReciteRestartTimer();
    _cancelTalqeenPauseTimer();
    final int mySession = ++_reciteSessionId;

    await _stopAyahPlayback(updateUi: false);
    if (_playingSurahNumber != null) {
      await _stopSurahPlayback();
    }
    if (_isIdealReaderActive) {
      await _stopIdealReader();
    }

    final words = _extractReciteWords(ayah);
    if (words.isEmpty) return;

    if (!mounted || mySession != _reciteSessionId) return;
    if (!_wasTabTickerActive) {
      // عند البدء من ورقة سفلية: انتظر إطاراً حتى تعود الشاشة نشطة
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || mySession != _reciteSessionId) return;
    }
    _prefetchNextPageIfNeeded(ayah);
    _saveReciteResumeSpot(ayah);

    final bool isTalqeenMode = _reciteScopeMode == _ReciteScopeMode.talqeen;

    _applyState(() {
      _isReciteMode = true;
      _isMemTestMode = false;
      _reciteAyah = ayah;
      _reciteExpectedWords = words;
      if (resetProgress) {
        final int clampedStart = startWordIdx.clamp(0, words.length - 1);
        _reciteMatchedCount = clampedStart;
        _reciteRevealedIndices.clear();
        _reciteSlightDiffIndices.clear();
        _speechConsumedTokenCount = 0;
        _speechAyahBaseMatched = clampedStart;
        _utteranceAnchorAyahKey = ayah.key;
        _utteranceAnchorWordIdx = clampedStart;
        _reciteLastHeardWords = '';
        _reciteAyahMistakes = 0;
        if (!keepCompletedSet) {
          _reciteCompletedKeys.clear();
          _reciteAwardedKeys.clear();
          _reciteSessionEarnedPoints = 0;
          _reciteSessionMistakes = 0;
          _reciteSessionHints = 0;
          _reciteMistakesLog.clear();
          _reciteElapsedSeconds = 0;
        }
      }
      _reciteMistakeWordIndex = null;
      _reciteMistakeStop = false;
      _talqeenAwaitingRepeat = false;
      _talqeenRemainingRepeats = isTalqeenMode ? _reciteTalqeenRepeats : 0;
      _reciteRestartAttempts = 0;
      _selectedAyah = null;
    });
    // الانتقال بعد تحديث الآية حتى لا يعيد onPageChanged المؤشر لأول الصفحة
    if (ayah.page != _currentPage) {
      _jumpToPage(ayah.page);
    }

    if (!autoStartListen) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'جاهز — اضغط 🎙️ لبدء التسميع',
      );
    } else if (isTalqeenMode) {
      final recName = _resolveAyahReciter().name;
      _transitionReciteState(
        _ReciteEngineState.talqeenPlaying,
        statusMsg:
            'استمع للتلقين ($recName • ${_toArabicDigits(_reciteTalqeenRepeats)}×)',
      );
    } else {
      _transitionReciteState(
        _ReciteEngineState.preparing,
        statusMsg: 'جاري تجهيز الميكروفون...',
      );
    }

    if (!autoStartListen) {
      if (OfflineQuranAsrService.instance.isStreamAlive) {
        OfflineQuranAsrService.instance.setCaptureMuted(true);
      }
      return;
    }

    if (isTalqeenMode) {
      // في التلقين مع البث المحلي: اكتم البوابة فقط دون إغلاق جلسة الميكروفون!
      if (OfflineQuranAsrService.instance.isStreamAlive) {
        _transitionReciteState(
          _ReciteEngineState.talqeenPlaying,
          statusMsg:
              'استمع للتلقين (${_resolveAyahReciter().name} • ${_toArabicDigits(_reciteTalqeenRepeats)}×)',
        );
      } else {
        _localAsrActive = false;
        _transitionReciteState(
          _ReciteEngineState.talqeenPlaying,
          statusMsg:
              'استمع للتلقين (${_resolveAyahReciter().name} • ${_toArabicDigits(_reciteTalqeenRepeats)}×)',
        );
        try {
          await _speech.stop();
        } catch (_) {}
      }
      if (!mounted || !_isReciteMode || mySession != _reciteSessionId) return;
      await _playAyah(ayah, keepReciteMode: true);
      return;
    }

    // إذا كان النموذج القرآني المحلي محمّلاً ولم يوقفه المستخدم يدوياً، اعتمد عليه دائماً (بنت وبدون نت)!
    final bool localReady =
        !_localAsrUserDisabled &&
        _reciteUseLocalAsr &&
        await OfflineQuranAsrService.instance.isModelDownloaded();
    if (!mounted || !_isReciteMode || mySession != _reciteSessionId) return;
    if (localReady) {
      _localAsrDownloaded = true;
      await _beginSpeechListen(isRestart: false);
      return;
    }

    // نبدأ الميكروفون مباشرة بدون تأخير DNS قد يعطّل أول كلمة!
    // إذا لم يتوفر اتصال أو حزمة عربية يظهر التنبيه فوراً من onError.
    final ready = await _ensureSpeechReady();
    if (!mounted || !_wasTabTickerActive || !_isAppForeground || !_isReciteMode || mySession != _reciteSessionId) return;
    if (!ready) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'تعذر تشغيل الميكروفون — تأكد من منح إذن الصوت',
      );
      return;
    }

    await _beginSpeechListen(isRestart: false);
  }

  Future<void> _beginSpeechListen({bool isRestart = false}) async {
    if (!mounted ||
        !_wasTabTickerActive ||
        !_isAppForeground ||
        !_isReciteMode ||
        _reciteAyah == null) {
      return;
    }
    _cancelReciteRestartTimer();
    _speechIsTransitioning = true;
    final int mySession = ++_reciteSessionId;

    // 1) المسار الأسرع والأكثر استقراراً: إعادة فتح بوابة نفس جلسة البث المحلي بدون إغلاق الميكروفون!
    final bool canUseLocal =
        !_localAsrUserDisabled &&
        _reciteUseLocalAsr &&
        await OfflineQuranAsrService.instance.isModelDownloaded();
    if (!mounted || !_isReciteMode || mySession != _reciteSessionId) {
      _speechIsTransitioning = false;
      return;
    }

    if (canUseLocal && OfflineQuranAsrService.instance.isStreamAlive) {
      _localAsrDownloaded = true;
      _localAsrActive = true;
      _speechConsumedTokenCount = 0;
      _speechAyahBaseMatched = _reciteMatchedCount;
      if (!isRestart) {
        _reciteMistakeWordIndex = null;
        _reciteRestartAttempts = 0;
      }
      OfflineQuranAsrService.instance.updateCallbacks(
        onResult: _onLocalAsrTranscript,
        onResultWithSeq: _onLocalAsrTranscriptWithSeq,
        onError: _onLocalAsrError,
      );
      _speechIsTransitioning = false;
      _transitionReciteState(
        _ReciteEngineState.listening,
        statusMsg: _reciteScopeMode == _ReciteScopeMode.talqeen
            ? 'دورك الآن 🎙️ (بدون نت) ردّد الآية'
            : 'يستمع بالمحرك القرآني 🎙️ اقرأ براحتك',
      );
      return;
    }

    // 2) إيقاف أي جلسة احتياطية سابقة قبل فتح جلسة جديدة
    try {
      if (_speech.isListening) {
        await _speech.cancel().timeout(const Duration(seconds: 2));
        await Future<void>.delayed(const Duration(milliseconds: 120));
      }
    } catch (_) {}

    if (!mounted || !_isReciteMode || mySession != _reciteSessionId) {
      _speechIsTransitioning = false;
      return;
    }

    if (canUseLocal) {
      _localAsrDownloaded = true;
      _localAsrActive = true;
      _speechConsumedTokenCount = 0;
      _speechAyahBaseMatched = _reciteMatchedCount;
      _lastLocalUtteranceSeq = -1;
      _localSkipTokensForSeq = 0;
      if (!isRestart) {
        _reciteMistakeWordIndex = null;
        _reciteRestartAttempts = 0;
      }
      _transitionReciteState(
        _ReciteEngineState.preparing,
        statusMsg: 'جاري تجهيز المحرك القرآني...',
      );

      bool started = false;
      try {
        started = await OfflineQuranAsrService.instance
            .startListening(
              onResult: _onLocalAsrTranscript,
              onResultWithSeq: _onLocalAsrTranscriptWithSeq,
              onError: _onLocalAsrError,
            )
            .timeout(const Duration(seconds: 12), onTimeout: () => false);
      } catch (_) {
        started = false;
      }

      _speechIsTransitioning = false;
      if (!mounted || mySession != _reciteSessionId) {
        // أُلغيت الجلسة أثناء الفتح: لا تترك الميكروفون مفتوحاً
        if (!mounted ||
            !_isReciteMode ||
            _reciteEngineState == _ReciteEngineState.paused) {
          unawaited(OfflineQuranAsrService.instance.stopListening());
        }
        return;
      }
      if (started) {
        _transitionReciteState(
          _ReciteEngineState.listening,
          statusMsg: _reciteScopeMode == _ReciteScopeMode.talqeen
              ? 'دورك الآن 🎙️ (بدون نت) ردّد الآية'
              : 'يستمع بالمحرك القرآني 🎙️ اقرأ براحتك',
        );
        return;
      }
      // احتياطي تلقائي صامت إلى speech_to_text عند تعذر المحرك المحلي
      _localAsrActive = false;
      final fallbackReady = await _ensureSpeechReady();
      if (!mounted || !_isReciteMode || mySession != _reciteSessionId) return;
      if (!fallbackReady) {
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'تعذر تشغيل الميكروفون — تأكد من منح إذن الصوت',
        );
        return;
      }
    } else {
      _localAsrActive = false;
    }

    _speechConsumedTokenCount = 0;
    _speechAyahBaseMatched = _reciteMatchedCount;
    if (!isRestart) {
      _reciteMistakeWordIndex = null;
      _reciteRestartAttempts = 0;
      _speechTriedOfflineFallback = false;
      _speechNetworkRetryCount = 0;
      _reciteLastHeardWords = '';
    }
    if (!_speechInitialized || !_speech.isAvailable) {
      final readyNow = await _ensureSpeechReady();
      if (!mounted || !_isReciteMode || mySession != _reciteSessionId) {
        _speechIsTransitioning = false;
        return;
      }
      if (!readyNow) {
        _speechIsTransitioning = false;
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'تعذر تشغيل الميكروفون — تأكد من منح إذن الصوت',
        );
        return;
      }
    }
    final String listeningLabel = isRestart
        ? 'يستمع... أكمل القراءة من حيث توقفت'
        : (_reciteScopeMode == _ReciteScopeMode.talqeen
            ? 'دورك الآن 🎙️ ردّد الآية'
            : 'يستمع الآن... اقرأ براحتك');

    // ابدأ بحالة preparing ولا تنتقل إلى listening إلا بعد نجاح launchListen فعلياً
    _transitionReciteState(
      _ReciteEngineState.preparing,
      statusMsg: isRestart ? 'يستمع... أكمل القراءة' : 'جاري تشغيل الميكروفون...',
    );

    final String? preferredLocale =
        _speechUseSystemLocale ? null : _speechLocaleId;

    Future<void> launchListen({String? locale, required bool forceOnDevice}) async {
      _lastListenStartedAt = DateTime.now();
      await _speech.listen(
        onResult: (result) {
          if (mySession != _reciteSessionId) return;
          if (_reciteEngineState == _ReciteEngineState.preparing) {
            _transitionReciteState(
              _ReciteEngineState.listening,
              statusMsg: listeningLabel,
            );
          }
          _onSpeechResult(result, sessionId: mySession);
        },
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(seconds: 8),
        localeId: locale,
        listenOptions: forceOnDevice
            ? stt.SpeechListenOptions(
                listenMode: stt.ListenMode.dictation,
                partialResults: true,
                cancelOnError: false,
                onDevice: true,
                enableHapticFeedback: false,
              )
            : stt.SpeechListenOptions(
                listenMode: stt.ListenMode.dictation,
                partialResults: true,
                cancelOnError: false,
                enableHapticFeedback: false,
              ),
      );
    }

    // سلسلة تشغيل آمنة ثنائية (إنترنت ↔ بدون نت) لا تفشل ولا تُغلق التطبيق أبداً
    Future<bool> tryStart(String? locale, bool onDevice) async {
      if (!mounted || !_isReciteMode || mySession != _reciteSessionId) {
        return false;
      }
      try {
        await launchListen(locale: locale, forceOnDevice: onDevice);
        if (locale == null) _speechUseSystemLocale = true;
        _speechIsTransitioning = false;
        if (mounted && mySession == _reciteSessionId) {
          _transitionReciteState(
            _ReciteEngineState.listening,
            statusMsg: onDevice
                ? 'يستمع محلياً (بدون نت)... اقرأ براحتك'
                : listeningLabel,
          );
        }
        return true;
      } catch (_) {
        try {
          if (_speech.isListening) {
            await _speech.cancel();
          }
        } catch (_) {}
        return false;
      }
    }

    final bool firstModeOffline = _recitePreferOffline;
    bool launched = await tryStart(preferredLocale, firstModeOffline);
    if (!launched) {
      launched = await tryStart(null, firstModeOffline);
    }
    if (!launched) {
      launched = await tryStart(preferredLocale, !firstModeOffline);
    }
    if (!launched) {
      launched = await tryStart(null, !firstModeOffline);
    }

    if (!mounted ||
        !_isReciteMode ||
        _reciteEngineState == _ReciteEngineState.paused) {
      _speechIsTransitioning = false;
      unawaited(_speech.cancel().catchError((_) {}));
      return;
    }

    if (!launched) {
      _speechIsTransitioning = false;
      if (!mounted || mySession != _reciteSessionId) return;
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'تعذر تشغيل الميكروفون — تحقّق من إذن الصوت أو اتصال الإنترنت',
      );
    }
  }

  int _skipOptionalBismillah(List<String> tokens, int startIdx, _QuranAyah ayah) {
    if (ayah.numberInSurah != 1 || ayah.surahNumber == 1 || ayah.surahNumber == 9) {
      return startIdx;
    }
    const bismillah = <String>['بسم', 'الله', 'الرحمن', 'الرحيم'];
    if (startIdx + bismillah.length > tokens.length) return startIdx;
    int matches = 0;
    for (int i = 0; i < bismillah.length; i++) {
      if (_wordsMatchQuran(tokens[startIdx + i], bismillah[i])) {
        matches++;
      }
    }
    return matches >= 3 ? startIdx + bismillah.length : startIdx;
  }

  void _onSpeechResult(SpeechRecognitionResult result, {required int sessionId}) {
    if (!_wasTabTickerActive || !_isAppForeground || sessionId != _reciteSessionId) {
      if (!_wasTabTickerActive || !_isAppForeground) {
        unawaited(_speech.cancel().catchError((_) {}));
      }
      return;
    }
    _processReciteTranscript(
      result.recognizedWords,
      isFinal: result.finalResult,
      fromLocalAsr: false,
      sessionId: sessionId,
    );
  }

  List<String> _prevAyahTailWords(_QuranAyah ayah) {
    final pageList = _pageMemoryCache[ayah.page];
    _QuranAyah? prev;
    if (pageList != null) {
      final idx = pageList.indexWhere((a) => a.key == ayah.key);
      if (idx > 0) prev = pageList[idx - 1];
    }
    if (prev == null && ayah.page > 1) {
      final prevPageList = _pageMemoryCache[ayah.page - 1];
      if (prevPageList != null && prevPageList.isNotEmpty) {
        prev = prevPageList.last;
      }
    }
    if (prev == null) return const <String>[];
    final words = _extractReciteWords(prev);
    return words.length <= 4 ? words : words.sublist(words.length - 4);
  }

  void _processReciteTranscript(
    String recognizedWords, {
    required bool isFinal,
    bool fromLocalAsr = false,
    int? sessionId,
  }) {
    final int mySession = sessionId ?? _reciteSessionId;
    if (!mounted ||
        !_wasTabTickerActive ||
        !_isAppForeground ||
        mySession != _reciteSessionId ||
        !_isReciteMode ||
        _reciteEngineState != _ReciteEngineState.listening ||
        _reciteUserPaused ||
        _reciteMistakeStop ||
        _reciteCorrectionPlaying ||
        _reciteAyah == null) {
      return;
    }

    final spokenTokens = recognizedWords
        .trim()
        .split(_reWhitespace)
        .where((w) => _normalizeQuranWordForms(w).isNotEmpty)
        .toList();

    if (spokenTokens.isEmpty) {
      if (isFinal) {
        if (fromLocalAsr) {
          // في البث المحلي المستمر، الصمت بين الآيات طبيعي ولا يتطلب إعادة تشغيل
          _speechConsumedTokenCount = 0;
          _speechAyahBaseMatched = _reciteMatchedCount;
          _utteranceAnchorAyahKey = _reciteAyah?.key;
          _utteranceAnchorWordIdx = _reciteMatchedCount;
          return;
        }
        if (_reciteAutoRestart && !_reciteUserPaused) {
          _scheduleAutoRestartListen(
            delayMs: 250,
            statusHint: 'لم يُلتقط كلام — مستمر في الاستماع...',
          );
        } else {
          _transitionReciteState(
            _ReciteEngineState.paused,
            statusMsg: 'لم يُلتقط كلام — اضغط 🎙️ للمتابعة',
          );
        }
      }
      return;
    }

    _reciteRestartAttempts = 0;

    // لا نُطلق _applyState() بسبب نص خام متقلّب حتى نمنع التهنيج أثناء الترتيل،
    // ولا نعرض نص ASR غير المشكّل في الشريط (نُظهر نص المصحف العثماني المؤكد فقط!)
    bool stateDirty = false;

    int spIdx;
    int expIdx;
    if (fromLocalAsr) {
      // في المحرك المحلي، نتتبع utteranceSeq بدقة: نُعيد المحاذاة من _localSkipTokensForSeq فقط
      // فلا تعيد الكلمات المتبقية من الآية السابقة تشغيل نفس الكلمات أو القفز للأمام!
      if (_utteranceAnchorAyahKey != _reciteAyah!.key) {
        _utteranceAnchorAyahKey = _reciteAyah!.key;
        _utteranceAnchorWordIdx = _reciteMatchedCount.clamp(0, _reciteExpectedWords.length);
      }
      spIdx = _localSkipTokensForSeq.clamp(0, spokenTokens.length);
      expIdx = _utteranceAnchorWordIdx.clamp(0, _reciteExpectedWords.length);
    } else {
      if (_speechConsumedTokenCount > spokenTokens.length) {
        _speechConsumedTokenCount = 0;
        _speechAyahBaseMatched = _reciteMatchedCount;
      }
      spIdx = _speechConsumedTokenCount;
      expIdx = _speechAyahBaseMatched.clamp(0, _reciteExpectedWords.length);
    }
    int lastConfirmedSp = spIdx;
    int lastConfirmedExp = expIdx;
    bool ayahSwitched = false;
    String? latestStatus;

    // تخطي البسملة تلقائياً عند قراءة أول آية من سورة جديدة (بما فيها سورة الفاتحة إن بدأ القارئ بـ «الحمد»)
    if (expIdx == 0 && _reciteAyah != null) {
      if (_reciteAyah!.surahNumber == 1 &&
          _reciteAyah!.numberInSurah == 1 &&
          spIdx < spokenTokens.length &&
          _wordsMatchQuran(spokenTokens[spIdx], 'الحمد')) {
        final f2 = _findNextAyahInCache(_reciteAyah!);
        if (f2 != null && f2.surahNumber == 1 && f2.numberInSurah == 2) {
          final f2Words = _extractReciteWords(f2);
          if (f2Words.isNotEmpty) {
            _reciteCompletedKeys.add(_reciteAyah!.key);
            _awardAyahPoint(_reciteAyah!);
            _reciteAyah = f2;
            _reciteExpectedWords = f2Words;
            _reciteMatchedCount = 0;
            _reciteMistakeWordIndex = null;
            _reciteRevealedIndices.clear();
            _reciteSlightDiffIndices.clear();
            _speechAyahBaseMatched = 0;
            _speechConsumedTokenCount = spIdx;
            _utteranceAnchorAyahKey = f2.key;
            _utteranceAnchorWordIdx = 0;
            lastConfirmedSp = spIdx;
            lastConfirmedExp = 0;
            _saveReciteResumeSpot(f2);
            ayahSwitched = true;
            stateDirty = true;
            latestStatus = 'يتابع • الحمد لله رب العالمين';
          }
        }
      } else {
        final afterBis = _skipOptionalBismillah(spokenTokens, spIdx, _reciteAyah!);
        if (afterBis > spIdx) {
          spIdx = afterBis;
          lastConfirmedSp = spIdx;
          _speechConsumedTokenCount = spIdx;
        }
      }
    }

    while (spIdx < spokenTokens.length && _reciteAyah != null) {
      if (expIdx >= _reciteExpectedWords.length) {
        final completed = _reciteAyah!;
        _reciteCompletedKeys.add(completed.key);
        _awardAyahPoint(completed);
        HapticFeedback.selectionClick();

        // وضع آية بآية أو التلقين: توقف وانتقل بالنظام المخصص لكل منهما
        if (_reciteScopeMode == _ReciteScopeMode.ayahByAyah ||
            _reciteScopeMode == _ReciteScopeMode.talqeen) {
          unawaited(_onReciteAyahCompleted(sessionId: mySession));
          return;
        }

        final pageList = _pageMemoryCache[completed.page] ?? const <_QuranAyah>[];
        final curIdx = pageList.indexWhere((a) => a.key == completed.key);
        final bool hasMoreOnPage = curIdx != -1 && curIdx + 1 < pageList.length;

        if (_reciteScopeMode == _ReciteScopeMode.fullPage && !hasMoreOnPage) {
          unawaited(_onReciteAyahCompleted(sessionId: mySession));
          return;
        }

        // انتقال متدفق بدون إغلاق الميكروفون إطلاقاً!
        final nextAyah = _findNextAyahInCache(completed);
        if (nextAyah == null) {
          unawaited(_onReciteAyahCompleted(sessionId: mySession));
          return;
        }

        if (_reciteScopeMode == _ReciteScopeMode.fullSurah &&
            nextAyah.surahNumber != completed.surahNumber) {
          unawaited(_onReciteAyahCompleted(sessionId: mySession));
          return;
        }

        final nextWords = _extractReciteWords(nextAyah);
        if (nextWords.isEmpty) {
          unawaited(_onReciteAyahCompleted(sessionId: mySession));
          return;
        }

        _reciteAyah = nextAyah;
        _reciteExpectedWords = nextWords;
        _reciteMatchedCount = 0;
        _reciteAyahMistakes = 0;
        _reciteMistakeWordIndex = null;
        _reciteRevealedIndices.clear();
        _reciteSlightDiffIndices.clear();
        _speechAyahBaseMatched = 0;
        _speechConsumedTokenCount = spIdx;
        _localSkipTokensForSeq = spIdx;
        _utteranceAnchorAyahKey = nextAyah.key;
        _utteranceAnchorWordIdx = 0;
        lastConfirmedSp = spIdx;
        lastConfirmedExp = 0;
        _saveReciteResumeSpot(nextAyah);
        expIdx = 0;
        ayahSwitched = true;
        stateDirty = true;
        latestStatus = 'أحسنت ✓ — يتابع سورة ${_surahByNumber(nextAyah.surahNumber).name} آية ${_toArabicDigits(nextAyah.numberInSurah)}';

        if (nextAyah.page != _currentPage) {
          _jumpToPage(nextAyah.page, animate: true);
        }
        _prefetchNextPageIfNeeded(nextAyah);

        // تخطي البسملة إن قرأها المستخدم عند انتقال السور
        final afterBis = _skipOptionalBismillah(spokenTokens, spIdx, nextAyah);
        if (afterBis > spIdx) {
          spIdx = afterBis;
          lastConfirmedSp = spIdx;
          _speechConsumedTokenCount = spIdx;
        }
        continue;
      }

      final sp = spokenTokens[spIdx];
      final exp = _reciteExpectedWords[expIdx];

      // مطابقة خاصة وسريعة للحروف المقطعة (الم، الر، كهيعص، يس، حم، طه، ص، ق، ن...)
      if (_reciteAyah != null && _reciteAyah!.numberInSurah <= 2) {
        final int muqConsume = _matchMuqattaatAt(
          spokenTokens,
          spIdx,
          exp,
          _reciteAyah!.numberInSurah,
        );
        if (muqConsume > 0) {
          _reciteMistakeStreak = 0;
          _reciteSlightDiffIndices.remove(expIdx);
          spIdx += muqConsume;
          expIdx++;
          lastConfirmedSp = spIdx;
          lastConfirmedExp = expIdx;
          stateDirty = true;
          continue;
        }
      }

      // مطابقة دقيقة/صافية -> أخضر + تثبيت فوري للمؤشر O(1)
      if (_wordsMatchQuran(sp, exp)) {
        final bool fixedMistakeNow =
            _reciteMistakeWordIndex != null && _reciteMistakeWordIndex == expIdx;
        _reciteMistakeStreak = 0;
        if (_reciteSlightDiffIndices.remove(expIdx) || fixedMistakeNow) {
          stateDirty = true;
        }
        if (fixedMistakeNow) {
          _reciteMistakeWordIndex = null;
          _reciteMistakeStop = false;
          latestStatus = 'أحسنت ✓ — تم التصحيح، أكمل القراءة';
        }
        spIdx++;
        expIdx++;
        lastConfirmedSp = spIdx;
        lastConfirmedExp = expIdx;
        continue;
      }

      // قبول تصحيح المستخدم الفوري لو أعاد الكلمة المخطوء فيها تحديداً
      if (_reciteMistakeWordIndex != null &&
          _reciteMistakeWordIndex! >= 0 &&
          _reciteMistakeWordIndex! < _reciteExpectedWords.length &&
          _wordsMatchQuran(sp, _reciteExpectedWords[_reciteMistakeWordIndex!])) {
        final int fixedIdx = _reciteMistakeWordIndex!;
        _reciteMistakeStreak = 0;
        _reciteMistakeWordIndex = null;
        _reciteMistakeStop = false;
        _reciteSlightDiffIndices.remove(fixedIdx);
        expIdx = fixedIdx + 1;
        spIdx++;
        lastConfirmedSp = spIdx;
        lastConfirmedExp = expIdx;
        latestStatus = 'أحسنت ✓ — تم التصحيح، أكمل القراءة';
        stateDirty = true;
        continue;
      }

      // استرداد مرن عند الرجوع وإعادة لفظ أو عبارة قصيرة (حتى 5 كلمات) قبل موضع الخطأ!
      // إذا أعاد القارئ كلمة سابقة مع بداية عبارة صحيحة نعيد المحاذاة بلطف بدلاً من تسجيل خطأ جديد.
      bool rewoundToEarlierWord = false;
      final int maxBack = math.min(5, expIdx);
      for (int back = 1; back <= maxBack; back++) {
        final int prevIdx = expIdx - back;
        if (!_wordsMatchQuran(sp, _reciteExpectedWords[prevIdx])) continue;
        final bool phraseMatchesNext =
            back <= 2 ||
            (spIdx + 1 < spokenTokens.length &&
                prevIdx + 1 < _reciteExpectedWords.length &&
                _wordsMatchQuran(
                  spokenTokens[spIdx + 1],
                  _reciteExpectedWords[prevIdx + 1],
                ));
        if (phraseMatchesNext) {
          _reciteMistakeStreak = 0;
          spIdx++;
          lastConfirmedSp = spIdx;
          if (back >= 2 && _reciteMistakeWordIndex != null) {
            expIdx = prevIdx + 1;
            lastConfirmedExp = expIdx;
          }
          latestStatus = 'ممتاز... أعدت العبارة، أكمل براحتك';
          stateDirty = true;
          rewoundToEarlierWord = true;
          break;
        }
      }
      if (rewoundToEarlierWord) {
        continue;
      }

      // قبول التمهيد بآخر كلمات الآية السابقة عند بداية الآية (مثلاً: ضَالًّا فَهَدَىٰ -> وَوَجَدَكَ)
      if (expIdx <= 2 && _reciteAyah != null) {
        final tailWords = _prevAyahTailWords(_reciteAyah!);
        if (tailWords.any((tw) => _wordsMatchQuran(sp, tw))) {
          _reciteMistakeStreak = 0;
          spIdx++;
          lastConfirmedSp = spIdx;
          latestStatus = 'ممتاز... أعدت التمهيد، أكمل الآية';
          stateDirty = true;
          continue;
        }
      }

      // دمج كلمتين من النطق مع كلمة قرآنية واحدة
      if (spIdx + 1 < spokenTokens.length &&
          _wordsMatchQuran('${spokenTokens[spIdx]}${spokenTokens[spIdx + 1]}', exp)) {
        _reciteMistakeStreak = 0;
        _reciteSlightDiffIndices.remove(expIdx);
        spIdx += 2;
        expIdx++;
        lastConfirmedSp = spIdx;
        lastConfirmedExp = expIdx;
        continue;
      }

      // دمج كلمتين قرآنيتين مع كلمة واحدة من النطق
      if (expIdx + 1 < _reciteExpectedWords.length &&
          _wordsMatchQuran(sp, '${_reciteExpectedWords[expIdx]}${_reciteExpectedWords[expIdx + 1]}')) {
        _reciteMistakeStreak = 0;
        _reciteSlightDiffIndices.remove(expIdx);
        _reciteSlightDiffIndices.remove(expIdx + 1);
        spIdx++;
        expIdx += 2;
        lastConfirmedSp = spIdx;
        lastConfirmedExp = expIdx;
        continue;
      }

      // اختلاف تجويد/نطق طفيف جداً (كهرماني فقط مع تحقق صارم لمنع القفز العشوائي للأمام!)
      final double directScore = _quranPhoneticScore(sp, exp);
      final double mildScore = _mildTajweedScore(sp, exp);
      final bool isStrongMild = directScore >= 0.70 || mildScore >= 0.78;
      if (isStrongMild) {
        final bool nextWordConfirmed =
            spIdx + 1 < spokenTokens.length &&
            expIdx + 1 < _reciteExpectedWords.length &&
            _wordsMatchQuran(spokenTokens[spIdx + 1], _reciteExpectedWords[expIdx + 1]);
        final bool canAdvanceMild = isFinal || nextWordConfirmed;
        if (_reciteSlightDiffIndices.add(expIdx)) {
          stateDirty = true;
        }
        _reciteMistakeStreak = 0;
        if (!canAdvanceMild) {
          // لا تقفز للأمام في نتيجة مؤقتة غير مؤكدة — انتظر الكلمة التالية أو نهاية المقطع
          break;
        }
        spIdx++;
        expIdx++;
        lastConfirmedSp = spIdx;
        lastConfirmedExp = expIdx;
        stateDirty = true;
        continue;
      }

      // تجاهل صوت عارض/همسة واحدة إذا كانت الكلمة التالية تطابق المتوقع تماماً
      if (spIdx + 1 < spokenTokens.length &&
          _wordsMatchQuran(spokenTokens[spIdx + 1], exp)) {
        spIdx++;
        lastConfirmedSp = spIdx;
        continue;
      }

      // بحث مرن ومحافظ جداً للأمام يمنع القفز أمام القارئ المتمهل:
      // في النتائج الجزئية يُشترط تطابق كلمتين متتاليتين تماماً + أن لا تكون كلمة شائعة قصيرة وحدها!
      bool lookaheadMatched = false;
      final int maxLook = isFinal ? 2 : 1;
      for (int look = 1; look <= maxLook && expIdx + look < _reciteExpectedWords.length; look++) {
        final String targetWord = _reciteExpectedWords[expIdx + look];
        if (!isFinal && _normBasicWord(targetWord).length < 4) continue;
        if (!_wordsMatchQuran(sp, targetWord)) continue;

        final bool nextAlsoMatches =
            expIdx + look + 1 < _reciteExpectedWords.length &&
            spIdx + 1 < spokenTokens.length &&
            _wordsMatchQuran(
              spokenTokens[spIdx + 1],
              _reciteExpectedWords[expIdx + look + 1],
            );
        final bool isFinalUniqueLongSkip =
            isFinal &&
            look == 1 &&
            _normBasicWord(targetWord).length >= 6 &&
            _quranPhoneticScore(sp, targetWord) >= 0.92;
        if (nextAlsoMatches || isFinalUniqueLongSkip) {
          _reciteMistakeStreak = 0;
          for (int k = expIdx; k < expIdx + look; k++) {
            _reciteSlightDiffIndices.add(k);
          }
          _reciteSlightDiffIndices.remove(expIdx + look);
          spIdx += nextAlsoMatches ? 2 : 1;
          expIdx += nextAlsoMatches ? (look + 2) : (look + 1);
          lastConfirmedSp = spIdx;
          lastConfirmedExp = expIdx;
          stateDirty = true;
          lookaheadMatched = true;
          break;
        }
      }
      if (lookaheadMatched) {
        continue;
      }

      // لا نقفز تلقائياً إلى آيات لاحقة عند وجود تشويش في التعرف الصوتي.
      // يبقى التسميع متسلسلاً؛ التصحيح يبدأ من أول كلمة غير مؤكدة.

      // القارئ تجاوز الكلمة المعلّمة كخطأ وتابع: علّمها وأكمل دون إعادة الآية
      if (_reciteMistakeWordIndex == expIdx &&
          expIdx + 1 < _reciteExpectedWords.length &&
          _wordsMatchQuran(sp, _reciteExpectedWords[expIdx + 1])) {
        _reciteSlightDiffIndices.add(expIdx);
        _reciteMistakeStop = false;
        expIdx++;
        lastConfirmedExp = expIdx;
        stateDirty = true;
        continue;
      }

      final int remainingSpoken = spokenTokens.length - spIdx;

      // تجميد احتساب الأخطاء لحظياً بعد انتهاء التلقين/التصحيح لتفادي صدى صوت الشيخ
      final bool mistakeFrozen =
          _reciteEngineState != _ReciteEngineState.listening ||
          DateTime.now().isBefore(_reciteMistakeFreezeUntil);
      if (mistakeFrozen) {
        break;
      }

      // التأكد من الخطأ الحقيقي (أحمر) دون مقاطعة القارئ أثناء المدود أو النتائج الجزئية
      // إذا سبق تلقين هذه الكلمة للتو، لا نغلق الميكروفون ولا نعيد الصوت 12 مرة؛
      // بل نُبقي الميكروفون مفتوحاً بصبر حتى ينطقها القارئ أو يضغط "إعادة سماع".
      if (_reciteMistakeWordIndex == expIdx) {
        final int safeWaitIdx = expIdx.clamp(0, _reciteExpectedWords.length - 1);
        latestStatus = 'أعد نطق «${_reciteExpectedWords[safeWaitIdx]}» بهدوء — الميكروفون ينتظرك';
        stateDirty = true;
        spIdx++;
        lastConfirmedSp = spIdx;
        continue;
      }

      // تجاهل حرف عطف مفرد عارض (و / ف / ل / ب) حتى لا يُحسب خطأ
      final String spClean = _normBasicWord(sp);
      if (spClean.length <= 1) {
        if (!isFinal) break;
        spIdx++;
        lastConfirmedSp = spIdx;
        continue;
      }

      final int lenientBonus = _reciteLenientMode ? 1 : 0;
      final int requiredPartialTokens = (fromLocalAsr ? 3 : 2) + lenientBonus;
      final int requiredStreak = _reciteLenientMode ? 2 : 1;
      final bool isSingleShortFinal =
          !fromLocalAsr &&
          isFinal &&
          remainingSpoken == 1 &&
          (_quranPhoneticScore(sp, exp) >= 0.42 || spClean.length <= 2);
      if (isSingleShortFinal) {
        spIdx++;
        lastConfirmedSp = spIdx;
        continue;
      }
      final bool isConfirmedWrong =
          isFinal || remainingSpoken >= requiredPartialTokens;
      if (isConfirmedWrong) {
        if (fromLocalAsr && !isFinal && _reciteMistakeStreak < requiredStreak) {
          _reciteMistakeStreak++;
          break;
        }
        _reciteMistakeStreak = 0;
        if (_reciteAutoCorrectOnMistake &&
            _reciteScopeMode != _ReciteScopeMode.guidedFollow) {
          _speechConsumedTokenCount = lastConfirmedSp;
          _speechAyahBaseMatched = lastConfirmedExp;
          if (expIdx > _reciteMatchedCount) {
            _applyState(() => _reciteMatchedCount = expIdx);
          }
          unawaited(_triggerReciteMistakeCorrection(expIdx, sessionId: mySession));
          return;
        } else {
          final int safeIdx = expIdx.clamp(0, _reciteExpectedWords.length - 1);
          final String wrongWord = _reciteExpectedWords[safeIdx];
          if (_reciteMistakeWordIndex != safeIdx) {
            if (_reciteVibrateOnMistake) HapticFeedback.selectionClick();
            _reciteAyahMistakes++;
            _reciteSessionMistakes++;
          }
          _reciteSlightDiffIndices.remove(safeIdx);
          _reciteMistakeWordIndex = safeIdx;
          latestStatus = 'خطأ في كلمة «$wrongWord» — أعدها أو تابع القراءة';
          stateDirty = true;
          spIdx++;
          lastConfirmedSp = spIdx;
          continue;
        }
      }
      break;
    }

    // حفظ المؤشر المؤكد O(1) لتسريع كل نتيجة صوتية جزئية قادمة داخل نفس الآية
    _speechConsumedTokenCount = lastConfirmedSp;
    _speechAyahBaseMatched = lastConfirmedExp;

    if (expIdx > _reciteMatchedCount || ayahSwitched || stateDirty) {
      _applyState(() {
        if (expIdx > _reciteMatchedCount) {
          _reciteMatchedCount = expIdx;
          if (_reciteMistakeWordIndex != null && _reciteMistakeWordIndex! < expIdx) {
            _reciteMistakeWordIndex = null;
          }
        }
        if (latestStatus != null) {
          _reciteStatusMsg = latestStatus;
        } else if (expIdx > 0 && _reciteMatchedCount < _reciteExpectedWords.length) {
          _reciteStatusMsg = 'ممتاز... يتابع الكتابة والتسميع معك';
        }
      });
    }

    if (_reciteMatchedCount >= _reciteExpectedWords.length && _reciteAyah != null) {
      // في الوضع المتواصل ننتقل فوراً إذا وُجدت الآية التالية في الذاكرة بلا إيقاف الميكروفون!
      if (_reciteScopeMode == _ReciteScopeMode.continuous ||
          _reciteScopeMode == _ReciteScopeMode.guidedFollow ||
          _reciteScopeMode == _ReciteScopeMode.fullPage ||
          _reciteScopeMode == _ReciteScopeMode.fullSurah) {
        final completed = _reciteAyah!;
        final pageList = _pageMemoryCache[completed.page] ?? const <_QuranAyah>[];
        final curIdx = pageList.indexWhere((a) => a.key == completed.key);
        final bool hasMoreOnPage = curIdx != -1 && curIdx + 1 < pageList.length;
        if (_reciteScopeMode != _ReciteScopeMode.fullPage || hasMoreOnPage) {
          final nextAyah = _findNextAyahInCache(completed);
          final bool sameSurahAllowed =
              _reciteScopeMode != _ReciteScopeMode.fullSurah ||
              (nextAyah != null && nextAyah.surahNumber == completed.surahNumber);
          if (nextAyah != null && sameSurahAllowed) {
            final nextWords = _extractReciteWords(nextAyah);
            if (nextWords.isNotEmpty) {
              _reciteCompletedKeys.add(completed.key);
              _awardAyahPoint(completed);
              _saveReciteResumeSpot(nextAyah);
              HapticFeedback.selectionClick();
              _applyState(() {
                _reciteAyah = nextAyah;
                _reciteExpectedWords = nextWords;
                _reciteMatchedCount = 0;
                _reciteAyahMistakes = 0;
                _reciteMistakeWordIndex = null;
                _reciteRevealedIndices.clear();
                _reciteSlightDiffIndices.clear();
                _speechAyahBaseMatched = 0;
                _speechConsumedTokenCount = spIdx;
                _localSkipTokensForSeq = spIdx;
                _utteranceAnchorAyahKey = nextAyah.key;
                _utteranceAnchorWordIdx = 0;
                _reciteStatusMsg =
                    'أحسنت ✓ — اقرأ آية ${_toArabicDigits(nextAyah.numberInSurah)}';
              });
              if (nextAyah.page != _currentPage) {
                _jumpToPage(nextAyah.page, animate: true);
              }
              _prefetchNextPageIfNeeded(nextAyah);
              if (fromLocalAsr) {
                if (isFinal) {
                  _speechConsumedTokenCount = 0;
                  _localSkipTokensForSeq = 0;
                  _speechAyahBaseMatched = _reciteMatchedCount;
                }
              } else if (isFinal && _reciteAutoRestart && !_reciteUserPaused) {
                _scheduleAutoRestartListen(delayMs: 260);
              }
              return;
            }
          }
        }
      }
      unawaited(_onReciteAyahCompleted(sessionId: mySession));
      return;
    }

    if (isFinal && !_reciteMistakeStop) {
      if (fromLocalAsr) {
        // المقطع المحلي اكتمل: ثبّت نقطة ارتكاز المقطع القادم عند آخر كلمة مؤكدة تماماً
        _speechConsumedTokenCount = 0;
        _localSkipTokensForSeq = 0;
        _speechAyahBaseMatched = _reciteMatchedCount;
        _utteranceAnchorAyahKey = _reciteAyah?.key;
        _utteranceAnchorWordIdx = _reciteMatchedCount;
        return;
      }
      if (_reciteAutoRestart && !_reciteUserPaused) {
        _scheduleAutoRestartListen(
          delayMs: 220,
          statusHint: 'يواصل الاستماع تلقائياً...',
        );
      } else {
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'توقفت — اضغط 🎙️ لإكمال الآية',
        );
      }
    }
  }

  Future<void> _finishSnippetCorrectionAndResume(int token) async {
    if (!mounted || token != _ayahPlayToken) return;
    try {
      await _ayahPlayer.stop();
    } catch (_) {}
    if (!mounted || token != _ayahPlayToken) return;
    if (_reciteCorrectionPlaying && _isReciteMode) {
      await _handleAyahCompleted();
    }
  }

  Future<void> _triggerReciteMistakeCorrection(
    int wrongWordIdx, {
    int? sessionId,
  }) async {
    if (!mounted ||
        (sessionId != null && sessionId != _reciteSessionId) ||
        _reciteAyah == null ||
        _reciteEngineState != _ReciteEngineState.listening) {
      return;
    }
    final int mySession = ++_reciteSessionId;
    final targetAyah = _reciteAyah!;
    final total = _reciteExpectedWords.length;
    final safeIdx = wrongWordIdx.clamp(0, total - 1);
    final bool wordOnlyMode = !_reciteFullAyahOnMistake;
    final int snippetEnd = math.min(total, safeIdx + (wordOnlyMode ? 1 : 2));
    final snippetWords = _reciteExpectedWords.sublist(safeIdx, snippetEnd).join(' ');
    final bool useSnippet = wordOnlyMode && total >= 3;

    // أوقف استقبال النتائج أثناء تجهيز التصحيح حتى لا يُحتسب الخطأ مرتين
    if (OfflineQuranAsrService.instance.isStreamAlive) {
      OfflineQuranAsrService.instance.setCaptureMuted(true);
    }
    if (_reciteMistakeWordIndex != safeIdx) {
      if (_reciteVibrateOnMistake) {
        HapticFeedback.heavyImpact();
      }
      _reciteSessionMistakes++;
      _reciteAyahMistakes++;
    }
    _reciteSlightDiffIndices.remove(safeIdx);
    _reciteMistakeWordIndex = safeIdx;
    _reciteMatchedCount = safeIdx; // احتفظ بكل الكلمات الصحيحة السابقة!
    final mistakeEntry =
        'سورة ${_surahByNumber(targetAyah.surahNumber).name} • آية ${_toArabicDigits(targetAyah.numberInSurah)}: «$snippetWords»';
    if (_reciteMistakesLog.isEmpty || _reciteMistakesLog.last != mistakeEntry) {
      _reciteMistakesLog.add(mistakeEntry);
    }

    // التصحيح الصامت (بصري + اهتزاز فقط بدون صوت قارئ): نُبقي الاستماع جارياً ويقبل التصحيح فوراً!
    if (_reciteSilentCorrection) {
      _reciteMistakeFreezeUntil = DateTime.now().add(const Duration(milliseconds: 280));
      _speechConsumedTokenCount = 0;
      _localSkipTokensForSeq = 0;
      _speechAyahBaseMatched = safeIdx;
      _utteranceAnchorAyahKey = targetAyah.key;
      _utteranceAnchorWordIdx = safeIdx;
      _reciteMistakeStop = false;
      if (OfflineQuranAsrService.instance.isStreamAlive) {
        OfflineQuranAsrService.instance.setCaptureMuted(false, unmuteGraceMs: 140);
      }
      _applyState(() {
        _reciteStatusMsg = wordOnlyMode
            ? 'انتبه لكلمة «$snippetWords» — أعدها الآن أو من قبلها بكلمة'
            : 'انتبه عند: «$snippetWords» — أعد القراءة بهدوء';
      });
      // خدمة الجهاز مربوطة برقم الجلسة القديمة: أعد فتحها وإلا تجاهلت صوتك
      if (!OfflineQuranAsrService.instance.isStreamAlive) {
        await _beginSpeechListen(isRestart: true);
      }
      return;
    }

    // 1) إن كان ملف صوت الآية محمّلاً بلا نت، شغّله مباشرة حتى بدون إنترنت!
    final ayahReciter = _resolveAyahReciter(forRecite: true);
    final bool hasLocalAyahAudio = await _hasOfflineAyahFile(
      ayahReciter.id,
      targetAyah.surahNumber,
      targetAyah.numberInSurah,
    );
    if (!mounted || mySession != _reciteSessionId || !_isReciteMode) return;

    // 2) عند غياب الملف المحمّل، افحص الاتصال ثم استخدم الناطق الصوتي أوفلاين (TTS) إن كان مفعّلاً
    final bool hasNetForCorrection = hasLocalAyahAudio
        ? true
        : await _hasInternetConnection(timeoutMs: 450);
    if (!mounted || mySession != _reciteSessionId || !_isReciteMode) return;
    if (!hasNetForCorrection) {
      _reciteMistakeFreezeUntil = DateTime.now().add(const Duration(milliseconds: 300));
      _speechConsumedTokenCount = 0;
      _localSkipTokensForSeq = 0;
      _speechAyahBaseMatched = safeIdx;
      _utteranceAnchorAyahKey = targetAyah.key;
      _utteranceAnchorWordIdx = safeIdx;

      if (_reciteOfflineTtsFallback) {
        final String ttsText = _reciteFullAyahOnMistake
            ? _cleanAyahText(targetAyah)
            : snippetWords;
        if (OfflineQuranAsrService.instance.isStreamAlive) {
          OfflineQuranAsrService.instance.setCaptureMuted(true);
        } else {
          _speechIsTransitioning = true;
          try {
            await _speech.cancel();
          } catch (_) {}
          _speechIsTransitioning = false;
        }
        if (!mounted || mySession != _reciteSessionId || !_isReciteMode) return;
        _transitionReciteState(
          _ReciteEngineState.correctingMistake,
          statusMsg: 'تصحيح بالناطق الصوتي أوفلاين: «$snippetWords»',
        );
        final bool spoken = await _speakOfflineTts(
          ttsText,
          rate: (_reciteAudioRate * 0.92).clamp(0.65, 1.3),
        );
        if (!mounted || mySession != _reciteSessionId || !_isReciteMode) return;
        _reciteMistakeFreezeUntil = DateTime.now().add(const Duration(milliseconds: 280));
        if (OfflineQuranAsrService.instance.isStreamAlive) {
          OfflineQuranAsrService.instance.setCaptureMuted(false, unmuteGraceMs: 180);
        }
        _transitionReciteState(
          _ReciteEngineState.listening,
          statusMsg: spoken
              ? (wordOnlyMode
                  ? 'أعد «$snippetWords» الآن (تم التصحيح أوفلاين ✓)'
                  : 'أعد القراءة الآن (تم التصحيح أوفلاين ✓)')
              : (wordOnlyMode
                  ? 'أخطأت في «$snippetWords» — أعدها الآن والميكروفون يسمعك'
                  : 'انتبه عند «$snippetWords» — أعد القراءة (بلا نت)'),
          keepMistakeStop: false,
        );
        if (!OfflineQuranAsrService.instance.isStreamAlive) {
          await _beginSpeechListen(isRestart: true);
        }
        return;
      }

      if (OfflineQuranAsrService.instance.isStreamAlive) {
        OfflineQuranAsrService.instance.setCaptureMuted(false, unmuteGraceMs: 160);
      }
      _transitionReciteState(
        _ReciteEngineState.listening,
        statusMsg: wordOnlyMode
            ? 'أخطأت في «$snippetWords» — أعدها الآن والميكروفون يسمعك'
            : 'انتبه عند «$snippetWords» — أعد القراءة (بلا نت)',
        keepMistakeStop: false,
      );
      if (!OfflineQuranAsrService.instance.isStreamAlive) {
        await _beginSpeechListen(isRestart: true);
      }
      return;
    }

    _speechConsumedTokenCount = 0;
    _localSkipTokensForSeq = 0;
    _speechAyahBaseMatched = safeIdx;
    _utteranceAnchorAyahKey = targetAyah.key;
    _utteranceAnchorWordIdx = safeIdx;

    // في البث المحلي نكتم بوابة الميكروفون فقط ونُبقيه مفتوحاً ليعود في 0ms دون busy!
    if (!OfflineQuranAsrService.instance.isStreamAlive) {
      _speechIsTransitioning = true;
      try {
        await _speech.cancel();
      } catch (_) {}
      _speechIsTransitioning = false;
    }
    if (!mounted || mySession != _reciteSessionId || !_isReciteMode) return;

    _transitionReciteState(
      _ReciteEngineState.correctingMistake,
      statusMsg: useSnippet
          ? 'أعد من هنا: «$snippetWords» — استمع ثم اقرأ'
          : 'موضع الإعادة: «$snippetWords» (${_resolveAyahReciter().name})',
    );

    await _playAyah(
      targetAyah,
      keepReciteMode: true,
      snippetStartWordIdx: useSnippet ? safeIdx : null,
      snippetTotalWords: useSnippet ? total : null,
    );
  }

  Future<void> _stepReciteAyah(int delta, {bool autoStartListen = true}) async {
    final current = _reciteAyah;
    if (current == null || !mounted) return;
    _cancelReciteRestartTimer();
    _cancelTalqeenPauseTimer();
    final int mySession = ++_reciteSessionId;
    if (delta > 0) {
      _reciteCompletedKeys.add(current.key);
    }

    if (!_pageMemoryCache.containsKey(current.page)) {
      await _ensurePageLoaded(current.page);
    }
    if (!mounted || mySession != _reciteSessionId) return;

    final pageList = _pageMemoryCache[current.page] ?? const <_QuranAyah>[];
    final idx = pageList.indexWhere((a) => a.key == current.key);
    if (idx != -1) {
      final targetIdx = idx + delta;
      if (targetIdx >= 0 && targetIdx < pageList.length) {
        await _startRecitingFromAyah(
          pageList[targetIdx],
          resetProgress: true,
          autoStartListen: autoStartListen,
          keepCompletedSet: true,
        );
        return;
      }
    }

    final targetPage = current.page + delta;
    if (targetPage < 1 || targetPage > _totalPages) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: delta > 0 ? 'وصلت إلى نهاية المصحف' : 'وصلت إلى بداية المصحف',
      );
      return;
    }

    await _ensurePageLoaded(targetPage);
    if (!mounted || mySession != _reciteSessionId) return;
    final nextList = _pageMemoryCache[targetPage] ?? const <_QuranAyah>[];
    if (nextList.isNotEmpty) {
      await _startRecitingFromAyah(
        delta > 0 ? nextList.first : nextList.last,
        resetProgress: true,
        autoStartListen: autoStartListen,
        keepCompletedSet: true,
      );
    }
  }

  Future<void> _onReciteAyahCompleted({int? sessionId}) async {
    if (!mounted ||
        (sessionId != null && sessionId != _reciteSessionId) ||
        _reciteAyah == null) {
      return;
    }
    final int mySession = ++_reciteSessionId;
    final completed = _reciteAyah!;

    if (OfflineQuranAsrService.instance.isStreamAlive) {
      OfflineQuranAsrService.instance.setCaptureMuted(true);
    }
    final bool keepLocalStreamAlive =
        OfflineQuranAsrService.instance.isStreamAlive &&
        _reciteScopeMode != _ReciteScopeMode.ayahByAyah;
    if (keepLocalStreamAlive) {
      // اكتم البوابة مؤقتاً بدل إغلاق الميكروفون وإعادة فتحه
      OfflineQuranAsrService.instance.setCaptureMuted(true);
    } else {
      try {
        await _speech.stop();
      } catch (_) {}
    }
    if (!mounted || mySession != _reciteSessionId || !_isReciteMode) return;

    _reciteCompletedKeys.add(completed.key);
    _awardAyahPoint(completed);
    HapticFeedback.mediumImpact();

    if (_reciteScopeMode == _ReciteScopeMode.talqeen) {
      _talqeenAwaitingRepeat = false;
      if (_reciteManualNextAfterAyah) {
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'أحسنت ✓ — اضغط التالية عند جاهزيتك',
        );
        return;
      }
      _transitionReciteState(
        _ReciteEngineState.preparing,
        statusMsg: 'أحسنت ✓ — ينتقل للآية التالية في التلقين...',
      );
      _talqeenPauseTimer = Timer(
        Duration(milliseconds: _reciteAdvanceDelayMs.clamp(150, 3000)),
        () {
          if (!mounted || mySession != _reciteSessionId || !_isReciteMode || _reciteUserPaused) {
            return;
          }
          unawaited(_advanceAfterTalqeenAyah(completed));
        },
      );
      return;
    }

    // وضع آية بآية أو الانتقال اليدوي: يتوقف بلطف بعد كل آية
    if (_reciteScopeMode == _ReciteScopeMode.ayahByAyah || _reciteManualNextAfterAyah) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'أتممت الآية ✓ — اضغط التالية أو 🎙️',
      );
      return;
    }

    if (!_pageMemoryCache.containsKey(completed.page)) {
      await _ensurePageLoaded(completed.page);
    }
    if (!mounted || !_isReciteMode || mySession != _reciteSessionId) return;

    final pageList = _pageMemoryCache[completed.page] ?? const <_QuranAyah>[];
    final idx = pageList.indexWhere((a) => a.key == completed.key);
    final bool hasMoreOnPage = idx != -1 && idx + 1 < pageList.length;

    if (_reciteScopeMode == _ReciteScopeMode.fullPage && !hasMoreOnPage) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'أتممت تسميع الصفحة كاملة ✓',
      );
      await _awardAndShowReciteSummary(
        isSurah: false,
        completedAyah: completed,
      );
      return;
    }

    if (hasMoreOnPage) {
      final nextOnPage = pageList[idx + 1];
      if (_reciteScopeMode == _ReciteScopeMode.fullSurah &&
          nextOnPage.surahNumber != completed.surahNumber) {
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'أتممت تسميع سورة ${_surahByNumber(completed.surahNumber).name} كاملة ✓',
        );
        await _awardAndShowReciteSummary(
          isSurah: true,
          completedAyah: completed,
        );
        return;
      }
      await _startRecitingFromAyah(
        nextOnPage,
        resetProgress: true,
        autoStartListen: true,
        keepCompletedSet: true,
      );
      return;
    }

    final nextPage = completed.page + 1;
    if (nextPage <= _totalPages) {
      await _ensurePageLoaded(nextPage);
      final nextList = _pageMemoryCache[nextPage] ?? const <_QuranAyah>[];
      if (nextList.isNotEmpty && mounted && _isReciteMode && mySession == _reciteSessionId) {
        if (_reciteScopeMode == _ReciteScopeMode.fullSurah &&
            nextList.first.surahNumber != completed.surahNumber) {
          _transitionReciteState(
            _ReciteEngineState.paused,
            statusMsg: 'أتممت تسميع سورة ${_surahByNumber(completed.surahNumber).name} كاملة ✓',
          );
          await _awardAndShowReciteSummary(
            isSurah: true,
            completedAyah: completed,
          );
          return;
        }
        await _startRecitingFromAyah(
          nextList.first,
          resetProgress: true,
          autoStartListen: true,
          keepCompletedSet: true,
        );
        return;
      }
    }

    if (_reciteScopeMode == _ReciteScopeMode.fullSurah) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'أتممت تسميع سورة ${_surahByNumber(completed.surahNumber).name} كاملة ✓',
      );
      await _awardAndShowReciteSummary(
        isSurah: true,
        completedAyah: completed,
      );
      return;
    }

    _transitionReciteState(
      _ReciteEngineState.paused,
      statusMsg: 'أتممت التسميع بنجاح ✓',
    );
  }

  Future<void> _awardAndShowReciteSummary({
    required bool isSurah,
    required _QuranAyah completedAyah,
  }) async {
    final int ayahsDone = math.max(1, _reciteCompletedKeys.length);
    final int mistakes = _reciteSessionMistakes;
    final int hints = _reciteSessionHints;
    final bool alreadyAwarded = _reciteSessionEarnedPoints > 0;
    final int earned = alreadyAwarded
        ? _reciteSessionEarnedPoints
        : math.max(ayahsDone * 2, ayahsDone * 10 - mistakes * 3 - hints);
    final int accuracy =
        (100 - ((mistakes * 10 + hints * 3) / ayahsDone)).round().clamp(0, 100);

    if (!alreadyAwarded) {
      _applyState(() {
        _reciteTotalPoints += earned;
        _reciteSessionEarnedPoints = earned;
      });
    }
    await _persistRecitePrefs();

    if (!mounted) return;

    final int nextPage = completedAyah.page + 1;
    final bool hasNextPage = !isSurah && nextPage <= _totalPages;
    final int nextSurahNum = completedAyah.surahNumber + 1;
    final bool hasNextSurah = isSurah && nextSurahNum <= 114;
    final String titleText = isSurah
        ? 'أتممت سورة ${_surahByNumber(completedAyah.surahNumber).name}'
        : 'أتممت صفحة ${_toArabicDigits(completedAyah.page)}';
    final Color isDarkBg = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF141D1B)
        : Colors.white;
    final Color ink = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFEAF3F0)
        : const Color(0xFF182421);
    final Color sub = Theme.of(context).brightness == Brightness.dark
        ? Colors.white70
        : const Color(0xFF5D6D69);
    const teal = Color(0xFF0F766E);
    const gold = Color(0xFFD97706);

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dlgCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: isDarkBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          contentPadding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: gold.withOpacity(0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.emoji_events_rounded, color: gold, size: 34),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'ما شاء الله، أحسنت!',
                textAlign: TextAlign.center,
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                titleText,
                textAlign: TextAlign.center,
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 13.5,
                  color: teal,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                      decoration: BoxDecoration(
                        color: teal.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Text(
                            '${_toArabicDigits(accuracy)}٪',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: teal,
                            ),
                          ),
                          Text(
                            'الدقة',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 11,
                              color: sub,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                      decoration: BoxDecoration(
                        color: gold.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Text(
                            '+${_toArabicDigits(earned)}',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: gold,
                            ),
                          ),
                          Text(
                            'نقطة',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 11,
                              color: sub,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                      decoration: BoxDecoration(
                        color: Colors.blueGrey.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Text(
                            _toArabicDigits(ayahsDone),
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: ink,
                            ),
                          ),
                          Text(
                            'آيات',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 11,
                              color: sub,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'الأخطاء: ${_toArabicDigits(mistakes)}  •  التلميحات: ${_toArabicDigits(hints)}  •  رصيدك: ⭐ ${_toArabicDigits(_reciteTotalPoints)}',
                textAlign: TextAlign.center,
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 11.8,
                  color: sub,
                ),
              ),
              const SizedBox(height: 16),
              if (hasNextPage || hasNextSurah) ...[
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: teal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () async {
                    Navigator.pop(dlgCtx);
                    if (hasNextPage) {
                      await _ensurePageLoaded(nextPage);
                      final nextList = _pageMemoryCache[nextPage] ?? const <_QuranAyah>[];
                      if (nextList.isNotEmpty && mounted) {
                        _jumpToPage(nextPage, animate: true);
                        await _startRecitingFromAyah(
                          nextList.first,
                          resetProgress: true,
                          autoStartListen: true,
                          keepCompletedSet: false,
                        );
                      }
                    } else if (hasNextSurah) {
                      final target = await _findExactSurahStartAyah(nextSurahNum);
                      if (target != null && mounted) {
                        await _startRecitingFromAyah(
                          target,
                          resetProgress: true,
                          autoStartListen: true,
                          keepCompletedSet: false,
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.arrow_back_rounded, size: 20),
                  label: Text(
                    hasNextPage
                        ? 'الانتقال للصفحة التالية (${_toArabicDigits(nextPage)})'
                        : 'سورة ${_surahByNumber(nextSurahNum).name}',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 13.8,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: teal,
                        side: BorderSide(color: teal.withOpacity(0.5)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () async {
                        Navigator.pop(dlgCtx);
                        if (isSurah) {
                          final target = await _findExactSurahStartAyah(completedAyah.surahNumber);
                          if (target != null && mounted) {
                            await _startRecitingFromAyah(
                              target,
                              resetProgress: true,
                              autoStartListen: true,
                              keepCompletedSet: false,
                            );
                          }
                        } else {
                          final pList =
                              _pageMemoryCache[completedAyah.page] ?? const <_QuranAyah>[];
                          if (pList.isNotEmpty && mounted) {
                            await _startRecitingFromAyah(
                              pList.first,
                              resetProgress: true,
                              autoStartListen: true,
                              keepCompletedSet: false,
                            );
                          }
                        }
                      },
                      child: Text(
                        'إعادة',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: teal,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(dlgCtx),
                      child: Text(
                        'تم',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: sub,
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
  }

  Future<void> _checkDeviceArabicSpeech(
    StateSetter setSheetState, {
    bool Function()? isSheetOpen,
  }) async {
    void safeSheetUpdate(VoidCallback fn) {
      if (!mounted) return;
      if (isSheetOpen != null && !isSheetOpen()) return;
      try {
        setSheetState(fn);
      } catch (_) {}
    }

    safeSheetUpdate(() {
      _speechCheckingLocales = true;
      _speechOfflineStatusMsg = 'جاري فحص حزمة اللغة العربية على الجهاز...';
    });
    try {
      final ok = await _ensureSpeechReady();
      if (!mounted || (isSheetOpen != null && !isSheetOpen())) return;
      if (!ok) {
        safeSheetUpdate(() {
          _speechCheckingLocales = false;
          _speechOfflineStatusMsg =
              'خدمة التعرّف الصوتي غير متاحة — تأكد من إذن الميكروفون وخدمات Google والاتصال بالإنترنت.';
        });
        return;
      }
      final locales = await _speech.locales();
      if (!mounted || (isSheetOpen != null && !isSheetOpen())) return;
      final arList = locales
          .where((l) => l.localeId.toLowerCase().startsWith('ar'))
          .toList();
      safeSheetUpdate(() {
        _speechCheckingLocales = false;
        if (arList.isNotEmpty) {
          final names = arList.take(3).map((l) => l.localeId).join('، ');
          _speechOfflineStatusMsg =
              'تم العثور على العربية ($names) — يعتمد التسميع على خدمة الصوت في الجهاز (يتطلب إنترنت أو حزمة لغة عربية مثبتة).';
        } else {
          _speechOfflineStatusMsg =
              'لم يتم العثور على العربية ضمن لغات الإملاء — افتح إعدادات اللغة وأضف العربية.';
        }
      });
    } catch (_) {
      safeSheetUpdate(() {
        _speechCheckingLocales = false;
        _speechOfflineStatusMsg = 'تعذر فحص اللغات حالياً — حاول مرة أخرى.';
      });
    }
  }


  Future<void> _stopReciting({bool updateUi = true}) async {
    _setKeepScreenOn(false);
    _cancelReciteRestartTimer();
    _cancelTalqeenPauseTimer();
    _correctionClipTimer?.cancel();
    _speechIsTransitioning = true;
    _localAsrActive = false;
    final int stopSession = ++_reciteSessionId;
    final bool wasPlayingCorrection = _reciteCorrectionPlaying;
    try {
      await OfflineQuranAsrService.instance.stopListening();
    } catch (_) {}
    try {
      await _speech.cancel();
    } catch (_) {}
    await _stopOfflineTts();
    if (wasPlayingCorrection) {
      await _stopAyahPlayback(updateUi: updateUi);
    }
    try {
      await _ayahPlayer.setPlaybackRate(1.0);
    } catch (_) {}
    // إذا بدأت جلسة تسميع/تلاوة جديدة أثناء الإيقاف، لا تمسح حالتها الجديدة!
    if (stopSession != _reciteSessionId) return;
    _speechIsTransitioning = false;
    _talqeenAwaitingRepeat = false;
    _talqeenRemainingRepeats = 0;
    _reciteRestartAttempts = 0;
    _speechConsumedTokenCount = 0;
    _speechAyahBaseMatched = 0;
    _stopReciteElapsedTimer();
    _reciteElapsedSeconds = 0;
    _lastLocalUtteranceSeq = -1;
    _localSkipTokensForSeq = 0;
    _reciteActionBusy = false;
    _reciteRevealedIndices.clear();
    _reciteSlightDiffIndices.clear();
    _reciteCompletedKeys.clear();
    _reciteAwardedKeys.clear();
    _reciteMistakesLog.clear();
    _reciteSessionEarnedPoints = 0;
    _reciteAyahMistakes = 0;
    _reciteAyah = null;
    _reciteExpectedWords = const <String>[];
    _reciteMatchedCount = 0;
    _reciteMistakeWordIndex = null;
    _reciteLastHeardWords = '';
    if (updateUi) {
      _transitionReciteState(_ReciteEngineState.idle, statusMsg: '');
    } else {
      _reciteEngineState = _ReciteEngineState.idle;
      _isReciteMode = false;
      _isReciteListening = false;
      _reciteMistakeStop = false;
      _reciteCorrectionPlaying = false;
      _reciteUserPaused = false;
      _stopReciteWatchdog();
      _stopReciteElapsedTimer();
    }
    _resumeAfterInterruption = false;
  }

  // ===== عداد شاشة التسميع البيضاء + منع تجمد زر التسجيل + تزامن تقليب الصفحة =====

  void _startReciteElapsedTimer() {
    if (_reciteElapsedTimer?.isActive == true) return;
    _reciteElapsedTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || !_isReciteMode || !_isReciteListening) return;
      _applyState(() => _reciteElapsedSeconds++);
    });
  }

  void _stopReciteElapsedTimer() {
    _reciteElapsedTimer?.cancel();
    _reciteElapsedTimer = null;
  }

  String _formatElapsed(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _syncReciteToPageOnFlip(int newPage) {
    final list = _pageMemoryCache[newPage];
    if (list == null || list.isEmpty) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'انتقلت لصفحة جديدة — اضغط الميكروفون للبدء منها',
      );
      return;
    }
    final nextAyah = list.first;
    final words = _extractReciteWords(nextAyah);
    if (words.isEmpty) return;
    // تحديث آلي لنفس الآية/الصفحة الحالية لا يعيد المؤشر
    if (_reciteAyah?.page == newPage) return;
    final bool wasListening =
        _reciteEngineState == _ReciteEngineState.listening;
    _lastLocalUtteranceSeq = -1;
    _localSkipTokensForSeq = 0;
    _utteranceAnchorAyahKey = nextAyah.key;
    _utteranceAnchorWordIdx = 0;
    _applyState(() {
      _reciteAyah = nextAyah;
      _reciteExpectedWords = words;
      _reciteMatchedCount = 0;
      _reciteMistakeWordIndex = null;
      _reciteRevealedIndices.clear();
      _reciteSlightDiffIndices.clear();
      _reciteStatusMsg = 'جاهز من صفحة ${_toArabicDigits(newPage)} — اقرأ أو اضغط الميكروفون';
    });
    // جلسة جديدة حتى لا تُطابق كلمات الصفحة السابقة مع الآية الجديدة
    if (wasListening) {
      OfflineQuranAsrService.instance.setCaptureMuted(true);
      _speechConsumedTokenCount = 0;
      _speechAyahBaseMatched = 0;
      unawaited(_beginSpeechListen(isRestart: true));
    }
  }

  Future<void> _handleReciteMicButtonTap() async {
    if (_reciteActionBusy) return;
    final ayah = _reciteAyah;
    if (ayah == null) return;
    _reciteActionBusy = true;
    try {
      HapticFeedback.lightImpact();
      if (_reciteCorrectionPlaying) {
        _cancelTalqeenPauseTimer();
        _reciteSessionId++;
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'توقف مؤقت — اضغط الميكروفون للمتابعة',
        );
        unawaited(_stopAyahPlayback());
        unawaited(OfflineQuranAsrService.instance.stopListening().catchError((_) {}));
        _localAsrActive = false;
        return;
      }
      if (_isReciteListening) {
        _reciteSessionId++;
        _localAsrActive = false;
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'متوقف مؤقتاً — اضغط الميكروفون للاستمرار',
        );
        // أغلق الميكروفون فعلياً عند الإيقاف المؤقت حتى لا يظل مفتوحاً أو متجمداً
        unawaited(OfflineQuranAsrService.instance.stopListening().catchError((_) {}));
        unawaited(_speech.stop().catchError((_) {}));
        return;
      }
      // استجابة بصرية فورية (<16ms) حتى لا يبدو الزر متجمداً أبداً!
      _transitionReciteState(
        _ReciteEngineState.preparing,
        statusMsg: 'جاري تشغيل الميكروفون...',
      );
      if (_reciteMistakeStop) {
        await _startRecitingFromAyah(
          ayah,
          resetProgress: false,
          autoStartListen: true,
          keepCompletedSet: true,
        );
      } else if (_reciteScopeMode == _ReciteScopeMode.talqeen &&
          !_talqeenAwaitingRepeat) {
        await _startRecitingFromAyah(
          ayah,
          resetProgress: true,
          autoStartListen: true,
          keepCompletedSet: true,
        );
      } else {
        await _beginSpeechListen(isRestart: false);
      }
    } finally {
      _reciteActionBusy = false;
    }
  }

  // ===== وضع "اختبر حفظك" (صفحة بيضاء فارغة، نقرة لكل آية لإظهارها) =====

  Future<void> _startMemTestMode() async {
    await _stopIdealReader();
    await _stopReciting(updateUi: false);
    await _ensurePageLoaded(_currentPage);
    if (!mounted) return;
    _setKeepScreenOn(true);
    _applyState(() {
      _isMemTestMode = true;
      _memTestRevealedAyahKeys.clear();
      _selectedAyah = null;
    });
  }

  void _stopMemTestMode() {
    _setKeepScreenOn(false);
    _applyState(() {
      _isMemTestMode = false;
      _memTestRevealedAyahKeys.clear();
    });
  }

  void _toggleMemTestAyah(String ayahKey) {
    HapticFeedback.selectionClick();
    _applyState(() {
      if (_memTestRevealedAyahKeys.contains(ayahKey)) {
        _memTestRevealedAyahKeys.remove(ayahKey);
      } else {
        _memTestRevealedAyahKeys.add(ayahKey);
      }
    });
  }

  // ===== وضع "القارئ المثالي" (تمرير رأسي متصل للمصحف كله نزولاً صفحة بعد صفحة) =====

  ScrollController _scrollControllerForPage(int page) {
    final existing = _pageScrollControllers[page];
    if (existing != null) return existing;
    final created = ScrollController();
    _pageScrollControllers[page] = created;
    return created;
  }

  ScrollController _ensureIdealReaderListController() {
    _idealReaderListController ??= ScrollController();
    return _idealReaderListController!;
  }

  Future<void> _startIdealReader() async {
    if (_isReciteMode) await _stopReciting();
    if (_isMemTestMode) _stopMemTestMode();
    await _ensurePageLoaded(_currentPage);
    if (_currentPage + 1 <= _totalPages) {
      unawaited(_ensurePageLoaded(_currentPage + 1));
    }
    if (_currentPage + 2 <= _totalPages) {
      unawaited(_ensurePageLoaded(_currentPage + 2));
    }
    final listCtrl = _ensureIdealReaderListController();
    if (listCtrl.hasClients) {
      try {
        listCtrl.jumpTo(0);
      } catch (_) {}
    }
    _setKeepScreenOn(true);
    _applyState(() {
      _idealReaderStartPage = _currentPage.clamp(1, _totalPages);
      _isIdealReaderActive = true;
      _idealReaderPaused = false;
      _showChrome = false;
    });
    _startIdealReaderLoop();
  }

  void _toggleIdealReaderPause() {
    _applyState(() => _idealReaderPaused = !_idealReaderPaused);
    if (_idealReaderPaused) {
      _idealReaderTimer?.cancel();
      _idealReaderTimer = null;
    } else {
      _startIdealReaderLoop();
    }
  }

  Future<void> _stopIdealReader() async {
    _idealReaderTimer?.cancel();
    _idealReaderTimer = null;
    _setKeepScreenOn(false);
    if (!mounted) return;
    final int resumePage = _currentPage;
    _applyState(() {
      _isIdealReaderActive = false;
      _idealReaderPaused = false;
      _showChrome = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _jumpToPage(resumePage);
    });
  }

  void _startIdealReaderLoop() {
    _idealReaderTimer?.cancel();
    _idealReaderTimer = Timer.periodic(const Duration(milliseconds: 40), (_) {
      if (!mounted || !_isIdealReaderActive || _idealReaderPaused) return;
      final sc = _idealReaderListController;
      if (sc == null || !sc.hasClients) return;
      final pos = sc.position;
      if (pos.maxScrollExtent <= 2.0) return;
      if (pos.pixels >= pos.maxScrollExtent - 2.0) {
        unawaited(_stopIdealReader());
        return;
      }
      final double step = 1.05 * _idealReaderSpeed;
      final double nextOffset = (pos.pixels + step).clamp(0.0, pos.maxScrollExtent);
      sc.jumpTo(nextOffset);
    });
  }

}
