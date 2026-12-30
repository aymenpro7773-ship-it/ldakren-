part of '../quran_tab.dart';

// نافذة اختيار سورة التسميع وإعدادات التسميع والحزمة القرآنية المحلية

extension _QuranReciteSheetsExt on _QuranScreenState {
  void _openReciteSurahPicker(Color primary) {
    if (_isReciteListening) {
      _pauseRecitingOnLeave(updateUi: true);
    }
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
                      (_isMemTestMode && !_isReciteMode)
                          ? 'ابحث واختر سورة لاختبار حفظك'
                          : 'ابحث واختر سورة لبدء التسميع أو التلقين',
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
                            trailing: Icon(
                              (_isMemTestMode && !_isReciteMode)
                                  ? Icons.visibility_off_rounded
                                  : Icons.mic_rounded,
                              color: teal,
                              size: 20,
                            ),
                            onTap: () async {
                              final bool stayInMemTest =
                                  _isMemTestMode && !_isReciteMode;
                              Navigator.pop(ctx);
                              _jumpToPage(s.startPage);
                              await _ensurePageLoaded(s.startPage);
                              if (!mounted) return;
                              if (stayInMemTest) {
                                _applyState(() {
                                  _reciteAyah = null;
                                  _memTestRevealedAyahKeys.clear();
                                  _selectedAyah = null;
                                });
                              } else {
                                final ayahs = _pageMemoryCache[s.startPage];
                                final target =
                                    _firstAyahOfSurahOnPage(ayahs, s.number);
                                if (target != null) {
                                  await _startRecitingFromAyah(target);
                                }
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
    if (_isReciteListening) {
      _pauseRecitingOnLeave(updateUi: true);
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF141D1B) : Colors.white;
    final cardBg = isDark ? const Color(0xFF1B2724) : const Color(0xFFF8FAFC);
    final cardBorder = isDark ? Colors.white12 : const Color(0xFFE2E8F0);
    final ink = isDark ? const Color(0xFFEAF3F0) : const Color(0xFF182421);
    final sub = isDark ? Colors.white60 : const Color(0xFF5D6D69);
    const teal = Color(0xFF0F766E);
    const gold = Color(0xFFD97706);

    final pageAyahs = _pageMemoryCache[_currentPage];
    final pageSurahs = _surahsOnPage(_currentPage, pageAyahs);
    int selectedSurahNum =
        startAyah?.surahNumber ?? _reciteAyah?.surahNumber ?? pageSurahs.first.number;
    int activeTab = 0; // 0: البدء | 1: الأسلوب | 2: المحرك
    bool showAdvanced = false;
    bool settingsSheetOpen = true;

    Widget buildSegmentedTab({
      required int tabIdx,
      required String label,
      required IconData icon,
      required StateSetter setSheetState,
    }) {
      final bool selected = activeTab == tabIdx;
      return Expanded(
        child: Material(
          color: selected ? teal : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          child: InkWell(
            borderRadius: BorderRadius.circular(11),
            onTap: () => setSheetState(() => activeTab = tabIdx),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: selected ? Colors.white : (isDark ? Colors.white70 : sub),
                  ),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontSize: 12.6,
                        fontWeight: FontWeight.bold,
                        color: selected ? Colors.white : (isDark ? Colors.white70 : ink),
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
            final maxH = MediaQuery.of(ctx).size.height * 0.86;
            final ayahReciter = _resolveAyahReciter();
            final targetStartAyah =
                startAyah != null && startAyah.surahNumber == selectedSurahNum
                    ? startAyah
                    : _firstAyahOfSurahOnPage(pageAyahs, selectedSurahNum);
            final bool offlineReady = _localAsrDownloaded && _reciteUseLocalAsr;
            final bool hasResume = _reciteLastPage != null &&
                _reciteLastAyahKey != null &&
                _reciteLastSurahNum != null &&
                _reciteLastAyahNum != null;

            return Directionality(
              textDirection: TextDirection.rtl,
              child: SafeArea(
                top: true,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxH),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // الرأس الثابت: شارة الميكروفون + العنوان + شارة النقاط الذهبية + إغلاق
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 12, 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Center(
                              child: Container(
                                width: 42,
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
                                    color: teal.withOpacity(0.16),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.mic_rounded,
                                    color: teal,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'التسميع والتلقين',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 17.5,
                                      fontWeight: FontWeight.bold,
                                      color: ink,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: gold.withOpacity(isDark ? 0.22 : 0.14),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Text(
                                    '⭐ ${_toArabicDigits(_reciteTotalPoints)}',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 12.2,
                                      fontWeight: FontWeight.bold,
                                      color: gold,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(Icons.close_rounded, color: sub),
                                  onPressed: () => Navigator.pop(ctx),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            // شريط التبويبات الثلاثي: البدء | الأسلوب | المحرك
                            Container(
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? const Color(0xFF1F2B28)
                                    : const Color(0xFFF1F5F9),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: cardBorder),
                              ),
                              child: Row(
                                children: [
                                  buildSegmentedTab(
                                    tabIdx: 0,
                                    label: 'البدء',
                                    icon: Icons.play_circle_outline_rounded,
                                    setSheetState: setSheetState,
                                  ),
                                  buildSegmentedTab(
                                    tabIdx: 1,
                                    label: 'الأسلوب',
                                    icon: Icons.tune_rounded,
                                    setSheetState: setSheetState,
                                  ),
                                  buildSegmentedTab(
                                    tabIdx: 2,
                                    label: 'المحرك',
                                    icon: Icons.graphic_eq_rounded,
                                    setSheetState: setSheetState,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // محتوى التبويب المحدد
                      Flexible(
                        fit: FlexFit.loose,
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (activeTab == 0) ...[
                                // ١. بطاقة متابعة من حيث توقفت (ذهبية/كهرمانية)
                                if (hasResume) ...[
                                  Material(
                                    color: isDark
                                        ? const Color(0xFF3A2E1A)
                                        : const Color(0xFFFFFBEB),
                                    borderRadius: BorderRadius.circular(16),
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(16),
                                      onTap: () async {
                                        Navigator.pop(ctx);
                                        final int rPage =
                                            _reciteLastPage!.clamp(1, _totalPages);
                                        final String rKey = _reciteLastAyahKey!;
                                        await _ensurePageLoaded(rPage);
                                        final list = _pageMemoryCache[rPage] ??
                                            const <_QuranAyah>[];
                                        _QuranAyah? target;
                                        for (final a in list) {
                                          if (a.key == rKey) {
                                            target = a;
                                            break;
                                          }
                                        }
                                        target ??=
                                            list.isNotEmpty ? list.first : null;
                                        if (target != null && mounted) {
                                          _jumpToPage(rPage);
                                          await _startRecitingFromAyah(target);
                                        }
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 14,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(16),
                                          border: Border.all(
                                            color: gold.withOpacity(isDark ? 0.55 : 0.45),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            const Icon(
                                              Icons.history_rounded,
                                              color: gold,
                                              size: 24,
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'متابعة من حيث توقفت',
                                                    style: AppTheme.resolveFontStyle(
                                                      widget.fontFamily,
                                                      fontSize: 14.2,
                                                      fontWeight: FontWeight.bold,
                                                      color: ink,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    'سورة ${_surahByNumber(_reciteLastSurahNum!).name} • آية ${_toArabicDigits(_reciteLastAyahNum!)} • ص ${_toArabicDigits(_reciteLastPage!)}',
                                                    style: AppTheme.resolveFontStyle(
                                                      widget.fontFamily,
                                                      fontSize: 12.0,
                                                      color: sub,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const Icon(
                                              Icons.play_arrow_rounded,
                                              color: gold,
                                              size: 26,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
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

                                // ٢. البطاقة المجمّعة: السورة المختارة + قارئ التصحيح والمعلّم
                                Container(
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(18),
                                    border: Border.all(color: cardBorder),
                                  ),
                                  child: Column(
                                    children: [
                                      InkWell(
                                        borderRadius: const BorderRadius.vertical(
                                          top: Radius.circular(18),
                                        ),
                                        onTap: () {
                                          Navigator.pop(ctx);
                                          _openReciteSurahPicker(primary);
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 14,
                                          ),
                                          child: Row(
                                            children: [
                                              const Icon(
                                                Icons.auto_stories_rounded,
                                                color: Color(0xFF2DD4BF),
                                                size: 22,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      'سورة ${_surahByNumber(selectedSurahNum).name}',
                                                      style: AppTheme.resolveFontStyle(
                                                        widget.fontFamily,
                                                        fontSize: 14.5,
                                                        fontWeight: FontWeight.bold,
                                                        color: ink,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      'السورة المختارة للبدء',
                                                      style: AppTheme.resolveFontStyle(
                                                        widget.fontFamily,
                                                        fontSize: 11.6,
                                                        color: sub,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Text(
                                                'تغيير ▾',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontSize: 12.2,
                                                  fontWeight: FontWeight.bold,
                                                  color: const Color(0xFF2DD4BF),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                      Divider(
                                        height: 1,
                                        indent: 16,
                                        endIndent: 16,
                                        color: cardBorder,
                                      ),
                                      InkWell(
                                        borderRadius: const BorderRadius.vertical(
                                          bottom: Radius.circular(18),
                                        ),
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
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 14,
                                          ),
                                          child: Row(
                                            children: [
                                              const Icon(
                                                Icons.school_rounded,
                                                color: Color(0xFF2DD4BF),
                                                size: 22,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      ayahReciter.name,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: AppTheme.resolveFontStyle(
                                                        widget.fontFamily,
                                                        fontSize: 14.0,
                                                        fontWeight: FontWeight.bold,
                                                        color: ink,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      'قارئ التصحيح والمعلّم',
                                                      style: AppTheme.resolveFontStyle(
                                                        widget.fontFamily,
                                                        fontSize: 11.6,
                                                        color: sub,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              Text(
                                                'تغيير ▾',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontSize: 12.2,
                                                  fontWeight: FontWeight.bold,
                                                  color: const Color(0xFF2DD4BF),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 12),

                                // ٣. شريط الملخص الأخضر: الوضع • الإخفاء • بدون نت + زر تعديل
                                Material(
                                  color: isDark
                                      ? const Color(0xFF14312C)
                                      : const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(15),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(15),
                                    onTap: () => setSheetState(() => activeTab = 1),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 13,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(15),
                                        border: Border.all(
                                          color: teal.withOpacity(isDark ? 0.55 : 0.30),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.auto_awesome_rounded,
                                            color: Color(0xFF2DD4BF),
                                            size: 20,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              'الوضع: ${_reciteScopeMode.label} • الإخفاء: ${_reciteHideMode.label} • ${offlineReady ? "بدون نت ✓" : "محرك الجهاز"}',
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: AppTheme.resolveFontStyle(
                                                widget.fontFamily,
                                                fontSize: 12.2,
                                                fontWeight: FontWeight.bold,
                                                color: isDark
                                                    ? Colors.white
                                                    : const Color(0xFF065F46),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            'تعديل',
                                            style: AppTheme.resolveFontStyle(
                                              widget.fontFamily,
                                              fontSize: 12.4,
                                              fontWeight: FontWeight.bold,
                                              color: const Color(0xFF2DD4BF),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),

                                // ٤. البطاقة البنفسجية: كيف تريد أن تقرأ؟ • دليل الأوضاع
                                Material(
                                  color: isDark
                                      ? const Color(0xFF252441)
                                      : const Color(0xFFF3EFFB),
                                  borderRadius: BorderRadius.circular(16),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(16),
                                    onTap: () {
                                      Navigator.pop(ctx);
                                      _openHowToReadSheet(
                                        primary,
                                        startAyah: targetStartAyah,
                                      );
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 14,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(16),
                                        border: Border.all(
                                          color: const Color(0xFF7C3AED)
                                              .withOpacity(isDark ? 0.50 : 0.25),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          const Icon(
                                            Icons.school_rounded,
                                            color: Color(0xFFA78BFA),
                                            size: 24,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'كيف تريد أن تقرأ؟ • دليل الأوضاع',
                                                  style: AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 13.6,
                                                    fontWeight: FontWeight.bold,
                                                    color: isDark
                                                        ? const Color(0xFFEDE9FE)
                                                        : const Color(0xFF2E1E5B),
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  _reciteLessonDone
                                                      ? 'شرح مصوّر وإعادة الاختبار وتخصيص طريقتك'
                                                      : 'شرح مصوّر واختبار قصير لاختيار طريقتك',
                                                  style: AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 11.4,
                                                    color: sub,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          Icon(
                                            Icons.chevron_left_rounded,
                                            color: isDark
                                                ? Colors.white60
                                                : const Color(0xFF5B4B8A),
                                            size: 22,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ] else if (activeTab == 1) ...[
                                // تبويب الأسلوب: التسميع الذكي / التلقين + الإخفاء + خيارات إضافية
                                Row(
                                  children: [
                                    Expanded(
                                      child: _modernModeCard(
                                        title: 'التسميع الذكي',
                                        subtitle: 'شاشة بيضاء تخفي الآيات',
                                        icon: Icons.mic_rounded,
                                        color: teal,
                                        selected: _reciteScopeMode !=
                                            _ReciteScopeMode.talqeen,
                                        isDark: isDark,
                                        onTap: () {
                                          _applyState(() {
                                            if (_reciteScopeMode ==
                                                _ReciteScopeMode.talqeen) {
                                              _reciteScopeMode =
                                                  _ReciteScopeMode.continuous;
                                            }
                                          });
                                          setSheetState(() {});
                                          unawaited(_persistRecitePrefs());
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: _modernModeCard(
                                        title: 'التلقين (المعلم)',
                                        subtitle: 'استمع ثم ردّد الآية',
                                        icon: Icons.school_rounded,
                                        color: const Color(0xFF2563EB),
                                        selected: _reciteScopeMode ==
                                            _ReciteScopeMode.talqeen,
                                        isDark: isDark,
                                        onTap: () {
                                          _applyState(() => _reciteScopeMode =
                                              _ReciteScopeMode.talqeen);
                                          setSheetState(() {});
                                          unawaited(_persistRecitePrefs());
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                                if (_reciteScopeMode ==
                                    _ReciteScopeMode.talqeen) ...[
                                  const SizedBox(height: 10),
                                  Container(
                                    padding: const EdgeInsets.all(11),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF2563EB)
                                          .withOpacity(isDark ? 0.16 : 0.07),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: const Color(0xFF2563EB)
                                            .withOpacity(0.30),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            const Icon(Icons.repeat_rounded,
                                                size: 17,
                                                color: Color(0xFF2563EB)),
                                            const SizedBox(width: 6),
                                            Text(
                                              'كم مرة يلقّنك المعلّم الآية؟',
                                              style: AppTheme.resolveFontStyle(
                                                widget.fontFamily,
                                                fontSize: 12.6,
                                                fontWeight: FontWeight.bold,
                                                color: ink,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 7),
                                        Wrap(
                                          spacing: 7,
                                          runSpacing: 6,
                                          children: [
                                            for (final rep in const <int>[
                                              1,
                                              2,
                                              3,
                                              5,
                                              7,
                                              10,
                                            ])
                                              ChoiceChip(
                                                selected:
                                                    _reciteTalqeenRepeats == rep,
                                                label: Text(
                                                  rep == 1
                                                      ? 'مرة'
                                                      : '${_toArabicDigits(rep)}×',
                                                  style:
                                                      AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 12.0,
                                                    fontWeight: FontWeight.bold,
                                                    color:
                                                        _reciteTalqeenRepeats ==
                                                                rep
                                                            ? Colors.white
                                                            : ink,
                                                  ),
                                                ),
                                                selectedColor:
                                                    const Color(0xFF2563EB),
                                                backgroundColor: Colors.white
                                                    .withOpacity(
                                                        isDark ? 0.06 : 0.9),
                                                onSelected: (_) {
                                                  _applyState(() =>
                                                      _reciteTalqeenRepeats =
                                                          rep);
                                                  setSheetState(() {});
                                                  unawaited(
                                                      _persistRecitePrefs());
                                                },
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: ChoiceChip(
                                        selected: !_reciteFullAyahOnMistake,
                                        label: Center(
                                          child: Text(
                                            'تصحيح كلمة الخطأ فقط',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTheme.resolveFontStyle(
                                              widget.fontFamily,
                                              fontSize: 11.6,
                                              fontWeight: FontWeight.bold,
                                              color: !_reciteFullAyahOnMistake
                                                  ? Colors.white
                                                  : ink,
                                            ),
                                          ),
                                        ),
                                        selectedColor: teal,
                                        backgroundColor: teal.withOpacity(0.08),
                                        side: BorderSide(
                                          color: !_reciteFullAyahOnMistake
                                              ? teal
                                              : teal.withOpacity(0.24),
                                        ),
                                        onSelected: (_) {
                                          _applyState(() =>
                                              _reciteFullAyahOnMistake = false);
                                          setSheetState(() {});
                                          unawaited(_persistRecitePrefs());
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: ChoiceChip(
                                        selected: _reciteFullAyahOnMistake,
                                        label: Center(
                                          child: Text(
                                            'سماع الآية كاملة عند الخطأ',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: AppTheme.resolveFontStyle(
                                              widget.fontFamily,
                                              fontSize: 11.6,
                                              fontWeight: FontWeight.bold,
                                              color: _reciteFullAyahOnMistake
                                                  ? Colors.white
                                                  : ink,
                                            ),
                                          ),
                                        ),
                                        selectedColor: primary,
                                        backgroundColor:
                                            primary.withOpacity(0.08),
                                        side: BorderSide(
                                          color: _reciteFullAyahOnMistake
                                              ? primary
                                              : primary.withOpacity(0.24),
                                        ),
                                        onSelected: (_) {
                                          _applyState(() =>
                                              _reciteFullAyahOnMistake = true);
                                          setSheetState(() {});
                                          unawaited(_persistRecitePrefs());
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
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
                                            color: _reciteScopeMode == mode
                                                ? Colors.white
                                                : ink,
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
                                          _applyState(
                                              () => _reciteScopeMode = mode);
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
                                    fontSize: 11.4,
                                    color: sub,
                                  ),
                                ),
                                if (_reciteScopeMode !=
                                    _ReciteScopeMode.guidedFollow) ...[
                                  const SizedBox(height: 14),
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
                                              color: _reciteHideMode == hm
                                                  ? Colors.white
                                                  : ink,
                                            ),
                                          ),
                                          selectedColor: primary,
                                          backgroundColor:
                                              primary.withOpacity(0.07),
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
                                              _reciteHideWords =
                                                  hm != _ReciteHideMode.none;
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
                                          color: _reciteVibrateOnMistake
                                              ? Colors.white
                                              : ink,
                                        ),
                                      ),
                                      selectedColor: teal,
                                      checkmarkColor: Colors.white,
                                      backgroundColor: teal.withOpacity(0.08),
                                      onSelected: (v) {
                                        _applyState(
                                            () => _reciteVibrateOnMistake = v);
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
                                          color: _reciteSilentCorrection
                                              ? Colors.white
                                              : ink,
                                        ),
                                      ),
                                      selectedColor: primary,
                                      checkmarkColor: Colors.white,
                                      backgroundColor:
                                          primary.withOpacity(0.07),
                                      onSelected: (v) {
                                        _applyState(
                                            () => _reciteSilentCorrection = v);
                                        setSheetState(() {});
                                        unawaited(_persistRecitePrefs());
                                      },
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => setSheetState(
                                      () => showAdvanced = !showAdvanced),
                                  child: Padding(
                                    padding:
                                        const EdgeInsets.symmetric(vertical: 8),
                                    child: Row(
                                      children: [
                                        Icon(Icons.tune_rounded,
                                            size: 18, color: sub),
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
                                              : Icons
                                                  .keyboard_arrow_down_rounded,
                                          color: sub,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (showAdvanced) ...[
                                  const Divider(height: 10),
                                  ChoiceChip(
                                    selected: _reciteScopeMode ==
                                        _ReciteScopeMode.guidedFollow,
                                    label: Text(
                                      _ReciteScopeMode.guidedFollow.label,
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                        color: _reciteScopeMode ==
                                                _ReciteScopeMode.guidedFollow
                                            ? Colors.white
                                            : ink,
                                      ),
                                    ),
                                    selectedColor: teal,
                                    onSelected: (_) {
                                      _applyState(() => _reciteScopeMode =
                                          _ReciteScopeMode.guidedFollow);
                                      setSheetState(() {});
                                      unawaited(_persistRecitePrefs());
                                    },
                                  ),
                                  const SizedBox(height: 8),
                                  if (_reciteScopeMode !=
                                      _ReciteScopeMode.guidedFollow) ...[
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
                                  if (_reciteScopeMode ==
                                      _ReciteScopeMode.talqeen) ...[
                                    Text(
                                      'سرعة التلقين الصوتي:',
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
                                        for (final spd in <double>[
                                          0.75,
                                          1.0,
                                          1.25,
                                        ])
                                          ChoiceChip(
                                            selected:
                                                (_reciteAudioRate - spd).abs() <
                                                    0.01,
                                            label: Text(
                                              spd == 0.75
                                                  ? 'بطيء'
                                                  : spd == 1.0
                                                      ? 'طبيعي'
                                                      : 'أسرع',
                                            ),
                                            selectedColor: primary,
                                            onSelected: (_) {
                                              _applyState(() =>
                                                  _reciteAudioRate = spd);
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
                                        _applyState(() =>
                                            _reciteTalqeenListenOnly = v);
                                        setSheetState(() {});
                                        unawaited(_persistRecitePrefs());
                                      },
                                    ),
                                  ],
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
                                      _applyState(() =>
                                          _reciteAutoCorrectOnMistake = v);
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
                                      _applyState(() =>
                                          _reciteAutoResumeAfterCorrect = v);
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
                                      _applyState(
                                          () => _reciteHintFirstLetter = v);
                                      setSheetState(() {});
                                      unawaited(_persistRecitePrefs());
                                    },
                                  ),
                                  const Divider(height: 16),
                                  Text(
                                    'مهلة الانتقال بعد كل آية:',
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
                                    runSpacing: 6,
                                    children: [
                                      for (final opt in const <(int, String)>[
                                        (250, 'فوري'),
                                        (550, 'مريح'),
                                        (1200, 'متمهّل'),
                                        (2200, 'طويل'),
                                      ])
                                        ChoiceChip(
                                          selected:
                                              _reciteAdvanceDelayMs == opt.$1,
                                          label: Text(opt.$2),
                                          selectedColor: teal,
                                          onSelected: (_) {
                                            _applyState(() =>
                                                _reciteAdvanceDelayMs = opt.$1);
                                            setSheetState(() {});
                                            unawaited(_persistRecitePrefs());
                                          },
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    'مهلة الترديد في الاستماع بدون مايك:',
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
                                    runSpacing: 6,
                                    children: [
                                      for (final opt in const <(int, String)>[
                                        (1500, 'قصير'),
                                        (2400, 'متوسط'),
                                        (4000, 'طويل'),
                                        (6000, 'هادئ جداً'),
                                      ])
                                        ChoiceChip(
                                          selected:
                                              _reciteRepeatWaitMs == opt.$1,
                                          label: Text(opt.$2),
                                          selectedColor: primary,
                                          onSelected: (_) {
                                            _applyState(() =>
                                                _reciteRepeatWaitMs = opt.$1);
                                            setSheetState(() {});
                                            unawaited(_persistRecitePrefs());
                                          },
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  SwitchListTile.adaptive(
                                    contentPadding: EdgeInsets.zero,
                                    activeColor: teal,
                                    title: Text(
                                      'انتقال يدوي بزر "التالية" بعد كل آية',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 12.3,
                                        color: ink,
                                      ),
                                    ),
                                    value: _reciteManualNextAfterAyah,
                                    onChanged: (v) {
                                      _applyState(() =>
                                          _reciteManualNextAfterAyah = v);
                                      setSheetState(() {});
                                      unawaited(_persistRecitePrefs());
                                    },
                                  ),
                                  SwitchListTile.adaptive(
                                    contentPadding: EdgeInsets.zero,
                                    activeColor: teal,
                                    title: Text(
                                      'وضع التسهيل المتسامح مع المدود والوقفات',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 12.3,
                                        color: ink,
                                      ),
                                    ),
                                    value: _reciteLenientMode,
                                    onChanged: (v) {
                                      _applyState(() => _reciteLenientMode = v);
                                      setSheetState(() {});
                                      unawaited(_persistRecitePrefs());
                                    },
                                  ),
                                  SwitchListTile.adaptive(
                                    contentPadding: EdgeInsets.zero,
                                    activeColor: teal,
                                    title: Text(
                                      'إشارة واهتزاز لطيف عند دورك للترديد',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 12.3,
                                        color: ink,
                                      ),
                                    ),
                                    value: _reciteBeepOnTurn,
                                    onChanged: (v) {
                                      _applyState(() => _reciteBeepOnTurn = v);
                                      setSheetState(() {});
                                      unawaited(_persistRecitePrefs());
                                    },
                                  ),
                                  SwitchListTile.adaptive(
                                    contentPadding: EdgeInsets.zero,
                                    activeColor: teal,
                                    title: Text(
                                      'إظهار الآية أثناء استماع الشيخ وإخفاؤها عند الترديد',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 12.3,
                                        color: ink,
                                      ),
                                    ),
                                    value: _reciteShowWhileListening,
                                    onChanged: (v) {
                                      _applyState(() =>
                                          _reciteShowWhileListening = v);
                                      setSheetState(() {});
                                      unawaited(_persistRecitePrefs());
                                    },
                                  ),
                                ],
                              ] else ...[
                                // تبويب المحرك: ١) مربع تحميل المحرك الخفيف (~١٩ ميجا)
                                // ٢) تحته مباشرةً فقط: مربع تحميل صوت التصحيح والتلقين أوفلاين
                                // ٣) مفتاح الناطق الصوتي أوفلاين (TTS)
                                Container(
                                  padding: const EdgeInsets.all(13),
                                  decoration: BoxDecoration(
                                    color: _localAsrDownloaded
                                        ? teal.withOpacity(isDark ? 0.16 : 0.08)
                                        : cardBg,
                                    borderRadius: BorderRadius.circular(15),
                                    border: Border.all(
                                      color: _localAsrDownloaded
                                          ? teal.withOpacity(0.45)
                                          : cardBorder,
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(
                                            _localAsrDownloaded
                                                ? Icons.offline_pin_rounded
                                                : Icons
                                                    .download_for_offline_rounded,
                                            color: _localAsrDownloaded
                                                ? teal
                                                : primary,
                                            size: 22,
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              _localAsrDownloaded
                                                  ? 'المحرك القرآني الخفيف بدون نت مفعّل ✓'
                                                  : 'محرك قرآني خفيف بدون نت (اختياري)',
                                              style: AppTheme.resolveFontStyle(
                                                widget.fontFamily,
                                                fontSize: 13.0,
                                                fontWeight: FontWeight.bold,
                                                color: _localAsrDownloaded
                                                    ? teal
                                                    : ink,
                                              ),
                                            ),
                                          ),
                                          if (_localAsrDownloaded &&
                                              !_localAsrDownloading)
                                            IconButton(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              tooltip:
                                                  'حذف النموذج لتوفير المساحة',
                                              icon: Icon(
                                                Icons.delete_outline_rounded,
                                                size: 19,
                                                color: sub,
                                              ),
                                              onPressed: () => unawaited(
                                                  _confirmDeleteLocalAsr(
                                                      ctx, setSheetState)),
                                            ),
                                        ],
                                      ),
                                      if (_localAsrDownloading) ...[
                                        const SizedBox(height: 8),
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          child: LinearProgressIndicator(
                                            value: _localAsrDownloadProgress > 0
                                                ? _localAsrDownloadProgress
                                                : null,
                                            minHeight: 7,
                                            backgroundColor:
                                                teal.withOpacity(0.16),
                                            valueColor:
                                                const AlwaysStoppedAnimation<
                                                    Color>(teal),
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                '${(_localAsrReceivedBytes / (1024 * 1024)).toStringAsFixed(1)} / ${(_localAsrTotalBytes / (1024 * 1024)).toStringAsFixed(1)} ميجا (${(_localAsrDownloadProgress * 100).round()}%)',
                                                style:
                                                    AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontSize: 11.2,
                                                  color: sub,
                                                ),
                                              ),
                                            ),
                                            TextButton(
                                              style: TextButton.styleFrom(
                                                visualDensity:
                                                    VisualDensity.compact,
                                                foregroundColor:
                                                    Colors.redAccent,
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
                                                style:
                                                    AppTheme.resolveFontStyle(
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
                                                unawaited(
                                                    _persistRecitePrefs());
                                              },
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        OutlinedButton.icon(
                                          style: OutlinedButton.styleFrom(
                                            foregroundColor: teal,
                                            side: BorderSide(
                                                color: teal.withOpacity(0.45)),
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 7),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                          ),
                                          icon: const Icon(
                                              Icons.verified_user_rounded,
                                              size: 17),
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
                                              _localAsrStatusMsg =
                                                  'جاري فحص الملفات وتهيئة المحرك...';
                                            });
                                            final check =
                                                await OfflineQuranAsrService
                                                    .instance
                                                    .verifyEngineHealth();
                                            if (!mounted) return;
                                            _applyState(() {
                                              _localAsrStatusMsg =
                                                  check.summary;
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
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 10),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(11),
                                            ),
                                          ),
                                          icon: const Icon(
                                              Icons.download_rounded,
                                              size: 18),
                                          label: Text(
                                            'تحميل المحرك القرآني الخفيف (~١٩ ميجا)',
                                            style: AppTheme.resolveFontStyle(
                                              widget.fontFamily,
                                              fontSize: 12.4,
                                              fontWeight: FontWeight.bold,
                                              color: teal,
                                            ),
                                          ),
                                          onPressed: () => unawaited(
                                              _startLocalAsrDownload(
                                                  setSheetState)),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 10),

                                // تحميل صوت التصحيح والتلقين أوفلاين — هنا فقط تحت مربع تحميل المحرك
                                Material(
                                  color: isDark
                                      ? const Color(0xFF102A27)
                                      : const Color(0xFFECFDF5),
                                  borderRadius: BorderRadius.circular(15),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(15),
                                    onTap: () {
                                      Navigator.pop(ctx);
                                      _openOfflineCorrectionAudioSheet(primary);
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 13,
                                        vertical: 12,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(15),
                                        border: Border.all(
                                          color: teal.withOpacity(
                                              isDark ? 0.45 : 0.30),
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          Container(
                                            padding: const EdgeInsets.all(8),
                                            decoration: BoxDecoration(
                                              color: teal.withOpacity(0.16),
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: const Icon(
                                              Icons
                                                  .download_for_offline_rounded,
                                              color: teal,
                                              size: 20,
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  'تحميل صوت التصحيح والتلقين أوفلاين',
                                                  style:
                                                      AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 12.8,
                                                    fontWeight: FontWeight.bold,
                                                    color: isDark
                                                        ? Colors.white
                                                        : const Color(
                                                            0xFF064E3B),
                                                  ),
                                                ),
                                                Text(
                                                  _ayahOfflineDownloading
                                                      ? 'جاري التحميل: ${_toArabicDigits(_ayahOfflineDoneCount)}/${_toArabicDigits(_ayahOfflineTotalCount)} آية'
                                                      : 'اختر الشيخ + جزء (١–٣٠) أو سورة (١–١١٤) بحجم خفيف',
                                                  style:
                                                      AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 10.9,
                                                    color: sub,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const Icon(Icons.chevron_left_rounded,
                                              color: teal, size: 22),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 10),

                                // الناطق الصوتي أوفلاين (TTS)
                                Container(
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(15),
                                    border: Border.all(color: cardBorder),
                                  ),
                                  child: SwitchListTile.adaptive(
                                    dense: true,
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 2,
                                    ),
                                    activeColor: teal,
                                    secondary: Icon(
                                      Icons.record_voice_over_rounded,
                                      color:
                                          _reciteOfflineTtsFallback ? teal : sub,
                                      size: 21,
                                    ),
                                    title: Text(
                                      'الناطق الصوتي أوفلاين للتصحيح (TTS)',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.bold,
                                        color: ink,
                                      ),
                                    ),
                                    subtitle: Text(
                                      'ينطق الكلمة أو الآية بصوت الهاتف عند الخطأ بدون نت وعدم تحميل السورة',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 10.8,
                                        color: sub,
                                      ),
                                    ),
                                    value: _reciteOfflineTtsFallback,
                                    onChanged: (v) {
                                      _applyState(() =>
                                          _reciteOfflineTtsFallback = v);
                                      setSheetState(() {});
                                      unawaited(_persistRecitePrefs());
                                    },
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Center(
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

                      // شريط سفلي مثبّت دائماً: زر ابدأ التسميع / التلقين الآن
                      Container(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                        decoration: BoxDecoration(
                          color: sheetBg,
                          border: Border(
                            top: BorderSide(color: cardBorder),
                          ),
                        ),
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor:
                                _reciteScopeMode == _ReciteScopeMode.talqeen
                                    ? const Color(0xFF2563EB)
                                    : teal,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                            elevation: 2,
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
                                ? 'ابدأ التلقين الآن (${_toArabicDigits(_reciteTalqeenRepeats)}×)'
                                : 'ابدأ التسميع الآن',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 15.2,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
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
    ).whenComplete(() {
      settingsSheetOpen = false;
    });
  }

  Widget _modernModeCard({
    required String title,
    required String subtitle,
    required IconData icon,
    required Color color,
    required bool selected,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final bg = selected
        ? color.withOpacity(isDark ? 0.24 : 0.12)
        : (isDark ? Colors.white.withOpacity(0.04) : const Color(0xFFF8FAFC));
    final border = selected
        ? color.withOpacity(0.75)
        : (isDark ? Colors.white12 : const Color(0xFFE2E8F0));
    final ink = isDark ? const Color(0xFFEAF3F0) : const Color(0xFF0F172A);
    final sub = isDark ? Colors.white60 : const Color(0xFF64748B);

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: border, width: selected ? 1.4 : 1.0),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: color.withOpacity(selected ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(icon, size: 18, color: color),
                  ),
                  const Spacer(),
                  if (selected)
                    Icon(Icons.check_circle_rounded, size: 16, color: color),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 12.8,
                  fontWeight: FontWeight.bold,
                  color: ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 10.6,
                  color: sub,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ===== شاشة "كيف تريد أن تقرأ؟" المرئية (مستوحاة من التصميم المرفق) =====

  void _openHowToReadSheet(Color primary, {_QuranAyah? startAyah}) {
    if (_isReciteListening) {
      _pauseRecitingOnLeave(updateUi: true);
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pageBg = isDark ? const Color(0xFF101522) : const Color(0xFFF6F4FA);
    final cardBg = isDark ? const Color(0xFF1A2233) : const Color(0xFFFFFFFF);
    final ink = isDark ? const Color(0xFFEFF2F8) : const Color(0xFF211C35);
    final sub = isDark ? Colors.white60 : const Color(0xFF635E73);
    final previewBg = isDark ? const Color(0xFF232C42) : const Color(0xFFEDEAF5);
    final accent = isDark ? const Color(0xFFA78BFA) : const Color(0xFF5B3F9E);
    const teal = Color(0xFF0F766E);

    Future<void> launchReciteWith({
      required _ReciteScopeMode scope,
      required _ReciteHideMode hide,
      bool listenOnly = false,
      bool? showWhileListen,
    }) async {
      _applyState(() {
        _reciteScopeMode = scope;
        _reciteHideMode = hide;
        if (hide != _ReciteHideMode.none) {
          _reciteLastNonZeroHideMode = hide;
        }
        _reciteHideWords = hide != _ReciteHideMode.none;
        _reciteTalqeenListenOnly = listenOnly;
        if (showWhileListen != null) {
          _reciteShowWhileListening = showWhileListen;
        }
      });
      await _persistRecitePrefs();
      if (!mounted) return;
      _QuranAyah? target = startAyah;
      if (target == null) {
        await _ensurePageLoaded(_currentPage);
        final list = _pageMemoryCache[_currentPage] ?? const <_QuranAyah>[];
        if (list.isNotEmpty) target = list.first;
      }
      if (target != null && mounted) {
        await _startRecitingFromAyah(target);
      }
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: pageBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: SizedBox(
          height: MediaQuery.of(ctx).size.height * 0.92,
          child: Column(
            children: [
              // رأس الصفحة: زر إغلاق + عنوان واضح "كيف تريد أن تقرأ؟"
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                child: Row(
                  children: [
                    Material(
                      color: isDark ? Colors.white10 : const Color(0xFFE7E2F1),
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => Navigator.pop(ctx),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Icon(Icons.close_rounded, color: ink, size: 22),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Text(
                        'كيف تريد أن تقرأ؟',
                        textAlign: TextAlign.center,
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                          color: ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 38),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 22),
                  children: [
                    // شرح واضح لكيفية عمل الأوضاع + تطبيق فوري بضغطة واحدة
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
                      decoration: BoxDecoration(
                        color: accent.withOpacity(isDark ? 0.16 : 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: accent.withOpacity(0.26)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.play_circle_outline_rounded, color: accent, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'شاهد حركة الكلمات المباشرة داخل كل بطاقة لمعرفة كيف يعمل كل وضع. اضغط أي بطاقة ليُطبَّق الوضع ويبدأ فوراً.',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 12.0,
                                height: 1.45,
                                color: ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // ١. تلقين (المعلّم)
                    _readingStyleCard(
                      cardBg: cardBg,
                      previewBg: previewBg,
                      ink: ink,
                      sub: sub,
                      accent: accent,
                      isDark: isDark,
                      selected: _reciteScopeMode == _ReciteScopeMode.talqeen &&
                          !_reciteTalqeenListenOnly,
                      title: 'تلقين',
                      badgeText: 'جديد',
                      description:
                          'يقرأ المعلّم الآية (${_toArabicDigits(_reciteTalqeenRepeats)}×) ثم ينتقل الدور إليك لتردّدها بصوتك مع متابعة الكلمات.',
                      icon: Icons.record_voice_over_rounded,
                      preview: _AnimatedReadingModePreview(
                        kind: _ReadingPreviewKind.talqeen,
                        isDark: isDark,
                        ink: ink,
                        sub: sub,
                        accent: accent,
                        fontFamily: _isMadinah ? _madinahFontFamily : 'Amiri',
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(
                          launchReciteWith(
                            scope: _ReciteScopeMode.talqeen,
                            hide: _ReciteHideMode.none,
                            listenOnly: false,
                            showWhileListen: true,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    // ٢. تلاوة مع المتابعة
                    _readingStyleCard(
                      cardBg: cardBg,
                      previewBg: previewBg,
                      ink: ink,
                      sub: sub,
                      accent: accent,
                      isDark: isDark,
                      selected: _reciteScopeMode == _ReciteScopeMode.guidedFollow,
                      title: 'تلاوة مع المتابعة',
                      description: 'يبقى النص ظاهراً بالكامل، ويتحرّك التظليل كلمةً بكلمة خلف قراءتك مباشرةً.',
                      icon: Icons.menu_book_rounded,
                      preview: _AnimatedReadingModePreview(
                        kind: _ReadingPreviewKind.guidedFollow,
                        isDark: isDark,
                        ink: ink,
                        sub: sub,
                        accent: accent,
                        fontFamily: _isMadinah ? _madinahFontFamily : 'Amiri',
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(
                          launchReciteWith(
                            scope: _ReciteScopeMode.guidedFollow,
                            hide: _ReciteHideMode.none,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    // ٣. تسميع سهل
                    _readingStyleCard(
                      cardBg: cardBg,
                      previewBg: previewBg,
                      ink: ink,
                      sub: sub,
                      accent: accent,
                      isDark: isDark,
                      selected: _reciteScopeMode == _ReciteScopeMode.continuous &&
                          _reciteHideMode == _ReciteHideMode.currentAyah,
                      title: 'تسميع سهل',
                      description: 'تختفي كلمات الآية الحالية وتظهر واحدةً تلو الأخرى كلما قرأتها بصوتك.',
                      icon: Icons.visibility_outlined,
                      preview: _AnimatedReadingModePreview(
                        kind: _ReadingPreviewKind.easyHide,
                        isDark: isDark,
                        ink: ink,
                        sub: sub,
                        accent: accent,
                        fontFamily: _isMadinah ? _madinahFontFamily : 'Amiri',
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(
                          launchReciteWith(
                            scope: _ReciteScopeMode.continuous,
                            hide: _ReciteHideMode.currentAyah,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    // ٤. تسميع صعب
                    _readingStyleCard(
                      cardBg: cardBg,
                      previewBg: previewBg,
                      ink: ink,
                      sub: sub,
                      accent: accent,
                      isDark: isDark,
                      selected: _reciteHideMode == _ReciteHideMode.fullPage &&
                          _reciteScopeMode != _ReciteScopeMode.guidedFollow,
                      title: 'تسميع صعب',
                      description: 'تُخفى الصفحة كلها وتظهر أرقام الآيات فقط، وتنكشف الكلمات مع تسميعك من الحفظ.',
                      icon: Icons.visibility_off_outlined,
                      preview: _AnimatedReadingModePreview(
                        kind: _ReadingPreviewKind.hardHide,
                        isDark: isDark,
                        ink: ink,
                        sub: sub,
                        accent: accent,
                        fontFamily: _isMadinah ? _madinahFontFamily : 'Amiri',
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(
                          launchReciteWith(
                            scope: _ReciteScopeMode.fullPage,
                            hide: _ReciteHideMode.fullPage,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    // ٥. استماع وترديد فقط (تسجيل/ترديد بلا ضغط تصحيح الميكروفون)
                    _readingStyleCard(
                      cardBg: cardBg,
                      previewBg: previewBg,
                      ink: ink,
                      sub: sub,
                      accent: teal,
                      isDark: isDark,
                      selected: _reciteScopeMode == _ReciteScopeMode.talqeen &&
                          _reciteTalqeenListenOnly,
                      title: 'استماع وترديد فقط (بلا مايك)',
                      description:
                          'يقرأ الشيخ ثم يتوقف لتمهلك للترديد بصوتك ثم ينتقل تلقائياً للآية التالية.',
                      icon: Icons.headphones_rounded,
                      preview: _AnimatedReadingModePreview(
                        kind: _ReadingPreviewKind.listenRepeat,
                        isDark: isDark,
                        ink: ink,
                        sub: sub,
                        accent: teal,
                        fontFamily: _isMadinah ? _madinahFontFamily : 'Amiri',
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        unawaited(
                          launchReciteWith(
                            scope: _ReciteScopeMode.talqeen,
                            hide: _ReciteHideMode.none,
                            listenOnly: true,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    // البطاقة السفلية المميزة: درس التسميع والترتيل خطوة بخطوة + اختبار
                    Material(
                      color: isDark
                          ? const Color(0xFF231E3A)
                          : const Color(0xFFECE6F6),
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () {
                          Navigator.pop(ctx);
                          _openTarteelLessonAndQuizSheet(primary, startAyah: startAyah);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(color: accent.withOpacity(0.28)),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: cardBg.withOpacity(isDark ? 0.6 : 0.9),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Icon(Icons.school_rounded, color: accent, size: 24),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'درس الترتيل والتسميع خطوة بخطوة',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 13.6,
                                        fontWeight: FontWeight.bold,
                                        color: ink,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'شرح مصوّر واختبار قصير لتختار الانتقال والاستماع والترديد',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 11.3,
                                        color: sub,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(Icons.chevron_left_rounded, color: accent, size: 24),
                            ],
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
      ),
    );
  }

  Widget _readingStyleCard({
    required Color cardBg,
    required Color previewBg,
    required Color ink,
    required Color sub,
    required Color accent,
    required bool isDark,
    required bool selected,
    required String title,
    String? badgeText,
    required String description,
    required IconData icon,
    required Widget preview,
    required VoidCallback onTap,
  }) {
    return Material(
      color: cardBg,
      borderRadius: BorderRadius.circular(20),
      elevation: selected ? 2 : 0.5,
      shadowColor: accent.withOpacity(0.18),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected
                  ? accent.withOpacity(0.82)
                  : (isDark ? Colors.white12 : const Color(0xFFE7E2F0)),
              width: selected ? 1.6 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: accent.withOpacity(isDark ? 0.20 : 0.10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: accent, size: 21),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                title,
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 15.0,
                                  fontWeight: FontWeight.bold,
                                  color: ink,
                                ),
                              ),
                            ),
                            if (badgeText != null) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE11D48).withOpacity(0.82),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  badgeText,
                                  style: AppTheme.resolveFontStyle(
                                    widget.fontFamily,
                                    fontSize: 10.2,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          description,
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontSize: 12.0,
                            height: 1.4,
                            color: sub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    selected ? Icons.check_circle_rounded : Icons.chevron_left_rounded,
                    color: selected ? accent : sub,
                    size: 22,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                decoration: BoxDecoration(
                  color: previewBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: preview,
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    selected ? 'الوضع المختار حالياً ✓' : 'معاينة حيّة لحركة الكلمات',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 10.6,
                      fontWeight: FontWeight.w600,
                      color: selected ? accent : sub,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: selected ? accent : accent.withOpacity(isDark ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.play_arrow_rounded,
                          size: 14,
                          color: selected ? Colors.white : accent,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          'تطبيق وبدء',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontSize: 10.8,
                            fontWeight: FontWeight.bold,
                            color: selected ? Colors.white : accent,
                          ),
                        ),
                      ],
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

  Widget _previewRow({
    required bool isDark,
    required List<Widget> children,
  }) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.center,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ),
    );
  }

  Widget _quranSampleWord(String word, Color ink, {bool highlighted = false}) {
    if (!highlighted) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3.5),
        child: Text(
          word,
          style: TextStyle(
            fontFamily: _isMadinah ? _madinahFontFamily : 'Amiri',
            fontSize: 17,
            color: ink,
          ),
        ),
      );
    }
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: const Color(0xFF10B981).withOpacity(0.16),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF059669).withOpacity(0.7)),
      ),
      child: Text(
        word,
        style: TextStyle(
          fontFamily: _isMadinah ? _madinahFontFamily : 'Amiri',
          fontSize: 17,
          color: const Color(0xFF065F46),
        ),
      ),
    );
  }

  Widget _hiddenPillBlock({
    required double width,
    bool highlighted = false,
    required bool isDark,
  }) {
    return Container(
      width: width,
      height: 22,
      margin: const EdgeInsets.symmetric(horizontal: 3),
      decoration: BoxDecoration(
        color: highlighted
            ? const Color(0xFF10B981).withOpacity(0.20)
            : (isDark ? Colors.white12 : const Color(0xFFDAD5E4)),
        borderRadius: BorderRadius.circular(6),
        border: highlighted
            ? Border.all(color: const Color(0xFF059669).withOpacity(0.75), width: 1.2)
            : null,
      ),
    );
  }

  Widget _sampleAyahNum(String arDigits, Color sub) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: sub.withOpacity(0.55), width: 1),
      ),
      child: Text(
        arDigits,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.bold,
          color: sub,
        ),
      ),
    );
  }

  // ===== درس تعليم الترتيل التفاعلي + ضبط الانتقال والاستماع والترديد + اختبار قصير =====

  void _openTarteelLessonAndQuizSheet(Color primary, {_QuranAyah? startAyah}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF111622) : const Color(0xFFFAF9FD);
    final cardBg = isDark ? const Color(0xFF1B2335) : Colors.white;
    final ink = isDark ? const Color(0xFFEFF2F8) : const Color(0xFF1F1B33);
    final sub = isDark ? Colors.white60 : const Color(0xFF5E5A6E);
    const accent = Color(0xFF6D28D9);
    const teal = Color(0xFF0F766E);

    int step = 0; // 0: كيف تبدأ | 1: اضبط طريقتك | 2: اختبار قصير | 3: النتيجة والبدء
    final Map<int, int> answers = <int, int>{};

    const List<Map<String, Object>> quiz = <Map<String, Object>>[
      <String, Object>{
        'q': 'عندما تخطئ في كلمة أثناء التسميع، ما التصرف الأفضل؟',
        'options': <String>[
          'أكمل بهدوء وأعد الكلمة عند الإشارة أو بعد التصحيح',
          'أسرع في القراءة لتجاوز الكلمة',
          'أغلق التسميع وأبدأ من بداية السورة دائماً',
        ],
        'correct': 0,
        'explain': 'القراءة الهادئة تعطي المحرك وقتاً أدق لالتقاط الكلمة ومساعدتك دون إرباك.',
      },
      <String, Object>{
        'q': 'إذا أردت أن يقرأ الشيخ الآية أولاً ثم يمهلك لتردّد خلفه، أي وضع تختار؟',
        'options': <String>[
          'القارئ المثالي (تمرير تلقائي)',
          'التلقين (المعلّم)',
          'تسميع صعب مع كتم الصوت',
        ],
        'correct': 1,
        'explain': 'وضع التلقين يكرر لك الآية بصوت الشيخ ثم يعطيك إشارة لطيفة ليبدأ دورك في الترديد.',
      },
      <String, Object>{
        'q': 'كنت في مكان هادئ بدون ميكروفون وتريد مراجعة حفظك بنفسك، ما أنسب خيار؟',
        'options': <String>[
          'اختبر حفظك (صفحة فارغة بنقرة لكل آية)',
          'تسريع الصوت لأقصى درجة',
          'إخفاء الصفحة دون إمكانية كشفها',
        ],
        'correct': 0,
        'explain': 'وضع "اختبر حفظك" يعرض صفحة فارغة وبكل نقرة تنكشف الآية المطلوبة فقط.',
      },
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final int score = answers.entries
                .where((e) => e.value == (quiz[e.key]['correct'] as int))
                .length;
            final String stepTitle = step == 0
                ? 'كيف تبدأ الترتيل؟'
                : (step == 1
                    ? 'اختر الانتقال والاستماع والترديد'
                    : (step == 2 ? 'اختبار قصير للفهم' : 'أنت جاهز للبدء!'));

            return SizedBox(
              height: MediaQuery.of(sheetCtx).size.height * 0.90,
              child: Column(
                children: [
                  // رأس المعالج + مؤشر الخطوات
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                    child: Row(
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: Icon(Icons.close_rounded, color: ink),
                          onPressed: () => Navigator.pop(ctx),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                stepTitle,
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 16.0,
                                  fontWeight: FontWeight.bold,
                                  color: ink,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  for (int i = 0; i < 4; i++)
                                    AnimatedContainer(
                                      duration: const Duration(milliseconds: 220),
                                      width: step == i ? 24 : 8,
                                      height: 6,
                                      margin: const EdgeInsets.symmetric(horizontal: 3),
                                      decoration: BoxDecoration(
                                        color: step == i
                                            ? accent
                                            : (i < step
                                                ? teal.withOpacity(0.7)
                                                : sub.withOpacity(0.25)),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 40),
                      ],
                    ),
                  ),
                  const Divider(height: 8),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                      child: step == 0
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _lessonStepCard(
                                  number: '١',
                                  title: 'اختر السورة أو الآية التي تريدها',
                                  body:
                                      'اضغط على أي آية في المصحف ثم اختر "تسميع"، أو اضغط أيقونة الميكروفون بالأعلى للبدء من الصفحة الحالية.',
                                  icon: Icons.touch_app_rounded,
                                  color: teal,
                                  cardBg: cardBg,
                                  ink: ink,
                                  sub: sub,
                                ),
                                const SizedBox(height: 10),
                                _lessonStepCard(
                                  number: '٢',
                                  title: 'اختر طريقتك المريحة',
                                  body:
                                      'تلقين مع الشيخ للتعلّم، متابعة بالنص الظاهر للترتيل، تسميع سهل أو صعب للحفظ، أو "اختبر حفظك" بدون ميكروفون.',
                                  icon: Icons.layers_rounded,
                                  color: accent,
                                  cardBg: cardBg,
                                  ink: ink,
                                  sub: sub,
                                ),
                                const SizedBox(height: 10),
                                _lessonStepCard(
                                  number: '٣',
                                  title: 'رتّل بهدوء مع المدود والوقفات',
                                  body:
                                      'لا تستعجل! المحرك المحلي ينتظر مدّك ووقفك بصبر، وإذا أخطأت يكشف لك الموضع بلطف أو يقرأ لك الآية.',
                                  icon: Icons.graphic_eq_rounded,
                                  color: const Color(0xFFD97706),
                                  cardBg: cardBg,
                                  ink: ink,
                                  sub: sub,
                                ),
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: teal.withOpacity(isDark ? 0.18 : 0.08),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(color: teal.withOpacity(0.28)),
                                  ),
                                  child: Text(
                                    'نصيحة سريعة: لأفضل ثبات مع الإنترنت أو بدونه، تأكد من تفعيل المحرك القرآني المحلي من شاشة التسميع.',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 12.0,
                                      height: 1.45,
                                      color: ink,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : (step == 1
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'طريقة الانتقال بعد الآية:',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 13.0,
                                        fontWeight: FontWeight.bold,
                                        color: ink,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        for (final m in const <(bool, _ReciteScopeMode, String)>[
                                          (false, _ReciteScopeMode.continuous, 'تلقائي متواصل'),
                                          (true, _ReciteScopeMode.ayahByAyah, 'يدوي آية بآية'),
                                          (false, _ReciteScopeMode.talqeen, 'تلقين (شيخ ثم أنت)'),
                                        ])
                                          ChoiceChip(
                                            selected: _reciteScopeMode == m.$2 &&
                                                _reciteManualNextAfterAyah == m.$1,
                                            label: Text(m.$3),
                                            selectedColor: accent,
                                            onSelected: (_) {
                                              _applyState(() {
                                                _reciteScopeMode = m.$2;
                                                _reciteManualNextAfterAyah = m.$1;
                                              });
                                              setSheetState(() {});
                                            },
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      'مهلة التمهّل بين الآيات:',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 13.0,
                                        fontWeight: FontWeight.bold,
                                        color: ink,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        for (final opt in const <(int, String)>[
                                          (250, 'فوري'),
                                          (550, 'مريح'),
                                          (1200, 'متمهّل'),
                                          (2200, 'طويل'),
                                        ])
                                          ChoiceChip(
                                            selected: _reciteAdvanceDelayMs == opt.$1,
                                            label: Text(opt.$2),
                                            selectedColor: teal,
                                            onSelected: (_) {
                                              _applyState(() => _reciteAdvanceDelayMs = opt.$1);
                                              setSheetState(() {});
                                            },
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      'تكرار الشيخ في التلقين:',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 13.0,
                                        fontWeight: FontWeight.bold,
                                        color: ink,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 8,
                                      children: [
                                        for (final rep in const <int>[1, 2, 3, 5])
                                          ChoiceChip(
                                            selected: _reciteTalqeenRepeats == rep,
                                            label: Text('${_toArabicDigits(rep)}×'),
                                            selectedColor: primary,
                                            onSelected: (_) {
                                              _applyState(() => _reciteTalqeenRepeats = rep);
                                              setSheetState(() {});
                                            },
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      'مدة انتظار ترديدك (في الاستماع فقط):',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontSize: 13.0,
                                        fontWeight: FontWeight.bold,
                                        color: ink,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 6,
                                      children: [
                                        for (final opt in const <(int, String)>[
                                          (1500, 'قصير'),
                                          (2400, 'متوسط'),
                                          (4000, 'طويل'),
                                          (6000, 'هادئ جداً'),
                                        ])
                                          ChoiceChip(
                                            selected: _reciteRepeatWaitMs == opt.$1,
                                            label: Text(opt.$2),
                                            selectedColor: accent,
                                            onSelected: (_) {
                                              _applyState(() => _reciteRepeatWaitMs = opt.$1);
                                              setSheetState(() {});
                                            },
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      activeColor: teal,
                                      title: Text(
                                        'وضع التسهيل (متسامح مع المد والوقفات البسيطة)',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 12.6,
                                          color: ink,
                                        ),
                                      ),
                                      value: _reciteLenientMode,
                                      onChanged: (v) {
                                        _applyState(() => _reciteLenientMode = v);
                                        setSheetState(() {});
                                      },
                                    ),
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      activeColor: teal,
                                      title: Text(
                                        'إشارة لطيفة عند دورك للترديد',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 12.6,
                                          color: ink,
                                        ),
                                      ),
                                      value: _reciteBeepOnTurn,
                                      onChanged: (v) {
                                        _applyState(() => _reciteBeepOnTurn = v);
                                        setSheetState(() {});
                                      },
                                    ),
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      activeColor: teal,
                                      title: Text(
                                        'إظهار الآية أثناء قراءة الشيخ ثم إخفاؤها عند الترديد',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 12.6,
                                          color: ink,
                                        ),
                                      ),
                                      value: _reciteShowWhileListening,
                                      onChanged: (v) {
                                        _applyState(() => _reciteShowWhileListening = v);
                                        setSheetState(() {});
                                      },
                                    ),
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      activeColor: teal,
                                      title: Text(
                                        'استماع وترديد فقط بدون ميكروفون',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 12.6,
                                          color: ink,
                                        ),
                                      ),
                                      value: _reciteTalqeenListenOnly,
                                      onChanged: (v) {
                                        _applyState(() => _reciteTalqeenListenOnly = v);
                                        setSheetState(() {});
                                      },
                                    ),
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      activeColor: teal,
                                      title: Text(
                                        'تلميح بالحرف الأول للكلمات المخفية',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 12.6,
                                          color: ink,
                                        ),
                                      ),
                                      value: _reciteHintFirstLetter,
                                      onChanged: (v) {
                                        _applyState(() => _reciteHintFirstLetter = v);
                                        setSheetState(() {});
                                      },
                                    ),
                                    SwitchListTile.adaptive(
                                      contentPadding: EdgeInsets.zero,
                                      activeColor: teal,
                                      title: Text(
                                        'تصحيح صامت بدون صوت الشيخ عند الخطأ',
                                        style: AppTheme.resolveFontStyle(
                                          widget.fontFamily,
                                          fontSize: 12.6,
                                          color: ink,
                                        ),
                                      ),
                                      value: _reciteSilentCorrection,
                                      onChanged: (v) {
                                        _applyState(() => _reciteSilentCorrection = v);
                                        setSheetState(() {});
                                      },
                                    ),
                                  ],
                                )
                              : (step == 2
                                  ? Column(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        for (int qi = 0; qi < quiz.length; qi++) ...[
                                          Container(
                                            margin: const EdgeInsets.only(bottom: 12),
                                            padding: const EdgeInsets.all(13),
                                            decoration: BoxDecoration(
                                              color: cardBg,
                                              borderRadius: BorderRadius.circular(16),
                                              border: Border.all(
                                                color: isDark
                                                    ? Colors.white12
                                                    : const Color(0xFFE5E0EF),
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.stretch,
                                              children: [
                                                Text(
                                                  'س${_toArabicDigits(qi + 1)}: ${quiz[qi]['q'] as String}',
                                                  style: AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 13.2,
                                                    fontWeight: FontWeight.bold,
                                                    color: ink,
                                                  ),
                                                ),
                                                const SizedBox(height: 8),
                                                for (int oi = 0;
                                                    oi < (quiz[qi]['options'] as List<String>).length;
                                                    oi++)
                                                  Padding(
                                                    padding: const EdgeInsets.only(bottom: 6),
                                                    child: InkWell(
                                                      borderRadius: BorderRadius.circular(12),
                                                      onTap: () {
                                                        HapticFeedback.selectionClick();
                                                        setSheetState(() => answers[qi] = oi);
                                                      },
                                                      child: Container(
                                                        padding: const EdgeInsets.symmetric(
                                                          horizontal: 11,
                                                          vertical: 9,
                                                        ),
                                                        decoration: BoxDecoration(
                                                          color: answers[qi] == null
                                                              ? (isDark
                                                                  ? Colors.white.withOpacity(0.04)
                                                                  : const Color(0xFFF6F4FA))
                                                              : (answers[qi] == oi
                                                                  ? (oi == (quiz[qi]['correct'] as int)
                                                                      ? const Color(0xFF10B981)
                                                                          .withOpacity(0.18)
                                                                      : const Color(0xFFEF4444)
                                                                          .withOpacity(0.16))
                                                                  : (oi == (quiz[qi]['correct'] as int)
                                                                      ? const Color(0xFF10B981)
                                                                          .withOpacity(0.10)
                                                                      : Colors.transparent)),
                                                          borderRadius: BorderRadius.circular(12),
                                                          border: Border.all(
                                                            color: answers[qi] == oi
                                                                ? (oi == (quiz[qi]['correct'] as int)
                                                                    ? const Color(0xFF059669)
                                                                    : const Color(0xFFDC2626))
                                                                : sub.withOpacity(0.22),
                                                          ),
                                                        ),
                                                        child: Row(
                                                          children: [
                                                            Expanded(
                                                              child: Text(
                                                                (quiz[qi]['options']
                                                                    as List<String>)[oi],
                                                                style: AppTheme.resolveFontStyle(
                                                                  widget.fontFamily,
                                                                  fontSize: 12.2,
                                                                  color: ink,
                                                                ),
                                                              ),
                                                            ),
                                                            if (answers[qi] != null &&
                                                                oi == (quiz[qi]['correct'] as int))
                                                              const Icon(
                                                                Icons.check_circle_rounded,
                                                                color: Color(0xFF059669),
                                                                size: 18,
                                                              ),
                                                          ],
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                if (answers[qi] != null)
                                                  Padding(
                                                    padding: const EdgeInsets.only(top: 4),
                                                    child: Text(
                                                      quiz[qi]['explain'] as String,
                                                      style: AppTheme.resolveFontStyle(
                                                        widget.fontFamily,
                                                        fontSize: 11.4,
                                                        color: answers[qi] == (quiz[qi]['correct'] as int)
                                                            ? teal
                                                            : const Color(0xFFB45309),
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ],
                                    )
                                  : Column(
                                      crossAxisAlignment: CrossAxisAlignment.stretch,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(18),
                                          decoration: BoxDecoration(
                                            color: teal.withOpacity(isDark ? 0.18 : 0.10),
                                            borderRadius: BorderRadius.circular(20),
                                            border: Border.all(color: teal.withOpacity(0.35)),
                                          ),
                                          child: Column(
                                            children: [
                                              const Icon(
                                                Icons.verified_rounded,
                                                size: 46,
                                                color: teal,
                                              ),
                                              const SizedBox(height: 8),
                                              Text(
                                                'نتيجتك في الاختبار: ${_toArabicDigits(score)} / ${_toArabicDigits(quiz.length)}',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontSize: 17,
                                                  fontWeight: FontWeight.bold,
                                                  color: ink,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                              Text(
                                                score == quiz.length
                                                    ? 'ممتاز! فهمت الطريقة بالكامل وأنت جاهز لترتيل هادئ وممتع.'
                                                    : 'أحسنت! تم حفظ اختياراتك ويمكنك تعديلها في أي وقت من الإعدادات.',
                                                textAlign: TextAlign.center,
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontSize: 12.2,
                                                  color: sub,
                                                ),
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
                                            border: Border.all(
                                              color: isDark
                                                  ? Colors.white12
                                                  : const Color(0xFFE5E0EF),
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                'ملخص طريقتك المختارة:',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontSize: 13.0,
                                                  fontWeight: FontWeight.bold,
                                                  color: ink,
                                                ),
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                '• الوضع: ${_reciteScopeMode.label}\n'
                                                '• الانتقال: ${_reciteManualNextAfterAyah ? "يدوي بزر التالية" : "تلقائي بعد ${_toArabicDigits(_reciteAdvanceDelayMs)} مللي ثانية"}\n'
                                                '• التكرار والترديد: ${_toArabicDigits(_reciteTalqeenRepeats)}× (${_reciteTalqeenListenOnly ? "بدون مايك" : "مع المايك"})\n'
                                                '• وضع التسهيل: ${_reciteLenientMode ? "مفعّل (متسامح)" : "قياسي"} • الإشارة عند دورك: ${_reciteBeepOnTurn ? "مفعّلة" : "معطّلة"}',
                                                style: AppTheme.resolveFontStyle(
                                                  widget.fontFamily,
                                                  fontSize: 12.2,
                                                  height: 1.65,
                                                  color: sub,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ))),
                    ),
                  ),
                  // شريط أزرار التنقل السفلية
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Row(
                      children: [
                        if (step > 0)
                          OutlinedButton(
                            onPressed: () => setSheetState(() => step--),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            child: const Text('السابق'),
                          ),
                        if (step > 0) const SizedBox(width: 10),
                        Expanded(
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: step == 3 ? teal : accent,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            icon: Icon(
                              step == 3
                                  ? Icons.play_arrow_rounded
                                  : Icons.arrow_back_rounded,
                            ),
                            label: Text(
                              step == 0
                                  ? 'التالي: اضبط طريقتك'
                                  : (step == 1
                                      ? 'التالي: اختبار قصير'
                                      : (step == 2
                                          ? 'عرض النتيجة'
                                          : 'حفظ الإعدادات والبدء الآن')),
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 13.8,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            onPressed: () async {
                              if (step < 3) {
                                setSheetState(() => step++);
                                return;
                              }
                              _applyState(() => _reciteLessonDone = true);
                              await _persistRecitePrefs();
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (!mounted) return;
                              _QuranAyah? target = startAyah;
                              if (target == null) {
                                await _ensurePageLoaded(_currentPage);
                                final list = _pageMemoryCache[_currentPage] ?? const <_QuranAyah>[];
                                if (list.isNotEmpty) target = list.first;
                              }
                              if (target != null && mounted) {
                                await _startRecitingFromAyah(target);
                              }
                            },
                          ),
                        ),
                      ],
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

  Widget _lessonStepCard({
    required String number,
    required String title,
    required String body,
    required IconData icon,
    required Color color,
    required Color cardBg,
    required Color ink,
    required Color sub,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: color.withOpacity(0.24)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: color.withOpacity(0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 22),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$number. $title',
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 13.6,
                    fontWeight: FontWeight.bold,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  body,
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 12.1,
                    height: 1.48,
                    color: sub,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

}

enum _ReadingPreviewKind {
  talqeen,
  guidedFollow,
  easyHide,
  hardHide,
  listenRepeat,
}

class _AnimatedReadingModePreview extends StatefulWidget {
  const _AnimatedReadingModePreview({
    required this.kind,
    required this.isDark,
    required this.ink,
    required this.sub,
    required this.accent,
    required this.fontFamily,
  });

  final _ReadingPreviewKind kind;
  final bool isDark;
  final Color ink;
  final Color sub;
  final Color accent;
  final String fontFamily;

  @override
  State<_AnimatedReadingModePreview> createState() =>
      _AnimatedReadingModePreviewState();
}

class _AnimatedReadingModePreviewState
    extends State<_AnimatedReadingModePreview> {
  Timer? _timer;
  int _tick = 0;

  static const List<String> _ayahA = <String>[
    'الْحَمْدُ',
    'لِلَّهِ',
    'رَبِّ',
    'الْعَالَمِينَ',
  ];
  static const List<String> _ayahB = <String>[
    'الرَّحْمَـٰنِ',
    'الرَّحِيمِ',
  ];

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 520), (_) {
      if (!mounted) return;
      setState(() => _tick = (_tick + 1) % 1000);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Widget _wordChip(String text, {bool active = false, bool revealed = false}) {
    final Color bg = active
        ? const Color(0xFF10B981).withOpacity(widget.isDark ? 0.28 : 0.20)
        : (revealed
            ? widget.accent.withOpacity(widget.isDark ? 0.16 : 0.08)
            : Colors.transparent);
    final Color border = active
        ? const Color(0xFF059669).withOpacity(0.85)
        : Colors.transparent;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      margin: const EdgeInsets.symmetric(horizontal: 2.5),
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border, width: active ? 1.2 : 0),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontFamily: widget.fontFamily,
          fontSize: 16.5,
          color: active
              ? (widget.isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46))
              : widget.ink,
        ),
      ),
    );
  }

  Widget _blankPill(double width, {bool active = false}) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      width: width,
      height: 20,
      margin: const EdgeInsets.symmetric(horizontal: 2.5),
      decoration: BoxDecoration(
        color: active
            ? widget.accent.withOpacity(0.28)
            : (widget.isDark ? Colors.white12 : const Color(0xFFD5CEE4)),
        borderRadius: BorderRadius.circular(6),
        border: active ? Border.all(color: widget.accent, width: 1.2) : null,
      ),
    );
  }

  Widget _ayahNum(String ar) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 3),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: widget.sub.withOpacity(0.55), width: 1),
      ),
      child: Text(
        ar,
        style: TextStyle(
          fontSize: 9.5,
          fontWeight: FontWeight.bold,
          color: widget.sub,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const List<String> allWords = <String>[
      'الْحَمْدُ',
      'لِلَّهِ',
      'رَبِّ',
      'الْعَالَمِينَ',
      'الرَّحْمَـٰنِ',
      'الرَّحِيمِ',
    ];

    if (widget.kind == _ReadingPreviewKind.listenRepeat) {
      final bool isSheikhTurn = (_tick % 8) < 4;
      final List<double> heights = <double>[7, 13, 19, 11, 21, 15, 9, 18, 12, 7];
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                isSheikhTurn ? Icons.volume_up_rounded : Icons.record_voice_over_rounded,
                size: 17,
                color: isSheikhTurn ? const Color(0xFF0F766E) : widget.accent,
              ),
              const SizedBox(width: 8),
              for (int i = 0; i < heights.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  width: 3.4,
                  height: (heights[(i + _tick) % heights.length]) *
                      (isSheikhTurn ? 1.0 : 0.65),
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: (isSheikhTurn
                            ? const Color(0xFF0F766E)
                            : widget.accent)
                        .withOpacity(0.75),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(
              isSheikhTurn ? 'الآن: يقرأ الشيخ الآية...' : 'الآن: دورك للترديد بصوتك',
              key: ValueKey<bool>(isSheikhTurn),
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: isSheikhTurn ? const Color(0xFF0F766E) : widget.accent,
              ),
            ),
          ),
        ],
      );
    }

    if (widget.kind == _ReadingPreviewKind.talqeen) {
      final int phase = _tick % 10;
      final bool isTeacherPhase = phase < 4;
      final int activeIdx = phase < 4 ? phase : (phase - 4).clamp(0, 5);
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (int i = 0; i < _ayahA.length; i++)
                  _wordChip(
                    _ayahA[i],
                    active: activeIdx == i,
                    revealed: !isTeacherPhase && i < activeIdx,
                  ),
                _ayahNum('٢'),
                for (int j = 0; j < _ayahB.length; j++)
                  _wordChip(
                    _ayahB[j],
                    active: !isTeacherPhase && activeIdx == 4 + j,
                  ),
                _ayahNum('٣'),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                isTeacherPhase ? Icons.volume_up_rounded : Icons.mic_rounded,
                size: 13.5,
                color: isTeacherPhase ? const Color(0xFF2563EB) : const Color(0xFF059669),
              ),
              const SizedBox(width: 4),
              Text(
                isTeacherPhase ? 'المعلّم يقرأ أولاً...' : 'دورك الآن: ردّد الآية',
                style: TextStyle(
                  fontSize: 10.6,
                  fontWeight: FontWeight.bold,
                  color: isTeacherPhase ? const Color(0xFF2563EB) : const Color(0xFF059669),
                ),
              ),
            ],
          ),
        ],
      );
    }

    if (widget.kind == _ReadingPreviewKind.guidedFollow) {
      final int activeIdx = _tick % allWords.length;
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (int i = 0; i < _ayahA.length; i++)
              _wordChip(_ayahA[i], active: activeIdx == i, revealed: i < activeIdx),
            _ayahNum('٢'),
            for (int j = 0; j < _ayahB.length; j++)
              _wordChip(_ayahB[j], active: activeIdx == 4 + j, revealed: 4 + j < activeIdx),
            _ayahNum('٣'),
          ],
        ),
      );
    }

    if (widget.kind == _ReadingPreviewKind.easyHide) {
      final int revealedCount = _tick % (_ayahA.length + 2);
      return FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (int i = 0; i < _ayahA.length; i++)
              i < revealedCount
                  ? _wordChip(_ayahA[i], active: i == revealedCount - 1)
                  : _blankPill(i == 0 || i == 3 ? 42 : 24, active: i == revealedCount),
            _ayahNum('٢'),
            for (final w in _ayahB) _wordChip(w),
            _ayahNum('٣'),
          ],
        ),
      );
    }

    // hardHide
    final int revealedCount = _tick % (allWords.length + 2);
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (int i = 0; i < _ayahA.length; i++)
            i < revealedCount
                ? _wordChip(_ayahA[i], active: i == revealedCount - 1)
                : _blankPill(i == 0 || i == 3 ? 40 : 22, active: i == revealedCount),
          _ayahNum('٢'),
          for (int j = 0; j < _ayahB.length; j++)
            (4 + j) < revealedCount
                ? _wordChip(_ayahB[j], active: 4 + j == revealedCount - 1)
                : _blankPill(34, active: 4 + j == revealedCount),
          _ayahNum('٣'),
        ],
      ),
    );
  }
}
