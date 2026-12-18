import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../services/azkari_hub_service.dart';
import '../../theme/app_theme.dart';

class TasbihTab extends StatefulWidget {
  final String fontFamily;
  final double appFontScale;
  final ValueChanged<int>? onTasbihUpdated;

  const TasbihTab({
    super.key,
    this.fontFamily = 'Cairo',
    this.appFontScale = 1.0,
    this.onTasbihUpdated,
  });

  @override
  State<TasbihTab> createState() => _TasbihTabState();
}

class _TasbihTabState extends State<TasbihTab> {
  static const String _customPhrasesPrefsKey = 'azkari_custom_tasbih_phrases_v1';
  static const String _cycleBaseTotalKey = 'azkari_tasbih_cycle_base_v1';
  static const String _customTargetPrefsKey = 'azkari_tasbih_target_v1';

  static const List<String> _defaultPhrases = <String>[
    'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ',
    'سُبْحَانَ اللَّهِ الْعَظِيمِ',
    'الْحَمْدُ لِلَّهِ',
    'اللَّهُ أَكْبَرُ',
    'أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ وَأَتُوبُ إِلَيْهِ',
    'لَا إِلَهَ إِلَّا اللَّهُ',
    'لَا حَوْلَ وَلَا قُوَّةَ إِلَّا بِاللَّهِ',
    'سُبْحَانَ اللَّهِ، وَالْحَمْدُ لِلَّهِ، وَلَا إِلَهَ إِلَّا اللَّهُ، وَاللَّهُ أَكْبَرُ',
    'اللَّهُمَّ صَلِّ وَسَلِّمْ عَلَى نَبِيِّنَا مُحَمَّدٍ',
    'لَا إِلَهَ إِلَّا أَنْتَ سُبْحَانَكَ إِنِّي كُنْتُ مِنَ الظَّالِمِينَ',
    'حَسْبُنَا اللَّهُ وَنِعْمَ الْوَكِيلُ',
    'رَبِّ اغْفِرْ لِي وَتُبْ عَلَيَّ إِنَّكَ أَنْتَ التَّوَّابُ الْغَفُورُ',
    'سُبْحَانَ اللَّهِ عَدَدَ خَلْقِهِ، وَرِضَا نَفْسِهِ، وَزِنَةَ عَرْشِهِ، وَمِدَادَ كَلِمَاتِهِ',
    'لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ، لَهُ الْمُلْكُ وَلَهُ الْحَمْدُ وَهُوَ عَلَى كُلِّ شَيْءٍ قَدِيرٌ',
  ];

  static const List<int> _targets = <int>[33, 100, 1000, 10000];

  List<String> _phrases = List<String>.from(_defaultPhrases);
  int _selectedPhraseIndex = 0;
  int _targetCount = 33;
  int _cycleCount = 0;
  int _cycleBaseTotal = 0;
  int _totalCount = 0;
  int _lastMilestoneHit = 0;
  int _resetEpoch = 0;
  bool _soundEnabled = true;
  bool _vibrateEnabled = true;

  int _computeCycleCount(int total, int target, int baseTotal) {
    final int progress = total - baseTotal;
    if (progress <= 0) return 0;
    if (target <= 0) return progress;
    final int mod = progress % target;
    return mod == 0 ? target : mod;
  }

  @override
  void initState() {
    super.initState();
    _loadInitialState();
  }

  Future<void> _loadCustomPhrases() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_customPhrasesPrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = json.decode(raw);
        if (decoded is List) {
          final customList = decoded
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
          final merged = <String>[..._defaultPhrases];
          for (final item in customList) {
            if (!merged.contains(item)) {
              merged.add(item);
            }
          }
          _phrases = merged;
        }
      }
    } catch (_) {}
  }

  Future<void> _saveCustomPhrase(String phrase) async {
    final clean = phrase.trim();
    if (clean.isEmpty) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      List<String> existing = <String>[];
      final raw = prefs.getString(_customPhrasesPrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = json.decode(raw);
        if (decoded is List) {
          existing = decoded
              .map((e) => e.toString().trim())
              .where((e) => e.isNotEmpty)
              .toList();
        }
      }
      if (!existing.contains(clean) && !_defaultPhrases.contains(clean)) {
        existing.add(clean);
        await prefs.setString(_customPhrasesPrefsKey, json.encode(existing));
      }
      await _loadCustomPhrases();
      if (!mounted) return;
      final idx = _phrases.indexOf(clean);
      setState(() {
        if (idx >= 0) {
          _selectedPhraseIndex = idx;
        }
      });
      await AzkariHubService.setTasbihPhrase(clean);
    } catch (_) {}
  }

  Future<void> _loadInitialState() async {
    await _loadCustomPhrases();
    final prefs = await SharedPreferences.getInstance();
    final total = await AzkariHubService.getTasbihCount();
    final phrase = await AzkariHubService.getTasbihPhrase();
    if (!mounted) return;

    final int savedTarget =
        (prefs.getInt(_customTargetPrefsKey) ?? 33).clamp(1, 1000000);
    final int safeTotal = total;
    final int savedBase =
        (prefs.getInt(_cycleBaseTotalKey) ?? 0).clamp(0, safeTotal);
    final int phraseIdx = _phrases.indexOf(phrase);
    setState(() {
      _targetCount = savedTarget;
      _totalCount = safeTotal;
      _cycleBaseTotal = savedBase;
      _cycleCount = _computeCycleCount(safeTotal, savedTarget, savedBase);
      _lastMilestoneHit =
          savedTarget > 0 ? (safeTotal ~/ savedTarget) * savedTarget : 0;
      if (phraseIdx >= 0) {
        _selectedPhraseIndex = phraseIdx;
      }
    });
  }

  Future<void> _applyNewTarget(int nextTarget) async {
    final safeTarget = nextTarget.clamp(1, 1000000);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_customTargetPrefsKey, safeTarget);
    if (!mounted) return;
    setState(() {
      _targetCount = safeTarget;
      _cycleCount = _computeCycleCount(_totalCount, safeTarget, _cycleBaseTotal);
      _lastMilestoneHit = (_totalCount ~/ safeTarget) * safeTarget;
    });
  }

  void _triggerMilestoneFeedback(int reachedTotal) {
    if (_vibrateEnabled) {
      HapticFeedback.mediumImpact();
    }
    if (_soundEnabled) {
      SystemSound.play(SystemSoundType.alert);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(milliseconds: 1200),
          content: Text(
            'أتممت نقطة الهدف ($reachedTotal)',
            style: AppTheme.resolveFontStyle(widget.fontFamily),
          ),
        ),
      );
  }

  void _checkAndNotifyMilestones(int previousTotal, int newTotal) {
    if (_targetCount <= 0 || newTotal <= previousTotal) return;
    final int prevMilestones = previousTotal ~/ _targetCount;
    final int newMilestones = newTotal ~/ _targetCount;
    if (newMilestones > prevMilestones) {
      final int milestoneValue = newMilestones * _targetCount;
      _lastMilestoneHit = milestoneValue;
      _triggerMilestoneFeedback(milestoneValue);
    }
  }

  Future<void> _onTapTasbih() async {
    if (_vibrateEnabled) {
      HapticFeedback.lightImpact();
    }
    if (_soundEnabled) {
      SystemSound.play(SystemSoundType.click);
    }

    final int prevTotal = _totalCount;
    final int epoch = _resetEpoch;
    final currentPhrase = _phrases[_selectedPhraseIndex];

    if (mounted) {
      final optimistic = prevTotal + 1;
      setState(() {
        _totalCount = optimistic;
        _cycleCount =
            _computeCycleCount(optimistic, _targetCount, _cycleBaseTotal);
      });
      _checkAndNotifyMilestones(prevTotal, optimistic);
    }

    final nextTotal = await AzkariHubService.incrementTasbih(
      phrase: currentPhrase,
    );
    final int safeTotal = nextTotal;

    if (!mounted || epoch != _resetEpoch) return;
    if (safeTotal > _totalCount) {
      setState(() {
        _totalCount = safeTotal;
        _cycleCount =
            _computeCycleCount(safeTotal, _targetCount, _cycleBaseTotal);
      });
    }

    widget.onTasbihUpdated
        ?.call(_totalCount > safeTotal ? _totalCount : safeTotal);
  }

  Future<void> _showCustomTargetDialog() async {
    final controller = TextEditingController(text: '$_targetCount');
    final int? customVal = await showDialog<int>(
      context: context,
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(
              'كم تريد أن يكون وردك؟',
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                fontWeight: FontWeight.bold,
                fontSize: 16 * widget.appFontScale,
              ),
            ),
            content: TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                fontSize: 15 * widget.appFontScale,
              ),
              decoration: InputDecoration(
                hintText: 'مثال: 70 أو 500 أو 1000',
                hintStyle: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 13 * widget.appFontScale,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(
                  'إلغاء',
                  style: AppTheme.resolveFontStyle(widget.fontFamily),
                ),
              ),
              ElevatedButton(
                onPressed: () {
                  final parsed = int.tryParse(controller.text.trim()) ?? 0;
                  Navigator.of(ctx).pop(parsed >= 1 ? parsed : null);
                },
                child: Text(
                  'حفظ الهدف',
                  style: AppTheme.resolveFontStyle(widget.fontFamily),
                ),
              ),
            ],
          ),
        );
      },
    );
    controller.dispose();
    if (customVal != null && customVal >= 1) {
      await _applyNewTarget(customVal);
    }
  }

  Future<void> _showAddManualCountDialog() async {
    final controller = TextEditingController();
    final int? added = await showDialog<int>(
      context: context,
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(
              'إضافة يدوية لعدد الورد',
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                fontWeight: FontWeight.bold,
                fontSize: 16 * widget.appFontScale,
              ),
            ),
            content: TextField(
              controller: controller,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              style: AppTheme.resolveFontStyle(widget.fontFamily),
              decoration: InputDecoration(
                hintText: 'أدخل العدد المطلوب إضافته (مثلاً 100)',
                hintStyle: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 13 * widget.appFontScale,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(
                  'إلغاء',
                  style: AppTheme.resolveFontStyle(widget.fontFamily),
                ),
              ),
              ElevatedButton(
                onPressed: () {
                  final parsed = int.tryParse(controller.text.trim()) ?? 0;
                  Navigator.of(ctx).pop(parsed > 0 ? parsed : null);
                },
                child: Text(
                  'إضافة',
                  style: AppTheme.resolveFontStyle(widget.fontFamily),
                ),
              ),
            ],
          ),
        );
      },
    );
    controller.dispose();

    if (added == null || added <= 0) return;

    final int prevTotal = _totalCount;
    final int epoch = _resetEpoch;
    final String currentPhrase = _phrases[_selectedPhraseIndex];
    final int latestTotal = await AzkariHubService.incrementTasbihBy(
      added,
      phrase: currentPhrase,
    );

    if (!mounted || epoch != _resetEpoch) return;
    setState(() {
      _totalCount = latestTotal;
      _cycleCount =
          _computeCycleCount(latestTotal, _targetCount, _cycleBaseTotal);
    });

    _checkAndNotifyMilestones(prevTotal, latestTotal);
    widget.onTasbihUpdated?.call(latestTotal);
  }

  Future<void> _showAddCustomPhraseDialog() async {
    final controller = TextEditingController();
    final String? newPhrase = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(
              'إضافة ذكر خاص للمسبحة',
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                fontWeight: FontWeight.bold,
                fontSize: 16 * widget.appFontScale,
              ),
            ),
            content: TextField(
              controller: controller,
              maxLines: 2,
              style: AppTheme.resolveFontStyle(widget.fontFamily),
              decoration: InputDecoration(
                hintText: 'اكتب الذكر أو التسبيحة هنا...',
                hintStyle: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 13 * widget.appFontScale,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: Text(
                  'إلغاء',
                  style: AppTheme.resolveFontStyle(widget.fontFamily),
                ),
              ),
              ElevatedButton(
                onPressed: () {
                  final text = controller.text.trim();
                  Navigator.of(ctx).pop(text.isNotEmpty ? text : null);
                },
                child: Text(
                  'حفظ',
                  style: AppTheme.resolveFontStyle(widget.fontFamily),
                ),
              ),
            ],
          ),
        );
      },
    );
    controller.dispose();

    if (newPhrase == null || newPhrase.trim().isEmpty) return;
    await _saveCustomPhrase(newPhrase);
  }

  Future<void> _onResetCycle() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_cycleBaseTotalKey, _totalCount);
    if (!mounted) return;
    setState(() {
      _cycleBaseTotal = _totalCount;
      _cycleCount = 0;
    });
  }

  Future<void> _onResetAll() async {
    _resetEpoch++;
    await AzkariHubService.resetTasbih();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_cycleBaseTotalKey);
    if (!mounted) return;
    setState(() {
      _cycleBaseTotal = 0;
      _cycleCount = 0;
      _totalCount = 0;
      _lastMilestoneHit = 0;
    });
    widget.onTasbihUpdated?.call(0);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final lightAccent = Color.lerp(primary, Colors.white, 0.28) ?? primary;
    final darkAccent = Color.lerp(primary, Colors.black, 0.18) ?? primary;
    final scale = widget.appFontScale.clamp(0.85, 1.35);

    final int safeIndex = _selectedPhraseIndex.clamp(0, _phrases.length - 1);

    const int beadsCount = 33;
    final int activeBeads = _targetCount > 0
        ? ((_cycleCount / _targetCount) * beadsCount)
            .round()
            .clamp(0, beadsCount)
        : 0;
    final int progressPercent = _targetCount > 0
        ? (((_cycleCount / _targetCount) * 100).round()).clamp(0, 100)
        : 0;

    final bool isCustomTarget = !_targets.contains(_targetCount);

    return Directionality(
      textDirection: TextDirection.rtl,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final double availableWidth = constraints.maxWidth - 28;
          // حجم متجاوب وكبير مع إبقاء هامش كامل للإمام والخرزات دون أي قص
          final double rosarySize =
              (availableWidth * 0.90).clamp(245.0, 355.0);
          final double innerCircleSize = (rosarySize * 0.56).clamp(142.0, 202.0);
          final double counterFontSize = (innerCircleSize * 0.28).clamp(36.0, 56.0);

          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 14),
            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF141E30) : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: primary.withOpacity(0.25)),
                  ),
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<int>(
                      value: safeIndex,
                      isExpanded: true,
                      isDense: true,
                      icon: Icon(Icons.keyboard_arrow_down_rounded,
                          color: primary),
                      items: List.generate(_phrases.length, (i) {
                        return DropdownMenuItem<int>(
                          value: i,
                          child: Text(
                            _phrases[i],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 13.5 * scale,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        );
                      }),
                      onChanged: (val) async {
                        if (val == null || val < 0 || val >= _phrases.length) {
                          return;
                        }
                        setState(() => _selectedPhraseIndex = val);
                        await AzkariHubService.setTasbihPhrase(_phrases[val]);
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _showAddCustomPhraseDialog,
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 6),
                        ),
                        icon: const Icon(Icons.add_comment_rounded, size: 16),
                        label: Text(
                          'إضافة ذكر خاص',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5 * scale,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _showAddManualCountDialog,
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 6),
                        ),
                        icon: const Icon(Icons.exposure_plus_1_rounded, size: 16),
                        label: Text(
                          'إضافة يدوية',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5 * scale,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: _SmallToggleChip(
                        label: 'طقة خفيفة',
                        icon: Icons.volume_up_rounded,
                        active: _soundEnabled,
                        primary: primary,
                        isDark: isDark,
                        fontFamily: widget.fontFamily,
                        scale: scale,
                        onTap: () =>
                            setState(() => _soundEnabled = !_soundEnabled),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _SmallToggleChip(
                        label: 'اهتزاز خفيف',
                        icon: Icons.vibration_rounded,
                        active: _vibrateEnabled,
                        primary: primary,
                        isDark: isDark,
                        fontFamily: widget.fontFamily,
                        scale: scale,
                        onTap: () =>
                            setState(() => _vibrateEnabled = !_vibrateEnabled),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  alignment: WrapAlignment.center,
                  children: [
                    ..._targets.map((t) {
                      final selected = _targetCount == t;
                      return ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        label: Text(
                          '$t',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5 * scale,
                            color: selected ? Colors.white : null,
                          ),
                        ),
                        selected: selected,
                        selectedColor: primary,
                        onSelected: (_) => _applyNewTarget(t),
                      );
                    }),
                    if (isCustomTarget)
                      ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        label: Text(
                          'وردك: $_targetCount',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 11.5 * scale,
                            color: Colors.white,
                          ),
                        ),
                        selected: true,
                        selectedColor: primary,
                        onSelected: (_) => _showCustomTargetDialog(),
                      ),
                    ActionChip(
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      avatar:
                          Icon(Icons.edit_rounded, size: 15, color: primary),
                      label: Text(
                        'كم تريد أن يكون وردك؟',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontWeight: FontWeight.bold,
                          fontSize: 11.5 * scale,
                          color: primary,
                        ),
                      ),
                      onPressed: _showCustomTargetDialog,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: _onTapTasbih,
                  child: SizedBox(
                    width: rosarySize,
                    height: rosarySize,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        CustomPaint(
                          size: Size(rosarySize, rosarySize),
                          painter: _HeroRosaryPainter(
                            beadsCount: beadsCount,
                            activeBeads: activeBeads,
                            activeColor: primary,
                            highlightColor: lightAccent,
                            inactiveColor: isDark
                                ? const Color(0xFF334155)
                                : const Color(0xFFCBD5E1),
                          ),
                        ),
                        Container(
                          width: innerCircleSize,
                          height: innerCircleSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                lightAccent,
                                darkAccent,
                              ],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: primary.withOpacity(0.35),
                                blurRadius: 20,
                                spreadRadius: 3,
                              ),
                            ],
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '$_cycleCount',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: counterFontSize * scale.clamp(0.9, 1.15),
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  height: 1.05,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.22),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Directionality(
                                  textDirection: TextDirection.ltr,
                                  child: Text(
                                    '$_cycleCount / $_targetCount',
                                    style: AppTheme.resolveFontStyle(
                                      widget.fontFamily,
                                      fontSize: 12.5 * scale,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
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
                const SizedBox(height: 12),
                Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
                  decoration: BoxDecoration(
                    color: isDark ? const Color(0xFF141E30) : Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: primary.withOpacity(0.18),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _BottomMetricItem(
                          icon: Icons.flag_rounded,
                          value: '$_targetCount',
                          label: 'الهدف',
                          accentColor: primary,
                          fontFamily: widget.fontFamily,
                          scale: scale,
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 32,
                        color: Colors.grey.withOpacity(0.25),
                      ),
                      Expanded(
                        child: _BottomMetricItem(
                          icon: Icons.show_chart_rounded,
                          value: '$progressPercent%',
                          label: 'التقدم',
                          accentColor: primary,
                          fontFamily: widget.fontFamily,
                          scale: scale,
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 32,
                        color: Colors.grey.withOpacity(0.25),
                      ),
                      Expanded(
                        child: _BottomMetricItem(
                          icon: Icons.sync_rounded,
                          value: '$_totalCount',
                          label: 'الإجمالي',
                          accentColor: primary,
                          fontFamily: widget.fontFamily,
                          scale: scale,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_lastMilestoneHit > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    'آخر نقطة مكتملة: $_lastMilestoneHit',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 11.5 * scale,
                      color: primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _onResetCycle,
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 18),
                        label: Text(
                          'تصفير الدورة',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 12 * scale,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: _onResetAll,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primary,
                          foregroundColor: Colors.white,
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(vertical: 8),
                        ),
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: Text(
                          'إعادة ضبط الكل',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 12 * scale,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _HeroRosaryPainter extends CustomPainter {
  final int beadsCount;
  final int activeBeads;
  final Color activeColor;
  final Color highlightColor;
  final Color inactiveColor;

  _HeroRosaryPainter({
    required this.beadsCount,
    required this.activeBeads,
    required this.activeColor,
    required this.highlightColor,
    required this.inactiveColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final double minDim = math.min(size.width, size.height);
    // هامش كامل للإمام والخرزات حتى لا يُقصّ أي جزء على أي هاتف
    final double imamMargin = (minDim * 0.085).clamp(20.0, 32.0);
    final double radius = (minDim / 2) - imamMargin;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = inactiveColor.withOpacity(0.75)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    final double beadBaseRadius = (minDim * 0.025).clamp(5.8, 9.0);
    final topBead = Offset(center.dx, center.dy - radius - (beadBaseRadius * 0.35));
    final imamHead = Offset(center.dx, center.dy - radius - (imamMargin * 0.62));
    canvas.drawLine(
      topBead,
      imamHead,
      Paint()
        ..color = activeColor
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: imamHead,
          width: beadBaseRadius * 2.1,
          height: beadBaseRadius * 2.6,
        ),
        Radius.circular(beadBaseRadius * 0.8),
      ),
      Paint()..color = activeColor,
    );

    for (int i = 0; i < beadsCount; i++) {
      final angle = -math.pi / 2 + (2 * math.pi * i / beadsCount);
      final beadCenter = Offset(
        center.dx + radius * math.cos(angle),
        center.dy + radius * math.sin(angle),
      );

      final bool isCurrent = activeBeads > 0 && i == (activeBeads - 1);
      final bool isDone = i < activeBeads;

      final linkAngle = angle - (math.pi / beadsCount);
      final linkCenter = Offset(
        center.dx + radius * math.cos(linkAngle),
        center.dy + radius * math.sin(linkAngle),
      );
      canvas.drawCircle(
        linkCenter,
        (beadBaseRadius * 0.3).clamp(1.6, 2.8),
        Paint()..color = isDone ? activeColor.withOpacity(0.7) : inactiveColor,
      );

      final beadRadius = isCurrent ? beadBaseRadius * 1.18 : beadBaseRadius;
      final paint = Paint()
        ..color = isCurrent
            ? highlightColor
            : (isDone ? activeColor : inactiveColor);
      canvas.drawCircle(beadCenter, beadRadius, paint);

      canvas.drawCircle(
        Offset(
          beadCenter.dx - beadRadius * 0.35,
          beadCenter.dy - beadRadius * 0.35,
        ),
        (beadRadius * 0.32).clamp(1.6, 3.0),
        Paint()..color = Colors.white.withOpacity(0.45),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HeroRosaryPainter oldDelegate) {
    return oldDelegate.beadsCount != beadsCount ||
        oldDelegate.activeBeads != activeBeads ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.highlightColor != highlightColor ||
        oldDelegate.inactiveColor != inactiveColor;
  }
}

class _SmallToggleChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool active;
  final Color primary;
  final bool isDark;
  final String fontFamily;
  final double scale;
  final VoidCallback onTap;

  const _SmallToggleChip({
    required this.label,
    required this.icon,
    required this.active,
    required this.primary,
    required this.isDark,
    required this.fontFamily,
    required this.scale,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: active
              ? primary.withOpacity(0.14)
              : (isDark ? const Color(0xFF141E30) : Colors.white),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? primary : Colors.grey.withOpacity(0.3),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              size: 16,
              color: active ? primary : Colors.grey,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: AppTheme.resolveFontStyle(
                fontFamily,
                fontSize: 11.5 * scale,
                fontWeight: FontWeight.w600,
                color: active ? primary : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomMetricItem extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color accentColor;
  final String fontFamily;
  final double scale;

  const _BottomMetricItem({
    required this.icon,
    required this.value,
    required this.label,
    required this.accentColor,
    required this.fontFamily,
    required this.scale,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(
          icon,
          size: 16,
          color: accentColor,
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: AppTheme.resolveFontStyle(
            fontFamily,
            fontSize: 15 * scale,
            fontWeight: FontWeight.bold,
          ),
        ),
        Text(
          label,
          style: AppTheme.resolveFontStyle(
            fontFamily,
            fontSize: 11 * scale,
            color: Colors.grey,
          ),
        ),
      ],
    );
  }
}
