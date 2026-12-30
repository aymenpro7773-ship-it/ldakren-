part of '../quran_tab.dart';

// نوافذ تظليل الآيات، تفاصيل الآية والتفسير، والقائمة الرئيسية والفهرس والبحث

extension _QuranSheetsExt on _QuranScreenState {
  void _openColorPickerForAyah(_QuranAyah ayah, Color primary) {
    final swatches = <({Color color, String label})>[
      (color: const Color(0xFFD9B24C), label: 'ذهبي هادئ'),
      (color: primary, label: 'لون السمة'),
      (color: const Color(0xFF4F8E72), label: 'أخضر مريح'),
      (color: const Color(0xFF5A86AD), label: 'أزرق سماوي'),
      (color: const Color(0xFFAD6D83), label: 'وردي هادئ'),
    ];
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final bg = isDark ? const Color(0xFF141D2B) : const Color(0xFFFAF7F1);
        final ink = isDark ? const Color(0xFFE8EEF4) : const Color(0xFF222B27);
        return Directionality(
          textDirection: TextDirection.rtl,
          child: Container(
            decoration: BoxDecoration(
              color: bg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
              border: Border(top: BorderSide(color: primary.withOpacity(0.5), width: 2)),
            ),
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'تلوين الآية ${_toArabicDigits(ayah.numberInSurah)} من سورة ${_surahByNumber(ayah.surahNumber).name}',
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    ...swatches.map((sw) {
                      final int val = sw.color.withOpacity(0.28).value;
                      final active = _ayahHighlights[ayah.key] == val;
                      return InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () async {
                          _applyState(() {
                            _ayahHighlights[ayah.key] = val;
                          });
                          await _saveHighlights();
                          if (ctx.mounted) Navigator.pop(ctx);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                          decoration: BoxDecoration(
                            color: sw.color.withOpacity(0.26),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: active ? sw.color : primary.withOpacity(0.22),
                              width: active ? 2.4 : 1.1,
                            ),
                          ),
                          child: Text(
                            sw.label,
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: ink,
                            ),
                          ),
                        ),
                      );
                    }),
                    OutlinedButton.icon(
                      onPressed: () async {
                        _applyState(() {
                          _ayahHighlights.remove(ayah.key);
                        });
                        await _saveHighlights();
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.format_color_reset_rounded, size: 18),
                      label: const Text('إزالة التلوين'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
  
  void _openAyahDetailsSheet(_QuranAyah ayah, Color primary) {
    final surahInfo = _surahByNumber(ayah.surahNumber);
    final cleanText = _cleanAyahText(ayah);
    _TafsirSource activeSource = _tafsirSource;
    Future<String> tafsirFuture = _fetchTafsir(ayah, activeSource);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final sheetBg = isDark ? const Color(0xFF141D2B) : const Color(0xFFFAF7F1);
        final textColor = isDark ? const Color(0xFFE8EEF4) : const Color(0xFF222B27);
        final subColor = isDark ? const Color(0xFF91A0B2) : const Color(0xFF5F6E67);

        return Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (ctx, setSheetState) {
              return Container(
                height: MediaQuery.of(ctx).size.height * 0.80,
                decoration: BoxDecoration(
                  color: sheetBg,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                  border: Border(
                    top: BorderSide(color: primary.withOpacity(0.55), width: 2.2),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 44,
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
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: primary.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'سورة ${surahInfo.name} • آية ${_toArabicDigits(ayah.numberInSurah)}',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontWeight: FontWeight.bold,
                              fontSize: 13 * widget.appFontScale,
                              color: primary,
                            ),
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          tooltip: 'تسميع الآية',
                          icon: const Icon(Icons.mic_rounded, color: Color(0xFF0F766E), size: 22),
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            unawaited(_startRecitingFromAyah(ayah));
                          },
                        ),
                        IconButton(
                          tooltip: 'استماع للآية',
                          icon: Icon(Icons.play_circle_fill_rounded, color: primary, size: 24),
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            unawaited(_playAyah(ayah));
                          },
                        ),
                        IconButton(
                          tooltip: 'نسخ الآية',
                          icon: Icon(Icons.copy_rounded, color: primary, size: 20),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(
                                text:
                                    '﴿$cleanText﴾ [سورة ${surahInfo.name}: ${ayah.numberInSurah}]',
                              ),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                behavior: SnackBarBehavior.floating,
                                content: Text('تم نسخ الآية'),
                              ),
                            );
                          },
                        ),
                        IconButton(
                          tooltip: 'مشاركة',
                          icon: Icon(Icons.share_rounded, color: primary, size: 20),
                          onPressed: () {
                            Share.share(
                              '﴿$cleanText﴾\nسورة ${surahInfo.name} - الآية ${ayah.numberInSurah}',
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: _activePaperColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: (_isMadinah ? _madinahFrameGold : primary).withOpacity(0.35),
                        ),
                      ),
                      child: Text(
                        '$cleanText ﴿${_toArabicDigits(ayah.numberInSurah)}﴾',
                        textAlign: TextAlign.center,
                        style: _mushafTextStyle(
                          size: 20.5,
                          height: 1.85,
                          color: _activeInkColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: const [
                          _TafsirSource.muyassar,
                          _TafsirSource.waseet,
                          _TafsirSource.baghawi,
                          _TafsirSource.qurtubi,
                        ].map((src) {
                          final active = activeSource == src;
                          return Padding(
                            padding: const EdgeInsets.only(left: 8),
                            child: ChoiceChip(
                              label: Text(
                                src.label,
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: active ? Colors.white : textColor,
                                ),
                              ),
                              selected: active,
                              selectedColor: primary,
                              onSelected: (_) {
                                setSheetState(() {
                                  activeSource = src;
                                  tafsirFuture = _fetchTafsir(ayah, src);
                                });
                                _applyState(() => _tafsirSource = src);
                                _prefs?.setInt(_prefTafsirSource, src.index);
                              },
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: isDark ? const Color(0xFF1A2432) : Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: primary.withOpacity(0.16)),
                        ),
                        child: SingleChildScrollView(
                          child: FutureBuilder<String>(
                            future: tafsirFuture,
                            builder: (ctx, snap) {
                              if (snap.connectionState == ConnectionState.waiting) {
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 28),
                                  child: Center(
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.3,
                                      color: primary,
                                    ),
                                  ),
                                );
                              }
                              if (snap.hasError) {
                                return Text(
                                  'تعذر تحميل ${activeSource.label} حالياً. تأكد من الاتصال بالإنترنت ثم جرّب التبديل أو إعادة الفتح.',
                                  style: AppTheme.resolveFontStyle(
                                    widget.fontFamily,
                                    fontSize: 13.5,
                                    color: subColor,
                                  ),
                                );
                              }
                              return SelectableText(
                                snap.data ?? '',
                                textAlign: TextAlign.justify,
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 15 * widget.appFontScale,
                                  height: 1.95,
                                  color: textColor,
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }


  void _openMenuSheet({int initialTab = 0}) {
    if (_isReciteListening || _isReciteMode) {
      _pauseRecitingOnLeave(updateUi: true);
    }
    final primary = _calmThemeAccent(Theme.of(context).colorScheme.primary);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF141D2B) : const Color(0xFFF3EFE6);
    final cardBg = isDark ? const Color(0xFF1C2738) : const Color(0xFFFAF8F3);
    final textColor = isDark ? const Color(0xFFE8EEF4) : const Color(0xFF222B27);
    final subColor = isDark ? const Color(0xFF91A0B2) : const Color(0xFF5F6E67);

    final searchCtrl = TextEditingController();
    final pageJumpCtrl = TextEditingController(text: _currentPage.toString());
    int activeTab = initialTab;
    String surahFilter = '';
    bool isSearchingApi = false;
    String? searchError;
    List<_QuranSearchResult> searchResults = const [];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (ctx, setSheetState) {
              Future<void> runSearch(String raw) async {
                final q = raw.trim();
                if (q.isEmpty) {
                  setSheetState(() {
                    searchResults = const [];
                    searchError = null;
                  });
                  return;
                }
                if (_offlineAllAyahs != null && _offlineAllAyahs!.isNotEmpty) {
                  final local = _searchOffline(q);
                  setSheetState(() {
                    searchResults = local;
                    searchError = local.isEmpty
                        ? 'لم يتم العثور على آيات مطابقة لـ "$q".'
                        : null;
                    isSearchingApi = false;
                  });
                  return;
                }

                setSheetState(() {
                  isSearchingApi = true;
                  searchError = null;
                });
                try {
                  final encoded = Uri.encodeComponent(_stripTashkeel(q));
                  final uri = Uri.parse(
                    'https://api.alquran.cloud/v1/search/$encoded/all/quran-simple-clean',
                  );
                  final res = await http.get(uri).timeout(const Duration(seconds: 10));
                  if (res.statusCode == 200) {
                    final decoded = jsonDecode(res.body);
                    final matches = decoded['data']?['matches'];
                    if (matches is List && matches.isNotEmpty) {
                      final results = <_QuranSearchResult>[];
                      for (final m in matches.take(40)) {
                        if (m is Map) {
                          final surahMap = m['surah'] is Map ? m['surah'] as Map : const {};
                          final sNum = (surahMap['number'] as num?)?.toInt() ?? 1;
                          final aNum = (m['numberInSurah'] as num?)?.toInt() ?? 1;
                          results.add(
                            _QuranSearchResult(
                              surahNumber: sNum,
                              surahName: _surahByNumber(sNum).name,
                              numberInSurah: aNum,
                              page: _estimatePageForAyah(sNum, aNum),
                              text: (m['text'] as String?) ?? '',
                            ),
                          );
                        }
                      }
                      setSheetState(() {
                        searchResults = results;
                        isSearchingApi = false;
                      });
                      return;
                    }
                  }
                  setSheetState(() {
                    searchResults = const [];
                    searchError = 'لم يتم العثور على آيات مطابقة لـ "$q".';
                    isSearchingApi = false;
                  });
                } catch (_) {
                  setSheetState(() {
                    searchError = 'تعذر البحث الآن. تحقق من الاتصال بالإنترنت.';
                    isSearchingApi = false;
                  });
                }
              }

              final filteredSurahs = surahFilter.trim().isEmpty
                  ? _surahs
                  : _surahs.where((s) {
                      final q = _stripTashkeel(surahFilter);
                      return _stripTashkeel(s.name).contains(q) ||
                          s.number.toString() == q;
                    }).toList();

              return Container(
                height: MediaQuery.of(ctx).size.height * 0.85,
                decoration: BoxDecoration(
                  color: sheetBg,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                  border: Border(
                    top: BorderSide(color: primary.withOpacity(0.55), width: 2.2),
                  ),
                ),
                child: Column(
                  children: [
                    const SizedBox(height: 10),
                    Container(
                      width: 44,
                      height: 4,
                      decoration: BoxDecoration(
                        color: primary.withOpacity(0.35),
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          Icon(Icons.auto_stories_rounded, size: 16, color: primary),
                          const SizedBox(width: 6),
                          Text(
                            'إحصائياتك: ${_toArabicDigits(_totalAyahsRead)} آية • ${_toArabicDigits(_pagesReadSet.length)} صفحة',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: primary,
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: _offlineReady
                                  ? const Color(0xFF2B6E57).withOpacity(0.14)
                                  : primary.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              _offlineReady ? 'بدون إنترنت' : 'تخزين مؤقت',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          _sheetTabBtn(
                            label: 'الفهرس',
                            icon: Icons.format_list_bulleted_rounded,
                            active: activeTab == 0,
                            primary: primary,
                            onTap: () => setSheetState(() => activeTab = 0),
                          ),
                          const SizedBox(width: 8),
                          _sheetTabBtn(
                            label: 'الأجزاء',
                            icon: Icons.grid_view_rounded,
                            active: activeTab == 1,
                            primary: primary,
                            onTap: () => setSheetState(() => activeTab = 1),
                          ),
                          const SizedBox(width: 8),
                          _sheetTabBtn(
                            label: 'البحث',
                            icon: Icons.search_rounded,
                            active: activeTab == 2,
                            primary: primary,
                            onTap: () => setSheetState(() => activeTab = 2),
                          ),
                          const SizedBox(width: 8),
                          _sheetTabBtn(
                            label: 'الضبط',
                            icon: Icons.tune_rounded,
                            active: activeTab == 3,
                            primary: primary,
                            onTap: () => setSheetState(() => activeTab = 3),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Divider(height: 1, color: primary.withOpacity(0.18)),
                    Expanded(
                      child: Builder(
                        builder: (_) {
                          if (activeTab == 0) {
                            return Column(
                              children: [
                                if (_bookmarkPage != null)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () {
                                        Navigator.pop(sheetCtx);
                                        _jumpToPage(_bookmarkPage!);
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 9,
                                        ),
                                        decoration: BoxDecoration(
                                          color: primary.withOpacity(0.11),
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(
                                            color: primary.withOpacity(0.38),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            SizedBox(
                                              width: 24,
                                              height: 34,
                                              child: CustomPaint(
                                                painter: _HangingBookmark3DPainter(
                                                  shape: _bookmarkShape,
                                                  primary: primary,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                'علامة القراءة (صفحة ${_toArabicDigits(_bookmarkPage!)})',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13.2,
                                                  color: primary,
                                                ),
                                              ),
                                            ),
                                            Icon(
                                              Icons.arrow_back_ios_new_rounded,
                                              size: 16,
                                              color: primary,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                if (_wirdBookmarkPage != null)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () {
                                        Navigator.pop(sheetCtx);
                                        _jumpToPage(_wirdBookmarkPage!);
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 9,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF059669).withOpacity(0.11),
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(
                                            color: const Color(0xFF059669).withOpacity(0.40),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            const Icon(
                                              Icons.event_repeat_rounded,
                                              color: Color(0xFF059669),
                                              size: 22,
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                'علامة الورد اليومي (صفحة ${_toArabicDigits(_wirdBookmarkPage!)})',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13.2,
                                                  color: const Color(0xFF047857),
                                                ),
                                              ),
                                            ),
                                            const Icon(
                                              Icons.arrow_back_ios_new_rounded,
                                              size: 16,
                                              color: Color(0xFF047857),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(14, 6, 14, 2),
                                  child: Material(
                                    color: const Color(0xFF0F766E).withOpacity(isDark ? 0.22 : 0.10),
                                    borderRadius: BorderRadius.circular(14),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () {
                                        Navigator.pop(sheetCtx);
                                        _openOfflineDownloadsSheet(primary);
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 13,
                                          vertical: 9,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(14),
                                          border: Border.all(
                                            color: const Color(0xFF0F766E).withOpacity(0.35),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            const Icon(
                                              Icons.download_for_offline_rounded,
                                              color: Color(0xFF0F766E),
                                              size: 20,
                                            ),
                                            const SizedBox(width: 9),
                                            Expanded(
                                              child: Text(
                                                'إدارة التحميلات والقرّاء بلا نت',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontSize: 12.8,
                                                  fontWeight: FontWeight.bold,
                                                  color: const Color(0xFF0F766E),
                                                ),
                                              ),
                                            ),
                                            if (_surahDownloadedKeys.isNotEmpty)
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 8,
                                                  vertical: 2,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF0F766E),
                                                  borderRadius: BorderRadius.circular(99),
                                                ),
                                                child: Text(
                                                  _toArabicDigits(_surahDownloadedKeys.length),
                                                  style: const TextStyle(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.bold,
                                                    color: Colors.white,
                                                  ),
                                                ),
                                              ),
                                            const SizedBox(width: 4),
                                            const Icon(
                                              Icons.chevron_left_rounded,
                                              color: Color(0xFF0F766E),
                                              size: 20,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 6),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          onChanged: (v) =>
                                              setSheetState(() => surahFilter = v),
                                          decoration: InputDecoration(
                                            hintText: 'ابحث باسم السورة أو رقمها...',
                                            prefixIcon: Icon(Icons.search_rounded, color: primary),
                                            filled: true,
                                            fillColor: cardBg,
                                            isDense: true,
                                            border: OutlineInputBorder(
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      SizedBox(
                                        width: 72,
                                        child: TextField(
                                          controller: pageJumpCtrl,
                                          keyboardType: TextInputType.number,
                                          textAlign: TextAlign.center,
                                          onSubmitted: (v) {
                                            final p = int.tryParse(v.trim());
                                            if (p != null) {
                                              Navigator.pop(sheetCtx);
                                              _jumpToPage(p);
                                            }
                                          },
                                          decoration: InputDecoration(
                                            labelText: 'صفحة',
                                            isDense: true,
                                            filled: true,
                                            fillColor: cardBg,
                                            border: OutlineInputBorder(
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: ListView.separated(
                                    padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                                    itemCount: filteredSurahs.length,
                                    separatorBuilder: (_, __) => Divider(
                                      height: 1,
                                      color: primary.withOpacity(0.1),
                                    ),
                                    itemBuilder: (_, idx) {
                                      final s = filteredSurahs[idx];
                                      return ListTile(
                                        dense: true,
                                        leading: SizedBox(
                                          width: 36,
                                          height: 36,
                                          child: CustomPaint(
                                            painter: _AyahMarkerPainter(
                                              color: primary,
                                              numberText: _toArabicDigits(s.number),
                                              isMadinah: _isMadinah,
                                            ),
                                          ),
                                        ),
                                        title: Text(
                                          'سورة ${s.name}',
                                          style: _mushafTextStyle(
                                            size: 19,
                                            fontWeight: _isMadinah
                                                ? FontWeight.normal
                                                : FontWeight.bold,
                                            color: textColor,
                                            height: 1.3,
                                          ),
                                        ),
                                        subtitle: Text(
                                          '${s.type == 'M' ? 'مكية' : 'مدنية'} • ${_toArabicDigits(s.ayahsCount)} آية',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 11.5,
                                            color: subColor,
                                          ),
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            IconButton(
                                              tooltip: _surahDownloadedKeys.contains(
                                                '${_selectedReciterId}_${s.number}',
                                              )
                                                  ? 'محمّلة بلا نت — استمع أو أدر التحميل'
                                                  : 'استمع أو تحميل واستماع',
                                              icon: Icon(
                                                _surahDownloadedKeys.contains(
                                                  '${_selectedReciterId}_${s.number}',
                                                )
                                                    ? Icons.offline_pin_rounded
                                                    : Icons.headphones_rounded,
                                                size: 20,
                                                color: _surahDownloadedKeys.contains(
                                                  '${_selectedReciterId}_${s.number}',
                                                )
                                                    ? const Color(0xFF0F766E)
                                                    : primary,
                                              ),
                                              onPressed: () {
                                                Navigator.pop(sheetCtx);
                                                _openSurahActionSheet(primary, s.number);
                                              },
                                            ),
                                            Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 10,
                                                vertical: 4,
                                              ),
                                              decoration: BoxDecoration(
                                                color: primary.withOpacity(0.1),
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                              child: Text(
                                                'ص ${_toArabicDigits(s.startPage)}',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 12,
                                                  color: primary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        onTap: () {
                                          Navigator.pop(sheetCtx);
                                          _jumpToPage(s.startPage);
                                        },
                                      );
                                    },
                                  ),
                                ),
                              ],
                            );
                          }

                          if (activeTab == 1) {
                            return GridView.builder(
                              padding: const EdgeInsets.all(14),
                              gridDelegate:
                                  const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                mainAxisSpacing: 10,
                                crossAxisSpacing: 10,
                                childAspectRatio: 1.45,
                              ),
                              itemCount: 30,
                              itemBuilder: (_, idx) {
                                final juzNum = idx + 1;
                                final p = _juzStartPages[idx];
                                final isCurrent = _juzForPage(_currentPage) == juzNum;
                                return InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () {
                                    Navigator.pop(sheetCtx);
                                    _jumpToPage(p);
                                  },
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: isCurrent ? primary : cardBg,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: isCurrent
                                            ? primary
                                            : primary.withOpacity(0.28),
                                      ),
                                    ),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          'الجزء ${_toArabicDigits(juzNum)}',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13.5,
                                            color: isCurrent ? Colors.white : textColor,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'ص ${_toArabicDigits(p)}',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 11.5,
                                            color: isCurrent
                                                ? Colors.white.withOpacity(0.9)
                                                : subColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            );
                          }

                          if (activeTab == 2) {
                            return Padding(
                              padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
                              child: Column(
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: searchCtrl,
                                          textInputAction: TextInputAction.search,
                                          onSubmitted: runSearch,
                                          decoration: InputDecoration(
                                            hintText: _offlineReady
                                                ? 'بحث فوري في كامل القرآن (بدون نت)...'
                                                : 'اكتب كلمة أو جزءاً من آية...',
                                            prefixIcon: Icon(Icons.search_rounded, color: primary),
                                            filled: true,
                                            fillColor: cardBg,
                                            isDense: true,
                                            border: OutlineInputBorder(
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      ElevatedButton(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: primary,
                                          foregroundColor: Colors.white,
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 12,
                                          ),
                                        ),
                                        onPressed: () => runSearch(searchCtrl.text),
                                        child: Text(
                                          'بحث',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontWeight: FontWeight.bold,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  if (isSearchingApi)
                                    Padding(
                                      padding: const EdgeInsets.all(24),
                                      child: CircularProgressIndicator(color: primary),
                                    )
                                  else if (searchError != null)
                                    Padding(
                                      padding: const EdgeInsets.all(16),
                                      child: Text(
                                        searchError!,
                                        textAlign: TextAlign.center,
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          color: subColor,
                                        ),
                                      ),
                                    )
                                  else
                                    Expanded(
                                      child: ListView.separated(
                                        itemCount: searchResults.length,
                                        separatorBuilder: (_, __) => Divider(
                                          height: 1,
                                          color: primary.withOpacity(0.12),
                                        ),
                                        itemBuilder: (_, idx) {
                                          final r = searchResults[idx];
                                          return ListTile(
                                            contentPadding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 4,
                                            ),
                                            title: Text(
                                              r.text,
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              style: _mushafTextStyle(
                                                size: 17.5,
                                                height: 1.7,
                                                color: textColor,
                                              ),
                                            ),
                                            subtitle: Text(
                                              'سورة ${r.surahName} • آية ${_toArabicDigits(r.numberInSurah)} • ص ${_toArabicDigits(r.page)}',
                                              style: AppTheme.resolveFontStyle(
                                                widget.fontFamily,
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: primary,
                                              ),
                                            ),
                                            onTap: () async {
                                              int exactPage = r.page;
                                              if (_offlinePages == null) {
                                                try {
                                                  final uri = Uri.parse(
                                                    'https://api.alquran.cloud/v1/ayah/${r.surahNumber}:${r.numberInSurah}/quran-uthmani',
                                                  );
                                                  final resp = await http
                                                      .get(uri)
                                                      .timeout(const Duration(seconds: 5));
                                                  if (resp.statusCode == 200) {
                                                    final decoded = jsonDecode(resp.body);
                                                    final p = (decoded['data']?['page'] as num?)?.toInt();
                                                    if (p != null && p >= 1 && p <= _totalPages) {
                                                      exactPage = p;
                                                    }
                                                  }
                                                } catch (_) {}
                                              }
                                              if (!sheetCtx.mounted) return;
                                              Navigator.pop(sheetCtx);
                                              _jumpToPage(exactPage);
                                            },
                                          );
                                        },
                                      ),
                                    ),
                                ],
                              ),
                            );
                          }

                          return _buildMenuSettingsTab(
                            sheetCtx: sheetCtx,
                            ctx: ctx,
                            setSheetState: setSheetState,
                            primary: primary,
                            isDark: isDark,
                            cardBg: cardBg,
                            sheetBg: sheetBg,
                            textColor: textColor,
                            subColor: subColor,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    ).whenComplete(() {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          searchCtrl.dispose();
        } catch (_) {}
        try {
          pageJumpCtrl.dispose();
        } catch (_) {}
      });
    });
  }

  Widget _buildMenuSettingsTab({
    required BuildContext sheetCtx,
    required BuildContext ctx,
    required StateSetter setSheetState,
    required Color primary,
    required bool isDark,
    required Color cardBg,
    required Color sheetBg,
    required Color textColor,
    required Color subColor,
  }) {
    const teal = Color(0xFF0F766E);
    const goals = <String>[
      'صفحة يومياً',
      'صفحتان يومياً',
      '٤ صفحات يومياً',
      'نصف جزء يومياً',
      'جزء كامل يومياً',
    ];

    Widget quickTile({
      required IconData icon,
      required String label,
      required Color color,
      required bool active,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            decoration: BoxDecoration(
              color: active ? color.withOpacity(0.16) : sheetBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: active ? color : primary.withOpacity(0.18),
                width: active ? 1.5 : 1.0,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color, size: 22),
                const SizedBox(height: 5),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 11.4,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 20),
      children: [
        // 1. التحميلات والاستماع بدون إنترنت (تم نقل أوضاع القراءة لزر الأوضاع العائم لتجنّب التكرار)
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: primary.withOpacity(0.18)),
          ),
          child: Row(
            children: [
              quickTile(
                icon: Icons.download_for_offline_rounded,
                label: _surahDownloadedKeys.isEmpty
                    ? 'تحميل الصوتيات بلا نت'
                    : 'صوتيات بلا نت (${_toArabicDigits(_surahDownloadedKeys.length)})',
                color: teal,
                active: _surahDownloadedKeys.isNotEmpty,
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _openOfflineDownloadsSheet(primary);
                },
              ),
              const SizedBox(width: 8),
              quickTile(
                icon: Icons.apps_rounded,
                label: 'أوضاع القراءة (٦)',
                color: primary,
                active: false,
                onTap: () {
                  Navigator.pop(sheetCtx);
                  _openReadingModeSheet(primary);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 2. المظهر والخط وراحة العين
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: primary.withOpacity(0.18)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'المظهر والخط',
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontWeight: FontWeight.bold,
                  fontSize: 13.2,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 10),
              GridView.count(
                crossAxisCount: 2,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 2.35,
                children: _MushafStyle.values.map((style) {
                  final selected = _mushafStyle == style;
                  final bool isMadinahStyle = style == _MushafStyle.madinah;
                  final bool isOfficialImg = style == _MushafStyle.officialPages;
                  final bool isDarkStyle = style == _MushafStyle.darkNight;
                  final Color activeBg = isDarkStyle
                      ? const Color(0xFF0E1418)
                      : (isMadinahStyle
                          ? _madinahFrameDark
                          : (isOfficialImg ? const Color(0xFF0F766E) : primary));
                  final Color activeBorder = isDarkStyle
                      ? const Color(0xFFD4AF5A)
                      : (isMadinahStyle
                          ? _madinahFrameGold
                          : (isOfficialImg ? const Color(0xFFC59B3B) : primary));
                  return InkWell(
                    borderRadius: BorderRadius.circular(13),
                    onTap: () {
                      unawaited(_setMushafStyle(style));
                      setSheetState(() {});
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: selected ? activeBg : sheetBg,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(
                          color: selected ? activeBorder : primary.withOpacity(0.20),
                          width: selected ? 1.8 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 30,
                            height: 26,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: isDarkStyle
                                  ? const Color(0xFF0E1418)
                                  : ((isMadinahStyle || isOfficialImg)
                                      ? _madinahPaper
                                      : _mushafPaper),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: isDarkStyle
                                    ? const Color(0xFFD4AF5A)
                                    : ((isMadinahStyle || isOfficialImg)
                                        ? _madinahFrameGold
                                        : primary),
                              ),
                            ),
                            child: isOfficialImg
                                ? Icon(
                                    _officialPagesAllDone
                                        ? Icons.verified_rounded
                                        : Icons.auto_stories_rounded,
                                    size: 14,
                                    color: const Color(0xFF0F766E),
                                  )
                                : (isDarkStyle
                                    ? const Icon(
                                        Icons.nightlight_round,
                                        size: 14,
                                        color: Color(0xFFFDE68A),
                                      )
                                    : Text(
                                        'ق',
                                        style: isMadinahStyle
                                            ? const TextStyle(
                                                fontFamily: _madinahFontFamily,
                                                fontSize: 12.5,
                                                color: _madinahInk,
                                              )
                                            : GoogleFonts.amiri(
                                                fontSize: 12.5,
                                                color: _mushafInk,
                                              ),
                                      )),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  style.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppTheme.resolveFontStyle(
                                    widget.fontFamily,
                                    fontSize: 11.4,
                                    fontWeight: FontWeight.bold,
                                    color: selected ? Colors.white : textColor,
                                  ),
                                ),
                                if (isOfficialImg && !_officialPagesAllDone)
                                  Text(
                                    '${_toArabicDigits(_officialPagesDownloadedCount)}/${_toArabicDigits(_totalPages)}',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 9.2,
                                      color: selected
                                          ? Colors.white.withOpacity(0.88)
                                          : primary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Icon(
                    _isOfficialPages
                        ? Icons.zoom_in_rounded
                        : Icons.format_size_rounded,
                    size: 19,
                    color: primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _isOfficialPages
                          ? 'التكبير (بأزرار + / − أو بإصبعين)'
                          : (_isMadinah && _madinahLayoutReady
                              ? 'حجم الخط (تلقائي لمصحف 15 سطراً)'
                              : 'حجم الخط'),
                      style: AppTheme.resolveFontStyle(widget.fontFamily, fontSize: 12.8, fontWeight: FontWeight.w600, color: textColor),
                    ),
                  ),
                  Text(
                    _isOfficialPages
                        ? 'حر'
                        : (_isMadinah && _madinahLayoutReady
                            ? 'تلقائي'
                            : _toArabicDigits(_fontSize.round())),
                    style: AppTheme.resolveFontStyle(widget.fontFamily, fontWeight: FontWeight.bold, color: primary),
                  ),
                ],
              ),
              if (!_isOfficialPages && !(_isMadinah && _madinahLayoutReady))
                Slider(
                  value: _fontSize,
                  min: 17.0,
                  max: 40.0,
                  divisions: 23,
                  activeColor: primary,
                  onChanged: (v) {
                    _applyState(() => _fontSize = v);
                    setSheetState(() {});
                    _scheduleFontSave(v);
                  },
                  onChangeEnd: (v) {
                    _fontSaveDebounce?.cancel();
                    _prefs?.setDouble(_prefFontSize, v);
                  },
                )
              else
                const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.brightness_6_outlined, size: 19, color: primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'تهدئة السطوع (راحة العين)',
                      style: AppTheme.resolveFontStyle(widget.fontFamily, fontSize: 12.8, fontWeight: FontWeight.w600, color: textColor),
                    ),
                  ),
                  Text(
                    '${_toArabicDigits((_eyeDimLevel * 100).round())}%',
                    style: AppTheme.resolveFontStyle(widget.fontFamily, fontWeight: FontWeight.bold, color: primary),
                  ),
                ],
              ),
              Slider(
                value: _eyeDimLevel,
                min: 0.0,
                max: 0.52,
                activeColor: primary,
                onChanged: (v) {
                  _applyState(() => _eyeDimLevel = v);
                  setSheetState(() {});
                  _scheduleEyeDimSave(v);
                },
                onChangeEnd: (v) {
                  _eyeDimSaveDebounce?.cancel();
                  _prefs?.setDouble(_prefEyeDim, v);
                },
              ),
              const Divider(height: 16),
              Text(
                'شكل علامة المصحف',
                style: AppTheme.resolveFontStyle(widget.fontFamily, fontWeight: FontWeight.w600, fontSize: 12.5, color: textColor),
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _BookmarkShape.values.map((shape) {
                    final selected = _bookmarkShape == shape;
                    return Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(13),
                        onTap: () {
                          _applyState(() => _bookmarkShape = shape);
                          setSheetState(() {});
                          _prefs?.setInt(_prefBookmarkShape, shape.index);
                        },
                        child: Container(
                          width: 88,
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                          decoration: BoxDecoration(
                            color: selected ? primary.withOpacity(0.14) : sheetBg,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: selected ? primary : primary.withOpacity(0.20),
                              width: selected ? 1.8 : 1.0,
                            ),
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox(
                                width: 34,
                                height: 54,
                                child: CustomPaint(
                                  painter: _HangingBookmark3DPainter(shape: shape, primary: primary),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                shape.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 10.8,
                                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                                  color: selected ? primary : textColor,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 3. تذكير ورد القرآن اليومي
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: primary.withOpacity(0.18)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                activeColor: primary,
                title: Text(
                  'تذكير ورد القرآن اليومي',
                  style: AppTheme.resolveFontStyle(widget.fontFamily, fontWeight: FontWeight.bold, fontSize: 14, color: textColor),
                ),
                subtitle: Text(
                  _wirdEnabled ? 'يومياً ${_wirdTime.format(ctx)} • $_wirdGoal' : 'موقوف حالياً',
                  style: AppTheme.resolveFontStyle(widget.fontFamily, fontSize: 11.8, color: subColor),
                ),
                value: _wirdEnabled,
                onChanged: (v) async {
                  _applyState(() => _wirdEnabled = v);
                  setSheetState(() {});
                  if (!mounted || !ctx.mounted) return;
                      await _saveAndScheduleQuranWird(primary);
                },
              ),
              if (_wirdEnabled) ...[
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: primary,
                    side: BorderSide(color: primary),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: () async {
                    final picked = await showTimePicker(context: ctx, initialTime: _wirdTime);
                    if (picked != null) {
                      _applyState(() => _wirdTime = picked);
                      setSheetState(() {});
                      if (!mounted || !ctx.mounted) return;
                      await _saveAndScheduleQuranWird(primary);
                    }
                  },
                  icon: const Icon(Icons.access_time_rounded, size: 18),
                  label: Text(
                    'وقت التذكير (${_wirdTime.format(ctx)})',
                    style: AppTheme.resolveFontStyle(widget.fontFamily, fontWeight: FontWeight.bold, color: primary),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 7,
                  runSpacing: 7,
                  children: goals.map((g) {
                    final selected = _wirdGoal == g;
                    return ChoiceChip(
                      label: Text(
                        g,
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 11.8,
                          fontWeight: FontWeight.bold,
                          color: selected ? Colors.white : textColor,
                        ),
                      ),
                      selected: selected,
                      selectedColor: primary,
                      onSelected: (_) async {
                        _applyState(() => _wirdGoal = g);
                        setSheetState(() {});
                        if (!mounted || !ctx.mounted) return;
                      await _saveAndScheduleQuranWird(primary);
                      },
                    );
                  }).toList(),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// نافذة الاختيار الموحدة ("ماذا تريد أن تقرأ الآن؟") — 6 أوضاع بذاكرة مستقلة + 4 أشكال للمصحف
  Future<void> _openReadingModeSheet(
    Color primary, {
    bool isWelcome = false,
  }) async {
    if (!mounted) return;
    HapticFeedback.selectionClick();
    final isDark = Theme.of(context).brightness == Brightness.dark || _isDarkNightStyle;
    final sheetBg = isDark ? const Color(0xFF141E24) : const Color(0xFFFFFDF8);
    final cardBg = isDark ? const Color(0xFF1B2730) : Colors.white;
    final textColor = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF1E293B);
    final subColor = isDark ? const Color(0xFF9FB3BD) : const Color(0xFF64748B);

    bool pickedMode = false;
    int sheetTab = 0; // 0 = أوضاع القراءة (6), 1 = شكل المصحف (4)

    String modeSubtitle(_QuranReadingMode mode) {
      final int? markP = _modeMarkPages[mode];
      final int lastP = _modeLastPages[mode] ?? 1;
      final String? ayahKey = _modeMarkAyahKeys[mode];
      final int? ayahNum = (ayahKey != null && ayahKey.contains(':'))
          ? int.tryParse(ayahKey.split(':').last)
          : null;
      final int shownPage = markP ?? lastP;
      if (markP != null) {
        return ayahNum != null
            ? 'آخر توقف: ص ${_toArabicDigits(shownPage)} • آية ${_toArabicDigits(ayahNum)}'
            : 'علامتك المحفوظة: ص ${_toArabicDigits(shownPage)}';
      }
      if (shownPage > 1) {
        return 'توقفت عند ص ${_toArabicDigits(shownPage)}';
      }
      return 'يبدأ من بداية المصحف (ص ١)';
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            Widget tabBtn(int idx, IconData icon, String label) {
              final active = sheetTab == idx;
              return Expanded(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setSheetState(() => sheetTab = idx),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    decoration: BoxDecoration(
                      color: active ? primary : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          icon,
                          size: 16,
                          color: active ? Colors.white : textColor.withOpacity(0.75),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          label,
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontSize: 12.2,
                            fontWeight: FontWeight.bold,
                            color: active ? Colors.white : textColor.withOpacity(0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }

            return Directionality(
              textDirection: TextDirection.rtl,
              child: SafeArea(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.84,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // ترويسة الإشعار بلون السمة
                      Container(
                        padding: const EdgeInsets.fromLTRB(16, 10, 12, 12),
                        decoration: BoxDecoration(
                          color: primary,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(24),
                          ),
                        ),
                        child: Column(
                          children: [
                            Container(
                              width: 40,
                              height: 4,
                              margin: const EdgeInsets.only(bottom: 10),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.45),
                                borderRadius: BorderRadius.circular(99),
                              ),
                            ),
                            Row(
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.18),
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.menu_book_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'ماذا تريد أن تقرأ الآن؟',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                          color: Colors.white,
                                        ),
                                      ),
                                      Text(
                                        'كل خيار يحفظ موضع توقفك وعلامته الخاصة تلقائياً',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 11,
                                          color: Colors.white.withOpacity(0.88),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                TextButton(
                                  style: TextButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  ),
                                  onPressed: () => Navigator.pop(sheetCtx),
                                  child: Text(
                                    'إغلاق',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // تبويبان نظيفان: أوضاع القراءة (6) | شكل المصحف (4)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
                        child: Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: primary.withOpacity(isDark ? 0.16 : 0.08),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              tabBtn(0, Icons.auto_awesome_rounded, 'أوضاع القراءة (٦)'),
                              tabBtn(1, Icons.palette_outlined, 'شكل المصحف (٤)'),
                            ],
                          ),
                        ),
                      ),

                      Flexible(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(14, 6, 14, 18),
                          child: sheetTab == 0
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: _QuranReadingMode.values.map((mode) {
                                    final bool isCurrent = _activeReadingMode == mode;
                                    final String posText = modeSubtitle(mode);
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(16),
                                        onTap: () {
                                          pickedMode = true;
                                          Navigator.pop(sheetCtx);
                                          unawaited(_activateReadingMode(mode));
                                        },
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 11,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isCurrent
                                                ? mode.accent.withOpacity(isDark ? 0.18 : 0.10)
                                                : cardBg,
                                            borderRadius: BorderRadius.circular(16),
                                            border: Border.all(
                                              color: isCurrent
                                                  ? mode.accent
                                                  : primary.withOpacity(0.16),
                                              width: isCurrent ? 1.7 : 1.0,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Container(
                                                width: 40,
                                                height: 40,
                                                decoration: BoxDecoration(
                                                  color: mode.accent.withOpacity(0.18),
                                                  borderRadius: BorderRadius.circular(12),
                                                ),
                                                child: Icon(
                                                  mode.icon,
                                                  color: mode.accent,
                                                  size: 21,
                                                ),
                                              ),
                                              const SizedBox(width: 11),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        Flexible(
                                                          child: Text(
                                                            mode.label,
                                                            maxLines: 1,
                                                            overflow: TextOverflow.ellipsis,
                                                            style: AppTheme.resolveFontStyle(
                                                              widget.fontFamily,
                                                              fontSize: 13.8,
                                                              fontWeight: FontWeight.bold,
                                                              color: textColor,
                                                            ),
                                                          ),
                                                        ),
                                                        if (isCurrent) ...[
                                                          const SizedBox(width: 6),
                                                          Container(
                                                            padding: const EdgeInsets.symmetric(
                                                              horizontal: 7,
                                                              vertical: 1.5,
                                                            ),
                                                            decoration: BoxDecoration(
                                                              color: mode.accent,
                                                              borderRadius: BorderRadius.circular(99),
                                                            ),
                                                            child: Text(
                                                              'الحالي',
                                                              style: AppTheme.resolveFontStyle(
                                                                widget.fontFamily,
                                                                fontSize: 9.4,
                                                                fontWeight: FontWeight.bold,
                                                                color: Colors.white,
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      mode.desc,
                                                      maxLines: 2,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: AppTheme.resolveFontStyle(
                                                        widget.fontFamily,
                                                        fontSize: 10.9,
                                                        color: subColor,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      posText,
                                                      style: AppTheme.resolveFontStyle(
                                                        widget.fontFamily,
                                                        fontSize: 10.8,
                                                        fontWeight: FontWeight.w700,
                                                        color: mode.accent,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Icon(
                                                Icons.chevron_left_rounded,
                                                color: mode.accent.withOpacity(0.85),
                                                size: 20,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    );
                                  }).toList(),
                                )
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    for (final style in _MushafStyle.values) ...[
                                      Builder(
                                        builder: (_) {
                                          final bool selected = _mushafStyle == style;
                                          final bool isDarkStyle = style == _MushafStyle.darkNight;
                                          final bool isOfficial = style == _MushafStyle.officialPages;
                                          final bool isMadinah = style == _MushafStyle.madinah;
                                          final Color badgeColor = isDarkStyle
                                              ? const Color(0xFFD4AF5A)
                                              : (isOfficial
                                                  ? const Color(0xFF0F766E)
                                                  : (isMadinah ? _madinahFrameDark : primary));
                                          final String desc = isMadinah
                                              ? 'الرسم العثماني 15 سطراً — يعمل بدون إنترنت'
                                              : (isOfficial
                                                  ? 'صفحات ملوّنة مزخرفة عالية الوضوح (~٤٣ ميجا لمرة واحدة)'
                                                  : (isDarkStyle
                                                      ? 'خلفية داكنة بالكامل مع آيات بيضاء وذهبية مريحة للعين ليلاً'
                                                      : 'نص مرن ملوّن يتجاوب بسلاسة مع حجم الخط'));
                                          return Padding(
                                            padding: const EdgeInsets.only(bottom: 9),
                                            child: InkWell(
                                              borderRadius: BorderRadius.circular(16),
                                              onTap: () {
                                                unawaited(_setMushafStyle(style));
                                                setSheetState(() {});
                                              },
                                              child: Container(
                                                padding: const EdgeInsets.all(12),
                                                decoration: BoxDecoration(
                                                  color: isDarkStyle
                                                      ? const Color(0xFF0E1418)
                                                      : (selected
                                                          ? badgeColor.withOpacity(0.11)
                                                          : cardBg),
                                                  borderRadius: BorderRadius.circular(16),
                                                  border: Border.all(
                                                    color: selected
                                                        ? badgeColor
                                                        : primary.withOpacity(0.18),
                                                    width: selected ? 1.9 : 1.0,
                                                  ),
                                                ),
                                                child: Row(
                                                  children: [
                                                    Container(
                                                      width: 42,
                                                      height: 42,
                                                      alignment: Alignment.center,
                                                      decoration: BoxDecoration(
                                                        color: isDarkStyle
                                                            ? const Color(0xFF1A232B)
                                                            : badgeColor.withOpacity(0.14),
                                                        borderRadius: BorderRadius.circular(12),
                                                        border: isDarkStyle
                                                            ? Border.all(color: const Color(0xFFD4AF5A))
                                                            : null,
                                                      ),
                                                      child: Icon(
                                                        isDarkStyle
                                                            ? Icons.nightlight_round
                                                            : (isOfficial
                                                                ? Icons.auto_stories_rounded
                                                                : (isMadinah
                                                                    ? Icons.menu_book_rounded
                                                                    : Icons.palette_rounded)),
                                                        color: isDarkStyle
                                                            ? const Color(0xFFFDE68A)
                                                            : badgeColor,
                                                        size: 21,
                                                      ),
                                                    ),
                                                    const SizedBox(width: 12),
                                                    Expanded(
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        children: [
                                                          Text(
                                                            style.label,
                                                            style: AppTheme.resolveFontStyle(
                                                              widget.fontFamily,
                                                              fontSize: 13.8,
                                                              fontWeight: FontWeight.bold,
                                                              color: isDarkStyle
                                                                  ? const Color(0xFFF1F5F9)
                                                                  : textColor,
                                                            ),
                                                          ),
                                                          const SizedBox(height: 2),
                                                          Text(
                                                            desc,
                                                            style: AppTheme.resolveFontStyle(
                                                              widget.fontFamily,
                                                              fontSize: 11,
                                                              color: isDarkStyle
                                                                  ? const Color(0xFF94A3B8)
                                                                  : subColor,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                    if (selected)
                                                      Icon(
                                                        Icons.check_circle_rounded,
                                                        color: isDarkStyle
                                                            ? const Color(0xFFD4AF5A)
                                                            : badgeColor,
                                                        size: 22,
                                                      ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                    const SizedBox(height: 4),
                                    // زر مباشر لتحميل المصحف المصوّر للاستخدام بدون إنترنت
                                    OutlinedButton.icon(
                                      style: OutlinedButton.styleFrom(
                                        foregroundColor: const Color(0xFF0F766E),
                                        side: const BorderSide(color: Color(0xFF0F766E)),
                                        padding: const EdgeInsets.symmetric(vertical: 11),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(14),
                                        ),
                                      ),
                                      icon: Icon(
                                        _officialPagesAllDone
                                            ? Icons.verified_rounded
                                            : Icons.download_for_offline_rounded,
                                        size: 20,
                                      ),
                                      label: Text(
                                        _officialPagesAllDone
                                            ? 'المصحف المصوّر محمّل بالكامل ويعمل بلا إنترنت ✓'
                                            : 'تحميل المصحف المصوّر بلا إنترنت (${_toArabicDigits(_officialPagesDownloadedCount)}/${_toArabicDigits(_totalPages)})',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 12.2,
                                          fontWeight: FontWeight.bold,
                                          color: const Color(0xFF0F766E),
                                        ),
                                      ),
                                      onPressed: () {
                                        unawaited(_setMushafStyle(_MushafStyle.officialPages));
                                        if (!_officialPagesAllDone) {
                                          unawaited(_startOfficialPagesBackgroundDownload(
                                            priorityPage: _currentPage,
                                          ));
                                        }
                                        setSheetState(() {});
                                      },
                                    ),
                                  ],
                                ),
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

    // إذا أغلق المستخدم النافذة أو ضغط خارجها دون اختيار أي وضع جديد -> يعود تلقائياً لوضع "القراءة العادية"
    if (!pickedMode && mounted && !isWelcome && _activeReadingMode != _QuranReadingMode.normalReading) {
      await _activateReadingMode(
        _QuranReadingMode.normalReading,
        showFeedback: false,
      );
    } else if (!pickedMode && mounted && isWelcome && _activeReadingMode != _QuranReadingMode.normalReading) {
      await _activateReadingMode(
        _QuranReadingMode.normalReading,
        showFeedback: false,
      );
    }
  }
}
