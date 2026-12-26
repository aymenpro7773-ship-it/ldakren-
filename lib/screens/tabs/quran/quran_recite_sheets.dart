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
                              final target = await _findExactSurahStartAyah(s.number);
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
    if (_isReciteListening) _pauseRecitingOnLeave(updateUi: true);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF141D1B) : Colors.white;
    final cardBg = isDark ? const Color(0xFF1C2725) : const Color(0xFFF6F9F8);
    final ink = isDark ? const Color(0xFFEAF3F0) : const Color(0xFF182421);
    final sub = isDark ? Colors.white60 : const Color(0xFF5D6D69);
    const teal = Color(0xFF0F766E);
    const gold = Color(0xFFD97706);

    final pageAyahs = _pageMemoryCache[_currentPage];
    final pageSurahs = _surahsOnPage(_currentPage, pageAyahs);
    int selectedSurahNum = startAyah?.surahNumber ??
        ((_reciteAyah != null && _reciteAyah!.page == _currentPage)
            ? _reciteAyah!.surahNumber
            : pageSurahs.first.number);
    int activeTab = 0;

    bool settingsSheetOpen = true;
    final scopeBefore = _reciteScopeMode;
    final listenOnlyBefore = _reciteTalqeenListenOnly;
    final wasListening = _isReciteListening;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: sheetBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final targetStartAyah = startAyah != null && startAyah.surahNumber == selectedSurahNum
              ? startAyah
              : _firstAyahOfSurahOnPage(pageAyahs, selectedSurahNum);

          Widget segTab(int idx, IconData icon, String label) {
            final sel = activeTab == idx;
            return Expanded(
              child: GestureDetector(
                onTap: () => setSheetState(() => activeTab = idx),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  decoration: BoxDecoration(
                    color: sel ? teal : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(icon, size: 16, color: sel ? Colors.white : sub),
                      const SizedBox(width: 5),
                      Text(
                        label,
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 12.2,
                          fontWeight: FontWeight.bold,
                          color: sel ? Colors.white : ink,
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
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.82),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                    child: Column(
                      children: [
                        Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                            color: sub.withOpacity(0.32),
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(7),
                              decoration: BoxDecoration(
                                color: teal.withOpacity(0.14),
                                borderRadius: BorderRadius.circular(11),
                              ),
                              child: const Icon(Icons.mic_rounded, color: teal, size: 20),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'التسميع والتلقين',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.bold,
                                  color: ink,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(
                                color: gold.withOpacity(0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                '⭐ ${_toArabicDigits(_reciteTotalPoints)}',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.bold,
                                  color: gold,
                                ),
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              icon: Icon(Icons.close_rounded, color: sub),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: cardBg,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(color: sub.withOpacity(0.16)),
                          ),
                          child: Row(
                            children: [
                              segTab(0, Icons.play_circle_outline_rounded, 'البدء'),
                              segTab(1, Icons.tune_rounded, 'الأسلوب'),
                              segTab(2, Icons.graphic_eq_rounded, 'المحرك'),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: sub.withOpacity(0.14)),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                      child: activeTab == 0
                          ? _buildReciteQuickTab(
                              ctx: ctx,
                              setSheetState: setSheetState,
                              primary: primary,
                              isDark: isDark,
                              cardBg: cardBg,
                              ink: ink,
                              sub: sub,
                              pageSurahs: pageSurahs,
                              selectedSurahNum: selectedSurahNum,
                              targetStartAyah: targetStartAyah,
                              onSelectSurah: (s) => setSheetState(() => selectedSurahNum = s),
                              onEditStyle: () => setSheetState(() => activeTab = 1),
                              isSheetOpen: () => settingsSheetOpen,
                            )
                          : (activeTab == 1
                              ? _buildReciteStyleTab(
                                  setSheetState: setSheetState,
                                  primary: primary,
                                  isDark: isDark,
                                  ink: ink,
                                  sub: sub,
                                )
                              : _buildReciteEngineTab(
                                  ctx: ctx,
                                  setSheetState: setSheetState,
                                  primary: primary,
                                  isDark: isDark,
                                  cardBg: cardBg,
                                  ink: ink,
                                  sub: sub,
                                )),
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                    decoration: BoxDecoration(
                      color: sheetBg,
                      border: Border(top: BorderSide(color: sub.withOpacity(0.16))),
                    ),
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _reciteScopeMode == _ReciteScopeMode.talqeen
                            ? const Color(0xFF2563EB)
                            : teal,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        var target = targetStartAyah;
                        if (target == null) {
                          target = await _findExactSurahStartAyah(selectedSurahNum);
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
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() {
      settingsSheetOpen = false;
      unawaited(_applyReciteSettingsAfterSheet(
        scopeBefore: scopeBefore,
        listenOnlyBefore: listenOnlyBefore,
        wasListening: wasListening,
      ));
    });
  }

  Widget _buildReciteQuickTab({
    required BuildContext ctx,
    required StateSetter setSheetState,
    required Color primary,
    required bool isDark,
    required Color cardBg,
    required Color ink,
    required Color sub,
    required List<_SurahInfo> pageSurahs,
    required int selectedSurahNum,
    required _QuranAyah? targetStartAyah,
    required ValueChanged<int> onSelectSurah,
    required VoidCallback onEditStyle,
    required bool Function() isSheetOpen,
  }) {
    const teal = Color(0xFF0F766E);
    const gold = Color(0xFFD97706);
    final ayahReciter = _resolveAyahReciter();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_reciteLastPage != null &&
            _reciteLastAyahKey != null &&
            _reciteLastSurahNum != null &&
            _reciteLastAyahNum != null) ...[
          ListTile(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: gold.withOpacity(0.38)),
            ),
            tileColor: gold.withOpacity(isDark ? 0.16 : 0.09),
            leading: const Icon(Icons.history_rounded, color: gold),
            title: Text(
              'متابعة من حيث توقفت',
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: ink,
              ),
            ),
            subtitle: Text(
              'سورة ${_surahByNumber(_reciteLastSurahNum!).name} • آية ${_toArabicDigits(_reciteLastAyahNum!)} • ص ${_toArabicDigits(_reciteLastPage!)}',
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                fontSize: 11.2,
                color: sub,
              ),
            ),
            trailing: const Icon(Icons.play_arrow_rounded, color: gold),
            onTap: () async {
              Navigator.pop(ctx);
              final rPage = _reciteLastPage!.clamp(1, _totalPages);
              await _ensurePageLoaded(rPage);
              final list = _pageMemoryCache[rPage] ?? const <_QuranAyah>[];
              if (list.isNotEmpty && mounted) {
                final target = list.firstWhere(
                  (a) => a.key == _reciteLastAyahKey,
                  orElse: () => list.first,
                );
                _jumpToPage(rPage);
                await _startRecitingFromAyah(target);
              }
            },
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
                      color: selectedSurahNum == s.number ? Colors.white : ink,
                    ),
                  ),
                  selectedColor: primary,
                  onSelected: (_) => onSelectSurah(s.number),
                ),
            ],
          ),
          const SizedBox(height: 10),
        ],
        Container(
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: sub.withOpacity(0.16)),
          ),
          child: Column(
            children: [
              ListTile(
                leading: Icon(Icons.menu_book_rounded, color: primary),
                title: Text(
                  'سورة ${_surahByNumber(selectedSurahNum).name}',
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 13.5,
                    fontWeight: FontWeight.bold,
                    color: ink,
                  ),
                ),
                subtitle: Text(
                  'السورة المختارة للبدء',
                  style: TextStyle(fontSize: 11, color: sub),
                ),
                trailing: Text(
                  'تغيير ▾',
                  style: TextStyle(color: primary, fontWeight: FontWeight.bold),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _openReciteSurahPicker(primary);
                },
              ),
              Divider(height: 1, indent: 16, endIndent: 16, color: sub.withOpacity(0.14)),
              ListTile(
                leading: const Icon(Icons.school_rounded, color: teal),
                title: Text(
                  ayahReciter.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 13.2,
                    fontWeight: FontWeight.bold,
                    color: ink,
                  ),
                ),
                subtitle: Text(
                  'قارئ التصحيح والمعلّم',
                  style: TextStyle(fontSize: 11, color: sub),
                ),
                trailing: const Text(
                  'تغيير ▾',
                  style: TextStyle(color: teal, fontWeight: FontWeight.bold),
                ),
                onTap: () => _openAudioReciterSheet(
                  primary,
                  forReciteReply: true,
                  onReplyReciterChanged: () {
                    if (isSheetOpen() && ctx.mounted) setSheetState(() {});
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: teal.withOpacity(isDark ? 0.14 : 0.06),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: teal.withOpacity(0.22)),
          ),
          child: Row(
            children: [
              const Icon(Icons.auto_awesome_rounded, size: 18, color: teal),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'الوضع: ${_reciteScopeMode.label} • الإخفاء: ${_reciteHideMode.label}${_localAsrDownloaded && _reciteUseLocalAsr ? ' • بدون نت ✓' : ''}',
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 11.6,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                ),
              ),
              TextButton(
                onPressed: onEditStyle,
                child: const Text(
                  'تعديل',
                  style: TextStyle(color: teal, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: const Color(0xFF7C3AED).withOpacity(0.25)),
          ),
          tileColor: isDark ? const Color(0xFF1F2438) : const Color(0xFFF3EFFB),
          leading: const Icon(Icons.school_rounded, color: Color(0xFF6D28D9)),
          title: Text(
            'كيف تريد أن تقرأ؟ • دليل الأوضاع',
            style: AppTheme.resolveFontStyle(
              widget.fontFamily,
              fontSize: 12.8,
              fontWeight: FontWeight.bold,
              color: ink,
            ),
          ),
          subtitle: Text(
            _reciteLessonDone
                ? 'معاينة مرئية للأوضاع وإعادة التخصيص'
                : 'شرح مصوّر واختبار قصير لاختيار طريقتك',
            style: TextStyle(fontSize: 11, color: sub),
          ),
          trailing: Icon(Icons.chevron_left_rounded, color: sub),
          onTap: () async {
            Navigator.pop(ctx);
            var target = targetStartAyah;
            if (target == null) {
              target = await _findExactSurahStartAyah(selectedSurahNum);
            }
            if (target != null && mounted) {
              await _startRecitingFromAyah(
                target,
                resetProgress: true,
                autoStartListen: true,
              );
            }
          },
        ),
      ],
    );
  }

  Widget _buildReciteStyleTab({
    required StateSetter setSheetState,
    required Color primary,
    required bool isDark,
    required Color ink,
    required Color sub,
  }) {
    const teal = Color(0xFF0F766E);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'طريقة التسميع',
          style: AppTheme.resolveFontStyle(
            widget.fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: ink,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 7,
          runSpacing: 7,
          children: [
            for (final mode in const <_ReciteScopeMode>[
              _ReciteScopeMode.ayahByAyah,
              _ReciteScopeMode.continuous,
              _ReciteScopeMode.fullPage,
              _ReciteScopeMode.fullSurah,
              _ReciteScopeMode.talqeen,
              _ReciteScopeMode.guidedFollow,
            ])
              ChoiceChip(
                selected: _reciteScopeMode == mode,
                label: Text(
                  mode.label,
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 11.8,
                    fontWeight: FontWeight.bold,
                    color: _reciteScopeMode == mode ? Colors.white : ink,
                  ),
                ),
                selectedColor: teal,
                backgroundColor: teal.withOpacity(0.08),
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
          style: AppTheme.resolveFontStyle(widget.fontFamily, fontSize: 11.3, color: sub),
        ),
        if (_reciteScopeMode == _ReciteScopeMode.talqeen) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: const Color(0xFF2563EB).withOpacity(isDark ? 0.16 : 0.07),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFF2563EB).withOpacity(0.28)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'تكرار المعلّم لكل آية:',
                  style: AppTheme.resolveFontStyle(
                    widget.fontFamily,
                    fontSize: 12.2,
                    fontWeight: FontWeight.bold,
                    color: ink,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final rep in const <int>[1, 2, 3, 5, 7, 10])
                      ChoiceChip(
                        selected: _reciteTalqeenRepeats == rep,
                        label: Text(rep == 1 ? 'مرة' : '${_toArabicDigits(rep)}×'),
                        selectedColor: const Color(0xFF2563EB),
                        labelStyle: TextStyle(
                          fontSize: 11.6,
                          fontWeight: FontWeight.bold,
                          color: _reciteTalqeenRepeats == rep ? Colors.white : ink,
                        ),
                        onSelected: (_) {
                          _applyState(() => _reciteTalqeenRepeats = rep);
                          setSheetState(() {});
                          unawaited(_persistRecitePrefs());
                        },
                      ),
                  ],
                ),
                SwitchListTile.adaptive(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeColor: teal,
                  title: Text(
                    'استماع وترديد بدون ميكروفون',
                    style: AppTheme.resolveFontStyle(widget.fontFamily, fontSize: 12.2, color: ink),
                  ),
                  value: _reciteTalqeenListenOnly,
                  onChanged: (v) {
                    _applyState(() => _reciteTalqeenListenOnly = v);
                    setSheetState(() {});
                    unawaited(_persistRecitePrefs());
                  },
                ),
                SwitchListTile.adaptive(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeColor: teal,
                  title: Text(
                    'إظهار الآية أثناء سماع الشيخ فقط',
                    style: AppTheme.resolveFontStyle(widget.fontFamily, fontSize: 12.2, color: ink),
                  ),
                  value: _reciteShowWhileListening,
                  onChanged: (v) {
                    _applyState(() => _reciteShowWhileListening = v);
                    setSheetState(() {});
                    unawaited(_persistRecitePrefs());
                  },
                ),
              ],
            ),
          ),
        ],
        if (_reciteScopeMode != _ReciteScopeMode.guidedFollow) ...[
          const SizedBox(height: 14),
          Text(
            'إخفاء النص',
            style: AppTheme.resolveFontStyle(
              widget.fontFamily,
              fontSize: 13,
              fontWeight: FontWeight.bold,
              color: ink,
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: [
              for (final hm in const <_ReciteHideMode>[
                _ReciteHideMode.none,
                _ReciteHideMode.firstWordOnly,
                _ReciteHideMode.firstTwoWords,
                _ReciteHideMode.halfAyah,
                _ReciteHideMode.currentAyah,
                _ReciteHideMode.halfPage,
                _ReciteHideMode.fullPage,
              ])
                ChoiceChip(
                  selected: _reciteHideMode == hm,
                  label: Text(
                    hm.label,
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 11.6,
                      fontWeight: FontWeight.w600,
                      color: _reciteHideMode == hm ? Colors.white : ink,
                    ),
                  ),
                  selectedColor: primary,
                  backgroundColor: primary.withOpacity(0.07),
                  onSelected: (_) {
                    _applyState(() {
                      _reciteHideMode = hm;
                      if (hm != _ReciteHideMode.none) _reciteLastNonZeroHideMode = hm;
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
        const SizedBox(height: 14),
        Text(
          'عند الخطأ في التسميع',
          style: AppTheme.resolveFontStyle(
            widget.fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.bold,
            color: ink,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: ChoiceChip(
                selected: !_reciteFullAyahOnMistake,
                label: Center(
                  child: Text(
                    'كلمة الخطأ فقط',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 11.8,
                      fontWeight: FontWeight.bold,
                      color: !_reciteFullAyahOnMistake ? Colors.white : ink,
                    ),
                  ),
                ),
                selectedColor: teal,
                onSelected: (_) {
                  _applyState(() => _reciteFullAyahOnMistake = false);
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
                    'الآية كاملة',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 11.8,
                      fontWeight: FontWeight.bold,
                      color: _reciteFullAyahOnMistake ? Colors.white : ink,
                    ),
                  ),
                ),
                selectedColor: primary,
                onSelected: (_) {
                  _applyState(() => _reciteFullAyahOnMistake = true);
                  setSheetState(() {});
                  unawaited(_persistRecitePrefs());
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            FilterChip(
              selected: _reciteVibrateOnMistake,
              label: const Text('اهتزاز عند الخطأ'),
              selectedColor: teal,
              checkmarkColor: Colors.white,
              labelStyle: TextStyle(fontSize: 11.6, color: _reciteVibrateOnMistake ? Colors.white : ink),
              onSelected: (v) {
                _applyState(() => _reciteVibrateOnMistake = v);
                setSheetState(() {});
                unawaited(_persistRecitePrefs());
              },
            ),
            FilterChip(
              selected: _reciteSilentCorrection,
              label: const Text('تصحيح صامت'),
              selectedColor: primary,
              checkmarkColor: Colors.white,
              labelStyle: TextStyle(fontSize: 11.6, color: _reciteSilentCorrection ? Colors.white : ink),
              onSelected: (v) {
                _applyState(() => _reciteSilentCorrection = v);
                setSheetState(() {});
                unawaited(_persistRecitePrefs());
              },
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildReciteEngineTab({
    required BuildContext ctx,
    required StateSetter setSheetState,
    required Color primary,
    required bool isDark,
    required Color cardBg,
    required Color ink,
    required Color sub,
  }) {
    const teal = Color(0xFF0F766E);

    Widget sw(String title, bool val, void Function(bool) onChange) =>
        SwitchListTile.adaptive(
          dense: true,
          contentPadding: EdgeInsets.zero,
          activeColor: teal,
          title: Text(
            title,
            style: AppTheme.resolveFontStyle(
              widget.fontFamily,
              fontSize: 12.2,
              color: ink,
            ),
          ),
          value: val,
          onChanged: (v) {
            _applyState(() => onChange(v));
            setSheetState(() {});
            unawaited(_persistRecitePrefs());
          },
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: _localAsrDownloaded
                ? teal.withOpacity(isDark ? 0.16 : 0.08)
                : cardBg,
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
                          ? 'المحرك القرآني بدون نت مفعّل ✓'
                          : 'محرك قرآني خفيف بدون نت (~١٩ ميجا)',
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
                      tooltip: 'حذف النموذج',
                      icon: Icon(Icons.delete_outline_rounded, size: 19, color: sub),
                      onPressed: () =>
                          unawaited(_confirmDeleteLocalAsr(ctx, setSheetState)),
                    ),
                ],
              ),
              if (_localAsrDownloading) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: _localAsrDownloadProgress > 0
                      ? _localAsrDownloadProgress
                      : null,
                  minHeight: 7,
                  backgroundColor: teal.withOpacity(0.16),
                  valueColor: const AlwaysStoppedAnimation<Color>(teal),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${(_localAsrReceivedBytes / (1024 * 1024)).toStringAsFixed(1)} / ${(_localAsrTotalBytes / (1024 * 1024)).toStringAsFixed(1)} ميجا (${(_localAsrDownloadProgress * 100).round()}%)',
                        style: TextStyle(fontSize: 11.2, color: sub),
                      ),
                    ),
                    TextButton(
                      onPressed: () =>
                          OfflineQuranAsrService.instance.cancelDownload(),
                      child: const Text(
                        'إلغاء',
                        style: TextStyle(color: Colors.redAccent),
                      ),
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
                            ? 'يعمل بنت وبدون نت بدقة قرآنية مخصّصة.'
                            : 'موقوف مؤقتاً — يعمل بمحرك الجهاز.',
                        style: TextStyle(fontSize: 11.2, color: sub),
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
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.verified_user_rounded, size: 17),
                  label: const Text(
                    'فحص جاهزية المحرك الآن',
                    style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.bold),
                  ),
                  onPressed: () async {
                    setSheetState(() =>
                        _localAsrStatusMsg = 'جاري فحص الملفات وتهيئة المحرك...');
                    final check =
                        await OfflineQuranAsrService.instance.verifyEngineHealth();
                    if (!mounted) return;
                    _applyState(() => _localAsrStatusMsg = check.summary);
                    try {
                      setSheetState(() {});
                    } catch (_) {}
                  },
                ),
              ] else ...[
                const SizedBox(height: 4),
                Text(
                  _localAsrStatusMsg ??
                      'تحميل اختياري لمرة واحدة (~١٩ ميجابايت) يعمل بدون إنترنت وبتعرّف أدق.',
                  style: TextStyle(fontSize: 11.2, color: sub),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: teal,
                    side: const BorderSide(color: teal),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(11),
                    ),
                  ),
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: const Text(
                    'تحميل المحرك القرآني الخفيف (~١٩ ميجا)',
                    style: TextStyle(fontSize: 12.2, fontWeight: FontWeight.bold),
                  ),
                  onPressed: () => unawaited(_startLocalAsrDownload(setSheetState)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'مهلة الانتقال بعد كل آية:',
          style: AppTheme.resolveFontStyle(
            widget.fontFamily,
            fontSize: 12.2,
            fontWeight: FontWeight.bold,
            color: ink,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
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
                labelStyle: TextStyle(
                  fontSize: 11.8,
                  color: _reciteAdvanceDelayMs == opt.$1 ? Colors.white : ink,
                ),
                onSelected: (_) {
                  _applyState(() => _reciteAdvanceDelayMs = opt.$1);
                  setSheetState(() {});
                  unawaited(_persistRecitePrefs());
                },
              ),
          ],
        ),
        if (_reciteScopeMode == _ReciteScopeMode.talqeen) ...[
          const SizedBox(height: 10),
          Text(
            'سرعة صوت المعلّم:',
            style: AppTheme.resolveFontStyle(
              widget.fontFamily,
              fontSize: 12.2,
              fontWeight: FontWeight.bold,
              color: ink,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              for (final spd in const <double>[0.75, 1.0, 1.25])
                ChoiceChip(
                  selected: (_reciteAudioRate - spd).abs() < 0.01,
                  label: Text(
                    spd == 0.75 ? 'بطيء' : (spd == 1.0 ? 'طبيعي' : 'أسرع'),
                  ),
                  selectedColor: primary,
                  labelStyle: TextStyle(
                    fontSize: 11.8,
                    color: (_reciteAudioRate - spd).abs() < 0.01
                        ? Colors.white
                        : ink,
                  ),
                  onSelected: (_) {
                    _applyState(() => _reciteAudioRate = spd);
                    setSheetState(() {});
                    unawaited(_persistRecitePrefs());
                  },
                ),
            ],
          ),
          if (_reciteTalqeenListenOnly) ...[
            const SizedBox(height: 10),
            Text(
              'مهلة الترديد بدون مايك:',
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                fontSize: 12.2,
                fontWeight: FontWeight.bold,
                color: ink,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final opt in const <(int, String)>[
                  (1500, 'قصير'),
                  (2400, 'متوسط'),
                  (4000, 'طويل'),
                  (6000, 'هادئ'),
                ])
                  ChoiceChip(
                    selected: _reciteRepeatWaitMs == opt.$1,
                    label: Text(opt.$2),
                    selectedColor: primary,
                    labelStyle: TextStyle(
                      fontSize: 11.8,
                      color: _reciteRepeatWaitMs == opt.$1 ? Colors.white : ink,
                    ),
                    onSelected: (_) {
                      _applyState(() => _reciteRepeatWaitMs = opt.$1);
                      setSheetState(() {});
                      unawaited(_persistRecitePrefs());
                    },
                  ),
              ],
            ),
          ],
        ],
        const SizedBox(height: 8),
        sw('التصحيح الصوتي التلقائي عند الخطأ', _reciteAutoCorrectOnMistake,
            (v) => _reciteAutoCorrectOnMistake = v),
        sw('إكمال الاستماع تلقائياً بعد التصحيح', _reciteAutoResumeAfterCorrect,
            (v) => _reciteAutoResumeAfterCorrect = v),
        sw('انتقال يدوي بزر "التالية" بعد كل آية', _reciteManualNextAfterAyah,
            (v) => _reciteManualNextAfterAyah = v),
        const SizedBox(height: 10),
        Material(
          color: isDark ? const Color(0xFF102A27) : const Color(0xFFECFDF5),
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              Navigator.pop(ctx);
              _openOfflineCorrectionAudioSheet(primary);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: teal.withOpacity(0.32)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.download_for_offline_rounded, color: teal, size: 21),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'تحميل صوت التصحيح والتلقين أوفلاين',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontSize: 12.6,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : const Color(0xFF064E3B),
                          ),
                        ),
                        Text(
                          _ayahOfflineDownloading
                              ? 'جاري التحميل: ${_toArabicDigits(_ayahOfflineDoneCount)}/${_toArabicDigits(_ayahOfflineTotalCount)} آية'
                              : 'اختر الشيخ + جزء (١–٣٠) أو سورة (١–١١٤) بحجم خفيف',
                          style: TextStyle(fontSize: 10.9, color: sub),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_left_rounded, color: teal, size: 20),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        sw('الناطق الصوتي أوفلاين عند الخطأ (TTS بديل بدون نت)', _reciteOfflineTtsFallback,
            (v) => _reciteOfflineTtsFallback = v),
        sw('تلميح بالحرف الأول للكلمات المخفية', _reciteHintFirstLetter,
            (v) => _reciteHintFirstLetter = v),
        sw('وضع التسهيل المتسامح مع المدود والوقفات', _reciteLenientMode,
            (v) => _reciteLenientMode = v),
        if (_reciteScopeMode == _ReciteScopeMode.talqeen)
          sw('إشارة واهتزاز لطيف عند دورك للترديد', _reciteBeepOnTurn,
              (v) => _reciteBeepOnTurn = v),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            _reciteEngineLabel(),
            style: TextStyle(fontSize: 11.2, color: sub),
          ),
        ),
      ],
    );
  }
}
