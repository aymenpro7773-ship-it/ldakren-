part of '../quran_tab.dart';

// نافذة اختيار سورة التسميع وإعدادات التسميع والحزمة القرآنية المحلية

extension _QuranReciteSheetsExt on _QuranScreenState {
  void _openReciteSurahPicker(Color primary) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF141D1B) : Colors.white;
    final ink = isDark ? const Color(0xFFEAF3F0) : const Color(0xFF182421);
    final sub = isDark ? Colors.white60 : const Color(0xFF5D6D69);
    const teal = Color(0xFF0F766E);
    String query = '';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (ctx, setSheetState) {
            final trimmed = _normalizeSearchText(query);
            final list = trimmed.isEmpty
                ? _surahs
                : _surahs.where((s) =>
                    _normalizeSearchText(s.name).contains(trimmed) ||
                    s.number.toString() == trimmed).toList();
            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.72,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'اختر سورة لبدء التسميع أو التلقين',
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      decoration: InputDecoration(
                        hintText: 'ابحث باسم السورة أو رقمها...',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onChanged: (v) => setSheetState(() => query = v),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: ListView.separated(
                        itemCount: list.length,
                        separatorBuilder: (_, __) => Divider(height: 1, color: primary.withOpacity(0.10)),
                        itemBuilder: (_, idx) {
                          final s = list[idx];
                          return ListTile(
                            dense: true,
                            leading: CircleAvatar(
                              radius: 16,
                              backgroundColor: teal.withOpacity(0.12),
                              child: Text(
                                _toArabicDigits(s.number),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: teal,
                                ),
                              ),
                            ),
                            title: Text(
                              'سورة ${s.name}',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 13.8,
                                fontWeight: FontWeight.w600,
                                color: ink,
                              ),
                            ),
                            subtitle: Text(
                              '${_toArabicDigits(s.ayahsCount)} آية • صفحة ${_toArabicDigits(s.startPage)}',
                              style: TextStyle(fontSize: 11, color: sub),
                            ),
                            trailing: const Icon(Icons.mic_rounded, color: teal, size: 20),
                            onTap: () async {
                              Navigator.pop(ctx);
                              _jumpToPage(s.startPage);
                              await _ensurePageLoaded(s.startPage);
                              final ayahs = _pageMemoryCache[s.startPage];
                              final target = _firstAyahOfSurahOnPage(ayahs, s.number);
                              if (target != null && mounted) {
                                await _startRecitingFromAyah(target);
                              }
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _openReciteSettingsSheet(Color primary, {_QuranAyah? startAyah}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF141D1B) : Colors.white;
    final ink = isDark ? const Color(0xFFEAF3F0) : const Color(0xFF182421);
    final sub = isDark ? Colors.white60 : const Color(0xFF5D6D69);
    const teal = Color(0xFF0F766E);

    final pageAyahs = _pageMemoryCache[_currentPage];
    final pageSurahs = _surahsOnPage(_currentPage, pageAyahs);
    int selectedSurahNum =
        startAyah?.surahNumber ?? _reciteAyah?.surahNumber ?? pageSurahs.first.number;
    bool showAdvanced = false;

    bool settingsSheetOpen = true;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final maxH = MediaQuery.of(ctx).size.height * 0.84;
            final ayahReciter = _resolveAyahReciter();
            final targetStartAyah = startAyah != null && startAyah.surahNumber == selectedSurahNum
                ? startAyah
                : _firstAyahOfSurahOnPage(pageAyahs, selectedSurahNum);
            const gold = Color(0xFFD97706);

            return Directionality(
              textDirection: TextDirection.rtl,
              child: SafeArea(
                top: true,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxH),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            width: 40,
                            height: 4,
                            decoration: BoxDecoration(
                              color: sub.withOpacity(0.35),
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
                                color: teal.withOpacity(0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(Icons.mic_rounded, color: teal, size: 22),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'التسميع',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: ink,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: gold.withOpacity(0.14),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Text(
                                '⭐ ${_toArabicDigits(_reciteTotalPoints)}',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: gold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.close_rounded, color: sub),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (_reciteLastPage != null &&
                            _reciteLastAyahKey != null &&
                            _reciteLastSurahNum != null &&
                            _reciteLastAyahNum != null) ...[
                          Material(
                            color: gold.withOpacity(isDark ? 0.16 : 0.09),
                            borderRadius: BorderRadius.circular(14),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () async {
                                Navigator.pop(ctx);
                                final int rPage = _reciteLastPage!.clamp(1, _totalPages);
                                final String rKey = _reciteLastAyahKey!;
                                await _ensurePageLoaded(rPage);
                                final list = _pageMemoryCache[rPage] ?? const <_QuranAyah>[];
                                _QuranAyah? target;
                                for (final a in list) {
                                  if (a.key == rKey) {
                                    target = a;
                                    break;
                                  }
                                }
                                target ??= list.isNotEmpty ? list.first : null;
                                if (target != null && mounted) {
                                  _jumpToPage(rPage);
                                  await _startRecitingFromAyah(target);
                                }
                              },
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: gold.withOpacity(0.40)),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(Icons.history_rounded, color: gold, size: 22),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'متابعة التسميع من حيث توقفت',
                                            style: AppTheme.resolveFontStyle(
                                              widget.fontFamily,
                                              fontSize: 13.0,
                                              fontWeight: FontWeight.bold,
                                              color: ink,
                                            ),
                                          ),
                                          Text(
                                            'سورة ${_surahByNumber(_reciteLastSurahNum!).name} • آية ${_toArabicDigits(_reciteLastAyahNum!)} • صفحة ${_toArabicDigits(_reciteLastPage!)}',
                                            style: AppTheme.resolveFontStyle(
                                              widget.fontFamily,
                                              fontSize: 11.4,
                                              color: sub,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(Icons.play_arrow_rounded, color: gold, size: 24),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (pageSurahs.length > 1) ...[
                          Wrap(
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
                                          : ink,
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
                          const SizedBox(height: 10),
                        ],
                        // ١. اختيار السورة
                        Material(
                          color: primary.withOpacity(isDark ? 0.14 : 0.07),
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              Navigator.pop(ctx);
                              _openReciteSurahPicker(primary);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: primary.withOpacity(0.25)),
                              ),
                              child: Row(
                                children: [
                                  Icon(Icons.menu_book_rounded, color: primary, size: 22),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'السورة',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 11.2,
                                            color: sub,
                                          ),
                                        ),
                                        Text(
                                          'سورة ${_surahByNumber(selectedSurahNum).name}',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 13.8,
                                            fontWeight: FontWeight.bold,
                                            color: ink,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    'تغيير',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 11.8,
                                      fontWeight: FontWeight.bold,
                                      color: primary,
                                    ),
                                  ),
                                  Icon(Icons.keyboard_arrow_left_rounded, color: primary, size: 20),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        // ٢. اختيار قارئ الرد / المعلّم (مستقل عن قارئ التلاوة)
                        Material(
                          color: teal.withOpacity(isDark ? 0.14 : 0.07),
                          borderRadius: BorderRadius.circular(14),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              _openAudioReciterSheet(
                                primary,
                                forReciteReply: true,
                                onReplyReciterChanged: () {
                                  if (settingsSheetOpen && ctx.mounted) {
                                    setSheetState(() {});
                                  }
                                },
                              );
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: teal.withOpacity(0.25)),
                              ),
                              child: Row(
                                children: [
                                  const Icon(Icons.school_rounded, color: teal, size: 22),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'قارئ الرد والمعلّم',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 11.2,
                                            color: sub,
                                          ),
                                        ),
                                        Text(
                                          ayahReciter.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontSize: 13.4,
                                            fontWeight: FontWeight.bold,
                                            color: ink,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    'تغيير',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 11.8,
                                      fontWeight: FontWeight.bold,
                                      color: teal,
                                    ),
                                  ),
                                  const Icon(Icons.keyboard_arrow_left_rounded, color: teal, size: 20),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        // بطاقة التسميع القرآني الخفيف بدون نت (Abdou/quran-asr-tiny ~19 ميجابايت، تحميل اختياري لمرة واحدة)
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: _localAsrDownloaded
                                ? teal.withOpacity(isDark ? 0.16 : 0.08)
                                : (isDark
                                    ? Colors.white.withOpacity(0.05)
                                    : const Color(0xFFF3F8F6)),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _localAsrDownloaded
                                  ? teal.withOpacity(0.42)
                                  : sub.withOpacity(0.22),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    _localAsrDownloaded
                                        ? Icons.offline_pin_rounded
                                        : Icons.download_for_offline_rounded,
                                    color: _localAsrDownloaded ? teal : primary,
                                    size: 21,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _localAsrDownloaded
                                          ? 'المحرك القرآني الخفيف بدون نت مفعّل ✓'
                                          : 'محرك قرآني خفيف بدون نت (اختياري)',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 12.6,
                                        fontWeight: FontWeight.bold,
                                        color: _localAsrDownloaded ? teal : ink,
                                      ),
                                    ),
                                  ),
                                  if (_localAsrDownloaded && !_localAsrDownloading)
                                    IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: 'حذف النموذج لتوفير المساحة',
                                      icon: Icon(
                                        Icons.delete_outline_rounded,
                                        size: 19,
                                        color: sub,
                                      ),
                                      onPressed: () =>
                                          unawaited(_confirmDeleteLocalAsr(ctx, setSheetState)),
                                    ),
                                ],
                              ),
                              if (_localAsrDownloading) ...[
                                const SizedBox(height: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: _localAsrDownloadProgress > 0
                                        ? _localAsrDownloadProgress
                                        : null,
                                    minHeight: 7,
                                    backgroundColor: teal.withOpacity(0.16),
                                    valueColor:
                                        const AlwaysStoppedAnimation<Color>(teal),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${(_localAsrReceivedBytes / (1024 * 1024)).toStringAsFixed(1)} / ${(_localAsrTotalBytes / (1024 * 1024)).toStringAsFixed(1)} ميجا (${(_localAsrDownloadProgress * 100).round()}%)',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 11.2,
                                          color: sub,
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        foregroundColor: Colors.redAccent,
                                      ),
                                      onPressed: () {
                                        OfflineQuranAsrService.instance
                                            .cancelDownload();
                                      },
                                      child: const Text('إلغاء'),
                                    ),
                                  ],
                                ),
                              ] else if (_localAsrDownloaded) ...[
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        _reciteUseLocalAsr
                                            ? 'مفعّل تلقائياً بنت وبدون نت (~١٩ ميجا) بدقة قرآنية مخصّصة.'
                                            : 'مُحمّل — موقوف مؤقتاً باختيارك (يعمل الآن بمحرك الجهاز).',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 11.2,
                                          color: sub,
                                        ),
                                      ),
                                    ),
                                    Switch.adaptive(
                                      activeColor: teal,
                                      value: _reciteUseLocalAsr,
                                      onChanged: (v) {
                                        _applyState(() {
                                          _reciteUseLocalAsr = v;
                                          _localAsrUserDisabled = !v;
                                        });
                                        setSheetState(() {});
                                        unawaited(_persistRecitePrefs());
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: teal,
                                    side: BorderSide(color: teal.withOpacity(0.45)),
                                    padding: const EdgeInsets.symmetric(vertical: 7),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                  icon: const Icon(Icons.verified_user_rounded, size: 17),
                                  label: Text(
                                    'إثبات التعرّف على الحزمة وفحص المحرك الآن',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 11.8,
                                      fontWeight: FontWeight.bold,
                                      color: teal,
                                    ),
                                  ),
                                  onPressed: () async {
                                    setSheetState(() {
                                      _localAsrStatusMsg = 'جاري فحص الملفات وتهيئة المحرك...';
                                    });
                                    final check = await OfflineQuranAsrService.instance
                                        .verifyEngineHealth();
                                    if (!mounted) return;
                                    _applyState(() {
                                      _localAsrStatusMsg = check.summary;
                                    });
                                    try {
                                      setSheetState(() {});
                                    } catch (_) {}
                                  },
                                ),
                              ] else ...[
                                const SizedBox(height: 4),
                                Text(
                                  _localAsrStatusMsg ??
                                      'تحميل اختياري لمرة واحدة (~١٩ ميجابايت فقط) لنموذج قرآني خفيف يعمل بدون إنترنت وبتعرّف أدق على الكلمات القرآنية.',
                                  style: AppTheme.resolveFontStyle(
                                    widget.fontFamily,
                                    fontSize: 11.2,
                                    color: sub,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: teal,
                                    side: const BorderSide(color: teal),
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 9),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                  ),
                                  icon: const Icon(Icons.download_rounded, size: 18),
                                  label: Text(
                                    'تحميل المحرك القرآني الخفيف (~١٩ ميجا)',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.bold,
                                      color: teal,
                                    ),
                                  ),
                                  onPressed: () =>
                                      unawaited(_startLocalAsrDownload(setSheetState)),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        // ٣. طريقة التسميع (مبسّطة وواضحة)
                        Text(
                          'طريقة التسميع',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontSize: 13.2,
                            fontWeight: FontWeight.bold,
                            color: ink,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            for (final mode in const <_ReciteScopeMode>[
                              _ReciteScopeMode.ayahByAyah,
                              _ReciteScopeMode.continuous,
                              _ReciteScopeMode.fullPage,
                              _ReciteScopeMode.fullSurah,
                              _ReciteScopeMode.talqeen,
                            ])
                              ChoiceChip(
                                selected: _reciteScopeMode == mode,
                                label: Text(
                                  mode.label,
                                  style: AppTheme.resolveFontStyle(
                                    widget.fontFamily,
                                    fontSize: 12.2,
                                    fontWeight: FontWeight.bold,
                                    color: _reciteScopeMode == mode ? Colors.white : ink,
                                  ),
                                ),
                                selectedColor: teal,
                                backgroundColor: teal.withOpacity(0.08),
                                side: BorderSide(
                                  color: _reciteScopeMode == mode
                                      ? teal
                                      : teal.withOpacity(0.20),
                                ),
                                onSelected: (_) {
                                  _applyState(() => _reciteScopeMode = mode);
                                  setSheetState(() {});
                                  unawaited(_persistRecitePrefs());
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _reciteScopeMode.desc,
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontSize: 11.5,
                            color: sub,
                          ),
                        ),
                        if (_reciteScopeMode != _ReciteScopeMode.guidedFollow) ...[
                          const SizedBox(height: 16),
                          Text(
                            'إخفاء النص',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 13.2,
                              fontWeight: FontWeight.bold,
                              color: ink,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final hm in const <_ReciteHideMode>[
                                _ReciteHideMode.none,
                                _ReciteHideMode.halfAyah,
                                _ReciteHideMode.currentAyah,
                                _ReciteHideMode.fullPage,
                              ])
                                ChoiceChip(
                                  selected: _reciteHideMode == hm,
                                  label: Text(
                                    hm.label,
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: _reciteHideMode == hm ? Colors.white : ink,
                                    ),
                                  ),
                                  selectedColor: primary,
                                  backgroundColor: primary.withOpacity(0.07),
                                  side: BorderSide(
                                    color: _reciteHideMode == hm
                                        ? primary
                                        : primary.withOpacity(0.18),
                                  ),
                                  onSelected: (_) {
                                    _applyState(() {
                                      _reciteHideMode = hm;
                                      if (hm != _ReciteHideMode.none) {
                                        _reciteLastNonZeroHideMode = hm;
                                      }
                                      _reciteHideWords = hm != _ReciteHideMode.none;
                                      _reciteRevealedIndices.clear();
                                      _reciteSlightDiffIndices.clear();
                                    });
                                    setSheetState(() {});
                                    unawaited(_persistRecitePrefs());
                                  },
                                ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            FilterChip(
                              selected: _reciteVibrateOnMistake,
                              label: Text(
                                'اهتزاز عند الخطأ',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w600,
                                  color: _reciteVibrateOnMistake ? Colors.white : ink,
                                ),
                              ),
                              selectedColor: teal,
                              checkmarkColor: Colors.white,
                              backgroundColor: teal.withOpacity(0.08),
                              onSelected: (v) {
                                _applyState(() => _reciteVibrateOnMistake = v);
                                setSheetState(() {});
                                unawaited(_persistRecitePrefs());
                              },
                            ),
                            FilterChip(
                              selected: _reciteSilentCorrection,
                              label: Text(
                                'تصحيح صامت بدون صوت',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w600,
                                  color: _reciteSilentCorrection ? Colors.white : ink,
                                ),
                              ),
                              selectedColor: primary,
                              checkmarkColor: Colors.white,
                              backgroundColor: primary.withOpacity(0.07),
                              onSelected: (v) {
                                _applyState(() => _reciteSilentCorrection = v);
                                setSheetState(() {});
                                unawaited(_persistRecitePrefs());
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        // زر البدء الرئيسي واضح وفوري بضغطة واحدة
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: teal,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () async {
                            Navigator.pop(ctx);
                            var target = targetStartAyah;
                            if (target == null) {
                              await _ensurePageLoaded(_currentPage);
                              target = _firstAyahOfSurahOnPage(
                                _pageMemoryCache[_currentPage],
                                selectedSurahNum,
                              );
                            }
                            if (target != null && mounted) {
                              await _startRecitingFromAyah(target);
                            }
                          },
                          icon: const Icon(Icons.mic_rounded, size: 22),
                          label: Text(
                            _reciteScopeMode == _ReciteScopeMode.talqeen
                                ? 'ابدأ التلقين الآن'
                                : 'ابدأ التسميع الآن',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                        ),
                        const SizedBox(height: 10),
                        InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => setSheetState(() => showAdvanced = !showAdvanced),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                Icon(Icons.tune_rounded, size: 18, color: sub),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    'خيارات إضافية',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: sub,
                                    ),
                                  ),
                                ),
                                Icon(
                                  showAdvanced
                                      ? Icons.keyboard_arrow_up_rounded
                                      : Icons.keyboard_arrow_down_rounded,
                                  color: sub,
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (showAdvanced) ...[
                          const Divider(height: 10),
                          ChoiceChip(
                            selected: _reciteScopeMode == _ReciteScopeMode.guidedFollow,
                            label: Text(
                              _ReciteScopeMode.guidedFollow.label,
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: _reciteScopeMode == _ReciteScopeMode.guidedFollow
                                    ? Colors.white
                                    : ink,
                              ),
                            ),
                            selectedColor: teal,
                            onSelected: (_) {
                              _applyState(() => _reciteScopeMode = _ReciteScopeMode.guidedFollow);
                              setSheetState(() {});
                              unawaited(_persistRecitePrefs());
                            },
                          ),
                          const SizedBox(height: 8),
                          if (_reciteScopeMode != _ReciteScopeMode.guidedFollow) ...[
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                for (final hm in const <_ReciteHideMode>[
                                  _ReciteHideMode.firstWordOnly,
                                  _ReciteHideMode.firstTwoWords,
                                  _ReciteHideMode.halfPage,
                                ])
                                  ChoiceChip(
                                    selected: _reciteHideMode == hm,
                                    label: Text(
                                      hm.label,
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 11.5,
                                        color: _reciteHideMode == hm
                                            ? Colors.white
                                            : ink,
                                      ),
                                    ),
                                    selectedColor: primary,
                                    onSelected: (_) {
                                      _applyState(() {
                                        _reciteHideMode = hm;
                                        _reciteLastNonZeroHideMode = hm;
                                        _reciteHideWords = true;
                                        _reciteRevealedIndices.clear();
                                        _reciteSlightDiffIndices.clear();
                                      });
                                      setSheetState(() {});
                                      unawaited(_persistRecitePrefs());
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 8),
                          ],
                          if (_reciteScopeMode == _ReciteScopeMode.talqeen) ...[
                            Text(
                              'تكرار الآية بالتلقين وسرعته:',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: ink,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final rep in <int>[1, 2, 3, 5])
                                  ChoiceChip(
                                    selected: _reciteTalqeenRepeats == rep,
                                    label: Text('${_toArabicDigits(rep)}×'),
                                    selectedColor: primary,
                                    onSelected: (_) {
                                      _applyState(() => _reciteTalqeenRepeats = rep);
                                      setSheetState(() {});
                                      unawaited(_persistRecitePrefs());
                                    },
                                  ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 8,
                              children: [
                                for (final spd in <double>[0.75, 1.0, 1.25])
                                  ChoiceChip(
                                    selected: (_reciteAudioRate - spd).abs() < 0.01,
                                    label: Text(
                                      spd == 0.75
                                          ? 'بطيء'
                                          : spd == 1.0
                                              ? 'طبيعي'
                                              : 'أسرع',
                                    ),
                                    selectedColor: primary,
                                    onSelected: (_) {
                                      _applyState(() => _reciteAudioRate = spd);
                                      setSheetState(() {});
                                      unawaited(_persistRecitePrefs());
                                    },
                                  ),
                              ],
                            ),
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              activeColor: teal,
                              title: Text(
                                'استماع وترديد بدون ميكروفون',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 12.5,
                                  color: ink,
                                ),
                              ),
                              value: _reciteTalqeenListenOnly,
                              onChanged: (v) {
                                _applyState(() => _reciteTalqeenListenOnly = v);
                                setSheetState(() {});
                                unawaited(_persistRecitePrefs());
                              },
                            ),
                          ],
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            activeColor: teal,
                            title: Text(
                              'إعادة الآية كاملة عند الخطأ (بدل موضع الكلمة)',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 12.2,
                                color: ink,
                              ),
                            ),
                            value: _reciteFullAyahOnMistake,
                            onChanged: (v) {
                              _applyState(() => _reciteFullAyahOnMistake = v);
                              setSheetState(() {});
                              unawaited(_persistRecitePrefs());
                            },
                          ),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            activeColor: teal,
                            title: Text(
                              'التصحيح الصوتي التلقائي عند الخطأ',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 12.5,
                                color: ink,
                              ),
                            ),
                            value: _reciteAutoCorrectOnMistake,
                            onChanged: (v) {
                              _applyState(() => _reciteAutoCorrectOnMistake = v);
                              setSheetState(() {});
                              unawaited(_persistRecitePrefs());
                            },
                          ),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            activeColor: teal,
                            title: Text(
                              'إكمال الاستماع تلقائياً بعد التصحيح',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 12.5,
                                color: ink,
                              ),
                            ),
                            value: _reciteAutoResumeAfterCorrect,
                            onChanged: (v) {
                              _applyState(() => _reciteAutoResumeAfterCorrect = v);
                              setSheetState(() {});
                              unawaited(_persistRecitePrefs());
                            },
                          ),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            activeColor: teal,
                            title: Text(
                              'تلميح بالحرف الأول للكلمات المخفية',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 12.5,
                                color: ink,
                              ),
                            ),
                            value: _reciteHintFirstLetter,
                            onChanged: (v) {
                              _applyState(() => _reciteHintFirstLetter = v);
                              setSheetState(() {});
                              unawaited(_persistRecitePrefs());
                            },
                          ),
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              _reciteEngineLabel(),
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 11.2,
                                color: sub,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(() {
      settingsSheetOpen = false;
    });
  }

}
