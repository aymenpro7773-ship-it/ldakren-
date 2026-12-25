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
      for (final candidateUrl in <String?>[primaryUrl, mirrorUrl]) {
        if (candidateUrl == null || candidateUrl.isEmpty) continue;
        try {
          await _ayahPlayer
              .play(UrlSource(candidateUrl))
              .timeout(const Duration(seconds: 10));
          started = true;
          break;
        } catch (_) {
          if (!mounted || token != _ayahPlayToken) return;
        }
      }
      if (!started) {
        throw Exception('تعذر تحميل ملف الصوت من الخادمين');
      }
      if (!mounted || token != _ayahPlayToken) return;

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
        if (!online) {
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
          _talqeenPauseTimer = Timer(const Duration(milliseconds: 550), () {
            if (!mounted ||
                mySession != _reciteSessionId ||
                !_isReciteMode ||
                _reciteUserPaused ||
                _reciteAyah == null) {
              return;
            }
            unawaited(_playAyah(_reciteAyah!, keepReciteMode: true));
          });
          return;
        }

        // انتهت تكرارات الشيخ لهذه الآية
        if (_reciteTalqeenListenOnly) {
          final int mySession = _reciteSessionId;
          _applyState(() {
            _reciteCorrectionPlaying = false;
            _reciteStatusMsg = 'ردّد الآية الآن... (انتقال تلقائي)';
          });
          _talqeenPauseTimer?.cancel();
          _talqeenPauseTimer = Timer(const Duration(milliseconds: 1800), () {
            if (!mounted ||
                mySession != _reciteSessionId ||
                !_isReciteMode ||
                _reciteUserPaused) {
              return;
            }
            unawaited(_advanceAfterTalqeenAyah(current));
          });
          return;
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

    try {
      await NotificationService.playAudioTrack(
        id: 'quran_surah_$surahNumber',
        title: 'سورة ${surah.name} • ${reciter.name}',
        url: reciter.surahUrl(surahNumber),
      );
      if (!mounted) return;
      _applyState(() {
        _playingSurahNumber = surahNumber;
        _isSurahLoading = false;
        _isSurahPlaying = true;
      });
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
    final sheetBg = isDark ? const Color(0xFF141D2B) : const Color(0xFFFAF7F1);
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
            return Container(
              height: MediaQuery.of(sheetCtx).size.height * 0.74,
              decoration: BoxDecoration(
                color: sheetBg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(
                  top: BorderSide(color: primary.withOpacity(0.55), width: 2.0),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: primary.withOpacity(0.35),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Icon(
                        forReciteReply ? Icons.school_rounded : Icons.headphones_rounded,
                        color: forReciteReply ? const Color(0xFF0F766E) : primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          forReciteReply
                              ? 'قارئ الرد والمعلّم (للتصحيح والتلقين)'
                              : 'القراء والاستماع • سورة ${currentSurah.name}',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: textColor,
                          ),
                        ),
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
                            const SizedBox(height: 6),
                            Text(
                              '«من بداية السورة» بث متواصل بلا تقطيع ويعمل في الخلفية • اضغط على أي قارئ للتشغيل فوراً',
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
                                ? 'معلم • سور وآية بآية وتلقين'
                                : (r.isComplete
                                    ? (r.supportsAyah
                                        ? 'مصحف كامل (١١٤) • سور وآية بآية'
                                        : 'مصحف كامل (١١٤) • سور كاملة فقط')
                                    : '${_toArabicDigits(r.surahCount)} سورة متوفرة • سور فقط');
                            final String riwayahSuffix =
                                r.riwayahLabel != 'حفص عن عاصم'
                                    ? ' • ${r.riwayahLabel}'
                                    : '';
                            final String availabilitySuffix = forReciteReply
                                ? (r.supportsAyah
                                    ? ''
                                    : ' • غير متاح للرد والتصحيح')
                                : (hasCurrentSurah ? '' : ' • غير متاح لهذه السورة');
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
                                  unawaited(_playSurahInBackground(activeSurah));
                                } else if (r.supportsAyah) {
                                  if (!_pageMemoryCache.containsKey(_currentPage)) {
                                    await _ensurePageLoaded(_currentPage);
                                  }
                                  final targetAyah = _firstAyahOfSurahOnPage(
                                    _pageMemoryCache[_currentPage],
                                    selectedSurahNum,
                                  );
                                  if (targetAyah != null) {
                                    unawaited(_playAyah(targetAyah));
                                  } else {
                                    unawaited(_playSurahInBackground(selectedSurahNum));
                                  }
                                } else {
                                  unawaited(_playSurahInBackground(selectedSurahNum));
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

}
