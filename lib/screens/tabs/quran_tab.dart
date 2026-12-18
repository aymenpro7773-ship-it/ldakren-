import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../../theme/app_theme.dart';

class QuranScreen extends StatefulWidget {
  final String fontFamily;
  final double appFontScale;

  const QuranScreen({
    super.key,
    required this.fontFamily,
    this.appFontScale = 1.0,
  });

  @override
  State<QuranScreen> createState() => _QuranScreenState();
}

class _SurahInfo {
  final int number;
  final String name;
  final int ayahsCount;
  final int startPage;
  final String type; // 'M' مكيّة | 'D' مدنيّة

  const _SurahInfo(
    this.number,
    this.name,
    this.ayahsCount,
    this.startPage,
    this.type,
  );
}

class _QuranAyah {
  final int globalNumber;
  final int surahNumber;
  final String surahName;
  final int numberInSurah;
  final int juz;
  final int page;
  final String text;

  const _QuranAyah({
    required this.globalNumber,
    required this.surahNumber,
    required this.surahName,
    required this.numberInSurah,
    required this.juz,
    required this.page,
    required this.text,
  });

  String get key => '$surahNumber:$numberInSurah';

  Map<String, dynamic> toJson() => <String, dynamic>{
        'g': globalNumber,
        's': surahNumber,
        'sn': surahName,
        'a': numberInSurah,
        'j': juz,
        'p': page,
        't': text,
      };

  factory _QuranAyah.fromJson(Map<String, dynamic> m) => _QuranAyah(
        globalNumber: (m['g'] as num?)?.toInt() ?? 0,
        surahNumber: (m['s'] as num?)?.toInt() ?? 1,
        surahName: (m['sn'] as String?) ?? '',
        numberInSurah: (m['a'] as num?)?.toInt() ?? 1,
        juz: (m['j'] as num?)?.toInt() ?? 1,
        page: (m['p'] as num?)?.toInt() ?? 1,
        text: (m['t'] as String?) ?? '',
      );
}

class _QuranSearchResult {
  final int surahNumber;
  final String surahName;
  final int numberInSurah;
  final int page;
  final String text;

  const _QuranSearchResult({
    required this.surahNumber,
    required this.surahName,
    required this.numberInSurah,
    required this.page,
    required this.text,
  });
}

enum _BookmarkShape {
  ribbon('شريط كلاسيكي'),
  crescent('هلال'),
  star('نجمة إسلامية'),
  flower('وردة'),
  diamond('معيّن');

  final String label;
  const _BookmarkShape(this.label);
}

class _QuranScreenState extends State<QuranScreen> {
  static const int _totalPages = 604;
  static const int _maxCachedPages = 120;
  static const int _wirdNotifId = 9201;

  static const String _prefLastPage = 'quran_last_page_v1';
  static const String _prefBookmarkPage = 'quran_bookmark_page_v1';
  static const String _prefBookmarkAyah = 'quran_bookmark_ayah_v1';
  static const String _prefBookmarkShape = 'quran_bookmark_shape_v1';
  static const String _prefFontSize = 'quran_font_size_v1';
  static const String _prefHighlights = 'quran_ayah_highlights_v1';
  static const String _prefCachePrefix = 'quran_page_cache_v1_';
  static const String _prefCacheOrder = 'quran_page_cache_order_v1';
  static const String _prefTafsirPrefix = 'quran_tafsir_cache_v1_';
  static const String _prefWirdEnabled = 'quran_wird_reminder_enabled_v1';
  static const String _prefWirdHour = 'quran_wird_reminder_hour_v1';
  static const String _prefWirdMinute = 'quran_wird_reminder_minute_v1';
  static const String _prefWirdGoal = 'quran_wird_reminder_goal_v1';

  static const String _bismillahDisplay =
      'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ';

  static const List<int> _juzStartPages = <int>[
    1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
    201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
    402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
  ];

  static const List<_SurahInfo> _surahs = <_SurahInfo>[
    _SurahInfo(1, 'الفاتحة', 7, 1, 'M'),
    _SurahInfo(2, 'البقرة', 286, 2, 'D'),
    _SurahInfo(3, 'آل عمران', 200, 50, 'D'),
    _SurahInfo(4, 'النساء', 176, 77, 'D'),
    _SurahInfo(5, 'المائدة', 120, 106, 'D'),
    _SurahInfo(6, 'الأنعام', 165, 128, 'M'),
    _SurahInfo(7, 'الأعراف', 206, 151, 'M'),
    _SurahInfo(8, 'الأنفال', 75, 177, 'D'),
    _SurahInfo(9, 'التوبة', 129, 187, 'D'),
    _SurahInfo(10, 'يونس', 109, 208, 'M'),
    _SurahInfo(11, 'هود', 123, 221, 'M'),
    _SurahInfo(12, 'يوسف', 111, 235, 'M'),
    _SurahInfo(13, 'الرعد', 43, 249, 'D'),
    _SurahInfo(14, 'ابراهيم', 52, 255, 'M'),
    _SurahInfo(15, 'الحجر', 99, 262, 'M'),
    _SurahInfo(16, 'النحل', 128, 267, 'M'),
    _SurahInfo(17, 'الإسراء', 111, 282, 'M'),
    _SurahInfo(18, 'الكهف', 110, 293, 'M'),
    _SurahInfo(19, 'مريم', 98, 305, 'M'),
    _SurahInfo(20, 'طه', 135, 312, 'M'),
    _SurahInfo(21, 'الأنبياء', 112, 322, 'M'),
    _SurahInfo(22, 'الحج', 78, 332, 'D'),
    _SurahInfo(23, 'المؤمنون', 118, 342, 'M'),
    _SurahInfo(24, 'النور', 64, 350, 'D'),
    _SurahInfo(25, 'الفرقان', 77, 359, 'M'),
    _SurahInfo(26, 'الشعراء', 227, 367, 'M'),
    _SurahInfo(27, 'النمل', 93, 377, 'M'),
    _SurahInfo(28, 'القصص', 88, 385, 'M'),
    _SurahInfo(29, 'العنكبوت', 69, 396, 'M'),
    _SurahInfo(30, 'الروم', 60, 404, 'M'),
    _SurahInfo(31, 'لقمان', 34, 411, 'M'),
    _SurahInfo(32, 'السجدة', 30, 415, 'M'),
    _SurahInfo(33, 'الأحزاب', 73, 418, 'D'),
    _SurahInfo(34, 'سبإ', 54, 428, 'M'),
    _SurahInfo(35, 'فاطر', 45, 434, 'M'),
    _SurahInfo(36, 'يس', 83, 440, 'M'),
    _SurahInfo(37, 'الصافات', 182, 446, 'M'),
    _SurahInfo(38, 'ص', 88, 453, 'M'),
    _SurahInfo(39, 'الزمر', 75, 458, 'M'),
    _SurahInfo(40, 'غافر', 85, 467, 'M'),
    _SurahInfo(41, 'فصلت', 54, 477, 'M'),
    _SurahInfo(42, 'الشورى', 53, 483, 'M'),
    _SurahInfo(43, 'الزخرف', 89, 489, 'M'),
    _SurahInfo(44, 'الدخان', 59, 496, 'M'),
    _SurahInfo(45, 'الجاثية', 37, 499, 'M'),
    _SurahInfo(46, 'الأحقاف', 35, 502, 'M'),
    _SurahInfo(47, 'محمد', 38, 507, 'D'),
    _SurahInfo(48, 'الفتح', 29, 511, 'D'),
    _SurahInfo(49, 'الحجرات', 18, 515, 'D'),
    _SurahInfo(50, 'ق', 45, 518, 'M'),
    _SurahInfo(51, 'الذاريات', 60, 520, 'M'),
    _SurahInfo(52, 'الطور', 49, 523, 'M'),
    _SurahInfo(53, 'النجم', 62, 526, 'M'),
    _SurahInfo(54, 'القمر', 55, 528, 'M'),
    _SurahInfo(55, 'الرحمن', 78, 531, 'D'),
    _SurahInfo(56, 'الواقعة', 96, 534, 'M'),
    _SurahInfo(57, 'الحديد', 29, 537, 'D'),
    _SurahInfo(58, 'المجادلة', 22, 542, 'D'),
    _SurahInfo(59, 'الحشر', 24, 545, 'D'),
    _SurahInfo(60, 'الممتحنة', 13, 549, 'D'),
    _SurahInfo(61, 'الصف', 14, 551, 'D'),
    _SurahInfo(62, 'الجمعة', 11, 553, 'D'),
    _SurahInfo(63, 'المنافقون', 11, 554, 'D'),
    _SurahInfo(64, 'التغابن', 18, 556, 'D'),
    _SurahInfo(65, 'الطلاق', 12, 558, 'D'),
    _SurahInfo(66, 'التحريم', 12, 560, 'D'),
    _SurahInfo(67, 'الملك', 30, 562, 'M'),
    _SurahInfo(68, 'القلم', 52, 564, 'M'),
    _SurahInfo(69, 'الحاقة', 52, 566, 'M'),
    _SurahInfo(70, 'المعارج', 44, 568, 'M'),
    _SurahInfo(71, 'نوح', 28, 570, 'M'),
    _SurahInfo(72, 'الجن', 28, 572, 'M'),
    _SurahInfo(73, 'المزمل', 20, 574, 'M'),
    _SurahInfo(74, 'المدثر', 56, 575, 'M'),
    _SurahInfo(75, 'القيامة', 40, 577, 'M'),
    _SurahInfo(76, 'الانسان', 31, 578, 'D'),
    _SurahInfo(77, 'المرسلات', 50, 580, 'M'),
    _SurahInfo(78, 'النبإ', 40, 582, 'M'),
    _SurahInfo(79, 'النازعات', 46, 583, 'M'),
    _SurahInfo(80, 'عبس', 42, 585, 'M'),
    _SurahInfo(81, 'التكوير', 29, 586, 'M'),
    _SurahInfo(82, 'الإنفطار', 19, 587, 'M'),
    _SurahInfo(83, 'المطففين', 36, 587, 'M'),
    _SurahInfo(84, 'الإنشقاق', 25, 589, 'M'),
    _SurahInfo(85, 'البروج', 22, 590, 'M'),
    _SurahInfo(86, 'الطارق', 17, 591, 'M'),
    _SurahInfo(87, 'الأعلى', 19, 591, 'M'),
    _SurahInfo(88, 'الغاشية', 26, 592, 'M'),
    _SurahInfo(89, 'الفجر', 30, 593, 'M'),
    _SurahInfo(90, 'البلد', 20, 594, 'M'),
    _SurahInfo(91, 'الشمس', 15, 595, 'M'),
    _SurahInfo(92, 'الليل', 21, 595, 'M'),
    _SurahInfo(93, 'الضحى', 11, 596, 'M'),
    _SurahInfo(94, 'الشرح', 8, 596, 'M'),
    _SurahInfo(95, 'التين', 8, 597, 'M'),
    _SurahInfo(96, 'العلق', 19, 597, 'M'),
    _SurahInfo(97, 'القدر', 5, 598, 'M'),
    _SurahInfo(98, 'البينة', 8, 598, 'D'),
    _SurahInfo(99, 'الزلزلة', 8, 599, 'D'),
    _SurahInfo(100, 'العاديات', 11, 599, 'M'),
    _SurahInfo(101, 'القارعة', 11, 600, 'M'),
    _SurahInfo(102, 'التكاثر', 8, 600, 'M'),
    _SurahInfo(103, 'العصر', 3, 601, 'M'),
    _SurahInfo(104, 'الهمزة', 9, 601, 'M'),
    _SurahInfo(105, 'الفيل', 5, 601, 'M'),
    _SurahInfo(106, 'قريش', 4, 602, 'M'),
    _SurahInfo(107, 'الماعون', 7, 602, 'M'),
    _SurahInfo(108, 'الكوثر', 3, 602, 'M'),
    _SurahInfo(109, 'الكافرون', 6, 603, 'M'),
    _SurahInfo(110, 'النصر', 3, 603, 'D'),
    _SurahInfo(111, 'المسد', 5, 603, 'M'),
    _SurahInfo(112, 'الإخلاص', 4, 604, 'M'),
    _SurahInfo(113, 'الفلق', 5, 604, 'M'),
    _SurahInfo(114, 'الناس', 6, 604, 'M'),
  ];

  PageController? _pageController;
  SharedPreferences? _prefs;
  final Map<int, List<_QuranAyah>> _pageMemoryCache = <int, List<_QuranAyah>>{};
  final Map<int, String> _pageErrors = <int, String>{};
  final Set<int> _loadingPages = <int>{};
  final Map<String, TapGestureRecognizer> _ayahRecognizers =
      <String, TapGestureRecognizer>{};
  final Map<String, int> _ayahHighlights = <String, int>{};

  int _currentPage = 1;
  int? _bookmarkPage;
  String? _bookmarkAyahKey;
  String? _selectedAyahKey;
  _BookmarkShape _bookmarkShape = _BookmarkShape.ribbon;
  double _fontSize = 23.0;
  bool _showChrome = true;
  bool _prefsLoaded = false;

  bool _wirdEnabled = false;
  TimeOfDay _wirdTime = const TimeOfDay(hour: 7, minute: 30);
  String _wirdGoal = 'صفحتان يومياً';

  static String _toArabicDigits(int value) {
    const digits = <String>['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
    return value
        .toString()
        .split('')
        .map((c) {
          final d = int.tryParse(c);
          return d == null ? c : digits[d];
        })
        .join();
  }

  static String _stripTashkeel(String s) {
    return s
        .replaceAll('\ufeff', '')
        .replaceAll(RegExp(r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED]'), '')
        .replaceAll('ٱ', 'ا')
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .trim();
  }

  static String _cleanAyahText(_QuranAyah ayah) {
    String t = ayah.text.replaceAll('\ufeff', '').trim();
    if (ayah.numberInSurah == 1 &&
        ayah.surahNumber != 1 &&
        ayah.surahNumber != 9) {
      final words = t.split(RegExp(r'\s+'));
      if (words.length >= 5) {
        final headPlain = _stripTashkeel(words.take(4).join(' '));
        if (headPlain == 'بسم الله الرحمن الرحيم') {
          t = words.skip(4).join(' ').trim();
        }
      }
    }
    return t;
  }

  static _SurahInfo _surahByNumber(int number) {
    if (number >= 1 && number <= _surahs.length) return _surahs[number - 1];
    return _surahs.first;
  }

  static int _juzForPage(int page) {
    int juz = 1;
    for (int i = 0; i < _juzStartPages.length; i++) {
      if (page >= _juzStartPages[i]) {
        juz = i + 1;
      } else {
        break;
      }
    }
    return juz;
  }

  static _SurahInfo _surahForPage(int page, List<_QuranAyah>? ayahs) {
    if (ayahs != null && ayahs.isNotEmpty) {
      return _surahByNumber(ayahs.first.surahNumber);
    }
    _SurahInfo match = _surahs.first;
    for (final s in _surahs) {
      if (page >= s.startPage) {
        match = s;
      } else {
        break;
      }
    }
    return match;
  }

  @override
  void initState() {
    super.initState();
    _initStateAsync();
  }

  Future<void> _initStateAsync() async {
    final prefs = await SharedPreferences.getInstance();
    final savedPage = (prefs.getInt(_prefLastPage) ?? 1).clamp(1, _totalPages);
    final bmPage = prefs.getInt(_prefBookmarkPage);
    final bmAyah = prefs.getString(_prefBookmarkAyah);
    final shapeIdx =
        (prefs.getInt(_prefBookmarkShape) ?? 0).clamp(0, _BookmarkShape.values.length - 1);
    final savedFontSize = (prefs.getDouble(_prefFontSize) ?? 23.0).clamp(17.0, 38.0);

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

    final wirdEnabled = prefs.getBool(_prefWirdEnabled) ?? false;
    final wirdHour = (prefs.getInt(_prefWirdHour) ?? 7).clamp(0, 23);
    final wirdMinute = (prefs.getInt(_prefWirdMinute) ?? 30).clamp(0, 59);
    final wirdGoal = prefs.getString(_prefWirdGoal) ?? 'صفحتان يومياً';

    _prefs = prefs;
    _pageController = PageController(initialPage: savedPage - 1);

    if (!mounted) return;
    setState(() {
      _currentPage = savedPage;
      _bookmarkPage = bmPage;
      _bookmarkAyahKey = bmAyah;
      _bookmarkShape = _BookmarkShape.values[shapeIdx];
      _fontSize = savedFontSize;
      _wirdEnabled = wirdEnabled;
      _wirdTime = TimeOfDay(hour: wirdHour, minute: wirdMinute);
      _wirdGoal = wirdGoal;
      _prefsLoaded = true;
    });

    unawaited(_ensurePageLoaded(savedPage));
    if (savedPage + 1 <= _totalPages) unawaited(_ensurePageLoaded(savedPage + 1));
    if (savedPage - 1 >= 1) unawaited(_ensurePageLoaded(savedPage - 1));
  }

  @override
  void dispose() {
    for (final rec in _ayahRecognizers.values) {
      rec.dispose();
    }
    _ayahRecognizers.clear();
    _pageController?.dispose();
    super.dispose();
  }

  TapGestureRecognizer _recognizerFor(_QuranAyah ayah, Color primary) {
    final existing = _ayahRecognizers[ayah.key];
    if (existing != null) {
      existing.onTap = () => _onAyahTapped(ayah, primary);
      return existing;
    }
    final rec = TapGestureRecognizer()
      ..onTap = () => _onAyahTapped(ayah, primary);
    _ayahRecognizers[ayah.key] = rec;
    return rec;
  }

  Future<void> _ensurePageLoaded(int page, {bool forceRetry = false}) async {
    if (page < 1 || page > _totalPages) return;
    if (!forceRetry && _pageMemoryCache.containsKey(page)) return;
    if (_loadingPages.contains(page)) return;

    _loadingPages.add(page);
    if (forceRetry && mounted) {
      setState(() => _pageErrors.remove(page));
    }

    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      _prefs = prefs;

      if (!forceRetry) {
        final cached = prefs.getString('$_prefCachePrefix$page');
        if (cached != null && cached.isNotEmpty) {
          final list = jsonDecode(cached);
          if (list is List && list.isNotEmpty) {
            final parsed = list
                .whereType<Map>()
                .map((m) => _QuranAyah.fromJson(Map<String, dynamic>.from(m)))
                .toList();
            if (parsed.isNotEmpty) {
              _pageMemoryCache[page] = parsed;
              _pageErrors.remove(page);
              if (mounted) setState(() {});
              return;
            }
          }
        }
      }

      final uri = Uri.parse('https://api.alquran.cloud/v1/page/$page/quran-uthmani');
      final res = await http.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }
      final body = jsonDecode(res.body);
      final rawAyahs = body['data']?['ayahs'];
      if (rawAyahs is! List || rawAyahs.isEmpty) {
        throw Exception('بيانات الصفحة غير مكتملة');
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

      _pageMemoryCache[page] = ayahs;
      _pageErrors.remove(page);
      unawaited(_persistPageCache(prefs, page, ayahs));
      if (mounted) setState(() {});
    } catch (_) {
      _pageErrors[page] = 'تعذر تحميل الصفحة الآن.\nتحقق من الاتصال بالإنترنت ثم أعد المحاولة.';
      if (mounted) setState(() {});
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

  Future<String> _fetchTafsir(_QuranAyah ayah) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final cacheKey = '$_prefTafsirPrefix${ayah.key}';
    final cached = prefs.getString(cacheKey);
    if (cached != null && cached.isNotEmpty) return cached;

    final uri = Uri.parse(
      'https://api.alquran.cloud/v1/ayah/${ayah.surahNumber}:${ayah.numberInSurah}/ar.muyassar',
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 10));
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
    setState(() {
      _bookmarkPage = page;
      _bookmarkAyahKey = ayahKey;
    });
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

  void _jumpToPage(int page, {String? highlightAyahKey}) {
    final target = page.clamp(1, _totalPages);
    setState(() {
      _currentPage = target;
      if (highlightAyahKey != null) {
        _selectedAyahKey = highlightAyahKey;
      }
    });
    _pageController?.jumpToPage(target - 1);
    _prefs?.setInt(_prefLastPage, target);
    unawaited(_ensurePageLoaded(target));
    if (target + 1 <= _totalPages) unawaited(_ensurePageLoaded(target + 1));
    if (target - 1 >= 1) unawaited(_ensurePageLoaded(target - 1));
  }

  Future<void> _scheduleQuranWirdReminder() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.setBool(_prefWirdEnabled, _wirdEnabled);
    await prefs.setInt(_prefWirdHour, _wirdTime.hour);
    await prefs.setInt(_prefWirdMinute, _wirdTime.minute);
    await prefs.setString(_prefWirdGoal, _wirdGoal);

    try {
      final plugin = FlutterLocalNotificationsPlugin();
      await plugin.cancel(_wirdNotifId);
      if (!_wirdEnabled) return;

      try {
        tz_data.initializeTimeZones();
      } catch (_) {}

      final now = tz.TZDateTime.now(tz.local);
      var scheduled = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day,
        _wirdTime.hour,
        _wirdTime.minute,
      );
      if (!scheduled.isAfter(now)) {
        scheduled = scheduled.add(const Duration(days: 1));
      }

      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          'azkari_quran_wird_v1',
          'تذكير ورد القرآن',
          channelDescription: 'تنبيه يومي لطيف لمتابعة ورد القرآن الكريم',
          importance: Importance.high,
          priority: Priority.high,
          color: Theme.of(context).colorScheme.primary,
          autoCancel: true,
        ),
        iOS: const DarwinNotificationDetails(),
      );

      await plugin.zonedSchedule(
        _wirdNotifId,
        'موعد ورد القرآن الكريم',
        'حان وقت وردك اليومي ($_wirdGoal) — الصفحة ${_toArabicDigits(_bookmarkPage ?? _currentPage)}',
        scheduled,
        details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
            UILocalNotificationDateInterpretation.absoluteTime,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: 'dismiss_route:/quran',
      );
    } catch (_) {
      // يظل الإعداد محفوظاً حتى لو تعذر الإشعار في المتصفح
    }
  }

  void _onAyahTapped(_QuranAyah ayah, Color primary) {
    HapticFeedback.selectionClick();
    setState(() => _selectedAyahKey = ayah.key);

    final surahInfo = _surahByNumber(ayah.surahNumber);
    final cleanText = _cleanAyahText(ayah);
    final swatches = <({Color color, String label})>[
      (color: const Color(0xFFF5C542), label: 'ذهبي'),
      (color: primary, label: 'السمة'),
      (color: const Color(0xFF10B981), label: 'أخضر'),
      (color: const Color(0xFF3B82F6), label: 'أزرق'),
      (color: const Color(0xFFEC4899), label: 'وردي'),
    ];

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        final isDark = Theme.of(context).brightness == Brightness.dark;
        final sheetBg = isDark ? const Color(0xFF0F172A) : Colors.white;
        final textColor = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF1B2420);
        final subColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF5C6B64);

        return Directionality(
          textDirection: TextDirection.rtl,
          child: StatefulBuilder(
            builder: (ctx, setSheetState) {
              final currentHighlight = _ayahHighlights[ayah.key];
              return Container(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.78,
                ),
                decoration: BoxDecoration(
                  color: sheetBg,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                  border: Border(
                    top: BorderSide(color: primary.withOpacity(0.55), width: 2.2),
                  ),
                ),
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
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
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: primary.withOpacity(0.12),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: primary.withOpacity(0.35)),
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
                          tooltip: 'نسخ الآية',
                          icon: Icon(Icons.copy_rounded, color: primary, size: 20),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(
                                text:
                                    '﴿$cleanText﴾ [سورة ${surahInfo.name}: ${ayah.numberInSurah}]',
                              ),
                            );
                            Navigator.pop(sheetCtx);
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
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: primary.withOpacity(0.28)),
                      ),
                      child: Text(
                        '$cleanText ﴿${_toArabicDigits(ayah.numberInSurah)}﴾',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.amiri(
                          fontSize: 21,
                          height: 1.9,
                          color: const Color(0xFF1A1A1A),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'تلوين الآية',
                      style: AppTheme.resolveFontStyle(
                        widget.fontFamily,
                        fontWeight: FontWeight.bold,
                        fontSize: 13 * widget.appFontScale,
                        color: textColor,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ...swatches.map((sw) {
                          final int val = sw.color.withOpacity(0.32).value;
                          final isActive = currentHighlight == val;
                          return InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: () async {
                              setState(() {
                                _ayahHighlights[ayah.key] = val;
                              });
                              setSheetState(() {});
                              await _saveHighlights();
                            },
                            child: Container(
                              width: 34,
                              height: 34,
                              decoration: BoxDecoration(
                                color: sw.color.withOpacity(0.35),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isActive ? sw.color : primary.withOpacity(0.25),
                                  width: isActive ? 2.8 : 1.2,
                                ),
                              ),
                              child: isActive
                                  ? Icon(Icons.check_rounded, size: 18, color: textColor)
                                  : null,
                            ),
                          );
                        }),
                        TextButton.icon(
                          onPressed: currentHighlight == null
                              ? null
                              : () async {
                                  setState(() {
                                    _ayahHighlights.remove(ayah.key);
                                  });
                                  setSheetState(() {});
                                  await _saveHighlights();
                                },
                          icon: const Icon(Icons.format_color_reset_rounded, size: 18),
                          label: Text(
                            'إزالة',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 11),
                      ),
                      onPressed: () async {
                        await _saveBookmark(ayah.page, ayah.key);
                        if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                      },
                      icon: CustomPaint(
                        size: const Size(18, 18),
                        painter: _BookmarkIconPainter(
                          shape: _bookmarkShape,
                          color: Colors.white,
                          filled: true,
                        ),
                      ),
                      label: Text(
                        'وضع علامة المصحف عند هذه الآية',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontWeight: FontWeight.bold,
                          fontSize: 13.5,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Icon(Icons.menu_book_rounded, size: 18, color: primary),
                        const SizedBox(width: 6),
                        Text(
                          'التفسير الميسر والمعاني',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 14 * widget.appFontScale,
                            color: textColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: SingleChildScrollView(
                        child: FutureBuilder<String>(
                          future: _fetchTafsir(ayah),
                          builder: (ctx, snap) {
                            if (snap.connectionState == ConnectionState.waiting) {
                              return Padding(
                                padding: const EdgeInsets.symmetric(vertical: 18),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.2,
                                    color: primary,
                                  ),
                                ),
                              );
                            }
                            if (snap.hasError) {
                              return Text(
                                'تعذر تحميل التفسير حالياً. تأكد من الاتصال بالإنترنت.',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 13,
                                  color: subColor,
                                ),
                              );
                            }
                            return Text(
                              snap.data ?? '',
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 14.5 * widget.appFontScale,
                                height: 1.85,
                                color: textColor,
                              ),
                            );
                          },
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
    ).whenComplete(() {
      if (mounted && _selectedAyahKey == ayah.key) {
        setState(() => _selectedAyahKey = null);
      }
    });
  }

  void _openMenuSheet({int initialTab = 0}) {
    final primary = Theme.of(context).colorScheme.primary;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF0F172A) : const Color(0xFFFBF9F5);
    final cardBg = isDark ? const Color(0xFF1E293B) : Colors.white;
    final textColor = isDark ? const Color(0xFFF1F5F9) : const Color(0xFF1B2420);
    final subColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF5C6B64);

    final searchCtrl = TextEditingController();
    final pageJumpCtrl = TextEditingController(text: _currentPage.toString());
    int activeTab = initialTab;
    String surahFilter = '';
    bool isSearchingApi = false;
    String? searchError;
    List<_QuranSearchResult> apiResults = const [];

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
                    apiResults = const [];
                    searchError = null;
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
                          final pageNum = _estimatePageForAyah(sNum, aNum);
                          results.add(
                            _QuranSearchResult(
                              surahNumber: sNum,
                              surahName: _surahByNumber(sNum).name,
                              numberInSurah: aNum,
                              page: pageNum,
                              text: (m['text'] as String?) ?? '',
                            ),
                          );
                        }
                      }
                      setSheetState(() {
                        apiResults = results;
                        isSearchingApi = false;
                      });
                      return;
                    }
                  }
                  setSheetState(() {
                    apiResults = const [];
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
                height: MediaQuery.of(ctx).size.height * 0.84,
                decoration: BoxDecoration(
                  color: sheetBg,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                  border: Border(
                    top: BorderSide(color: primary.withOpacity(0.6), width: 2.2),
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
                    const SizedBox(height: 12),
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
                                        _jumpToPage(
                                          _bookmarkPage!,
                                          highlightAyahKey: _bookmarkAyahKey,
                                        );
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
                                            color: primary.withOpacity(0.4),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            CustomPaint(
                                              size: const Size(22, 22),
                                              painter: _BookmarkIconPainter(
                                                shape: _bookmarkShape,
                                                color: primary,
                                                filled: true,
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
                                              borderSide: BorderSide(
                                                color: primary.withOpacity(0.25),
                                              ),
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
                                        contentPadding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                        leading: SizedBox(
                                          width: 36,
                                          height: 36,
                                          child: CustomPaint(
                                            painter: _AyahMarkerPainter(
                                              color: primary,
                                              numberText: _toArabicDigits(s.number),
                                            ),
                                          ),
                                        ),
                                        title: Text(
                                          'سورة ${s.name}',
                                          style: GoogleFonts.amiri(
                                            fontSize: 19,
                                            fontWeight: FontWeight.bold,
                                            color: textColor,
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
                                        trailing: Container(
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
                                            hintText: 'اكتب كلمة أو جزءاً من آية...',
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
                                        itemCount: apiResults.length,
                                        separatorBuilder: (_, __) => Divider(
                                          height: 1,
                                          color: primary.withOpacity(0.12),
                                        ),
                                        itemBuilder: (_, idx) {
                                          final r = apiResults[idx];
                                          return ListTile(
                                            contentPadding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 4,
                                            ),
                                            title: Text(
                                              r.text,
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              style: GoogleFonts.amiri(
                                                fontSize: 17.5,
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
                                              if (!sheetCtx.mounted) return;
                                              Navigator.pop(sheetCtx);
                                              _jumpToPage(
                                                exactPage,
                                                highlightAyahKey:
                                                    '${r.surahNumber}:${r.numberInSurah}',
                                              );
                                            },
                                          );
                                        },
                                      ),
                                    ),
                                ],
                              ),
                            );
                          }

                          // تبويب الضبط: حجم الخط + شكل العلامة + تذكير ورد القرآن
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
                                          'حجم خط المصحف',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14.5,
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
                                      max: 38.0,
                                      divisions: 21,
                                      activeColor: primary,
                                      onChanged: (v) {
                                        setState(() => _fontSize = v);
                                        setSheetState(() {});
                                        _prefs?.setDouble(_prefFontSize, v);
                                      },
                                    ),
                                    Container(
                                      padding: const EdgeInsets.all(10),
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(color: primary.withOpacity(0.25)),
                                      ),
                                      child: Text(
                                        '$_bismillahDisplay ﴿١﴾',
                                        textAlign: TextAlign.center,
                                        style: GoogleFonts.amiri(
                                          fontSize: _fontSize,
                                          height: 1.7,
                                          color: const Color(0xFF1A1A1A),
                                        ),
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
                                  border: Border.all(color: primary.withOpacity(0.22)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Row(
                                      children: [
                                        CustomPaint(
                                          size: const Size(20, 20),
                                          painter: _BookmarkIconPainter(
                                            shape: _bookmarkShape,
                                            color: primary,
                                            filled: true,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          'شكل علامة المصحف (تتلوّن مع السمة)',
                                          style: AppTheme.resolveFontStyle(
                                            widget.fontFamily,
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                            color: textColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 12),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: _BookmarkShape.values.map((shape) {
                                        final selected = _bookmarkShape == shape;
                                        return InkWell(
                                          borderRadius: BorderRadius.circular(14),
                                          onTap: () {
                                            setState(() => _bookmarkShape = shape);
                                            setSheetState(() {});
                                            _prefs?.setInt(_prefBookmarkShape, shape.index);
                                          },
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 12,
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
                                                width: selected ? 1.8 : 1.0,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                CustomPaint(
                                                  size: const Size(20, 20),
                                                  painter: _BookmarkIconPainter(
                                                    shape: shape,
                                                    color: primary,
                                                    filled: selected,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  shape.label,
                                                  style: AppTheme.resolveFontStyle(
                                                    widget.fontFamily,
                                                    fontSize: 12.5,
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
                                        setState(() => _wirdEnabled = v);
                                        setSheetState(() {});
                                        await _scheduleQuranWirdReminder();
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
                                            setState(() => _wirdTime = picked);
                                            setSheetState(() {});
                                            await _scheduleQuranWirdReminder();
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
                                              setState(() => _wirdGoal = g);
                                              setSheetState(() {});
                                              await _scheduleQuranWirdReminder();
                                            },
                                          );
                                        }).toList(),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(height: 14),
                              TextButton.icon(
                                onPressed: () async {
                                  final prefs = _prefs ?? await SharedPreferences.getInstance();
                                  final order = List<String>.from(
                                    prefs.getStringList(_prefCacheOrder) ?? const [],
                                  );
                                  for (final p in order) {
                                    await prefs.remove('$_prefCachePrefix$p');
                                  }
                                  await prefs.remove(_prefCacheOrder);
                                  _pageMemoryCache.clear();
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        behavior: SnackBarBehavior.floating,
                                        content: Text('تم مسح الصفحات المحفوظة مؤقتاً'),
                                      ),
                                    );
                                    unawaited(_ensurePageLoaded(_currentPage, forceRetry: true));
                                  }
                                },
                                icon: Icon(Icons.cleaning_services_outlined, color: subColor),
                                label: Text(
                                  'مسح الذاكرة المؤقتة للصفحات',
                                  style: AppTheme.resolveFontStyle(
                                    widget.fontFamily,
                                    fontSize: 12.5,
                                    color: subColor,
                                  ),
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

  int _estimatePageForAyah(int surahNumber, int ayahNumber) {
    final s = _surahByNumber(surahNumber);
    final nextStart = surahNumber < 114 ? _surahByNumber(surahNumber + 1).startPage : 604;
    final span = (nextStart - s.startPage).clamp(0, 50);
    if (span == 0 || s.ayahsCount <= 1) return s.startPage;
    final ratio = ((ayahNumber - 1) / s.ayahsCount).clamp(0.0, 0.99);
    return (s.startPage + (ratio * span).floor()).clamp(s.startPage, 604);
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
            color: active ? primary : primary.withOpacity(0.08),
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
    final goldAccent = Color.lerp(primary, const Color(0xFFC59B27), 0.55) ?? const Color(0xFFC59B27);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => setState(() => _showChrome = !_showChrome),
      child: Container(
        // صفحة المصحف تظل بيضاء نقية مهما اختلف الثيم، بينما الحواف والفواصل بلون السمة
        color: Colors.white,
        child: Stack(
          children: [
            // إطار مصحف مزدوج أنيق يتبع لون السمة
            Positioned.fill(
              child: Container(
                margin: const EdgeInsets.fromLTRB(6, 4, 6, 6),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: primary.withOpacity(0.45),
                    width: 1.5,
                  ),
                ),
                child: Container(
                  margin: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: goldAccent.withOpacity(0.42),
                      width: 0.9,
                    ),
                  ),
                  child: Column(
                    children: [
                      // الشريط العلوي الدقيق داخل الصفحة: السورة | رقم الصفحة | الجزء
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
                                  color: primary,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: primary.withOpacity(0.08),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: primary.withOpacity(0.28),
                                ),
                              ),
                              child: Text(
                                _toArabicDigits(page),
                                style: GoogleFonts.amiri(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xFF1F2937),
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
                                  color: primary,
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
                        color: primary.withOpacity(0.32),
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

                            // تقسيم الآيات حسب السورة لعرض شريط رأس السورة والبسملة عند كل بداية سورة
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
                              padding: const EdgeInsets.fromLTRB(12, 8, 12, 18),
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
                                        primary,
                                        goldAccent,
                                      ),
                                      if (group.first.surahNumber != 1 &&
                                          group.first.surahNumber != 9)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 6, bottom: 4),
                                          child: Text(
                                            _bismillahDisplay,
                                            textAlign: TextAlign.center,
                                            style: GoogleFonts.amiri(
                                              fontSize: (_fontSize * 0.96).clamp(18.0, 32.0),
                                              fontWeight: FontWeight.w600,
                                              color: const Color(0xFF1A1A1A),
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
                                          style: GoogleFonts.amiri(
                                            fontSize: _fontSize,
                                            height: 1.98,
                                            color: const Color(0xFF1A1A1A),
                                          ),
                                          children: _buildAyahSpans(group, primary),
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
            // علامة المصحف القابلة لتغيير الشكل والمتلونة بلون السمة
            if (isBookmarkedHere)
              Positioned(
                top: 2,
                left: 18,
                child: GestureDetector(
                  onTap: () => _openMenuSheet(initialTab: 3),
                  child: SizedBox(
                    width: 28,
                    height: 36,
                    child: CustomPaint(
                      painter: _BookmarkIconPainter(
                        shape: _bookmarkShape,
                        color: primary,
                        filled: true,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  List<InlineSpan> _buildAyahSpans(List<_QuranAyah> group, Color primary) {
    final spans = <InlineSpan>[];
    for (final ayah in group) {
      final cleanText = _cleanAyahText(ayah);
      final savedColorVal = _ayahHighlights[ayah.key];
      final isSelected = _selectedAyahKey == ayah.key;
      final isBookmarkedAyah = _bookmarkAyahKey == ayah.key;

      Color? bg;
      if (isSelected) {
        bg = const Color(0x66F5C542);
      } else if (savedColorVal != null) {
        bg = Color(savedColorVal);
      } else if (isBookmarkedAyah) {
        bg = primary.withOpacity(0.14);
      }

      final rec = _recognizerFor(ayah, primary);
      spans.add(
        TextSpan(
          text: '$cleanText ',
          style: bg != null ? TextStyle(backgroundColor: bg) : null,
          recognizer: rec,
        ),
      );
      final markerSize = (_fontSize * 1.18).clamp(24.0, 42.0);
      spans.add(
        WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: GestureDetector(
            onTap: () => _onAyahTapped(ayah, primary),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: SizedBox(
                width: markerSize,
                height: markerSize,
                child: CustomPaint(
                  painter: _AyahMarkerPainter(
                    color: primary,
                    numberText: _toArabicDigits(ayah.numberInSurah),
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

  Widget _buildSurahBanner(_SurahInfo surah, Color primary, Color goldAccent) {
    return Container(
      height: 46,
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: CustomPaint(
        painter: _SurahHeaderBannerPainter(
          primary: primary,
          accent: goldAccent,
        ),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 56),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                'سُورَةُ ${surah.name}',
                style: GoogleFonts.amiri(
                  fontSize: 21,
                  fontWeight: FontWeight.bold,
                  color: primary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    final currentAyahs = _pageMemoryCache[_currentPage];
    final currentSurah = _surahForPage(_currentPage, currentAyahs);
    final isBookmarkedHere = _bookmarkPage == _currentPage;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Stack(
            children: [
              if (!_prefsLoaded || _pageController == null)
                Center(child: CircularProgressIndicator(color: primary))
              else
                PageView.builder(
                  controller: _pageController,
                  itemCount: _totalPages,
                  onPageChanged: (index) {
                    final p = index + 1;
                    setState(() => _currentPage = p);
                    _prefs?.setInt(_prefLastPage, p);
                    unawaited(_ensurePageLoaded(p));
                    if (p + 1 <= _totalPages) unawaited(_ensurePageLoaded(p + 1));
                    if (p - 1 >= 1) unawaited(_ensurePageLoaded(p - 1));
                  },
                  itemBuilder: (_, index) => _buildMushafPage(index + 1, primary),
                ),

              // شريط علوي عائم أنيق يظهر/يختفي عند لمس الصفحة
              AnimatedPositioned(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                top: _showChrome ? 0 : -72,
                left: 0,
                right: 0,
                child: Material(
                  color: primary.withOpacity(0.96),
                  elevation: 4,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'رجوع',
                          icon: const Icon(Icons.arrow_forward_rounded, color: Colors.white),
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'سورة ${currentSurah.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.amiri(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                  height: 1.1,
                                ),
                              ),
                              Text(
                                'صفحة ${_toArabicDigits(_currentPage)} • الجزء ${_toArabicDigits(_juzForPage(_currentPage))}',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 11,
                                  color: Colors.white.withOpacity(0.9),
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'بحث في القرآن',
                          icon: const Icon(Icons.search_rounded, color: Colors.white),
                          onPressed: () => _openMenuSheet(initialTab: 2),
                        ),
                        IconButton(
                          tooltip: 'علامة المصحف',
                          icon: SizedBox(
                            width: 22,
                            height: 22,
                            child: CustomPaint(
                              painter: _BookmarkIconPainter(
                                shape: _bookmarkShape,
                                color: Colors.white,
                                filled: isBookmarkedHere,
                              ),
                            ),
                          ),
                          onPressed: () => _saveBookmark(_currentPage, null),
                        ),
                        IconButton(
                          tooltip: 'الفهرس والضبط',
                          icon: const Icon(Icons.menu_book_rounded, color: Colors.white),
                          onPressed: () => _openMenuSheet(initialTab: 0),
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
  }
}

class _AyahMarkerPainter extends CustomPainter {
  final Color color;
  final String numberText;

  const _AyahMarkerPainter({
    required this.color,
    required this.numberText,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.43;

    final fillPaint = Paint()
      ..color = color.withOpacity(0.10)
      ..style = PaintingStyle.fill;
    final outerPaint = Paint()
      ..color = color.withOpacity(0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25;
    final innerPaint = Paint()
      ..color = const Color(0xFFC59B27).withOpacity(0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;

    canvas.drawCircle(center, r, fillPaint);
    canvas.drawCircle(center, r, outerPaint);
    canvas.drawCircle(center, r * 0.78, innerPaint);

    // زخارف دقيقة على الجهات الأربع مثل مصحف المدينة
    final dotPaint = Paint()..color = color;
    for (int i = 0; i < 4; i++) {
      final angle = i * math.pi / 2;
      final dx = center.dx + (r + 0.6) * math.cos(angle);
      final dy = center.dy + (r + 0.6) * math.sin(angle);
      canvas.drawCircle(Offset(dx, dy), 1.1, dotPaint);
    }

    final tp = TextPainter(
      text: TextSpan(
        text: numberText,
        style: TextStyle(
          fontSize: (size.height * 0.36).clamp(8.5, 14.0),
          fontWeight: FontWeight.bold,
          color: const Color(0xFF1F2937),
          height: 1.0,
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout();
    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _AyahMarkerPainter old) =>
      old.color != color || old.numberText != numberText;
}

class _SurahHeaderBannerPainter extends CustomPainter {
  final Color primary;
  final Color accent;

  const _SurahHeaderBannerPainter({
    required this.primary,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final midY = h / 2;

    final bgRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(2, 3, w - 4, h - 6),
      const Radius.circular(8),
    );
    canvas.drawRRect(
      bgRect,
      Paint()..color = primary.withOpacity(0.11),
    );
    canvas.drawRRect(
      bgRect,
      Paint()
        ..color = primary.withOpacity(0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(5, 6, w - 10, h - 12),
        const Radius.circular(6),
      ),
      Paint()
        ..color = accent.withOpacity(0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85,
    );

    // زهرة/معيّن زخرفي على الجانبين مستوحى من مصحف المدينة
    for (final cx in <double>[28, w - 28]) {
      final path = Path()
        ..moveTo(cx, midY - 12)
        ..lineTo(cx + 12, midY)
        ..lineTo(cx, midY + 12)
        ..lineTo(cx - 12, midY)
        ..close();
      canvas.drawPath(path, Paint()..color = accent.withOpacity(0.85));
      canvas.drawPath(
        path,
        Paint()
          ..color = primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1,
      );
      canvas.drawCircle(Offset(cx, midY), 4.0, Paint()..color = Colors.white);
      canvas.drawCircle(Offset(cx, midY), 2.1, Paint()..color = primary);
    }

    // المستطيل الأبيض الأوسط لاسم السورة
    final centerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(50, 5, w - 100, h - 10),
      const Radius.circular(6),
    );
    canvas.drawRRect(centerRect, Paint()..color = Colors.white);
    canvas.drawRRect(
      centerRect,
      Paint()
        ..color = primary.withOpacity(0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );
  }

  @override
  bool shouldRepaint(covariant _SurahHeaderBannerPainter old) =>
      old.primary != primary || old.accent != accent;
}

class _BookmarkIconPainter extends CustomPainter {
  final _BookmarkShape shape;
  final Color color;
  final bool filled;

  const _BookmarkIconPainter({
    required this.shape,
    required this.color,
    required this.filled,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()
      ..color = color
      ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeJoin = StrokeJoin.round;

    switch (shape) {
      case _BookmarkShape.ribbon:
        final path = Path()
          ..moveTo(w * 0.2, h * 0.08)
          ..lineTo(w * 0.8, h * 0.08)
          ..lineTo(w * 0.8, h * 0.92)
          ..lineTo(w * 0.5, h * 0.72)
          ..lineTo(w * 0.2, h * 0.92)
          ..close();
        canvas.drawPath(path, paint);
        break;
      case _BookmarkShape.crescent:
        final outer = Path()
          ..addOval(Rect.fromCircle(center: Offset(w * 0.52, h * 0.5), radius: w * 0.38));
        final inner = Path()
          ..addOval(Rect.fromCircle(center: Offset(w * 0.36, h * 0.44), radius: w * 0.31));
        final crescent = Path.combine(PathOperation.difference, outer, inner);
        canvas.drawPath(crescent, paint);
        break;
      case _BookmarkShape.star:
        final path = Path();
        final cx = w / 2;
        final cy = h / 2;
        final outerR = math.min(w, h) * 0.44;
        final innerR = outerR * 0.55;
        for (int i = 0; i < 16; i++) {
          final r = i.isEven ? outerR : innerR;
          final a = -math.pi / 2 + i * math.pi / 8;
          final x = cx + r * math.cos(a);
          final y = cy + r * math.sin(a);
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        path.close();
        canvas.drawPath(path, paint);
        break;
      case _BookmarkShape.flower:
        final cx = w / 2;
        final cy = h / 2;
        final pr = math.min(w, h) * 0.2;
        for (int i = 0; i < 6; i++) {
          final a = i * math.pi / 3;
          canvas.drawCircle(
            Offset(cx + pr * 1.15 * math.cos(a), cy + pr * 1.15 * math.sin(a)),
            pr,
            paint,
          );
        }
        if (filled) {
          canvas.drawCircle(Offset(cx, cy), pr * 0.65, Paint()..color = Colors.white);
        }
        break;
      case _BookmarkShape.diamond:
        final path = Path()
          ..moveTo(w * 0.5, h * 0.08)
          ..lineTo(w * 0.9, h * 0.5)
          ..lineTo(w * 0.5, h * 0.92)
          ..lineTo(w * 0.1, h * 0.5)
          ..close();
        canvas.drawPath(path, paint);
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _BookmarkIconPainter old) =>
      old.shape != shape || old.color != color || old.filled != filled;
}

