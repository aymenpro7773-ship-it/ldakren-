part of '../quran_tab.dart';

// تشغيل الآيات والسور، الاتصال بالإنترنت، التلقين الصوتي، واختيار القارئ

extension _QuranAudioExt on _QuranScreenState {
  Future<bool> _hasInternetConnection({int timeoutMs = 2500}) async {
    Future<bool> checkHost(String host) async {
      try {
        final res = await InternetAddress.lookup(host)
            .timeout(Duration(milliseconds: timeoutMs));
        return res.isNotEmpty && res.first.rawAddress.isNotEmpty;
      } catch (_) {
        return false;
      }
    }

    // فحص متوازٍ مع مهلة قصيرة حتى لا يحجب تعثّر مضيف واحد المسارات البديلة (fallback)
    final results = await Future.wait<bool>([
      checkHost('everyayah.com'),
      checkHost('cdn.islamic.network'),
      checkHost('mp3quran.net'),
    ]);
    return results.any((ok) => ok);
  }

  void _showNoInternetAudioMessage([String? customMsg]) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF991B1B),
        duration: const Duration(seconds: 3),
        content: Row(
          children: [
            const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                customMsg ??
                    'لا يوجد اتصال بالإنترنت حالياً. يرجى الاتصال بالإنترنت للاستماع للتلاوة.',
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _stopAyahPlayback({bool updateUi = true}) async {
    _correctionClipTimer?.cancel();
    _correctionClipTimer = null;
    _ayahPlayToken++;
    try {
      await _ayahPlayer.stop();
    } catch (_) {}
    if (updateUi && mounted) {
      _applyState(() {
        _playingAyahKey = null;
        _playingAyah = null;
        _isAyahPlaying = false;
        _isAyahLoading = false;
        if (_reciteCorrectionPlaying) {
          _reciteCorrectionPlaying = false;
        }
      });
    }
  }

  Future<void> _playAyah(
    _QuranAyah ayah, {
    bool keepReciteMode = false,
    int? snippetStartWordIdx,
    int? snippetTotalWords,
  }) async {
    final int token = ++_ayahPlayToken;
    if (!keepReciteMode && _isReciteMode) {
      await _stopReciting(updateUi: false);
    }
    if (_playingSurahNumber != null) {
      await NotificationService.stopAudioTrack();
    }
    if (mounted) {
      _applyState(() {
        _playingAyah = ayah;
        _playingAyahKey = ayah.key;
        _isAyahLoading = true;
        _isAyahPlaying = false;
        _selectedAyah = null;
      });
    }

    try {
      await _ayahPlayer.stop();
      final selectedReciter = _currentReciter;
      final ayahReciter = _resolveAyahReciter(forRecite: keepReciteMode);
      final primaryUrl = ayahReciter.ayahUrl(ayah.surahNumber, ayah.numberInSurah);
      final mirrorUrl = ayahReciter.fallbackAyahUrl(ayah.globalNumber);
      if (primaryUrl == null && mirrorUrl == null) {
        await _stopAyahPlayback();
        return;
      }
      if (!selectedReciter.supportsAyah && mounted) {
        if (keepReciteMode) {
          _applyState(() {
            _reciteStatusMsg =
                '${_reciteScopeMode == _ReciteScopeMode.talqeen ? 'تلقين' : 'تصحيح'} بصوت ${ayahReciter.name}';
          });
        } else {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 4),
              content: Text(
                '${selectedReciter.name} لا يدعم وضع آية بآية (متاح سور كاملة فقط) — تم الانتقال تلقائياً إلى ${ayahReciter.name}',
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  color: Colors.white,
                ),
              ),
            ),
          );
        }
      }

      try {
        await _ayahPlayer.setPlaybackRate(keepReciteMode ? _reciteAudioRate : 1.0);
      } catch (_) {}

      bool started = false;
      final String? cachedPath = _ayahAudioCachePaths['${ayahReciter.id}_${ayah.key}'];
      if (cachedPath != null && File(cachedPath).existsSync()) {
        try {
          await _ayahPlayer
              .play(DeviceFileSource(cachedPath))
              .timeout(const Duration(seconds: 8));
          started = true;
        } catch (_) {
          _ayahAudioCachePaths.remove('${ayahReciter.id}_${ayah.key}');
        }
      }
      if (!started) {
        for (final candidateUrl in <String?>[primaryUrl, mirrorUrl]) {
          if (candidateUrl == null || candidateUrl.isEmpty) continue;
          try {
            await _ayahPlayer
                .play(UrlSource(candidateUrl))
                .timeout(const Duration(seconds: 10));
            started = true;
            unawaited(_cacheAyahAudioUrl(ayahReciter.id, ayah.key, candidateUrl));
            break;
          } catch (_) {
            if (!mounted || token != _ayahPlayToken) return;
          }
        }
      }
      if (!started) {
        throw Exception('تعذر تحميل ملف الصوت من الخادمين');
      }
      if (!mounted || token != _ayahPlayToken) return;

      // تحميل مسبق للآيتين التاليتين لمنع التقطيع عند البدء من منتصف الصفحة/السورة
      if (!keepReciteMode || _reciteScopeMode == _ReciteScopeMode.talqeen) {
        unawaited(_prefetchNextAyahsAudio(ayah, ayahReciter));
      }

      // تصحيح موضعي للآيات الطويلة: انتقل مباشرة لموضع كلمة الخطأ وشغّل بضع ثوانٍ فقط بدل إعادة الآية كاملة!
      if (keepReciteMode &&
          snippetStartWordIdx != null &&
          snippetTotalWords != null &&
          snippetTotalWords >= 8) {
        try {
          Duration? totalDur = await _ayahPlayer.getDuration();
          if (totalDur == null || totalDur.inMilliseconds < 1500) {
            await Future<void>.delayed(const Duration(milliseconds: 350));
            if (!mounted || token != _ayahPlayToken) return;
            totalDur = await _ayahPlayer.getDuration();
          }
          if (totalDur != null && totalDur.inMilliseconds > 2500) {
            final double startFrac =
                ((snippetStartWordIdx - 1).clamp(0, snippetTotalWords - 1)) /
                    snippetTotalWords;
            final int seekMs = (totalDur.inMilliseconds * startFrac)
                .round()
                .clamp(0, totalDur.inMilliseconds - 1500);
            if (seekMs > 800) {
              await _ayahPlayer.seek(Duration(milliseconds: seekMs));
            }
            // مدة مناسبة لتغطية كلمتين إلى ثلاث كلمات حول الخطأ
            final double perWordMs = totalDur.inMilliseconds / snippetTotalWords;
            final int rawClipMs = (perWordMs * 3.2 / _reciteAudioRate).round();
            final int clipMs = rawClipMs.clamp(2800, 5600);
            _correctionClipTimer?.cancel();
            _correctionClipTimer = Timer(Duration(milliseconds: clipMs), () {
              if (!mounted || token != _ayahPlayToken) return;
              unawaited(_finishSnippetCorrectionAndResume(token));
            });
          }
        } catch (_) {}
      }

      if (!mounted || token != _ayahPlayToken) return;
      _applyState(() {
        _isAyahLoading = false;
        _isAyahPlaying = true;
      });
    } catch (_) {
      if (!mounted || token != _ayahPlayToken) return;
      final bool online = await _hasInternetConnection(timeoutMs: 1600);
      if (!mounted || token != _ayahPlayToken) return;
      await _stopAyahPlayback();
      if (keepReciteMode) {
        final bool isTalqeen = _reciteScopeMode == _ReciteScopeMode.talqeen;
        final int safeIdx = _reciteExpectedWords.isEmpty
            ? 0
            : (_reciteMistakeWordIndex ?? 0).clamp(0, _reciteExpectedWords.length - 1);
        final String wordLabel =
            _reciteExpectedWords.isEmpty ? '' : _reciteExpectedWords[safeIdx];
        if (!isTalqeen && OfflineQuranAsrService.instance.isStreamAlive) {
          _reciteMistakeFreezeUntil = DateTime.now().add(const Duration(milliseconds: 900));
          _speechConsumedTokenCount = 0;
          _localSkipTokensForSeq = 0;
          _speechAyahBaseMatched = safeIdx;
          _transitionReciteState(
            _ReciteEngineState.listening,
            statusMsg: wordLabel.isNotEmpty
                ? 'انتبه عند «$wordLabel» — أكمل القراءة أو أعدها'
                : 'تابع القراءة بهدوء — المحرك المحلي يستمع',
            keepMistakeStop: true,
          );
        } else if (!online) {
          _transitionReciteState(
            _ReciteEngineState.paused,
            statusMsg: isTalqeen
                ? 'لا يوجد اتصال لصوت الشيخ — أعد الاتصال أو اضغط 🎙️ للمحاولة'
                : (wordLabel.isNotEmpty
                    ? 'أخطأت عند «$wordLabel» — لا يوجد اتصال لصوت القارئ'
                    : 'لا يوجد اتصال لصوت القارئ — اضغط 🎙️ للمتابعة'),
            keepMistakeStop: !isTalqeen,
          );
        } else {
          _transitionReciteState(
            _ReciteEngineState.paused,
            statusMsg: isTalqeen
                ? 'تعذر تحميل صوت الشيخ — تحقق من الشبكة أو اضغط 🎙️ للتسميع'
                : 'تعذر تشغيل صوت التصحيح — اضغط 🎙️ للمحاولة مجدداً',
            keepMistakeStop: !isTalqeen,
          );
        }
      } else {
        if (!online) {
          _showNoInternetAudioMessage();
        } else {
          _showNoInternetAudioMessage(
            'تعذر تحميل صوت الآية الآن. تحقق من جودة الإنترنت وحاول مجدداً.',
          );
        }
      }
    }
  }

  Future<void> _toggleAyahPauseResume() async {
    if (_playingAyah == null) return;
    try {
      if (_isAyahPlaying) {
        await _ayahPlayer.pause();
        if (mounted) _applyState(() => _isAyahPlaying = false);
      } else {
        await _ayahPlayer.resume();
        if (mounted) _applyState(() => _isAyahPlaying = true);
      }
    } catch (_) {}
  }

  Future<void> _stepAyah(int delta) async {
    final cur = _playingAyah;
    if (cur == null) return;
    if (!_pageMemoryCache.containsKey(cur.page)) {
      await _ensurePageLoaded(cur.page);
    }
    final list = _pageMemoryCache[cur.page] ?? const <_QuranAyah>[];
    final idx = list.indexWhere((a) => a.key == cur.key);
    if (idx != -1) {
      final targetIdx = idx + delta;
      if (targetIdx >= 0 && targetIdx < list.length) {
        await _playAyah(list[targetIdx]);
        return;
      }
    }
    final nextPage = delta > 0 ? cur.page + 1 : cur.page - 1;
    if (nextPage < 1 || nextPage > _totalPages) {
      await _stopAyahPlayback();
      return;
    }
    await _ensurePageLoaded(nextPage);
    final nextList = _pageMemoryCache[nextPage] ?? const <_QuranAyah>[];
    if (nextList.isEmpty) {
      await _stopAyahPlayback();
      return;
    }
    _jumpToPage(nextPage);
    await _playAyah(delta > 0 ? nextList.first : nextList.last);
  }

  _QuranReciter _resolveAyahReciter({bool forRecite = true}) {
    if (forRecite) {
      for (final r in _reciters) {
        if (r.id == _reciteReplyReciterId && r.supportsAyah) return r;
      }
    }
    if (_currentReciter.supportsAyah) return _currentReciter;
    for (final r in _reciters) {
      if (r.id == 'ghamdi' && r.supportsAyah) return r;
    }
    for (final r in _reciters) {
      if (r.id == _lastAyahReciterId && r.supportsAyah) return r;
    }
    for (final r in _reciters) {
      if (r.id == 'husary_muallim') return r;
    }
    return _reciters.first;
  }

  Future<void> _handleAyahCompleted() async {
    if (_reciteCorrectionPlaying && _isReciteMode) {
      if (!mounted) return;
      final current = _reciteAyah;

      // وضع التلقين (المعلم): يكرر الشيخ الآية N مرات ثم يفتح الميكروفون للمستخدم
      if (_reciteScopeMode == _ReciteScopeMode.talqeen && !_talqeenAwaitingRepeat) {
        _applyState(() {
          _playingAyahKey = null;
          _playingAyah = null;
          _isAyahPlaying = false;
          _isAyahLoading = false;
        });

        if (_reciteUserPaused || current == null) {
          _applyState(() => _reciteCorrectionPlaying = false);
          return;
        }

        if (_talqeenRemainingRepeats > 1) {
          _talqeenRemainingRepeats--;
          final int mySession = _reciteSessionId;
          _applyState(() {
            _reciteStatusMsg =
                'إعادة الشيخ... (متبقٍ ${_toArabicDigits(_talqeenRemainingRepeats)})';
          });
          _talqeenPauseTimer?.cancel();
          _talqeenPauseTimer = Timer(
            Duration(milliseconds: _reciteAdvanceDelayMs.clamp(250, 2500)),
            () {
              if (!mounted ||
                  mySession != _reciteSessionId ||
                  !_isReciteMode ||
                  _reciteUserPaused ||
                  _reciteAyah == null) {
                return;
              }
              unawaited(_playAyah(_reciteAyah!, keepReciteMode: true));
            },
          );
          return;
        }

        // انتهت تكرارات الشيخ لهذه الآية
        if (_reciteTalqeenListenOnly) {
          if (_reciteBeepOnTurn) {
            unawaited(SystemSound.play(SystemSoundType.click));
            HapticFeedback.lightImpact();
          }
          if (_reciteManualNextAfterAyah) {
            _transitionReciteState(
              _ReciteEngineState.paused,
              statusMsg: 'ردّد الآية الآن — ثم اضغط التالية',
            );
            return;
          }
          final int mySession = _reciteSessionId;
          _applyState(() {
            _reciteCorrectionPlaying = false;
            _reciteStatusMsg = 'ردّد الآية الآن... (انتقال تلقائي)';
          });
          _talqeenPauseTimer?.cancel();
          _talqeenPauseTimer = Timer(
            Duration(milliseconds: _reciteRepeatWaitMs.clamp(1200, 8000)),
            () {
              if (!mounted ||
                  mySession != _reciteSessionId ||
                  !_isReciteMode ||
                  _reciteUserPaused) {
                return;
              }
              unawaited(_advanceAfterTalqeenAyah(current));
            },
          );
          return;
        }

        // إشارة لطيفة ليعرف المستخدم أن دوره للترديد قد بدأ
        if (_reciteBeepOnTurn) {
          unawaited(SystemSound.play(SystemSoundType.click));
          HapticFeedback.lightImpact();
        }

        // افتح الميكروفون ليردد المستخدم الآية (عبر نفس جلسة البث المحلي إن كانت مفتوحة!)
        _talqeenAwaitingRepeat = true;
        _reciteMatchedCount = 0;
        _reciteMistakeWordIndex = null;
        _reciteRevealedIndices.clear();
        _reciteSlightDiffIndices.clear();
        _speechConsumedTokenCount = 0;
        _speechAyahBaseMatched = 0;
        if (OfflineQuranAsrService.instance.isStreamAlive && _reciteUseLocalAsr) {
          _localAsrActive = true;
          _transitionReciteState(
            _ReciteEngineState.listening,
            statusMsg: 'دورك الآن 🎙️ ردّد الآية',
          );
          return;
        }
        if (_reciteUseLocalAsr &&
            await OfflineQuranAsrService.instance.isModelDownloaded()) {
          _localAsrDownloaded = true;
          if (!mounted || !_isReciteMode || _reciteUserPaused) return;
          await _beginSpeechListen(isRestart: false);
          return;
        }
        final ready = await _ensureSpeechReady();
        if (!mounted || !_isReciteMode || _reciteUserPaused) return;
        if (ready) {
          await _beginSpeechListen(isRestart: false);
        } else {
          _transitionReciteState(
            _ReciteEngineState.paused,
            statusMsg: 'تعذر تشغيل الميكروفون — اضغط 🎙️ أو فعّل الاستماع فقط',
          );
        }
        return;
      }

      // تصحيح صوتي بعد خطأ في أوضاع التسميع الأخرى
      final bool autoResume =
          _reciteAutoResumeAfterCorrect && _isReciteMode && !_reciteUserPaused;
      _applyState(() {
        _playingAyahKey = null;
        _playingAyah = null;
        _isAyahPlaying = false;
        _isAyahLoading = false;
      });
      if (autoResume) {
        // عودة فورية لنفس جلسة الاستماع المحلية بلا إعادة تشغيل الميكروفون!
        if (OfflineQuranAsrService.instance.isStreamAlive && _reciteUseLocalAsr) {
          _localAsrActive = true;
          _speechConsumedTokenCount = 0;
          _speechAyahBaseMatched = _reciteMatchedCount;
          _transitionReciteState(
            _ReciteEngineState.listening,
            statusMsg: 'انتهى التصحيح — أكمل من مكانك 🎙️',
          );
          return;
        }
        _transitionReciteState(
          _ReciteEngineState.preparing,
          statusMsg: 'انتهى التصحيح — جاري متابعة الاستماع...',
        );
        if (_reciteUseLocalAsr &&
            await OfflineQuranAsrService.instance.isModelDownloaded()) {
          if (!mounted || !_isReciteMode || _reciteUserPaused) return;
          await _beginSpeechListen(isRestart: true);
        } else {
          _scheduleAutoRestartListen(delayMs: 360);
        }
      } else {
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'انتهى التصحيح — اضغط 🎙️ لإعادة التسميع',
          keepMistakeStop: true,
        );
      }
      return;
    }
    final cur = _playingAyah;
    if (cur == null || !mounted) return;
    await _stepAyah(1);
  }

  Future<void> _advanceAfterTalqeenAyah(_QuranAyah completed) async {
    _reciteCompletedKeys.add(completed.key);
    if (!_pageMemoryCache.containsKey(completed.page)) {
      await _ensurePageLoaded(completed.page);
    }
    if (!mounted || !_isReciteMode || _reciteUserPaused) return;
    final pageList = _pageMemoryCache[completed.page] ?? const <_QuranAyah>[];
    final idx = pageList.indexWhere((a) => a.key == completed.key);
    if (idx != -1 && idx + 1 < pageList.length) {
      await _startRecitingFromAyah(
        pageList[idx + 1],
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
      if (nextList.isNotEmpty && mounted && _isReciteMode && !_reciteUserPaused) {
        _jumpToPage(nextPage);
        await _startRecitingFromAyah(
          nextList.first,
          resetProgress: true,
          autoStartListen: true,
          keepCompletedSet: true,
        );
        return;
      }
    }
    _transitionReciteState(
      _ReciteEngineState.paused,
      statusMsg: 'أتممت التلقين بنجاح ✓',
    );
  }

  Future<void> _playSurahInBackground(int surahNumber) async {
    await _stopReciting();
    await _stopAyahPlayback();
    final reciter = _currentReciter;
    final surah = _surahByNumber(surahNumber);

    if (!reciter.supportsSurah(surahNumber)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
            content: Text(
              'سورة ${surah.name} غير متوفرة حالياً بصوت ${reciter.name} (المتوفر: ${_toArabicDigits(reciter.surahCount)} سورة). اختر قارئاً آخر.',
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                color: Colors.white,
              ),
            ),
          ),
        );
      }
      return;
    }

    if (_playingSurahNumber == surahNumber) {
      await NotificationService.pauseOrResumeAudioTrack();
      return;
    }

    if (mounted) {
      _applyState(() {
        _playingSurahNumber = surahNumber;
        _isSurahLoading = true;
        _isSurahPlaying = false;
      });
    }

    await _ensureSurahDownloadsScanned();
    final key = _surahDownloadKey(reciter.id, surahNumber);
    final dirPath = await _ensureSurahDownloadsDir();
    final localFile = File('$dirPath/$key.mp3');
    final bool hasOffline = localFile.existsSync() && localFile.lengthSync() > 8192;

    try {
      await NotificationService.playAudioTrack(
        id: 'quran_surah_$surahNumber',
        title: hasOffline
            ? 'سورة ${surah.name} • ${reciter.name} (بلا نت)'
            : 'سورة ${surah.name} • ${reciter.name}',
        url: hasOffline ? localFile.uri.toString() : reciter.surahUrl(surahNumber),
      );
      if (!mounted) return;
      _applyState(() {
        _playingSurahNumber = surahNumber;
        _isSurahLoading = false;
        _isSurahPlaying = true;
      });
      // أي سورة يتم الاستماع إليها تُحفظ رسمياً في خلفية التطبيق لتعمل بلا نت لاحقاً
      if (!hasOffline && !_surahDownloadingKeys.contains(key)) {
        unawaited(_downloadSurahForOffline(reciter, surahNumber, playAfter: false));
      }
    } catch (_) {
      final online = await _hasInternetConnection(timeoutMs: 1600);
      if (!mounted) return;
      _applyState(() {
        _playingSurahNumber = null;
        _isSurahLoading = false;
        _isSurahPlaying = false;
      });
      if (!online) {
        _showNoInternetAudioMessage();
      } else {
        _showNoInternetAudioMessage(
          'تعذر تشغيل سورة ${surah.name} الآن. تحقق من اتصال الإنترنت.',
        );
      }
    }
  }

  Future<void> _stopSurahPlayback() async {
    await NotificationService.stopAudioTrack();
    if (!mounted) return;
    _applyState(() {
      _playingSurahNumber = null;
      _isSurahLoading = false;
      _isSurahPlaying = false;
    });
  }

  void _openAudioReciterSheet(
    Color primary, {
    bool forReciteReply = false,
    VoidCallback? onReplyReciterChanged,
  }) {
    final currentAyahs = _pageMemoryCache[_currentPage];
    final pageSurahs = _surahsOnPage(_currentPage, currentAyahs);
    int selectedSurahNum = pageSurahs.first.number;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? const Color(0xFFE8EEF4) : const Color(0xFF222B27);
    final subColor = isDark ? const Color(0xFF91A0B2) : const Color(0xFF5F6E67);

    bool onlyAyahSupported = forReciteReply;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final activeRec = forReciteReply ? _resolveAyahReciter() : _currentReciter;
            final currentSurah = _surahByNumber(selectedSurahNum);
            final surfaceBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFFFFFFF);
            return Container(
              height: MediaQuery.of(sheetCtx).size.height * 0.78,
              decoration: BoxDecoration(
                color: surfaceBg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: subColor.withOpacity(0.32),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: (forReciteReply ? const Color(0xFF0F766E) : primary)
                              .withOpacity(0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          forReciteReply ? Icons.school_rounded : Icons.headphones_rounded,
                          color: forReciteReply ? const Color(0xFF0F766E) : primary,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              forReciteReply ? 'قارئ المعلّم والرد' : 'الاستماع والتلاوة',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontWeight: FontWeight.bold,
                                fontSize: 15.5,
                                color: textColor,
                              ),
                            ),
                            Text(
                              'سورة ${currentSurah.name} • ${activeRec.name}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 11.4,
                                color: subColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        icon: Icon(Icons.close_rounded, color: subColor),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  if (!forReciteReply) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (pageSurahs.length > 1) ...[
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      for (final s in pageSurahs)
                                        ChoiceChip(
                                          selected: selectedSurahNum == s.number,
                                          label: Text(
                                            'سورة ${s.name}',
                                            style: AppTheme.resolveFontStyle(
                                              widget.fontFamily,
                                              fontSize: 12,
                                              fontWeight: FontWeight.bold,
                                              color: selectedSurahNum == s.number
                                                  ? Colors.white
                                                  : textColor,
                                            ),
                                          ),
                                          selectedColor: primary,
                                          backgroundColor: primary.withOpacity(0.08),
                                          onSelected: (_) => setSheetState(() {
                                            selectedSurahNum = s.number;
                                          }),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                              Row(
                                children: [
                                  Expanded(
                                    child: ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: primary,
                                        foregroundColor: Colors.white,
                                        padding: const EdgeInsets.symmetric(vertical: 11),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(14),
                                        ),
                                      ),
                                      onPressed: () {
                                        Navigator.pop(ctx);
                                        unawaited(_playSurahInBackground(currentSurah.number));
                                      },
                                      icon: const Icon(Icons.play_circle_filled_rounded, size: 19),
                                      label: Text(
                                        'من بداية السورة',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12.2,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: primary,
                                        side: BorderSide(color: primary),
                                        padding: const EdgeInsets.symmetric(vertical: 11),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(14),
                                        ),
                                      ),
                                      onPressed: () async {
                                        Navigator.pop(ctx);
                                        if (!_pageMemoryCache.containsKey(_currentPage)) {
                                          await _ensurePageLoaded(_currentPage);
                                        }
                                        final pageAyahs = _pageMemoryCache[_currentPage];
                                        final targetAyah = _firstAyahOfSurahOnPage(
                                          pageAyahs,
                                          selectedSurahNum,
                                        );
                                        if (targetAyah != null) {
                                          await _playAyah(targetAyah);
                                        }
                                      },
                                      icon: const Icon(Icons.auto_stories_rounded, size: 18),
                                      label: Text(
                                        'من هذه الصفحة',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 12.2,
                                          color: primary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'التشغيل من الصفحة يحفظ الآيتين التاليتين مسبقاً لمنع التقطيع',
                                textAlign: TextAlign.center,
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 10.6,
                                  color: subColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          forReciteReply
                              ? 'اختر قارئ الرد (الحالي: ${activeRec.name}):'
                              : 'اختر القارئ (الحالي: ${activeRec.name}):',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5,
                            color: subColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        selected: !onlyAyahSupported,
                        label: Text(
                          'الكل (${_toArabicDigits(_reciters.length)})',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: !onlyAyahSupported ? Colors.white : textColor,
                          ),
                        ),
                        selectedColor: primary,
                        onSelected: (_) => setSheetState(() => onlyAyahSupported = false),
                      ),
                      ChoiceChip(
                        selected: onlyAyahSupported,
                        label: Text(
                          'يدعم آية بآية والتلقين (${_toArabicDigits(_reciters.where((r) => r.supportsAyah).length)})',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: onlyAyahSupported ? Colors.white : textColor,
                          ),
                        ),
                        selectedColor: const Color(0xFF0F766E),
                        onSelected: (_) => setSheetState(() => onlyAyahSupported = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Builder(
                      builder: (_) {
                        final visibleReciters = onlyAyahSupported
                            ? _reciters.where((r) => r.supportsAyah).toList()
                            : _reciters;
                        return ListView.separated(
                          itemCount: visibleReciters.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            color: primary.withOpacity(0.12),
                          ),
                          itemBuilder: (_, idx) {
                            final r = visibleReciters[idx];
                            final selected = forReciteReply
                                ? r.id == activeRec.id
                                : r.id == _selectedReciterId;
                            final hasCurrentSurah = forReciteReply
                                ? r.supportsAyah
                                : r.supportsSurah(currentSurah.number);
                            final String scopeLabel = r.isTeacher
                                ? 'معلم • تلقين وتلاوة'
                                : (r.supportsAyah
                                    ? 'آية بآية وسور كاملة'
                                    : 'سور كاملة (${_toArabicDigits(r.surahCount)})');
                            final String riwayahSuffix =
                                r.riwayahLabel != 'حفص عن عاصم'
                                    ? ' • ${r.riwayahLabel}'
                                    : '';
                            final String availabilitySuffix = forReciteReply
                                ? (r.supportsAyah ? '' : ' • غير متاح للرد')
                                : (hasCurrentSurah ? '' : ' • غير متاح للسورة');
                            return ListTile(
                              dense: true,
                              leading: CircleAvatar(
                                backgroundColor: (r.isTeacher
                                        ? const Color(0xFF0F766E)
                                        : primary)
                                    .withOpacity(selected ? 0.24 : 0.11),
                                child: Icon(
                                  r.isTeacher
                                      ? Icons.school_rounded
                                      : Icons.record_voice_over_rounded,
                                  color: hasCurrentSurah
                                      ? (r.isTeacher
                                          ? const Color(0xFF0F766E)
                                          : primary)
                                      : subColor,
                                  size: 19,
                                ),
                              ),
                              title: Text(
                                r.name,
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontWeight:
                                      selected ? FontWeight.bold : FontWeight.w600,
                                  fontSize: 13.8,
                                  color: selected
                                      ? (forReciteReply ? const Color(0xFF0F766E) : primary)
                                      : (hasCurrentSurah ? textColor : subColor),
                                ),
                              ),
                              subtitle: Text(
                                '$scopeLabel$riwayahSuffix$availabilitySuffix',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 11,
                                  color: !hasCurrentSurah
                                      ? Colors.orange.shade700
                                      : (r.supportsAyah
                                          ? const Color(0xFF0F766E)
                                          : subColor),
                                ),
                              ),
                              trailing: selected
                                  ? Icon(
                                      Icons.check_circle_rounded,
                                      color: forReciteReply
                                          ? const Color(0xFF0F766E)
                                          : primary,
                                    )
                                  : null,
                              onTap: () async {
                                if (forReciteReply) {
                                  if (!r.supportsAyah) {
                                    if (mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          behavior: SnackBarBehavior.floating,
                                          duration: const Duration(seconds: 2),
                                          content: Text(
                                            'هذا القارئ يدعم السور الكاملة فقط — اختر قارئاً يدعم آية بآية والتلقين',
                                            style: AppTheme.resolveFontStyle(
                                              widget.fontFamily,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                    return;
                                  }
                                  _applyState(() {
                                    _reciteReplyReciterId = r.id;
                                    _lastAyahReciterId = r.id;
                                  });
                                  await _prefs?.setString(_prefReciteReplyReciterId, r.id);
                                  await _prefs?.setString(_prefAyahFallbackReciterId, r.id);
                                  onReplyReciterChanged?.call();
                                  if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                                  return;
                                }
                                _applyState(() {
                                  _selectedReciterId = r.id;
                                  if (r.supportsAyah) {
                                    _lastAyahReciterId = r.id;
                                  }
                                });
                                await _prefs?.setString(_prefReciterId, r.id);
                                if (r.supportsAyah) {
                                  await _prefs?.setString(
                                    _prefAyahFallbackReciterId,
                                    r.id,
                                  );
                                }
                                final _QuranAyah? activeAyah = _playingAyah;
                                final int? activeSurah = _playingSurahNumber;
                                if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                                if (activeAyah != null) {
                                  unawaited(_playAyah(activeAyah));
                                } else if (activeSurah != null) {
                                  await _stopSurahPlayback();
                                  if (mounted) {
                                    _openSurahActionSheet(primary, activeSurah, reciter: r);
                                  }
                                } else if (mounted) {
                                  _openSurahActionSheet(primary, selectedSurahNum, reciter: r);
                                }
                              },
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _cacheAyahAudioUrl(
    String reciterId,
    String ayahKey,
    String url,
  ) async {
    final cacheKey = '${reciterId}_$ayahKey';
    if (_ayahAudioCachePaths.containsKey(cacheKey) ||
        _ayahAudioPrefetching.contains(cacheKey)) {
      return;
    }
    _ayahAudioPrefetching.add(cacheKey);
    try {
      final dir = Directory('${Directory.systemTemp.path}/azkari_ayah_cache');
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      final safeName = cacheKey.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      final file = File('${dir.path}/$safeName.mp3');
      if (file.existsSync() && file.lengthSync() > 1024) {
        _registerCachedAyahPath(cacheKey, file.path);
        return;
      }
      final resp = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 12));
      if (resp.statusCode == 200 && resp.bodyBytes.length > 1024) {
        await file.writeAsBytes(resp.bodyBytes, flush: false);
        _registerCachedAyahPath(cacheKey, file.path);
      }
    } catch (_) {
    } finally {
      _ayahAudioPrefetching.remove(cacheKey);
    }
  }

  void _registerCachedAyahPath(String cacheKey, String filePath) {
    _ayahAudioCachePaths[cacheKey] = filePath;
    _ayahAudioCacheOrder.remove(cacheKey);
    _ayahAudioCacheOrder.add(cacheKey);
    // حفظ آخر 16 آية فقط لتجنب استهلاك مساحة التخزين
    while (_ayahAudioCacheOrder.length > 16) {
      final oldKey = _ayahAudioCacheOrder.removeAt(0);
      final oldPath = _ayahAudioCachePaths.remove(oldKey);
      if (oldPath != null) {
        try {
          final f = File(oldPath);
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<void> _prefetchNextAyahsAudio(
    _QuranAyah current,
    _QuranReciter reciter,
  ) async {
    _QuranAyah? cursor = current;
    for (int step = 0; step < 2; step++) {
      if (cursor == null) break;
      final next = _findNextAyahInCache(cursor);
      if (next == null) {
        if (cursor.page + 1 <= _totalPages &&
            !_pageMemoryCache.containsKey(cursor.page + 1)) {
          await _ensurePageLoaded(cursor.page + 1);
          final nextPageList = _pageMemoryCache[cursor.page + 1];
          if (nextPageList != null && nextPageList.isNotEmpty) {
            final url = reciter.ayahUrl(
              nextPageList.first.surahNumber,
              nextPageList.first.numberInSurah,
            );
            if (url != null) {
              unawaited(_cacheAyahAudioUrl(reciter.id, nextPageList.first.key, url));
            }
            cursor = nextPageList.first;
            continue;
          }
        }
        break;
      }
      final url = reciter.ayahUrl(next.surahNumber, next.numberInSurah);
      if (url != null) {
        unawaited(_cacheAyahAudioUrl(reciter.id, next.key, url));
      }
      cursor = next;
    }
  }

  // ===== تحميل السور رسمياً للعمل بلا نت + نافذة الخيارين (استمع / تحميل واستماع) =====

  String _surahDownloadKey(String reciterId, int surahNumber) {
    final safeRec = reciterId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return '${safeRec}_$surahNumber';
  }

  Future<String> _ensureSurahDownloadsDir() async {
    if (_surahDownloadsDirPath != null) return _surahDownloadsDirPath!;
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/azkari_surah_downloads');
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    _surahDownloadsDirPath = dir.path;
    return dir.path;
  }

  Future<void> _ensureSurahDownloadsScanned() async {
    try {
      final path = await _ensureSurahDownloadsDir();
      final dir = Directory(path);
      final found = <String>{};
      for (final entity in dir.listSync()) {
        if (entity is File && entity.path.endsWith('.mp3')) {
          try {
            if (entity.lengthSync() > 8192) {
              final name = entity.uri.pathSegments.last;
              found.add(name.substring(0, name.length - 4));
            }
          } catch (_) {}
        }
      }
      _surahDownloadedKeys
        ..clear()
        ..addAll(found);
    } catch (_) {}
  }

  Future<bool> _downloadSurahForOffline(
    _QuranReciter reciter,
    int surahNumber, {
    bool playAfter = false,
    void Function(VoidCallback)? onSheetState,
  }) async {
    final key = _surahDownloadKey(reciter.id, surahNumber);
    if (_surahDownloadingKeys.contains(key)) return false;

    void notify(VoidCallback fn) {
      if (mounted) _applyState(fn);
      if (onSheetState != null) {
        try {
          onSheetState(() {});
        } catch (_) {}
      }
    }

    _surahDownloadCancelKeys.remove(key);
    notify(() {
      _surahDownloadingKeys.add(key);
      _surahDownloadProgress[key] = 0.0;
    });

    final client = http.Client();
    IOSink? sink;
    File? partFile;
    try {
      final dirPath = await _ensureSurahDownloadsDir();
      final finalFile = File('$dirPath/$key.mp3');
      if (finalFile.existsSync() && finalFile.lengthSync() > 8192) {
        notify(() {
          _surahDownloadedKeys.add(key);
          _surahDownloadingKeys.remove(key);
          _surahDownloadProgress[key] = 1.0;
        });
        if (playAfter && mounted) {
          await _playSurahInBackground(surahNumber);
        }
        return true;
      }

      partFile = File('$dirPath/$key.mp3.part');
      if (partFile.existsSync()) {
        try {
          partFile.deleteSync();
        } catch (_) {}
      }

      final request = http.Request('GET', Uri.parse(reciter.surahUrl(surahNumber)));
      final streamed = await client.send(request).timeout(const Duration(seconds: 30));
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        throw HttpException('HTTP ${streamed.statusCode}');
      }
      final int totalBytes = streamed.contentLength ?? 0;
      int received = 0;
      int lastPct = -1;
      final IOSink outSink = partFile.openWrite();
      sink = outSink;

      await for (final chunk in streamed.stream.timeout(const Duration(seconds: 25))) {
        if (_surahDownloadCancelKeys.contains(key)) {
          await outSink.close();
          sink = null;
          if (partFile.existsSync()) partFile.deleteSync();
          notify(() {
            _surahDownloadingKeys.remove(key);
            _surahDownloadProgress.remove(key);
            _surahDownloadCancelKeys.remove(key);
          });
          return false;
        }
        outSink.add(chunk);
        received += chunk.length;
        if (totalBytes > 0) {
          final pct = ((received * 100) / totalBytes).floor();
          if (pct != lastPct) {
            lastPct = pct;
            notify(() {
              _surahDownloadProgress[key] = (received / totalBytes).clamp(0.0, 0.99);
            });
          }
        }
      }
      await outSink.flush();
      await outSink.close();
      sink = null;

      if (partFile.existsSync() && partFile.lengthSync() > 8192) {
        await partFile.rename(finalFile.path);
        notify(() {
          _surahDownloadedKeys.add(key);
          _surahDownloadingKeys.remove(key);
          _surahDownloadProgress[key] = 1.0;
        });
        if (playAfter && mounted) {
          await _playSurahInBackground(surahNumber);
        }
        return true;
      }
      throw const FileSystemException('Empty audio file');
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      try {
        if (partFile != null && partFile.existsSync()) partFile.deleteSync();
      } catch (_) {}
      notify(() {
        _surahDownloadingKeys.remove(key);
        _surahDownloadProgress.remove(key);
      });
      return false;
    } finally {
      client.close();
    }
  }

  Future<void> _deleteOfflineSurah(String reciterId, int surahNumber) async {
    final key = _surahDownloadKey(reciterId, surahNumber);
    try {
      final dirPath = await _ensureSurahDownloadsDir();
      final f = File('$dirPath/$key.mp3');
      if (f.existsSync()) await f.delete();
    } catch (_) {}
    if (mounted) {
      _applyState(() {
        _surahDownloadedKeys.remove(key);
        _surahDownloadProgress.remove(key);
      });
    }
  }

  void _openSurahActionSheet(
    Color primary,
    int surahNumber, {
    _QuranReciter? reciter,
  }) {
    final activeReciter = reciter ?? _currentReciter;
    final surah = _surahByNumber(surahNumber);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF111827) : Colors.white;
    final ink = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final sub = isDark ? Colors.white60 : const Color(0xFF64748B);
    const teal = Color(0xFF0F766E);
    final key = _surahDownloadKey(activeReciter.id, surahNumber);

    unawaited(_ensureSurahDownloadsScanned());
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final isDownloaded = _surahDownloadedKeys.contains(key);
            final isDownloading = _surahDownloadingKeys.contains(key);
            final progress = _surahDownloadProgress[key] ?? 0.0;
            return Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: sub.withOpacity(0.3),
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
                          color: (isDownloaded ? teal : primary).withOpacity(0.12),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          isDownloaded
                              ? Icons.offline_pin_rounded
                              : Icons.headphones_rounded,
                          color: isDownloaded ? teal : primary,
                          size: 24,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'سورة ${surah.name}',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 16.5,
                                fontWeight: FontWeight.bold,
                                color: ink,
                              ),
                            ),
                            Text(
                              isDownloaded
                                  ? '${activeReciter.name} • محمّلة بلا نت ✓'
                                  : activeReciter.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 12.2,
                                color: isDownloaded ? teal : sub,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isDownloaded && !isDownloading)
                        IconButton(
                          tooltip: 'حذف النسخة المحفوظة',
                          icon: Icon(Icons.delete_outline_rounded, color: sub),
                          onPressed: () async {
                            await _deleteOfflineSurah(activeReciter.id, surahNumber);
                            if (sheetCtx.mounted) setSheetState(() {});
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (isDownloading) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: progress > 0 ? progress : null,
                        minHeight: 8,
                        backgroundColor: teal.withOpacity(0.16),
                        valueColor: const AlwaysStoppedAnimation<Color>(teal),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            progress > 0
                                ? 'جاري التحميل الرسمي بلا نت... ${_toArabicDigits((progress * 100).round())}%'
                                : 'جاري الاتصال وبدء التحميل...',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 12.2,
                              color: sub,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => _surahDownloadCancelKeys.add(key),
                          child: const Text(
                            'إلغاء',
                            style: TextStyle(color: Colors.redAccent),
                          ),
                        ),
                      ],
                    ),
                  ] else if (isDownloaded) ...[
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: teal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 22),
                      label: Text(
                        'استمع الآن (بلا نت ✓)',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        unawaited(_playSurahInBackground(surahNumber));
                      },
                    ),
                  ] else ...[
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.play_arrow_rounded, size: 22),
                      label: Text(
                        'استمع الآن (تُحفظ تلقائياً بلا نت)',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 13.8,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        unawaited(_playSurahInBackground(surahNumber));
                      },
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: teal,
                        side: const BorderSide(color: teal, width: 1.3),
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.download_for_offline_rounded, size: 21),
                      label: Text(
                        'تحميل واستماع (حفظ رسمي بلا نت)',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 13.8,
                          fontWeight: FontWeight.bold,
                          color: teal,
                        ),
                      ),
                      onPressed: () {
                        unawaited(
                          _downloadSurahForOffline(
                            activeReciter,
                            surahNumber,
                            playAfter: true,
                            onSheetState: setSheetState,
                          ).then((ok) {
                            if (ok && ctx.mounted) Navigator.pop(ctx);
                          }),
                        );
                      },
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
