part of '../quran_tab.dart';

// تشغيل الآيات والسور، الاتصال بالإنترنت، التلقين الصوتي، واختيار القارئ

const String _prefOfflineTtsFallbackLocal = 'quran_recite_offline_tts_fallback_v1';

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
    unawaited(_stopOfflineTts());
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
      // 1) الأولوية القصوى: حزمة الآيات المحمّلة دائماً بلا إنترنت للتصحيح والتلقين
      try {
        final permanentPath = await _offlineAyahFilePath(
          ayahReciter.id,
          ayah.surahNumber,
          ayah.numberInSurah,
        );
        final permanentFile = File(permanentPath);
        if (permanentFile.existsSync() && permanentFile.lengthSync() > 1024) {
          await _ayahPlayer
              .play(DeviceFileSource(permanentPath))
              .timeout(const Duration(seconds: 8));
          started = true;
        }
      } catch (_) {}
      // 2) الكاش المؤقت للجلسات السابقة
      if (!started) {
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

      // تصحيح موضعي للكلمة المخطوء فيها فقط (حتى في الآيات القصيرة ≥ 3 كلمات!) بدل إعادة الآية كاملة
      if (keepReciteMode &&
          snippetStartWordIdx != null &&
          snippetTotalWords != null &&
          snippetTotalWords >= 3) {
        try {
          Duration? totalDur = await _ayahPlayer.getDuration();
          for (int retry = 0;
              retry < 4 && (totalDur == null || totalDur.inMilliseconds < 1200);
              retry++) {
            await Future<void>.delayed(const Duration(milliseconds: 250));
            if (!mounted || token != _ayahPlayToken) return;
            totalDur = await _ayahPlayer.getDuration();
          }
          if (totalDur != null && totalDur.inMilliseconds > 1500) {
            final double startFrac =
                ((snippetStartWordIdx - 0.12).clamp(0.0, snippetTotalWords - 1.0)) /
                    snippetTotalWords;
            final int seekMs = (totalDur.inMilliseconds * startFrac)
                .round()
                .clamp(0, math.max(0, totalDur.inMilliseconds - 900));
            if (seekMs > 250) {
              await _ayahPlayer.seek(Duration(milliseconds: seekMs));
            }
            // مقطع مركّز على الكلمة المخطوء فيها فقط (~1.4 إلى 2.6 ثانية)
            final double perWordMs = totalDur.inMilliseconds / snippetTotalWords;
            final int rawClipMs = (perWordMs * 1.45 / _reciteAudioRate).round();
            final int clipMs = rawClipMs.clamp(1350, 2650);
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
          _reciteMistakeFreezeUntil = DateTime.now().add(const Duration(milliseconds: 300));
          _speechConsumedTokenCount = 0;
          _localSkipTokensForSeq = 0;
          _speechAyahBaseMatched = safeIdx;
          _utteranceAnchorAyahKey = _reciteAyah?.key;
          _utteranceAnchorWordIdx = safeIdx;
          _transitionReciteState(
            _ReciteEngineState.listening,
            statusMsg: wordLabel.isNotEmpty
                ? 'أخطأت في «$wordLabel» — أعدها الآن والميكروفون يسمعك'
                : 'تابع القراءة بهدوء — المحرك المحلي يستمع',
            keepMistakeStop: false,
          );
        } else if (!online && !isTalqeen && _reciteOfflineTtsFallback && wordLabel.isNotEmpty) {
          final String ttsText = (_reciteFullAyahOnMistake && _reciteAyah != null)
              ? _cleanAyahText(_reciteAyah!)
              : wordLabel;
          _transitionReciteState(
            _ReciteEngineState.correctingMistake,
            statusMsg: 'تصحيح بالناطق الصوتي أوفلاين: «$wordLabel»',
          );
          final bool spoken = await _speakOfflineTts(
            ttsText,
            rate: (_reciteAudioRate * 0.92).clamp(0.65, 1.3),
          );
          if (!mounted || token != _ayahPlayToken) return;
          _transitionReciteState(
            _ReciteEngineState.listening,
            statusMsg: spoken
                ? 'أعد «$wordLabel» الآن (تم التصحيح أوفلاين ✓)'
                : 'أخطأت عند «$wordLabel» — لا يوجد اتصال لصوت القارئ',
            keepMistakeStop: false,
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
        await Future<void>.delayed(const Duration(milliseconds: 280));
        if (!mounted || !_isReciteMode || _reciteUserPaused) return;
        await _beginSpeechListen(isRestart: true);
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


  Future<void> _playSurahInBackground(
    int surahNumber, {
    _QuranReciter? reciterOverride,
  }) async {
    await _stopReciting();
    await _stopAyahPlayback();
    final reciter = reciterOverride ?? _currentReciter;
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
    if (_isReciteListening || OfflineQuranAsrService.instance.isStreamAlive) {
      _pauseRecitingOnLeave(updateUi: true);
    }
    final currentAyahs = _pageMemoryCache[_currentPage];
    final pageSurahs = _surahsOnPage(_currentPage, currentAyahs);
    int selectedSurahNum = pageSurahs.first.number;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? const Color(0xFFE8EEF4) : const Color(0xFF222B27);
    final subColor = isDark ? const Color(0xFF91A0B2) : const Color(0xFF5F6E67);
    final surfaceBg = isDark ? const Color(0xFF0F172A) : Colors.white;
    const teal = Color(0xFF0F766E);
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
            final accent = forReciteReply ? teal : primary;
            final visibleReciters = onlyAyahSupported
                ? _reciters.where((r) => r.supportsAyah).toList()
                : _reciters;

            Widget filterPill(String label, bool active, VoidCallback onTap) {
              return InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: onTap,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: active ? (onlyAyahSupported ? teal : primary) : accent.withOpacity(0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    label,
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 11.2,
                      fontWeight: FontWeight.bold,
                      color: active ? Colors.white : textColor,
                    ),
                  ),
                ),
              );
            }

            return Container(
              height: MediaQuery.of(sheetCtx).size.height * 0.78,
              decoration: BoxDecoration(
                color: surfaceBg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
              ),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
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
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: accent.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          forReciteReply ? Icons.school_rounded : Icons.headphones_rounded,
                          color: accent,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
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
                    if (pageSurahs.length > 1) ...[
                      Wrap(
                        spacing: 7,
                        children: [
                          for (final s in pageSurahs)
                            ChoiceChip(
                              selected: selectedSurahNum == s.number,
                              label: Text('سورة ${s.name}'),
                              selectedColor: primary,
                              labelStyle: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 11.6,
                                fontWeight: FontWeight.bold,
                                color: selectedSurahNum == s.number ? Colors.white : textColor,
                              ),
                              onSelected: (_) => setSheetState(() => selectedSurahNum = s.number),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                    ],
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                            ),
                            onPressed: () {
                              Navigator.pop(ctx);
                              unawaited(_playSurahInBackground(currentSurah.number));
                            },
                            icon: const Icon(Icons.play_circle_filled_rounded, size: 18),
                            label: Text(
                              'من بداية السورة',
                              style: AppTheme.resolveFontStyle(widget.fontFamily, fontWeight: FontWeight.bold, fontSize: 12.2, color: Colors.white),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              foregroundColor: primary,
                              side: BorderSide(color: primary),
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                            ),
                            onPressed: () async {
                              Navigator.pop(ctx);
                              if (!_pageMemoryCache.containsKey(_currentPage)) {
                                await _ensurePageLoaded(_currentPage);
                              }
                              final targetAyah = _firstAyahOfSurahOnPage(
                                _pageMemoryCache[_currentPage],
                                selectedSurahNum,
                              );
                              if (targetAyah != null) await _playAyah(targetAyah);
                            },
                            icon: const Icon(Icons.auto_stories_rounded, size: 17),
                            label: Text(
                              'من هذه الصفحة',
                              style: AppTheme.resolveFontStyle(widget.fontFamily, fontWeight: FontWeight.bold, fontSize: 12.2, color: primary),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  // عنوان + فلاتر في صف واحد لتوفير المساحة
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          forReciteReply ? 'قارئ الرد:' : 'القرّاء:',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: textColor,
                          ),
                        ),
                      ),
                      filterPill(
                        'الكل (${_toArabicDigits(_reciters.length)})',
                        !onlyAyahSupported,
                        () => setSheetState(() => onlyAyahSupported = false),
                      ),
                      const SizedBox(width: 6),
                      filterPill(
                        'آية بآية',
                        onlyAyahSupported,
                        () => setSheetState(() => onlyAyahSupported = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Divider(height: 1, color: accent.withOpacity(0.14)),
                  Expanded(
                    child: ListView.separated(
                      itemCount: visibleReciters.length,
                      separatorBuilder: (_, __) => Divider(height: 1, color: primary.withOpacity(0.10)),
                      itemBuilder: (_, idx) {
                        final r = visibleReciters[idx];
                        final selected = forReciteReply
                            ? r.id == activeRec.id
                            : r.id == _selectedReciterId;
                        final hasCurrentSurah = forReciteReply
                            ? r.supportsAyah
                            : r.supportsSurah(currentSurah.number);
                        final scopeLabel = r.isTeacher
                            ? 'معلم • تلقين وتلاوة'
                            : (r.supportsAyah
                                ? 'آية بآية وسور كاملة'
                                : 'سور كاملة (${_toArabicDigits(r.surahCount)})');
                        final riwayahSuffix =
                            r.riwayahLabel != 'حفص عن عاصم' ? ' • ${r.riwayahLabel}' : '';
                        final availSuffix = forReciteReply
                            ? (r.supportsAyah ? '' : ' • غير متاح للرد')
                            : (hasCurrentSurah ? '' : ' • غير متاح للسورة');

                        return ListTile(
                          dense: true,
                          leading: CircleAvatar(
                            backgroundColor: (r.isTeacher ? teal : primary).withOpacity(selected ? 0.24 : 0.11),
                            child: Icon(
                              r.isTeacher ? Icons.school_rounded : Icons.record_voice_over_rounded,
                              color: hasCurrentSurah ? (r.isTeacher ? teal : primary) : subColor,
                              size: 19,
                            ),
                          ),
                          title: Text(
                            r.name,
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontWeight: selected ? FontWeight.bold : FontWeight.w600,
                              fontSize: 13.6,
                              color: selected ? accent : (hasCurrentSurah ? textColor : subColor),
                            ),
                          ),
                          subtitle: Text(
                            '$scopeLabel$riwayahSuffix$availSuffix',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 11,
                              color: !hasCurrentSurah
                                  ? Colors.orange.shade700
                                  : (r.supportsAyah ? teal : subColor),
                            ),
                          ),
                          trailing: selected ? Icon(Icons.check_circle_rounded, color: accent) : null,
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
                                        style: AppTheme.resolveFontStyle(widget.fontFamily, color: Colors.white),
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
                              if (r.supportsAyah) _lastAyahReciterId = r.id;
                            });
                            await _prefs?.setString(_prefReciterId, r.id);
                            if (r.supportsAyah) {
                              await _prefs?.setString(_prefAyahFallbackReciterId, r.id);
                            }
                            final activeAyah = _playingAyah;
                            final activeSurah = _playingSurahNumber;
                            if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                            if (activeAyah != null) {
                              unawaited(_playAyah(activeAyah));
                            } else if (activeSurah != null) {
                              await _stopSurahPlayback();
                              if (mounted) _openSurahActionSheet(primary, activeSurah, reciter: r);
                            } else if (mounted) {
                              _openSurahActionSheet(primary, selectedSurahNum, reciter: r);
                            }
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

  void _notifyDownloadManagerListeners() {
    for (final cb in _downloadManagerListeners.toList(growable: false)) {
      try {
        cb();
      } catch (_) {}
    }
  }

  void _enqueueSurahDownloads(List<({String reciterId, int surahNumber})> items) {
    bool addedAny = false;
    for (final item in items) {
      final key = _surahDownloadKey(item.reciterId, item.surahNumber);
      if (_surahDownloadedKeys.contains(key)) continue;
      if (_surahDownloadingKeys.contains(key)) continue;
      final existsInQueue = _surahDownloadQueue.any(
        (q) => q.reciterId == item.reciterId && q.surahNumber == item.surahNumber,
      );
      if (!existsInQueue) {
        _surahDownloadQueue.add(item);
        addedAny = true;
      }
    }
    if (addedAny) {
      if (mounted) _applyState(() {});
      _notifyDownloadManagerListeners();
    }
    if (!_surahDownloadWorkerRunning && _surahDownloadQueue.isNotEmpty) {
      unawaited(_runSurahDownloadWorker());
    }
  }

  Future<void> _runSurahDownloadWorker() async {
    if (_surahDownloadWorkerRunning) return;
    _surahDownloadWorkerRunning = true;
    try {
      while (_surahDownloadQueue.isNotEmpty) {
        final batch = <({String reciterId, int surahNumber})>[];
        while (batch.length < 2 && _surahDownloadQueue.isNotEmpty) {
          batch.add(_surahDownloadQueue.removeAt(0));
        }
        _notifyDownloadManagerListeners();
        await Future.wait(
          batch.map((item) {
            final rec = _reciters.firstWhere(
              (r) => r.id == item.reciterId,
              orElse: () => _currentReciter,
            );
            return _downloadSurahForOffline(rec, item.surahNumber, playAfter: false);
          }),
        );
        if (mounted) _applyState(() {});
        _notifyDownloadManagerListeners();
      }
    } finally {
      _surahDownloadWorkerRunning = false;
      if (mounted) _applyState(() {});
      _notifyDownloadManagerListeners();
    }
  }

  void _cancelAllQueuedSurahDownloads() {
    _surahDownloadQueue.clear();
    _surahDownloadCancelKeys.addAll(_surahDownloadingKeys);
    if (mounted) _applyState(() {});
    _notifyDownloadManagerListeners();
  }

  Future<int> _calculateOfflineSurahBytes() async {
    try {
      final path = await _ensureSurahDownloadsDir();
      final dir = Directory(path);
      int total = 0;
      for (final entity in dir.listSync()) {
        if (entity is File && entity.path.endsWith('.mp3')) {
          try {
            total += entity.lengthSync();
          } catch (_) {}
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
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
      _notifyDownloadManagerListeners();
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
      final IOSink sinkStream = partFile.openWrite();
      sink = sinkStream;

      await for (final chunk in streamed.stream.timeout(const Duration(seconds: 25))) {
        if (_surahDownloadCancelKeys.contains(key)) {
          await sinkStream.close();
          sink = null;
          if (partFile.existsSync()) partFile.deleteSync();
          notify(() {
            _surahDownloadingKeys.remove(key);
            _surahDownloadProgress.remove(key);
            _surahDownloadCancelKeys.remove(key);
          });
          return false;
        }
        sinkStream.add(chunk);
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
      await sinkStream.flush();
      await sinkStream.close();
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

  // ===== مركز تحميل القرّاء والسور بلا نت (متعدد القرّاء + متعدد السور + تقدم حي) =====

  void _openOfflineDownloadsSheet(Color primary) {
    if (_isReciteListening || OfflineQuranAsrService.instance.isStreamAlive) {
      _pauseRecitingOnLeave(updateUi: true);
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final ink = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final sub = isDark ? Colors.white60 : const Color(0xFF64748B);
    const teal = Color(0xFF0F766E);

    int activeTab = 0; // 0: اختيار وتحميل | 1: جاري التحميل | 2: المحمّل بلا نت
    final Set<String> selectedReciterIds = <String>{_currentReciter.id};
    final Set<int> selectedSurahNums = <int>{};
    String surahQuery = '';
    int totalSavedBytes = 0;
    bool loadedScan = false;
    final sheetListeners = <VoidCallback>[];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
              if (!loadedScan) {
                loadedScan = true;
                void onDownloadTick() {
                  if (sheetCtx.mounted) {
                    setSheetState(() {});
                  }
                }
                sheetListeners.add(onDownloadTick);
                _downloadManagerListeners.add(onDownloadTick);
                unawaited(
                  _ensureSurahDownloadsScanned().then((_) async {
                    final bytes = await _calculateOfflineSurahBytes();
                    if (sheetCtx.mounted) {
                      setSheetState(() => totalSavedBytes = bytes);
                    }
                  }),
                );
              }

              final filteredSurahs = surahQuery.trim().isEmpty
                  ? _surahs
                  : _surahs.where((s) {
                      final q = _normalizeSearchText(surahQuery);
                      return _normalizeSearchText(s.name).contains(q) ||
                          s.number.toString() == q;
                    }).toList();

              final activeKeys = _surahDownloadingKeys.toList(growable: false);
              final totalQueued = activeKeys.length + _surahDownloadQueue.length;
              final totalDownloaded = _surahDownloadedKeys.length;
              final int plannedCount = selectedReciterIds.length * selectedSurahNums.length;

              final Map<String, List<int>> downloadedByReciter = <String, List<int>>{};
              for (final k in _surahDownloadedKeys) {
                final sep = k.lastIndexOf('_');
                if (sep <= 0) continue;
                final rId = k.substring(0, sep);
                final sNum = int.tryParse(k.substring(sep + 1));
                if (sNum == null || sNum < 1 || sNum > 114) continue;
                downloadedByReciter.putIfAbsent(rId, () => <int>[]).add(sNum);
              }
              for (final list in downloadedByReciter.values) {
                list.sort();
              }

              return SizedBox(
                height: MediaQuery.of(sheetCtx).size.height * 0.88,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: teal.withOpacity(0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.download_for_offline_rounded,
                              color: teal,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'القرّاء والسور بلا إنترنت',
                                  style: AppTheme.resolveFontStyle(
                                    widget.fontFamily,
                                    fontSize: 16,
                                    fontWeight: FontWeight.bold,
                                    color: ink,
                                  ),
                                ),
                                Text(
                                  'المحمّل: ${_toArabicDigits(totalDownloaded)} سورة • ${(totalSavedBytes / (1024 * 1024)).toStringAsFixed(1)} ميجا',
                                  style: AppTheme.resolveFontStyle(
                                    widget.fontFamily,
                                    fontSize: 11.2,
                                    color: sub,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: Icon(Icons.close_rounded, color: sub),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          _sheetTabBtn(
                            label: 'تحميل جديد',
                            icon: Icons.add_circle_outline_rounded,
                            active: activeTab == 0,
                            primary: teal,
                            onTap: () => setSheetState(() => activeTab = 0),
                          ),
                          const SizedBox(width: 8),
                          _sheetTabBtn(
                            label: totalQueued > 0
                                ? 'التقدم (${_toArabicDigits(totalQueued)})'
                                : 'التقدم',
                            icon: Icons.downloading_rounded,
                            active: activeTab == 1,
                            primary: primary,
                            onTap: () => setSheetState(() => activeTab = 1),
                          ),
                          const SizedBox(width: 8),
                          _sheetTabBtn(
                            label: 'المحمّل (${_toArabicDigits(totalDownloaded)})',
                            icon: Icons.offline_pin_rounded,
                            active: activeTab == 2,
                            primary: teal,
                            onTap: () async {
                              final bytes = await _calculateOfflineSurahBytes();
                              if (sheetCtx.mounted) {
                                setSheetState(() {
                                  totalSavedBytes = bytes;
                                  activeTab = 2;
                                });
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Material(
                        color: isDark ? const Color(0xFF102A27) : const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () {
                            Navigator.pop(ctx);
                            _openOfflineCorrectionAudioSheet(primary);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: teal.withOpacity(0.30)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.record_voice_over_rounded, color: teal, size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'تحميل صوت التصحيح والتلقين (جزء أو سورة) + الناطق أوفلاين (TTS)',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 11.6,
                                      fontWeight: FontWeight.bold,
                                      color: isDark ? Colors.white : const Color(0xFF064E3B),
                                    ),
                                  ),
                                ),
                                const Icon(Icons.chevron_left_rounded, color: teal, size: 19),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: activeTab == 0
                          ? Column(
                              children: [
                                // اختيار قارئ واحد أو أكثر
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                                  child: Row(
                                    children: [
                                      Text(
                                        '١. اختر قارئاً أو أكثر (${_toArabicDigits(selectedReciterIds.length)}):',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 12.2,
                                          fontWeight: FontWeight.bold,
                                          color: ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                SizedBox(
                                  height: 44,
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    padding: const EdgeInsets.symmetric(horizontal: 14),
                                    itemCount: _reciters.length,
                                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                                    itemBuilder: (_, idx) {
                                      final r = _reciters[idx];
                                      final chosen = selectedReciterIds.contains(r.id);
                                      return FilterChip(
                                        selected: chosen,
                                        label: Text(
                                          r.name,
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 11.4,
                                            fontWeight: FontWeight.bold,
                                            color: chosen ? Colors.white : ink,
                                          ),
                                        ),
                                        selectedColor: teal,
                                        checkmarkColor: Colors.white,
                                        backgroundColor: cardBg,
                                        onSelected: (v) {
                                          setSheetState(() {
                                            if (v) {
                                              selectedReciterIds.add(r.id);
                                            } else if (selectedReciterIds.length > 1) {
                                              selectedReciterIds.remove(r.id);
                                            }
                                          });
                                        },
                                      );
                                    },
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          onChanged: (v) =>
                                              setSheetState(() => surahQuery = v),
                                          decoration: InputDecoration(
                                            hintText: 'ابحث باسم السورة أو رقمها...',
                                            prefixIcon: const Icon(Icons.search_rounded, size: 19),
                                            filled: true,
                                            fillColor: cardBg,
                                            isDense: true,
                                            border: OutlineInputBorder(
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 6),
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  child: Row(
                                    children: [
                                      ActionChip(
                                        label: const Text('جزء عمّ (٧٨-١١٤)'),
                                        onPressed: () => setSheetState(() {
                                          for (int i = 78; i <= 114; i++) {
                                            selectedSurahNums.add(i);
                                          }
                                        }),
                                      ),
                                      const SizedBox(width: 6),
                                      ActionChip(
                                        label: const Text('السور الشائعة'),
                                        onPressed: () => setSheetState(() {
                                          selectedSurahNums.addAll(
                                            const <int>[1, 18, 36, 55, 56, 67, 112, 113, 114],
                                          );
                                        }),
                                      ),
                                      const SizedBox(width: 6),
                                      ActionChip(
                                        label: const Text('تحديد الكل'),
                                        onPressed: () => setSheetState(() {
                                          for (final s in _surahs) {
                                            selectedSurahNums.add(s.number);
                                          }
                                        }),
                                      ),
                                      const SizedBox(width: 6),
                                      if (selectedSurahNums.isNotEmpty)
                                        ActionChip(
                                          label: const Text('مسح التحديد'),
                                          onPressed: () => setSheetState(
                                            () => selectedSurahNums.clear(),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Expanded(
                                  child: ListView.separated(
                                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
                                    itemCount: filteredSurahs.length,
                                    separatorBuilder: (_, __) => Divider(
                                      height: 1,
                                      color: sub.withOpacity(0.14),
                                    ),
                                    itemBuilder: (_, idx) {
                                      final s = filteredSurahs[idx];
                                      final checked = selectedSurahNums.contains(s.number);
                                      final int dlCountForChosen = selectedReciterIds
                                          .where(
                                            (rid) => _surahDownloadedKeys.contains(
                                              _surahDownloadKey(rid, s.number),
                                            ),
                                          )
                                          .length;
                                      final bool allChosenHaveIt =
                                          selectedReciterIds.isNotEmpty &&
                                              dlCountForChosen == selectedReciterIds.length;
                                      return CheckboxListTile(
                                        dense: true,
                                        value: checked,
                                        activeColor: teal,
                                        controlAffinity: ListTileControlAffinity.leading,
                                        title: Text(
                                          '${_toArabicDigits(s.number)}. سورة ${s.name}',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 13.4,
                                            fontWeight: FontWeight.w600,
                                            color: ink,
                                          ),
                                        ),
                                        subtitle: Text(
                                          allChosenHaveIt
                                              ? 'محمّلة مسبقاً لكل القرّاء المحددين ✓'
                                              : '${_toArabicDigits(s.ayahsCount)} آية • ${s.type == 'M' ? 'مكية' : 'مدنية'}',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 11,
                                            color: allChosenHaveIt ? teal : sub,
                                          ),
                                        ),
                                        secondary: allChosenHaveIt
                                            ? const Icon(
                                                Icons.offline_pin_rounded,
                                                color: teal,
                                                size: 20,
                                              )
                                            : null,
                                        onChanged: (v) {
                                          setSheetState(() {
                                            if (v == true) {
                                              selectedSurahNums.add(s.number);
                                            } else {
                                              selectedSurahNums.remove(s.number);
                                            }
                                          });
                                        },
                                      );
                                    },
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    border: Border(
                                      top: BorderSide(color: sub.withOpacity(0.18)),
                                    ),
                                  ),
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: teal,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size.fromHeight(48),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    icon: const Icon(Icons.download_rounded, size: 22),
                                    label: Text(
                                      plannedCount > 0
                                          ? 'تحميل المحدد (${_toArabicDigits(selectedSurahNums.length)} سورة × ${_toArabicDigits(selectedReciterIds.length)} قارئ)'
                                          : 'اختر سورة أو أكثر للتحميل بلا نت',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                    onPressed: plannedCount == 0
                                        ? null
                                        : () {
                                            final batch = <({String reciterId, int surahNumber})>[];
                                            for (final rid in selectedReciterIds) {
                                              final rec = _reciters.firstWhere(
                                                (r) => r.id == rid,
                                                orElse: () => _currentReciter,
                                              );
                                              for (final sNum in selectedSurahNums) {
                                                if (rec.supportsSurah(sNum)) {
                                                  batch.add((reciterId: rid, surahNumber: sNum));
                                                }
                                              }
                                            }
                                            _enqueueSurahDownloads(batch);
                                            setSheetState(() {
                                              selectedSurahNums.clear();
                                              activeTab = 1;
                                            });
                                          },
                                  ),
                                ),
                              ],
                            )
                          : (activeTab == 1
                              ? (totalQueued == 0
                                  ? Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(24),
                                        child: Text(
                                          'لا توجد تحميلات جارية حالياً.\nيمكنك اختيار عدة سور وعدة قرّاء من تبويب «تحميل جديد».',
                                          textAlign: TextAlign.center,
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 13.5,
                                            color: sub,
                                          ),
                                        ),
                                      ),
                                    )
                                  : Column(
                                      children: [
                                        Padding(
                                          padding: const EdgeInsets.fromLTRB(14, 6, 14, 4),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  'جاري التحميل: ${_toArabicDigits(activeKeys.length)} • في الانتظار: ${_toArabicDigits(_surahDownloadQueue.length)}',
                                                  style: AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 12.2,
                                                    fontWeight: FontWeight.bold,
                                                    color: ink,
                                                  ),
                                                ),
                                              ),
                                              TextButton(
                                                onPressed: _cancelAllQueuedSurahDownloads,
                                                child: const Text(
                                                  'إلغاء الكل',
                                                  style: TextStyle(color: Colors.redAccent),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Expanded(
                                          child: ListView(
                                            padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                                            children: [
                                              for (final key in activeKeys) ...[
                                                Builder(builder: (_) {
                                                  final sep = key.lastIndexOf('_');
                                                  final rId = sep > 0 ? key.substring(0, sep) : '';
                                                  final sNum = sep > 0
                                                      ? (int.tryParse(key.substring(sep + 1)) ?? 1)
                                                      : 1;
                                                  final rec = _reciters.firstWhere(
                                                    (r) => r.id == rId,
                                                    orElse: () => _currentReciter,
                                                  );
                                                  final s = _surahByNumber(sNum);
                                                  final pct = _surahDownloadProgress[key] ?? 0.0;
                                                  return Container(
                                                    margin: const EdgeInsets.only(bottom: 10),
                                                    padding: const EdgeInsets.all(12),
                                                    decoration: BoxDecoration(
                                                      color: cardBg,
                                                      borderRadius: BorderRadius.circular(14),
                                                      border: Border.all(
                                                        color: teal.withOpacity(0.28),
                                                      ),
                                                    ),
                                                    child: Column(
                                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                                      children: [
                                                        Row(
                                                          children: [
                                                            Expanded(
                                                              child: Text(
                                                                'سورة ${s.name} • ${rec.name}',
                                                                maxLines: 1,
                                                                overflow: TextOverflow.ellipsis,
                                                                style: AppTheme.resolveFontStyle(
                                                                  widget.fontFamily,
                                                                  fontSize: 13,
                                                                  fontWeight: FontWeight.bold,
                                                                  color: ink,
                                                                ),
                                                              ),
                                                            ),
                                                            Text(
                                                              '${_toArabicDigits((pct * 100).round())}%',
                                                              style: const TextStyle(
                                                                fontSize: 12,
                                                                fontWeight: FontWeight.bold,
                                                                color: teal,
                                                              ),
                                                            ),
                                                            IconButton(
                                                              visualDensity: VisualDensity.compact,
                                                              icon: const Icon(
                                                                Icons.close_rounded,
                                                                color: Colors.redAccent,
                                                                size: 19,
                                                              ),
                                                              onPressed: () {
                                                                _surahDownloadCancelKeys.add(key);
                                                                setSheetState(() {});
                                                              },
                                                            ),
                                                          ],
                                                        ),
                                                        const SizedBox(height: 6),
                                                        ClipRRect(
                                                          borderRadius: BorderRadius.circular(8),
                                                          child: LinearProgressIndicator(
                                                            value: pct > 0 ? pct : null,
                                                            minHeight: 7,
                                                            backgroundColor: teal.withOpacity(0.15),
                                                            valueColor:
                                                                const AlwaysStoppedAnimation<Color>(teal),
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  );
                                                }),
                                              ],
                                              for (final q in _surahDownloadQueue) ...[
                                                Builder(builder: (_) {
                                                  final rec = _reciters.firstWhere(
                                                    (r) => r.id == q.reciterId,
                                                    orElse: () => _currentReciter,
                                                  );
                                                  final s = _surahByNumber(q.surahNumber);
                                                  return Container(
                                                    margin: const EdgeInsets.only(bottom: 8),
                                                    padding: const EdgeInsets.symmetric(
                                                      horizontal: 12,
                                                      vertical: 10,
                                                    ),
                                                    decoration: BoxDecoration(
                                                      color: cardBg.withOpacity(0.75),
                                                      borderRadius: BorderRadius.circular(12),
                                                      border: Border.all(
                                                        color: sub.withOpacity(0.18),
                                                      ),
                                                    ),
                                                    child: Row(
                                                      children: [
                                                        Icon(Icons.schedule_rounded,
                                                            size: 18, color: sub),
                                                        const SizedBox(width: 8),
                                                        Expanded(
                                                          child: Text(
                                                            'في الانتظار: سورة ${s.name} • ${rec.name}',
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: AppTheme.resolveFontStyle(
                                                              widget.fontFamily,
                                                              fontSize: 12.2,
                                                              color: sub,
                                                            ),
                                                          ),
                                                        ),
                                                        IconButton(
                                                          visualDensity: VisualDensity.compact,
                                                          icon: Icon(Icons.remove_circle_outline_rounded,
                                                              size: 18, color: sub),
                                                          onPressed: () {
                                                            setSheetState(() {
                                                              _surahDownloadQueue.remove(q);
                                                            });
                                                          },
                                                        ),
                                                      ],
                                                    ),
                                                  );
                                                }),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ],
                                    ))
                              : (downloadedByReciter.isEmpty
                                  ? Center(
                                      child: Padding(
                                        padding: const EdgeInsets.all(24),
                                        child: Text(
                                          'لم يتم تحميل سور بلا نت بعد.\nابدأ بتحميل سورك المفضلة من تبويب «تحميل جديد» أو استمع لها مباشرة لتُحفظ تلقائياً.',
                                          textAlign: TextAlign.center,
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 13.5,
                                            color: sub,
                                          ),
                                        ),
                                      ),
                                    )
                                  : ListView(
                                      padding: const EdgeInsets.fromLTRB(14, 6, 14, 16),
                                      children: [
                                        for (final entry in downloadedByReciter.entries) ...[
                                          Builder(builder: (_) {
                                            final rec = _reciters.firstWhere(
                                              (r) => r.id == entry.key,
                                              orElse: () => _currentReciter,
                                            );
                                            final sNums = entry.value;
                                            return Container(
                                              margin: const EdgeInsets.only(bottom: 12),
                                              decoration: BoxDecoration(
                                                color: cardBg,
                                                borderRadius: BorderRadius.circular(16),
                                                border: Border.all(
                                                  color: teal.withOpacity(0.26),
                                                ),
                                              ),
                                              child: ExpansionTile(
                                                initiallyExpanded: true,
                                                title: Text(
                                                  rec.name,
                                                  style: AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 13.8,
                                                    fontWeight: FontWeight.bold,
                                                    color: ink,
                                                  ),
                                                ),
                                                subtitle: Text(
                                                  '${_toArabicDigits(sNums.length)} سورة محمّلة بلا نت ✓',
                                                  style: AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 11.2,
                                                    color: teal,
                                                  ),
                                                ),
                                                trailing: IconButton(
                                                  tooltip: 'حذف كل سور هذا القارئ',
                                                  icon: Icon(Icons.delete_sweep_rounded, color: sub),
                                                  onPressed: () async {
                                                    for (final n in sNums) {
                                                      await _deleteOfflineSurah(rec.id, n);
                                                    }
                                                    final bytes = await _calculateOfflineSurahBytes();
                                                    if (sheetCtx.mounted) {
                                                      setSheetState(() => totalSavedBytes = bytes);
                                                    }
                                                  },
                                                ),
                                                children: [
                                                  for (final sNum in sNums)
                                                    ListTile(
                                                      dense: true,
                                                      leading: const Icon(
                                                        Icons.offline_pin_rounded,
                                                        color: teal,
                                                        size: 20,
                                                      ),
                                                      title: Text(
                                                        'سورة ${_surahByNumber(sNum).name}',
                                                        style: AppTheme.resolveFontStyle(
                                                          widget.fontFamily,
                                                          fontSize: 13.2,
                                                          fontWeight: FontWeight.w600,
                                                          color: ink,
                                                        ),
                                                      ),
                                                      trailing: Row(
                                                        mainAxisSize: MainAxisSize.min,
                                                        children: [
                                                          IconButton(
                                                            tooltip: 'تشغيل بلا نت',
                                                            icon: const Icon(
                                                              Icons.play_circle_fill_rounded,
                                                              color: teal,
                                                              size: 24,
                                                            ),
                                                            onPressed: () {
                                                              Navigator.pop(ctx);
                                                              unawaited(
                                                                _playSurahInBackground(
                                                                  sNum,
                                                                  reciterOverride: rec,
                                                                ),
                                                              );
                                                            },
                                                          ),
                                                          IconButton(
                                                            tooltip: 'حذف',
                                                            icon: Icon(
                                                              Icons.delete_outline_rounded,
                                                              color: sub,
                                                              size: 19,
                                                            ),
                                                            onPressed: () async {
                                                              await _deleteOfflineSurah(rec.id, sNum);
                                                              final bytes =
                                                                  await _calculateOfflineSurahBytes();
                                                              if (sheetCtx.mounted) {
                                                                setSheetState(
                                                                  () => totalSavedBytes = bytes,
                                                                );
                                                              }
                                                            },
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                ],
                                              ),
                                            );
                                          }),
                                        ],
                                      ],
                                    ))),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    ).whenComplete(() {
      for (final cb in sheetListeners) {
        _downloadManagerListeners.remove(cb);
      }
    });
  }

  // ===== تحميل صوت المصحّح والتلقين آية بآية (جزء 1-30 أو سورة 1-114) + الناطق أوفلاين (TTS) =====

  Future<String> _ensureAyahOfflineDir() async {
    if (_ayahOfflineDirPath != null && _ayahOfflineDirPath!.isNotEmpty) {
      final cached = Directory(_ayahOfflineDirPath!);
      if (cached.existsSync()) return _ayahOfflineDirPath!;
    }
    final supportDir = await getApplicationSupportDirectory();
    final dir = Directory('${supportDir.path}/azkari_ayah_offline');
    if (!dir.existsSync()) {
      await dir.create(recursive: true);
    }
    _ayahOfflineDirPath = dir.path;
    return dir.path;
  }

  Future<String> _offlineAyahFilePath(
    String reciterId,
    int surahNumber,
    int ayahNumber,
  ) async {
    final base = await _ensureAyahOfflineDir();
    final recDir = Directory('$base/$reciterId');
    if (!recDir.existsSync()) {
      await recDir.create(recursive: true);
    }
    return '${recDir.path}/${surahNumber}_$ayahNumber.mp3';
  }

  Future<bool> _hasOfflineAyahFile(
    String reciterId,
    int surahNumber,
    int ayahNumber,
  ) async {
    try {
      final base = await _ensureAyahOfflineDir();
      final f = File('$base/$reciterId/${surahNumber}_$ayahNumber.mp3');
      return f.existsSync() && f.lengthSync() > 1024;
    } catch (_) {
      return false;
    }
  }

  Future<Map<String, int>> _scanOfflineAyahReciters() async {
    final map = <String, int>{};
    try {
      final base = await _ensureAyahOfflineDir();
      final root = Directory(base);
      if (!root.existsSync()) return map;
      for (final entity in root.listSync()) {
        if (entity is! Directory) continue;
        final recId = entity.uri.pathSegments
            .where((s) => s.isNotEmpty)
            .lastOrNull ??
            entity.path.split(Platform.pathSeparator).last;
        int count = 0;
        for (final f in entity.listSync()) {
          if (f is File && f.path.endsWith('.mp3') && f.lengthSync() > 1024) {
            count++;
          }
        }
        if (count > 0) map[recId] = count;
      }
    } catch (_) {}
    _ayahOfflineReciterCounts = map;
    return map;
  }

  Future<void> _deleteOfflineAyahPack(String reciterId) async {
    try {
      final base = await _ensureAyahOfflineDir();
      final recDir = Directory('$base/$reciterId');
      if (recDir.existsSync()) {
        await recDir.delete(recursive: true);
      }
      _ayahOfflineReciterCounts.remove(reciterId);
    } catch (_) {}
  }

  Future<bool> _isOfflineTtsAvailable({bool force = false}) async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _QuranScreenState._screenWakeChannel
          .invokeMethod<bool>('isOfflineTtsAvailable', <String, dynamic>{
        'force': force,
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _openOfflineTtsSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _QuranScreenState._screenWakeChannel
          .invokeMethod<bool>('openOfflineTtsSettings');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _installOfflineTtsVoice() async {
    if (!Platform.isAndroid) return false;
    try {
      final res = await _QuranScreenState._screenWakeChannel
          .invokeMethod<bool>('installOfflineTtsVoice');
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _speakOfflineTts(String text, {double rate = 0.92}) async {
    if (!Platform.isAndroid || text.trim().isEmpty) return false;
    try {
      final res = await _QuranScreenState._screenWakeChannel
          .invokeMethod<bool>('speakOfflineTts', <String, dynamic>{
        'text': text.trim(),
        'rate': rate.clamp(0.6, 1.35),
      });
      return res == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _stopOfflineTts() async {
    if (!Platform.isAndroid) return;
    try {
      await _QuranScreenState._screenWakeChannel.invokeMethod<void>('stopOfflineTts');
    } catch (_) {}
  }

  Future<List<({int surah, int ayah, int globalNumber})>> _collectAyahsForJuzOrSurah({
    required bool isJuz,
    required int targetNumber,
  }) async {
    final result = <({int surah, int ayah, int globalNumber})>[];
    if (!isJuz) {
      final sNum = targetNumber.clamp(1, 114);
      final info = _surahByNumber(sNum);
      final offline = _offlineAllAyahs;
      if (offline != null && offline.isNotEmpty) {
        for (final a in offline) {
          if (a.surahNumber == sNum) {
            result.add((surah: a.surahNumber, ayah: a.numberInSurah, globalNumber: a.globalNumber));
          }
        }
        if (result.isNotEmpty) return result;
      }
      for (int a = 1; a <= info.ayahsCount; a++) {
        result.add((surah: sNum, ayah: a, globalNumber: 0));
      }
      return result;
    }

    final juzNum = targetNumber.clamp(1, 30);
    final offline = _offlineAllAyahs;
    if (offline != null && offline.isNotEmpty) {
      for (final a in offline) {
        if (a.juz == juzNum) {
          result.add((surah: a.surahNumber, ayah: a.numberInSurah, globalNumber: a.globalNumber));
        }
      }
      if (result.isNotEmpty) return result;
    }

    final startPage = _juzStartPages[juzNum - 1];
    final endPage = juzNum < 30 ? _juzStartPages[juzNum] - 1 : _totalPages;
    final seen = <String>{};
    for (int p = startPage; p <= endPage; p++) {
      await _ensurePageLoaded(p);
      final pageAyahs = _pageMemoryCache[p] ?? const <_QuranAyah>[];
      for (final a in pageAyahs) {
        if (a.juz == juzNum && seen.add(a.key)) {
          result.add((surah: a.surahNumber, ayah: a.numberInSurah, globalNumber: a.globalNumber));
        }
      }
    }
    return result;
  }

  Future<void> _downloadAyahPackForOffline({
    required _QuranReciter reciter,
    required bool isJuz,
    required int targetNumber,
    void Function(VoidCallback)? onSheetState,
  }) async {
    if (_ayahOfflineDownloading || !reciter.supportsAyah) return;
    _ayahOfflineCancel = false;
    _applyState(() {
      _ayahOfflineDownloading = true;
      _ayahOfflineProgress = 0.0;
      _ayahOfflineDoneCount = 0;
      _ayahOfflineTotalCount = 0;
      _ayahOfflineStatusMsg = 'جاري تجهيز قائمة الآيات...';
    });
    onSheetState?.call(() {});

    final label = isJuz
        ? 'الجزء ${_toArabicDigits(targetNumber)}'
        : 'سورة ${_surahByNumber(targetNumber).name}';
    try {
      final ayahs = await _collectAyahsForJuzOrSurah(
        isJuz: isJuz,
        targetNumber: targetNumber,
      );
      if (ayahs.isEmpty) {
        _applyState(() {
          _ayahOfflineDownloading = false;
          _ayahOfflineStatusMsg = 'تعذر تجهيز آيات $label — تحقق من الاتصال أو المصحف المحلي';
        });
        onSheetState?.call(() {});
        return;
      }

      _applyState(() {
        _ayahOfflineTotalCount = ayahs.length;
        _ayahOfflineStatusMsg = 'جاري تحميل $label بصوت ${reciter.name}...';
      });
      onSheetState?.call(() {});

      final baseDir = await _ensureAyahOfflineDir();
      final recDir = Directory('$baseDir/${reciter.id}');
      if (!recDir.existsSync()) {
        await recDir.create(recursive: true);
      }

      int done = 0;
      int failed = 0;
      int nextIdx = 0;
      final client = http.Client();
      try {
        Future<void> worker() async {
          while (true) {
            if (_ayahOfflineCancel || !mounted) break;
            final int i = nextIdx++;
            if (i >= ayahs.length) break;
            final item = ayahs[i];
            final outPath = '${recDir.path}/${item.surah}_${item.ayah}.mp3';
            final outFile = File(outPath);
            if (outFile.existsSync() && outFile.lengthSync() > 1024) {
              done++;
              _ayahOfflineDoneCount = done;
              _ayahOfflineProgress = done / ayahs.length;
              if (done % 3 == 0 || done == ayahs.length) {
                if (mounted) _applyState(() {});
                onSheetState?.call(() {});
              }
              continue;
            }

            final candidates = <String?>[
              reciter.ayahUrl(item.surah, item.ayah),
              reciter.fallbackAyahUrl(item.globalNumber),
            ];
            bool ok = false;
            for (final url in candidates) {
              if (url == null || url.isEmpty || _ayahOfflineCancel) continue;
              try {
                final resp = await client
                    .get(Uri.parse(url))
                    .timeout(const Duration(seconds: 15));
                if (resp.statusCode == 200 && resp.bodyBytes.length > 1024) {
                  final tmp = File('$outPath.part');
                  await tmp.writeAsBytes(resp.bodyBytes, flush: true);
                  if (outFile.existsSync()) await outFile.delete();
                  await tmp.rename(outPath);
                  ok = true;
                  break;
                }
              } catch (_) {}
            }
            if (ok) {
              done++;
            } else {
              failed++;
            }
            _ayahOfflineDoneCount = done;
            _ayahOfflineProgress = ((done + failed) / ayahs.length).clamp(0.0, 1.0);
            if ((done + failed) % 2 == 0 || (done + failed) == ayahs.length) {
              if (mounted) _applyState(() {});
              onSheetState?.call(() {});
            }
          }
        }

        await Future.wait<void>(<Future<void>>[
          worker(),
          worker(),
          worker(),
        ]);
      } finally {
        client.close();
      }

      await _scanOfflineAyahReciters();
      final msg = _ayahOfflineCancel
          ? 'تم إيقاف التحميل (حُفظت ${_toArabicDigits(done)} آية للاستكمال لاحقاً)'
          : failed == 0
              ? 'اكتمل تحميل $label (${_toArabicDigits(done)} آية) ✓ يعمل التصحيح والتلقين الآن بدون نت'
              : 'حُفظت ${_toArabicDigits(done)} آية وتعذر ${_toArabicDigits(failed)} — اضغط تحميل مجدداً لإكمال الباقي';
      _applyState(() {
        _ayahOfflineDownloading = false;
        _ayahOfflineStatusMsg = msg;
      });
      onSheetState?.call(() {});
    } catch (_) {
      _applyState(() {
        _ayahOfflineDownloading = false;
        _ayahOfflineStatusMsg = 'حدث خطأ أثناء تحميل $label — تحقق من الإنترنت وحاول مجدداً';
      });
      onSheetState?.call(() {});
    }
  }

  void _openOfflineCorrectionAudioSheet(Color primary) {
    if (_isReciteListening || OfflineQuranAsrService.instance.isStreamAlive) {
      _pauseRecitingOnLeave(updateUi: true);
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF0F172A) : const Color(0xFFF8FAFC);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final ink = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final sub = isDark ? Colors.white60 : const Color(0xFF64748B);
    const teal = Color(0xFF0F766E);

    final ayahReciters = _reciters.where((r) => r.supportsAyah).toList(growable: false);
    String selectedReciterId = ayahReciters.any((r) => r.id == _reciteReplyReciterId)
        ? _reciteReplyReciterId
        : (ayahReciters.any((r) => r.id == 'ghamdi') ? 'ghamdi' : ayahReciters.first.id);
    bool isJuzMode = true;
    int selectedJuz = _juzForPage(_currentPage);
    int selectedSurah = _surahForPage(_currentPage, _pageMemoryCache[_currentPage]).number;
    bool? ttsAvailable;
    bool ttsChecking = false;
    bool ttsTesting = false;
    _TtsSheetResumeObserver? ttsResumeObserver;
    bool initialized = false;

    String bitrateBadge(_QuranReciter r) {
      final f = r.everyAyahFolder ?? '';
      if (f.contains('40kbps')) return 'خفيف جداً 40kbps';
      if (f.contains('64kbps')) return 'خفيف 64kbps';
      if (f.contains('192kbps')) return '192kbps';
      if (r.isTeacher) return 'معلّم 128kbps';
      return '128kbps';
    }

    int estimatedMb(_QuranReciter r, bool isJuz, int num) {
      final f = r.everyAyahFolder ?? '';
      final double kbPerAyah = f.contains('40kbps')
          ? 28
          : (f.contains('64kbps') ? 45 : 90);
      final int approxAyahs = isJuz ? (num == 30 ? 564 : 200) : _surahByNumber(num).ayahsCount;
      return math.max(1, ((approxAyahs * kbPerAyah) / 1024).round());
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (sheetCtx, setSheetState) {
              if (!initialized) {
                initialized = true;
                unawaited(_scanOfflineAyahReciters().then((_) {
                  if (sheetCtx.mounted) setSheetState(() {});
                }));
                void refreshTtsStatus({bool force = true}) {
                  if (ttsChecking) return;
                  ttsChecking = true;
                  unawaited(_isOfflineTtsAvailable(force: force).then((ok) {
                    ttsChecking = false;
                    if (sheetCtx.mounted) setSheetState(() => ttsAvailable = ok);
                  }));
                }
                ttsResumeObserver = _TtsSheetResumeObserver(() {
                  if (sheetCtx.mounted) refreshTtsStatus(force: true);
                });
                WidgetsBinding.instance.addObserver(ttsResumeObserver!);
                refreshTtsStatus(force: true);
              }

              final chosenReciter = ayahReciters.firstWhere(
                (r) => r.id == selectedReciterId,
                orElse: () => ayahReciters.first,
              );
              final estMb = estimatedMb(
                chosenReciter,
                isJuzMode,
                isJuzMode ? selectedJuz : selectedSurah,
              );

              return SafeArea(
                child: SizedBox(
                  height: MediaQuery.of(sheetCtx).size.height * 0.86,
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: teal.withOpacity(0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.record_voice_over_rounded,
                                color: teal,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'صوت التصحيح والتلقين أوفلاين',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 15.8,
                                      fontWeight: FontWeight.bold,
                                      color: ink,
                                    ),
                                  ),
                                  Text(
                                    'اختر الشيخ + جزء أو سورة، أو فعّل الناطق الصوتي كبديل بلا نت',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 11.0,
                                      color: sub,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.close_rounded, color: sub),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              // ١) الناطق الصوتي أوفلاين (TTS) كمفتاح مستقل
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: _reciteOfflineTtsFallback
                                        ? teal.withOpacity(0.45)
                                        : sub.withOpacity(0.20),
                                  ),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      activeColor: teal,
                                      secondary: Icon(
                                        Icons.volume_up_rounded,
                                        color: _reciteOfflineTtsFallback ? teal : sub,
                                      ),
                                      title: Text(
                                        'الناطق الصوتي أوفلاين (بديل بدون نت)',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 13.0,
                                          fontWeight: FontWeight.bold,
                                          color: ink,
                                        ),
                                      ),
                                      subtitle: Text(
                                        ttsAvailable == false
                                            ? 'لم يُعثر على صوت عربي في محركات TTS بهاتفك — اضغط «تفعيل الصوت العربي» بالأسفل أو حمّل صوت الشيخ'
                                            : (ttsAvailable == true
                                                ? 'الصوت العربي جاهز ✓ ينطق الكلمة أو الآية عند الخطأ بدون نت'
                                                : 'جاري فحص الصوت العربي في هاتفك...'),
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 11.0,
                                          color: ttsAvailable == false
                                              ? const Color(0xFFD97706)
                                              : (ttsAvailable == true ? teal : sub),
                                        ),
                                      ),
                                      value: _reciteOfflineTtsFallback,
                                      onChanged: (v) {
                                        _applyState(() => _reciteOfflineTtsFallback = v);
                                        setSheetState(() {});
                                        unawaited(() async {
                                          final p = _prefs ?? await SharedPreferences.getInstance();
                                          _prefs = p;
                                          await p.setBool(_prefOfflineTtsFallbackLocal, v);
                                        }());
                                        if (v && ttsAvailable == false) {
                                          unawaited(_openOfflineTtsSettings());
                                        }
                                      },
                                    ),
                                    if (ttsAvailable == false) ...[
                                      const SizedBox(height: 6),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: OutlinedButton.icon(
                                              style: OutlinedButton.styleFrom(
                                                foregroundColor: const Color(0xFFD97706),
                                                side: const BorderSide(color: Color(0xFFD97706)),
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 8,
                                                ),
                                                shape: RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.circular(12),
                                                ),
                                              ),
                                              onPressed: () async {
                                                await _openOfflineTtsSettings();
                                              },
                                              icon: const Icon(Icons.settings_rounded, size: 16),
                                              label: Text(
                                                'تفعيل الصوت العربي',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontSize: 11.5,
                                                  fontWeight: FontWeight.bold,
                                                  color: const Color(0xFFD97706),
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          OutlinedButton.icon(
                                            style: OutlinedButton.styleFrom(
                                              foregroundColor: teal,
                                              side: BorderSide(color: teal.withOpacity(0.5)),
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 8,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(12),
                                              ),
                                            ),
                                            onPressed: () async {
                                              setSheetState(() => ttsAvailable = null);
                                              final ok = await _isOfflineTtsAvailable(force: true);
                                              if (sheetCtx.mounted) {
                                                setSheetState(() => ttsAvailable = ok);
                                              }
                                            },
                                            icon: const Icon(Icons.refresh_rounded, size: 16),
                                            label: Text(
                                              'تحقق',
                                              style: AppTheme.resolveFontStyle(
                                                widget.fontFamily,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.bold,
                                                color: teal,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Align(
                                        alignment: AlignmentDirectional.centerStart,
                                        child: TextButton.icon(
                                          style: TextButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          onPressed: () async {
                                            await _installOfflineTtsVoice();
                                          },
                                          icon: Icon(Icons.download_rounded, size: 15, color: sub),
                                          label: Text(
                                            'تنزيل بيانات صوت Google العربية مباشرة',
                                            style: AppTheme.resolveFontStyle(
                                              widget.fontFamily,
                                              fontSize: 10.8,
                                              color: sub,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ] else if (ttsAvailable == true) ...[
                                      Align(
                                        alignment: AlignmentDirectional.centerStart,
                                        child: TextButton.icon(
                                          style: TextButton.styleFrom(
                                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                            minimumSize: Size.zero,
                                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                          ),
                                          onPressed: ttsTesting
                                              ? null
                                              : () async {
                                                  setSheetState(() => ttsTesting = true);
                                                  await _speakOfflineTts(
                                                    'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
                                                  );
                                                  if (sheetCtx.mounted) {
                                                    setSheetState(() => ttsTesting = false);
                                                  }
                                                },
                                          icon: Icon(
                                            ttsTesting ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded,
                                            size: 16,
                                            color: teal,
                                          ),
                                          label: Text(
                                            ttsTesting ? 'جاري التجربة...' : 'تجربة نطق الصوت العربي الآن',
                                            style: AppTheme.resolveFontStyle(
                                              widget.fontFamily,
                                              fontSize: 11.2,
                                              fontWeight: FontWeight.bold,
                                              color: teal,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              // ٢) اختيار الشيخ (مع تمييز الجودات الخفيفة 40-64kbps)
                              Text(
                                '١. اختر الشيخ للتصحيح والتلقين:',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.bold,
                                  color: ink,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: sub.withOpacity(0.22)),
                                ),
                                child: DropdownButtonHideUnderline(
                                  child: DropdownButton<String>(
                                    isExpanded: true,
                                    value: selectedReciterId,
                                    dropdownColor: cardBg,
                                    items: ayahReciters.map((r) {
                                      return DropdownMenuItem<String>(
                                        value: r.id,
                                        child: Text(
                                          '${r.name} — ${bitrateBadge(r)}',
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 12.5,
                                            color: ink,
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                    onChanged: _ayahOfflineDownloading
                                        ? null
                                        : (val) {
                                            if (val == null) return;
                                            setSheetState(() => selectedReciterId = val);
                                            _applyState(() => _reciteReplyReciterId = val);
                                            unawaited(_persistRecitePrefs());
                                          },
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              // ٣) التبديل بين جزء (١-٣٠) أو سورة (١-١١٤)
                              Text(
                                '٢. اختر نطاق التحميل:',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 12.8,
                                  fontWeight: FontWeight.bold,
                                  color: ink,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Expanded(
                                    child: ChoiceChip(
                                      selected: isJuzMode,
                                      label: const Center(child: Text('جزء (١–٣٠)')),
                                      selectedColor: teal,
                                      labelStyle: TextStyle(
                                        color: isJuzMode ? Colors.white : ink,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      onSelected: _ayahOfflineDownloading
                                          ? null
                                          : (_) => setSheetState(() => isJuzMode = true),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ChoiceChip(
                                      selected: !isJuzMode,
                                      label: const Center(child: Text('سورة (١–١١٤)')),
                                      selectedColor: primary,
                                      labelStyle: TextStyle(
                                        color: !isJuzMode ? Colors.white : ink,
                                        fontWeight: FontWeight.bold,
                                      ),
                                      onSelected: _ayahOfflineDownloading
                                          ? null
                                          : (_) => setSheetState(() => isJuzMode = false),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: sub.withOpacity(0.22)),
                                ),
                                child: DropdownButtonHideUnderline(
                                  child: isJuzMode
                                      ? DropdownButton<int>(
                                          isExpanded: true,
                                          value: selectedJuz,
                                          dropdownColor: cardBg,
                                          items: List<DropdownMenuItem<int>>.generate(
                                            30,
                                            (idx) {
                                              final j = idx + 1;
                                              return DropdownMenuItem<int>(
                                                value: j,
                                                child: Text(
                                                  'الجزء ${_toArabicDigits(j)} (يبدأ من صفحة ${_toArabicDigits(_juzStartPages[idx])})',
                                                  style: AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 12.8,
                                                    color: ink,
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                          onChanged: _ayahOfflineDownloading
                                              ? null
                                              : (val) {
                                                  if (val != null) {
                                                    setSheetState(() => selectedJuz = val);
                                                  }
                                                },
                                        )
                                      : DropdownButton<int>(
                                          isExpanded: true,
                                          value: selectedSurah,
                                          dropdownColor: cardBg,
                                          items: _surahs.map((s) {
                                            return DropdownMenuItem<int>(
                                              value: s.number,
                                              child: Text(
                                                '${_toArabicDigits(s.number)}. سورة ${s.name} (${_toArabicDigits(s.ayahsCount)} آية)',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontSize: 12.8,
                                                  color: ink,
                                                ),
                                              ),
                                            );
                                          }).toList(),
                                          onChanged: _ayahOfflineDownloading
                                              ? null
                                              : (val) {
                                                  if (val != null) {
                                                    setSheetState(() => selectedSurah = val);
                                                  }
                                                },
                                        ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                'الحجم التقريبي: ~$estMb ميجا (الآيات المحمّلة مسبقاً تُتخطى تلقائياً)',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 11.2,
                                  color: sub,
                                ),
                              ),
                              const SizedBox(height: 12),
                              // شريط التقدم المباشر + زر بدء/إلغاء التحميل
                              if (_ayahOfflineDownloading || _ayahOfflineStatusMsg.isNotEmpty) ...[
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: teal.withOpacity(0.32)),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Text(
                                        _ayahOfflineStatusMsg,
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 12.2,
                                          fontWeight: FontWeight.w600,
                                          color: ink,
                                        ),
                                      ),
                                      if (_ayahOfflineDownloading) ...[
                                        const SizedBox(height: 8),
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(8),
                                          child: LinearProgressIndicator(
                                            value: _ayahOfflineTotalCount > 0
                                                ? _ayahOfflineProgress
                                                : null,
                                            minHeight: 8,
                                            backgroundColor: teal.withOpacity(0.15),
                                            valueColor:
                                                const AlwaysStoppedAnimation<Color>(teal),
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          '${_toArabicDigits(_ayahOfflineDoneCount)} / ${_toArabicDigits(_ayahOfflineTotalCount)} آية (${_toArabicDigits((_ayahOfflineProgress * 100).round())}%)',
                                          textAlign: TextAlign.center,
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 11.6,
                                            fontWeight: FontWeight.bold,
                                            color: teal,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),
                              ],
                              if (_ayahOfflineDownloading)
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.redAccent,
                                    side: const BorderSide(color: Colors.redAccent),
                                    minimumSize: const Size.fromHeight(46),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: const Icon(Icons.stop_circle_outlined),
                                  label: const Text('إيقاف التحميل'),
                                  onPressed: () {
                                    _ayahOfflineCancel = true;
                                    setSheetState(() {});
                                  },
                                )
                              else
                                ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: teal,
                                    foregroundColor: Colors.white,
                                    minimumSize: const Size.fromHeight(48),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  icon: const Icon(Icons.download_rounded),
                                  label: Text(
                                    isJuzMode
                                        ? 'تحميل الجزء ${_toArabicDigits(selectedJuz)} بصوت ${chosenReciter.name}'
                                        : 'تحميل سورة ${_surahByNumber(selectedSurah).name} بصوت ${chosenReciter.name}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 13.0,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                  onPressed: () {
                                    unawaited(
                                      _downloadAyahPackForOffline(
                                        reciter: chosenReciter,
                                        isJuz: isJuzMode,
                                        targetNumber: isJuzMode ? selectedJuz : selectedSurah,
                                        onSheetState: (fn) {
                                          if (sheetCtx.mounted) setSheetState(fn);
                                        },
                                      ),
                                    );
                                  },
                                ),
                              if (_ayahOfflineReciterCounts.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                Text(
                                  'الحزم المحمّلة للآيات (إدارة وحذف):',
                                  style: AppTheme.resolveFontStyle(
                                    widget.fontFamily,
                                    fontSize: 12.6,
                                    fontWeight: FontWeight.bold,
                                    color: ink,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                for (final e in _ayahOfflineReciterCounts.entries)
                                  Builder(builder: (_) {
                                    final rec = _reciters.firstWhere(
                                      (r) => r.id == e.key,
                                      orElse: () => _currentReciter,
                                    );
                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 8),
                                      decoration: BoxDecoration(
                                        color: cardBg,
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(color: teal.withOpacity(0.24)),
                                      ),
                                      child: ListTile(
                                        dense: true,
                                        leading: const Icon(
                                          Icons.offline_pin_rounded,
                                          color: teal,
                                        ),
                                        title: Text(
                                          rec.name,
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 12.8,
                                            fontWeight: FontWeight.bold,
                                            color: ink,
                                          ),
                                        ),
                                        subtitle: Text(
                                          '${_toArabicDigits(e.value)} آية محمّلة بلا نت ✓',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 11.2,
                                            color: teal,
                                          ),
                                        ),
                                        trailing: IconButton(
                                          tooltip: 'حذف آيات هذا الشيخ',
                                          icon: const Icon(
                                            Icons.delete_outline_rounded,
                                            color: Colors.redAccent,
                                          ),
                                          onPressed: _ayahOfflineDownloading
                                              ? null
                                              : () async {
                                                  await _deleteOfflineAyahPack(e.key);
                                                  if (sheetCtx.mounted) setSheetState(() {});
                                                },
                                        ),
                                      ),
                                    );
                                  }),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    ).whenComplete(() {
      final obs = ttsResumeObserver;
      if (obs != null) {
        WidgetsBinding.instance.removeObserver(obs);
        ttsResumeObserver = null;
      }
      unawaited(_stopOfflineTts());
    });
  }

}

class _TtsSheetResumeObserver with WidgetsBindingObserver {
  _TtsSheetResumeObserver(this.onResumed);
  final VoidCallback onResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      onResumed();
    }
  }
}
