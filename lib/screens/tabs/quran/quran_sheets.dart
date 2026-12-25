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
                                          vertical: 10,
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
                                              height: 36,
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
                                                'الانتقال إلى علامة المصحف (صفحة ${_toArabicDigits(_bookmarkPage!)})',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13.5,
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

                          const goals = <String>[
                            'صفحة يومياً',
                            'صفحتان يومياً',
                            '٤ صفحات يومياً',
                            'نصف جزء يومياً',
                            'جزء كامل يومياً',
                          ];
                          return ListView(
                            padding: const EdgeInsets.all(16),
                            children: [
                              // أوضاع القراءة والحفظ (مرتّبة داخل الإعدادات بعيداً عن نافذة الاستماع)
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(18),
                                  border: Border.all(color: primary.withOpacity(0.22)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(Icons.auto_awesome_rounded, color: primary, size: 20),
                                        const SizedBox(width: 8),
                                        Text(
                                          'أوضاع الحفظ والقراءة الذكية',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13.8,
                                            color: textColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: _modernModeCard(
                                            title: 'اختبر حفظك',
                                            subtitle: 'صفحة فارغة بنقرة لكل آية',
                                            icon: Icons.visibility_off_rounded,
                                            color: const Color(0xFF7C3AED),
                                            selected: _isMemTestMode,
                                            isDark: isDark,
                                            onTap: () {
                                              Navigator.pop(sheetCtx);
                                              unawaited(_startMemTestMode());
                                            },
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: _modernModeCard(
                                            title: 'القارئ المثالي',
                                            subtitle: 'تمرير رأسي متصل لكل المصحف نزولاً',
                                            icon: Icons.auto_stories_rounded,
                                            color: const Color(0xFFD97706),
                                            selected: _isIdealReaderActive,
                                            isDark: isDark,
                                            onTap: () {
                                              Navigator.pop(sheetCtx);
                                              unawaited(_startIdealReader());
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 12),
                              Material(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(18),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(18),
                                  onTap: () {
                                    Navigator.pop(sheetCtx);
                                    _openOfflineDownloadsSheet(primary);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(18),
                                      border: Border.all(
                                        color: const Color(0xFF0F766E).withOpacity(0.32),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(9),
                                          decoration: BoxDecoration(
                                            color: const Color(0xFF0F766E).withOpacity(0.14),
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                          child: const Icon(
                                            Icons.download_for_offline_rounded,
                                            color: Color(0xFF0F766E),
                                            size: 22,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'القرّاء والسور بلا إنترنت',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 13.6,
                                                  color: textColor,
                                                ),
                                              ),
                                              Text(
                                                'تحميل دفعات متعددة مع تقدّم مباشر وتشغيل وإدارة بدون نت (${_toArabicDigits(_surahDownloadedKeys.length)} سورة محمّلة)',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontSize: 11.4,
                                                  color: subColor,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Icon(
                                          Icons.chevron_left_rounded,
                                          color: Color(0xFF0F766E),
                                          size: 22,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: primary.withOpacity(0.22)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(Icons.menu_book_rounded, color: primary),
                                        const SizedBox(width: 8),
                                        Text(
                                          'اختيار شكل المصحف الشريف',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13.5,
                                            color: textColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: _MushafStyle.values.map((style) {
                                        final selected = _mushafStyle == style;
                                        return Expanded(
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 4),
                                            child: InkWell(
                                              borderRadius: BorderRadius.circular(14),
                                              onTap: () {
                                                unawaited(_setMushafStyle(style));
                                                setSheetState(() {});
                                              },
                                              child: Container(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 12,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: selected
                                                      ? (style == _MushafStyle.madinah
                                                          ? _madinahFrameDark
                                                          : primary)
                                                      : sheetBg,
                                                  borderRadius: BorderRadius.circular(14),
                                                  border: Border.all(
                                                    color: selected
                                                        ? (style == _MushafStyle.madinah
                                                            ? _madinahFrameGold
                                                            : primary)
                                                        : primary.withOpacity(0.22),
                                                    width: selected ? 2.0 : 1.0,
                                                  ),
                                                ),
                                                child: Column(
                                                  children: [
                                                    Container(
                                                      width: 36,
                                                      height: 24,
                                                      decoration: BoxDecoration(
                                                        color: style == _MushafStyle.madinah
                                                            ? _madinahPaper
                                                            : _mushafPaper,
                                                        borderRadius: BorderRadius.circular(6),
                                                        border: Border.all(
                                                          color: style == _MushafStyle.madinah
                                                              ? _madinahFrameGold
                                                              : primary,
                                                          width: 1.4,
                                                        ),
                                                      ),
                                                      alignment: Alignment.center,
                                                      child: Text(
                                                        'بسم',
                                                        style: style == _MushafStyle.madinah
                                                            ? const TextStyle(
                                                                fontFamily: _madinahFontFamily,
                                                                fontSize: 11,
                                                                color: _madinahInk,
                                                              )
                                                            : GoogleFonts.amiri(
                                                                fontSize: 11,
                                                                color: _mushafInk,
                                                              ),
                                                      ),
                                                    ),
                                                    const SizedBox(height: 6),
                                                    Text(
                                                      style.label,
                                                      textAlign: TextAlign.center,
                                                      style: AppTheme.resolveFontStyle(
                                                        widget.fontFamily,
                                                        fontSize: 12.5,
                                                        fontWeight: FontWeight.bold,
                                                        color: selected ? Colors.white : textColor,
                                                      ),
                                                    ),
                                                    Text(
                                                      style == _MushafStyle.madinah
                                                          ? 'خلفية بيضاء • خط المدينة'
                                                          : 'عاجي • ألوان السمة',
                                                      textAlign: TextAlign.center,
                                                      style: AppTheme.resolveFontStyle(
                                                        widget.fontFamily,
                                                        fontSize: 10,
                                                        color: selected
                                                            ? Colors.white.withOpacity(0.88)
                                                            : subColor,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: primary.withOpacity(0.22)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        Icon(Icons.format_size_rounded, color: primary),
                                        const SizedBox(width: 8),
                                        Text(
                                          'حجم الخط (يمكنك أيضاً التكبير بالإصبعين)',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13.5,
                                            color: textColor,
                                          ),
                                        ),
                                        const Spacer(),
                                        Text(
                                          _toArabicDigits(_fontSize.round()),
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontWeight: FontWeight.bold,
                                            color: primary,
                                          ),
                                        ),
                                      ],
                                    ),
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
                                    ),
                                    const Divider(height: 16),
                                    Row(
                                      children: [
                                        Icon(Icons.brightness_6_outlined, color: primary),
                                        const SizedBox(width: 8),
                                        Text(
                                          'راحة العين (تهدئة السطوع)',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 13.5,
                                            color: textColor,
                                          ),
                                        ),
                                        const Spacer(),
                                        Text(
                                          '${_toArabicDigits((_eyeDimLevel * 100).round())}%',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontWeight: FontWeight.bold,
                                            color: primary,
                                          ),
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
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: primary.withOpacity(0.22)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'شكل خيط وعلامة المصحف ثلاثية الأبعاد (تتلوّن مع السمة)',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13.5,
                                        color: textColor,
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 10,
                                      alignment: WrapAlignment.center,
                                      children: _BookmarkShape.values.map((shape) {
                                        final selected = _bookmarkShape == shape;
                                        return InkWell(
                                          borderRadius: BorderRadius.circular(14),
                                          onTap: () {
                                            _applyState(() => _bookmarkShape = shape);
                                            setSheetState(() {});
                                            _prefs?.setInt(_prefBookmarkShape, shape.index);
                                          },
                                          child: Container(
                                            width: 92,
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 8,
                                            ),
                                            decoration: BoxDecoration(
                                              color: selected
                                                  ? primary.withOpacity(0.14)
                                                  : sheetBg,
                                              borderRadius: BorderRadius.circular(14),
                                              border: Border.all(
                                                color: selected
                                                    ? primary
                                                    : primary.withOpacity(0.22),
                                                width: selected ? 2.0 : 1.0,
                                              ),
                                            ),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                SizedBox(
                                                  width: 34,
                                                  height: 54,
                                                  child: CustomPaint(
                                                    painter: _HangingBookmark3DPainter(
                                                      shape: shape,
                                                      primary: primary,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  shape.label,
                                                  textAlign: TextAlign.center,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 11,
                                                    fontWeight: selected
                                                        ? FontWeight.bold
                                                        : FontWeight.normal,
                                                    color: selected ? primary : textColor,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(color: primary.withOpacity(0.22)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    SwitchListTile(
                                      contentPadding: EdgeInsets.zero,
                                      activeColor: primary,
                                      title: Text(
                                        'تذكير ورد القرآن اليومي',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14.5,
                                          color: textColor,
                                        ),
                                      ),
                                      subtitle: Text(
                                        _wirdEnabled
                                            ? 'يومياً الساعة ${_wirdTime.format(ctx)} • $_wirdGoal'
                                            : 'موقوف حالياً',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 12,
                                          color: subColor,
                                        ),
                                      ),
                                      value: _wirdEnabled,
                                      onChanged: (v) async {
                                        _applyState(() => _wirdEnabled = v);
                                        setSheetState(() {});
                                        await _saveAndScheduleQuranWird(primary);
                                      },
                                    ),
                                    if (_wirdEnabled) ...[
                                      const SizedBox(height: 6),
                                      OutlinedButton.icon(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: primary,
                                          side: BorderSide(color: primary),
                                          shape: RoundedRectangleBorder(
                                            borderRadius: BorderRadius.circular(12),
                                          ),
                                        ),
                                        onPressed: () async {
                                          final picked = await showTimePicker(
                                            context: ctx,
                                            initialTime: _wirdTime,
                                          );
                                          if (picked != null) {
                                            _applyState(() => _wirdTime = picked);
                                            setSheetState(() {});
                                            await _saveAndScheduleQuranWird(primary);
                                          }
                                        },
                                        icon: const Icon(Icons.access_time_rounded),
                                        label: Text(
                                          'اختيار وقت التذكير (${_wirdTime.format(ctx)})',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontWeight: FontWeight.bold,
                                            color: primary,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: goals.map((g) {
                                          final selected = _wirdGoal == g;
                                          return ChoiceChip(
                                            label: Text(
                                              g,
                                              style: AppTheme.resolveFontStyle(
                                                widget.fontFamily,
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                                color: selected ? Colors.white : textColor,
                                              ),
                                            ),
                                            selected: selected,
                                            selectedColor: primary,
                                            onSelected: (_) async {
                                              _applyState(() => _wirdGoal = g);
                                              setSheetState(() {});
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
      searchCtrl.dispose();
      pageJumpCtrl.dispose();
    });
  }

}
