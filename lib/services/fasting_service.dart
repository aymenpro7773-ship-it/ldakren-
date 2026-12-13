import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'notification_service.dart';

class FastingStepSpec {
  final String id;
  final String title;
  final String subtitle;
  final IconData icon;

  const FastingStepSpec({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}

class FastingAudioTrackSpec {
  final String id;
  final String title;
  final String subtitle;
  final String assetPath;

  const FastingAudioTrackSpec({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.assetPath,
  });
}

class FastingCompanionState {
  final bool showFastingTab;
  final bool ramadanActive;
  final bool promptDismissed;
  final int activeDay; // 1..30
  final Set<int> completedDays;
  final String stepsDateKey;
  final Set<String> todayStepsDone;
  final int tasbihCount;
  final int tasbihTarget;
  final String tasbihPhrase;
  final bool suhoorReminderEnabled;
  final int suhoorMinutesBeforeFajr;
  final bool qiyamReminderEnabled;
  final TimeOfDay qiyamTime;
  final bool iftarDuaReminderEnabled;

  const FastingCompanionState({
    this.showFastingTab = true,
    this.ramadanActive = false,
    this.promptDismissed = false,
    this.activeDay = 1,
    this.completedDays = const <int>{},
    this.stepsDateKey = '',
    this.todayStepsDone = const <String>{},
    this.tasbihCount = 0,
    this.tasbihTarget = 100,
    this.tasbihPhrase = 'أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ وَأَتُوبُ إِلَيْهِ',
    this.suhoorReminderEnabled = false,
    this.suhoorMinutesBeforeFajr = 35,
    this.qiyamReminderEnabled = false,
    this.qiyamTime = const TimeOfDay(hour: 2, minute: 30),
    this.iftarDuaReminderEnabled = false,
  });

  FastingCompanionState copyWith({
    bool? showFastingTab,
    bool? ramadanActive,
    bool? promptDismissed,
    int? activeDay,
    Set<int>? completedDays,
    String? stepsDateKey,
    Set<String>? todayStepsDone,
    int? tasbihCount,
    int? tasbihTarget,
    String? tasbihPhrase,
    bool? suhoorReminderEnabled,
    int? suhoorMinutesBeforeFajr,
    bool? qiyamReminderEnabled,
    TimeOfDay? qiyamTime,
    bool? iftarDuaReminderEnabled,
  }) {
    return FastingCompanionState(
      showFastingTab: showFastingTab ?? this.showFastingTab,
      ramadanActive: ramadanActive ?? this.ramadanActive,
      promptDismissed: promptDismissed ?? this.promptDismissed,
      activeDay: (activeDay ?? this.activeDay).clamp(1, 30),
      completedDays: completedDays ?? this.completedDays,
      stepsDateKey: stepsDateKey ?? this.stepsDateKey,
      todayStepsDone: todayStepsDone ?? this.todayStepsDone,
      tasbihCount: (tasbihCount ?? this.tasbihCount).clamp(0, 1000000),
      tasbihTarget: (tasbihTarget ?? this.tasbihTarget).clamp(1, 10000),
      tasbihPhrase: tasbihPhrase ?? this.tasbihPhrase,
      suhoorReminderEnabled:
          suhoorReminderEnabled ?? this.suhoorReminderEnabled,
      suhoorMinutesBeforeFajr:
          (suhoorMinutesBeforeFajr ?? this.suhoorMinutesBeforeFajr)
              .clamp(10, 120),
      qiyamReminderEnabled: qiyamReminderEnabled ?? this.qiyamReminderEnabled,
      qiyamTime: qiyamTime ?? this.qiyamTime,
      iftarDuaReminderEnabled:
          iftarDuaReminderEnabled ?? this.iftarDuaReminderEnabled,
    );
  }
}

class FastingService {
  FastingService._();

  static const String _tabVisibleKey = 'azkari_fasting_tab_visible_v1';
  static const String _stateKey = 'azkari_fasting_companion_state_v1';

  static const int suhoorReminderId = 8251;
  static const int qiyamReminderId = 8252;
  static const int iftarReminderId = 8253;

  static final StreamController<bool> _tabVisibleController =
      StreamController<bool>.broadcast();
  static Stream<bool> get tabVisibleStream => _tabVisibleController.stream;

  static const List<FastingStepSpec> dailySteps = [
    FastingStepSpec(
      id: 'fajr_wird',
      title: 'ورد الفجر والصباح',
      subtitle: 'صفحتان من القرآن + أذكار الصباح',
      icon: Icons.wb_twilight_rounded,
    ),
    FastingStepSpec(
      id: 'dhuhr_wird',
      title: 'ورد الظهيرة والتلاوة',
      subtitle: 'صفحتان من ورد الجزء اليومي',
      icon: Icons.wb_sunny_outlined,
    ),
    FastingStepSpec(
      id: 'asr_duaa',
      title: 'دعاء قبل الغروب',
      subtitle: 'للصائم عند فطره دعوة لا تُرد',
      icon: Icons.auto_awesome_rounded,
    ),
    FastingStepSpec(
      id: 'iftar_adhkar',
      title: 'ذكر الإفطار والمساء',
      subtitle: 'ذهب الظمأ وابتلت العروق وثبت الأجر',
      icon: Icons.nightlight_round,
    ),
    FastingStepSpec(
      id: 'taraweeh_wird',
      title: 'ورد العشاء والتراويح',
      subtitle: 'تلاوة الجزء اليومي وصلاة القيام',
      icon: Icons.mosque_outlined,
    ),
    FastingStepSpec(
      id: 'suhoor_qiyam',
      title: 'السحور والاستغفار بالأسحار',
      subtitle: 'تسحروا فإن في السحور بركة',
      icon: Icons.nights_stay_outlined,
    ),
  ];

  static const List<String> tasbihPhrases = [
    'أَسْتَغْفِرُ اللَّهَ الْعَظِيمَ وَأَتُوبُ إِلَيْهِ',
    'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ، سُبْحَانَ اللَّهِ الْعَظِيمِ',
    'لَا إِلَهَ إِلَّا اللَّهُ وَحْدَهُ لَا شَرِيكَ لَهُ',
    'اللَّهُمَّ إِنَّكَ عَفُوٌّ تُحِبُّ الْعَفْوَ فَاعْفُ عَنِّي',
    'اللَّهُمَّ صَلِّ وَسَلِّمْ عَلَى نَبِيِّنَا مُحَمَّدٍ',
  ];

  static const List<FastingAudioTrackSpec> audioTracks = [
    FastingAudioTrackSpec(
      id: 'fasting_morning',
      title: 'أذكار الصباح هادئة',
      subtitle: 'بداية يوم الصيام بذكر الله',
      assetPath: 'audio/morning_adhkar.mp3',
    ),
    FastingAudioTrackSpec(
      id: 'fasting_evening',
      title: 'أذكار المساء وقبل الإفطار',
      subtitle: 'تلاوة وذكر لطمأنينة المساء',
      assetPath: 'audio/evening_adhkar.mp3',
    ),
    FastingAudioTrackSpec(
      id: 'fasting_kahf',
      title: 'تلاوة خاشعة — سورة الكهف',
      subtitle: 'استماع مريح أثناء الورد اليومي',
      assetPath: 'audio/kahf_dibrov.mp3',
    ),
    FastingAudioTrackSpec(
      id: 'fasting_ruqyah',
      title: 'آيات السكينة والرقية',
      subtitle: 'للسحور والتهجد وسكون القلب',
      assetPath: 'audio/ruqyah.mp3',
    ),
  ];

  static String todayDateKey() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  static Future<bool> isFastingTabVisible() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_tabVisibleKey) ?? true;
  }

  static Future<void> setFastingTabVisible(bool visible) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_tabVisibleKey, visible);
    if (!_tabVisibleController.isClosed) {
      _tabVisibleController.add(visible);
    }
  }

  static Future<FastingCompanionState> loadState({
    bool isHijriRamadan = false,
    int hijriRamadanDay = 1,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final visible = prefs.getBool(_tabVisibleKey) ?? true;
    final raw = prefs.getString(_stateKey);
    final today = todayDateKey();

    FastingCompanionState base = FastingCompanionState(
      showFastingTab: visible,
      ramadanActive: isHijriRamadan,
      activeDay: isHijriRamadan ? hijriRamadanDay.clamp(1, 30) : 1,
      stepsDateKey: today,
    );

    if (raw == null || raw.isEmpty) {
      return base;
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        final savedDate = (decoded['stepsDateKey'] ?? '').toString();
        final sameDay = savedDate == today;
        final doneDays = (decoded['completedDays'] is List)
            ? (decoded['completedDays'] as List)
                .map((e) => (e as num?)?.toInt() ?? 0)
                .where((d) => d >= 1 && d <= 30)
                .toSet()
            : <int>{};
        final todaySteps = (sameDay && decoded['todayStepsDone'] is List)
            ? (decoded['todayStepsDone'] as List)
                .map((e) => e.toString())
                .where((s) => s.isNotEmpty)
                .toSet()
            : <String>{};

        base = base.copyWith(
          showFastingTab: visible,
          ramadanActive:
              (decoded['ramadanActive'] as bool?) ?? isHijriRamadan,
          promptDismissed: (decoded['promptDismissed'] as bool?) ?? false,
          activeDay: ((decoded['activeDay'] as int?) ??
                  (isHijriRamadan ? hijriRamadanDay : 1))
              .clamp(1, 30),
          completedDays: doneDays,
          stepsDateKey: today,
          todayStepsDone: todaySteps,
          tasbihCount: (decoded['tasbihCount'] as int?) ?? 0,
          tasbihTarget: (decoded['tasbihTarget'] as int?) ?? 100,
          tasbihPhrase: (decoded['tasbihPhrase'] as String?) ??
              base.tasbihPhrase,
          suhoorReminderEnabled:
              (decoded['suhoorReminderEnabled'] as bool?) ?? false,
          suhoorMinutesBeforeFajr:
              (decoded['suhoorMinutesBeforeFajr'] as int?) ?? 35,
          qiyamReminderEnabled:
              (decoded['qiyamReminderEnabled'] as bool?) ?? false,
          qiyamTime: TimeOfDay(
            hour: (decoded['qiyamHour'] as int?) ?? 2,
            minute: (decoded['qiyamMinute'] as int?) ?? 30,
          ),
          iftarDuaReminderEnabled:
              (decoded['iftarDuaReminderEnabled'] as bool?) ?? false,
        );
      }
    } catch (_) {}

    return base;
  }

  static Future<void> saveState(FastingCompanionState state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_tabVisibleKey, state.showFastingTab);
    await prefs.setString(
      _stateKey,
      jsonEncode({
        'ramadanActive': state.ramadanActive,
        'promptDismissed': state.promptDismissed,
        'activeDay': state.activeDay,
        'completedDays': state.completedDays.toList()..sort(),
        'stepsDateKey': state.stepsDateKey.isNotEmpty
            ? state.stepsDateKey
            : todayDateKey(),
        'todayStepsDone': state.todayStepsDone.toList(),
        'tasbihCount': state.tasbihCount,
        'tasbihTarget': state.tasbihTarget,
        'tasbihPhrase': state.tasbihPhrase,
        'suhoorReminderEnabled': state.suhoorReminderEnabled,
        'suhoorMinutesBeforeFajr': state.suhoorMinutesBeforeFajr,
        'qiyamReminderEnabled': state.qiyamReminderEnabled,
        'qiyamHour': state.qiyamTime.hour,
        'qiyamMinute': state.qiyamTime.minute,
        'iftarDuaReminderEnabled': state.iftarDuaReminderEnabled,
      }),
    );
  }

  static Future<void> syncReminders(
    FastingCompanionState state,
    Map<String, TimeOfDay> prayers,
  ) async {
    final fajr = prayers['الفجر'] ?? const TimeOfDay(hour: 4, minute: 45);
    final maghrib =
        prayers['المغرب'] ?? const TimeOfDay(hour: 18, minute: 15);

    if (state.suhoorReminderEnabled) {
      final fajrMins = fajr.hour * 60 + fajr.minute;
      final suhoorMins =
          ((fajrMins - state.suhoorMinutesBeforeFajr) % 1440 + 1440) % 1440;
      await NotificationService.scheduleFastingReminder(
        id: suhoorReminderId,
        hour: suhoorMins ~/ 60,
        minute: suhoorMins % 60,
        title: 'رفيق السحور',
        body:
            'تبقّى ${state.suhoorMinutesBeforeFajr} دقيقة على أذان الفجر — تسحّروا فإن في السحور بركة.',
      );
    } else {
      await NotificationService.cancelFastingReminder(suhoorReminderId);
    }

    if (state.qiyamReminderEnabled) {
      await NotificationService.scheduleFastingReminder(
        id: qiyamReminderId,
        hour: state.qiyamTime.hour,
        minute: state.qiyamTime.minute,
        title: 'قيام الليل والوتر',
        body: 'ساعة صفاء ومناجاة — أوتر بركعة واستغفر الله بالأسحار.',
      );
    } else {
      await NotificationService.cancelFastingReminder(qiyamReminderId);
    }

    if (state.iftarDuaReminderEnabled) {
      final maghribMins = maghrib.hour * 60 + maghrib.minute;
      final preIftarMins = ((maghribMins - 10) % 1440 + 1440) % 1440;
      await NotificationService.scheduleFastingReminder(
        id: iftarReminderId,
        hour: preIftarMins ~/ 60,
        minute: preIftarMins % 60,
        title: 'قرب أذان المغرب',
        body: 'عشر دقائق على الإفطار — ارفع يديك بدعوة لا تُرد بإذن الله.',
      );
    } else {
      await NotificationService.cancelFastingReminder(iftarReminderId);
    }
  }

  static String duaForDay(int day) {
    if (day >= 21) {
      return 'اللَّهُمَّ إِنَّكَ عَفُوٌّ تُحِبُّ الْعَفْوَ فَاعْفُ عَنِّي، اللَّهُمَّ بَلِّغْنَا لَيْلَةَ الْقَدْرِ وَتَقَبَّلْ صِيَامَنَا وَقِيَامَنَا.';
    }
    const entries = [
      'رَبَّنَا تَقَبَّلْ مِنَّا إِنَّكَ أَنْتَ السَّمِيعُ الْعَلِيمُ، وَتُبْ عَلَيْنَا إِنَّكَ أَنْتَ التَّوَّابُ الرَّحِيمُ.',
      'اللَّهُمَّ أَعِنَّا عَلَى صِيَامِهِ وَقِيَامِهِ وَغَضِّ الْبَصَرِ وَحِفْظِ اللِّسَانِ.',
      'اللَّهُمَّ إِنِّي لَكَ صُمْتُ وَعَلَى رِزْقِكَ أَفْطَرْتُ، فَتَقَبَّلْ مِنِّي إِنَّكَ أَنْتَ السَّمِيعُ الْعَلِيمُ.',
      'ذَهَبَ الظَّمَأُ وَابْتَلَّتِ الْعُرُوقُ وَثَبَتَ الْأَجْرُ إِنْ شَاءَ اللَّهُ.',
      'يَا حَيُّ يَا قَيُّومُ بِرَحْمَتِكَ أَسْتَغِيثُ أَصْلِحْ لِي شَأْنِي كُلَّهُ وَلَا تَكِلْنِي إِلَى نَفْسِي طَرْفَةَ عَيْنٍ.',
    ];
    return entries[(day - 1) % entries.length];
  }
}
