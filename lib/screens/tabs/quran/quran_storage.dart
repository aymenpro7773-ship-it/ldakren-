part of '../quran_tab.dart';

// تحميل المصحف والتفسير المحليين، التخزين المؤقت، التقدم، العلامات، والبحث

List<dynamic>? _decodeOfflineQuranGzip(Uint8List compressed) {
  final rawBytes = gzip.decode(compressed);
  final decoded = jsonDecode(utf8.decode(rawBytes));
  return decoded is List ? decoded : null;
}

Map<String, List<String>>? _decodeOfflineTafsirGzip(Uint8List compressed) {
  final rawBytes = gzip.decode(compressed);
  final decoded = jsonDecode(utf8.decode(rawBytes));
  if (decoded is! Map) return null;
  final out = <String, List<String>>{};
  decoded.forEach((k, v) {
    if (v is List) {
      out[k.toString()] = v.map((e) => e.toString()).toList(growable: false);
    }
  });
  return out.isEmpty ? null : out;
}


extension _QuranStorageExt on _QuranScreenState {
  Color _calmThemeAccent(Color raw) {
    final hsl = HSLColor.fromColor(raw);
    final calmerSat = hsl.saturation.clamp(0.0, 0.56);
    final calmerLight = hsl.lightness.clamp(0.28, 0.46);
    return hsl.withSaturation(calmerSat).withLightness(calmerLight).toColor();
  }

  Future<void> _setMushafStyle(_MushafStyle style) async {
    final bool isDarkStyle = style == _MushafStyle.darkNight;
    if (_mushafStyle == style && _mushafDarkMode == isDarkStyle) return;
    _applyState(() {
      _mushafStyle = style;
      _mushafDarkMode = isDarkStyle;
    });
    await _prefs?.setInt(_prefMushafStyle, style.index);
    await _prefs?.setBool(_prefMushafDarkMode, isDarkStyle);
    HapticFeedback.selectionClick();
    if (style == _MushafStyle.officialPages) {
      unawaited(_initOfficialPagesCache());
      if (!_officialPagesAllDone) {
        _officialPagesOfflinePaused = false;
        unawaited(_startOfficialPagesBackgroundDownload(priorityPage: _currentPage));
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        content: Text(
          style == _MushafStyle.officialPages && !_officialPagesAllDone
              ? 'تم التبديل إلى المصحف المصوّر (~٤٣ ميجا للعمل بدون إنترنت)'
              : 'تم التبديل إلى: ${style.label}',
          style: AppTheme.resolveFontStyle(widget.fontFamily, color: Colors.white),
        ),
      ),
    );
  }


  Future<void> _tryLoadOfflineBundle() async {
    if (_offlinePages != null) {
      _offlineReady = true;
      return;
    }
    if (_offlineLoadAttempted) return;
    _offlineLoadAttempted = true;
    try {
      final bd = await rootBundle.load(_offlineAssetPath);
      final compressed = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
      final decoded = await compute(_decodeOfflineQuranGzip, compressed);
      if (decoded != null && decoded.isNotEmpty) {
        final byPage = <int, List<_QuranAyah>>{};
        final all = <_QuranAyah>[];
        for (final row in decoded) {
          if (row is List && row.length >= 6) {
            final sNum = (row[1] as num).toInt();
            final pNum = (row[4] as num).toInt();
            final ayah = _QuranAyah(
              globalNumber: (row[0] as num).toInt(),
              surahNumber: sNum,
              surahName: _surahByNumber(sNum).name,
              numberInSurah: (row[2] as num).toInt(),
              juz: (row[3] as num).toInt(),
              page: pNum,
              text: (row[5] as String?) ?? '',
            );
            byPage.putIfAbsent(pNum, () => <_QuranAyah>[]).add(ayah);
            all.add(ayah);
          }
        }
        _offlinePages = byPage;
        _offlineAllAyahs = all;
        _offlineReady = true;
        _pageMemoryCache.addAll(byPage);
      }
    } catch (_) {}
  }

  Future<void> _initStateAsync() async {
    final prefs = await SharedPreferences.getInstance();
    await _tryLoadOfflineBundle();

    final savedPage = (prefs.getInt(_prefLastPage) ?? 1).clamp(1, _totalPages);
    final bmPage = prefs.getInt(_prefBookmarkPage);
    final bmAyah = prefs.getString(_prefBookmarkAyah);
    final wirdBmPage = prefs.getInt(_prefWirdBookmarkPage);
    final wirdBmAyah = prefs.getString(_prefWirdBookmarkAyah);
    final savedActiveModeIdx = (prefs.getInt(_prefActiveReadingMode) ??
            _QuranReadingMode.normalReading.index)
        .clamp(0, _QuranReadingMode.values.length - 1);
    final savedBtnX = (prefs.getDouble(_prefFloatingBtnX) ?? 0.04).clamp(0.01, 0.88);
    final savedBtnY = (prefs.getDouble(_prefFloatingBtnY) ?? 0.72).clamp(0.08, 0.86);
    final savedKidsReciter = prefs.getString(_prefKidsReciterId) ?? 'husary_muallim';
    final savedKidsRepeats = (prefs.getInt(_prefKidsRepeats) ?? 3).clamp(1, 5);
    final styleIdx = (prefs.getInt(_prefMushafStyle) ?? _MushafStyle.madinah.index)
        .clamp(0, _MushafStyle.values.length - 1);
    final rawLoadedStyle = _MushafStyle.values[styleIdx];
    final legacyDarkPref = prefs.getBool(_prefMushafDarkMode) ?? false;
    final loadedStyle =
        (rawLoadedStyle == _MushafStyle.darkNight || legacyDarkPref)
            ? _MushafStyle.darkNight
            : rawLoadedStyle;
    final savedMushafDarkMode = loadedStyle == _MushafStyle.darkNight;
    final shapeIdx = (prefs.getInt(_prefBookmarkShape) ?? 1)
        .clamp(0, _BookmarkShape.values.length - 1);
    final tafsirIdx = (prefs.getInt(_prefTafsirSource) ?? _TafsirSource.muyassar.index)
        .clamp(0, _TafsirSource.values.length - 1);
    final savedFontSize = (prefs.getDouble(_prefFontSize) ?? 23.0).clamp(17.0, 40.0);
    final savedEyeDim = (prefs.getDouble(_prefEyeDim) ?? 0.08).clamp(0.0, 0.52);
    final savedReciter = prefs.getString(_prefReciterId) ?? 'alafasy';
    final savedReciteScopeIdx = (prefs.getInt(_prefReciteScope) ?? _ReciteScopeMode.continuous.index)
        .clamp(0, _ReciteScopeMode.values.length - 1);
    final savedReciteHideIdx = (prefs.getInt(_prefReciteHideMode) ?? _ReciteHideMode.currentAyah.index)
        .clamp(0, _ReciteHideMode.values.length - 1);
    final savedReciteAutoCorrect = prefs.getBool(_prefReciteAutoCorrect) ?? true;
    final savedReciteAutoResume = prefs.getBool(_prefReciteAutoResume) ?? true;
    final savedReciteAutoRestart = prefs.getBool(_prefReciteAutoRestart) ?? true;
    final savedReciteHintFirst = prefs.getBool(_prefReciteHintFirstLetter) ?? false;
    final savedFallbackAyahReciter =
        prefs.getString(_prefAyahFallbackReciterId) ?? 'husary_muallim';
    final savedTalqeenRepeats = (prefs.getInt(_prefReciteTalqeenRepeats) ?? 2).clamp(1, 5);
    final savedTalqeenListenOnly = prefs.getBool(_prefReciteTalqeenListenOnly) ?? false;
    final savedAudioRate = (prefs.getDouble(_prefReciteAudioRate) ?? 1.0).clamp(0.75, 1.25);
    final savedPreferOffline = prefs.getBool(_prefRecitePreferOffline) ?? false;
    final savedFullAyahMistake = prefs.getBool(_prefReciteFullAyahOnMistake) ?? false;
    final savedReplyReciter = prefs.getString(_prefReciteReplyReciterId);
    final savedRecitePoints = (prefs.getInt(_prefReciteTotalPoints) ?? 0).clamp(0, 9999999);
    final savedReciteVibrate = prefs.getBool(_prefReciteVibrateOnMistake) ?? true;
    final savedReciteSilent = prefs.getBool(_prefReciteSilentCorrection) ?? false;
    final savedAdvanceDelay = (prefs.getInt(_prefReciteAdvanceDelayMs) ?? 550).clamp(0, 3000);
    final savedRepeatWait = (prefs.getInt(_prefReciteRepeatWaitMs) ?? 2400).clamp(1200, 8000);
    final savedManualNext = prefs.getBool(_prefReciteManualNextAfterAyah) ?? false;
    final savedBeepOnTurn = prefs.getBool(_prefReciteBeepOnTurn) ?? true;
    final savedShowWhileListen = prefs.getBool(_prefReciteShowWhileListening) ?? true;
    final savedLenientMode = prefs.getBool(_prefReciteLenientMode) ?? true;
    final savedLessonDone = prefs.getBool(_prefReciteLessonDone) ?? false;
    final savedOfflineTtsFallback =
        prefs.getBool(_prefReciteOfflineTtsFallback) ?? true;
    final savedReciteLastPage = prefs.getInt(_prefReciteLastPage);
    final savedReciteLastAyahKey = prefs.getString(_prefReciteLastAyahKey);
    final savedReciteLastSurah = prefs.getInt(_prefReciteLastSurahNum);
    final savedReciteLastAyahNum = prefs.getInt(_prefReciteLastAyahNum);
    final savedLocalAsrUserDisabled = prefs.getBool(_prefReciteLocalAsrUserDisabled) ?? false;
    final savedUseLocalAsr = !savedLocalAsrUserDisabled;

    final rawHighlights = prefs.getString(_prefHighlights);
    if (rawHighlights != null && rawHighlights.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawHighlights);
        if (decoded is Map) {
          decoded.forEach((k, v) {
            if (v is int) _ayahHighlights[k.toString()] = v;
          });
        }
      } catch (_) {}
    }

    final savedPagesList = prefs.getStringList(_prefPagesReadSet) ?? const <String>[];
    for (final p in savedPagesList) {
      final parsed = int.tryParse(p);
      if (parsed != null && parsed >= 1 && parsed <= _totalPages) {
        _pagesReadSet.add(parsed);
      }
    }
    _totalAyahsRead = prefs.getInt(_prefTotalAyahsRead) ?? 0;
    _khatmahCount = prefs.getInt(_prefKhatmahCount) ?? 0;
    _lifetimePagesRead = prefs.getInt(_prefLifetimePagesRead) ??
        (_khatmahCount * _totalPages + _pagesReadSet.length);

    final loadedModePages = <_QuranReadingMode, int>{};
    final loadedModeMarks = <_QuranReadingMode, int?>{};
    final loadedModeAyahs = <_QuranReadingMode, String?>{};
    for (final m in _QuranReadingMode.values) {
      int fallbackPage = 1;
      if (m == _QuranReadingMode.normalReading) fallbackPage = bmPage ?? savedPage;
      if (m == _QuranReadingMode.dailyWird) fallbackPage = wirdBmPage ?? 1;
      if (m == _QuranReadingMode.recitation) {
        fallbackPage = savedReciteLastPage ?? 1;
      }
      loadedModePages[m] = (prefs.getInt('$_prefModePagePrefix${m.name}') ??
              fallbackPage)
          .clamp(1, _totalPages);
      int? fallbackMark;
      String? fallbackAyah;
      if (m == _QuranReadingMode.normalReading) {
        fallbackMark = bmPage;
        fallbackAyah = bmAyah;
      } else if (m == _QuranReadingMode.dailyWird) {
        fallbackMark = wirdBmPage;
        fallbackAyah = wirdBmAyah;
      } else if (m == _QuranReadingMode.recitation) {
        fallbackMark = savedReciteLastPage;
        fallbackAyah = savedReciteLastAyahKey;
      }
      loadedModeMarks[m] =
          prefs.getInt('$_prefModeMarkPagePrefix${m.name}') ?? fallbackMark;
      loadedModeAyahs[m] =
          prefs.getString('$_prefModeAyahPrefix${m.name}') ?? fallbackAyah;
    }

    final pendingFromNotif = NotificationService.consumePendingQuranPage();
    final initialJump = pendingFromNotif ?? widget.jumpToPage;
    final bool openedFromWirdNotif = initialJump != null;
    final _QuranReadingMode initialMode = openedFromWirdNotif
        ? _QuranReadingMode.dailyWird
        : _QuranReadingMode.values[savedActiveModeIdx];
    final initialPage = (initialJump ??
            loadedModeMarks[initialMode] ??
            loadedModePages[initialMode] ??
            savedPage)
        .clamp(1, _totalPages);

    final wirdEnabled = prefs.getBool(_prefWirdEnabled) ?? false;
    final wirdHour = (prefs.getInt(_prefWirdHour) ?? 7).clamp(0, 23);
    final wirdMinute = (prefs.getInt(_prefWirdMinute) ?? 30).clamp(0, 59);
    final wirdGoal = prefs.getString(_prefWirdGoal) ?? 'صفحتان يومياً';

    final activeSession = NotificationService.currentAudioSession;
    int? activeSurah;
    bool activeSurahPlaying = false;
    if (activeSession != null && activeSession.id.startsWith('quran_surah_')) {
      activeSurah = int.tryParse(activeSession.id.replaceFirst('quran_surah_', ''));
      activeSurahPlaying = activeSession.isPlaying;
    }

    _prefs = prefs;
    _pageController = PageController(initialPage: initialPage - 1);

    if (!mounted) return;
    _applyState(() {
      _currentPage = initialPage;
      _activeReadingMode = initialMode;
      _launchedFromWirdNotif = openedFromWirdNotif;
      _modeLastPages
        ..clear()
        ..addAll(loadedModePages);
      _modeMarkPages
        ..clear()
        ..addAll(loadedModeMarks);
      _modeMarkAyahKeys
        ..clear()
        ..addAll(loadedModeAyahs);
      _floatingBtnNormX = savedBtnX;
      _floatingBtnNormY = savedBtnY;
      _kidsReciterId = _reciters.any((r) => r.id == savedKidsReciter && r.supportsAyah)
          ? savedKidsReciter
          : 'husary_muallim';
      _kidsRepeats = savedKidsRepeats;
      _bookmarkPage = bmPage ?? loadedModeMarks[_QuranReadingMode.normalReading];
      _bookmarkAyahKey = bmAyah ?? loadedModeAyahs[_QuranReadingMode.normalReading];
      _wirdBookmarkPage = wirdBmPage ?? loadedModeMarks[_QuranReadingMode.dailyWird];
      _wirdBookmarkAyahKey = wirdBmAyah ?? loadedModeAyahs[_QuranReadingMode.dailyWird];
      _mushafDarkMode = savedMushafDarkMode;
      _mushafStyle = loadedStyle;
      _bookmarkShape = _BookmarkShape.values[shapeIdx];
      _tafsirSource = _TafsirSource.values[tafsirIdx];
      _fontSize = savedFontSize;
      _eyeDimLevel = savedEyeDim;
      _selectedReciterId = _reciters.any((r) => r.id == savedReciter)
          ? savedReciter
          : 'alafasy';
      _reciteScopeMode = _ReciteScopeMode.values[savedReciteScopeIdx];
      _reciteHideMode = _ReciteHideMode.values[savedReciteHideIdx];
      if (_reciteHideMode != _ReciteHideMode.none) {
        _reciteLastNonZeroHideMode = _reciteHideMode;
      }
      _reciteHideWords = _reciteHideMode != _ReciteHideMode.none;
      _reciteAutoCorrectOnMistake = savedReciteAutoCorrect;
      _reciteAutoResumeAfterCorrect = savedReciteAutoResume;
      _reciteAutoRestart = savedReciteAutoRestart;
      _reciteHintFirstLetter = savedReciteHintFirst;
      _lastAyahReciterId = _reciters.any(
        (r) => r.id == savedFallbackAyahReciter && r.supportsAyah,
      )
          ? savedFallbackAyahReciter
          : 'husary_muallim';
      if (_currentReciter.supportsAyah) {
        _lastAyahReciterId = _currentReciter.id;
      }
      if (savedReplyReciter != null &&
          _reciters.any((r) => r.id == savedReplyReciter && r.supportsAyah)) {
        _reciteReplyReciterId = savedReplyReciter;
      } else {
        _reciteReplyReciterId = _lastAyahReciterId;
      }
      _reciteTotalPoints = savedRecitePoints;
      _reciteVibrateOnMistake = savedReciteVibrate;
      _reciteSilentCorrection = savedReciteSilent;
      _reciteAdvanceDelayMs = savedAdvanceDelay;
      _reciteRepeatWaitMs = savedRepeatWait;
      _reciteManualNextAfterAyah = savedManualNext;
      _reciteBeepOnTurn = savedBeepOnTurn;
      _reciteShowWhileListening = savedShowWhileListen;
      _reciteLenientMode = savedLenientMode;
      _reciteLessonDone = savedLessonDone;
      _reciteOfflineTtsFallback = savedOfflineTtsFallback;
      _reciteLastPage = savedReciteLastPage;
      _reciteLastAyahKey = savedReciteLastAyahKey;
      _reciteLastSurahNum = savedReciteLastSurah;
      _reciteLastAyahNum = savedReciteLastAyahNum;
      _reciteTalqeenRepeats = savedTalqeenRepeats;
      _reciteTalqeenListenOnly = savedTalqeenListenOnly;
      _reciteAudioRate = savedAudioRate;
      _recitePreferOffline = savedPreferOffline;
      _reciteFullAyahOnMistake = savedFullAyahMistake;
      _localAsrUserDisabled = savedLocalAsrUserDisabled;
      _reciteUseLocalAsr = savedUseLocalAsr;
      _playingSurahNumber = activeSurah;
      _isSurahPlaying = activeSurahPlaying;
      _wirdEnabled = wirdEnabled;
      _wirdTime = TimeOfDay(hour: wirdHour, minute: wirdMinute);
      _wirdGoal = wirdGoal;
      _prefsLoaded = true;
    });

    unawaited(_refreshLocalAsrAvailability());
    unawaited(_initOfficialPagesCache());
    unawaited(_ensurePageLoaded(initialPage));
    if (initialPage + 1 <= _totalPages) unawaited(_ensurePageLoaded(initialPage + 1));
    if (initialPage - 1 >= 1) unawaited(_ensurePageLoaded(initialPage - 1));
    _schedulePageReadDwell(initialPage);

    if (openedFromWirdNotif) {
      _welcomeModeSheetShown = true;
      unawaited(prefs.setInt(_prefActiveReadingMode, _QuranReadingMode.dailyWird.index));
    } else if (!_welcomeModeSheetShown && mounted) {
      _welcomeModeSheetShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final routeCurrent = ModalRoute.of(context)?.isCurrent ?? true;
        if (!routeCurrent) return;
        final p = _calmThemeAccent(Theme.of(context).colorScheme.primary);
        unawaited(_openReadingModeSheet(p, isWelcome: true));
      });
    }
  }

  void _schedulePageReadDwell(int page) {
    _readDwellTimer?.cancel();
    if (_pagesReadSet.contains(page)) return;
    _readDwellTimer = Timer(const Duration(seconds: 8), () {
      if (!mounted || _currentPage != page) return;
      unawaited(_markPageRead(page));
    });
  }

  Future<void> _markPageRead(int page) async {
    if (_pagesReadSet.contains(page)) return;
    if (!_pageMemoryCache.containsKey(page)) {
      await _ensurePageLoaded(page);
    }
    final ayahs = _pageMemoryCache[page];
    if (ayahs == null || ayahs.isEmpty) return;
    if (_pagesReadSet.contains(page)) return;

    _pagesReadSet.add(page);
    _lifetimePagesRead++;
    _totalAyahsRead += ayahs.length;

    bool completedKhatmah = false;
    if (_pagesReadSet.length >= _totalPages) {
      _khatmahCount++;
      _pagesReadSet.clear();
      completedKhatmah = true;
    }

    await _persistReadingProgress();
    if (!mounted) return;
    _applyState(() {});
    if (completedKhatmah) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
          content: Text(
            'تبارك الله! أتممت الختمة رقم ${_toArabicDigits(_khatmahCount)} 🎉 — بدأت ختمة جديدة تلقائياً',
          ),
        ),
      );
    }
  }

  Future<void> _togglePageRead(int page) async {
    if (!_pageMemoryCache.containsKey(page)) {
      await _ensurePageLoaded(page);
    }
    final ayahs = _pageMemoryCache[page];
    final countOnPage = ayahs?.length ?? 0;
    final bool wasRead = _pagesReadSet.contains(page);
    bool completedKhatmah = false;

    if (wasRead) {
      _pagesReadSet.remove(page);
      _lifetimePagesRead = math.max(0, _lifetimePagesRead - 1);
      _totalAyahsRead = math.max(0, _totalAyahsRead - countOnPage);
    } else if (countOnPage > 0) {
      _pagesReadSet.add(page);
      _lifetimePagesRead++;
      _totalAyahsRead += countOnPage;
      if (_pagesReadSet.length >= _totalPages) {
        _khatmahCount++;
        _pagesReadSet.clear();
        completedKhatmah = true;
      }
    } else {
      return;
    }

    await _persistReadingProgress();
    if (!mounted) return;
    _applyState(() {});
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: Duration(milliseconds: completedKhatmah ? 3600 : 1600),
        content: Text(
          completedKhatmah
              ? 'تبارك الله! أتممت الختمة رقم ${_toArabicDigits(_khatmahCount)} 🎉 — بدأت ختمة جديدة'
              : wasRead
                  ? 'تم إلغاء تسجيل صفحة ${_toArabicDigits(page)} كمقروءة'
                  : 'تم تسجيل صفحة ${_toArabicDigits(page)} مقروءة ✓ (${_pagesReadSet.length} / 604)',
        ),
      ),
    );
  }

  Future<void> _persistReadingProgress() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    await prefs.setStringList(
      _prefPagesReadSet,
      _pagesReadSet.map((p) => p.toString()).toList(),
    );
    await prefs.setInt(_prefTotalAyahsRead, _totalAyahsRead);
    await prefs.setInt(_prefKhatmahCount, _khatmahCount);
    await prefs.setInt(_prefLifetimePagesRead, _lifetimePagesRead);
  }


  void _putPageMemoryCache(int page, List<_QuranAyah> ayahs) {
    _pageMemoryCache.remove(page);
    _pageMemoryCache[page] = ayahs;
    // نُقيّد حجم الكاش في الذاكرة فقط عند التحميل الشبكي (وليس عند تحميل المصحف المحلي الكامل)
    if (_offlinePages == null) {
      while (_pageMemoryCache.length > _maxCachedPages) {
        final oldestKey = _pageMemoryCache.keys.firstWhere(
          (p) => (p - _currentPage).abs() > 2,
          orElse: () => _pageMemoryCache.keys.first,
        );
        if (oldestKey == page) break;
        _pageMemoryCache.remove(oldestKey);
      }
    }
  }

  void _scheduleFontSave(double value) {
    _fontSaveDebounce?.cancel();
    _fontSaveDebounce = Timer(const Duration(milliseconds: 280), () {
      _prefs?.setDouble(_prefFontSize, value);
    });
  }

  void _scheduleEyeDimSave(double value) {
    _eyeDimSaveDebounce?.cancel();
    _eyeDimSaveDebounce = Timer(const Duration(milliseconds: 280), () {
      _prefs?.setDouble(_prefEyeDim, value);
    });
  }

  Future<void> _ensurePageLoaded(int page, {bool forceRetry = false}) async {
    if (page < 1 || page > _totalPages) return;
    if (_offlinePages != null && _offlinePages!.containsKey(page)) {
      _putPageMemoryCache(page, _offlinePages![page]!);
      return;
    }
    if (!forceRetry && _pageMemoryCache.containsKey(page)) {
      return;
    }
    if (_loadingPages.contains(page)) return;

    _loadingPages.add(page);
    if (forceRetry && mounted) {
      _applyState(() => _pageErrors.remove(page));
    }

    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      _prefs = prefs;

      if (!forceRetry) {
        final cached = prefs.getString('$_prefCachePrefix$page');
        if (cached != null && cached.isNotEmpty) {
          try {
            final list = jsonDecode(cached);
            if (list is List && list.isNotEmpty) {
              final parsed = list
                  .whereType<Map>()
                  .map((m) => _QuranAyah.fromJson(Map<String, dynamic>.from(m)))
                  .toList();
              if (parsed.isNotEmpty) {
                _putPageMemoryCache(page, parsed);
                _pageErrors.remove(page);
                if (mounted) _applyState(() {});
                return;
              }
            }
          } catch (_) {
            // إذا تلف الكاش المحلي للصفحة نعيد جلبها من الخادم
            await prefs.remove('$_prefCachePrefix$page');
          }
        }
      }

      final uri = Uri.parse('https://api.alquran.cloud/v1/page/$page/quran-uthmani');
      final res = await http.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        throw HttpException('HTTP ${res.statusCode}', uri: uri);
      }
      final body = jsonDecode(res.body);
      final rawAyahs = body['data']?['ayahs'];
      if (rawAyahs is! List || rawAyahs.isEmpty) {
        throw const FormatException('بيانات الصفحة غير مكتملة');
      }

      final ayahs = <_QuranAyah>[];
      for (final item in rawAyahs) {
        if (item is Map) {
          final surahMap = item['surah'] is Map ? item['surah'] as Map : const {};
          final rawName = (surahMap['name'] as String?) ?? '';
          final sNum = (surahMap['number'] as num?)?.toInt() ?? 1;
          ayahs.add(
            _QuranAyah(
              globalNumber: (item['number'] as num?)?.toInt() ?? 0,
              surahNumber: sNum,
              surahName: rawName.isNotEmpty ? rawName : _surahByNumber(sNum).name,
              numberInSurah: (item['numberInSurah'] as num?)?.toInt() ?? 1,
              juz: (item['juz'] as num?)?.toInt() ?? _juzForPage(page),
              page: (item['page'] as num?)?.toInt() ?? page,
              text: (item['text'] as String?) ?? '',
            ),
          );
        }
      }

      _putPageMemoryCache(page, ayahs);
      _pageErrors.remove(page);
      unawaited(_persistPageCache(prefs, page, ayahs));
      if (mounted) _applyState(() {});
    } on TimeoutException {
      _pageErrors[page] =
          'انتهت مهلة الاتصال بالخادم.\nتحقق من جودة الإنترنت ثم أعد المحاولة.';
      if (mounted) _applyState(() {});
    } on SocketException {
      _pageErrors[page] =
          'لا يوجد اتصال بالإنترنت حالياً.\nتحقق من الشبكة أو تأكد من إضافة ملف المصحف المحلي.';
      if (mounted) _applyState(() {});
    } on FormatException {
      _pageErrors[page] =
          'تعذر تحليل بيانات الصفحة.\nأعد المحاولة بعد قليل.';
      if (mounted) _applyState(() {});
    } catch (_) {
      _pageErrors[page] =
          'تعذر تحميل الصفحة من الخادم.\nتحقق من الاتصال بالإنترنت ثم أعد المحاولة.';
      if (mounted) _applyState(() {});
    } finally {
      _loadingPages.remove(page);
    }
  }

  Future<void> _persistPageCache(
    SharedPreferences prefs,
    int page,
    List<_QuranAyah> ayahs,
  ) async {
    try {
      await prefs.setString(
        '$_prefCachePrefix$page',
        jsonEncode(ayahs.map((a) => a.toJson()).toList()),
      );
      final order = List<String>.from(prefs.getStringList(_prefCacheOrder) ?? const []);
      final key = page.toString();
      order.remove(key);
      order.add(key);
      while (order.length > _maxCachedPages) {
        final oldest = order.removeAt(0);
        await prefs.remove('$_prefCachePrefix$oldest');
      }
      await prefs.setStringList(_prefCacheOrder, order);
    } catch (_) {}
  }

  Future<void> _ensureOfflineTafsirLoaded() async {
    if (_offlineTafsir != null) return;
    if (_offlineTafsirLoadFuture != null) {
      await _offlineTafsirLoadFuture;
      return;
    }
    if (_offlineTafsirLoadAttempted) return;
    _offlineTafsirLoadAttempted = true;
    final loader = () async {
      try {
        final bd = await rootBundle.load(_offlineTafsirAssetPath);
        final compressed = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
        final decoded = await compute(_decodeOfflineTafsirGzip, compressed);
        if (decoded != null && decoded.isNotEmpty) {
          _offlineTafsir = decoded;
        }
      } catch (_) {
      } finally {
        _offlineTafsirLoadFuture = null;
      }
    }();
    _offlineTafsirLoadFuture = loader;
    await loader;
  }

  Future<String> _fetchTafsir(_QuranAyah ayah, _TafsirSource source) async {
    if (source.supportsOffline) {
      await _ensureOfflineTafsirLoaded();
      final surahList = _offlineTafsir?[ayah.surahNumber.toString()];
      final idx = ayah.numberInSurah - 1;
      if (surahList != null && idx >= 0 && idx < surahList.length) {
        final offlineText = surahList[idx].trim();
        if (offlineText.isNotEmpty) return offlineText;
      }
    }

    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final cacheKey = '$_prefTafsirPrefix${source.id}_${ayah.key}';
    final cached = prefs.getString(cacheKey);
    if (cached != null && cached.isNotEmpty) return cached;

    final uri = Uri.parse(
      'https://api.alquran.cloud/v1/ayah/${ayah.surahNumber}:${ayah.numberInSurah}/${source.id}',
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      throw Exception('تعذر جلب التفسير');
    }
    final decoded = jsonDecode(res.body);
    final text = (decoded['data']?['text'] as String?)?.trim() ?? '';
    if (text.isEmpty) throw Exception('لا يوجد نص تفسير متاح');
    await prefs.setString(cacheKey, text);
    return text;
  }

  Future<void> _saveHighlights() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.setString(_prefHighlights, jsonEncode(_ayahHighlights));
  }

  void _recordModeProgress(int page) {
    final safe = page.clamp(1, _totalPages);
    _modeLastPages[_activeReadingMode] = safe;
    unawaited(_prefs?.setInt('$_prefModePagePrefix${_activeReadingMode.name}', safe));
  }

  Future<void> _saveModeMark(
    _QuranReadingMode mode,
    int page,
    String? ayahKey,
  ) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final safe = page.clamp(1, _totalPages);
    await prefs.setInt('$_prefModeMarkPagePrefix${mode.name}', safe);
    await prefs.setInt('$_prefModePagePrefix${mode.name}', safe);
    if (ayahKey != null && ayahKey.isNotEmpty) {
      await prefs.setString('$_prefModeAyahPrefix${mode.name}', ayahKey);
    } else {
      await prefs.remove('$_prefModeAyahPrefix${mode.name}');
    }
    if (mode == _QuranReadingMode.normalReading) {
      await prefs.setInt(_prefBookmarkPage, safe);
      if (ayahKey != null && ayahKey.isNotEmpty) {
        await prefs.setString(_prefBookmarkAyah, ayahKey);
      } else {
        await prefs.remove(_prefBookmarkAyah);
      }
    } else if (mode == _QuranReadingMode.dailyWird) {
      await prefs.setInt(_prefWirdBookmarkPage, safe);
      if (ayahKey != null && ayahKey.isNotEmpty) {
        await prefs.setString(_prefWirdBookmarkAyah, ayahKey);
      } else {
        await prefs.remove(_prefWirdBookmarkAyah);
      }
    }
    if (!mounted) return;
    _applyState(() {
      _modeMarkPages[mode] = safe;
      _modeLastPages[mode] = safe;
      _modeMarkAyahKeys[mode] = ayahKey;
      if (mode == _QuranReadingMode.normalReading) {
        _bookmarkPage = safe;
        _bookmarkAyahKey = ayahKey;
      } else if (mode == _QuranReadingMode.dailyWird) {
        _wirdBookmarkPage = safe;
        _wirdBookmarkAyahKey = ayahKey;
      }
    });
    if (mode == _QuranReadingMode.dailyWird && _wirdEnabled) {
      final p = _calmThemeAccent(Theme.of(context).colorScheme.primary);
      unawaited(_saveAndScheduleQuranWird(p));
    }
    unawaited(_markPageRead(safe));
    HapticFeedback.selectionClick();
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        backgroundColor: mode.accent,
        content: Text(
          'تم حفظ علامة «${mode.label}» في الصفحة ${_toArabicDigits(safe)}',
          style: AppTheme.resolveFontStyle(widget.fontFamily, color: Colors.white),
        ),
      ),
    );
  }

  Future<void> _clearModeMark(_QuranReadingMode mode) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.remove('$_prefModeMarkPagePrefix${mode.name}');
    await prefs.remove('$_prefModeAyahPrefix${mode.name}');
    if (mode == _QuranReadingMode.normalReading) {
      await prefs.remove(_prefBookmarkPage);
      await prefs.remove(_prefBookmarkAyah);
    } else if (mode == _QuranReadingMode.dailyWird) {
      await prefs.remove(_prefWirdBookmarkPage);
      await prefs.remove(_prefWirdBookmarkAyah);
    }
    if (!mounted) return;
    _applyState(() {
      _modeMarkPages[mode] = null;
      _modeMarkAyahKeys[mode] = null;
      if (mode == _QuranReadingMode.normalReading) {
        _bookmarkPage = null;
        _bookmarkAyahKey = null;
      } else if (mode == _QuranReadingMode.dailyWird) {
        _wirdBookmarkPage = null;
        _wirdBookmarkAyahKey = null;
      }
    });
  }

  Future<void> _saveFloatingBtnPosition(double normX, double normY) async {
    final cx = normX.clamp(0.01, 0.88);
    final cy = normY.clamp(0.08, 0.86);
    _floatingBtnNormX = cx;
    _floatingBtnNormY = cy;
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.setDouble(_prefFloatingBtnX, cx);
    await prefs.setDouble(_prefFloatingBtnY, cy);
  }

  Future<void> _activateReadingMode(
    _QuranReadingMode mode, {
    int? overridePage,
  }) async {
    // حفظ آخر موضع للوضع السابق وإيقاف أنشطته بهدوء
    _recordModeProgress(_currentPage);
    if (mode != _QuranReadingMode.kidsTeacher && _kidsIsPlaying) {
      await _stopKidsPlayer();
    }
    if (mode != _QuranReadingMode.idealReading && _isIdealReaderActive) {
      await _stopIdealReader();
    }
    if (mode != _QuranReadingMode.memTest && _isMemTestMode) {
      _stopMemTestMode();
    }
    if (mode != _QuranReadingMode.recitation && _isReciteMode) {
      await _stopReciting();
    }

    final int targetPage = (overridePage ??
            _modeMarkPages[mode] ??
            _modeLastPages[mode] ??
            1)
        .clamp(1, _totalPages);

    _applyState(() {
      _activeReadingMode = mode;
      _currentPage = targetPage;
      _selectedAyah = null;
    });
    await _prefs?.setInt(_prefActiveReadingMode, mode.index);
    await _prefs?.setInt(_prefLastPage, targetPage);
    _jumpToPage(targetPage);

    if (!mounted) return;
    if (mode == _QuranReadingMode.idealReading) {
      unawaited(_startIdealReader());
    } else if (mode == _QuranReadingMode.memTest) {
      unawaited(_startMemTestMode());
    } else if (mode == _QuranReadingMode.recitation) {
      await _ensurePageLoaded(targetPage);
      if (!mounted) return;
      final pageAyahs = _pageMemoryCache[targetPage];
      if (pageAyahs != null && pageAyahs.isNotEmpty) {
        final markKey = _modeMarkAyahKeys[mode];
        final _QuranAyah startAyah = pageAyahs.firstWhere(
          (a) => markKey != null && a.key == markKey,
          orElse: () => pageAyahs.first,
        );
        unawaited(_startRecitingFromAyah(startAyah));
      }
    } else if (mode == _QuranReadingMode.kidsTeacher) {
      await _ensurePageLoaded(targetPage);
      if (!mounted) return;
      _applyState(() => _kidsAyahIndex = 0);
    }
  }

  _QuranReciter get _kidsCurrentReciter {
    for (final r in _reciters) {
      if (r.id == _kidsReciterId && r.supportsAyah) return r;
    }
    for (final r in _reciters) {
      if (r.id == 'husary_muallim' && r.supportsAyah) return r;
    }
    return _reciters.firstWhere((r) => r.supportsAyah, orElse: () => _reciters.first);
  }

  Future<void> _setKidsReciter(String reciterId) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.setString(_prefKidsReciterId, reciterId);
    if (!mounted) return;
    _applyState(() => _kidsReciterId = reciterId);
    if (_kidsIsPlaying) {
      unawaited(_playKidsCurrentAyah());
    }
  }

  Future<void> _setKidsRepeats(int repeats) async {
    final safe = repeats.clamp(1, 5);
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.setInt(_prefKidsRepeats, safe);
    if (!mounted) return;
    _applyState(() {
      _kidsRepeats = safe;
      _kidsCurrentRepeat = 0;
    });
  }

  Future<void> _stopKidsPlayer() async {
    _kidsPlayToken++;
    try {
      await _kidsPlayer.stop();
    } catch (_) {}
    if (!mounted) return;
    _applyState(() {
      _kidsIsPlaying = false;
      _kidsIsLoading = false;
      _kidsCurrentRepeat = 0;
    });
  }

  Future<void> _playKidsCurrentAyah() async {
    final token = ++_kidsPlayToken;
    await _ensurePageLoaded(_currentPage);
    if (!mounted || token != _kidsPlayToken) return;
    final ayahs = _pageMemoryCache[_currentPage];
    if (ayahs == null || ayahs.isEmpty) return;
    final idx = _kidsAyahIndex.clamp(0, ayahs.length - 1);
    final ayah = ayahs[idx];
    final reciter = _kidsCurrentReciter;
    final url = reciter.ayahUrl(ayah.surahNumber, ayah.numberInSurah) ??
        reciter.fallbackAyahUrl(ayah.globalNumber);
    if (url == null || url.isEmpty) return;

    _applyState(() {
      _kidsAyahIndex = idx;
      _kidsIsLoading = true;
      _kidsIsPlaying = true;
      _selectedAyah = ayah;
    });
    try {
      await _kidsPlayer.stop();
      if (token != _kidsPlayToken) return;
      await _kidsPlayer.play(UrlSource(url));
      if (!mounted || token != _kidsPlayToken) return;
      _applyState(() => _kidsIsLoading = false);
    } catch (_) {
      final fallback = reciter.fallbackAyahUrl(ayah.globalNumber);
      if (fallback != null && fallback != url && token == _kidsPlayToken) {
        try {
          await _kidsPlayer.play(UrlSource(fallback));
          if (!mounted || token != _kidsPlayToken) return;
          _applyState(() => _kidsIsLoading = false);
          return;
        } catch (_) {}
      }
      if (!mounted || token != _kidsPlayToken) return;
      _applyState(() {
        _kidsIsLoading = false;
        _kidsIsPlaying = false;
      });
    }
  }

  Future<void> _handleKidsAyahCompleted() async {
    if (!mounted || _activeReadingMode != _QuranReadingMode.kidsTeacher) return;
    if (_kidsCurrentRepeat + 1 < _kidsRepeats) {
      _applyState(() => _kidsCurrentRepeat++);
      await _playKidsCurrentAyah();
      return;
    }
    _applyState(() => _kidsCurrentRepeat = 0);
    await _kidsNextAyah();
  }

  Future<void> _kidsNextAyah() async {
    final ayahs = _pageMemoryCache[_currentPage] ?? const <_QuranAyah>[];
    if (ayahs.isEmpty) return;
    if (_kidsAyahIndex + 1 < ayahs.length) {
      _applyState(() {
        _kidsAyahIndex++;
        _kidsCurrentRepeat = 0;
      });
      await _playKidsCurrentAyah();
    } else if (_currentPage < _totalPages) {
      final nextP = _currentPage + 1;
      _jumpToPage(nextP);
      _applyState(() {
        _kidsAyahIndex = 0;
        _kidsCurrentRepeat = 0;
      });
      await _playKidsCurrentAyah();
    } else {
      await _stopKidsPlayer();
    }
  }

  Future<void> _kidsPrevAyah() async {
    if (_kidsAyahIndex > 0) {
      _applyState(() {
        _kidsAyahIndex--;
        _kidsCurrentRepeat = 0;
      });
      await _playKidsCurrentAyah();
    } else if (_currentPage > 1) {
      final prevP = _currentPage - 1;
      _jumpToPage(prevP);
      await _ensurePageLoaded(prevP);
      final prevAyahs = _pageMemoryCache[prevP] ?? const <_QuranAyah>[];
      _applyState(() {
        _kidsAyahIndex = prevAyahs.isEmpty ? 0 : prevAyahs.length - 1;
        _kidsCurrentRepeat = 0;
      });
      await _playKidsCurrentAyah();
    }
  }

  // ===== تحميل وتخزين صفحات المصحف المصوّر (~٤٣ ميجا للعمل بدون إنترنت) =====
  File? _officialPageFileSync(int page) {
    final dir = _officialPagesDirPath;
    if (dir == null || dir.isEmpty) return null;
    final p = page.toString().padLeft(3, '0');
    return File('$dir/$p.webp');
  }

  Future<void> _initOfficialPagesCache() async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final dir = Directory('${appDir.path}/mushaf_official_webp_v1');
      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }
      final found = <int>{};
      for (final ent in dir.listSync()) {
        if (ent is File && ent.path.endsWith('.webp') && ent.lengthSync() > 1024) {
          final base = ent.uri.pathSegments.last.replaceAll('.webp', '');
          final numVal = int.tryParse(base);
          if (numVal != null && numVal >= 1 && numVal <= _totalPages) {
            found.add(numVal);
          }
        }
      }
      if (!mounted) return;
      _applyState(() {
        _officialPagesDirPath = dir.path;
        _officialPagesCached
          ..clear()
          ..addAll(found);
        _officialPagesDownloadedCount = _officialPagesCached.length;
      });
    } catch (_) {}
  }

  Future<bool> _downloadSingleOfficialPage(int page) async {
    if (page < 1 || page > _totalPages) return false;
    if (_officialPagesDirPath == null) {
      await _initOfficialPagesCache();
    }
    final dir = _officialPagesDirPath;
    if (dir == null) return false;
    final p = page.toString().padLeft(3, '0');
    final outFile = File('$dir/$p.webp');
    if (outFile.existsSync() && outFile.lengthSync() > 1024) {
      _officialPagesCached.add(page);
      _officialPagesDownloadedCount = _officialPagesCached.length;
      return true;
    }
    if (_officialPagesInFlight.contains(page)) return false;
    _officialPagesInFlight.add(page);
    final urls = <String>[
      _officialPagesWsrvTemplate.replaceAll('{NNN}', p),
      '$_officialPagesCdnBase/$p.webp',
      '$_officialPagesRawBase/$p.webp',
    ];
    try {
      for (final u in urls) {
        try {
          final resp = await http
              .get(Uri.parse(u))
              .timeout(const Duration(seconds: 15));
          if (resp.statusCode == 200 && resp.bodyBytes.length > 1024) {
            final tmp = File('${outFile.path}.tmp');
            await tmp.writeAsBytes(resp.bodyBytes, flush: true);
            await tmp.rename(outFile.path);
            if (mounted) {
              _applyState(() {
                _officialPagesCached.add(page);
                _officialPagesDownloadedCount = _officialPagesCached.length;
              });
            }
            return true;
          }
        } catch (_) {}
      }
      return false;
    } finally {
      _officialPagesInFlight.remove(page);
    }
  }

  Future<void> _startOfficialPagesBackgroundDownload({int priorityPage = 1}) async {
    if (_officialPagesDownloading || _officialPagesAllDone) return;
    _officialPagesOfflinePaused = false;
    _officialPagesDownloading = true;
    if (mounted) _applyState(() {});
    try {
      if (_officialPagesDirPath == null) {
        await _initOfficialPagesCache();
      }
      final order = <int>[];
      final safeStart = priorityPage.clamp(1, _totalPages);
      for (int p = safeStart; p <= _totalPages; p++) {
        if (!_officialPagesCached.contains(p)) order.add(p);
      }
      for (int p = safeStart - 1; p >= 1; p--) {
        if (!_officialPagesCached.contains(p)) order.add(p);
      }
      int failsInRow = 0;
      for (final p in order) {
        if (!mounted || _officialPagesOfflinePaused) break;
        final ok = await _downloadSingleOfficialPage(p);
        if (ok) {
          failsInRow = 0;
        } else {
          failsInRow++;
          if (failsInRow >= 4) break;
        }
      }
    } finally {
      _officialPagesDownloading = false;
      if (mounted) _applyState(() {});
    }
  }

  Future<void> _saveBookmark(int page, String? ayahKey) async {
    await _saveModeMark(_QuranReadingMode.normalReading, page, ayahKey);
  }

  Future<void> _saveWirdBookmark(int page, String? ayahKey) async {
    await _saveModeMark(_QuranReadingMode.dailyWird, page, ayahKey);
  }

  Future<void> _clearReadingBookmark() async {
    await _clearModeMark(_QuranReadingMode.normalReading);
  }

  Future<void> _clearWirdBookmark() async {
    await _clearModeMark(_QuranReadingMode.dailyWird);
  }

  void _jumpToPage(int page, {_QuranAyah? selectAyah, bool animate = false}) {
    final target = page.clamp(1, _totalPages);
    _applyState(() {
      _currentPage = target;
      _selectedAyah = selectAyah;
    });
    if (animate && _pageController != null && _pageController!.hasClients) {
      unawaited(
        _pageController!.animateToPage(
          target - 1,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeInOutCubic,
        ),
      );
    } else {
      _pageController?.jumpToPage(target - 1);
    }
    _prefs?.setInt(_prefLastPage, target);
    unawaited(_ensurePageLoaded(target));
    if (target + 1 <= _totalPages) unawaited(_ensurePageLoaded(target + 1));
    if (target - 1 >= 1) unawaited(_ensurePageLoaded(target - 1));
    _disposeRecognizersOutsideWindow(target);
    _schedulePageReadDwell(target);
  }

  Future<void> _saveAndScheduleQuranWird(Color calmPrimary) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.setBool(_prefWirdEnabled, _wirdEnabled);
    await prefs.setInt(_prefWirdHour, _wirdTime.hour);
    await prefs.setInt(_prefWirdMinute, _wirdTime.minute);
    await prefs.setString(_prefWirdGoal, _wirdGoal);

    await NotificationService.scheduleQuranWirdReminder(
      enabled: _wirdEnabled,
      hour: _wirdTime.hour,
      minute: _wirdTime.minute,
      goal: _wirdGoal,
      page: _modeMarkPages[_QuranReadingMode.dailyWird] ??
          _wirdBookmarkPage ??
          _modeLastPages[_QuranReadingMode.dailyWird] ??
          _currentPage,
      // ملاحظة: نبقي .value للتوافق التام مع Flutter 3.24.5 المستخدم في GitHub Actions (toARGB32 أُضيفت في 3.27).
      colorValue: calmPrimary.value,
    );
  }


  List<_QuranSearchResult> _searchOffline(String query) {
    final all = _offlineAllAyahs;
    if (all == null || all.isEmpty) return const [];
    final q = _normalizeSearchText(query);
    if (q.length < 2) return const [];
    final results = <_QuranSearchResult>[];
    for (final a in all) {
      if (_normalizeSearchText(a.text).contains(q)) {
        results.add(
          _QuranSearchResult(
            surahNumber: a.surahNumber,
            surahName: a.surahName,
            numberInSurah: a.numberInSurah,
            page: a.page,
            text: _cleanAyahText(a),
          ),
        );
        if (results.length >= 60) break;
      }
    }
    return results;
  }


  int _estimatePageForAyah(int surahNumber, int ayahNumber) {
    final s = _surahByNumber(surahNumber);
    final nextStart = surahNumber < 114 ? _surahByNumber(surahNumber + 1).startPage : 604;
    final span = (nextStart - s.startPage).clamp(0, 50);
    if (span == 0 || s.ayahsCount <= 1) return s.startPage;
    final ratio = ((ayahNumber - 1) / s.ayahsCount).clamp(0.0, 0.99);
    return (s.startPage + (ratio * span).floor()).clamp(s.startPage, 604);
  }

}
