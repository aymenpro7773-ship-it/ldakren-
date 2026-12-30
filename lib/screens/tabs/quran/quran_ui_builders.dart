part of '../quran_tab.dart';

// بناء صفحات المصحف، الأسطر، تفاعلات اللمس، وأشرطة التسميع والتشغيل المصغرة

extension _QuranUiBuildersExt on _QuranScreenState {
  void _disposeRecognizersOutsideWindow(int currentPage) {
    if (_ayahRecognizers.length <= 80 &&
        _ayahLongRecognizers.length <= 80 &&
        _wordRecognizers.length <= 240) {
      return;
    }
    if (!_pageMemoryCache.containsKey(currentPage)) return;
    final keepKeys = <String>{};
    for (int p = currentPage - 2; p <= currentPage + 2; p++) {
      final list = _pageMemoryCache[p];
      if (list == null) continue;
      for (final a in list) {
        keepKeys.add(a.key);
      }
    }
    if (keepKeys.isEmpty) return;

    final removeAyah = _ayahRecognizers.keys
        .where((k) => !keepKeys.contains(k))
        .toList(growable: false);
    for (final k in removeAyah) {
      _ayahRecognizers.remove(k)?.dispose();
    }
    final removeLong = _ayahLongRecognizers.keys
        .where((k) => !keepKeys.contains(k))
        .toList(growable: false);
    for (final k in removeLong) {
      _ayahLongRecognizers.remove(k)?.dispose();
    }
    final removeWord = _wordRecognizers.keys.where((k) {
      final sep = k.lastIndexOf(':');
      final ayahKey = sep > 0 ? k.substring(0, sep) : k;
      return !keepKeys.contains(ayahKey);
    }).toList(growable: false);
    for (final k in removeWord) {
      _wordRecognizers.remove(k)?.dispose();
    }
  }

  TapGestureRecognizer _wordTapRecognizerFor(_QuranAyah ayah, int wordIdx) {
    final key = '${ayah.key}:$wordIdx';
    final existing = _wordRecognizers[key];
    if (existing != null) {
      existing.onTap = () => _onWordTapDuringRecite(ayah, wordIdx);
      return existing;
    }
    final rec = TapGestureRecognizer()
      ..onTap = () => _onWordTapDuringRecite(ayah, wordIdx);
    _wordRecognizers[key] = rec;
    return rec;
  }

  void _onWordTapDuringRecite(_QuranAyah ayah, int wordIdx) {
    if (!_isReciteMode) {
      _onAyahSingleTap(ayah);
      return;
    }
    HapticFeedback.selectionClick();
    if (_reciteAyah?.key == ayah.key) {
      final safeIdx = wordIdx.clamp(0, _reciteExpectedWords.isEmpty ? 0 : _reciteExpectedWords.length - 1);
      _cancelReciteRestartTimer();
      _correctionClipTimer?.cancel();
      _reciteUserPaused = false;
      _applyState(() {
        _reciteMatchedCount = safeIdx;
        _reciteMistakeWordIndex = null;
        _reciteMistakeStop = false;
        _reciteCorrectionPlaying = false;
        _reciteRevealedIndices.removeWhere((i) => i >= safeIdx);
        _reciteSlightDiffIndices.removeWhere((i) => i >= safeIdx);
        _speechConsumedTokenCount = 0;
        _speechAyahBaseMatched = safeIdx;
        _utteranceAnchorAyahKey = ayah.key;
        _utteranceAnchorWordIdx = safeIdx;
        _reciteStatusMsg = 'بدأ من الكلمة ${_toArabicDigits(safeIdx + 1)} — اقرأ الآن';
      });
      unawaited(_stopAyahPlayback(updateUi: false));
      unawaited(_beginSpeechListen(isRestart: false));
    } else {
      unawaited(_startRecitingFromAyah(
        ayah,
        resetProgress: true,
        autoStartListen: true,
        keepCompletedSet: true,
        startWordIdx: wordIdx,
      ));
    }
  }

  TapGestureRecognizer _tapRecognizerFor(_QuranAyah ayah) {
    final existing = _ayahRecognizers[ayah.key];
    if (existing != null) {
      existing.onTap = () => _onAyahSingleTap(ayah);
      return existing;
    }
    final rec = TapGestureRecognizer()..onTap = () => _onAyahSingleTap(ayah);
    _ayahRecognizers[ayah.key] = rec;
    return rec;
  }

  LongPressGestureRecognizer _longRecognizerFor(_QuranAyah ayah, Color primary) {
    final existing = _ayahLongRecognizers[ayah.key];
    if (existing != null) {
      existing.onLongPress = () => _openAyahDetailsSheet(ayah, primary);
      return existing;
    }
    final rec = LongPressGestureRecognizer()
      ..onLongPress = () => _openAyahDetailsSheet(ayah, primary);
    _ayahLongRecognizers[ayah.key] = rec;
    return rec;
  }

  void _onAyahSingleTap(_QuranAyah ayah) {
    HapticFeedback.selectionClick();
    _applyState(() {
      if (_selectedAyah?.key == ayah.key) {
        _selectedAyah = null;
      } else {
        _selectedAyah = ayah;
      }
    });
  }


  Widget _sheetTabBtn({
    required String label,
    required IconData icon,
    required bool active,
    required Color primary,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: active ? primary : primary.withOpacity(0.09),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: active ? Colors.white : primary),
              const SizedBox(height: 2),
              Text(
                label,
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 11.5,
                  fontWeight: FontWeight.bold,
                  color: active ? Colors.white : primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // إزالة الرمزين U+06DF و U+06E0 اللذين يرسمان دائرة سوداء ممتلئة ● في خط KFGQPC V30
  String _stripBrokenZeroMarks(String input) {
    return input.replaceAll('\u06DF', '').replaceAll('\u06E0', '');
  }

  /// تنسيق رسمي مطابق لمصحف المدينة المنورة: نص أسود فحمي واضح مع لفظ الجلالة فقط بالأحمر الوقور وبدون أي دوائر سوداء
  List<InlineSpan> _buildOfficialMadinahWordSpans({
    required String rawWord,
    required TextStyle baseStyle,
    required Color? bg,
    GestureRecognizer? recognizer,
    bool darkMode = false,
  }) {
    final cleanWord = _stripBrokenZeroMarks(rawWord);
    if (cleanWord.isEmpty) return const <InlineSpan>[];
    final bool isSacred = _isSacredNameWord(cleanWord);
    return [
      TextSpan(
        text: cleanWord,
        style: baseStyle.copyWith(
          color: isSacred
              ? (darkMode ? const Color(0xFFFCA5A5) : _madinahSacredRed)
              : (darkMode ? const Color(0xFFF1F5F9) : _madinahInk),
          backgroundColor: bg,
        ),
        recognizer: recognizer,
      ),
    ];
  }

  Widget _buildMadinahSurahBanner(_SurahInfo surah, Color primary) {
    final pal = _mushafThemePalette(primary, darkMode: _mushafDarkMode);
    return LayoutBuilder(
      builder: (context, constraints) {
        final double h = constraints.maxHeight.isFinite
            ? constraints.maxHeight.clamp(28.0, 62.0)
            : 40.0;
        final double w = constraints.maxWidth.isFinite ? constraints.maxWidth : 320.0;
        final double wingW = math.min(w * 0.25, h * 3.1).clamp(44.0, 140.0);
        final double medallionCx = math.min(wingW * 0.78, w * 0.22);
        final double mr = math.min(h * 0.40, 17.5);
        final double metaLabelSize = (mr * 0.40).clamp(5.8, 7.6);
        final double metaNumSize = (mr * 0.62).clamp(7.5, 11.5);

        Widget medallionContent(String label, int val) {
          return SizedBox(
            width: mr * 1.9,
            height: mr * 1.9,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      fontFamily: _madinahFontFamily,
                      fontSize: metaLabelSize,
                      color: pal.deep,
                      height: 1.0,
                    ),
                  ),
                  Text(
                    _toArabicDigits(val),
                    style: TextStyle(
                      fontSize: metaNumSize,
                      fontWeight: FontWeight.bold,
                      color: pal.deep,
                      height: 1.05,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return Container(
          margin: const EdgeInsets.symmetric(vertical: 1.0),
          child: CustomPaint(
            painter: _MadinahSurahBannerPainter(
              primary: primary,
              darkMode: _mushafDarkMode,
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: (wingW * 1.02).clamp(52.0, w * 0.30)),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'سُورَةُ ${surah.name}',
                      style: TextStyle(
                        fontFamily: _madinahFontFamily,
                        fontSize: (h * 0.54).clamp(16.0, 28.0),
                        color: pal.deep,
                        height: 1.1,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: medallionCx - mr * 0.95,
                  child: medallionContent('ترتيبها', surah.number),
                ),
                Positioned(
                  left: medallionCx - mr * 0.95,
                  child: medallionContent('آياتها', surah.ayahsCount),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildMadinahLineRow({
    required _MadinahLineSpec spec,
    required Color primary,
    required bool isOpeningPage,
  }) {
    final pal = _mushafThemePalette(primary, darkMode: _mushafDarkMode);
    if (spec.type == _MadinahLineType.surahName) {
      return _buildMadinahSurahBanner(_surahByNumber(spec.surahNumber), primary);
    }
    if (spec.type == _MadinahLineType.basmallah) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final baseSize = (constraints.maxHeight * (isOpeningPage ? 0.58 : 0.68))
              .clamp(16.0, 38.0);
          final baseStyle = TextStyle(
            fontFamily: _madinahFontFamily,
            fontSize: baseSize,
            color: _activeInkColor,
            height: 1.22,
          );
          final bWords = _stripBrokenZeroMarks(_bismillahDisplay).trim().split(RegExp(r'\s+'));
          final bSpans = <InlineSpan>[];
          for (int wi = 0; wi < bWords.length; wi++) {
            bSpans.addAll(
              _buildOfficialMadinahWordSpans(
                rawWord: bWords[wi],
                baseStyle: baseStyle,
                bg: null,
                darkMode: _mushafDarkMode,
              ),
            );
            if (wi < bWords.length - 1) {
              bSpans.add(TextSpan(text: ' ', style: baseStyle));
            }
          }
          return Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text.rich(
                TextSpan(children: bSpans),
                textAlign: TextAlign.center,
                textDirection: TextDirection.rtl,
              ),
            ),
          );
        },
      );
    }

    final tokenMap = _madinahWordTokens;
    if (tokenMap == null || spec.firstWordId <= 0 || spec.lastWordId < spec.firstWordId) {
      return const SizedBox.shrink();
    }

    final tokens = <_MadinahWordToken>[];
    for (int id = spec.firstWordId; id <= spec.lastWordId; id++) {
      final tok = tokenMap[id];
      if (tok != null) tokens.add(tok);
    }
    if (tokens.isEmpty) return const SizedBox.shrink();

    final bool centerLine = isOpeningPage || spec.isCentered;

    return LayoutBuilder(
      builder: (context, constraints) {
        final double lineW = constraints.maxWidth;
        final double lineH = constraints.maxHeight;
        // تكبير تلقائي متناسب مع عرض وارتفاع الهاتف أو الجهاز اللوحي دون قص أو نزول كلمات
        final double fontSize = (lineH * (isOpeningPage ? 0.58 : 0.70))
            .clamp(18.0, 44.0);
        final double markerSize = (fontSize * 0.94).clamp(20.0, 42.0);
        final baseTextStyle = TextStyle(
          fontFamily: _madinahFontFamily,
          fontSize: fontSize,
          color: _activeInkColor,
          height: 1.15,
        );

        final wordWidgets = <Widget>[];
        for (final tok in tokens) {
          final ayah = tok.ayah;
          final savedColorVal = _ayahHighlights[ayah.key];
          final isPlayingThis = _playingAyahKey == ayah.key;
          final isSelected = _selectedAyah?.key == ayah.key;
          final isBookmarkedAyah = _bookmarkAyahKey == ayah.key;
          final isWirdAyah = _wirdBookmarkAyahKey == ayah.key;

          Color? bg;
          if (isPlayingThis && !_reciteCorrectionPlaying) {
            bg = const Color(0xFFE6B84C).withOpacity(0.36);
          } else if (isSelected) {
            bg = const Color(0xFFD9B24C).withOpacity(0.32);
          } else if (savedColorVal != null) {
            bg = Color(savedColorVal);
          } else if (isWirdAyah) {
            bg = const Color(0xFF059669).withOpacity(_mushafDarkMode ? 0.28 : 0.16);
          } else if (isBookmarkedAyah) {
            bg = pal.gold.withOpacity(0.22);
          }

          if (tok.isAyahMarker) {
            wordWidgets.add(
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _onAyahSingleTap(ayah),
                onLongPress: () => _openAyahDetailsSheet(ayah, primary),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: centerLine ? 2.5 : 1.0,
                  ),
                  decoration: bg != null
                      ? BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(4),
                        )
                      : null,
                  child: SizedBox(
                    width: markerSize,
                    height: markerSize,
                    child: CustomPaint(
                      painter: _AyahMarkerPainter(
                        color: isPlayingThis ? const Color(0xFFB45309) : primary,
                        numberText: tok.text,
                        isMadinah: true,
                        darkMode: _mushafDarkMode,
                      ),
                    ),
                  ),
                ),
              ),
            );
          } else {
            wordWidgets.add(
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _onAyahSingleTap(ayah),
                onLongPress: () => _openAyahDetailsSheet(ayah, primary),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: centerLine ? 3.5 : 1.4,
                  ),
                  decoration: bg != null
                      ? BoxDecoration(
                          color: bg,
                          borderRadius: BorderRadius.circular(4),
                        )
                      : null,
                  child: Text.rich(
                    TextSpan(
                      children: _buildOfficialMadinahWordSpans(
                        rawWord: tok.text,
                        baseStyle: baseTextStyle,
                        bg: null,
                        darkMode: _mushafDarkMode,
                      ),
                    ),
                    textDirection: TextDirection.rtl,
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            );
          }
        }

        return SizedBox(
          width: lineW,
          height: lineH,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.center,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: lineW),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Row(
                  mainAxisAlignment: centerLine
                      ? MainAxisAlignment.center
                      : (tokens.length <= 3
                          ? MainAxisAlignment.start
                          : MainAxisAlignment.spaceBetween),
                  mainAxisSize: MainAxisSize.max,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: wordWidgets,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildMadinah15LinesPage(int page, Color primary) {
    final specs = _madinahLayoutPages![page - 1];
    final tokenMap = _madinahWordTokens!;
    final isOpeningPage = page == 1 || page == 2;
    final isBookmarkedHere = _bookmarkPage == page;
    final isWirdBookmarkedHere = _wirdBookmarkPage == page;
    final pal = _mushafThemePalette(primary, darkMode: _mushafDarkMode);

    // تحديد اسم السورة والجزء الفعلي لهذه الصفحة من بيانات 1421H
    int headerSurahNum = _surahForPage(page, _pageMemoryCache[page]).number;
    int juz = _juzForPage(page);
    for (final s in specs) {
      if (s.type == _MadinahLineType.surahName && s.surahNumber >= 1) {
        headerSurahNum = s.surahNumber;
        break;
      }
      if (s.type == _MadinahLineType.ayah && s.firstWordId > 0) {
        final firstTok = tokenMap[s.firstWordId];
        if (firstTok != null) {
          headerSurahNum = firstTok.ayah.surahNumber;
          juz = firstTok.ayah.juz;
          break;
        }
      }
    }
    final headerSurah = _surahByNumber(headerSurahNum);
    for (final s in specs) {
      if (s.type == _MadinahLineType.ayah && s.firstWordId > 0) {
        final firstTok = tokenMap[s.firstWordId];
        if (firstTok != null) {
          juz = firstTok.ayah.juz;
          break;
        }
      }
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => _applyState(() => _showChrome = !_showChrome),
      child: Container(
        color: pal.paper,
        child: LayoutBuilder(
          builder: (context, outerConstraints) {
            final double band = isOpeningPage
                ? (outerConstraints.maxWidth * 0.040).clamp(14.0, 20.0)
                : (outerConstraints.maxWidth * 0.030).clamp(10.0, 15.0);
            final double inset = band + 5.0;

            return Stack(
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(3, 3, 3, 3),
                    child: CustomPaint(
                      painter: _MadinahClassicFramePainter(
                        primary: primary,
                        isOpeningPage: isOpeningPage,
                        darkMode: _mushafDarkMode,
                      ),
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(
                          isOpeningPage ? inset + 12 : inset,
                          inset - 1,
                          isOpeningPage ? inset + 12 : inset,
                          inset - 2,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // ترويسة المصحف المزخرفة: اسم السورة يميناً • رقم الصفحة بالوسط (اضغط لتسجيل الختمة) • الجزء يساراً
                            Padding(
                              padding: const EdgeInsets.fromLTRB(2, 0, 2, 3),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: pal.ivory,
                                          borderRadius: BorderRadius.circular(5),
                                          border: Border.all(
                                            color: pal.gold,
                                            width: 1.0,
                                          ),
                                        ),
                                        child: Text(
                                          'سورة ${headerSurah.name}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: _madinahFontFamily,
                                            fontSize: 13.0,
                                            color: pal.deep,
                                            height: 1.15,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  GestureDetector(
                                    onTap: () => unawaited(_togglePageRead(page)),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 11,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: _pagesReadSet.contains(page)
                                            ? const Color(0xFF10B981).withOpacity(0.16)
                                            : pal.goldLight.withOpacity(0.32),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(
                                          color: _pagesReadSet.contains(page)
                                              ? const Color(0xFF059669)
                                              : pal.deep,
                                          width: 1.05,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (_pagesReadSet.contains(page)) ...[
                                            const Icon(
                                              Icons.check_rounded,
                                              size: 12,
                                              color: Color(0xFF047857),
                                            ),
                                            const SizedBox(width: 2),
                                          ],
                                          Text(
                                            _toArabicDigits(page),
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.bold,
                                              color: pal.deep,
                                              height: 1.1,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Align(
                                      alignment: Alignment.centerLeft,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: pal.ivory,
                                          borderRadius: BorderRadius.circular(5),
                                          border: Border.all(
                                            color: pal.gold,
                                            width: 1.0,
                                          ),
                                        ),
                                        child: Text(
                                          'الجزء ${_toArabicDigits(juz)}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontFamily: _madinahFontFamily,
                                            fontSize: 13.0,
                                            color: pal.deep,
                                            height: 1.15,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Divider(
                              height: 1,
                              thickness: 0.9,
                              color: pal.gold.withOpacity(0.75),
                            ),
                            // محتوى الصفحة: 15 صفاً ثابتاً بتشكيل وتلوين تجويدي (صفحتا الفاتحة وأول البقرة متوسطتان داخل الإطار)
                            Expanded(
                              child: isOpeningPage
                                  ? Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 26,
                                      ),
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          for (final spec in specs)
                                            Flexible(
                                              flex: spec.type == _MadinahLineType.surahName ? 13 : 10,
                                              child: Padding(
                                                padding: const EdgeInsets.symmetric(vertical: 2),
                                                child: _buildMadinahLineRow(
                                                  spec: spec,
                                                  primary: primary,
                                                  isOpeningPage: true,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    )
                                  : Padding(
                                      padding: EdgeInsets.only(
                                        left: (isBookmarkedHere || isWirdBookmarkedHere) ? 20 : 0,
                                        top: 3,
                                        bottom: 2,
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          for (int i = 0; i < specs.length; i++)
                                            Expanded(
                                              child: _buildMadinahLineRow(
                                                spec: specs[i],
                                                primary: primary,
                                                isOpeningPage: false,
                                              ),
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
                ..._buildModeCornerBadges(page, primary, bmKeyPrefix: 'bm_drop'),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildOfficialDownloadCard(int page, Color primary) {
    final pal = _mushafThemePalette(primary, darkMode: _mushafDarkMode);
    final int done = _officialPagesDownloadedCount.clamp(0, _totalPages);
    final double progress = (_totalPages > 0 ? done / _totalPages : 0.0).clamp(0.0, 1.0);
    final bool paused = _officialPagesOfflinePaused;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 330),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
          decoration: BoxDecoration(
            color: pal.ivory,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: pal.gold.withOpacity(0.85), width: 1.2),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.08),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: primary.withOpacity(0.11),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  paused ? Icons.wifi_off_rounded : Icons.cloud_download_rounded,
                  color: paused ? const Color(0xFFB45309) : primary,
                  size: 25,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                paused
                    ? 'تعذّر إكمال التحميل الآن'
                    : 'تحميل المصحف المصوّر لمرة واحدة',
                textAlign: TextAlign.center,
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 14.5,
                  fontWeight: FontWeight.bold,
                  color: _activeInkColor,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                paused
                    ? 'تحقق من اتصال الإنترنت ثم أعد المحاولة، أو تابع القراءة من مصحف المدينة.'
                    : 'يتم تنزيل الصفحات الملونة المزخرفة بحجم مضغوط (~٤٣ ميجا فقط) لمرة واحدة وتعمل بعدها بدون إنترنت، وتظهر كل صفحة تفتحها فوراً.',
                textAlign: TextAlign.center,
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 11.8,
                  color: const Color(0xFF475569),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: done > 0 ? progress : null,
                  minHeight: 7,
                  backgroundColor: primary.withOpacity(0.12),
                  valueColor: AlwaysStoppedAnimation<Color>(primary),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${_toArabicDigits(done)} / ${_toArabicDigits(_totalPages)} صفحة',
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 12.2,
                  fontWeight: FontWeight.bold,
                  color: primary,
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (paused)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        unawaited(
                          _startOfficialPagesBackgroundDownload(
                            priorityPage: page,
                            userTriggered: true,
                          ),
                        );
                        _applyState(() {});
                      },
                      icon: const Icon(Icons.refresh_rounded, size: 17),
                      label: Text(
                        'إعادة المحاولة',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 12.0,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: primary,
                      side: BorderSide(color: primary.withOpacity(0.45)),
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => unawaited(_setMushafStyle(_MushafStyle.madinah)),
                    icon: const Icon(Icons.menu_book_rounded, size: 16),
                    label: Text(
                      'مصحف المدينة',
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontSize: 11.8,
                        fontWeight: FontWeight.w600,
                        color: primary,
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

  void _openOfficialPageAyahsSheet(int page, Color primary) {
    HapticFeedback.selectionClick();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF172126) : const Color(0xFFFFFDF8);
    final cardBg = isDark ? const Color(0xFF1F2D34) : Colors.white;
    final textColor = isDark ? const Color(0xFFEAF2F4) : const Color(0xFF1E293B);
    final subColor = isDark ? const Color(0xFFA7BCC4) : const Color(0xFF64748B);
    final bool hadPage = _pageMemoryCache.containsKey(page);
    if (!hadPage) {
      unawaited(_ensurePageLoaded(page));
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final ayahs = _pageMemoryCache[page];
            final surahInfo = _surahForPage(page, ayahs);
            final juz = _juzForPage(page);
            final isRead = _pagesReadSet.contains(page);

            if (ayahs == null) {
              Future.delayed(const Duration(milliseconds: 220), () {
                if (sheetCtx.mounted) setSheetState(() {});
              });
            }

            return Directionality(
              textDirection: TextDirection.rtl,
              child: SafeArea(
                child: SizedBox(
                  height: MediaQuery.of(ctx).size.height * 0.72,
                  child: Column(
                    children: [
                      const SizedBox(height: 8),
                      Container(
                        width: 42,
                        height: 4,
                        decoration: BoxDecoration(
                          color: primary.withOpacity(0.28),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'آيات الصفحة ${_toArabicDigits(page)} • سورة ${surahInfo.name}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.bold,
                                      color: textColor,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'الجزء ${_toArabicDigits(juz)} • اضغط مطوّلاً على أي آية للتفسير والتمييز والتسميع',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 11.2,
                                      color: subColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () {
                                unawaited(_togglePageRead(page).then((_) {
                                  if (sheetCtx.mounted) setSheetState(() {});
                                }));
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                decoration: BoxDecoration(
                                  color: isRead
                                      ? const Color(0xFF10B981).withOpacity(0.16)
                                      : primary.withOpacity(0.10),
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: isRead
                                        ? const Color(0xFF059669)
                                        : primary.withOpacity(0.35),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      isRead
                                          ? Icons.check_circle_rounded
                                          : Icons.check_circle_outline_rounded,
                                      size: 16,
                                      color: isRead ? const Color(0xFF059669) : primary,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      isRead ? 'مقروءة' : 'ختم',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 11.2,
                                        fontWeight: FontWeight.bold,
                                        color: isRead ? const Color(0xFF059669) : primary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 1, color: primary.withOpacity(0.14)),
                      Expanded(
                        child: ayahs == null
                            ? Center(child: CircularProgressIndicator(color: primary, strokeWidth: 2.2))
                            : ListView.separated(
                                padding: const EdgeInsets.fromLTRB(14, 10, 14, 18),
                                itemCount: ayahs.length,
                                separatorBuilder: (_, __) => const SizedBox(height: 8),
                                itemBuilder: (_, idx) {
                                  final ayah = ayahs[idx];
                                  final cleanText = _cleanAyahText(ayah);
                                  final highlightVal = _ayahHighlights[ayah.key];
                                  final isBookmarked = _bookmarkAyahKey == ayah.key;
                                  final isPlaying = _playingAyahKey == ayah.key && _isAyahPlaying;
                                  final isSelected = _selectedAyah?.key == ayah.key;
                                  final ayahWords = _stripBrokenZeroMarks(cleanText)
                                      .trim()
                                      .split(RegExp(r'\s+'))
                                      .where((w) => w.isNotEmpty)
                                      .toList(growable: false);
                                  final baseStyle = TextStyle(
                                    fontFamily: _madinahFontFamily,
                                    fontSize: 19.5,
                                    height: 1.7,
                                    color: isDark ? const Color(0xFFF8FAFC) : _madinahInk,
                                  );
                                  final spans = <InlineSpan>[];
                                  for (int wi = 0; wi < ayahWords.length; wi++) {
                                    if (isDark) {
                                      spans.add(
                                        TextSpan(
                                          text: ayahWords[wi],
                                          style: baseStyle.copyWith(
                                            color: _isSacredNameWord(ayahWords[wi])
                                                ? const Color(0xFFFCA5A5)
                                                : const Color(0xFFF8FAFC),
                                          ),
                                        ),
                                      );
                                    } else {
                                      spans.addAll(
                                        _buildOfficialMadinahWordSpans(
                                          rawWord: ayahWords[wi],
                                          baseStyle: baseStyle,
                                          bg: null,
                                        ),
                                      );
                                    }
                                    if (wi < ayahWords.length - 1) {
                                      spans.add(TextSpan(text: ' ', style: baseStyle));
                                    }
                                  }

                                  return InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () {
                                      Navigator.pop(sheetCtx);
                                      _applyState(() => _selectedAyah = ayah);
                                    },
                                    onLongPress: () {
                                      Navigator.pop(sheetCtx);
                                      _openAyahDetailsSheet(ayah, primary);
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
                                      decoration: BoxDecoration(
                                        color: highlightVal != null
                                            ? Color(highlightVal).withOpacity(isDark ? 0.24 : 0.45)
                                            : (isSelected
                                                ? primary.withOpacity(0.10)
                                                : cardBg),
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: isPlaying
                                              ? const Color(0xFFD97706)
                                              : (isSelected
                                                  ? primary
                                                  : primary.withOpacity(0.16)),
                                          width: isPlaying || isSelected ? 1.4 : 0.9,
                                        ),
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.stretch,
                                        children: [
                                          Row(
                                            children: [
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: primary.withOpacity(0.11),
                                                  borderRadius: BorderRadius.circular(99),
                                                ),
                                                child: Text(
                                                  '${_surahByNumber(ayah.surahNumber).name} • ${_toArabicDigits(ayah.numberInSurah)}',
                                                  style: AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 10.8,
                                                    fontWeight: FontWeight.bold,
                                                    color: primary,
                                                  ),
                                                ),
                                              ),
                                              if (isBookmarked) ...[
                                                const SizedBox(width: 6),
                                                Icon(
                                                  Icons.bookmark_rounded,
                                                  size: 16,
                                                  color: primary,
                                                ),
                                              ],
                                              const Spacer(),
                                              IconButton(
                                                tooltip: isPlaying ? 'إيقاف' : 'استماع',
                                                visualDensity: VisualDensity.compact,
                                                padding: EdgeInsets.zero,
                                                constraints: const BoxConstraints(
                                                  minWidth: 32,
                                                  minHeight: 32,
                                                ),
                                                icon: Icon(
                                                  isPlaying
                                                      ? Icons.pause_circle_filled_rounded
                                                      : Icons.play_circle_outline_rounded,
                                                  size: 20,
                                                  color: isPlaying
                                                      ? const Color(0xFFD97706)
                                                      : primary,
                                                ),
                                                onPressed: () {
                                                  if (isPlaying) {
                                                    unawaited(_toggleAyahPauseResume());
                                                  } else {
                                                    unawaited(_playAyah(ayah));
                                                  }
                                                  if (sheetCtx.mounted) setSheetState(() {});
                                                },
                                              ),
                                              IconButton(
                                                tooltip: 'تفسير وأدوات الآية',
                                                visualDensity: VisualDensity.compact,
                                                padding: EdgeInsets.zero,
                                                constraints: const BoxConstraints(
                                                  minWidth: 32,
                                                  minHeight: 32,
                                                ),
                                                icon: Icon(
                                                  Icons.menu_book_rounded,
                                                  size: 18,
                                                  color: primary,
                                                ),
                                                onPressed: () {
                                                  Navigator.pop(sheetCtx);
                                                  _openAyahDetailsSheet(ayah, primary);
                                                },
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text.rich(
                                            TextSpan(children: spans),
                                            textDirection: TextDirection.rtl,
                                            textAlign: TextAlign.right,
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildOfficialImageMushafPage(
    int page,
    Color primary, {
    bool isVerticalFlow = false,
  }) {
    final file = _officialPageFileSync(page);
    final bool isCached =
        _officialPagesCached.contains(page) && file != null && file.existsSync();
    final bool isReadHere = _pagesReadSet.contains(page);

    if (!isCached &&
        !_officialPagesInFlight.contains(page) &&
        !_officialPagesOfflinePaused) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_startOfficialPagesBackgroundDownload(priorityPage: page));
      });
    }

    const ColorFilter darkInvertMatrix = ColorFilter.matrix(<double>[
      -0.88, 0, 0, 0, 232,
      0, -0.88, 0, 0, 232,
      0, 0, -0.86, 0, 228,
      0, 0, 0, 1, 0,
    ]);

    final Widget imageWidget = isCached
        ? Image.file(
            file,
            fit: BoxFit.contain,
            gaplessPlayback: true,
            filterQuality: FilterQuality.medium,
            errorBuilder: (_, __, ___) {
              _officialPagesCached.remove(page);
              _officialPagesDownloadedCount = _officialPagesCached.length;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!mounted) return;
                unawaited(
                  _downloadSingleOfficialPage(page).then((ok) {
                    if (ok && mounted) _applyState(() {});
                  }),
                );
              });
              return _buildOfficialDownloadCard(page, primary);
            },
          )
        : const SizedBox.shrink();

    final Widget framedContent = isCached
        ? _OfficialZoomablePageView(
            page: page,
            primary: primary,
            showControls: _showChrome && !isVerticalFlow,
            controlsBottomOffset: _selectedAyah != null ? 74.0 : 10.0,
            child: Center(
              child: _mushafDarkMode
                  ? ColorFiltered(
                      colorFilter: darkInvertMatrix,
                      child: imageWidget,
                    )
                  : imageWidget,
            ),
          )
        : _buildOfficialDownloadCard(page, primary);

    final Widget pageStack = Stack(
      children: [
        Positioned.fill(
          child: framedContent,
        ),
        ..._buildModeCornerBadges(page, primary, bmKeyPrefix: 'bm_drop_img'),
        if (isCached && !isVerticalFlow && _showChrome)
          Positioned(
            bottom: _selectedAyah != null ? 74 : 10,
            right: 10,
            child: Material(
              color: primary.withOpacity(0.92),
              borderRadius: BorderRadius.circular(99),
              elevation: 3,
              child: InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: () => _openOfficialPageAyahsSheet(page, primary),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.menu_book_rounded, size: 15, color: Colors.white),
                      const SizedBox(width: 5),
                      Text(
                        'آيات الصفحة',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 11.2,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (isCached && !isVerticalFlow && _showChrome)
          Positioned(
            bottom: _selectedAyah != null ? 74 : 10,
            left: 10,
            child: Material(
              color: isReadHere
                  ? const Color(0xFF059669).withOpacity(0.92)
                  : Colors.black.withOpacity(0.62),
              borderRadius: BorderRadius.circular(99),
              elevation: 2,
              child: InkWell(
                borderRadius: BorderRadius.circular(99),
                onTap: () => unawaited(_togglePageRead(page)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isReadHere ? Icons.check_rounded : Icons.check_circle_outline_rounded,
                        size: 14,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _toArabicDigits(page),
                        style: const TextStyle(
                          fontSize: 11.4,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                          height: 1.0,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (isCached &&
            !isVerticalFlow &&
            !_officialPagesAllDone &&
            _officialPagesDownloadedCount < _totalPages)
          Positioned(
            top: _showChrome ? 62 : 8,
            left: 0,
            right: 0,
            child: Center(
              child: GestureDetector(
                onTap: _officialPagesOfflinePaused
                    ? () {
                        unawaited(
                          _startOfficialPagesBackgroundDownload(
                            priorityPage: page,
                            userTriggered: true,
                          ),
                        );
                        _applyState(() {});
                      }
                    : null,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _officialPagesOfflinePaused
                        ? const Color(0xFFB45309).withOpacity(0.90)
                        : Colors.black.withOpacity(0.62),
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _officialPagesOfflinePaused
                            ? Icons.refresh_rounded
                            : Icons.download_rounded,
                        size: 12.5,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        _officialPagesOfflinePaused
                            ? 'توقف التحميل (${_toArabicDigits(_officialPagesDownloadedCount)}/${_toArabicDigits(_totalPages)}) • أعد المحاولة'
                            : 'تحميل الصفحات ${_toArabicDigits(_officialPagesDownloadedCount)}/${_toArabicDigits(_totalPages)}',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 10.2,
                          fontWeight: FontWeight.w600,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );

    if (isVerticalFlow) {
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => _applyState(() => _showChrome = !_showChrome),
        onLongPress: () => _openOfficialPageAyahsSheet(page, primary),
        child: Container(
          color: _activePaperColor,
          margin: const EdgeInsets.only(bottom: 10),
          child: AspectRatio(
            aspectRatio: 0.665,
            child: pageStack,
          ),
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => _applyState(() => _showChrome = !_showChrome),
      onLongPress: () => _openOfficialPageAyahsSheet(page, primary),
      child: Container(
        color: _activePaperColor,
        child: pageStack,
      ),
    );
  }

  Widget _buildMushafPage(int page, Color primary, {bool isVerticalFlow = false}) {
    if (_isOfficialPages) {
      return _buildOfficialImageMushafPage(
        page,
        primary,
        isVerticalFlow: isVerticalFlow,
      );
    }
    if (_isMadinah && !_madinahLayoutReady && _offlineAllAyahs != null && _offlineAllAyahs!.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_madinahLayoutReady) {
          _tryLoadMadinah15LineLayout().then((_) {
            if (mounted && _madinahLayoutReady) _applyState(() {});
          });
        }
      });
    }
    if (_isMadinah &&
        !isVerticalFlow &&
        _madinahLayoutReady &&
        _madinahLayoutPages != null &&
        _madinahWordTokens != null &&
        page >= 1 &&
        page <= _madinahLayoutPages!.length) {
      return _buildMadinah15LinesPage(page, primary);
    }
    final ayahs = _pageMemoryCache[page];
    final error = _pageErrors[page];
    final surahInfo = _surahForPage(page, ayahs);
    final juz = _juzForPage(page);
    final isBookmarkedHere = _bookmarkPage == page;
    final isWirdBookmarkedHere = _wirdBookmarkPage == page;
    final paperColor = _activePaperColor;
    final inkColor = _activeInkColor;
    final pal = _mushafThemePalette(primary, darkMode: _mushafDarkMode);
    final frameOuter = _isMadinah ? pal.deep : (_mushafDarkMode ? pal.deep : primary);
    final frameInner = _isMadinah
        ? pal.gold
        : (Color.lerp(primary, const Color(0xFFB59449), 0.52) ??
            const Color(0xFFB59449));

    final Widget frameChild = Padding(
      padding: const EdgeInsets.fromLTRB(3, 3, 3, 3),
      child: CustomPaint(
        painter: _isMadinah
            ? _MadinahClassicFramePainter(
                primary: primary,
                isOpeningPage: false,
                darkMode: _mushafDarkMode,
              )
            : _MushafPageFramePainter(
                outerColor: frameOuter,
                innerColor: frameInner,
                dotColor: frameInner,
              ),
        child: Padding(
          padding: _isMadinah
              ? const EdgeInsets.fromLTRB(26, 26, 26, 24)
              : const EdgeInsets.fromLTRB(10, 10, 10, 10),
          child: Column(
            mainAxisSize: isVerticalFlow ? MainAxisSize.min : MainAxisSize.max,
            children: [
                        // شريط علوي أنيق داخل الإطار: اسم السورة والجزء متناغمان مع لون السمة
                        Padding(
                          padding: const EdgeInsets.fromLTRB(6, 2, 6, 5),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Flexible(
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: _isMadinah
                                        ? pal.ivory
                                        : frameOuter.withOpacity(0.06),
                                    borderRadius: BorderRadius.circular(_isMadinah ? 5 : 99),
                                    border: Border.all(
                                      color: _isMadinah
                                          ? pal.gold
                                          : frameOuter.withOpacity(0.55),
                                      width: 1.0,
                                    ),
                                  ),
                                  child: Text(
                                    'سورة ${surahInfo.name}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.amiri(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.bold,
                                      color: _isMadinah
                                          ? pal.deep
                                          : frameOuter,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: _isMadinah
                                      ? pal.ivory
                                      : frameOuter.withOpacity(0.06),
                                  borderRadius: BorderRadius.circular(_isMadinah ? 5 : 99),
                                  border: Border.all(
                                    color: _isMadinah
                                        ? pal.gold
                                        : frameOuter.withOpacity(0.55),
                                    width: 1.0,
                                  ),
                                ),
                                child: Text(
                                  'الجزء ${_toArabicDigits(juz)}',
                                  style: GoogleFonts.amiri(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.bold,
                                    color: _isMadinah
                                        ? pal.deep
                                        : frameOuter,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Divider(
                          height: 1,
                          thickness: 0.75,
                          indent: 6,
                          endIndent: 6,
                          color: frameInner.withOpacity(0.45),
                        ),
                      if (isVerticalFlow)
                        Builder(
                          builder: (_) {
                            if (ayahs == null && error != null) {
                              return Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.wifi_off_rounded,
                                      size: 38,
                                      color: primary.withOpacity(0.6),
                                    ),
                                    const SizedBox(height: 8),
                                    Text(
                                      error,
                                      textAlign: TextAlign.center,
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 13.0,
                                        color: const Color(0xFF475569),
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    ElevatedButton.icon(
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: primary,
                                        foregroundColor: Colors.white,
                                      ),
                                      onPressed: () =>
                                          _ensurePageLoaded(page, forceRetry: true),
                                      icon: const Icon(Icons.refresh_rounded),
                                      label: const Text('إعادة المحاولة'),
                                    ),
                                  ],
                                ),
                              );
                            }
                            if (ayahs == null) {
                              return SizedBox(
                                height: 260,
                                child: Center(
                                  child: CircularProgressIndicator(
                                    color: primary,
                                    strokeWidth: 2.2,
                                  ),
                                ),
                              );
                            }
                            final groups = <List<_QuranAyah>>[];
                            for (final a in ayahs) {
                              if (groups.isEmpty ||
                                  groups.last.last.surahNumber != a.surahNumber) {
                                groups.add(<_QuranAyah>[a]);
                              } else {
                                groups.last.add(a);
                              }
                            }
                            final isShortCenterPage = page == 1 || page == 2;
                            return Padding(
                              padding: EdgeInsets.fromLTRB(
                                (isBookmarkedHere || isWirdBookmarkedHere) ? 32 : 10,
                                8,
                                10,
                                16,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: isShortCenterPage
                                    ? MainAxisAlignment.center
                                    : MainAxisAlignment.start,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final group in groups) ...[
                                    if (group.first.numberInSurah == 1) ...[
                                      _buildSurahBanner(
                                        _surahByNumber(group.first.surahNumber),
                                        frameOuter,
                                        frameInner,
                                      ),
                                      if (group.first.surahNumber != 1 &&
                                          group.first.surahNumber != 9)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 6, bottom: 4),
                                          child: Text(
                                            _bismillahDisplay,
                                            textAlign: TextAlign.center,
                                            style: _mushafTextStyle(
                                              size: (_fontSize * 0.96).clamp(18.0, 34.0),
                                              fontWeight: _isMadinah
                                                  ? FontWeight.normal
                                                  : FontWeight.w600,
                                              color: inkColor,
                                              height: 1.5,
                                            ),
                                          ),
                                        ),
                                    ],
                                    Builder(
                                      builder: (_) {
                                        final sInfo = _surahByNumber(group.first.surahNumber);
                                        final bool isEndsHere =
                                            group.last.numberInSurah == sInfo.ayahsCount;
                                        final bool isWholeShortGroup =
                                            isShortCenterPage ||
                                            group.length == 1 ||
                                            (isEndsHere &&
                                                group.first.numberInSurah == 1 &&
                                                sInfo.ayahsCount <= 7);
                                        return Padding(
                                          padding: const EdgeInsets.only(top: 4),
                                          child: RichText(
                                            textAlign: isWholeShortGroup
                                                ? TextAlign.center
                                                : TextAlign.justify,
                                            textDirection: TextDirection.rtl,
                                            text: TextSpan(
                                              style: _mushafTextStyle(
                                                size: _fontSize,
                                                color: inkColor,
                                                height: 1.92,
                                              ),
                                              children: _buildAyahSpans(
                                                group,
                                                primary,
                                                pageAyahs: ayahs,
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                ],
                              ),
                            );
                          },
                        )
                      else
                      Expanded(
                        child: Builder(
                          builder: (_) {
                            if (ayahs == null && error != null) {
                              return Center(
                                child: Padding(
                                  padding: const EdgeInsets.all(24),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.wifi_off_rounded,
                                        size: 42,
                                        color: primary.withOpacity(0.6),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        error,
                                        textAlign: TextAlign.center,
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 13.5,
                                          color: const Color(0xFF475569),
                                        ),
                                      ),
                                      const SizedBox(height: 12),
                                      ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: primary,
                                          foregroundColor: Colors.white,
                                        ),
                                        onPressed: () =>
                                            _ensurePageLoaded(page, forceRetry: true),
                                        icon: const Icon(Icons.refresh_rounded),
                                        label: const Text('إعادة المحاولة'),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }

                            if (ayahs == null) {
                              return Center(
                                child: CircularProgressIndicator(
                                  color: primary,
                                  strokeWidth: 2.4,
                                ),
                              );
                            }

                            final groups = <List<_QuranAyah>>[];
                            for (final a in ayahs) {
                              if (groups.isEmpty ||
                                  groups.last.last.surahNumber != a.surahNumber) {
                                groups.add(<_QuranAyah>[a]);
                              } else {
                                groups.last.add(a);
                              }
                            }

                            final isShortCenterPage = page == 1 || page == 2;
                            return SingleChildScrollView(
                              controller: _scrollControllerForPage(page),
                              physics: _isPinching
                                  ? const NeverScrollableScrollPhysics()
                                  : null,
                              padding: EdgeInsets.fromLTRB(
                                (isBookmarkedHere || isWirdBookmarkedHere) ? 32 : 10,
                                8,
                                10,
                                28,
                              ),
                              child: Column(
                                mainAxisAlignment: isShortCenterPage
                                    ? MainAxisAlignment.center
                                    : MainAxisAlignment.start,
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  for (final group in groups) ...[
                                    if (group.first.numberInSurah == 1) ...[
                                      _buildSurahBanner(
                                        _surahByNumber(group.first.surahNumber),
                                        frameOuter,
                                        frameInner,
                                      ),
                                      if (group.first.surahNumber != 1 &&
                                          group.first.surahNumber != 9)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 6, bottom: 4),
                                          child: Text(
                                            _bismillahDisplay,
                                            textAlign: TextAlign.center,
                                            style: _mushafTextStyle(
                                              size: (_fontSize * 0.96).clamp(18.0, 34.0),
                                              fontWeight: _isMadinah
                                                  ? FontWeight.normal
                                                  : FontWeight.w600,
                                              color: inkColor,
                                              height: 1.5,
                                            ),
                                          ),
                                        ),
                                    ],
                                    Builder(
                                      builder: (_) {
                                        final sInfo = _surahByNumber(group.first.surahNumber);
                                        final bool isEndsHere =
                                            group.last.numberInSurah == sInfo.ayahsCount;
                                        final bool isWholeShortGroup =
                                            isShortCenterPage ||
                                            group.length == 1 ||
                                            (isEndsHere &&
                                                group.first.numberInSurah == 1 &&
                                                sInfo.ayahsCount <= 7);
                                        return Padding(
                                          padding: const EdgeInsets.only(top: 4),
                                          child: RichText(
                                            textAlign: isWholeShortGroup
                                                ? TextAlign.center
                                                : TextAlign.justify,
                                            textDirection: TextDirection.rtl,
                                            text: TextSpan(
                                              style: _mushafTextStyle(
                                                size: _fontSize,
                                                color: inkColor,
                                                height: 1.92,
                                              ),
                                              children: _buildAyahSpans(
                                                group,
                                                primary,
                                                pageAyahs: ayahs,
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      // رقم الصفحة أسفل المصحف بمنتصف الإطار
                      Padding(
                        padding: const EdgeInsets.only(top: 2, bottom: 3),
                        child: GestureDetector(
                          onTap: () => unawaited(_togglePageRead(page)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: _pagesReadSet.contains(page)
                                  ? const Color(0xFF10B981).withOpacity(0.14)
                                  : (_isMadinah
                                      ? const Color(0xFFF1F5F9)
                                      : frameOuter.withOpacity(0.08)),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _pagesReadSet.contains(page)
                                    ? const Color(0xFF10B981).withOpacity(0.55)
                                    : frameInner.withOpacity(0.55),
                                width: 0.9,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (_pagesReadSet.contains(page)) ...[
                                  const Icon(
                                    Icons.check_rounded,
                                    size: 12,
                                    color: Color(0xFF047857),
                                  ),
                                  const SizedBox(width: 3),
                                ],
                                Text(
                                  _toArabicDigits(page),
                                  style: GoogleFonts.amiri(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.bold,
                                    color: inkColor,
                                    height: 1.1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
            ],
          ),
        ),
      ),
    );

    if (isVerticalFlow) {
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: () => _applyState(() => _showChrome = !_showChrome),
        child: Container(
          color: paperColor,
          margin: const EdgeInsets.only(bottom: 10),
          child: frameChild,
        ),
      );
    }

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => _applyState(() => _showChrome = !_showChrome),
      child: Container(
        color: paperColor,
        child: Stack(
          children: [
            Positioned.fill(child: frameChild),
            ..._buildModeCornerBadges(page, primary, bmKeyPrefix: 'bm_drop_cls'),
          ],
        ),
      ),
    );
  }

  Widget _buildIdealReaderVerticalMushaf(Color primary) {
    final int basePage = _idealReaderStartPage.clamp(1, _totalPages);
    final int itemCount = (_totalPages - basePage + 1).clamp(1, _totalPages);
    final ScrollController ctrl = _ensureIdealReaderListController();

    return Container(
      color: _activePaperColor,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n is ScrollUpdateNotification && n.metrics.viewportDimension > 0) {
            final double approxHeight = (n.metrics.viewportDimension * 0.96).clamp(480.0, 1400.0);
            final int estDelta = (n.metrics.pixels / approxHeight).floor();
            final int estPage = (basePage + estDelta).clamp(basePage, _totalPages);
            if (estPage != _currentPage) {
              _applyState(() => _currentPage = estPage);
            }
            if (estPage + 1 <= _totalPages && !_pageMemoryCache.containsKey(estPage + 1)) {
              unawaited(_ensurePageLoaded(estPage + 1));
            }
            if (estPage + 2 <= _totalPages && !_pageMemoryCache.containsKey(estPage + 2)) {
              unawaited(_ensurePageLoaded(estPage + 2));
            }
          }
          return false;
        },
        child: ListView.builder(
          controller: ctrl,
          padding: const EdgeInsets.only(top: 6, bottom: 120),
          itemCount: itemCount,
          itemBuilder: (ctx, idx) {
            final int page = basePage + idx;
            if (!_pageMemoryCache.containsKey(page) && _pageErrors[page] == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) unawaited(_ensurePageLoaded(page));
              });
            }
            if (page + 1 <= _totalPages && !_pageMemoryCache.containsKey(page + 1)) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) unawaited(_ensurePageLoaded(page + 1));
              });
            }
            return _buildMushafPage(page, primary, isVerticalFlow: true);
          },
        ),
      ),
    );
  }

  List<InlineSpan> _buildAyahSpans(
    List<_QuranAyah> group,
    Color primary, {
    List<_QuranAyah>? pageAyahs,
  }) {
    final spans = <InlineSpan>[];
    final refList = pageAyahs ?? group;
    final int pageAyahCount = refList.length;

    for (final ayah in group) {
      final cleanText = _cleanAyahText(ayah);
      final savedColorVal = _ayahHighlights[ayah.key];
      final isRecitingThis = _isReciteMode && _reciteAyah?.key == ayah.key;
      final isReciteDone = _isReciteMode && _reciteCompletedKeys.contains(ayah.key);
      final isPlayingThis = _playingAyahKey == ayah.key;
      final isSelected = _selectedAyah?.key == ayah.key;
      final isBookmarkedAyah = _bookmarkAyahKey == ayah.key;
      final int ayahIdxOnPage = refList.indexWhere((a) => a.key == ayah.key);

      final bool applyOtherAyahMask = _isReciteMode &&
          _reciteScopeMode != _ReciteScopeMode.guidedFollow &&
          !isRecitingThis &&
          !isReciteDone &&
          (_reciteHideMode == _ReciteHideMode.firstWordOnly ||
              _reciteHideMode == _ReciteHideMode.firstTwoWords ||
              _reciteHideMode == _ReciteHideMode.halfAyah ||
              _reciteHideMode == _ReciteHideMode.halfPage ||
              _reciteHideMode == _ReciteHideMode.fullPage);

      Color? bg;
      if (isPlayingThis && !_reciteCorrectionPlaying) {
        bg = Color.lerp(primary, const Color(0xFFE6B84C), 0.45)!.withOpacity(0.36);
      } else if (isSelected) {
        bg = Color.lerp(primary, const Color(0xFFD9B24C), 0.55)!.withOpacity(0.32);
      } else if (isReciteDone) {
        bg = const Color(0xFF10B981).withOpacity(0.12);
      } else if (savedColorVal != null) {
        bg = Color(savedColorVal);
      } else if (isBookmarkedAyah) {
        bg = (_isMadinah ? _madinahFrameGold : primary).withOpacity(0.16);
      }

      if (isRecitingThis || applyOtherAyahMask) {
        final rawTokens = cleanText
            .split(RegExp(r'\s+'))
            .where((t) => t.trim().isNotEmpty)
            .toList();
        final int totalWords = rawTokens
            .where((t) => _normalizeQuranWordForms(t).isNotEmpty)
            .length;
        int wordIdx = 0;
        for (final token in rawTokens) {
          if (_normalizeQuranWordForms(token).isEmpty) {
            spans.add(
              TextSpan(
                text: '$token ',
                style: bg != null ? TextStyle(backgroundColor: bg) : null,
                recognizer: _tapRecognizerFor(ayah),
              ),
            );
            continue;
          }

          final int currentWordIdx = wordIdx;
          wordIdx++;

          final bool isMatched = isRecitingThis && currentWordIdx < _reciteMatchedCount;
          final bool isSlightDiff = isRecitingThis && _reciteSlightDiffIndices.contains(currentWordIdx);
          final bool isMistake = isRecitingThis && _reciteMistakeWordIndex == currentWordIdx;
          final bool isActiveCursor = isRecitingThis &&
              currentWordIdx == _reciteMatchedCount &&
              !isMistake &&
              !isSlightDiff;
          final bool isDarkPaper = _activePaperColor.computeLuminance() < 0.35;
          final bool shouldHide = _shouldMaskWord(
            ayah: ayah,
            wordIdx: currentWordIdx,
            totalWords: totalWords,
            isActiveAyah: isRecitingThis,
            ayahIndexOnPage: ayahIdxOnPage < 0 ? 0 : ayahIdxOnPage,
            pageAyahCount: pageAyahCount,
          );

          if (isMistake) {
            spans.add(
              TextSpan(
                text: '$token ',
                style: TextStyle(
                  color: isDarkPaper
                      ? const Color(0xFFFCA5A5)
                      : const Color(0xFFDC2626),
                  backgroundColor: const Color(0xFFDC2626).withOpacity(0.18),
                  decoration: TextDecoration.underline,
                  decorationColor: const Color(0xFFDC2626),
                  decorationThickness: 2.0,
                ),
                recognizer: _wordTapRecognizerFor(ayah, currentWordIdx),
              ),
            );
          } else if (isSlightDiff) {
            spans.add(
              TextSpan(
                text: '$token ',
                style: TextStyle(
                  color: isDarkPaper
                      ? const Color(0xFFFDE68A)
                      : const Color(0xFFB45309),
                  backgroundColor: const Color(0xFFF59E0B).withOpacity(0.22),
                  decoration: TextDecoration.underline,
                  decorationColor: const Color(0xFFD97706),
                  decorationThickness: 1.6,
                ),
                recognizer: _wordTapRecognizerFor(ayah, currentWordIdx),
              ),
            );
          } else if (isMatched) {
            spans.add(
              TextSpan(
                text: '$token ',
                style: TextStyle(
                  color: isDarkPaper
                      ? const Color(0xFF6EE7B7)
                      : const Color(0xFF047857),
                  backgroundColor: const Color(0xFF10B981).withOpacity(0.16),
                ),
                recognizer: _wordTapRecognizerFor(ayah, currentWordIdx),
              ),
            );
          } else if (shouldHide) {
            spans.add(
              TextSpan(
                text: '${_maskWordForRecite(token)} ',
                style: TextStyle(
                  color: _activeInkColor.withOpacity(0.28),
                  backgroundColor: bg,
                ),
                recognizer: _wordTapRecognizerFor(ayah, currentWordIdx),
              ),
            );
          } else {
            final bool isSacred = _isMadinah && _isSacredNameWord(token);
            spans.add(
              TextSpan(
                text: '$token ',
                style: (isSacred || bg != null || isActiveCursor)
                    ? TextStyle(
                        color: isSacred
                            ? (_mushafDarkMode
                                ? const Color(0xFFFCA5A5)
                                : _madinahSacredRed)
                            : null,
                        backgroundColor: bg,
                        decoration:
                            isActiveCursor ? TextDecoration.underline : null,
                        decorationColor: isActiveCursor
                            ? const Color(0xFF0F766E).withOpacity(0.6)
                            : null,
                        decorationThickness: isActiveCursor ? 1.8 : null,
                      )
                    : null,
                recognizer: _wordTapRecognizerFor(ayah, currentWordIdx),
              ),
            );
          }
        }
      } else if (_isMadinah) {
        final wordMatches = RegExp(r'\S+\s*').allMatches('$cleanText ');
        final baseSpanStyle = TextStyle(
          fontFamily: _madinahFontFamily,
          fontSize: _fontSize * 1.05,
          color: _activeInkColor,
          height: 1.88,
        );
        for (final m in wordMatches) {
          final chunk = m.group(0) ?? '';
          final trimmed = chunk.trimRight();
          final trailingSpace = chunk.substring(trimmed.length);
          spans.addAll(
            _buildOfficialMadinahWordSpans(
              rawWord: trimmed,
              baseStyle: baseSpanStyle,
              bg: bg,
              recognizer: _tapRecognizerFor(ayah),
              darkMode: _mushafDarkMode,
            ),
          );
          if (trailingSpace.isNotEmpty) {
            spans.add(
              TextSpan(
                text: trailingSpace,
                style: bg != null ? TextStyle(backgroundColor: bg) : null,
                recognizer: _tapRecognizerFor(ayah),
              ),
            );
          }
        }
      } else {
        spans.add(
          TextSpan(
            text: '$cleanText ',
            style: bg != null ? TextStyle(backgroundColor: bg) : null,
            recognizer: _tapRecognizerFor(ayah),
          ),
        );
      }

      final markerSize = (_fontSize * 1.24).clamp(26.0, 46.0);
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: GestureDetector(
            onTap: () => _onAyahSingleTap(ayah),
            onLongPress: () => _openAyahDetailsSheet(ayah, primary),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: SizedBox(
                width: markerSize,
                height: markerSize,
                child: CustomPaint(
                  painter: _AyahMarkerPainter(
                    color: isPlayingThis ? const Color(0xFFB45309) : primary,
                    numberText: _toArabicDigits(ayah.numberInSurah),
                    isMadinah: _isMadinah,
                    darkMode: _mushafDarkMode,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      spans.add(const TextSpan(text: ' '));
    }
    return spans;
  }

  Widget _buildSurahBanner(_SurahInfo surah, Color frameOuter, Color frameInner) {
    return Container(
      height: 46,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: CustomPaint(
        painter: _SurahHeaderBannerPainter(
          primary: frameOuter,
          accent: frameInner,
          paperColor: _activePaperColor,
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 56),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'سُورَةُ ${surah.name}',
                style: _isMadinah
                    ? TextStyle(
                        fontFamily: _madinahFontFamily,
                        fontSize: 22,
                        color: frameOuter,
                      )
                    : GoogleFonts.amiri(
                        fontSize: 21,
                        fontWeight: FontWeight.bold,
                        color: frameOuter,
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectedAyahActionBar(_QuranAyah ayah, Color primary) {
    final surahInfo = _surahByNumber(ayah.surahNumber);
    final cleanText = _cleanAyahText(ayah);
    final isThisPlaying = _playingAyahKey == ayah.key && _isAyahPlaying;
    return Material(
      color: Color.lerp(primary, const Color(0xFF1F2A26), 0.25)!,
      borderRadius: BorderRadius.circular(22),
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _barAction(
                icon: isThisPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                label: isThisPlaying ? 'إيقاف' : 'تلاوة',
                onTap: () => isThisPlaying
                    ? unawaited(_toggleAyahPauseResume())
                    : unawaited(_playAyah(ayah)),
              ),
              _barAction(
                icon: Icons.mic_rounded,
                label: 'تسميع',
                onTap: () => unawaited(_startRecitingFromAyah(ayah)),
              ),
              _barAction(
                icon: Icons.menu_book_rounded,
                label: 'التفسير',
                onTap: () => _openAyahDetailsSheet(ayah, primary),
              ),
              _barAction(
                icon: Icons.palette_outlined,
                label: 'تلوين',
                onTap: () => _openColorPickerForAyah(ayah, primary),
              ),
              _barAction(
                icon: Icons.bookmark_add_outlined,
                label: 'علامة',
                onTap: () => _openBookmarkPickerSheet(ayah.page, ayah.key, primary),
              ),
              _barAction(
                icon: Icons.copy_rounded,
                label: 'نسخ',
                onTap: () {
                  Clipboard.setData(
                    ClipboardData(
                      text:
                          '﴿$cleanText﴾ [سورة ${surahInfo.name}: ${ayah.numberInSurah}]',
                    ),
                  );
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      behavior: SnackBarBehavior.floating,
                      duration: Duration(seconds: 2),
                      content: Text('تم نسخ الآية'),
                    ),
                  );
                },
              ),
              _barAction(
                icon: Icons.share_rounded,
                label: 'مشاركة',
                onTap: () {
                  Share.share(
                    '﴿$cleanText﴾\nسورة ${surahInfo.name} - الآية ${ayah.numberInSurah}',
                  );
                },
              ),
              _barAction(
                icon: Icons.tune_rounded,
                label: 'الإعدادات',
                onTap: () => _openMenuSheet(initialTab: 3),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 19),
                onPressed: () => _applyState(() => _selectedAyah = null),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildReciteMiniBar(Color primary) {
    final ayah = _reciteAyah;
    if (ayah == null) return const SizedBox.shrink();
    final surahName = _surahByNumber(ayah.surahNumber).name;
    final pageList = _pageMemoryCache[ayah.page] ?? const <_QuranAyah>[];
    final int idxOnPage = pageList.indexWhere((a) => a.key == ayah.key);
    final String pageProgress =
        (_reciteScopeMode == _ReciteScopeMode.fullPage && idxOnPage != -1)
            ? ' • صفحة ${_toArabicDigits(idxOnPage + 1)}/${_toArabicDigits(pageList.length)}'
            : '';
    final Color barBg = _reciteMistakeStop
        ? const Color(0xFF5B1B1B)
        : const Color(0xFF0C2B27);
    final double ayahProgress = _reciteExpectedWords.isEmpty
        ? 0.0
        : (_reciteMatchedCount / _reciteExpectedWords.length).clamp(0.0, 1.0);

    return GestureDetector(
      onVerticalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v < -220 && !_reciteBarAtTop) {
          _applyState(() => _reciteBarAtTop = true);
        } else if (v > 220 && _reciteBarAtTop) {
          _applyState(() => _reciteBarAtTop = false);
        }
      },
      child: Material(
      color: barBg.withOpacity(0.97),
      borderRadius: BorderRadius.circular(20),
      elevation: 10,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 7, 12, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Container(
                height: 3,
                color: Colors.white.withOpacity(0.10),
                alignment: Alignment.centerRight,
                child: FractionallySizedBox(
                  widthFactor: ayahProgress,
                  child: Container(
                    color: _reciteMistakeStop
                        ? const Color(0xFFF87171)
                        : const Color(0xFF34D399),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 5),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _openReciteSurahPicker(primary),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.menu_book_rounded,
                            size: 14,
                            color: Color(0xFFFDE68A),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              'سورة $surahName ▾ • آية ${_toArabicDigits(ayah.numberInSurah)} (${_toArabicDigits(_reciteMatchedCount)}/${_toArabicDigits(_reciteExpectedWords.length)})$pageProgress',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: Colors.white70,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD97706).withOpacity(0.24),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '⭐ ${_toArabicDigits(_reciteTotalPoints)}',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFFFDE68A),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _applyState(() => _reciteBarAtTop = !_reciteBarAtTop),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(
                      _reciteBarAtTop
                          ? Icons.vertical_align_bottom_rounded
                          : Icons.vertical_align_top_rounded,
                      size: 16,
                      color: Colors.white70,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _openReciteSettingsSheet(primary),
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 118),
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.14),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${_reciteScopeMode.label} • ${_reciteHideMode.label}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontSize: 10.2,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF6EE7B7),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Row(
              children: [
                if (_isReciteListening)
                  Container(
                    width: 7,
                    height: 7,
                    margin: const EdgeInsets.only(left: 6),
                    decoration: const BoxDecoration(
                      color: Color(0xFF34D399),
                      shape: BoxShape.circle,
                    ),
                  ),
                Expanded(
                  child: Text(
                    _reciteStatusMsg,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 12.0,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _openReciteSettingsSheet(primary),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _localAsrActive
                      ? const Color(0xFF10B981).withOpacity(0.18)
                      : Colors.amber.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: _localAsrActive
                        ? const Color(0xFF34D399).withOpacity(0.55)
                        : Colors.amber.withOpacity(0.55),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _localAsrActive
                          ? Icons.verified_rounded
                          : Icons.download_for_offline_rounded,
                      size: 13,
                      color: _localAsrActive
                          ? const Color(0xFF6EE7B7)
                          : const Color(0xFFFDE68A),
                    ),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        _localAsrActive
                            ? 'نشط: المحرك القرآني المحلي (بنت وبدون نت ✓)'
                            : (_localAsrDownloaded
                                ? 'المحرك المحلي جاهز — اضغط لتفعيله بنت وبدون نت'
                                : 'لأفضل دقة واستماع مستقر: اضغط لتحميل الحزمة (~١٩ ميجا)'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 10.4,
                          fontWeight: FontWeight.bold,
                          color: _localAsrActive
                              ? const Color(0xFFA7F3D0)
                              : const Color(0xFFFDE68A),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_reciteMatchedCount > 0 && _reciteExpectedWords.isNotEmpty) ...[
              const SizedBox(height: 2),
              Builder(
                builder: (_) {
                  final int endIdx = _reciteMatchedCount.clamp(0, _reciteExpectedWords.length);
                  final int startIdx = endIdx > 7 ? endIdx - 7 : 0;
                  final String mushafSnippet = _reciteExpectedWords.sublist(startIdx, endIdx).join(' ');
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
                    child: Text(
                      '✓ $mushafSnippet',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _mushafTextStyle(
                        size: 13.5,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFA7F3D0),
                      ),
                    ),
                  );
                },
              ),
            ],
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () async {
                      _cancelTalqeenPauseTimer();
                      _reciteSessionId++;
                      try {
                        await _speech.stop();
                      } catch (_) {}
                      if (!mounted) return;
                      if (_reciteScopeMode == _ReciteScopeMode.talqeen) {
                        await _startRecitingFromAyah(
                          ayah,
                          resetProgress: true,
                          autoStartListen: true,
                          keepCompletedSet: true,
                        );
                      } else {
                        _transitionReciteState(
                          _ReciteEngineState.correctingMistake,
                          statusMsg: 'إعادة سماع الآية (${_resolveAyahReciter().name})',
                        );
                        await _playAyah(ayah, keepReciteMode: true);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.white24),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.replay_rounded, color: Color(0xFFFDE68A), size: 15),
                          const SizedBox(width: 4),
                          Text(
                            'إعادة سماع',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 11.0,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      _reciteCompletedKeys.add(ayah.key);
                      unawaited(_stepReciteAyah(1));
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withOpacity(0.20),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF34D399).withOpacity(0.45),
                        ),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            Icons.check_circle_outline_rounded,
                            color: Color(0xFF6EE7B7),
                            size: 15,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            'تأكيد الآية والتالي',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 11.0,
                              fontWeight: FontWeight.bold,
                              color: const Color(0xFFD1FAE5),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  tooltip: 'الآية السابقة',
                  icon: const Icon(Icons.skip_next_rounded, color: Colors.white, size: 22),
                  onPressed: () => unawaited(_stepReciteAyah(-1)),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  tooltip: 'تلميح كلمة',
                  icon: const Icon(Icons.lightbulb_outline_rounded, color: Color(0xFFFDE68A), size: 21),
                  onPressed: (_reciteHideMode == _ReciteHideMode.none ||
                          _reciteScopeMode == _ReciteScopeMode.guidedFollow)
                      ? null
                      : _revealNextHintWord,
                ),
                if (_reciteCorrectionPlaying)
                  IconButton(
                    visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                    tooltip: 'إيقاف صوت المصحح',
                    icon: const Icon(Icons.stop_circle_rounded, color: Colors.amberAccent, size: 28),
                    onPressed: () async {
                      _cancelTalqeenPauseTimer();
                      final int mySession = ++_reciteSessionId;
                      _transitionReciteState(
                        _ReciteEngineState.paused,
                        statusMsg: _reciteScopeMode == _ReciteScopeMode.talqeen
                            ? 'توقف التلقين مؤقتاً — اضغط 🎙️ لإعادة الآية'
                            : 'توقف التصحيح — اضغط 🎙️ للمتابعة',
                      );
                      await _stopAyahPlayback();
                      if (!mounted || mySession != _reciteSessionId) return;
                    },
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      color: _isReciteListening
                          ? const Color(0xFF10B981).withOpacity(0.24)
                          : Colors.white.withOpacity(0.12),
                      shape: BoxShape.circle,
                    ),
                    child: IconButton(
                      visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                      tooltip: _isReciteListening ? 'إيقاف مؤقت' : 'بدء/استئناف التسميع',
                      icon: Icon(
                        _isReciteListening ? Icons.mic_rounded : Icons.mic_none_rounded,
                        color: _isReciteListening ? const Color(0xFF34D399) : Colors.white,
                        size: 26,
                      ),
                      onPressed: () async {
                        if (_isReciteListening) {
                          final int pauseSession = ++_reciteSessionId;
                          _transitionReciteState(
                            _ReciteEngineState.paused,
                            statusMsg: 'متوقف مؤقتاً — اضغط 🎙️ للاستمرار',
                          );
                          if (!OfflineQuranAsrService.instance.isStreamAlive) {
                            try {
                              await _speech.stop();
                            } catch (_) {}
                            if (!mounted || pauseSession != _reciteSessionId) return;
                          }
                        } else if (_reciteMistakeStop) {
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
                          _transitionReciteState(
                            _ReciteEngineState.preparing,
                            statusMsg: 'جاري تشغيل الميكروفون...',
                          );
                          await _beginSpeechListen();
                        }
                      },
                    ),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  tooltip: 'الآية التالية',
                  icon: const Icon(Icons.skip_previous_rounded, color: Colors.white, size: 22),
                  onPressed: () => unawaited(_stepReciteAyah(1)),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  tooltip: _reciteHideMode == _ReciteHideMode.none
                      ? 'إعادة الإخفاء (${_reciteLastNonZeroHideMode.label})'
                      : 'إظهار كامل مؤقتاً',
                  icon: Icon(
                    _reciteHideMode == _ReciteHideMode.none
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                    color: Colors.white,
                    size: 20,
                  ),
                  onPressed: () {
                    _applyState(() {
                      if (_reciteHideMode == _ReciteHideMode.none) {
                        _reciteHideMode = _reciteLastNonZeroHideMode;
                      } else {
                        _reciteLastNonZeroHideMode = _reciteHideMode;
                        _reciteHideMode = _ReciteHideMode.none;
                      }
                      _reciteHideWords = _reciteHideMode != _ReciteHideMode.none;
                    });
                    unawaited(_persistRecitePrefs());
                  },
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  tooltip: 'إعدادات التسميع والإخفاء',
                  icon: const Icon(Icons.tune_rounded, color: Colors.white, size: 20),
                  onPressed: () => _openReciteSettingsSheet(primary),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  tooltip: 'إنهاء التسميع',
                  icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
                  onPressed: () => unawaited(_stopReciting()),
                ),
              ],
            ),
          ],
        ),
      ),
      ),
    );
  }

  Widget _buildAudioMiniBar(Color primary) {
    final isSurahMode = _playingSurahNumber != null;
    final surahName = isSurahMode
        ? _surahByNumber(_playingSurahNumber!).name
        : (_playingAyah != null
            ? _surahByNumber(_playingAyah!.surahNumber).name
            : '');
    final reciterName = isSurahMode
        ? _currentReciter.name
        : _resolveAyahReciter(forRecite: false).name;
    final subtitle = isSurahMode
        ? 'سورة $surahName • كاملة'
        : 'آية ${_toArabicDigits(_playingAyah?.numberInSurah ?? 1)} • سورة $surahName';
    final isLoading = isSurahMode ? _isSurahLoading : _isAyahLoading;
    final isPlaying = isSurahMode ? _isSurahPlaying : _isAyahPlaying;

    return Material(
      color: const Color(0xFF141D2B).withOpacity(0.95),
      borderRadius: BorderRadius.circular(20),
      elevation: 8,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _openAudioReciterSheet(primary),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    children: [
                      Icon(Icons.headphones_rounded, color: primary, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              reciterName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 10.6,
                                color: const Color(0xFF93C5FD),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (!isSurahMode)
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.skip_previous_rounded, color: Colors.white),
                onPressed: () => unawaited(_stepAyah(-1)),
              ),
            if (isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white),
                ),
              )
            else
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_filled_rounded,
                  color: Colors.white,
                  size: 28,
                ),
                onPressed: () => isSurahMode
                    ? unawaited(NotificationService.pauseOrResumeAudioTrack())
                    : unawaited(_toggleAyahPauseResume()),
              ),
            if (!isSurahMode)
              IconButton(
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.skip_next_rounded, color: Colors.white),
                onPressed: () => unawaited(_stepAyah(1)),
              ),
            IconButton(
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
              onPressed: () => isSurahMode
                  ? unawaited(_stopSurahPlayback())
                  : unawaited(_stopAyahPlayback()),
            ),
          ],
        ),
      ),
    );
  }

  Widget _barAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: Colors.white, size: 18),
            const SizedBox(height: 1),
            Text(
              label,
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                fontSize: 10.5,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ===== شاشة التسميع / "اختبر حفظك" البيضاء النقية (تصميم هادئ يشبه مصحف الترتيل) =====

  Widget _buildPureWhiteReciteOverlay(Color primary) {
    final bool isMemTest = _isMemTestMode && !_isReciteMode;
    final int page = _reciteAyah?.page ?? _currentPage;
    final List<_QuranAyah> ayahs = _pageMemoryCache[page] ?? const <_QuranAyah>[];
    final _SurahInfo surah = _surahForPage(page, ayahs);
    final int juz = _juzForPage(page);
    final int activeAyahNum = _reciteAyah?.numberInSurah ??
        (ayahs.isNotEmpty ? ayahs.first.numberInSurah : 1);
    final bool allHidden = isMemTest
        ? _memTestRevealedAyahKeys.isEmpty
        : _reciteHideMode != _ReciteHideMode.none;

    final groups = <List<_QuranAyah>>[];
    for (final a in ayahs) {
      if (groups.isEmpty || groups.last.last.surahNumber != a.surahNumber) {
        groups.add(<_QuranAyah>[a]);
      } else {
        groups.last.add(a);
      }
    }

    _reciteOverlayScrollCtrl ??= ScrollController();

    final bool isDark = _mushafDarkMode;
    final Color bgCol = isDark ? const Color(0xFF0E1418) : const Color(0xFFFFFFFF);
    final Color barCol = isDark ? const Color(0xFF141C22) : const Color(0xFFFFFFFF);
    final Color chipCol = isDark ? const Color(0xFF1B262E) : const Color(0xFFF4F6F8);
    final Color borderCol = isDark ? const Color(0xFF2B3A45) : const Color(0xFFECEFF1);
    final Color inkCol = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final Color iconCol = isDark ? const Color(0xFFE2E8F0) : const Color(0xFF1E293B);
    final Color mutedCol = isDark ? const Color(0xFF94A3B8) : const Color(0xFF64748B);

    final String? activeReciteKey = _reciteAyah?.key;
    if (activeReciteKey != null && _lastAutoScrolledReciteKey != activeReciteKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctx = _reciteAyahKeys[activeReciteKey]?.currentContext;
        if (ctx != null) {
          _lastAutoScrolledReciteKey = activeReciteKey;
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.10,
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
          );
        }
      });
    }

    return Material(
      color: bgCol,
      child: SafeArea(
        child: Column(
          children: [
            // شريط علوي هادئ (يتبع وضع المصحف الداكن إن كان مفعّلاً)
            Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
              decoration: BoxDecoration(
                color: barCol,
                border: Border(
                  bottom: BorderSide(color: borderCol, width: 1),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'إغلاق',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.close_rounded, color: iconCol),
                    onPressed: () {
                      if (isMemTest) {
                        _stopMemTestMode();
                      } else {
                        unawaited(_stopReciting());
                      }
                    },
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => _openReciteSurahPicker(primary),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: chipCol,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: borderCol),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              isMemTest
                                  ? 'اختبر حفظك • سورة ${surah.name}'
                                  : 'سورة ${surah.name}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.amiri(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: inkCol,
                                height: 1.05,
                              ),
                            ),
                            Text(
                              'ص ${_toArabicDigits(page)} | جزء ${_toArabicDigits(juz)} | آية ${_toArabicDigits(activeAyahNum)}',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 10.6,
                                color: mutedCol,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  // إظهار / إخفاء الكل
                  IconButton(
                    tooltip: allHidden ? 'إظهار الآيات' : 'إخفاء الآيات',
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      allHidden
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: iconCol,
                    ),
                    onPressed: () {
                      if (isMemTest) {
                        _applyState(() {
                          if (_memTestRevealedAyahKeys.length >= ayahs.length) {
                            _memTestRevealedAyahKeys.clear();
                          } else {
                            for (final a in ayahs) {
                              _memTestRevealedAyahKeys.add(a.key);
                            }
                          }
                        });
                      } else {
                        _applyState(() {
                          if (_reciteHideMode == _ReciteHideMode.none) {
                            _reciteHideMode = _reciteLastNonZeroHideMode;
                          } else {
                            _reciteLastNonZeroHideMode = _reciteHideMode;
                            _reciteHideMode = _ReciteHideMode.none;
                          }
                          _reciteHideWords = _reciteHideMode != _ReciteHideMode.none;
                        });
                        unawaited(_persistRecitePrefs());
                      }
                    },
                  ),
                  if (!isMemTest)
                    IconButton(
                      tooltip: 'إعدادات التسميع',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.settings_outlined, color: iconCol),
                      onPressed: () => _openReciteSettingsSheet(primary),
                    ),
                ],
              ),
            ),

            // سطر حالة رقيق جداً عند التسميع (غير مزعج وبلا تشويش)
            if (!isMemTest && _reciteStatusMsg.isNotEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                color: _reciteMistakeStop
                    ? (isDark ? const Color(0xFF3A161A) : const Color(0xFFFEF2F2))
                    : (_localAsrActive
                        ? (isDark ? const Color(0xFF102A21) : const Color(0xFFF0FDF4))
                        : chipCol),
                child: Row(
                  children: [
                    Icon(
                      _reciteMistakeStop
                          ? Icons.error_outline_rounded
                          : (_isReciteListening
                              ? Icons.graphic_eq_rounded
                              : Icons.mic_none_rounded),
                      size: 14,
                      color: _reciteMistakeStop
                          ? const Color(0xFFDC2626)
                          : (_isReciteListening
                              ? const Color(0xFF059669)
                              : mutedCol),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _reciteStatusMsg,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 11.4,
                          fontWeight: FontWeight.w600,
                          color: _reciteMistakeStop
                              ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFFB91C1C))
                              : inkCol,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            if (isMemTest)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                color: chipCol,
                child: Text(
                  'اضغط على أي آية لإظهارها أو إخفائها ومراجعة حفظك بنفسك',
                  textAlign: TextAlign.center,
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 11.8,
                    color: mutedCol,
                  ),
                ),
              ),

            // مساحة المصحف للتسميع مع السطور المخفية وميداليات أرقام الآيات
            Expanded(
              child: ayahs.isEmpty
                  ? Center(
                      child: CircularProgressIndicator(color: primary, strokeWidth: 2.2),
                    )
                  : SingleChildScrollView(
                      controller: _reciteOverlayScrollCtrl,
                      padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final group in groups) ...[
                            if (group.first.numberInSurah == 1) ...[
                              _buildSurahBanner(
                                _surahByNumber(group.first.surahNumber),
                                isDark ? const Color(0xFFD4AF5A) : const Color(0xFF1E293B),
                                isDark ? const Color(0xFF8C7340) : const Color(0xFF94A3B8),
                              ),
                              const SizedBox(height: 6),
                            ],
                            for (final ayah in group)
                              _buildPureWhiteAyahRow(ayah, isMemTest: isMemTest),
                            const SizedBox(height: 10),
                          ],
                        ],
                      ),
                    ),
            ),

            // الشريط السفلي الحديث الهادئ (يتبع وضع المصحف الداكن إن كان مفعّلاً)
            Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              decoration: BoxDecoration(
                color: barCol,
                border: isDark
                    ? Border(top: BorderSide(color: borderCol, width: 1))
                    : null,
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(isDark ? 0.25 : 0.06),
                    blurRadius: 16,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: isMemTest
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: iconCol,
                            side: BorderSide(color: borderCol),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: page > 1
                              ? () async {
                                  await _ensurePageLoaded(page - 1);
                                  _jumpToPage(page - 1);
                                  _applyState(() => _memTestRevealedAyahKeys.clear());
                                }
                              : null,
                          icon: const Icon(Icons.chevron_right_rounded, size: 19),
                          label: const Text('السابقة'),
                        ),
                        TextButton.icon(
                          onPressed: () =>
                              _applyState(() => _memTestRevealedAyahKeys.clear()),
                          icon: const Icon(Icons.visibility_off_outlined, size: 18),
                          label: const Text('إخفاء الكل'),
                        ),
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F766E),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: page < _totalPages
                              ? () async {
                                  await _ensurePageLoaded(page + 1);
                                  _jumpToPage(page + 1);
                                  _applyState(() => _memTestRevealedAyahKeys.clear());
                                }
                              : null,
                          icon: const Icon(Icons.chevron_left_rounded, size: 19),
                          label: const Text('التالية'),
                        ),
                      ],
                    )
                  : Row(
                      children: [
                        // زر الأخطاء
                        InkWell(
                          borderRadius: BorderRadius.circular(22),
                          onTap: () => _showMistakesBottomSheet(),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: chipCol,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(
                                color: _reciteMistakesLog.isNotEmpty
                                    ? const Color(0xFFFCA5A5)
                                    : borderCol,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.04),
                                  blurRadius: 8,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'الأخطاء',
                                  style: AppTheme.resolveFontStyle(
                                    widget.fontFamily,
                                    fontSize: 12.2,
                                    fontWeight: FontWeight.bold,
                                    color: _reciteMistakesLog.isNotEmpty
                                        ? const Color(0xFFDC2626)
                                        : inkCol,
                                  ),
                                ),
                                if (_reciteMistakesLog.isNotEmpty) ...[
                                  const SizedBox(width: 5),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFDC2626),
                                      borderRadius: BorderRadius.circular(99),
                                    ),
                                    child: Text(
                                      _toArabicDigits(_reciteMistakesLog.length),
                                      style: const TextStyle(
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.bold,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        // حبة المؤقت الصغيرة ● 00:15
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: _isReciteListening
                                      ? const Color(0xFFEF4444)
                                      : const Color(0xFF94A3B8),
                                  shape: BoxShape.circle,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Text(
                                _formatElapsed(_reciteElapsedSeconds),
                                style: const TextStyle(
                                  fontSize: 11.2,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF334155),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        // كبسولة السابق / تلميح / التالي
                        Container(
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'الآية السابقة',
                                icon: const Icon(
                                  Icons.chevron_right_rounded,
                                  color: Color(0xFF334155),
                                  size: 21,
                                ),
                                onPressed: () => unawaited(_stepReciteAyah(-1)),
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'تلميح كلمة',
                                icon: const Icon(
                                  Icons.lightbulb_outline_rounded,
                                  color: Color(0xFFD97706),
                                  size: 19,
                                ),
                                onPressed: _revealNextHintWord,
                              ),
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'الآية التالية',
                                icon: const Icon(
                                  Icons.chevron_left_rounded,
                                  color: Color(0xFF334155),
                                  size: 21,
                                ),
                                onPressed: () => unawaited(_stepReciteAyah(1)),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        // زر الميكروفون / الإيقاف المتوهج (استجابة فورية بدون أي تهنيج)
                        GestureDetector(
                          onTap: () => unawaited(_handleReciteMicButtonTap()),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 220),
                            width: 56,
                            height: 56,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: _isReciteListening
                                    ? const <Color>[
                                        Color(0xFF6EE7B7),
                                        Color(0xFF10B981),
                                      ]
                                    : (_reciteEngineState ==
                                            _ReciteEngineState.preparing
                                        ? const <Color>[
                                            Color(0xFF93C5FD),
                                            Color(0xFF3B82F6),
                                          ]
                                        : const <Color>[
                                            Color(0xFF14B8A6),
                                            Color(0xFF0F766E),
                                          ]),
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: (_isReciteListening
                                          ? const Color(0xFF10B981)
                                          : const Color(0xFF0F766E))
                                      .withOpacity(0.36),
                                  blurRadius: 16,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: Center(
                              child: _reciteEngineState ==
                                      _ReciteEngineState.preparing
                                  ? const SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.4,
                                        color: Colors.white,
                                      ),
                                    )
                                  : Icon(
                                      _isReciteListening ||
                                              _reciteCorrectionPlaying
                                          ? Icons.stop_rounded
                                          : Icons.mic_rounded,
                                      color: Colors.white,
                                      size: 28,
                                    ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPureWhiteAyahRow(_QuranAyah ayah, {required bool isMemTest}) {
    final String cleanText = _cleanAyahText(ayah);
    final List<String> tokens = cleanText
        .split(RegExp(r'\s+'))
        .where((t) => t.trim().isNotEmpty)
        .toList();

    final bool isRevealedInMem = _memTestRevealedAyahKeys.contains(ayah.key);
    final bool isDone = !isMemTest && _reciteCompletedKeys.contains(ayah.key);
    final bool isActive = !isMemTest && _reciteAyah?.key == ayah.key;
    final bool revealForSheikhListen = isActive &&
        _reciteShowWhileListening &&
        _reciteScopeMode == _ReciteScopeMode.talqeen &&
        _reciteEngineState == _ReciteEngineState.talqeenPlaying;
    final bool showAllPlain = isMemTest
        ? isRevealedInMem
        : (isDone || revealForSheikhListen || _reciteHideMode == _ReciteHideMode.none);

    final bool isDark = _mushafDarkMode;
    final Color inkCol = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A);
    final Color rowBg = isDark ? const Color(0xFF0E1418) : const Color(0xFFFFFFFF);
    final Color rowRevealBg = isDark ? const Color(0xFF162028) : const Color(0xFFF8FAFC);
    final Color dividerCol = isDark ? const Color(0xFF1F2B34) : const Color(0xFFF1F5F9);
    final Color maskCol = isDark ? const Color(0xFF283540) : const Color(0xFFE5E7EB);
    final GlobalKey rowKey = _reciteAyahKeys.putIfAbsent(ayah.key, () => GlobalKey());

    if (isMemTest) {
      return InkWell(
        key: rowKey,
        borderRadius: BorderRadius.circular(10),
        onTap: () => _toggleMemTestAyah(ayah.key),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 5),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(color: dividerCol, width: 1.2),
            ),
            color: isRevealedInMem ? rowRevealBg : rowBg,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: isRevealedInMem
                    ? Text(
                        cleanText,
                        textDirection: TextDirection.rtl,
                        style: _mushafTextStyle(
                          size: (_fontSize * 0.98).clamp(20.0, 32.0),
                          color: inkCol,
                          height: 1.75,
                        ),
                      )
                    : Container(
                        height: 14,
                        margin: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: maskCol,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 30,
                height: 30,
                child: CustomPaint(
                  painter: _BlankReciteAyahBadgePainter(
                    numberText: _toArabicDigits(ayah.numberInSurah),
                    strokeColor: isRevealedInMem
                        ? (isDark ? const Color(0xFF34D399) : const Color(0xFF0F766E))
                        : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569)),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    // وضع التسميع البيضاء: تعرض الكلمات المقروءة بوضوح، الحالية بالأزرق الهادئ، والباقي خطوط بيضاء نظيفة
    final spans = <InlineSpan>[];
    int wordIdx = 0;
    for (final tok in tokens) {
      final bool isWord = _normalizeQuranWordForms(tok).isNotEmpty;
      final int myIdx = isWord ? wordIdx++ : -1;

      final bool isMatched = isActive && myIdx >= 0 && myIdx < _reciteMatchedCount;
      final bool isMistake = isActive && myIdx >= 0 && _reciteMistakeWordIndex == myIdx;
      final bool isSlight = isActive && myIdx >= 0 && _reciteSlightDiffIndices.contains(myIdx);
      final bool isRevealed = isActive && myIdx >= 0 && _reciteRevealedIndices.contains(myIdx);
      final bool isCurrentWord = isActive && myIdx >= 0 && myIdx == _reciteMatchedCount;

      final bool visible = showAllPlain || isMatched || isMistake || isSlight || isRevealed ||
          (!isActive && !_shouldMaskWord(
            ayah: ayah,
            wordIdx: myIdx < 0 ? 0 : myIdx,
            totalWords: tokens.length,
            isActiveAyah: false,
            ayahIndexOnPage: 0,
            pageAyahCount: 1,
          ));

      if (visible) {
        Color wordColor = inkCol;
        if (isMistake) {
          wordColor = isDark ? const Color(0xFFFCA5A5) : const Color(0xFFDC2626);
        } else if (isSlight) {
          wordColor = isDark ? const Color(0xFFFCD34D) : const Color(0xFFB45309);
        } else if (isCurrentWord || isRevealed) {
          wordColor = isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
        }
        spans.add(
          TextSpan(
            text: '$tok ',
            style: TextStyle(
              color: wordColor,
              backgroundColor: isMistake
                  ? (isDark ? const Color(0xFF4C1D24) : const Color(0xFFFEE2E2))
                  : (isSlight
                      ? (isDark ? const Color(0xFF3F3014) : const Color(0xFFFEF3C7))
                      : null),
            ),
            recognizer: myIdx >= 0 ? _wordTapRecognizerFor(ayah, myIdx) : null,
          ),
        );
      } else if (isCurrentWord && _reciteHideMode != _ReciteHideMode.none) {
        // الكلمة الحالية تظهر بلون أزرق سماوي هادئ فقط كإرشاد لطيف إن كانت مكشوفة أو خط أزرق خفيف
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: GestureDetector(
              onTap: () => _onWordTapDuringRecite(ayah, myIdx),
              child: Container(
                width: (tok.length * 7.5).clamp(24.0, 68.0),
                height: 4,
                margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF38BDF8).withOpacity(0.55),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        );
      } else {
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: GestureDetector(
              onTap: myIdx >= 0
                  ? () => _onWordTapDuringRecite(ayah, myIdx)
                  : null,
              child: Container(
                width: (tok.length * 7.5).clamp(22.0, 66.0),
                height: 3.5,
                margin: const EdgeInsets.symmetric(horizontal: 3, vertical: 10),
                decoration: BoxDecoration(
                  color: maskCol,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        );
      }
    }

    spans.add(
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: SizedBox(
            width: 28,
            height: 28,
            child: CustomPaint(
              painter: _BlankReciteAyahBadgePainter(
                numberText: _toArabicDigits(ayah.numberInSurah),
                strokeColor: isActive
                    ? (isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7))
                    : (isDone
                        ? (isDark ? const Color(0xFF34D399) : const Color(0xFF059669))
                        : (isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569))),
              ),
            ),
          ),
        ),
      ),
    );

    return Container(
      key: rowKey,
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: dividerCol, width: 1.0),
        ),
      ),
      child: RichText(
        textAlign: TextAlign.right,
        textDirection: TextDirection.rtl,
        text: TextSpan(
          style: _mushafTextStyle(
            size: (_fontSize * 0.96).clamp(20.0, 31.0),
            color: inkCol,
            height: 1.85,
          ),
          children: spans,
        ),
      ),
    );
  }

  void _showMistakesBottomSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'سجل الأخطاء (${_toArabicDigits(_reciteMistakesLog.length)})',
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 10),
                if (_reciteMistakesLog.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'ممتاز! لم تُسجَّل أخطاء في هذه الجلسة حتى الآن.',
                      textAlign: TextAlign.center,
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontSize: 13.5,
                        color: const Color(0xFF059669),
                      ),
                    ),
                  )
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 280),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _reciteMistakesLog.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, idx) => ListTile(
                        dense: true,
                        leading: const Icon(
                          Icons.error_outline_rounded,
                          color: Color(0xFFDC2626),
                          size: 20,
                        ),
                        title: Text(
                          _reciteMistakesLog[idx],
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontSize: 13,
                            color: const Color(0xFF1E293B),
                          ),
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

  // ===== شريط "القارئ المثالي" للتحريك التلقائي صفحة بعد صفحة =====

  Widget _buildIdealReaderBar(Color primary) {
    return Material(
      color: const Color(0xFF0F172A).withOpacity(0.95),
      borderRadius: BorderRadius.circular(20),
      elevation: 10,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: _idealReaderPaused ? 'متابعة التمرير' : 'إيقاف مؤقت',
              icon: Icon(
                _idealReaderPaused
                    ? Icons.play_arrow_rounded
                    : Icons.pause_rounded,
                color: const Color(0xFF6EE7B7),
                size: 26,
              ),
              onPressed: _toggleIdealReaderPause,
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'القارئ المثالي • ص ${_toArabicDigits(_currentPage)} • سرعة ${_idealReaderSpeed < 0.75 ? 'هادئة' : (_idealReaderSpeed < 1.35 ? 'متوسطة' : 'سريعة')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(
                    height: 24,
                    child: Slider(
                      value: _idealReaderSpeed,
                      min: 0.4,
                      max: 2.2,
                      divisions: 9,
                      activeColor: const Color(0xFF34D399),
                      inactiveColor: Colors.white24,
                      onChanged: (v) => _applyState(() => _idealReaderSpeed = v),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: 'إغلاق القارئ المثالي',
              icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 21),
              onPressed: () => unawaited(_stopIdealReader()),
            ),
          ],
        ),
      ),
    );
  }

  /// علامات الحفظ المميزة في زاوية الصفحة لكل وضع (الورد ذهبية مكتوب عليها «الورد»، القراءة خضراء، وباقي الأوضاع بألوانها)
  List<Widget> _buildModeCornerBadges(
    int page,
    Color primary, {
    required String bmKeyPrefix,
  }) {
    final bool isReadingMarkHere = _bookmarkPage == page;
    final bool isWirdMarkHere = _wirdBookmarkPage == page;
    final _QuranReadingMode active = _activeReadingMode;
    final bool showActiveModePill =
        active != _QuranReadingMode.normalReading &&
        active != _QuranReadingMode.dailyWird &&
        (_modeMarkPages[active] == page || _currentPage == page);

    final widgets = <Widget>[];
    double nextLeft = 6;

    if (isReadingMarkHere) {
      widgets.add(
        Positioned(
          top: 0,
          left: nextLeft,
          child: GestureDetector(
            onTap: () => _openBookmarkPickerSheet(page, null, primary),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _AnimatedHangingBookmark3D(
                  key: ValueKey('${bmKeyPrefix}_${page}_${_bookmarkShape.index}_${_bookmarkAyahKey ?? ''}'),
                  shape: _bookmarkShape,
                  primary: const Color(0xFF059669),
                  restHeight: (MediaQuery.of(context).size.height * 0.25).clamp(115.0, 210.0),
                ),
                Container(
                  margin: const EdgeInsets.only(top: 2),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF059669),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'القراءة',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 8.6,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
      nextLeft += 34;
    }

    if (isWirdMarkHere) {
      widgets.add(
        Positioned(
          top: 0,
          left: nextLeft,
          child: GestureDetector(
            onTap: () => _openBookmarkPickerSheet(page, null, primary),
            child: Container(
              padding: const EdgeInsets.fromLTRB(7, 5, 7, 6),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFE0BA58), Color(0xFFB4831D)],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
                borderRadius: const BorderRadius.vertical(bottom: Radius.circular(11)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.24),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.auto_awesome_rounded,
                    size: 13,
                    color: Colors.white,
                  ),
                  const SizedBox(height: 1),
                  Text(
                    'الورد',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 8.8,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      nextLeft += 42;
    } else if (active == _QuranReadingMode.dailyWird && _currentPage == page) {
      widgets.add(
        Positioned(
          top: 4,
          left: nextLeft,
          child: GestureDetector(
            onTap: () => _openBookmarkPickerSheet(page, null, primary),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: const Color(0xFFD4AF5A),
                borderRadius: BorderRadius.circular(99),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.2),
                    blurRadius: 4,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.auto_awesome_rounded, size: 11, color: Colors.white),
                  const SizedBox(width: 3),
                  Text(
                    'الورد',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 9.2,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      nextLeft += 48;
    }

    if (showActiveModePill) {
      widgets.add(
        Positioned(
          top: 4,
          left: nextLeft,
          child: GestureDetector(
            onTap: () => _openBookmarkPickerSheet(page, null, primary),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: active.accent.withOpacity(0.92),
                borderRadius: BorderRadius.circular(99),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.2),
                    blurRadius: 4,
                  ),
                ],
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(active.icon, size: 11, color: Colors.white),
                  const SizedBox(width: 3),
                  Text(
                    active.badgeLabel,
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 9.2,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return widgets;
  }

  /// الأيقونة العائمة الصغيرة المتحركة — قابلة للسحب لأي زاوية وتفتح إشعار الأوضاع الستة والأشكال الأربعة
  Widget _buildFloatingModeButton(Color primary) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double w = constraints.maxWidth.isFinite ? constraints.maxWidth : 360.0;
        final double h = constraints.maxHeight.isFinite ? constraints.maxHeight : 640.0;
        const double btnSize = 42.0;
        final double maxLeft = (w - btnSize - 4).clamp(4.0, w);
        final double maxTop = (h - btnSize - 4).clamp(8.0, h);
        final double left = (_floatingBtnNormX * w).clamp(4.0, maxLeft);
        final double top = (_floatingBtnNormY * h).clamp(8.0, maxTop);
        final mode = _activeReadingMode;

        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              child: GestureDetector(
                onPanUpdate: (details) {
                  final double nextLeft = (left + details.delta.dx).clamp(4.0, maxLeft);
                  final double nextTop = (top + details.delta.dy).clamp(8.0, maxTop);
                  _applyState(() {
                    _floatingBtnNormX = (nextLeft / w).clamp(0.01, 0.88);
                    _floatingBtnNormY = (nextTop / h).clamp(0.08, 0.86);
                  });
                },
                onPanEnd: (_) {
                  _saveFloatingBtnPosition(_floatingBtnNormX, _floatingBtnNormY);
                },
                onTap: () {
                  HapticFeedback.selectionClick();
                  _openReadingModeSheet(primary);
                },
                child: Tooltip(
                  message: 'اسحب للتحريك • اضغط لتغيير الوضع (${mode.label})',
                  child: Material(
                    color: primary.withOpacity(0.92),
                    shape: CircleBorder(
                      side: BorderSide(
                        color: mode.accent,
                        width: 2.0,
                      ),
                    ),
                    elevation: 5,
                    shadowColor: Colors.black.withOpacity(0.32),
                    child: SizedBox(
                      width: btnSize,
                      height: btnSize,
                      child: Center(
                        child: Icon(
                          mode.icon,
                          size: 20,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  /// شريط وضع "مصحف الأطفال المعلّم": اختيار القارئ المعلّم + التكرار + حفظ دائم + تحميل بلا نت
  Widget _buildKidsTeacherBar(Color primary) {
    final bool isDark = _mushafDarkMode || _isDarkNightStyle;
    final Color barBg = isDark ? const Color(0xFF141E24) : Colors.white;
    final Color textCol = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF1E293B);
    final teacherReciters = _reciters
        .where((r) => r.supportsAyah && (r.isTeacher || r.id == 'husary'))
        .toList(growable: false);
    final currentReciter = _kidsCurrentReciter;

    return Material(
      color: barBg,
      borderRadius: BorderRadius.circular(18),
      elevation: 6,
      shadowColor: Colors.black.withOpacity(0.22),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: const Color(0xFF0F766E).withOpacity(0.45),
            width: 1.2,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Icon(Icons.school_rounded, size: 18, color: Color(0xFF0F766E)),
                const SizedBox(width: 6),
                Expanded(
                  child: PopupMenuButton<String>(
                    tooltip: 'اختر القارئ المعلّم',
                    initialValue: currentReciter.id,
                    onSelected: (id) => unawaited(_setKidsReciter(id)),
                    itemBuilder: (_) => teacherReciters
                        .map(
                          (r) => PopupMenuItem<String>(
                            value: r.id,
                            child: Text(
                              r.name,
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 12.2,
                                fontWeight: r.id == currentReciter.id
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                        )
                        .toList(),
                    child: Row(
                      children: [
                        Flexible(
                          child: Text(
                            currentReciter.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 11.8,
                              fontWeight: FontWeight.bold,
                              color: textCol,
                            ),
                          ),
                        ),
                        Icon(Icons.arrow_drop_down_rounded, size: 18, color: textCol),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'تحميل القارئ بلا إنترنت',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  icon: const Icon(
                    Icons.download_for_offline_rounded,
                    size: 19,
                    color: Color(0xFF0F766E),
                  ),
                  onPressed: () => _openOfflineDownloadsSheet(primary),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                // أزرار التحكم بالتشغيل
                IconButton(
                  tooltip: 'الآية السابقة',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  icon: Icon(Icons.skip_next_rounded, color: textCol, size: 22),
                  onPressed: () => unawaited(_kidsPrevAyah()),
                ),
                Material(
                  color: const Color(0xFF0F766E),
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () {
                      if (_kidsIsPlaying) {
                        unawaited(_stopKidsPlayer());
                      } else {
                        unawaited(_playKidsCurrentAyah(resetRepeat: true));
                      }
                    },
                    child: SizedBox(
                      width: 36,
                      height: 36,
                      child: Icon(
                        _kidsIsPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'الآية التالية',
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                  icon: Icon(Icons.skip_previous_rounded, color: textCol, size: 22),
                  onPressed: () => unawaited(_kidsNextAyah(autoPlay: _kidsIsPlaying)),
                ),
                const SizedBox(width: 6),
                // عدد مرات التكرار
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [1, 2, 3, 5].map((n) {
                        final bool active = _kidsRepeats == n;
                        return Padding(
                          padding: const EdgeInsets.only(left: 4),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: () => unawaited(_setKidsRepeats(n)),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: active
                                    ? const Color(0xFF0F766E)
                                    : const Color(0xFF0F766E).withOpacity(0.12),
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                '${_toArabicDigits(n)}×',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 10.6,
                                  fontWeight: FontWeight.bold,
                                  color: active ? Colors.white : const Color(0xFF0F766E),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
                if (_kidsIsPlaying && _kidsCurrentRepeat > 0)
                  Text(
                    '${_toArabicDigits(_kidsCurrentRepeat)}/${_toArabicDigits(_kidsRepeats)}',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 10.6,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF0F766E),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// عارض صفحة المصحف المصوّر بنظام التكبير المتناسب الذكي (Smart Fit: 100%–165% بدون تخريب الآيات)
class _OfficialZoomablePageView extends StatefulWidget {
  final int page;
  final Color primary;
  final bool showControls;
  final double controlsBottomOffset;
  final Widget child;

  const _OfficialZoomablePageView({
    required this.page,
    required this.primary,
    required this.showControls,
    required this.controlsBottomOffset,
    required this.child,
  });

  @override
  State<_OfficialZoomablePageView> createState() =>
      _OfficialZoomablePageViewState();
}

class _OfficialZoomablePageViewState extends State<_OfficialZoomablePageView>
    with SingleTickerProviderStateMixin {
  static const double _minScale = 1.0;
  static const double _maxScale = 1.65;
  static const double _stepScale = 0.15;

  final TransformationController _ctrl = TransformationController();
  late final AnimationController _animCtrl;
  Animation<Matrix4>? _matrixAnim;
  double _currentScale = 1.0;
  Size _viewportSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onTransformChanged);
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 190),
    )..addListener(() {
        final anim = _matrixAnim;
        if (anim != null) {
          _ctrl.value = anim.value;
        }
      });
  }

  void _onTransformChanged() {
    final double next = _ctrl.value.getMaxScaleOnAxis().clamp(_minScale, _maxScale);
    if ((next - _currentScale).abs() > 0.015 && mounted) {
      setState(() => _currentScale = next);
    }
  }

  @override
  void didUpdateWidget(covariant _OfficialZoomablePageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.page != widget.page && _currentScale > 1.01) {
      _animCtrl.stop();
      _ctrl.value = Matrix4.identity();
      _currentScale = 1.0;
    }
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    _ctrl.removeListener(_onTransformChanged);
    _ctrl.dispose();
    super.dispose();
  }

  void _animateToScale(double targetScale) {
    final double clamped = targetScale.clamp(_minScale, _maxScale);
    final Matrix4 target;
    if (clamped <= 1.02 || _viewportSize.isEmpty) {
      target = Matrix4.identity();
    } else {
      final double current = _ctrl.value.getMaxScaleOnAxis();
      final double factor = current > 0.001 ? clamped / current : clamped;
      final double cx = _viewportSize.width / 2.0;
      final double cy = _viewportSize.height / 2.0;
      final Matrix4 focal = Matrix4.identity()
        ..translate(cx, cy)
        ..scale(factor)
        ..translate(-cx, -cy);
      final Matrix4 candidate = focal * _ctrl.value;
      // ضبط الإزاحة بدقة حتى تبقى الصفحة كاملة داخل الإطار بلا فراغ أبيض أو فقدان تحكم
      final double minTx = _viewportSize.width * (1.0 - clamped);
      final double minTy = _viewportSize.height * (1.0 - clamped);
      candidate.storage[12] = candidate.storage[12].clamp(minTx, 0.0);
      candidate.storage[13] = candidate.storage[13].clamp(minTy, 0.0);
      target = candidate;
    }

    _animCtrl.stop();
    _matrixAnim = Matrix4Tween(begin: _ctrl.value.clone(), end: target).animate(
      CurvedAnimation(parent: _animCtrl, curve: Curves.easeOutCubic),
    );
    _animCtrl.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final bool canZoomIn = _currentScale < _maxScale - 0.03;
    final bool canZoomOut = _currentScale > _minScale + 0.03;
    final int pct = (_currentScale * 100).round();

    return LayoutBuilder(
      builder: (context, constraints) {
        _viewportSize = Size(constraints.maxWidth, constraints.maxHeight);
        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                onDoubleTap: () {
                  _animateToScale(_currentScale > 1.08 ? _minScale : 1.30);
                },
                child: InteractiveViewer(
                  transformationController: _ctrl,
                  minScale: _minScale,
                  maxScale: _maxScale,
                  boundaryMargin: EdgeInsets.zero,
                  clipBehavior: Clip.hardEdge,
                  panEnabled: _currentScale > 1.02,
                  scaleEnabled: true,
                  child: SizedBox(
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    child: widget.child,
                  ),
                ),
              ),
            ),
            if (widget.showControls)
              Positioned(
                bottom: widget.controlsBottomOffset,
                left: 0,
                right: 0,
                child: Center(
                  child: Material(
                    color: Colors.black.withOpacity(0.68),
                    borderRadius: BorderRadius.circular(99),
                    elevation: 3,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: canZoomOut
                                ? () => _animateToScale(
                                      _currentScale - _stepScale <= 1.08
                                          ? _minScale
                                          : _currentScale - _stepScale,
                                    )
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(
                                Icons.remove_rounded,
                                size: 18,
                                color: canZoomOut
                                    ? Colors.white
                                    : Colors.white38,
                              ),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: canZoomOut
                                ? () => _animateToScale(_minScale)
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 4,
                              ),
                              child: Text(
                                '$pct%',
                                style: const TextStyle(
                                  fontSize: 11.0,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  height: 1.0,
                                ),
                              ),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: canZoomIn
                                ? () => _animateToScale(
                                      _currentScale + _stepScale,
                                    )
                                : null,
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(
                                Icons.add_rounded,
                                size: 18,
                                color: canZoomIn
                                    ? Colors.white
                                    : Colors.white38,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

