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

Map<String, dynamic>? _decodeMadinahLayoutGzip(Uint8List bytes) {
  final List<int> rawBytes = (bytes.length >= 2 && bytes[0] == 0x1F && bytes[1] == 0x8B)
      ? gzip.decode(bytes)
      : bytes;
  final decoded = jsonDecode(utf8.decode(rawBytes));
  return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
}

extension _QuranStorageExt on _QuranScreenState {
  Color _calmThemeAccent(Color raw) {
    final hsl = HSLColor.fromColor(raw);
    final calmerSat = hsl.saturation.clamp(0.0, 0.56);
    final calmerLight = hsl.lightness.clamp(0.28, 0.46);
    return hsl.withSaturation(calmerSat).withLightness(calmerLight).toColor();
  }

  Future<void> _setMushafStyle(_MushafStyle style) async {
    if (_mushafStyle == style) return;
    _applyState(() => _mushafStyle = style);
    await _prefs?.setInt(_prefMushafStyle, style.index);
    HapticFeedback.selectionClick();
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        content: Text(
          'تم التبديل إلى: ${style.label}',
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

  static final RegExp _madinahStripMarksRe =
      RegExp(r'[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]');
  static final RegExp _madinahOnlyWaqfRe =
      RegExp(r'^[\u06D6-\u06ED۞۩]+$');

  String _stripBasmallahFor15Line(_QuranAyah ayah) {
    String text = ayah.text.trim();
    if (ayah.surahNumber != 1 &&
        ayah.surahNumber != 9 &&
        ayah.numberInSurah == 1) {
      final parts = text.split(RegExp(r'\s+'));
      if (parts.length >= 4 &&
          parts[0].replaceAll(_madinahStripMarksRe, '').startsWith('بسم')) {
        text = parts.sublist(4).join(' ');
      }
    }
    if (ayah.surahNumber == 37 && ayah.numberInSurah == 130) {
      text = text.replaceAll('إِلْ يَاسِينَ', 'إِلْ\u200cيَاسِينَ');
    }
    return text;
  }

  Future<void> _tryLoadMadinah15LineLayout() async {
    if (_madinahLayoutReady &&
        _madinahLayoutPages != null &&
        _madinahWordTokens != null) {
      return;
    }
    final allAyahs = _offlineAllAyahs;
    if (allAyahs == null || allAyahs.isEmpty) return;
    if (_madinahLayoutLoadAttempted) return;
    _madinahLayoutLoadAttempted = true;
    try {
      ByteData bd;
      try {
        bd = await rootBundle.load(_madinahLayoutAssetPath);
      } catch (_) {
        bd = await rootBundle.load('assets/quran/madinah_15lines_layout.json');
      }
      final compressed =
          bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
      Map<String, dynamic>? decoded;
      try {
        decoded = await compute(_decodeMadinahLayoutGzip, compressed);
      } catch (_) {
        decoded = _decodeMadinahLayoutGzip(compressed);
      }
      if (decoded == null) {
        _madinahLayoutLoadAttempted = false;
        return;
      }

      final rawStarts = decoded['s'];
      final rawPages = decoded['p'];
      if (rawStarts is! List || rawPages is! List || rawPages.length < 604) {
        _madinahLayoutLoadAttempted = false;
        return;
      }

      final parsedPages = <List<_MadinahLineSpec>>[];
      for (final rawPage in rawPages) {
        final specs = <_MadinahLineSpec>[];
        if (rawPage is List) {
          for (final rawLine in rawPage) {
            if (rawLine is! List || rawLine.length < 2) continue;
            final tag = rawLine[0].toString();
            final centered = (rawLine[1] as num?)?.toInt() == 1;
            if (tag == 'S' && rawLine.length >= 3) {
              specs.add(
                _MadinahLineSpec(
                  type: _MadinahLineType.surahName,
                  isCentered: true,
                  surahNumber: (rawLine[2] as num?)?.toInt() ?? 1,
                ),
              );
            } else if (tag == 'B') {
              specs.add(
                const _MadinahLineSpec(
                  type: _MadinahLineType.basmallah,
                  isCentered: true,
                ),
              );
            } else if (tag == 'A' && rawLine.length >= 4) {
              specs.add(
                _MadinahLineSpec(
                  type: _MadinahLineType.ayah,
                  isCentered: centered,
                  firstWordId: (rawLine[2] as num?)?.toInt() ?? 0,
                  lastWordId: (rawLine[3] as num?)?.toInt() ?? 0,
                ),
              );
            }
          }
        }
        parsedPages.add(specs);
      }

      final bySurah = <int, List<_QuranAyah>>{};
      for (final a in allAyahs) {
        bySurah.putIfAbsent(a.surahNumber, () => <_QuranAyah>[]).add(a);
      }

      final tokenMap = <int, _MadinahWordToken>{};
      for (int s = 1; s <= 114; s++) {
        if (s >= rawStarts.length) break;
        final startId = (rawStarts[s] as num?)?.toInt() ?? 0;
        if (startId <= 0) continue;
        final surahAyahs = bySurah[s];
        if (surahAyahs == null || surahAyahs.isEmpty) continue;
        int pos = startId;
        for (final ayah in surahAyahs) {
          final stripped = _stripBasmallahFor15Line(ayah);
          for (final w in stripped.split(RegExp(r'\s+'))) {
            final clean = w.trim();
            if (clean.isEmpty || _madinahOnlyWaqfRe.hasMatch(clean)) continue;
            tokenMap[pos] = _MadinahWordToken(ayah: ayah, text: clean);
            pos++;
          }
          tokenMap[pos] = _MadinahWordToken(
            ayah: ayah,
            text: _toArabicDigits(ayah.numberInSurah),
            isAyahMarker: true,
          );
          pos++;
          // ضبط فرق كلمة واحدة فقط بين رسم Tanzil ورسم 1421H في ثلاث سور (2:181، 8:8، 13:42)
          if ((s == 2 && ayah.numberInSurah == 181) ||
              (s == 8 && ayah.numberInSurah == 8) ||
              (s == 13 && ayah.numberInSurah == 42)) {
            pos++;
          }
        }
      }

      if (tokenMap.isNotEmpty && parsedPages.length == 604) {
        _madinahLayoutPages = parsedPages;
        _madinahWordTokens = tokenMap;
        _madinahLayoutReady = true;
      }
    } catch (_) {}
  }

  Future<void> _initStateAsync() async {
    final prefs = await SharedPreferences.getInstance();
    await _tryLoadOfflineBundle();
    await _tryLoadMadinah15LineLayout();

    final savedPage = (prefs.getInt(_prefLastPage) ?? 1).clamp(1, _totalPages);
    final bmPage = prefs.getInt(_prefBookmarkPage);
    final bmAyah = prefs.getString(_prefBookmarkAyah);
    final styleIdx = (prefs.getInt(_prefMushafStyle) ?? _MushafStyle.madinah.index)
        .clamp(0, _MushafStyle.values.length - 1);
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

    final pendingFromNotif = NotificationService.consumePendingQuranPage();
    final initialJump = pendingFromNotif ?? widget.jumpToPage;
    final initialPage =
        (initialJump ?? (widget.jumpSeq > 0 ? bmPage : null) ?? savedPage)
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
      _bookmarkPage = bmPage;
      _bookmarkAyahKey = bmAyah;
      _mushafStyle = _MushafStyle.values[styleIdx];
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
    unawaited(_ensurePageLoaded(initialPage));
    if (initialPage + 1 <= _totalPages) unawaited(_ensurePageLoaded(initialPage + 1));
    if (initialPage - 1 >= 1) unawaited(_ensurePageLoaded(initialPage - 1));
    _schedulePageReadDwell(initialPage);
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

  Future<void> _saveBookmark(int page, String? ayahKey) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.setInt(_prefBookmarkPage, page);
    if (ayahKey != null) {
      await prefs.setString(_prefBookmarkAyah, ayahKey);
    } else {
      await prefs.remove(_prefBookmarkAyah);
    }
    if (!mounted) return;
    _applyState(() {
      _bookmarkPage = page;
      _bookmarkAyahKey = ayahKey;
    });
    unawaited(_markPageRead(page));
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        content: Text(
          'تم حفظ علامة المصحف في الصفحة ${_toArabicDigits(page)}',
          style: AppTheme.resolveFontStyle(widget.fontFamily, color: Colors.white),
        ),
      ),
    );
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
      page: _bookmarkPage ?? _currentPage,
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
