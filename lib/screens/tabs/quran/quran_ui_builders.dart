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

  Widget _buildMushafPage(int page, Color primary) {
    final ayahs = _pageMemoryCache[page];
    final error = _pageErrors[page];
    final surahInfo = _surahForPage(page, ayahs);
    final juz = _juzForPage(page);
    final isBookmarkedHere = _bookmarkPage == page;
    final paperColor = _activePaperColor;
    final inkColor = _activeInkColor;
    final frameOuter = _isMadinah ? _madinahFrameDark : primary;
    final frameInner = _isMadinah
        ? _madinahFrameGold
        : (Color.lerp(primary, const Color(0xFFB59449), 0.52) ??
            const Color(0xFFB59449));
    final bookmarkColor = _isMadinah ? _madinahFrameDark : primary;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => _applyState(() => _showChrome = !_showChrome),
      child: Container(
        color: paperColor,
        child: Stack(
          children: [
            Positioned.fill(
              child: Container(
                margin: const EdgeInsets.fromLTRB(6, 4, 6, 6),
                decoration: BoxDecoration(
                  color: paperColor,
                  borderRadius: BorderRadius.circular(_isMadinah ? 6 : 10),
                  border: Border.all(
                    color: frameOuter.withOpacity(_isMadinah ? 0.78 : 0.42),
                    width: _isMadinah ? 1.8 : 1.5,
                  ),
                ),
                child: Container(
                  margin: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    color: paperColor,
                    borderRadius: BorderRadius.circular(_isMadinah ? 4 : 8),
                    border: Border.all(
                      color: frameInner.withOpacity(_isMadinah ? 0.75 : 0.42),
                      width: _isMadinah ? 1.1 : 0.9,
                    ),
                  ),
                  child: Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 7, 12, 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${_toArabicDigits(surahInfo.number)}  سورة ${surahInfo.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.amiri(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                  color: frameOuter,
                                ),
                              ),
                            ),
                            GestureDetector(
                              onTap: () => unawaited(_togglePageRead(page)),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: _pagesReadSet.contains(page)
                                      ? const Color(0xFFB55D66).withOpacity(0.14)
                                      : frameOuter.withOpacity(0.08),
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: _pagesReadSet.contains(page)
                                        ? const Color(0xFFB55D66).withOpacity(0.55)
                                        : frameInner.withOpacity(0.45),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_pagesReadSet.contains(page)) ...[
                                      const Icon(
                                        Icons.check_rounded,
                                        size: 13,
                                        color: Color(0xFFB55D66),
                                      ),
                                      const SizedBox(width: 3),
                                    ],
                                    Text(
                                      _toArabicDigits(page),
                                      style: GoogleFonts.amiri(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.bold,
                                        color: inkColor,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                'الجزء ${_toArabicDigits(juz)}',
                                textAlign: TextAlign.left,
                                style: GoogleFonts.amiri(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                  color: frameOuter,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(
                        height: 1,
                        thickness: 0.9,
                        indent: 10,
                        endIndent: 10,
                        color: frameInner.withOpacity(0.45),
                      ),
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
                              physics: _isPinching
                                  ? const NeverScrollableScrollPhysics()
                                  : null,
                              padding: EdgeInsets.fromLTRB(
                                isBookmarkedHere ? 36 : 12,
                                8,
                                12,
                                96,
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
                                    Padding(
                                      padding: const EdgeInsets.only(top: 4),
                                      child: RichText(
                                        textAlign: isShortCenterPage
                                            ? TextAlign.center
                                            : TextAlign.justify,
                                        textDirection: TextDirection.rtl,
                                        text: TextSpan(
                                          style: _mushafTextStyle(
                                            size: _fontSize,
                                            color: inkColor,
                                          ),
                                          children: _buildAyahSpans(
                                            group,
                                            primary,
                                            pageAyahs: ayahs,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                  ],
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (isBookmarkedHere)
              Positioned(
                top: 0,
                left: 6,
                child: GestureDetector(
                  onTap: () => _openMenuSheet(initialTab: 3),
                  child: _AnimatedHangingBookmark3D(
                    key: ValueKey('bm_drop_${page}_${_bookmarkShape.index}_${_bookmarkAyahKey ?? ''}'),
                    shape: _bookmarkShape,
                    primary: bookmarkColor,
                    restHeight: (MediaQuery.of(context).size.height * 0.34).clamp(165.0, 290.0),
                  ),
                ),
              ),
          ],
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
                        color: isSacred ? _madinahSacredRed : null,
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
        final buf = StringBuffer();
        for (final m in RegExp(r'\S+\s*').allMatches('$cleanText ')) {
          final chunk = m.group(0) ?? '';
          if (_isSacredNameWord(chunk)) {
            if (buf.isNotEmpty) {
              spans.add(
                TextSpan(
                  text: buf.toString(),
                  style: bg != null ? TextStyle(backgroundColor: bg) : null,
                  recognizer: _tapRecognizerFor(ayah),
                ),
              );
              buf.clear();
            }
            spans.add(
              TextSpan(
                text: chunk,
                style: TextStyle(
                  color: _madinahSacredRed,
                  backgroundColor: bg,
                ),
                recognizer: _tapRecognizerFor(ayah),
              ),
            );
          } else {
            buf.write(chunk);
          }
        }
        if (buf.isNotEmpty) {
          spans.add(
            TextSpan(
              text: buf.toString(),
              style: bg != null ? TextStyle(backgroundColor: bg) : null,
              recognizer: _tapRecognizerFor(ayah),
            ),
          );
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
                onTap: () => _saveBookmark(ayah.page, ayah.key),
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

}
