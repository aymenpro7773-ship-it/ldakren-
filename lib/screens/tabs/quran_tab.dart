import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;

import '../../services/notification_service.dart';
import '../../services/offline_quran_asr_service.dart';
import '../../theme/app_theme.dart';

List<dynamic>? _decodeOfflineQuranGzip(Uint8List compressed) {
  final rawBytes = gzip.decode(compressed);
  final decoded = jsonDecode(utf8.decode(rawBytes));
  return decoded is List ? decoded : null;
}

Map<String, List<String>>? _decodeOfflineTafsirGzip(Uint8List compressed) {
  final rawBytes = gzip.decode(compressed);
  final decoded = jsonDecode(utf8.decode(rawBytes));
  if (decoded is! Map) return null;
  final out = <String, List<String>>{};
  decoded.forEach((k, v) {
    if (v is List) {
      out[k.toString()] = v.map((e) => e.toString()).toList(growable: false);
    }
  });
  return out.isEmpty ? null : out;
}

class QuranScreen extends StatefulWidget {
  final String fontFamily;
  final double appFontScale;
  final bool isEmbeddedTab;
  final int? jumpToPage;
  final int jumpSeq;

  const QuranScreen({
    super.key,
    required this.fontFamily,
    this.appFontScale = 1.0,
    this.isEmbeddedTab = false,
    this.jumpToPage,
    this.jumpSeq = 0,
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

class _QuranReciter {
  final String id;
  final String name;
  final String? everyAyahFolder;
  final String? islamicNetworkSlug;
  final int islamicNetworkBitrate;
  final String mp3QuranBaseUrl;
  final String riwayahLabel;
  final bool isTeacher;
  final Set<int>? availableSurahs;
  final Map<int, String> fileOverrides;

  const _QuranReciter({
    required this.id,
    required this.name,
    this.everyAyahFolder,
    this.islamicNetworkSlug,
    this.islamicNetworkBitrate = 128,
    required this.mp3QuranBaseUrl,
    this.riwayahLabel = 'حفص عن عاصم',
    this.isTeacher = false,
    this.availableSurahs,
    this.fileOverrides = const <int, String>{},
  });

  bool get supportsAyah =>
      everyAyahFolder != null && everyAyahFolder!.isNotEmpty;

  bool get isComplete =>
      availableSurahs == null || availableSurahs!.length >= 114;

  int get surahCount => availableSurahs?.length ?? 114;

  bool supportsSurah(int surah) =>
      availableSurahs == null || availableSurahs!.contains(surah);

  String? ayahUrl(int surah, int ayah) {
    final folder = everyAyahFolder;
    if (folder == null || folder.isEmpty) return null;
    final s = surah.toString().padLeft(3, '0');
    final a = ayah.toString().padLeft(3, '0');
    return 'https://everyayah.com/data/$folder/$s$a.mp3';
  }

  String? fallbackAyahUrl(int globalNumber) {
    final slug = islamicNetworkSlug;
    if (slug == null || slug.isEmpty || globalNumber <= 0) return null;
    return 'https://cdn.islamic.network/quran/audio/$islamicNetworkBitrate/$slug/$globalNumber.mp3';
  }

  String surahUrl(int surah) {
    final override = fileOverrides[surah];
    if (override != null && override.isNotEmpty) {
      return '$mp3QuranBaseUrl$override';
    }
    final s = surah.toString().padLeft(3, '0');
    return '$mp3QuranBaseUrl$s.mp3';
  }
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

enum _MushafStyle {
  classic('المصحف الملوّن'),
  madinah('مصحف المدينة');

  final String label;
  const _MushafStyle(this.label);
}

enum _BookmarkShape {
  ribbon('شريط حريري'),
  tassel('شرابة'),
  crescent('هلال مجسّم'),
  star('نجمة إسلامية'),
  lantern('معيّن مزخرف');

  final String label;
  const _BookmarkShape(this.label);
}

enum _TafsirSource {
  waseet('ar.waseet', 'الوسيط (نت)', false),
  baghawi('ar.baghawi', 'البغوي (نت)', false),
  qurtubi('ar.qurtubi', 'القرطبي (نت)', false),
  muyassar('ar.muyassar', 'الميسر (بلا نت)', true);

  final String id;
  final String label;
  final bool supportsOffline;
  const _TafsirSource(this.id, this.label, this.supportsOffline);
}

enum _ReciteScopeMode {
  continuous('متواصل', 'يتابع القراءة عبر الآيات بلا توقف للميكروفون'),
  ayahByAyah('آية بآية', 'يتوقف بعد كل آية لتراجع أو تنتقل بيدك'),
  fullPage('صفحة كاملة', 'يكمل الصفحة كاملة ثم يعرض درجتك وينقلك للتالية'),
  talqeen('التلقين (المعلم)', 'يقرأ الشيخ الآية بالتكرار ثم تستمع لك لترديدها'),
  guidedFollow('تتبع وقراءة', 'تتبع مباشر بالكلمة أثناء القراءة مع إظهار النص للتدرّب'),
  fullSurah('سورة كاملة', 'يواصل السورة كاملة عبر صفحاتها ثم يعرض درجتك');

  final String label;
  final String desc;
  const _ReciteScopeMode(this.label, this.desc);
}

enum _ReciteHideMode {
  none('إظهار كامل'),
  firstWordOnly('أول كلمة'),
  firstTwoWords('أول كلمتين'),
  halfAyah('نصف الآية'),
  currentAyah('الآية كاملة'),
  halfPage('نصف الصفحة'),
  fullPage('الصفحة كاملة');

  final String label;
  const _ReciteHideMode(this.label);
}

/// قفل حالة واحد (Single State Machine) لإدارة دورة حياة التسميع والتلقين
/// يمنع تضارب المؤقتات ودورات الإيقاف/التشغيل المتكررة (busy) أثناء الانتقال بين الأوضاع.
enum _ReciteEngineState {
  idle,
  preparing,
  listening,
  talqeenPlaying,
  correctingMistake,
  paused,
}

class _QuranScreenState extends State<QuranScreen> with WidgetsBindingObserver {
  static const int _totalPages = 604;
  static const int _maxCachedPages = 120;
  static const String _offlineAssetPath = 'assets/quran/quran_uthmani.json.gz';
  static const String _offlineTafsirAssetPath = 'assets/quran/tafsir_muyassar.json.gz';
  static Map<String, List<String>>? _offlineTafsir;
  static bool _offlineTafsirLoadAttempted = false;
  static Future<void>? _offlineTafsirLoadFuture;

  static const String _prefLastPage = 'quran_last_page_v1';
  static const String _prefBookmarkPage = 'quran_bookmark_page_v1';
  static const String _prefBookmarkAyah = 'quran_bookmark_ayah_v1';
  static const String _prefBookmarkShape = 'quran_bookmark_shape_v1';
  static const String _prefMushafStyle = 'quran_mushaf_style_v1';
  static const String _prefFontSize = 'quran_font_size_v1';
  static const String _prefEyeDim = 'quran_eye_comfort_dim_v1';
  static const String _prefTafsirSource = 'quran_tafsir_source_v1';
  static const String _prefHighlights = 'quran_ayah_highlights_v1';
  static const String _prefCachePrefix = 'quran_page_cache_v1_';
  static const String _prefCacheOrder = 'quran_page_cache_order_v1';
  static const String _prefTafsirPrefix = 'quran_tafsir_cache_v2_';
  static const String _prefWirdEnabled = 'quran_wird_reminder_enabled_v1';
  static const String _prefWirdHour = 'quran_wird_reminder_hour_v1';
  static const String _prefWirdMinute = 'quran_wird_reminder_minute_v1';
  static const String _prefWirdGoal = 'quran_wird_reminder_goal_v1';
  static const String _prefPagesReadSet = 'quran_pages_read_set_v1';
  static const String _prefTotalAyahsRead = 'quran_total_ayahs_read_v1';
  static const String _prefKhatmahCount = 'quran_khatmah_count_v1';
  static const String _prefLifetimePagesRead = 'quran_lifetime_pages_read_v1';
  static const String _prefReciterId = 'quran_selected_reciter_v1';
  static const String _prefReciteScope = 'quran_recite_scope_v1';
  static const String _prefReciteHideMode = 'quran_recite_hide_mode_v1';
  static const String _prefReciteAutoCorrect = 'quran_recite_auto_correct_v1';
  static const String _prefReciteAutoResume = 'quran_recite_auto_resume_v1';
  static const String _prefReciteAutoRestart = 'quran_recite_auto_restart_v1';
  static const String _prefReciteHintFirstLetter = 'quran_recite_hint_first_letter_v1';
  static const String _prefAyahFallbackReciterId = 'quran_ayah_fallback_reciter_v1';
  static const String _prefReciteTalqeenRepeats = 'quran_recite_talqeen_repeats_v1';
  static const String _prefReciteTalqeenListenOnly = 'quran_recite_talqeen_listen_only_v1';
  static const String _prefReciteAudioRate = 'quran_recite_audio_rate_v1';
  static const String _prefRecitePreferOffline = 'quran_recite_prefer_offline_v2';
  static const String _prefReciteFullAyahOnMistake = 'quran_recite_full_ayah_mistake_v1';
  static const String _prefReciteUseLocalAsr = 'quran_recite_use_local_asr_v1';
  static const String _prefReciteLocalAsrUserDisabled = 'quran_recite_local_asr_user_disabled_v1';
  static const String _prefReciteReplyReciterId = 'quran_recite_reply_reciter_v1';
  static const String _prefReciteTotalPoints = 'quran_recite_total_points_v1';
  static const String _prefReciteLastPage = 'quran_recite_last_page_v1';
  static const String _prefReciteLastAyahKey = 'quran_recite_last_ayah_key_v1';
  static const String _prefReciteLastSurahNum = 'quran_recite_last_surah_v1';
  static const String _prefReciteLastAyahNum = 'quran_recite_last_ayah_num_v1';
  static const String _prefReciteVibrateOnMistake = 'quran_recite_vibrate_mistake_v1';
  static const String _prefReciteSilentCorrection = 'quran_recite_silent_correction_v1';

  static const String _madinahFontFamily = 'KFGQPCUthmanicHafs';

  static const List<_QuranReciter> _reciters = <_QuranReciter>[
    _QuranReciter(
      id: 'alafasy',
      name: 'مشاري راشد العفاسي',
      everyAyahFolder: 'Alafasy_128kbps',
      islamicNetworkSlug: 'ar.alafasy',
      islamicNetworkBitrate: 128,
      mp3QuranBaseUrl: 'https://server8.mp3quran.net/afs/',
    ),
    _QuranReciter(
      id: 'husary_muallim',
      name: 'محمود خليل الحصري (المصحف المعلم)',
      everyAyahFolder: 'Husary_Muallim_128kbps',
      islamicNetworkSlug: 'ar.husary',
      islamicNetworkBitrate: 128,
      isTeacher: true,
      mp3QuranBaseUrl: 'https://server13.mp3quran.net/husr/Almusshaf-Al-Mo-lim/',
    ),
    _QuranReciter(
      id: 'minshawi_muallim',
      name: 'محمد صديق المنشاوي (المصحف المعلم)',
      everyAyahFolder: 'Minshawy_Teacher_128kbps',
      islamicNetworkSlug: 'ar.minshawi',
      islamicNetworkBitrate: 128,
      isTeacher: true,
      mp3QuranBaseUrl: 'https://server10.mp3quran.net/minsh/Almusshaf-Al-Mo-lim/',
    ),
    _QuranReciter(
      id: 'maher',
      name: 'ماهر المعيقلي',
      everyAyahFolder: 'MaherAlMuaiqly128kbps',
      islamicNetworkSlug: 'ar.mahermuaiqly',
      islamicNetworkBitrate: 128,
      mp3QuranBaseUrl: 'https://server12.mp3quran.net/maher/',
    ),
    _QuranReciter(
      id: 'dosari',
      name: 'ياسر الدوسري',
      everyAyahFolder: 'Yasser_Ad-Dussary_128kbps',
      mp3QuranBaseUrl: 'https://server11.mp3quran.net/yasser/',
    ),
    _QuranReciter(
      id: 'husary',
      name: 'محمود خليل الحصري',
      everyAyahFolder: 'Husary_128kbps',
      islamicNetworkSlug: 'ar.husary',
      islamicNetworkBitrate: 128,
      mp3QuranBaseUrl: 'https://server13.mp3quran.net/husr/',
    ),
    _QuranReciter(
      id: 'minshawi',
      name: 'محمد صديق المنشاوي',
      everyAyahFolder: 'Minshawy_Murattal_128kbps',
      islamicNetworkSlug: 'ar.minshawi',
      islamicNetworkBitrate: 128,
      mp3QuranBaseUrl: 'https://server10.mp3quran.net/minsh/',
    ),
    _QuranReciter(
      id: 'ghamdi',
      name: 'سعد الغامدي',
      everyAyahFolder: 'Ghamadi_40kbps',
      mp3QuranBaseUrl: 'https://server7.mp3quran.net/s_gmd/',
    ),
    _QuranReciter(
      id: 'basit',
      name: 'عبد الباسط عبد الصمد (مرتل)',
      everyAyahFolder: 'Abdul_Basit_Murattal_64kbps',
      islamicNetworkSlug: 'ar.abdulbasitmurattal',
      islamicNetworkBitrate: 64,
      mp3QuranBaseUrl: 'https://server7.mp3quran.net/basit/',
    ),
    _QuranReciter(
      id: 'sudais',
      name: 'عبد الرحمن السديس',
      everyAyahFolder: 'Abdurrahmaan_As-Sudais_64kbps',
      islamicNetworkSlug: 'ar.abdurrahmaansudais',
      islamicNetworkBitrate: 64,
      mp3QuranBaseUrl: 'https://server11.mp3quran.net/sds/',
    ),
    _QuranReciter(
      id: 'shatri',
      name: 'أبو بكر الشاطري',
      everyAyahFolder: 'Abu_Bakr_Ash-Shaatree_128kbps',
      islamicNetworkSlug: 'ar.shaatree',
      islamicNetworkBitrate: 128,
      mp3QuranBaseUrl: 'https://server11.mp3quran.net/shatri/',
    ),
    _QuranReciter(
      id: 'nasser_qatami',
      name: 'ناصر القطامي',
      everyAyahFolder: 'Nasser_Alqatami_128kbps',
      mp3QuranBaseUrl:
          'https://media.way2quran.com/naser-al-katamy/hafs-an-asim/',
    ),
    _QuranReciter(
      id: 'ahmed_ajmi',
      name: 'أحمد بن علي العجمي',
      everyAyahFolder: 'Ahmed_ibn_Ali_al-Ajamy_128kbps_ketaballah.net',
      islamicNetworkSlug: 'ar.ahmedajamy',
      islamicNetworkBitrate: 128,
      mp3QuranBaseUrl:
          'https://media.way2quran.com/ahmed-al-agamy/hafs-an-asim/',
    ),
    _QuranReciter(
      id: 'hudhaify',
      name: 'علي بن عبد الرحمن الحذيفي',
      everyAyahFolder: 'Hudhaify_128kbps',
      islamicNetworkSlug: 'ar.hudhaify',
      islamicNetworkBitrate: 128,
      mp3QuranBaseUrl: 'https://server9.mp3quran.net/hthfi/',
    ),
    _QuranReciter(
      id: 'shuraim',
      name: 'سعود الشريم',
      everyAyahFolder: 'Saood_ash-Shuraym_128kbps',
      islamicNetworkSlug: 'ar.saoodshuraym',
      islamicNetworkBitrate: 64,
      mp3QuranBaseUrl: 'https://server7.mp3quran.net/shur/',
    ),
    _QuranReciter(
      id: 'fares_abbad',
      name: 'فارس عباد',
      everyAyahFolder: 'Fares_Abbad_64kbps',
      mp3QuranBaseUrl: 'https://server8.mp3quran.net/frs_a/',
    ),
    _QuranReciter(
      id: 'hani_rifai',
      name: 'هاني الرفاعي',
      everyAyahFolder: 'Hani_Rifai_192kbps',
      islamicNetworkSlug: 'ar.hanirifai',
      islamicNetworkBitrate: 64,
      mp3QuranBaseUrl: 'https://server8.mp3quran.net/hani/',
    ),
    _QuranReciter(
      id: 'ali_jaber',
      name: 'علي جابر',
      everyAyahFolder: 'Ali_Jaber_64kbps',
      mp3QuranBaseUrl: 'https://server11.mp3quran.net/a_jbr/',
    ),
    _QuranReciter(
      id: 'muhammad_ayyoub',
      name: 'محمد أيوب',
      everyAyahFolder: 'Muhammad_Ayyoub_128kbps',
      islamicNetworkSlug: 'ar.muhammadayyoub',
      islamicNetworkBitrate: 128,
      mp3QuranBaseUrl: 'https://server8.mp3quran.net/ayyub/',
    ),
    _QuranReciter(
      id: 'muhammad_jibreel',
      name: 'محمد جبريل',
      everyAyahFolder: 'Muhammad_Jibreel_128kbps',
      islamicNetworkSlug: 'ar.muhammadjibreel',
      islamicNetworkBitrate: 128,
      mp3QuranBaseUrl: 'https://server8.mp3quran.net/jbrl/',
    ),
    _QuranReciter(
      id: 'islam_sobhi',
      name: 'إسلام صبحي',
      mp3QuranBaseUrl:
          'https://media.way2quran.com/islam-sobhi/hafs-an-asim/',
      fileOverrides: <int, String>{
        1: '1.mp3', 2: '2.mp3', 3: '3.mp3', 5: '5.mp3', 6: '6.mp3', 8: '8.mp3',
        10: '10.mp3', 11: '11.mp3', 12: '12.mp3', 13: '13.mp3', 14: '14.mp3',
        15: '15.mp3', 16: '16.mp3', 17: '17.mp3', 18: '18.mp3', 19: '19.mp3',
        20: '20.mp3', 21: '21.mp3', 22: '22.mp3', 23: '23.mp3', 24: '24.mp3',
        25: '25.mp3', 27: '27.mp3', 28: '28.mp3', 29: '29.mp3', 30: '30.mp3',
        33: '33.mp3', 34: '34.mp3', 35: '35.mp3', 36: '36.mp3', 38: '38.mp3',
        41: '41.mp3', 42: '42.mp3', 43: '43.mp3', 46: '46.mp3', 47: '47.mp3',
        48: '48.mp3', 49: '49.mp3', 51: '51.mp3', 52: '52.mp3', 54: '54.mp3',
        55: '55.mp3', 56: '56.mp3', 57: '57.mp3', 58: '58.mp3', 60: '60.mp3',
        61: '61.mp3', 62: '62.mp3', 63: '63.mp3', 64: '64.mp3', 69: '69.mp3',
        70: '70.mp3', 71: '71.mp3', 73: '73.mp3', 74: '74.mp3', 75: '75.mp3',
        76: '76.mp3', 77: '77.mp3', 78: '78.mp3', 80: '80.mp3', 81: '81.mp3',
        82: '82.mp3', 83: '83.mp3', 84: '84.mp3', 86: '86.mp3', 87: '87.mp3',
        89: '89.mp3', 90: '90.mp3', 91: '91.mp3', 92: '92.mp3', 93: '93.mp3',
        94: '94.mp3', 95: '95.mp3', 96: '96.mp3', 97: '97.mp3', 98: '98.mp3',
        99: '99.mp3',
      },
    ),
    _QuranReciter(
      id: 'tariq_muhammad',
      name: 'طارق محمد المصري',
      mp3QuranBaseUrl:
          'https://media.way2quran.com/tariq-mohamed-al-masri/hafs-an-asim/',
    ),
    _QuranReciter(
      id: 'muhammad_suhaim',
      name: 'محمد أحمد سحيم',
      riwayahLabel: 'قالون عن نافع',
      mp3QuranBaseUrl:
          'https://media.way2quran.com/muhammad-ahmed-shym/qalun-an-nafi/',
    ),
    _QuranReciter(
      id: 'hazza_balushi',
      name: 'هزاع البلوشي',
      mp3QuranBaseUrl:
          'https://media.way2quran.com/hazaa-al-balushi/hafs-an-asim/',
      availableSurahs: <int>{
        1, 3, 6, 7, 8, 10, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24,
        25, 27, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, 42, 43, 44,
        45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 59, 61, 63, 67, 68,
        69, 70, 71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86,
        87, 88, 89, 90, 91, 92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103,
        104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114,
      },
      fileOverrides: <int, String>{
        3: '003-001.mp3', 10: '010-001.mp3', 16: '016-001.mp3', 20: '20.mp3',
        22: '22.mp3', 23: '023-001.mp3', 24: '024-001.mp3', 32: '32.mp3',
        33: '033-001.mp3', 35: '35.mp3', 59: '059-001.mp3', 63: '63.mp3',
      },
    ),
    _QuranReciter(
      id: 'abdulrahman_musaad',
      name: 'عبدالرحمن مسعد',
      mp3QuranBaseUrl:
          'https://media.way2quran.com/abdul-rahman-musaad/hafs-an-asim/',
      availableSurahs: <int>{
        2, 3, 5, 7, 10, 11, 13, 14, 15, 16, 17, 19, 21, 23, 24, 25, 27, 29, 30,
        32, 39, 49, 67, 73, 78, 87, 88, 93, 94, 95, 100, 101, 107, 112, 113,
        114,
      },
      fileOverrides: <int, String>{
        2: '002-001.mp3', 3: '003-001.mp3', 5: '005-001.mp3', 7: '007-001.mp3',
        10: '010-001.mp3', 13: '013-001.mp3', 14: '014-001.mp3', 16: '016-001.mp3',
        19: '019-001.mp3', 21: '021-001.mp3', 23: '023-001.mp3', 24: '024-001.mp3',
        27: '027-001.mp3', 29: '029-001.mp3', 30: '030-001.mp3', 39: '039-001.mp3',
      },
    ),
    _QuranReciter(
      id: 'abdulaziz_suhaim',
      name: 'عبدالعزيز سحيم',
      riwayahLabel: 'ورش عن نافع',
      mp3QuranBaseUrl:
          'https://media.way2quran.com/abdul-aziz-shym/warsh-an-nafi/',
      availableSurahs: <int>{
        1, 2, 3, 7, 11, 12, 18, 19, 20, 21, 24, 25, 31, 33, 36, 39, 43, 49, 50,
        51, 53, 55, 56, 57, 66, 67, 68, 72, 75, 76, 87, 89, 100, 112,
      },
      fileOverrides: <int, String>{
        2: '002-001.mp3', 3: '003-001.mp3', 7: '007-001.mp3', 11: '011-001.mp3',
        12: '012-001.mp3', 20: '020-001.mp3', 21: '021-001.mp3', 24: '024-001.mp3',
        25: '025-001.mp3', 33: '033-001.mp3', 36: '036-001.mp3', 39: '039-001.mp3',
        43: '043-001.mp3', 53: '053-001.mp3', 57: '057-001.mp3', 68: '068-001.mp3',
      },
    ),
    _QuranReciter(
      id: 'bilal_darbali',
      name: 'بلال دربالي',
      riwayahLabel: 'ورش عن نافع',
      mp3QuranBaseUrl: 'https://archive.org/download/bilal-darbali_wersh/',
      availableSurahs: <int>{2, 12, 27, 31, 36, 37, 50, 55, 76, 88},
    ),
  ];

  static const String _bismillahDisplay =
      'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ';

  static const Color _mushafPaper = Color(0xFFFAF6EE);
  static const Color _mushafInk = Color(0xFF1F2220);

  static const Color _madinahPaper = Color(0xFFFFFFFF);
  static const Color _madinahInk = Color(0xFF111111);
  static const Color _madinahFrameDark = Color(0xFF7A532E);
  static const Color _madinahFrameGold = Color(0xFFC49A4C);
  static const Color _madinahSacredRed = Color(0xFFB32020);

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

  static Map<int, List<_QuranAyah>>? _offlinePages;
  static List<_QuranAyah>? _offlineAllAyahs;
  static bool _offlineLoadAttempted = false;

  PageController? _pageController;
  SharedPreferences? _prefs;
  final Map<int, List<_QuranAyah>> _pageMemoryCache = <int, List<_QuranAyah>>{};
  final Map<int, String> _pageErrors = <int, String>{};
  final Set<int> _loadingPages = <int>{};
  final Map<String, TapGestureRecognizer> _ayahRecognizers =
      <String, TapGestureRecognizer>{};
  final Map<String, TapGestureRecognizer> _wordRecognizers =
      <String, TapGestureRecognizer>{};
  final Map<String, LongPressGestureRecognizer> _ayahLongRecognizers =
      <String, LongPressGestureRecognizer>{};
  final Map<String, int> _ayahHighlights = <String, int>{};
  final Set<int> _pagesReadSet = <int>{};
  final Map<int, Offset> _activePointers = <int, Offset>{};

  // صوت الآيات والسور
  final AudioPlayer _ayahPlayer = AudioPlayer();
  StreamSubscription<void>? _ayahCompleteSub;
  StreamSubscription<ExternalAudioSession?>? _surahAudioSub;
  String _selectedReciterId = 'alafasy';
  String _lastAyahReciterId = 'husary_muallim';
  String _reciteReplyReciterId = 'husary_muallim';
  String? _playingAyahKey;
  _QuranAyah? _playingAyah;
  bool _isAyahPlaying = false;
  bool _isAyahLoading = false;
  int _ayahPlayToken = 0;
  int? _playingSurahNumber;
  bool _isSurahPlaying = false;
  bool _isSurahLoading = false;

  // حالة التسميع والتلقين والتصحيح الصوتي
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _speechInitialized = false;
  String _speechLocaleId = 'ar_SA';
  bool _isReciteMode = false;
  bool _isReciteListening = false;
  bool _reciteHideWords = true;
  bool _reciteMistakeStop = false;
  bool _reciteCorrectionPlaying = false;
  bool _reciteUserPaused = false;
  bool _reciteAutoCorrectOnMistake = true;
  bool _reciteAutoResumeAfterCorrect = true;
  bool _reciteAutoRestart = true;
  bool _reciteHintFirstLetter = false;
  _ReciteScopeMode _reciteScopeMode = _ReciteScopeMode.continuous;
  _ReciteHideMode _reciteHideMode = _ReciteHideMode.currentAyah;
  _ReciteHideMode _reciteLastNonZeroHideMode = _ReciteHideMode.currentAyah;
  int _reciteSessionId = 0;
  int _reciteRestartAttempts = 0;
  int _reciteTalqeenRepeats = 2;
  int _talqeenRemainingRepeats = 0;
  bool _talqeenAwaitingRepeat = false;
  bool _reciteTalqeenListenOnly = false;
  bool _recitePreferOffline = false;
  bool _speechTriedOfflineFallback = false;
  int _speechNetworkRetryCount = 0;
  double _reciteAudioRate = 1.0;
  Timer? _talqeenPauseTimer;
  Timer? _correctionClipTimer;
  bool _reciteFullAyahOnMistake = false;
  int _speechConsumedTokenCount = 0;
  int _speechAyahBaseMatched = 0;
  String? _utteranceAnchorAyahKey;
  int _utteranceAnchorWordIdx = 0;
  String? _speechOfflineStatusMsg;
  bool _speechCheckingLocales = false;
  bool _speechIsTransitioning = false;
  bool _speechUseSystemLocale = false;
  DateTime? _lastListenStartedAt;
  bool _reciteUseLocalAsr = false;
  bool _localAsrUserDisabled = false;
  bool _localAsrDownloaded = false;
  bool _localAsrActive = false;
  bool _localAsrDownloading = false;
  double _localAsrDownloadProgress = 0.0;
  int _localAsrReceivedBytes = 0;
  int _localAsrTotalBytes = OfflineQuranAsrService.totalModelBytes;
  String? _localAsrStatusMsg;
  static const MethodChannel _screenWakeChannel =
      MethodChannel('muslim_adhkar/overlay_channel');
  bool _screenWakeActive = false;
  void _setKeepScreenOn(bool keepOn) {
    if (_screenWakeActive == keepOn) return;
    _screenWakeActive = keepOn;
    if (!Platform.isAndroid) return;
    unawaited(
      _screenWakeChannel
          .invokeMethod<void>('setKeepScreenOn', <String, dynamic>{
            'enabled': keepOn,
          })
          .catchError((_) {}),
    );
  }
  _ReciteEngineState _reciteEngineState = _ReciteEngineState.idle;
  int _reciteMistakeStreak = 0;
  DateTime _reciteMistakeFreezeUntil = DateTime.fromMillisecondsSinceEpoch(0);
  final Set<int> _reciteRevealedIndices = <int>{};
  final Set<int> _reciteSlightDiffIndices = <int>{};
  Timer? _reciteRestartTimer;
  Timer? _fontSaveDebounce;
  Timer? _eyeDimSaveDebounce;
  final Set<String> _reciteCompletedKeys = <String>{};
  _QuranAyah? _reciteAyah;
  List<String> _reciteExpectedWords = const <String>[];
  int _reciteMatchedCount = 0;
  int? _reciteMistakeWordIndex;
  String _reciteStatusMsg = '';
  String _reciteLastHeardWords = '';
  int _reciteTotalPoints = 0;
  int _reciteSessionMistakes = 0;
  int _reciteSessionHints = 0;
  int _reciteAyahMistakes = 0;
  int _reciteSessionEarnedPoints = 0;
  final Set<String> _reciteAwardedKeys = <String>{};
  int _pointPopSeq = 0;
  String _pointPopText = '';
  bool _reciteBarAtTop = false;
  bool _reciteVibrateOnMistake = true;
  bool _reciteSilentCorrection = false;
  int? _reciteLastPage;
  String? _reciteLastAyahKey;
  int? _reciteLastSurahNum;
  int? _reciteLastAyahNum;
  bool _wasTabTickerActive = true;
  bool _isAppForeground = true;

  String _reciteEngineLabel() {
    if (_localAsrActive) {
      final ver = OfflineQuranAsrService.instance.loadedSherpaVersion;
      return ver.isNotEmpty
          ? '🟢 يعمل الآن: المحرك القرآني المحلي (بنت وبدون نت • Sherpa $ver ✓)'
          : '🟢 يعمل الآن: المحرك القرآني المحلي (بنت وبدون نت ✓)';
    }
    if (_localAsrDownloaded && _reciteUseLocalAsr) {
      return '🟢 المحرك القرآني المحلي جاهز ومُفعّل (بنت وبدون نت ✓)';
    }
    return '⚠️ التعرّف الصوتي عبر خدمة الجهاز: لأفضل دقة بنت وبدون نت حمّل الحزمة القرآنية (~١٩ ميجا)';
  }

  double? _pinchBaseDist;
  double? _pinchBaseFont;
  bool _isPinching = false;

  int _currentPage = 1;
  int _totalAyahsRead = 0;
  int _khatmahCount = 0;
  int _lifetimePagesRead = 0;
  Timer? _readDwellTimer;
  int? _bookmarkPage;
  String? _bookmarkAyahKey;
  _QuranAyah? _selectedAyah;
  _MushafStyle _mushafStyle = _MushafStyle.classic;
  _BookmarkShape _bookmarkShape = _BookmarkShape.tassel;
  _TafsirSource _tafsirSource = _TafsirSource.muyassar;
  double _fontSize = 23.0;
  double _eyeDimLevel = 0.08;
  bool _showChrome = true;
  bool _prefsLoaded = false;
  bool _offlineReady = false;

  bool _wirdEnabled = false;
  TimeOfDay _wirdTime = const TimeOfDay(hour: 7, minute: 30);
  String _wirdGoal = 'صفحتان يومياً';

  bool get _isMadinah => _mushafStyle == _MushafStyle.madinah;
  Color get _activePaperColor => _isMadinah ? _madinahPaper : _mushafPaper;
  Color get _activeInkColor => _isMadinah ? _madinahInk : _mushafInk;

  TextStyle _mushafTextStyle({
    required double size,
    Color? color,
    double? height,
    FontWeight? fontWeight,
  }) {
    if (_isMadinah) {
      return TextStyle(
        fontFamily: _madinahFontFamily,
        fontSize: size * 1.05,
        height: height ?? 1.88,
        color: color ?? _madinahInk,
        fontWeight: fontWeight ?? FontWeight.normal,
      );
    }
    return GoogleFonts.amiri(
      fontSize: size,
      height: height ?? 1.98,
      color: color ?? _mushafInk,
      fontWeight: fontWeight,
    );
  }

  static bool _isSacredNameWord(String rawWord) {
    final clean =
        _stripTashkeel(rawWord).replaceAll(RegExp(r'[^\u0621-\u064A]'), '');
    if (clean.isEmpty) return false;
    return RegExp(
      r'^(الله|لله|بالله|والله|تالله|فالله|ءالله|االله|رب|ربي|ربك|ربه|ربها|ربهم|ربكم|ربنا|ربهما|ربهن|ربكن)$',
    ).hasMatch(clean);
  }

  // قاموس توحيد أشهر فروق الرسم العثماني مع مخرجات التعرّف الصوتي الإملائي
  static const Map<String, String> _uthmaniToImlaeiMap = <String, String>{
    'صلوه': 'صلاه',
    'الصلوه': 'الصلاه',
    'زكوه': 'زكاه',
    'الزكوه': 'الزكاه',
    'حيوه': 'حياه',
    'الحيوه': 'الحياه',
    'غدوه': 'غداه',
    'مشكوه': 'مشكاه',
    'نجوه': 'نجاه',
    'منوه': 'منات',
    'السموت': 'السماوات',
    'سموت': 'سماوات',
    'العلمين': 'العالمين',
    'الرحمن': 'الرحمان',
    'ملك': 'مالك',
    'ملكي': 'مالك',
    'رحمت': 'رحمه',
    'نعمت': 'نعمه',
    'سنت': 'سنه',
    'امرات': 'امراه',
    'شجرت': 'شجره',
    'جنت': 'جنه',
    'قرت': 'قره',
    'لعنت': 'لعنه',
    'معصيت': 'معصيه',
    'بقيت': 'بقيه',
    'كلمت': 'كلمه',
    'ابرهيم': 'ابراهيم',
    'اسمعيل': 'اسماعيل',
    'اسحق': 'اسحاق',
    'سليمن': 'سليمان',
    'هرون': 'هارون',
    'داود': 'داوود',
    'الصلحين': 'الصالحين',
    'الصلحت': 'الصالحات',
    'الكفرين': 'الكافرين',
    'الظلمين': 'الظالمين',
    'الخلدين': 'الخالدين',
    'الصبرين': 'الصابرين',
    'الصدقت': 'الصدقات',
    'الصادقين': 'الصادقين',
    'الصابرت': 'الصابرات',
    'القنتين': 'القانتين',
    'اوليك': 'اولئك',
    'هولا': 'هؤلاء',
    'يايها': 'ياايها',
    'يأيها': 'ياايها',
    'يبني': 'يابني',
    'يموسي': 'ياموسي',
    'يعيسي': 'ياعيسي',
    'ينوح': 'يانوح',
    'هكذا': 'هكذا',
    'الرحيم': 'الرحيم',
    'ذلك': 'ذالك',
    'لكن': 'لاكن',
    'اله': 'الاه',
    'الاله': 'الالاه',
    'الصلت': 'الصلاه',
    'زكوت': 'زكاه',
    'هذا': 'هاذا',
    'هاذا': 'هذا',
    'ذالك': 'ذلك',
    'لاكن': 'لكن',
    'الرحمان': 'الرحمن',
    'العالمين': 'العلمين',
    'السماوات': 'السموت',
    'سماوات': 'سموت',
    'ابراهيم': 'ابرهيم',
    'اسماعيل': 'اسمعيل',
    'اسحاق': 'اسحق',
    'سليمان': 'سليمن',
    'هارون': 'هرون',
    'الصالحين': 'الصلحين',
    'الصالحات': 'الصلحت',
    'الكافرين': 'الكفرين',
    'الظالمين': 'الظلمين',
    'الخالدين': 'الخلدين',
    'الصابرين': 'الصبرين',
  };

  static final RegExp _reQuranDiacritics =
      RegExp(r'[\u0610-\u061A\u064B-\u065F\u06D6-\u06DF\u06E0-\u06ED]');
  static final RegExp _reTashkeelStrip =
      RegExp(r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED]');
  static final RegExp _reAlefVariants = RegExp(r'[أإآ]');
  static final RegExp _reNonArabicLetters = RegExp(r'[^\u0621-\u064A]');
  static final RegExp _reWhitespace = RegExp(r'\s+');

  static const Set<String> _muqattaatSet = <String>{
    'الم',
    'المص',
    'الر',
    'المر',
    'كهيعص',
    'طه',
    'طسم',
    'طس',
    'يس',
    'ص',
    'حم',
    'عسق',
    'ق',
    'ن',
  };

  static const Map<String, List<String>> _muqattaatLetterSpoken =
      <String, List<String>>{
    'ا': <String>['ا', 'الف', 'الفا', 'الفن', 'الم'],
    'ل': <String>['ل', 'لام', 'لم', 'لامن'],
    'م': <String>['م', 'ميم', 'مم', 'ميمن', 'الميم'],
    'ص': <String>['ص', 'صاد', 'صد', 'صادن'],
    'ر': <String>['ر', 'را', 'راء', 'ره'],
    'ك': <String>['ك', 'كاف', 'كف'],
    'ه': <String>['ه', 'ها', 'هاء'],
    'ي': <String>['ي', 'يا', 'ياء'],
    'ع': <String>['ع', 'عين', 'عن'],
    'ط': <String>['ط', 'طا', 'طاء'],
    'س': <String>['س', 'سين', 'سن'],
    'ح': <String>['ح', 'حا', 'حاء'],
    'ق': <String>['ق', 'قاف', 'قف'],
    'ن': <String>['ن', 'نون', 'نن'],
  };

  static String _normBasicWord(String raw) {
    return raw
        .replaceAll('\ufeff', '')
        .replaceAll('۞', '')
        .replaceAll('۩', '')
        .replaceAll('\u0640', '')
        .replaceAll(_reTashkeelStrip, '')
        .replaceAll('ٱ', 'ا')
        .replaceAll(_reAlefVariants, 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .replaceAll(_reNonArabicLetters, '');
  }

  /// يطابق الحروف المقطعة (الم، الر، كهيعص، يس، حم، طه، ص، ق، ن...) مع نطقها المتعدد
  /// في محرك Android STT مثل: «ألف لام ميم» أو «الم لام ميم» أو «الميم».
  /// يُرجع عدد الكلمات المنطوقة المستهلكة (0 إذا لم تتطابق).
  static int _matchMuqattaatAt(
    List<String> spokenTokens,
    int spIdx,
    String expectedRaw,
    int ayahNumberInSurah,
  ) {
    if (ayahNumberInSurah > 2 || spIdx >= spokenTokens.length) return 0;
    final exp = _normBasicWord(expectedRaw);
    if (!_muqattaatSet.contains(exp)) return 0;

    final int maxTake = math.min(exp.length + 2, spokenTokens.length - spIdx);
    final List<String> spNorms = <String>[];
    for (int i = 0; i < maxTake; i++) {
      final w = _normBasicWord(spokenTokens[spIdx + i]);
      if (w.isNotEmpty) spNorms.add(w);
    }
    if (spNorms.isEmpty) return 0;

    // تطابق مباشر مع أول كلمة إن كانت الحروف متصلة مثل «الم» أو «يس» أو «طه»
    if (spNorms[0] == exp) {
      // في حالة «الم لام ميم» أو «الر راء» نستهلك الكلمات المكملة للحروف نفسها
      int extra = 0;
      for (int j = 1; j < spNorms.length; j++) {
        final tok = spNorms[j];
        final bool isRepeatOfExpLetter = exp.split('').any((ch) {
          final aliases = _muqattaatLetterSpoken[ch];
          return aliases != null && aliases.contains(tok);
        });
        if (isRepeatOfExpLetter) {
          extra++;
        } else {
          break;
        }
      }
      return 1 + extra;
    }

    // تطابق متسلسل لكل حرف باسمه المنطوق (مثل: الف + لام + ميم)
    int pos = 0;
    int matchedLetters = 0;
    for (int li = 0; li < exp.length && pos < spNorms.length; li++) {
      final ch = exp[li];
      final aliases = _muqattaatLetterSpoken[ch] ?? <String>[ch];
      final tok = spNorms[pos];
      if (aliases.contains(tok)) {
        pos++;
        matchedLetters++;
      } else if (li == 0 && tok == exp) {
        pos++;
        matchedLetters++;
      } else if (tok == 'الميم' && exp == 'الم' && li >= 1) {
        pos++;
        matchedLetters = exp.length;
        break;
      } else {
        break;
      }
    }
    if (matchedLetters == exp.length && pos > 0) return pos;

    // تطابق متساهل لـ «الم»/«المص»/«طسم»/«كهيعص» إذا سقط الحرف الأول (مثل «لام ميم») أو التصقت
    if (exp.length >= 2) {
      final String joined2 = spNorms.take(math.min(3, spNorms.length)).join('');
      if (joined2.contains(exp)) {
        return math.min(spNorms.length, exp.length);
      }
      // «لام ميم» أو «الميم» عند بداية البقرة/آل عمران/لقمان/السجدة/الروم/العنكبوت
      if (exp == 'الم') {
        if (spNorms[0] == 'الميم' || spNorms[0] == 'المين' || spNorms[0] == 'ميم') {
          return 1;
        }
        if (spNorms.length >= 2 &&
            (_muqattaatLetterSpoken['ل']!.contains(spNorms[0])) &&
            (_muqattaatLetterSpoken['م']!.contains(spNorms[1]))) {
          return 2;
        }
        // «الف لام» + أي كلمة متأثرة
        if (spNorms.length >= 2 &&
            _muqattaatLetterSpoken['ا']!.contains(spNorms[0]) &&
            _muqattaatLetterSpoken['ل']!.contains(spNorms[1])) {
          return (spNorms.length >= 3 &&
                  _muqattaatLetterSpoken['م']!.contains(spNorms[2]))
              ? 3
              : 2;
        }
      }
    }
    return 0;
  }

  // توحيد الرسم العثماني مع الإملاء المعتاد للمقارنة الدقيقة أثناء التسميع
  static List<String> _normalizeQuranWordForms(String raw) {
    final base = raw
        .replaceAll('\ufeff', '')
        .replaceAll('۞', '')
        .replaceAll('۩', '')
        .replaceAll('\u0640', '')
        .replaceAll(_reQuranDiacritics, '')
        .replaceAll('ٱ', 'ا')
        .replaceAll(_reAlefVariants, 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .trim();

    String cleanArabicOnly(String s) => s.replaceAll(_reNonArabicLetters, '');

    final formA = cleanArabicOnly(base.replaceAll('\u0670', ''));
    final formB = cleanArabicOnly(
      base
          .replaceAll('و\u0670', 'ا')
          .replaceAll('ي\u0670', 'ي')
          .replaceAll('\u0670', 'ا')
          .replaceAll('\u06E6', 'ي')
          .replaceAll('\u06E5', 'و'),
    );

    final out = <String>{};
    void addVariant(String v) {
      if (v.isEmpty) return;
      out.add(v);
      final mapped = _uthmaniToImlaeiMap[v];
      if (mapped != null) out.add(mapped);
      // إزالة الألف الفارقة الصامتة بعد واو الجماعة (قالوا == قالو)
      if (v.length >= 3 && v.endsWith('وا')) {
        out.add(v.substring(0, v.length - 1));
      }
      // مطابقة «و» الملتصقة بالرسم العثماني (ولكن / والصلاة)
      if (v.length >= 5 && (v.startsWith('و') || v.startsWith('ف'))) {
        final tail = v.substring(1);
        final mappedTail = _uthmaniToImlaeiMap[tail];
        if (mappedTail != null) {
          out.add('${v[0]}$mappedTail');
        }
      }
    }

    addVariant(formA);
    addVariant(formB);
    return out.toList(growable: false);
  }

  static int _editDistance(String a, String b) {
    if (a == b) return 0;
    if (a.isEmpty) return b.length;
    if (b.isEmpty) return a.length;
    final dp = List<int>.generate(b.length + 1, (j) => j);
    for (int i = 1; i <= a.length; i++) {
      int prev = dp[0];
      dp[0] = i;
      for (int j = 1; j <= b.length; j++) {
        final temp = dp[j];
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        dp[j] = math.min(
          math.min(dp[j] + 1, dp[j - 1] + 1),
          prev + cost,
        );
        prev = temp;
      }
    }
    return dp[b.length];
  }

  /// هيكل صوتي مبسّط لمطابقة مقيّدة بالقرآن الكريم:
  /// يعالج فروقات الرسم العثماني وتبدّل الحروف المتقاربة صوتياً في التعرّف الآلي (quran-asr-tiny)
  /// داخل النافذة الضيقة للآية الحالية والآيات التالية فقط.
  static String _quranPhoneticSkeleton(String normalized) {
    if (normalized.isEmpty) return '';
    return normalized
        .replaceAll('ث', 'س')
        .replaceAll('ط', 'ت')
        .replaceAll('ض', 'د')
        .replaceAll('ظ', 'ذ')
        .replaceAll('ص', 'س')
        .replaceAll('ز', 'ذ')
        .replaceAll('ق', 'ك')
        .replaceAll('ح', 'ه')
        .replaceAll('خ', 'ه')
        .replaceAll('غ', 'ع')
        .replaceAll('ء', '');
  }

  /// نسبة تشابه صوتي مقيّدة (0.0 .. 1.0) بين كلمة منطوقة وكلمة قرآنية متوقعة
  static double _quranPhoneticScore(String spokenRaw, String expectedRaw) {
    final spokenForms = _normalizeQuranWordForms(spokenRaw);
    final expectedForms = _normalizeQuranWordForms(expectedRaw);
    if (spokenForms.isEmpty || expectedForms.isEmpty) return 0.0;
    double best = 0.0;
    for (final sf in spokenForms) {
      final skS = _quranPhoneticSkeleton(sf);
      for (final ef in expectedForms) {
        if (sf == ef) return 1.0;
        final maxLen = math.max(sf.length, ef.length);
        if (maxLen > 0) {
          final rawScore = 1.0 - (_editDistance(sf, ef) / maxLen);
          if (rawScore > best) best = rawScore;
        }
        final skE = _quranPhoneticSkeleton(ef);
        if (skS == skE && skS.length >= 2) {
          if (0.92 > best) best = 0.92;
        } else {
          final skMax = math.max(skS.length, skE.length);
          if (skMax >= 3) {
            final skScore = 1.0 - (_editDistance(skS, skE) / skMax) - 0.06;
            if (skScore > best) best = skScore;
          }
        }
      }
    }
    return best.clamp(0.0, 1.0);
  }

  /// تطبيع خفيف للتجويد العادي/المدّ الطبيعي والغنة فقط (للتمييز الكهرماني المريح دون التساهل في الأخضر)
  static String _mildTajweedSkeleton(String normalized) {
    final sk = _quranPhoneticSkeleton(normalized);
    if (sk.isEmpty) return '';
    return sk
        .replaceAll(RegExp(r'ا+'), 'ا')
        .replaceAll(RegExp(r'و+'), 'و')
        .replaceAll(RegExp(r'ي+'), 'ي')
        .replaceAll(RegExp(r'ن+'), 'ن')
        .replaceAll(RegExp(r'م+'), 'م')
        .replaceAll(RegExp(r'ل+'), 'ل')
        .replaceAll(RegExp(r'ر+'), 'ر');
  }

  /// نسبة تشابه للتجويد الخفيف (تُستخدم للون الكهرماني فقط حتى لا يتوقف القارئ بلا داعٍ)
  static double _mildTajweedScore(String spokenRaw, String expectedRaw) {
    final spokenForms = _normalizeQuranWordForms(spokenRaw);
    final expectedForms = _normalizeQuranWordForms(expectedRaw);
    if (spokenForms.isEmpty || expectedForms.isEmpty) return 0.0;
    double best = 0.0;
    for (final sf in spokenForms) {
      final ms = _mildTajweedSkeleton(sf);
      if (ms.isEmpty) continue;
      for (final ef in expectedForms) {
        final me = _mildTajweedSkeleton(ef);
        if (me.isEmpty) continue;
        if (ms == me && ms.length >= 2) return 0.90;
        final maxLen = math.max(ms.length, me.length);
        if (maxLen >= 2) {
          final sc = 1.0 - (_editDistance(ms, me) / maxLen);
          if (sc > best) best = sc;
        }
      }
    }
    return best.clamp(0.0, 1.0);
  }

  static bool _wordsMatchQuran(String spokenRaw, String expectedRaw) {
    final spokenForms = _normalizeQuranWordForms(spokenRaw);
    final expectedForms = _normalizeQuranWordForms(expectedRaw);
    if (spokenForms.isEmpty || expectedForms.isEmpty) return false;
    for (final sf in spokenForms) {
      for (final ef in expectedForms) {
        if (sf == ef) return true;
        if (sf.length >= 4 && ef.length >= 4 && _editDistance(sf, ef) <= 1) {
          return true;
        }
        if (sf.length >= 7 && ef.length >= 7 && _editDistance(sf, ef) <= 2) {
          return true;
        }
        // تجاهل «ال» التعريف الزائدة أو المفقودة عند تشوّش بداية الكلمة الطويلة
        if (sf.length >= 5 && ef.length >= 5) {
          final sNoAl = sf.startsWith('ال') ? sf.substring(2) : sf;
          final eNoAl = ef.startsWith('ال') ? ef.substring(2) : ef;
          if (sNoAl == eNoAl) return true;
        }
      }
    }
    // مطابقة صوتية مقيّدة بالرسم القرآني (عتبة عالية لمنع القفز على كلمات مختلفة)
    return _quranPhoneticScore(spokenRaw, expectedRaw) >= 0.82;
  }

  _QuranReciter get _currentReciter {
    for (final r in _reciters) {
      if (r.id == _selectedReciterId) return r;
    }
    return _reciters.first;
  }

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

  /// توحيد حروف البحث الأوفلاين ليتطابق مع _normalizeQuranWordForms (ى->ي، ة->ه، ؤ->و، ئ->ي، إزالة التطويل).
  static String _normalizeSearchText(String s) {
    return _stripTashkeel(s)
        .replaceAll('ـ', '')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .replaceAll(RegExp(r'\s+'), ' ')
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

  Color _calmThemeAccent(Color raw) {
    final hsl = HSLColor.fromColor(raw);
    final calmerSat = hsl.saturation.clamp(0.0, 0.56);
    final calmerLight = hsl.lightness.clamp(0.28, 0.46);
    return hsl.withSaturation(calmerSat).withLightness(calmerLight).toColor();
  }

  Future<void> _setMushafStyle(_MushafStyle style) async {
    if (_mushafStyle == style) return;
    setState(() => _mushafStyle = style);
    await _prefs?.setInt(_prefMushafStyle, style.index);
    HapticFeedback.selectionClick();
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
        content: Text(
          'تم التبديل إلى: ${style.label}',
          style: AppTheme.resolveFontStyle(widget.fontFamily, color: Colors.white),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ayahCompleteSub = _ayahPlayer.onPlayerComplete.listen((_) {
      unawaited(_handleAyahCompleted());
    });
    _surahAudioSub = NotificationService.audioSessionStream.listen((session) {
      if (!mounted) return;
      if (session != null && session.id.startsWith('quran_surah_')) {
        final sNum = int.tryParse(session.id.replaceFirst('quran_surah_', ''));
        setState(() {
          _playingSurahNumber = sNum;
          _isSurahPlaying = session.isPlaying;
          _isSurahLoading = false;
        });
      } else if (_playingSurahNumber != null) {
        setState(() {
          _playingSurahNumber = null;
          _isSurahPlaying = false;
          _isSurahLoading = false;
        });
      }
    });
    _initStateAsync();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bool active = TickerMode.of(context);
    if (_wasTabTickerActive && !active) {
      _pauseRecitingOnLeave(updateUi: true);
    }
    _wasTabTickerActive = active;
  }

  @override
  void deactivate() {
    _pauseRecitingOnLeave(updateUi: false);
    super.deactivate();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _isAppForeground = true;
      return;
    }
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _isAppForeground = false;
      _pauseRecitingOnLeave(updateUi: true);
    }
  }

  void _pauseRecitingOnLeave({required bool updateUi}) {
    _cancelReciteRestartTimer();
    _cancelTalqeenPauseTimer();
    _correctionClipTimer?.cancel();
    if (!_isReciteMode && !_speech.isListening && !_localAsrActive) return;
    _setKeepScreenOn(false);
    _reciteSessionId++;
    _speechIsTransitioning = false;
    _reciteUserPaused = true;
    _isReciteListening = false;
    _localAsrActive = false;
    if (_isReciteMode) {
      _reciteEngineState = _ReciteEngineState.paused;
    }
    // استخدام cancel() لإغلاق الميكروفون وإطفاء المؤشر الأخضر فوراً على Android!
    // ولا نلمس إطلاقاً مشغّل القرآن العادي (_playingAyah / _playingSurahNumber) ليستمر بالعمل بسلاسة.
    unawaited(OfflineQuranAsrService.instance.stopListening().catchError((_) {}));
    unawaited(_speech.cancel().catchError((_) {}));
    if (_reciteCorrectionPlaying) {
      _reciteCorrectionPlaying = false;
      unawaited(_ayahPlayer.stop().catchError((_) {}));
    }
    if (updateUi && mounted && _isReciteMode) {
      setState(() {
        _reciteStatusMsg = 'توقف الاستماع عند مغادرة الصفحة — اضغط 🎙️ للاستمرار';
      });
    }
  }

  @override
  void didUpdateWidget(covariant QuranScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.jumpSeq != oldWidget.jumpSeq && _prefsLoaded) {
      final target = widget.jumpToPage ?? _bookmarkPage ?? _currentPage;
      _jumpToPage(target);
    }
  }

  Future<void> _tryLoadOfflineBundle() async {
    if (_offlinePages != null) {
      _offlineReady = true;
      return;
    }
    if (_offlineLoadAttempted) return;
    _offlineLoadAttempted = true;
    try {
      final bd = await rootBundle.load(_offlineAssetPath);
      final compressed = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
      final decoded = await compute(_decodeOfflineQuranGzip, compressed);
      if (decoded != null && decoded.isNotEmpty) {
        final byPage = <int, List<_QuranAyah>>{};
        final all = <_QuranAyah>[];
        for (final row in decoded) {
          if (row is List && row.length >= 6) {
            final sNum = (row[1] as num).toInt();
            final pNum = (row[4] as num).toInt();
            final ayah = _QuranAyah(
              globalNumber: (row[0] as num).toInt(),
              surahNumber: sNum,
              surahName: _surahByNumber(sNum).name,
              numberInSurah: (row[2] as num).toInt(),
              juz: (row[3] as num).toInt(),
              page: pNum,
              text: (row[5] as String?) ?? '',
            );
            byPage.putIfAbsent(pNum, () => <_QuranAyah>[]).add(ayah);
            all.add(ayah);
          }
        }
        _offlinePages = byPage;
        _offlineAllAyahs = all;
        _offlineReady = true;
        _pageMemoryCache.addAll(byPage);
      }
    } catch (_) {}
  }

  Future<void> _initStateAsync() async {
    final prefs = await SharedPreferences.getInstance();
    await _tryLoadOfflineBundle();

    final savedPage = (prefs.getInt(_prefLastPage) ?? 1).clamp(1, _totalPages);
    final bmPage = prefs.getInt(_prefBookmarkPage);
    final bmAyah = prefs.getString(_prefBookmarkAyah);
    final styleIdx = (prefs.getInt(_prefMushafStyle) ?? 0)
        .clamp(0, _MushafStyle.values.length - 1);
    final shapeIdx = (prefs.getInt(_prefBookmarkShape) ?? 1)
        .clamp(0, _BookmarkShape.values.length - 1);
    final tafsirIdx = (prefs.getInt(_prefTafsirSource) ?? _TafsirSource.muyassar.index)
        .clamp(0, _TafsirSource.values.length - 1);
    final savedFontSize = (prefs.getDouble(_prefFontSize) ?? 23.0).clamp(17.0, 40.0);
    final savedEyeDim = (prefs.getDouble(_prefEyeDim) ?? 0.08).clamp(0.0, 0.52);
    final savedReciter = prefs.getString(_prefReciterId) ?? 'alafasy';
    final savedReciteScopeIdx = (prefs.getInt(_prefReciteScope) ?? _ReciteScopeMode.continuous.index)
        .clamp(0, _ReciteScopeMode.values.length - 1);
    final savedReciteHideIdx = (prefs.getInt(_prefReciteHideMode) ?? _ReciteHideMode.currentAyah.index)
        .clamp(0, _ReciteHideMode.values.length - 1);
    final savedReciteAutoCorrect = prefs.getBool(_prefReciteAutoCorrect) ?? true;
    final savedReciteAutoResume = prefs.getBool(_prefReciteAutoResume) ?? true;
    final savedReciteAutoRestart = prefs.getBool(_prefReciteAutoRestart) ?? true;
    final savedReciteHintFirst = prefs.getBool(_prefReciteHintFirstLetter) ?? false;
    final savedFallbackAyahReciter =
        prefs.getString(_prefAyahFallbackReciterId) ?? 'husary_muallim';
    final savedTalqeenRepeats = (prefs.getInt(_prefReciteTalqeenRepeats) ?? 2).clamp(1, 5);
    final savedTalqeenListenOnly = prefs.getBool(_prefReciteTalqeenListenOnly) ?? false;
    final savedAudioRate = (prefs.getDouble(_prefReciteAudioRate) ?? 1.0).clamp(0.75, 1.25);
    final savedPreferOffline = prefs.getBool(_prefRecitePreferOffline) ?? false;
    final savedFullAyahMistake = prefs.getBool(_prefReciteFullAyahOnMistake) ?? false;
    final savedReplyReciter = prefs.getString(_prefReciteReplyReciterId);
    final savedRecitePoints = (prefs.getInt(_prefReciteTotalPoints) ?? 0).clamp(0, 9999999);
    final savedReciteVibrate = prefs.getBool(_prefReciteVibrateOnMistake) ?? true;
    final savedReciteSilent = prefs.getBool(_prefReciteSilentCorrection) ?? false;
    final savedReciteLastPage = prefs.getInt(_prefReciteLastPage);
    final savedReciteLastAyahKey = prefs.getString(_prefReciteLastAyahKey);
    final savedReciteLastSurah = prefs.getInt(_prefReciteLastSurahNum);
    final savedReciteLastAyahNum = prefs.getInt(_prefReciteLastAyahNum);
    final savedLocalAsrUserDisabled = prefs.getBool(_prefReciteLocalAsrUserDisabled) ?? false;
    final savedUseLocalAsr = !savedLocalAsrUserDisabled;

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

    final savedPagesList = prefs.getStringList(_prefPagesReadSet) ?? const <String>[];
    for (final p in savedPagesList) {
      final parsed = int.tryParse(p);
      if (parsed != null && parsed >= 1 && parsed <= _totalPages) {
        _pagesReadSet.add(parsed);
      }
    }
    _totalAyahsRead = prefs.getInt(_prefTotalAyahsRead) ?? 0;
    _khatmahCount = prefs.getInt(_prefKhatmahCount) ?? 0;
    _lifetimePagesRead = prefs.getInt(_prefLifetimePagesRead) ??
        (_khatmahCount * _totalPages + _pagesReadSet.length);

    final pendingFromNotif = NotificationService.consumePendingQuranPage();
    final initialJump = pendingFromNotif ?? widget.jumpToPage;
    final initialPage =
        (initialJump ?? (widget.jumpSeq > 0 ? bmPage : null) ?? savedPage)
            .clamp(1, _totalPages);

    final wirdEnabled = prefs.getBool(_prefWirdEnabled) ?? false;
    final wirdHour = (prefs.getInt(_prefWirdHour) ?? 7).clamp(0, 23);
    final wirdMinute = (prefs.getInt(_prefWirdMinute) ?? 30).clamp(0, 59);
    final wirdGoal = prefs.getString(_prefWirdGoal) ?? 'صفحتان يومياً';

    final activeSession = NotificationService.currentAudioSession;
    int? activeSurah;
    bool activeSurahPlaying = false;
    if (activeSession != null && activeSession.id.startsWith('quran_surah_')) {
      activeSurah = int.tryParse(activeSession.id.replaceFirst('quran_surah_', ''));
      activeSurahPlaying = activeSession.isPlaying;
    }

    _prefs = prefs;
    _pageController = PageController(initialPage: initialPage - 1);

    if (!mounted) return;
    setState(() {
      _currentPage = initialPage;
      _bookmarkPage = bmPage;
      _bookmarkAyahKey = bmAyah;
      _mushafStyle = _MushafStyle.values[styleIdx];
      _bookmarkShape = _BookmarkShape.values[shapeIdx];
      _tafsirSource = _TafsirSource.values[tafsirIdx];
      _fontSize = savedFontSize;
      _eyeDimLevel = savedEyeDim;
      _selectedReciterId = _reciters.any((r) => r.id == savedReciter)
          ? savedReciter
          : 'alafasy';
      _reciteScopeMode = _ReciteScopeMode.values[savedReciteScopeIdx];
      _reciteHideMode = _ReciteHideMode.values[savedReciteHideIdx];
      if (_reciteHideMode != _ReciteHideMode.none) {
        _reciteLastNonZeroHideMode = _reciteHideMode;
      }
      _reciteHideWords = _reciteHideMode != _ReciteHideMode.none;
      _reciteAutoCorrectOnMistake = savedReciteAutoCorrect;
      _reciteAutoResumeAfterCorrect = savedReciteAutoResume;
      _reciteAutoRestart = savedReciteAutoRestart;
      _reciteHintFirstLetter = savedReciteHintFirst;
      _lastAyahReciterId = _reciters.any(
        (r) => r.id == savedFallbackAyahReciter && r.supportsAyah,
      )
          ? savedFallbackAyahReciter
          : 'husary_muallim';
      if (_currentReciter.supportsAyah) {
        _lastAyahReciterId = _currentReciter.id;
      }
      if (savedReplyReciter != null &&
          _reciters.any((r) => r.id == savedReplyReciter && r.supportsAyah)) {
        _reciteReplyReciterId = savedReplyReciter;
      } else {
        _reciteReplyReciterId = _lastAyahReciterId;
      }
      _reciteTotalPoints = savedRecitePoints;
      _reciteVibrateOnMistake = savedReciteVibrate;
      _reciteSilentCorrection = savedReciteSilent;
      _reciteLastPage = savedReciteLastPage;
      _reciteLastAyahKey = savedReciteLastAyahKey;
      _reciteLastSurahNum = savedReciteLastSurah;
      _reciteLastAyahNum = savedReciteLastAyahNum;
      _reciteTalqeenRepeats = savedTalqeenRepeats;
      _reciteTalqeenListenOnly = savedTalqeenListenOnly;
      _reciteAudioRate = savedAudioRate;
      _recitePreferOffline = savedPreferOffline;
      _reciteFullAyahOnMistake = savedFullAyahMistake;
      _localAsrUserDisabled = savedLocalAsrUserDisabled;
      _reciteUseLocalAsr = savedUseLocalAsr;
      _playingSurahNumber = activeSurah;
      _isSurahPlaying = activeSurahPlaying;
      _wirdEnabled = wirdEnabled;
      _wirdTime = TimeOfDay(hour: wirdHour, minute: wirdMinute);
      _wirdGoal = wirdGoal;
      _prefsLoaded = true;
    });

    unawaited(_refreshLocalAsrAvailability());
    unawaited(_ensurePageLoaded(initialPage));
    if (initialPage + 1 <= _totalPages) unawaited(_ensurePageLoaded(initialPage + 1));
    if (initialPage - 1 >= 1) unawaited(_ensurePageLoaded(initialPage - 1));
    _schedulePageReadDwell(initialPage);
  }
  Future<bool> _hasInternetConnection({int timeoutMs = 2500}) async {
    Future<bool> checkHost(String host) async {
      try {
        final res = await InternetAddress.lookup(host)
            .timeout(Duration(milliseconds: timeoutMs));
        return res.isNotEmpty && res.first.rawAddress.isNotEmpty;
      } catch (_) {
        return false;
      }
    }

    // فحص متوازٍ مع مهلة قصيرة حتى لا يحجب تعثّر مضيف واحد المسارات البديلة (fallback)
    final results = await Future.wait<bool>([
      checkHost('everyayah.com'),
      checkHost('cdn.islamic.network'),
      checkHost('mp3quran.net'),
    ]);
    return results.any((ok) => ok);
  }

  void _showNoInternetAudioMessage([String? customMsg]) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFF991B1B),
        duration: const Duration(seconds: 3),
        content: Row(
          children: [
            const Icon(Icons.wifi_off_rounded, color: Colors.white, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                customMsg ??
                    'لا يوجد اتصال بالإنترنت حالياً. يرجى الاتصال بالإنترنت للاستماع للتلاوة.',
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _stopAyahPlayback({bool updateUi = true}) async {
    _correctionClipTimer?.cancel();
    _correctionClipTimer = null;
    _ayahPlayToken++;
    try {
      await _ayahPlayer.stop();
    } catch (_) {}
    if (updateUi && mounted) {
      setState(() {
        _playingAyahKey = null;
        _playingAyah = null;
        _isAyahPlaying = false;
        _isAyahLoading = false;
        if (_reciteCorrectionPlaying) {
          _reciteCorrectionPlaying = false;
        }
      });
    }
  }

  Future<void> _playAyah(
    _QuranAyah ayah, {
    bool keepReciteMode = false,
    int? snippetStartWordIdx,
    int? snippetTotalWords,
  }) async {
    final int token = ++_ayahPlayToken;
    if (!keepReciteMode && _isReciteMode) {
      await _stopReciting(updateUi: false);
    }
    if (_playingSurahNumber != null) {
      await NotificationService.stopAudioTrack();
    }
    if (mounted) {
      setState(() {
        _playingAyah = ayah;
        _playingAyahKey = ayah.key;
        _isAyahLoading = true;
        _isAyahPlaying = false;
        _selectedAyah = null;
      });
    }

    try {
      await _ayahPlayer.stop();
      final selectedReciter = _currentReciter;
      final ayahReciter = _resolveAyahReciter(forRecite: keepReciteMode);
      final primaryUrl = ayahReciter.ayahUrl(ayah.surahNumber, ayah.numberInSurah);
      final mirrorUrl = ayahReciter.fallbackAyahUrl(ayah.globalNumber);
      if (primaryUrl == null && mirrorUrl == null) {
        await _stopAyahPlayback();
        return;
      }
      if (!selectedReciter.supportsAyah && mounted) {
        if (keepReciteMode) {
          setState(() {
            _reciteStatusMsg =
                '${_reciteScopeMode == _ReciteScopeMode.talqeen ? 'تلقين' : 'تصحيح'} بصوت ${ayahReciter.name}';
          });
        } else {
          ScaffoldMessenger.of(context).clearSnackBars();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              behavior: SnackBarBehavior.floating,
              duration: const Duration(seconds: 4),
              content: Text(
                '${selectedReciter.name} لا يدعم وضع آية بآية (متاح سور كاملة فقط) — تم الانتقال تلقائياً إلى ${ayahReciter.name}',
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  color: Colors.white,
                ),
              ),
            ),
          );
        }
      }

      try {
        await _ayahPlayer.setPlaybackRate(keepReciteMode ? _reciteAudioRate : 1.0);
      } catch (_) {}

      bool started = false;
      for (final candidateUrl in <String?>[primaryUrl, mirrorUrl]) {
        if (candidateUrl == null || candidateUrl.isEmpty) continue;
        try {
          await _ayahPlayer
              .play(UrlSource(candidateUrl))
              .timeout(const Duration(seconds: 10));
          started = true;
          break;
        } catch (_) {
          if (!mounted || token != _ayahPlayToken) return;
        }
      }
      if (!started) {
        throw Exception('تعذر تحميل ملف الصوت من الخادمين');
      }
      if (!mounted || token != _ayahPlayToken) return;

      // تصحيح موضعي للآيات الطويلة: انتقل مباشرة لموضع كلمة الخطأ وشغّل بضع ثوانٍ فقط بدل إعادة الآية كاملة!
      if (keepReciteMode &&
          snippetStartWordIdx != null &&
          snippetTotalWords != null &&
          snippetTotalWords >= 8) {
        try {
          Duration? totalDur = await _ayahPlayer.getDuration();
          if (totalDur == null || totalDur.inMilliseconds < 1500) {
            await Future<void>.delayed(const Duration(milliseconds: 350));
            if (!mounted || token != _ayahPlayToken) return;
            totalDur = await _ayahPlayer.getDuration();
          }
          if (totalDur != null && totalDur.inMilliseconds > 2500) {
            final double startFrac =
                ((snippetStartWordIdx - 1).clamp(0, snippetTotalWords - 1)) /
                    snippetTotalWords;
            final int seekMs = (totalDur.inMilliseconds * startFrac)
                .round()
                .clamp(0, totalDur.inMilliseconds - 1500);
            if (seekMs > 800) {
              await _ayahPlayer.seek(Duration(milliseconds: seekMs));
            }
            // مدة مناسبة لتغطية كلمتين إلى ثلاث كلمات حول الخطأ
            final double perWordMs = totalDur.inMilliseconds / snippetTotalWords;
            final int rawClipMs = (perWordMs * 3.2 / _reciteAudioRate).round();
            final int clipMs = rawClipMs.clamp(2800, 5600);
            _correctionClipTimer?.cancel();
            _correctionClipTimer = Timer(Duration(milliseconds: clipMs), () {
              if (!mounted || token != _ayahPlayToken) return;
              unawaited(_finishSnippetCorrectionAndResume(token));
            });
          }
        } catch (_) {}
      }

      if (!mounted || token != _ayahPlayToken) return;
      setState(() {
        _isAyahLoading = false;
        _isAyahPlaying = true;
      });
    } catch (_) {
      if (!mounted || token != _ayahPlayToken) return;
      final bool online = await _hasInternetConnection(timeoutMs: 1600);
      if (!mounted || token != _ayahPlayToken) return;
      await _stopAyahPlayback();
      if (keepReciteMode) {
        final bool isTalqeen = _reciteScopeMode == _ReciteScopeMode.talqeen;
        final int safeIdx = _reciteExpectedWords.isEmpty
            ? 0
            : (_reciteMistakeWordIndex ?? 0).clamp(0, _reciteExpectedWords.length - 1);
        final String wordLabel =
            _reciteExpectedWords.isEmpty ? '' : _reciteExpectedWords[safeIdx];
        if (!online) {
          _transitionReciteState(
            _ReciteEngineState.paused,
            statusMsg: isTalqeen
                ? 'لا يوجد اتصال لصوت الشيخ — أعد الاتصال أو اضغط 🎙️ للمحاولة'
                : (wordLabel.isNotEmpty
                    ? 'أخطأت عند «$wordLabel» — لا يوجد اتصال لصوت القارئ'
                    : 'لا يوجد اتصال لصوت القارئ — اضغط 🎙️ للمتابعة'),
            keepMistakeStop: !isTalqeen,
          );
        } else {
          _transitionReciteState(
            _ReciteEngineState.paused,
            statusMsg: isTalqeen
                ? 'تعذر تحميل صوت الشيخ — تحقق من الشبكة أو اضغط 🎙️ للتسميع'
                : 'تعذر تشغيل صوت التصحيح — اضغط 🎙️ للمحاولة مجدداً',
            keepMistakeStop: !isTalqeen,
          );
        }
      } else {
        if (!online) {
          _showNoInternetAudioMessage();
        } else {
          _showNoInternetAudioMessage(
            'تعذر تحميل صوت الآية الآن. تحقق من جودة الإنترنت وحاول مجدداً.',
          );
        }
      }
    }
  }

  Future<void> _toggleAyahPauseResume() async {
    if (_playingAyah == null) return;
    try {
      if (_isAyahPlaying) {
        await _ayahPlayer.pause();
        if (mounted) setState(() => _isAyahPlaying = false);
      } else {
        await _ayahPlayer.resume();
        if (mounted) setState(() => _isAyahPlaying = true);
      }
    } catch (_) {}
  }

  Future<void> _stepAyah(int delta) async {
    final cur = _playingAyah;
    if (cur == null) return;
    if (!_pageMemoryCache.containsKey(cur.page)) {
      await _ensurePageLoaded(cur.page);
    }
    final list = _pageMemoryCache[cur.page] ?? const <_QuranAyah>[];
    final idx = list.indexWhere((a) => a.key == cur.key);
    if (idx != -1) {
      final targetIdx = idx + delta;
      if (targetIdx >= 0 && targetIdx < list.length) {
        await _playAyah(list[targetIdx]);
        return;
      }
    }
    final nextPage = delta > 0 ? cur.page + 1 : cur.page - 1;
    if (nextPage < 1 || nextPage > _totalPages) {
      await _stopAyahPlayback();
      return;
    }
    await _ensurePageLoaded(nextPage);
    final nextList = _pageMemoryCache[nextPage] ?? const <_QuranAyah>[];
    if (nextList.isEmpty) {
      await _stopAyahPlayback();
      return;
    }
    _jumpToPage(nextPage);
    await _playAyah(delta > 0 ? nextList.first : nextList.last);
  }

  _QuranReciter _resolveAyahReciter({bool forRecite = true}) {
    if (forRecite) {
      for (final r in _reciters) {
        if (r.id == _reciteReplyReciterId && r.supportsAyah) return r;
      }
    }
    if (_currentReciter.supportsAyah) return _currentReciter;
    for (final r in _reciters) {
      if (r.id == 'ghamdi' && r.supportsAyah) return r;
    }
    for (final r in _reciters) {
      if (r.id == _lastAyahReciterId && r.supportsAyah) return r;
    }
    for (final r in _reciters) {
      if (r.id == 'husary_muallim') return r;
    }
    return _reciters.first;
  }

  Future<void> _handleAyahCompleted() async {
    if (_reciteCorrectionPlaying && _isReciteMode) {
      if (!mounted) return;
      final current = _reciteAyah;

      // وضع التلقين (المعلم): يكرر الشيخ الآية N مرات ثم يفتح الميكروفون للمستخدم
      if (_reciteScopeMode == _ReciteScopeMode.talqeen && !_talqeenAwaitingRepeat) {
        setState(() {
          _playingAyahKey = null;
          _playingAyah = null;
          _isAyahPlaying = false;
          _isAyahLoading = false;
        });

        if (_reciteUserPaused || current == null) {
          setState(() => _reciteCorrectionPlaying = false);
          return;
        }

        if (_talqeenRemainingRepeats > 1) {
          _talqeenRemainingRepeats--;
          final int mySession = _reciteSessionId;
          setState(() {
            _reciteStatusMsg =
                'إعادة الشيخ... (متبقٍ ${_toArabicDigits(_talqeenRemainingRepeats)})';
          });
          _talqeenPauseTimer?.cancel();
          _talqeenPauseTimer = Timer(const Duration(milliseconds: 550), () {
            if (!mounted ||
                mySession != _reciteSessionId ||
                !_isReciteMode ||
                _reciteUserPaused ||
                _reciteAyah == null) {
              return;
            }
            unawaited(_playAyah(_reciteAyah!, keepReciteMode: true));
          });
          return;
        }

        // انتهت تكرارات الشيخ لهذه الآية
        if (_reciteTalqeenListenOnly) {
          final int mySession = _reciteSessionId;
          setState(() {
            _reciteCorrectionPlaying = false;
            _reciteStatusMsg = 'ردّد الآية الآن... (انتقال تلقائي)';
          });
          _talqeenPauseTimer?.cancel();
          _talqeenPauseTimer = Timer(const Duration(milliseconds: 1800), () {
            if (!mounted ||
                mySession != _reciteSessionId ||
                !_isReciteMode ||
                _reciteUserPaused) {
              return;
            }
            unawaited(_advanceAfterTalqeenAyah(current));
          });
          return;
        }

        // افتح الميكروفون ليردد المستخدم الآية (عبر نفس جلسة البث المحلي إن كانت مفتوحة!)
        _talqeenAwaitingRepeat = true;
        _reciteMatchedCount = 0;
        _reciteMistakeWordIndex = null;
        _reciteRevealedIndices.clear();
        _reciteSlightDiffIndices.clear();
        _speechConsumedTokenCount = 0;
        _speechAyahBaseMatched = 0;
        if (OfflineQuranAsrService.instance.isStreamAlive && _reciteUseLocalAsr) {
          _localAsrActive = true;
          _transitionReciteState(
            _ReciteEngineState.listening,
            statusMsg: 'دورك الآن 🎙️ ردّد الآية',
          );
          return;
        }
        if (_reciteUseLocalAsr &&
            await OfflineQuranAsrService.instance.isModelDownloaded()) {
          _localAsrDownloaded = true;
          if (!mounted || !_isReciteMode || _reciteUserPaused) return;
          await _beginSpeechListen(isRestart: false);
          return;
        }
        final ready = await _ensureSpeechReady();
        if (!mounted || !_isReciteMode || _reciteUserPaused) return;
        if (ready) {
          await _beginSpeechListen(isRestart: false);
        } else {
          _transitionReciteState(
            _ReciteEngineState.paused,
            statusMsg: 'تعذر تشغيل الميكروفون — اضغط 🎙️ أو فعّل الاستماع فقط',
          );
        }
        return;
      }

      // تصحيح صوتي بعد خطأ في أوضاع التسميع الأخرى
      final bool autoResume =
          _reciteAutoResumeAfterCorrect && _isReciteMode && !_reciteUserPaused;
      setState(() {
        _playingAyahKey = null;
        _playingAyah = null;
        _isAyahPlaying = false;
        _isAyahLoading = false;
      });
      if (autoResume) {
        // عودة فورية لنفس جلسة الاستماع المحلية بلا إعادة تشغيل الميكروفون!
        if (OfflineQuranAsrService.instance.isStreamAlive && _reciteUseLocalAsr) {
          _localAsrActive = true;
          _speechConsumedTokenCount = 0;
          _speechAyahBaseMatched = _reciteMatchedCount;
          _transitionReciteState(
            _ReciteEngineState.listening,
            statusMsg: 'انتهى التصحيح — أكمل من مكانك 🎙️',
          );
          return;
        }
        _transitionReciteState(
          _ReciteEngineState.preparing,
          statusMsg: 'انتهى التصحيح — جاري متابعة الاستماع...',
        );
        if (_reciteUseLocalAsr &&
            await OfflineQuranAsrService.instance.isModelDownloaded()) {
          if (!mounted || !_isReciteMode || _reciteUserPaused) return;
          await _beginSpeechListen(isRestart: true);
        } else {
          _scheduleAutoRestartListen(delayMs: 360);
        }
      } else {
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'انتهى التصحيح — اضغط 🎙️ لإعادة التسميع',
          keepMistakeStop: true,
        );
      }
      return;
    }
    final cur = _playingAyah;
    if (cur == null || !mounted) return;
    await _stepAyah(1);
  }

  Future<void> _advanceAfterTalqeenAyah(_QuranAyah completed) async {
    _reciteCompletedKeys.add(completed.key);
    if (!_pageMemoryCache.containsKey(completed.page)) {
      await _ensurePageLoaded(completed.page);
    }
    if (!mounted || !_isReciteMode || _reciteUserPaused) return;
    final pageList = _pageMemoryCache[completed.page] ?? const <_QuranAyah>[];
    final idx = pageList.indexWhere((a) => a.key == completed.key);
    if (idx != -1 && idx + 1 < pageList.length) {
      await _startRecitingFromAyah(
        pageList[idx + 1],
        resetProgress: true,
        autoStartListen: true,
        keepCompletedSet: true,
      );
      return;
    }
    final nextPage = completed.page + 1;
    if (nextPage <= _totalPages) {
      await _ensurePageLoaded(nextPage);
      final nextList = _pageMemoryCache[nextPage] ?? const <_QuranAyah>[];
      if (nextList.isNotEmpty && mounted && _isReciteMode && !_reciteUserPaused) {
        _jumpToPage(nextPage);
        await _startRecitingFromAyah(
          nextList.first,
          resetProgress: true,
          autoStartListen: true,
          keepCompletedSet: true,
        );
        return;
      }
    }
    _transitionReciteState(
      _ReciteEngineState.paused,
      statusMsg: 'أتممت التلقين بنجاح ✓',
    );
  }

  // ===== التسميع والتلقين والتصحيح الصوتي المتواصل =====

  Future<void> _persistRecitePrefs() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    await prefs.setInt(_prefReciteScope, _reciteScopeMode.index);
    await prefs.setInt(_prefReciteHideMode, _reciteHideMode.index);
    await prefs.setBool(_prefReciteAutoCorrect, _reciteAutoCorrectOnMistake);
    await prefs.setBool(_prefReciteAutoResume, _reciteAutoResumeAfterCorrect);
    await prefs.setBool(_prefReciteAutoRestart, _reciteAutoRestart);
    await prefs.setBool(_prefReciteHintFirstLetter, _reciteHintFirstLetter);
    await prefs.setString(_prefAyahFallbackReciterId, _lastAyahReciterId);
    await prefs.setInt(_prefReciteTalqeenRepeats, _reciteTalqeenRepeats);
    await prefs.setBool(_prefReciteTalqeenListenOnly, _reciteTalqeenListenOnly);
    await prefs.setDouble(_prefReciteAudioRate, _reciteAudioRate);
    await prefs.setBool(_prefRecitePreferOffline, _recitePreferOffline);
    await prefs.setBool(_prefReciteFullAyahOnMistake, _reciteFullAyahOnMistake);
    await prefs.setBool(_prefReciteUseLocalAsr, _reciteUseLocalAsr);
    await prefs.setBool(_prefReciteLocalAsrUserDisabled, _localAsrUserDisabled);
    await prefs.setString(_prefReciteReplyReciterId, _reciteReplyReciterId);
    await prefs.setInt(_prefReciteTotalPoints, _reciteTotalPoints);
    await prefs.setBool(_prefReciteVibrateOnMistake, _reciteVibrateOnMistake);
    await prefs.setBool(_prefReciteSilentCorrection, _reciteSilentCorrection);
  }

  void _saveReciteResumeSpot(_QuranAyah ayah) {
    _reciteLastPage = ayah.page;
    _reciteLastAyahKey = ayah.key;
    _reciteLastSurahNum = ayah.surahNumber;
    _reciteLastAyahNum = ayah.numberInSurah;
    final prefs = _prefs;
    if (prefs != null) {
      unawaited(prefs.setInt(_prefReciteLastPage, ayah.page));
      unawaited(prefs.setString(_prefReciteLastAyahKey, ayah.key));
      unawaited(prefs.setInt(_prefReciteLastSurahNum, ayah.surahNumber));
      unawaited(prefs.setInt(_prefReciteLastAyahNum, ayah.numberInSurah));
    }
  }

  void _awardAyahPoint(_QuranAyah ayah) {
    if (_reciteAwardedKeys.contains(ayah.key)) return;
    _reciteAwardedKeys.add(ayah.key);
    final int earned = math.max(2, 10 - _reciteAyahMistakes * 3);
    _reciteAyahMistakes = 0;
    _reciteTotalPoints += earned;
    _reciteSessionEarnedPoints += earned;
    _pointPopSeq++;
    _pointPopText = '⭐ +${_toArabicDigits(earned)}';
    final prefs = _prefs;
    if (prefs != null) {
      unawaited(prefs.setInt(_prefReciteTotalPoints, _reciteTotalPoints));
    }
  }

  Future<void> _refreshLocalAsrAvailability() async {
    bool ready = false;
    try {
      ready = await OfflineQuranAsrService.instance.isModelDownloaded();
    } catch (_) {
      ready = false;
    }
    if (!mounted) return;
    if (ready) {
      final verify = await OfflineQuranAsrService.instance.verifyEngineHealth();
      if (!mounted) return;
      // بمجرد ثبوت سلامة الحزمة: فعّلها تلقائياً بنت وبدون نت ما لم يوقفها المستخدم يدوياً من الإعدادات!
      final bool autoEnable = verify.ok && !_localAsrUserDisabled;
      if (autoEnable && !_reciteUseLocalAsr) {
        _reciteUseLocalAsr = true;
        unawaited(_prefs?.setBool(_prefReciteUseLocalAsr, true));
      }
      setState(() {
        _localAsrDownloaded = verify.ok;
        if (autoEnable) _reciteUseLocalAsr = true;
        _localAsrStatusMsg = verify.summary;
      });
    } else {
      setState(() {
        _localAsrDownloaded = false;
        _localAsrStatusMsg = null;
      });
    }
  }

  Future<void> _startLocalAsrDownload(
    void Function(VoidCallback) setSheetState,
  ) async {
    if (_localAsrDownloading) return;
    void syncUi(VoidCallback fn) {
      if (mounted) {
        setState(fn);
      }
      try {
        setSheetState(() {});
      } catch (_) {}
    }

    syncUi(() {
      _localAsrDownloading = true;
      _localAsrDownloadProgress = 0.0;
      _localAsrReceivedBytes = 0;
      _localAsrTotalBytes = OfflineQuranAsrService.totalModelBytes;
      _localAsrStatusMsg = 'جاري الاتصال لتحميل النموذج القرآني...';
    });

    bool ok = false;
    try {
      ok = await OfflineQuranAsrService.instance.downloadModel(
        onProgress: (p) {
          syncUi(() {
            _localAsrDownloadProgress = p.progress;
            _localAsrReceivedBytes = p.receivedBytes;
            _localAsrTotalBytes = p.totalBytes;
            _localAsrStatusMsg = p.statusLabel;
          });
        },
        onError: (msg) {
          syncUi(() {
            _localAsrStatusMsg = msg;
          });
        },
      );
    } catch (_) {
      ok = false;
      syncUi(() {
        _localAsrStatusMsg = 'تعذر إكمال التحميل — تأكد من الإنترنت وحاول مجدداً';
      });
    }
    String verifiedMsg = 'تم التفعيل بنجاح — يعمل الآن بدون نت ✓';
    if (ok) {
      syncUi(() {
        _localAsrStatusMsg = 'جاري فحص سلامة الحزمة وتشغيل المحرك...';
      });
      final verify = await OfflineQuranAsrService.instance.verifyEngineHealth();
      if (!verify.ok) {
        ok = false;
        verifiedMsg = verify.summary;
      } else {
        verifiedMsg = verify.summary;
      }
    }
    syncUi(() {
      _localAsrDownloading = false;
      if (ok) {
        _localAsrDownloaded = true;
        _localAsrUserDisabled = false;
        _reciteUseLocalAsr = true;
        _localAsrDownloadProgress = 1.0;
        _localAsrStatusMsg = verifiedMsg;
      } else {
        _localAsrDownloaded = false;
        _localAsrStatusMsg = verifiedMsg;
      }
    });
    if (ok) {
      unawaited(_persistRecitePrefs());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF0F766E),
            content: Text(
              verifiedMsg,
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                color: Colors.white,
                fontSize: 13,
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _confirmDeleteLocalAsr(
    BuildContext ctx,
    void Function(VoidCallback) setSheetState,
  ) async {
    final confirmed = await showDialog<bool>(
      context: ctx,
      builder: (dCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف نموذج التسميع بدون نت؟'),
          content: Text(
            'سيتم تحرير ~${_toArabicDigits(OfflineQuranAsrService.totalModelMb.round())} ميجابايت من مساحة الهاتف، وسيستمر التسميع بالوضع القياسي عبر الإنترنت. يمكنك إعادة تحميله متى شئت.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dCtx, false),
              child: const Text('إلغاء'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dCtx, true),
              child: const Text(
                'حذف',
                style: TextStyle(color: Colors.redAccent),
              ),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    await OfflineQuranAsrService.instance.deleteModel();
    if (!mounted) return;
    setState(() {
      _localAsrDownloaded = false;
      _localAsrActive = false;
      _localAsrDownloadProgress = 0.0;
      _localAsrReceivedBytes = 0;
      _localAsrStatusMsg = null;
    });
    try {
      setSheetState(() {});
    } catch (_) {}
  }

  void _cancelReciteRestartTimer() {
    _reciteRestartTimer?.cancel();
    _reciteRestartTimer = null;
  }

  void _cancelTalqeenPauseTimer() {
    _talqeenPauseTimer?.cancel();
    _talqeenPauseTimer = null;
  }

  void _prefetchNextPageIfNeeded(_QuranAyah ayah) {
    final pageList = _pageMemoryCache[ayah.page];
    if (pageList == null || pageList.isEmpty) return;
    final idx = pageList.indexWhere((a) => a.key == ayah.key);
    if (idx != -1 && pageList.length - idx <= 6 && ayah.page + 1 <= _totalPages) {
      if (!_pageMemoryCache.containsKey(ayah.page + 1)) {
        unawaited(_ensurePageLoaded(ayah.page + 1));
      }
    }
  }

  _QuranAyah? _findNextAyahInCache(_QuranAyah current) {
    final pageList = _pageMemoryCache[current.page];
    if (pageList != null) {
      final idx = pageList.indexWhere((a) => a.key == current.key);
      if (idx != -1 && idx + 1 < pageList.length) {
        return pageList[idx + 1];
      }
    }
    final nextPage = current.page + 1;
    if (nextPage <= _totalPages) {
      final nextList = _pageMemoryCache[nextPage];
      if (nextList != null && nextList.isNotEmpty) {
        return nextList.first;
      }
    }
    return null;
  }

  /// دالة انتقال مركزية وحيدة لقفل الحالة (Single State Machine)
  /// تضبط جميع المؤشرات وبوابة كتم الصوت وتجميد عداد الأخطاء في مكان واحد.
  void _transitionReciteState(
    _ReciteEngineState next, {
    String? statusMsg,
    bool keepMistakeStop = false,
  }) {
    final prev = _reciteEngineState;
    _reciteEngineState = next;

    if (next != _ReciteEngineState.listening) {
      _cancelReciteRestartTimer();
      // تجميد عداد الأخطاء فوراً خارج وضع الاستماع الفعلي
      _reciteMistakeStreak = 0;
    }
    if (next == _ReciteEngineState.idle ||
        next == _ReciteEngineState.paused ||
        next == _ReciteEngineState.listening) {
      _cancelTalqeenPauseTimer();
      _correctionClipTimer?.cancel();
    }

    // بوابة كتم/استئناف فورية لنفس جلسة الميكروفون المحلية (صفر إطفاء/إعادة تشغيل!)
    if (OfflineQuranAsrService.instance.isStreamAlive) {
      if (next == _ReciteEngineState.listening) {
        final int graceMs =
            (prev == _ReciteEngineState.talqeenPlaying ||
                    prev == _ReciteEngineState.correctingMistake)
                ? 320
                : 120;
        OfflineQuranAsrService.instance.setCaptureMuted(
          false,
          unmuteGraceMs: graceMs,
        );
        _reciteMistakeFreezeUntil =
            DateTime.now().add(Duration(milliseconds: graceMs + 180));
        _localAsrActive = true;
      } else {
        OfflineQuranAsrService.instance.setCaptureMuted(true);
      }
    } else if (next == _ReciteEngineState.listening &&
        (prev == _ReciteEngineState.talqeenPlaying ||
            prev == _ReciteEngineState.correctingMistake)) {
      // تجميد قصير جداً بعد انتهاء صوت الشيخ حتى لا يسبب صدى السماعة خطأً وهمياً في أول كلمة
      _reciteMistakeFreezeUntil =
          DateTime.now().add(const Duration(milliseconds: 280));
    }

    final bool activeMode = next != _ReciteEngineState.idle;
    final bool keepAwake = next == _ReciteEngineState.preparing ||
        next == _ReciteEngineState.listening ||
        next == _ReciteEngineState.talqeenPlaying ||
        next == _ReciteEngineState.correctingMistake;
    _setKeepScreenOn(keepAwake);
    final bool listening = next == _ReciteEngineState.listening;
    final bool playingAudio = next == _ReciteEngineState.talqeenPlaying ||
        next == _ReciteEngineState.correctingMistake;
    final bool paused = next == _ReciteEngineState.paused;
    final bool mistakeFlag =
        next == _ReciteEngineState.correctingMistake || keepMistakeStop;

    void applyFlags() {
      _isReciteMode = activeMode;
      _isReciteListening = listening;
      _reciteCorrectionPlaying = playingAudio;
      _reciteUserPaused = paused;
      _reciteMistakeStop = mistakeFlag;
      if (statusMsg != null) {
        _reciteStatusMsg = statusMsg;
      }
    }

    if (mounted) {
      setState(applyFlags);
    } else {
      applyFlags();
    }
  }

  void _onLocalAsrTranscript(String text, bool isFinal) {
    if (!mounted || _reciteEngineState != _ReciteEngineState.listening) return;
    try {
      _processReciteTranscript(
        text,
        isFinal: isFinal,
        fromLocalAsr: true,
        sessionId: _reciteSessionId,
      );
    } catch (_) {}
  }

  void _onLocalAsrError(String errMsg) {
    if (!mounted || _reciteEngineState != _ReciteEngineState.listening) return;
    final bool shouldFallback = errMsg.contains('توقف') ||
        errMsg.contains('تعذر') ||
        errMsg.contains('غير متاح');
    if (shouldFallback && _localAsrActive) {
      _localAsrActive = false;
      setState(() {
        _reciteStatusMsg = errMsg;
      });
      if (_reciteAutoRestart &&
          !_reciteUserPaused &&
          !_reciteMistakeStop &&
          !_reciteCorrectionPlaying) {
        _scheduleAutoRestartListen(delayMs: 360, statusHint: errMsg);
      }
      return;
    }
    setState(() {
      _reciteStatusMsg = errMsg;
    });
  }

  void _scheduleAutoRestartListen({int delayMs = 240, String? statusHint}) {
    final bool isActiveEngine =
        _reciteEngineState == _ReciteEngineState.listening ||
        _reciteEngineState == _ReciteEngineState.preparing;
    if (!mounted ||
        !_wasTabTickerActive ||
        !_isAppForeground ||
        !_isReciteMode ||
        _localAsrActive ||
        !isActiveEngine ||
        _reciteUserPaused ||
        _reciteMistakeStop ||
        _reciteCorrectionPlaying ||
        !_reciteAutoRestart ||
        _reciteAyah == null ||
        (_reciteScopeMode == _ReciteScopeMode.talqeen && !_talqeenAwaitingRepeat)) {
      return;
    }
    if (_reciteRestartAttempts >= 30) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'توقف الميكروفون بعد صمت طويل — اضغط 🎙️ للمتابعة',
      );
      return;
    }
    _cancelReciteRestartTimer();
    final int expectedSession = _reciteSessionId;
    if (statusHint != null && mounted) {
      setState(() => _reciteStatusMsg = statusHint);
    }
    _reciteRestartTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted ||
          !_wasTabTickerActive ||
          !_isAppForeground ||
          expectedSession != _reciteSessionId ||
          !_isReciteMode ||
          _localAsrActive ||
          _reciteUserPaused ||
          _reciteMistakeStop ||
          _reciteCorrectionPlaying ||
          _reciteAyah == null) {
        return;
      }
      _reciteRestartAttempts++;
      unawaited(_beginSpeechListen(isRestart: true));
    });
  }

  String _maskWordForRecite(String token) {
    if (!_reciteHintFirstLetter) return '••••';
    final trimmed = token.trim();
    if (trimmed.isEmpty) return '••';
    final match = RegExp(r'[ء-يٱ]').firstMatch(trimmed);
    final first = match?.group(0) ?? String.fromCharCode(trimmed.runes.first);
    return '$first•••';
  }

  bool _shouldMaskWord({
    required _QuranAyah ayah,
    required int wordIdx,
    required int totalWords,
    required bool isActiveAyah,
    required int ayahIndexOnPage,
    required int pageAyahCount,
  }) {
    if (_reciteScopeMode == _ReciteScopeMode.guidedFollow) return false;
    if (_reciteHideMode == _ReciteHideMode.none) return false;
    if (_reciteCompletedKeys.contains(ayah.key) && !isActiveAyah) return false;
    if (isActiveAyah && _reciteRevealedIndices.contains(wordIdx)) return false;

    switch (_reciteHideMode) {
      case _ReciteHideMode.none:
        return false;
      case _ReciteHideMode.firstWordOnly:
        return wordIdx >= 1;
      case _ReciteHideMode.firstTwoWords:
        return wordIdx >= 2;
      case _ReciteHideMode.halfAyah:
        final int visibleCount = (totalWords + 1) ~/ 2;
        return wordIdx >= visibleCount;
      case _ReciteHideMode.currentAyah:
        return isActiveAyah;
      case _ReciteHideMode.halfPage:
        if (isActiveAyah) return true;
        final int halfPageIdx = (pageAyahCount / 2).floor();
        return ayahIndexOnPage >= halfPageIdx;
      case _ReciteHideMode.fullPage:
        return true;
    }
  }

  void _revealNextHintWord() {
    final ayah = _reciteAyah;
    if (ayah == null) return;
    if (_reciteScopeMode == _ReciteScopeMode.guidedFollow ||
        _reciteHideMode == _ReciteHideMode.none) {
      setState(() => _reciteStatusMsg = 'النص ظاهر بالكامل حالياً');
      return;
    }

    final pageList = _pageMemoryCache[ayah.page] ?? const <_QuranAyah>[];
    final int ayahIdxOnPage = pageList.indexWhere((a) => a.key == ayah.key);
    final int totalWords = _reciteExpectedWords.length;

    int? targetIdx;
    // ابحث عن أول كلمة مخفية فعلياً بدايةً من موضع القراءة الحالي
    for (int i = _reciteMatchedCount; i < totalWords; i++) {
      final stillHidden = _shouldMaskWord(
        ayah: ayah,
        wordIdx: i,
        totalWords: totalWords,
        isActiveAyah: true,
        ayahIndexOnPage: ayahIdxOnPage < 0 ? 0 : ayahIdxOnPage,
        pageAyahCount: pageList.length,
      );
      if (stillHidden) {
        targetIdx = i;
        break;
      }
    }
    // احتياطياً ابحث من بداية الآية
    if (targetIdx == null) {
      for (int i = 0; i < totalWords; i++) {
        final stillHidden = _shouldMaskWord(
          ayah: ayah,
          wordIdx: i,
          totalWords: totalWords,
          isActiveAyah: true,
          ayahIndexOnPage: ayahIdxOnPage < 0 ? 0 : ayahIdxOnPage,
          pageAyahCount: pageList.length,
        );
        if (stillHidden) {
          targetIdx = i;
          break;
        }
      }
    }

    if (targetIdx == null) {
      setState(() => _reciteStatusMsg = 'كل كلمات الآية ظاهرة الآن ✓');
      return;
    }

    HapticFeedback.selectionClick();
    final revealedWord = _reciteExpectedWords[targetIdx];
    setState(() {
      _reciteRevealedIndices.add(targetIdx!);
      _reciteSessionHints++;
      _reciteStatusMsg = 'تلميح: «$revealedWord»';
    });
  }

  List<_SurahInfo> _surahsOnPage(int page, List<_QuranAyah>? ayahs) {
    if (ayahs == null || ayahs.isEmpty) {
      return <_SurahInfo>[_surahForPage(page, ayahs)];
    }
    final seen = <int>{};
    final out = <_SurahInfo>[];
    for (final a in ayahs) {
      if (seen.add(a.surahNumber)) {
        out.add(_surahByNumber(a.surahNumber));
      }
    }
    return out.isEmpty ? <_SurahInfo>[_surahForPage(page, ayahs)] : out;
  }

  _QuranAyah? _firstAyahOfSurahOnPage(List<_QuranAyah>? ayahs, int surahNum) {
    if (ayahs == null || ayahs.isEmpty) return null;
    for (final a in ayahs) {
      if (a.surahNumber == surahNum) return a;
    }
    return ayahs.first;
  }

  List<String> _extractReciteWords(_QuranAyah ayah) {
    final rawTokens = _cleanAyahText(ayah)
        .split(RegExp(r'\s+'))
        .where((t) => t.trim().isNotEmpty)
        .toList();
    return rawTokens
        .where((t) => _normalizeQuranWordForms(t).isNotEmpty)
        .toList(growable: false);
  }

  Future<bool> _ensureSpeechReady() async {
    if (_speechInitialized && _speech.isAvailable) return true;
    try {
      final ok = await _speech.initialize(
        onStatus: (status) {
          if (!mounted || !_wasTabTickerActive || !_isAppForeground) {
            if (status == 'listening') {
              unawaited(_speech.cancel().catchError((_) {}));
            }
            return;
          }
          if (!_isReciteMode || _reciteUserPaused) return;
          if (status == 'listening') {
            _speechIsTransitioning = false;
            _lastListenStartedAt = DateTime.now();
            if (_reciteEngineState == _ReciteEngineState.preparing) {
              _transitionReciteState(
                _ReciteEngineState.listening,
                statusMsg: _reciteScopeMode == _ReciteScopeMode.talqeen
                    ? 'دورك الآن 🎙️ ردّد الآية'
                    : 'يستمع الآن... اقرأ براحتك',
              );
            } else if (!_isReciteListening && mounted) {
              setState(() => _isReciteListening = true);
            }
            return;
          }
          if (status == 'done' || status == 'notListening') {
            if (_speechIsTransitioning) return;
            final startedAt = _lastListenStartedAt;
            if (status == 'notListening' &&
                startedAt != null &&
                DateTime.now().difference(startedAt).inMilliseconds < 650) {
              return;
            }
            final bool shouldKeepGoing = _reciteAutoRestart &&
                !_reciteUserPaused &&
                !_reciteMistakeStop &&
                !_reciteCorrectionPlaying &&
                _reciteAyah != null &&
                (_reciteScopeMode != _ReciteScopeMode.talqeen ||
                    _talqeenAwaitingRepeat);
            if (shouldKeepGoing) {
              _scheduleAutoRestartListen(
                delayMs: 220,
                statusHint: 'يستمع... أكمل القراءة',
              );
            } else if (_isReciteListening) {
              _transitionReciteState(_ReciteEngineState.paused);
            }
          }
        },
        onError: (SpeechRecognitionError err) {
          try {
          if (!mounted || !_wasTabTickerActive || !_isAppForeground) {
            unawaited(_speech.cancel().catchError((_) {}));
            return;
          }
          if (!_isReciteMode || _reciteUserPaused) return;
          final msg = err.errorMsg.toLowerCase();
          final bool isFatalPermission = msg.contains('permission');
          final bool isNetworkErr = msg.contains('network');
          final bool isLanguageErr = msg.contains('language') ||
              msg.contains('locale') ||
              msg.contains('not_available');
          final bool isRecoverable = msg.contains('no_match') ||
              msg.contains('speech_timeout') ||
              msg.contains('timeout') ||
              msg.contains('busy') ||
              msg.contains('client') ||
              msg.contains('recognizer') ||
              msg.contains('audio');

          // إذا رفض الجهاز localeId محدد (شائع في بعض هواتف Samsung)، انتقل تلقائياً للغة النظام
          if (isLanguageErr && !_speechUseSystemLocale) {
            _speechUseSystemLocale = true;
            _scheduleAutoRestartListen(
              delayMs: 420,
              statusHint: 'جاري تشغيل الميكروفون بالوضع التلقائي...',
            );
            return;
          }

          // تبديل ذكي آمن بين الإنترنت وبدون نت (بحد أقصى محاولة واحدة لكل اتجاه لمنع أي حلقة أو خروج)
          if (isNetworkErr && !_recitePreferOffline && !_speechTriedOfflineFallback) {
            _speechTriedOfflineFallback = true;
            _recitePreferOffline = true;
            _scheduleAutoRestartListen(
              delayMs: 360,
              statusHint: 'لا يوجد إنترنت — جاري تجربة الاستماع المحلي...',
            );
            return;
          }
          if ((isNetworkErr || msg.contains('unavailable')) &&
              _recitePreferOffline &&
              _speechNetworkRetryCount < 1) {
            _speechNetworkRetryCount++;
            _recitePreferOffline = false;
            _scheduleAutoRestartListen(
              delayMs: 420,
              statusHint: 'جاري الاستماع بالوضع التلقائي...',
            );
            return;
          }

          if (isRecoverable &&
              !_speechIsTransitioning &&
              _reciteAutoRestart &&
              !_reciteUserPaused &&
              !_reciteMistakeStop &&
              !_reciteCorrectionPlaying) {
            final bool isSilentRestart =
                msg.contains('no_match') || msg.contains('speech_timeout');
            final int waitMs =
                msg.contains('busy') ? 850 : (isSilentRestart ? 240 : 420);
            _scheduleAutoRestartListen(
              delayMs: waitMs,
              statusHint: isSilentRestart ? null : 'يستمع... اقرأ بهدوء',
            );
            return;
          }

          String friendly;
          if (isFatalPermission) {
            friendly = 'يرجى السماح بصلاحية الميكروفون للتسميع';
          } else if (isLanguageErr || msg.contains('recognizer')) {
            friendly =
                'تحقق من تحديث خدمات Google الصوتية وتثبيت حزمة اللغة العربية على الجهاز';
          } else if (isNetworkErr) {
            friendly =
                'يلزم اتصال إنترنت أو حزمة لغة عربية مثبتة للاستماع على هذا الجهاز';
          } else {
            friendly = 'توقف الميكروفون مؤقتاً — اضغط 🎙️ للاستمرار';
          }
          _speechIsTransitioning = false;
          _cancelReciteRestartTimer();
          if (isFatalPermission) {
            _transitionReciteState(
              _ReciteEngineState.paused,
              statusMsg: friendly,
            );
          } else {
            _transitionReciteState(
              _ReciteEngineState.paused,
              statusMsg: (!_reciteMistakeStop && !_reciteCorrectionPlaying)
                  ? friendly
                  : null,
              keepMistakeStop: _reciteMistakeStop,
            );
          }
          } catch (_) {
            _speechIsTransitioning = false;
          }
        },
      );
      _speechInitialized = ok;
      if (ok) {
        try {
          final locales = await _speech.locales();
          final arSa = locales.where(
            (l) => l.localeId.toLowerCase().replaceAll('-', '_') == 'ar_sa',
          );
          final anyAr = locales.where(
            (l) => l.localeId.toLowerCase().startsWith('ar'),
          );
          if (arSa.isNotEmpty) {
            _speechLocaleId = arSa.first.localeId;
            _speechUseSystemLocale = false;
          } else if (anyAr.isNotEmpty) {
            _speechLocaleId = anyAr.first.localeId;
            _speechUseSystemLocale = false;
          } else {
            // لا توجد عربية صريحة في locales() — اترك الخيار التلقائي عند الحاجة مع تجربة ar_SA أولاً
            _speechLocaleId = 'ar_SA';
          }
        } catch (_) {
          _speechLocaleId = 'ar_SA';
        }
      }
      return ok;
    } catch (_) {
      return false;
    }
  }

  Future<void> _startRecitingFromAyah(
    _QuranAyah ayah, {
    bool resetProgress = true,
    bool autoStartListen = true,
    bool keepCompletedSet = false,
    int startWordIdx = 0,
    bool skipOfflineCheck = false,
  }) async {
    _cancelReciteRestartTimer();
    _cancelTalqeenPauseTimer();
    final int mySession = ++_reciteSessionId;

    await _stopAyahPlayback(updateUi: false);
    if (_playingSurahNumber != null) {
      await _stopSurahPlayback();
    }

    final words = _extractReciteWords(ayah);
    if (words.isEmpty) return;

    if (!mounted || mySession != _reciteSessionId) return;
    if (ayah.page != _currentPage) {
      _jumpToPage(ayah.page);
    }
    _prefetchNextPageIfNeeded(ayah);
    _saveReciteResumeSpot(ayah);

    final bool isTalqeenMode = _reciteScopeMode == _ReciteScopeMode.talqeen;

    setState(() {
      _isReciteMode = true;
      _reciteAyah = ayah;
      _reciteExpectedWords = words;
      if (resetProgress) {
        final int clampedStart = startWordIdx.clamp(0, words.length - 1);
        _reciteMatchedCount = clampedStart;
        _reciteRevealedIndices.clear();
        _reciteSlightDiffIndices.clear();
        _speechConsumedTokenCount = 0;
        _speechAyahBaseMatched = clampedStart;
        _utteranceAnchorAyahKey = ayah.key;
        _utteranceAnchorWordIdx = clampedStart;
        _reciteLastHeardWords = '';
        _reciteAyahMistakes = 0;
        if (!keepCompletedSet) {
          _reciteCompletedKeys.clear();
          _reciteAwardedKeys.clear();
          _reciteSessionEarnedPoints = 0;
          _reciteSessionMistakes = 0;
          _reciteSessionHints = 0;
        }
      }
      _reciteMistakeWordIndex = null;
      _reciteMistakeStop = false;
      _talqeenAwaitingRepeat = false;
      _talqeenRemainingRepeats = isTalqeenMode ? _reciteTalqeenRepeats : 0;
      _reciteRestartAttempts = 0;
      _selectedAyah = null;
    });

    if (!autoStartListen) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'جاهز — اضغط 🎙️ لبدء التسميع',
      );
    } else if (isTalqeenMode) {
      final recName = _resolveAyahReciter().name;
      _transitionReciteState(
        _ReciteEngineState.talqeenPlaying,
        statusMsg:
            'استمع للتلقين ($recName • ${_toArabicDigits(_reciteTalqeenRepeats)}×)',
      );
    } else {
      _transitionReciteState(
        _ReciteEngineState.preparing,
        statusMsg: 'جاري تجهيز الميكروفون...',
      );
    }

    if (!autoStartListen) {
      if (OfflineQuranAsrService.instance.isStreamAlive) {
        OfflineQuranAsrService.instance.setCaptureMuted(true);
      }
      return;
    }

    if (isTalqeenMode) {
      // في التلقين مع البث المحلي: اكتم البوابة فقط دون إغلاق جلسة الميكروفون!
      if (OfflineQuranAsrService.instance.isStreamAlive) {
        _transitionReciteState(
          _ReciteEngineState.talqeenPlaying,
          statusMsg:
              'استمع للتلقين (${_resolveAyahReciter().name} • ${_toArabicDigits(_reciteTalqeenRepeats)}×)',
        );
      } else {
        _localAsrActive = false;
        _transitionReciteState(
          _ReciteEngineState.talqeenPlaying,
          statusMsg:
              'استمع للتلقين (${_resolveAyahReciter().name} • ${_toArabicDigits(_reciteTalqeenRepeats)}×)',
        );
        try {
          await _speech.stop();
        } catch (_) {}
      }
      if (!mounted || !_isReciteMode || mySession != _reciteSessionId) return;
      await _playAyah(ayah, keepReciteMode: true);
      return;
    }

    // إذا كان النموذج القرآني المحلي محمّلاً ولم يوقفه المستخدم يدوياً، اعتمد عليه دائماً (بنت وبدون نت)!
    final bool localReady =
        !_localAsrUserDisabled &&
        _reciteUseLocalAsr &&
        await OfflineQuranAsrService.instance.isModelDownloaded();
    if (!mounted || !_isReciteMode || mySession != _reciteSessionId) return;
    if (localReady) {
      _localAsrDownloaded = true;
      await _beginSpeechListen(isRestart: false);
      return;
    }

    // نبدأ الميكروفون مباشرة بدون تأخير DNS قد يعطّل أول كلمة!
    // إذا لم يتوفر اتصال أو حزمة عربية يظهر التنبيه فوراً من onError.
    final ready = await _ensureSpeechReady();
    if (!mounted || !_wasTabTickerActive || !_isAppForeground || !_isReciteMode || mySession != _reciteSessionId) return;
    if (!ready) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'تعذر تشغيل الميكروفون — تأكد من منح إذن الصوت',
      );
      return;
    }

    await _beginSpeechListen(isRestart: false);
  }

  Future<void> _beginSpeechListen({bool isRestart = false}) async {
    if (!mounted ||
        !_wasTabTickerActive ||
        !_isAppForeground ||
        !_isReciteMode ||
        _reciteAyah == null) {
      return;
    }
    _cancelReciteRestartTimer();
    _speechIsTransitioning = true;
    final int mySession = ++_reciteSessionId;

    // 1) المسار الأسرع والأكثر استقراراً: إعادة فتح بوابة نفس جلسة البث المحلي بدون إغلاق الميكروفون!
    final bool canUseLocal =
        !_localAsrUserDisabled &&
        _reciteUseLocalAsr &&
        await OfflineQuranAsrService.instance.isModelDownloaded();
    if (!mounted || !_isReciteMode || mySession != _reciteSessionId) {
      _speechIsTransitioning = false;
      return;
    }

    if (canUseLocal && OfflineQuranAsrService.instance.isStreamAlive) {
      _localAsrDownloaded = true;
      _localAsrActive = true;
      _speechConsumedTokenCount = 0;
      _speechAyahBaseMatched = _reciteMatchedCount;
      if (!isRestart) {
        _reciteMistakeWordIndex = null;
        _reciteRestartAttempts = 0;
      }
      OfflineQuranAsrService.instance.updateCallbacks(
        onResult: _onLocalAsrTranscript,
        onError: _onLocalAsrError,
      );
      _speechIsTransitioning = false;
      _transitionReciteState(
        _ReciteEngineState.listening,
        statusMsg: _reciteScopeMode == _ReciteScopeMode.talqeen
            ? 'دورك الآن 🎙️ (بدون نت) ردّد الآية'
            : 'يستمع بالمحرك القرآني 🎙️ اقرأ براحتك',
      );
      return;
    }

    // 2) إيقاف أي جلسة احتياطية سابقة قبل فتح جلسة جديدة
    try {
      if (_speech.isListening) {
        await _speech.stop();
        await Future<void>.delayed(const Duration(milliseconds: 140));
      }
    } catch (_) {}

    if (!mounted || !_isReciteMode || mySession != _reciteSessionId) {
      _speechIsTransitioning = false;
      return;
    }

    if (canUseLocal) {
      _localAsrDownloaded = true;
      _localAsrActive = true;
      _speechConsumedTokenCount = 0;
      _speechAyahBaseMatched = _reciteMatchedCount;
      if (!isRestart) {
        _reciteMistakeWordIndex = null;
        _reciteRestartAttempts = 0;
      }
      _transitionReciteState(
        _ReciteEngineState.preparing,
        statusMsg: 'جاري تجهيز المحرك القرآني بدون نت...',
      );

      bool started = false;
      try {
        started = await OfflineQuranAsrService.instance.startListening(
          onResult: _onLocalAsrTranscript,
          onError: _onLocalAsrError,
        );
      } catch (_) {
        started = false;
      }

      _speechIsTransitioning = false;
      if (!mounted || mySession != _reciteSessionId) return;
      if (started) {
        _transitionReciteState(
          _ReciteEngineState.listening,
          statusMsg: _reciteScopeMode == _ReciteScopeMode.talqeen
              ? 'دورك الآن 🎙️ (بدون نت) ردّد الآية'
              : 'يستمع بالمحرك القرآني 🎙️ اقرأ براحتك',
        );
        return;
      }
      // احتياطي تلقائي صامت إلى speech_to_text عند تعذر المحرك المحلي
      _localAsrActive = false;
      final fallbackReady = await _ensureSpeechReady();
      if (!mounted || !_isReciteMode || mySession != _reciteSessionId) return;
      if (!fallbackReady) {
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'تعذر تشغيل الميكروفون — تأكد من منح إذن الصوت',
        );
        return;
      }
    } else {
      _localAsrActive = false;
    }

    _speechConsumedTokenCount = 0;
    _speechAyahBaseMatched = _reciteMatchedCount;
    if (!isRestart) {
      _reciteMistakeWordIndex = null;
      _reciteRestartAttempts = 0;
      _speechTriedOfflineFallback = false;
      _speechNetworkRetryCount = 0;
      _reciteLastHeardWords = '';
    }
    if (!_speechInitialized || !_speech.isAvailable) {
      final readyNow = await _ensureSpeechReady();
      if (!mounted || !_isReciteMode || mySession != _reciteSessionId) {
        _speechIsTransitioning = false;
        return;
      }
      if (!readyNow) {
        _speechIsTransitioning = false;
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'تعذر تشغيل الميكروفون — تأكد من منح إذن الصوت',
        );
        return;
      }
    }
    final String listeningLabel = isRestart
        ? 'يستمع... أكمل القراءة من حيث توقفت'
        : (_reciteScopeMode == _ReciteScopeMode.talqeen
            ? 'دورك الآن 🎙️ ردّد الآية'
            : 'يستمع الآن... اقرأ براحتك');

    // ابدأ بحالة preparing ولا تنتقل إلى listening إلا بعد نجاح launchListen فعلياً
    _transitionReciteState(
      _ReciteEngineState.preparing,
      statusMsg: isRestart ? 'يستمع... أكمل القراءة' : 'جاري تشغيل الميكروفون...',
    );

    final String? preferredLocale =
        _speechUseSystemLocale ? null : _speechLocaleId;

    Future<void> launchListen({String? locale, required bool forceOnDevice}) async {
      _lastListenStartedAt = DateTime.now();
      await _speech.listen(
        onResult: (result) {
          if (mySession != _reciteSessionId) return;
          if (_reciteEngineState == _ReciteEngineState.preparing) {
            _transitionReciteState(
              _ReciteEngineState.listening,
              statusMsg: listeningLabel,
            );
          }
          _onSpeechResult(result, sessionId: mySession);
        },
        listenFor: const Duration(seconds: 60),
        pauseFor: const Duration(seconds: 5),
        localeId: locale,
        listenOptions: forceOnDevice
            ? stt.SpeechListenOptions(
                listenMode: stt.ListenMode.dictation,
                partialResults: true,
                cancelOnError: false,
                onDevice: true,
                enableHapticFeedback: false,
              )
            : stt.SpeechListenOptions(
                listenMode: stt.ListenMode.dictation,
                partialResults: true,
                cancelOnError: false,
                enableHapticFeedback: false,
              ),
      );
    }

    // سلسلة تشغيل آمنة ثنائية (إنترنت ↔ بدون نت) لا تفشل ولا تُغلق التطبيق أبداً
    Future<bool> tryStart(String? locale, bool onDevice) async {
      if (!mounted || !_isReciteMode || mySession != _reciteSessionId) {
        return false;
      }
      try {
        await launchListen(locale: locale, forceOnDevice: onDevice);
        if (locale == null) _speechUseSystemLocale = true;
        _speechIsTransitioning = false;
        if (mounted && mySession == _reciteSessionId) {
          _transitionReciteState(
            _ReciteEngineState.listening,
            statusMsg: onDevice
                ? 'يستمع محلياً (بدون نت)... اقرأ براحتك'
                : listeningLabel,
          );
        }
        return true;
      } catch (_) {
        try {
          if (_speech.isListening) {
            await _speech.cancel();
          }
        } catch (_) {}
        return false;
      }
    }

    final bool firstModeOffline = _recitePreferOffline;
    bool launched = await tryStart(preferredLocale, firstModeOffline);
    if (!launched) {
      launched = await tryStart(null, firstModeOffline);
    }
    if (!launched) {
      launched = await tryStart(preferredLocale, !firstModeOffline);
    }
    if (!launched) {
      launched = await tryStart(null, !firstModeOffline);
    }

    if (!launched) {
      _speechIsTransitioning = false;
      if (!mounted || mySession != _reciteSessionId) return;
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'تعذر تشغيل الميكروفون — تحقّق من إذن الصوت أو اتصال الإنترنت',
      );
    }
  }

  int _skipOptionalBismillah(List<String> tokens, int startIdx, _QuranAyah ayah) {
    if (ayah.numberInSurah != 1 || ayah.surahNumber == 1 || ayah.surahNumber == 9) {
      return startIdx;
    }
    const bismillah = <String>['بسم', 'الله', 'الرحمن', 'الرحيم'];
    if (startIdx + bismillah.length > tokens.length) return startIdx;
    int matches = 0;
    for (int i = 0; i < bismillah.length; i++) {
      if (_wordsMatchQuran(tokens[startIdx + i], bismillah[i])) {
        matches++;
      }
    }
    return matches >= 3 ? startIdx + bismillah.length : startIdx;
  }

  void _onSpeechResult(SpeechRecognitionResult result, {required int sessionId}) {
    if (!_wasTabTickerActive || !_isAppForeground || sessionId != _reciteSessionId) {
      if (!_wasTabTickerActive || !_isAppForeground) {
        unawaited(_speech.cancel().catchError((_) {}));
      }
      return;
    }
    _processReciteTranscript(
      result.recognizedWords,
      isFinal: result.finalResult,
      fromLocalAsr: false,
      sessionId: sessionId,
    );
  }

  void _processReciteTranscript(
    String recognizedWords, {
    required bool isFinal,
    bool fromLocalAsr = false,
    int? sessionId,
  }) {
    final int mySession = sessionId ?? _reciteSessionId;
    if (!mounted ||
        !_wasTabTickerActive ||
        !_isAppForeground ||
        mySession != _reciteSessionId ||
        !_isReciteMode ||
        _reciteEngineState != _ReciteEngineState.listening ||
        _reciteUserPaused ||
        _reciteMistakeStop ||
        _reciteCorrectionPlaying ||
        _reciteAyah == null) {
      return;
    }

    final spokenTokens = recognizedWords
        .trim()
        .split(_reWhitespace)
        .where((w) => _normalizeQuranWordForms(w).isNotEmpty)
        .toList();

    if (spokenTokens.isEmpty) {
      if (isFinal) {
        if (fromLocalAsr) {
          // في البث المحلي المستمر، الصمت بين الآيات طبيعي ولا يتطلب إعادة تشغيل
          _speechConsumedTokenCount = 0;
          _speechAyahBaseMatched = _reciteMatchedCount;
          _utteranceAnchorAyahKey = _reciteAyah?.key;
          _utteranceAnchorWordIdx = _reciteMatchedCount;
          return;
        }
        if (_reciteAutoRestart && !_reciteUserPaused) {
          _scheduleAutoRestartListen(
            delayMs: 250,
            statusHint: 'لم يُلتقط كلام — مستمر في الاستماع...',
          );
        } else {
          _transitionReciteState(
            _ReciteEngineState.paused,
            statusMsg: 'لم يُلتقط كلام — اضغط 🎙️ للمتابعة',
          );
        }
      }
      return;
    }

    _reciteRestartAttempts = 0;

    // لا نُطلق setState() بسبب نص خام متقلّب حتى نمنع التهنيج أثناء الترتيل،
    // ولا نعرض نص ASR غير المشكّل في الشريط (نُظهر نص المصحف العثماني المؤكد فقط!)
    bool stateDirty = false;

    int spIdx;
    int expIdx;
    if (fromLocalAsr) {
      // في المحرك المحلي، كل نتيجة مؤقتة تُعيد تفريغ نفس المقطع من بدايته:
      // نُعيد المحاذاة من نقطة ارتكاز المقطع الحالية حتى لا تقفز الكلمات أو تتراكم أخطاء النتائج الجزئية!
      if (_utteranceAnchorAyahKey != _reciteAyah!.key) {
        _utteranceAnchorAyahKey = _reciteAyah!.key;
        _utteranceAnchorWordIdx = _reciteMatchedCount.clamp(0, _reciteExpectedWords.length);
      }
      spIdx = 0;
      expIdx = _utteranceAnchorWordIdx.clamp(0, _reciteExpectedWords.length);
    } else {
      if (_speechConsumedTokenCount > spokenTokens.length) {
        _speechConsumedTokenCount = 0;
        _speechAyahBaseMatched = _reciteMatchedCount;
      }
      spIdx = _speechConsumedTokenCount;
      expIdx = _speechAyahBaseMatched.clamp(0, _reciteExpectedWords.length);
    }
    int lastConfirmedSp = spIdx;
    int lastConfirmedExp = expIdx;
    bool ayahSwitched = false;
    String? latestStatus;

    // تخطي البسملة تلقائياً عند قراءة أول آية من سورة جديدة (بما فيها سورة الفاتحة إن بدأ القارئ بـ «الحمد»)
    if (expIdx == 0 && _reciteAyah != null) {
      if (_reciteAyah!.surahNumber == 1 &&
          _reciteAyah!.numberInSurah == 1 &&
          spIdx < spokenTokens.length &&
          _wordsMatchQuran(spokenTokens[spIdx], 'الحمد')) {
        final f2 = _findNextAyahInCache(_reciteAyah!);
        if (f2 != null && f2.surahNumber == 1 && f2.numberInSurah == 2) {
          final f2Words = _extractReciteWords(f2);
          if (f2Words.isNotEmpty) {
            _reciteCompletedKeys.add(_reciteAyah!.key);
            _awardAyahPoint(_reciteAyah!);
            _reciteAyah = f2;
            _reciteExpectedWords = f2Words;
            _reciteMatchedCount = 0;
            _reciteMistakeWordIndex = null;
            _reciteRevealedIndices.clear();
            _reciteSlightDiffIndices.clear();
            _speechAyahBaseMatched = 0;
            _speechConsumedTokenCount = spIdx;
            _utteranceAnchorAyahKey = f2.key;
            _utteranceAnchorWordIdx = 0;
            lastConfirmedSp = spIdx;
            lastConfirmedExp = 0;
            _saveReciteResumeSpot(f2);
            ayahSwitched = true;
            stateDirty = true;
            latestStatus = 'يتابع • الحمد لله رب العالمين';
          }
        }
      } else {
        final afterBis = _skipOptionalBismillah(spokenTokens, spIdx, _reciteAyah!);
        if (afterBis > spIdx) {
          spIdx = afterBis;
          lastConfirmedSp = spIdx;
          _speechConsumedTokenCount = spIdx;
        }
      }
    }

    while (spIdx < spokenTokens.length && _reciteAyah != null) {
      if (expIdx >= _reciteExpectedWords.length) {
        final completed = _reciteAyah!;
        _reciteCompletedKeys.add(completed.key);
        _awardAyahPoint(completed);
        HapticFeedback.selectionClick();

        // وضع آية بآية أو التلقين: توقف وانتقل بالنظام المخصص لكل منهما
        if (_reciteScopeMode == _ReciteScopeMode.ayahByAyah ||
            _reciteScopeMode == _ReciteScopeMode.talqeen) {
          unawaited(_onReciteAyahCompleted(sessionId: mySession));
          return;
        }

        final pageList = _pageMemoryCache[completed.page] ?? const <_QuranAyah>[];
        final curIdx = pageList.indexWhere((a) => a.key == completed.key);
        final bool hasMoreOnPage = curIdx != -1 && curIdx + 1 < pageList.length;

        if (_reciteScopeMode == _ReciteScopeMode.fullPage && !hasMoreOnPage) {
          unawaited(_onReciteAyahCompleted(sessionId: mySession));
          return;
        }

        // انتقال متدفق بدون إغلاق الميكروفون إطلاقاً!
        final nextAyah = _findNextAyahInCache(completed);
        if (nextAyah == null) {
          unawaited(_onReciteAyahCompleted(sessionId: mySession));
          return;
        }

        if (_reciteScopeMode == _ReciteScopeMode.fullSurah &&
            nextAyah.surahNumber != completed.surahNumber) {
          unawaited(_onReciteAyahCompleted(sessionId: mySession));
          return;
        }

        final nextWords = _extractReciteWords(nextAyah);
        if (nextWords.isEmpty) {
          unawaited(_onReciteAyahCompleted(sessionId: mySession));
          return;
        }

        _reciteAyah = nextAyah;
        _reciteExpectedWords = nextWords;
        _reciteMatchedCount = 0;
        _reciteAyahMistakes = 0;
        _reciteMistakeWordIndex = null;
        _reciteRevealedIndices.clear();
        _reciteSlightDiffIndices.clear();
        _speechAyahBaseMatched = 0;
        _speechConsumedTokenCount = spIdx;
        _utteranceAnchorAyahKey = nextAyah.key;
        _utteranceAnchorWordIdx = 0;
        lastConfirmedSp = spIdx;
        lastConfirmedExp = 0;
        _saveReciteResumeSpot(nextAyah);
        expIdx = 0;
        ayahSwitched = true;
        stateDirty = true;
        latestStatus = 'أحسنت ✓ — يتابع سورة ${_surahByNumber(nextAyah.surahNumber).name} آية ${_toArabicDigits(nextAyah.numberInSurah)}';

        if (nextAyah.page != _currentPage) {
          _jumpToPage(nextAyah.page, animate: true);
        }
        _prefetchNextPageIfNeeded(nextAyah);

        // تخطي البسملة إن قرأها المستخدم عند انتقال السور
        final afterBis = _skipOptionalBismillah(spokenTokens, spIdx, nextAyah);
        if (afterBis > spIdx) {
          spIdx = afterBis;
          lastConfirmedSp = spIdx;
          _speechConsumedTokenCount = spIdx;
        }
        continue;
      }

      final sp = spokenTokens[spIdx];
      final exp = _reciteExpectedWords[expIdx];

      // مطابقة خاصة وسريعة للحروف المقطعة (الم، الر، كهيعص، يس، حم، طه، ص، ق، ن...)
      if (_reciteAyah != null && _reciteAyah!.numberInSurah <= 2) {
        final int muqConsume = _matchMuqattaatAt(
          spokenTokens,
          spIdx,
          exp,
          _reciteAyah!.numberInSurah,
        );
        if (muqConsume > 0) {
          _reciteMistakeStreak = 0;
          _reciteSlightDiffIndices.remove(expIdx);
          spIdx += muqConsume;
          expIdx++;
          lastConfirmedSp = spIdx;
          lastConfirmedExp = expIdx;
          stateDirty = true;
          continue;
        }
      }

      // مطابقة دقيقة/صافية -> أخضر + تثبيت فوري للمؤشر O(1)
      if (_wordsMatchQuran(sp, exp)) {
        _reciteMistakeStreak = 0;
        if (_reciteSlightDiffIndices.remove(expIdx)) {
          stateDirty = true;
        }
        spIdx++;
        expIdx++;
        lastConfirmedSp = spIdx;
        lastConfirmedExp = expIdx;
        continue;
      }

      // استرداد عند الرجوع وتكرار كلمة أو كلمتين من الآية نفسها بعد تعثر بسيط
      if (expIdx > 0 &&
          (_wordsMatchQuran(sp, _reciteExpectedWords[expIdx - 1]) ||
              (expIdx > 1 && _wordsMatchQuran(sp, _reciteExpectedWords[expIdx - 2])))) {
        _reciteMistakeStreak = 0;
        spIdx++;
        lastConfirmedSp = spIdx;
        continue;
      }

      // دمج كلمتين من النطق مع كلمة قرآنية واحدة
      if (spIdx + 1 < spokenTokens.length &&
          _wordsMatchQuran('${spokenTokens[spIdx]}${spokenTokens[spIdx + 1]}', exp)) {
        _reciteMistakeStreak = 0;
        _reciteSlightDiffIndices.remove(expIdx);
        spIdx += 2;
        expIdx++;
        lastConfirmedSp = spIdx;
        lastConfirmedExp = expIdx;
        continue;
      }

      // دمج كلمتين قرآنيتين مع كلمة واحدة من النطق
      if (expIdx + 1 < _reciteExpectedWords.length &&
          _wordsMatchQuran(sp, '${_reciteExpectedWords[expIdx]}${_reciteExpectedWords[expIdx + 1]}')) {
        _reciteMistakeStreak = 0;
        _reciteSlightDiffIndices.remove(expIdx);
        _reciteSlightDiffIndices.remove(expIdx + 1);
        spIdx++;
        expIdx += 2;
        lastConfirmedSp = spIdx;
        lastConfirmedExp = expIdx;
        continue;
      }

      // اختلاف تجويد/نطق طفيف جداً (كهرماني فقط مع تحقق صارم لمنع القفز العشوائي للأمام!)
      final double directScore = _quranPhoneticScore(sp, exp);
      final double mildScore = _mildTajweedScore(sp, exp);
      final bool isStrongMild = directScore >= 0.70 || mildScore >= 0.78;
      if (isStrongMild) {
        final bool nextWordConfirmed =
            spIdx + 1 < spokenTokens.length &&
            expIdx + 1 < _reciteExpectedWords.length &&
            _wordsMatchQuran(spokenTokens[spIdx + 1], _reciteExpectedWords[expIdx + 1]);
        final bool canAdvanceMild = isFinal || nextWordConfirmed;
        if (_reciteSlightDiffIndices.add(expIdx)) {
          stateDirty = true;
        }
        _reciteMistakeStreak = 0;
        if (!canAdvanceMild) {
          // لا تقفز للأمام في نتيجة مؤقتة غير مؤكدة — انتظر الكلمة التالية أو نهاية المقطع
          break;
        }
        spIdx++;
        expIdx++;
        lastConfirmedSp = spIdx;
        lastConfirmedExp = expIdx;
        stateDirty = true;
        continue;
      }

      // تجاهل صوت عارض/همسة واحدة إذا كانت الكلمة التالية تطابق المتوقع تماماً
      if (spIdx + 1 < spokenTokens.length &&
          _wordsMatchQuran(spokenTokens[spIdx + 1], exp)) {
        spIdx++;
        lastConfirmedSp = spIdx;
        continue;
      }

      // بحث مرن ومحافظ للأمام (١–٣ كلمات) يمنع القفز على الكلمات القصيرة المتكررة (الله/من/في/لا/على)
      bool lookaheadMatched = false;
      for (int look = 1; look <= 3 && expIdx + look < _reciteExpectedWords.length; look++) {
        final String targetWord = _reciteExpectedWords[expIdx + look];
        if (!_wordsMatchQuran(sp, targetWord)) continue;

        final bool nextAlsoMatches =
            expIdx + look + 1 < _reciteExpectedWords.length &&
            spIdx + 1 < spokenTokens.length &&
            _wordsMatchQuran(
              spokenTokens[spIdx + 1],
              _reciteExpectedWords[expIdx + look + 1],
            );
        final bool isFinalUniqueLongSkip =
            isFinal &&
            look == 1 &&
            _normBasicWord(targetWord).length >= 5 &&
            _quranPhoneticScore(sp, targetWord) >= 0.90;
        if (nextAlsoMatches || isFinalUniqueLongSkip) {
          _reciteMistakeStreak = 0;
          for (int k = expIdx; k < expIdx + look; k++) {
            _reciteSlightDiffIndices.add(k);
          }
          _reciteSlightDiffIndices.remove(expIdx + look);
          spIdx += nextAlsoMatches ? 2 : 1;
          expIdx += nextAlsoMatches ? (look + 2) : (look + 1);
          lastConfirmedSp = spIdx;
          lastConfirmedExp = expIdx;
          stateDirty = true;
          lookaheadMatched = true;
          break;
        }
      }
      if (lookaheadMatched) {
        continue;
      }

      // لا نقفز تلقائياً إلى آيات لاحقة عند وجود تشويش في التعرف الصوتي.
      // يبقى التسميع متسلسلاً؛ التصحيح يبدأ من أول كلمة غير مؤكدة.

      final int remainingSpoken = spokenTokens.length - spIdx;

      // تجميد احتساب الأخطاء لحظياً بعد انتهاء التلقين/التصحيح لتفادي صدى صوت الشيخ
      final bool mistakeFrozen =
          _reciteEngineState != _ReciteEngineState.listening ||
          DateTime.now().isBefore(_reciteMistakeFreezeUntil);
      if (mistakeFrozen) {
        break;
      }

      // التأكد من الخطأ الحقيقي (أحمر) دون مقاطعة القارئ أثناء المدود أو النتائج الجزئية
      final int requiredPartialTokens =
          fromLocalAsr ? 5 : (_reciteScopeMode == _ReciteScopeMode.ayahByAyah ? 3 : 4);
      final bool isConfirmedWrong =
          isFinal || remainingSpoken >= requiredPartialTokens;
      if (isConfirmedWrong) {
        if (fromLocalAsr && !isFinal && _reciteMistakeStreak < 1) {
          _reciteMistakeStreak++;
          break;
        }
        _reciteMistakeStreak = 0;
        if (_reciteAutoCorrectOnMistake &&
            _reciteScopeMode != _ReciteScopeMode.guidedFollow) {
          _speechConsumedTokenCount = lastConfirmedSp;
          _speechAyahBaseMatched = lastConfirmedExp;
          if (expIdx > _reciteMatchedCount) {
            setState(() => _reciteMatchedCount = expIdx);
          }
          unawaited(_triggerReciteMistakeCorrection(expIdx, sessionId: mySession));
          return;
        } else {
          final int safeIdx = expIdx.clamp(0, _reciteExpectedWords.length - 1);
          final String wrongWord = _reciteExpectedWords[safeIdx];
          if (_reciteVibrateOnMistake) HapticFeedback.selectionClick();
          _reciteAyahMistakes++;
          _reciteSessionMistakes++;
          _reciteSlightDiffIndices.remove(safeIdx);
          _reciteMistakeWordIndex = safeIdx;
          latestStatus = 'خطأ في كلمة «$wrongWord» — أعدها أو تابع القراءة';
          stateDirty = true;
          spIdx++;
          lastConfirmedSp = spIdx;
          continue;
        }
      }
      break;
    }

    // حفظ المؤشر المؤكد O(1) لتسريع كل نتيجة صوتية جزئية قادمة داخل نفس الآية
    _speechConsumedTokenCount = lastConfirmedSp;
    _speechAyahBaseMatched = lastConfirmedExp;

    if (expIdx > _reciteMatchedCount || ayahSwitched || stateDirty) {
      setState(() {
        if (expIdx > _reciteMatchedCount) {
          _reciteMatchedCount = expIdx;
          if (_reciteMistakeWordIndex != null && _reciteMistakeWordIndex! < expIdx) {
            _reciteMistakeWordIndex = null;
          }
        }
        if (latestStatus != null) {
          _reciteStatusMsg = latestStatus;
        } else if (expIdx > 0 && _reciteMatchedCount < _reciteExpectedWords.length) {
          _reciteStatusMsg = 'ممتاز... يتابع الكتابة والتسميع معك';
        }
      });
    }

    if (_reciteMatchedCount >= _reciteExpectedWords.length && _reciteAyah != null) {
      // في الوضع المتواصل ننتقل فوراً إذا وُجدت الآية التالية في الذاكرة بلا إيقاف الميكروفون!
      if (_reciteScopeMode == _ReciteScopeMode.continuous ||
          _reciteScopeMode == _ReciteScopeMode.guidedFollow ||
          _reciteScopeMode == _ReciteScopeMode.fullPage ||
          _reciteScopeMode == _ReciteScopeMode.fullSurah) {
        final completed = _reciteAyah!;
        final pageList = _pageMemoryCache[completed.page] ?? const <_QuranAyah>[];
        final curIdx = pageList.indexWhere((a) => a.key == completed.key);
        final bool hasMoreOnPage = curIdx != -1 && curIdx + 1 < pageList.length;
        if (_reciteScopeMode != _ReciteScopeMode.fullPage || hasMoreOnPage) {
          final nextAyah = _findNextAyahInCache(completed);
          final bool sameSurahAllowed =
              _reciteScopeMode != _ReciteScopeMode.fullSurah ||
              (nextAyah != null && nextAyah.surahNumber == completed.surahNumber);
          if (nextAyah != null && sameSurahAllowed) {
            final nextWords = _extractReciteWords(nextAyah);
            if (nextWords.isNotEmpty) {
              _reciteCompletedKeys.add(completed.key);
              _awardAyahPoint(completed);
              _saveReciteResumeSpot(nextAyah);
              HapticFeedback.selectionClick();
              setState(() {
                _reciteAyah = nextAyah;
                _reciteExpectedWords = nextWords;
                _reciteMatchedCount = 0;
                _reciteAyahMistakes = 0;
                _reciteMistakeWordIndex = null;
                _reciteRevealedIndices.clear();
                _reciteSlightDiffIndices.clear();
                _speechAyahBaseMatched = 0;
                _speechConsumedTokenCount = spIdx;
                _utteranceAnchorAyahKey = nextAyah.key;
                _utteranceAnchorWordIdx = 0;
                _reciteStatusMsg =
                    'أحسنت ✓ — اقرأ آية ${_toArabicDigits(nextAyah.numberInSurah)}';
              });
              if (nextAyah.page != _currentPage) {
                _jumpToPage(nextAyah.page, animate: true);
              }
              _prefetchNextPageIfNeeded(nextAyah);
              if (fromLocalAsr) {
                if (isFinal) {
                  _speechConsumedTokenCount = 0;
                  _speechAyahBaseMatched = _reciteMatchedCount;
                }
              } else if (isFinal && _reciteAutoRestart && !_reciteUserPaused) {
                _scheduleAutoRestartListen(delayMs: 220);
              }
              return;
            }
          }
        }
      }
      unawaited(_onReciteAyahCompleted(sessionId: mySession));
      return;
    }

    if (isFinal && !_reciteMistakeStop) {
      if (fromLocalAsr) {
        // المقطع المحلي اكتمل: ثبّت نقطة ارتكاز المقطع القادم عند آخر كلمة مؤكدة تماماً
        _speechConsumedTokenCount = 0;
        _speechAyahBaseMatched = _reciteMatchedCount;
        _utteranceAnchorAyahKey = _reciteAyah?.key;
        _utteranceAnchorWordIdx = _reciteMatchedCount;
        return;
      }
      if (_reciteAutoRestart && !_reciteUserPaused) {
        _scheduleAutoRestartListen(
          delayMs: 220,
          statusHint: 'يواصل الاستماع تلقائياً...',
        );
      } else {
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'توقفت — اضغط 🎙️ لإكمال الآية',
        );
      }
    }
  }

  Future<void> _finishSnippetCorrectionAndResume(int token) async {
    if (!mounted || token != _ayahPlayToken) return;
    try {
      await _ayahPlayer.stop();
    } catch (_) {}
    if (!mounted || token != _ayahPlayToken) return;
    if (_reciteCorrectionPlaying && _isReciteMode) {
      await _handleAyahCompleted();
    }
  }

  Future<void> _triggerReciteMistakeCorrection(
    int wrongWordIdx, {
    int? sessionId,
  }) async {
    if (!mounted ||
        (sessionId != null && sessionId != _reciteSessionId) ||
        _reciteAyah == null ||
        _reciteEngineState != _ReciteEngineState.listening) {
      return;
    }
    final int mySession = ++_reciteSessionId;
    final targetAyah = _reciteAyah!;
    final total = _reciteExpectedWords.length;
    final safeIdx = wrongWordIdx.clamp(0, total - 1);
    final snippetEnd = math.min(total, safeIdx + 2);
    final snippetWords = _reciteExpectedWords.sublist(safeIdx, snippetEnd).join(' ');
    final bool useSnippet = !_reciteFullAyahOnMistake && total >= 8;

    if (_reciteVibrateOnMistake) {
      HapticFeedback.heavyImpact();
    }
    _reciteSessionMistakes++;
    _reciteAyahMistakes++;
    _reciteSlightDiffIndices.remove(safeIdx);
    _reciteMistakeWordIndex = safeIdx;
    _reciteMatchedCount = safeIdx; // احتفظ بكل الكلمات الصحيحة السابقة باللون الأخضر!

    // التصحيح الصامت (بصري + اهتزاز فقط بدون صوت قارئ): نُبقي الاستماع جارياً بلا تصفير المؤشر حتى لا يعيد نفس المقطع!
    if (_reciteSilentCorrection) {
      _reciteMistakeFreezeUntil = DateTime.now().add(const Duration(milliseconds: 700));
      setState(() {
        _reciteStatusMsg = 'انتبه لكلمة: «$snippetWords» — أكمل القراءة أو أعدها';
      });
      return;
    }

    _speechConsumedTokenCount = 0;
    _speechAyahBaseMatched = safeIdx;
    _utteranceAnchorAyahKey = targetAyah.key;
    _utteranceAnchorWordIdx = safeIdx;

    // في البث المحلي نكتم بوابة الميكروفون فقط ونُبقيه مفتوحاً ليعود في 0ms دون busy!
    if (!OfflineQuranAsrService.instance.isStreamAlive) {
      _speechIsTransitioning = true;
      try {
        await _speech.stop();
      } catch (_) {}
      _speechIsTransitioning = false;
    }
    if (!mounted || mySession != _reciteSessionId || !_isReciteMode) return;

    _transitionReciteState(
      _ReciteEngineState.correctingMistake,
      statusMsg: useSnippet
          ? 'أعد من هنا: «$snippetWords» — استمع ثم اقرأ'
          : 'موضع الإعادة: «$snippetWords» (${_resolveAyahReciter().name})',
    );

    await _playAyah(
      targetAyah,
      keepReciteMode: true,
      snippetStartWordIdx: useSnippet ? safeIdx : null,
      snippetTotalWords: useSnippet ? total : null,
    );
  }

  Future<void> _stepReciteAyah(int delta, {bool autoStartListen = true}) async {
    final current = _reciteAyah;
    if (current == null || !mounted) return;
    _cancelReciteRestartTimer();
    _cancelTalqeenPauseTimer();
    final int mySession = ++_reciteSessionId;
    if (delta > 0) {
      _reciteCompletedKeys.add(current.key);
    }

    if (!_pageMemoryCache.containsKey(current.page)) {
      await _ensurePageLoaded(current.page);
    }
    if (!mounted || mySession != _reciteSessionId) return;

    final pageList = _pageMemoryCache[current.page] ?? const <_QuranAyah>[];
    final idx = pageList.indexWhere((a) => a.key == current.key);
    if (idx != -1) {
      final targetIdx = idx + delta;
      if (targetIdx >= 0 && targetIdx < pageList.length) {
        await _startRecitingFromAyah(
          pageList[targetIdx],
          resetProgress: true,
          autoStartListen: autoStartListen,
          keepCompletedSet: true,
        );
        return;
      }
    }

    final targetPage = current.page + delta;
    if (targetPage < 1 || targetPage > _totalPages) {
      setState(() {
        _reciteStatusMsg = delta > 0 ? 'وصلت إلى نهاية المصحف' : 'وصلت إلى بداية المصحف';
      });
      return;
    }

    await _ensurePageLoaded(targetPage);
    if (!mounted || mySession != _reciteSessionId) return;
    final nextList = _pageMemoryCache[targetPage] ?? const <_QuranAyah>[];
    if (nextList.isNotEmpty) {
      _jumpToPage(targetPage);
      await _startRecitingFromAyah(
        delta > 0 ? nextList.first : nextList.last,
        resetProgress: true,
        autoStartListen: autoStartListen,
        keepCompletedSet: true,
      );
    }
  }

  Future<void> _onReciteAyahCompleted({int? sessionId}) async {
    if (!mounted ||
        (sessionId != null && sessionId != _reciteSessionId) ||
        _reciteAyah == null) {
      return;
    }
    final int mySession = ++_reciteSessionId;
    final completed = _reciteAyah!;

    final bool keepLocalStreamAlive =
        OfflineQuranAsrService.instance.isStreamAlive &&
        _reciteScopeMode != _ReciteScopeMode.ayahByAyah;
    if (keepLocalStreamAlive) {
      // اكتم البوابة مؤقتاً بدل إغلاق الميكروفون وإعادة فتحه
      OfflineQuranAsrService.instance.setCaptureMuted(true);
    } else {
      try {
        await _speech.stop();
      } catch (_) {}
    }
    if (!mounted || mySession != _reciteSessionId || !_isReciteMode) return;

    _reciteCompletedKeys.add(completed.key);
    _awardAyahPoint(completed);
    HapticFeedback.mediumImpact();

    if (_reciteScopeMode == _ReciteScopeMode.talqeen) {
      _talqeenAwaitingRepeat = false;
      _transitionReciteState(
        _ReciteEngineState.preparing,
        statusMsg: 'أحسنت ✓ — ينتقل للآية التالية في التلقين...',
      );
      _talqeenPauseTimer = Timer(const Duration(milliseconds: 550), () {
        if (!mounted || mySession != _reciteSessionId || !_isReciteMode || _reciteUserPaused) {
          return;
        }
        unawaited(_advanceAfterTalqeenAyah(completed));
      });
      return;
    }

    // وضع آية بآية: يتوقف مؤقتاً (مع إبقاء الجلسة المحلية مكتومة وجاهزة للعودة الفورية!)
    if (_reciteScopeMode == _ReciteScopeMode.ayahByAyah) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'أتممت الآية ✓ — اضغط التالية أو 🎙️',
      );
      return;
    }

    if (!_pageMemoryCache.containsKey(completed.page)) {
      await _ensurePageLoaded(completed.page);
    }
    if (!mounted || !_isReciteMode || mySession != _reciteSessionId) return;

    final pageList = _pageMemoryCache[completed.page] ?? const <_QuranAyah>[];
    final idx = pageList.indexWhere((a) => a.key == completed.key);
    final bool hasMoreOnPage = idx != -1 && idx + 1 < pageList.length;

    if (_reciteScopeMode == _ReciteScopeMode.fullPage && !hasMoreOnPage) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'أتممت تسميع الصفحة كاملة ✓',
      );
      await _awardAndShowReciteSummary(
        isSurah: false,
        completedAyah: completed,
      );
      return;
    }

    if (hasMoreOnPage) {
      final nextOnPage = pageList[idx + 1];
      if (_reciteScopeMode == _ReciteScopeMode.fullSurah &&
          nextOnPage.surahNumber != completed.surahNumber) {
        _transitionReciteState(
          _ReciteEngineState.paused,
          statusMsg: 'أتممت تسميع سورة ${_surahByNumber(completed.surahNumber).name} كاملة ✓',
        );
        await _awardAndShowReciteSummary(
          isSurah: true,
          completedAyah: completed,
        );
        return;
      }
      await _startRecitingFromAyah(
        nextOnPage,
        resetProgress: true,
        autoStartListen: true,
        keepCompletedSet: true,
      );
      return;
    }

    final nextPage = completed.page + 1;
    if (nextPage <= _totalPages) {
      await _ensurePageLoaded(nextPage);
      final nextList = _pageMemoryCache[nextPage] ?? const <_QuranAyah>[];
      if (nextList.isNotEmpty && mounted && _isReciteMode && mySession == _reciteSessionId) {
        if (_reciteScopeMode == _ReciteScopeMode.fullSurah &&
            nextList.first.surahNumber != completed.surahNumber) {
          _transitionReciteState(
            _ReciteEngineState.paused,
            statusMsg: 'أتممت تسميع سورة ${_surahByNumber(completed.surahNumber).name} كاملة ✓',
          );
          await _awardAndShowReciteSummary(
            isSurah: true,
            completedAyah: completed,
          );
          return;
        }
        _jumpToPage(nextPage, animate: true);
        await _startRecitingFromAyah(
          nextList.first,
          resetProgress: true,
          autoStartListen: true,
          keepCompletedSet: true,
        );
        return;
      }
    }

    if (_reciteScopeMode == _ReciteScopeMode.fullSurah) {
      _transitionReciteState(
        _ReciteEngineState.paused,
        statusMsg: 'أتممت تسميع سورة ${_surahByNumber(completed.surahNumber).name} كاملة ✓',
      );
      await _awardAndShowReciteSummary(
        isSurah: true,
        completedAyah: completed,
      );
      return;
    }

    _transitionReciteState(
      _ReciteEngineState.paused,
      statusMsg: 'أتممت التسميع بنجاح ✓',
    );
  }

  Future<void> _awardAndShowReciteSummary({
    required bool isSurah,
    required _QuranAyah completedAyah,
  }) async {
    final int ayahsDone = math.max(1, _reciteCompletedKeys.length);
    final int mistakes = _reciteSessionMistakes;
    final int hints = _reciteSessionHints;
    final bool alreadyAwarded = _reciteSessionEarnedPoints > 0;
    final int earned = alreadyAwarded
        ? _reciteSessionEarnedPoints
        : math.max(ayahsDone * 2, ayahsDone * 10 - mistakes * 3 - hints);
    final int accuracy =
        (100 - ((mistakes * 10 + hints * 3) / ayahsDone)).round().clamp(0, 100);

    if (!alreadyAwarded) {
      setState(() {
        _reciteTotalPoints += earned;
        _reciteSessionEarnedPoints = earned;
      });
    }
    await _persistRecitePrefs();

    if (!mounted) return;

    final int nextPage = completedAyah.page + 1;
    final bool hasNextPage = !isSurah && nextPage <= _totalPages;
    final int nextSurahNum = completedAyah.surahNumber + 1;
    final bool hasNextSurah = isSurah && nextSurahNum <= 114;
    final String titleText = isSurah
        ? 'أتممت سورة ${_surahByNumber(completedAyah.surahNumber).name}'
        : 'أتممت صفحة ${_toArabicDigits(completedAyah.page)}';
    final Color isDarkBg = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFF141D1B)
        : Colors.white;
    final Color ink = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFEAF3F0)
        : const Color(0xFF182421);
    final Color sub = Theme.of(context).brightness == Brightness.dark
        ? Colors.white70
        : const Color(0xFF5D6D69);
    const teal = Color(0xFF0F766E);
    const gold = Color(0xFFD97706);

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dlgCtx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: isDarkBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          contentPadding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: gold.withOpacity(0.14),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.emoji_events_rounded, color: gold, size: 34),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'ما شاء الله، أحسنت!',
                textAlign: TextAlign.center,
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                titleText,
                textAlign: TextAlign.center,
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 13.5,
                  color: teal,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                      decoration: BoxDecoration(
                        color: teal.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Text(
                            '${_toArabicDigits(accuracy)}٪',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: teal,
                            ),
                          ),
                          Text(
                            'الدقة',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 11,
                              color: sub,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                      decoration: BoxDecoration(
                        color: gold.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Text(
                            '+${_toArabicDigits(earned)}',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: gold,
                            ),
                          ),
                          Text(
                            'نقطة',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 11,
                              color: sub,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                      decoration: BoxDecoration(
                        color: Colors.blueGrey.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        children: [
                          Text(
                            _toArabicDigits(ayahsDone),
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: ink,
                            ),
                          ),
                          Text(
                            'آيات',
                            style: AppTheme.resolveFontStyle(
                              widget.fontFamily,
                              fontSize: 11,
                              color: sub,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'الأخطاء: ${_toArabicDigits(mistakes)}  •  التلميحات: ${_toArabicDigits(hints)}  •  رصيدك: ⭐ ${_toArabicDigits(_reciteTotalPoints)}',
                textAlign: TextAlign.center,
                style: AppTheme.resolveFontStyle(
                  widget.fontFamily,
                  fontSize: 11.8,
                  color: sub,
                ),
              ),
              const SizedBox(height: 16),
              if (hasNextPage || hasNextSurah) ...[
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: teal,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () async {
                    Navigator.pop(dlgCtx);
                    if (hasNextPage) {
                      await _ensurePageLoaded(nextPage);
                      final nextList = _pageMemoryCache[nextPage] ?? const <_QuranAyah>[];
                      if (nextList.isNotEmpty && mounted) {
                        _jumpToPage(nextPage, animate: true);
                        await _startRecitingFromAyah(
                          nextList.first,
                          resetProgress: true,
                          autoStartListen: true,
                          keepCompletedSet: false,
                        );
                      }
                    } else if (hasNextSurah) {
                      final sInfo = _surahByNumber(nextSurahNum);
                      await _ensurePageLoaded(sInfo.startPage);
                      final target = _firstAyahOfSurahOnPage(
                        _pageMemoryCache[sInfo.startPage],
                        nextSurahNum,
                      );
                      if (target != null && mounted) {
                        _jumpToPage(sInfo.startPage, animate: true);
                        await _startRecitingFromAyah(
                          target,
                          resetProgress: true,
                          autoStartListen: true,
                          keepCompletedSet: false,
                        );
                      }
                    }
                  },
                  icon: const Icon(Icons.arrow_back_rounded, size: 20),
                  label: Text(
                    hasNextPage
                        ? 'الانتقال للصفحة التالية (${_toArabicDigits(nextPage)})'
                        : 'سورة ${_surahByNumber(nextSurahNum).name}',
                    style: AppTheme.resolveFontStyle(
                      widget.fontFamily,
                      fontSize: 13.8,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: teal,
                        side: BorderSide(color: teal.withOpacity(0.5)),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () async {
                        Navigator.pop(dlgCtx);
                        if (isSurah) {
                          final sInfo = _surahByNumber(completedAyah.surahNumber);
                          await _ensurePageLoaded(sInfo.startPage);
                          final target = _firstAyahOfSurahOnPage(
                            _pageMemoryCache[sInfo.startPage],
                            completedAyah.surahNumber,
                          );
                          if (target != null && mounted) {
                            _jumpToPage(sInfo.startPage, animate: true);
                            await _startRecitingFromAyah(
                              target,
                              resetProgress: true,
                              autoStartListen: true,
                              keepCompletedSet: false,
                            );
                          }
                        } else {
                          final pList =
                              _pageMemoryCache[completedAyah.page] ?? const <_QuranAyah>[];
                          if (pList.isNotEmpty && mounted) {
                            await _startRecitingFromAyah(
                              pList.first,
                              resetProgress: true,
                              autoStartListen: true,
                              keepCompletedSet: false,
                            );
                          }
                        }
                      },
                      child: Text(
                        'إعادة',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: teal,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextButton(
                      onPressed: () => Navigator.pop(dlgCtx),
                      child: Text(
                        'تم',
                        style: AppTheme.resolveFontStyle(
                          widget.fontFamily,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: sub,
                        ),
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

  Future<void> _checkDeviceArabicSpeech(
    StateSetter setSheetState, {
    bool Function()? isSheetOpen,
  }) async {
    void safeSheetUpdate(VoidCallback fn) {
      if (!mounted) return;
      if (isSheetOpen != null && !isSheetOpen()) return;
      try {
        setSheetState(fn);
      } catch (_) {}
    }

    safeSheetUpdate(() {
      _speechCheckingLocales = true;
      _speechOfflineStatusMsg = 'جاري فحص حزمة اللغة العربية على الجهاز...';
    });
    try {
      final ok = await _ensureSpeechReady();
      if (!mounted || (isSheetOpen != null && !isSheetOpen())) return;
      if (!ok) {
        safeSheetUpdate(() {
          _speechCheckingLocales = false;
          _speechOfflineStatusMsg =
              'خدمة التعرّف الصوتي غير متاحة — تأكد من إذن الميكروفون وخدمات Google والاتصال بالإنترنت.';
        });
        return;
      }
      final locales = await _speech.locales();
      if (!mounted || (isSheetOpen != null && !isSheetOpen())) return;
      final arList = locales
          .where((l) => l.localeId.toLowerCase().startsWith('ar'))
          .toList();
      safeSheetUpdate(() {
        _speechCheckingLocales = false;
        if (arList.isNotEmpty) {
          final names = arList.take(3).map((l) => l.localeId).join('، ');
          _speechOfflineStatusMsg =
              'تم العثور على العربية ($names) — يعتمد التسميع على خدمة الصوت في الجهاز (يتطلب إنترنت أو حزمة لغة عربية مثبتة).';
        } else {
          _speechOfflineStatusMsg =
              'لم يتم العثور على العربية ضمن لغات الإملاء — افتح إعدادات اللغة وأضف العربية.';
        }
      });
    } catch (_) {
      safeSheetUpdate(() {
        _speechCheckingLocales = false;
        _speechOfflineStatusMsg = 'تعذر فحص اللغات حالياً — حاول مرة أخرى.';
      });
    }
  }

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
                                        setState(() {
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
                                    setState(() {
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
                                  setState(() => _reciteScopeMode = mode);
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
                                    setState(() {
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
                                setState(() => _reciteVibrateOnMistake = v);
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
                                setState(() => _reciteSilentCorrection = v);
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
                              setState(() => _reciteScopeMode = _ReciteScopeMode.guidedFollow);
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
                                      setState(() {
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
                                      setState(() => _reciteTalqeenRepeats = rep);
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
                                      setState(() => _reciteAudioRate = spd);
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
                                setState(() => _reciteTalqeenListenOnly = v);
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
                              setState(() => _reciteFullAyahOnMistake = v);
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
                              setState(() => _reciteAutoCorrectOnMistake = v);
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
                              setState(() => _reciteAutoResumeAfterCorrect = v);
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
                              setState(() => _reciteHintFirstLetter = v);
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

  Future<void> _stopReciting({bool updateUi = true}) async {
    _setKeepScreenOn(false);
    _cancelReciteRestartTimer();
    _cancelTalqeenPauseTimer();
    _correctionClipTimer?.cancel();
    _speechIsTransitioning = true;
    _localAsrActive = false;
    final int stopSession = ++_reciteSessionId;
    final bool wasPlayingCorrection = _reciteCorrectionPlaying;
    try {
      await OfflineQuranAsrService.instance.stopListening();
    } catch (_) {}
    try {
      await _speech.cancel();
    } catch (_) {}
    if (wasPlayingCorrection) {
      await _stopAyahPlayback(updateUi: updateUi);
    }
    try {
      await _ayahPlayer.setPlaybackRate(1.0);
    } catch (_) {}
    // إذا بدأت جلسة تسميع/تلاوة جديدة أثناء الإيقاف، لا تمسح حالتها الجديدة!
    if (stopSession != _reciteSessionId) return;
    _speechIsTransitioning = false;
    _talqeenAwaitingRepeat = false;
    _talqeenRemainingRepeats = 0;
    _reciteRestartAttempts = 0;
    _speechConsumedTokenCount = 0;
    _speechAyahBaseMatched = 0;
    _reciteRevealedIndices.clear();
    _reciteSlightDiffIndices.clear();
    _reciteCompletedKeys.clear();
    _reciteAwardedKeys.clear();
    _reciteSessionEarnedPoints = 0;
    _reciteAyahMistakes = 0;
    _reciteAyah = null;
    _reciteExpectedWords = const <String>[];
    _reciteMatchedCount = 0;
    _reciteMistakeWordIndex = null;
    _reciteLastHeardWords = '';
    if (updateUi) {
      _transitionReciteState(_ReciteEngineState.idle, statusMsg: '');
    } else {
      _reciteEngineState = _ReciteEngineState.idle;
      _isReciteMode = false;
      _isReciteListening = false;
      _reciteMistakeStop = false;
      _reciteCorrectionPlaying = false;
      _reciteUserPaused = false;
    }
  }

  Future<void> _playSurahInBackground(int surahNumber) async {
    await _stopReciting();
    await _stopAyahPlayback();
    final reciter = _currentReciter;
    final surah = _surahByNumber(surahNumber);

    if (!reciter.supportsSurah(surahNumber)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
            content: Text(
              'سورة ${surah.name} غير متوفرة حالياً بصوت ${reciter.name} (المتوفر: ${_toArabicDigits(reciter.surahCount)} سورة). اختر قارئاً آخر.',
              style: AppTheme.resolveFontStyle(
                widget.fontFamily,
                color: Colors.white,
              ),
            ),
          ),
        );
      }
      return;
    }

    if (_playingSurahNumber == surahNumber) {
      await NotificationService.pauseOrResumeAudioTrack();
      return;
    }

    if (mounted) {
      setState(() {
        _playingSurahNumber = surahNumber;
        _isSurahLoading = true;
        _isSurahPlaying = false;
      });
    }

    try {
      await NotificationService.playAudioTrack(
        id: 'quran_surah_$surahNumber',
        title: 'سورة ${surah.name} • ${reciter.name}',
        url: reciter.surahUrl(surahNumber),
      );
      if (!mounted) return;
      setState(() {
        _playingSurahNumber = surahNumber;
        _isSurahLoading = false;
        _isSurahPlaying = true;
      });
    } catch (_) {
      final online = await _hasInternetConnection(timeoutMs: 1600);
      if (!mounted) return;
      setState(() {
        _playingSurahNumber = null;
        _isSurahLoading = false;
        _isSurahPlaying = false;
      });
      if (!online) {
        _showNoInternetAudioMessage();
      } else {
        _showNoInternetAudioMessage(
          'تعذر تشغيل سورة ${surah.name} الآن. تحقق من اتصال الإنترنت.',
        );
      }
    }
  }

  Future<void> _stopSurahPlayback() async {
    await NotificationService.stopAudioTrack();
    if (!mounted) return;
    setState(() {
      _playingSurahNumber = null;
      _isSurahLoading = false;
      _isSurahPlaying = false;
    });
  }

  void _openAudioReciterSheet(
    Color primary, {
    bool forReciteReply = false,
    VoidCallback? onReplyReciterChanged,
  }) {
    final currentAyahs = _pageMemoryCache[_currentPage];
    final pageSurahs = _surahsOnPage(_currentPage, currentAyahs);
    int selectedSurahNum = pageSurahs.first.number;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final sheetBg = isDark ? const Color(0xFF141D2B) : const Color(0xFFFAF7F1);
    final textColor = isDark ? const Color(0xFFE8EEF4) : const Color(0xFF222B27);
    final subColor = isDark ? const Color(0xFF91A0B2) : const Color(0xFF5F6E67);

    bool onlyAyahSupported = forReciteReply;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: StatefulBuilder(
          builder: (sheetCtx, setSheetState) {
            final activeRec = forReciteReply ? _resolveAyahReciter() : _currentReciter;
            final currentSurah = _surahByNumber(selectedSurahNum);
            return Container(
              height: MediaQuery.of(sheetCtx).size.height * 0.74,
              decoration: BoxDecoration(
                color: sheetBg,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(
                  top: BorderSide(color: primary.withOpacity(0.55), width: 2.0),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 42,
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
                      Icon(
                        forReciteReply ? Icons.school_rounded : Icons.headphones_rounded,
                        color: forReciteReply ? const Color(0xFF0F766E) : primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          forReciteReply
                              ? 'قارئ الرد والمعلّم (للتصحيح والتلقين)'
                              : 'القراء والاستماع • سورة ${currentSurah.name}',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                            color: textColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (!forReciteReply) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (pageSurahs.length > 1) ...[
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Wrap(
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
                                                : textColor,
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
                              ),
                            ],
                            Row(
                              children: [
                                Expanded(
                                  child: ElevatedButton.icon(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: primary,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(vertical: 11),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    onPressed: () {
                                      Navigator.pop(ctx);
                                      unawaited(_playSurahInBackground(currentSurah.number));
                                    },
                                    icon: const Icon(Icons.play_circle_filled_rounded, size: 19),
                                    label: Text(
                                      'من بداية السورة',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12.2,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: OutlinedButton.icon(
                                    style: OutlinedButton.styleFrom(
                                      foregroundColor: primary,
                                      side: BorderSide(color: primary),
                                      padding: const EdgeInsets.symmetric(vertical: 11),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                    onPressed: () async {
                                      Navigator.pop(ctx);
                                      if (!_pageMemoryCache.containsKey(_currentPage)) {
                                        await _ensurePageLoaded(_currentPage);
                                      }
                                      final pageAyahs = _pageMemoryCache[_currentPage];
                                      final targetAyah = _firstAyahOfSurahOnPage(
                                        pageAyahs,
                                        selectedSurahNum,
                                      );
                                      if (targetAyah != null) {
                                        await _playAyah(targetAyah);
                                      }
                                    },
                                    icon: const Icon(Icons.auto_stories_rounded, size: 18),
                                    label: Text(
                                      'من هذه الصفحة',
                                      style: AppTheme.resolveFontStyle(
                                        widget.fontFamily,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12.2,
                                        color: primary,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              '«من بداية السورة» بث متواصل بلا تقطيع ويعمل في الخلفية • اضغط على أي قارئ للتشغيل فوراً',
                              textAlign: TextAlign.center,
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 10.6,
                                color: subColor,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          forReciteReply
                              ? 'اختر قارئ الرد (الحالي: ${activeRec.name}):'
                              : 'اختر القارئ (الحالي: ${activeRec.name}):',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontWeight: FontWeight.bold,
                            fontSize: 12.5,
                            color: subColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      ChoiceChip(
                        selected: !onlyAyahSupported,
                        label: Text(
                          'الكل (${_toArabicDigits(_reciters.length)})',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: !onlyAyahSupported ? Colors.white : textColor,
                          ),
                        ),
                        selectedColor: primary,
                        onSelected: (_) => setSheetState(() => onlyAyahSupported = false),
                      ),
                      ChoiceChip(
                        selected: onlyAyahSupported,
                        label: Text(
                          'يدعم آية بآية والتلقين (${_toArabicDigits(_reciters.where((r) => r.supportsAyah).length)})',
                          style: AppTheme.resolveFontStyle(
                            widget.fontFamily,
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: onlyAyahSupported ? Colors.white : textColor,
                          ),
                        ),
                        selectedColor: const Color(0xFF0F766E),
                        onSelected: (_) => setSheetState(() => onlyAyahSupported = true),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: Builder(
                      builder: (_) {
                        final visibleReciters = onlyAyahSupported
                            ? _reciters.where((r) => r.supportsAyah).toList()
                            : _reciters;
                        return ListView.separated(
                          itemCount: visibleReciters.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            color: primary.withOpacity(0.12),
                          ),
                          itemBuilder: (_, idx) {
                            final r = visibleReciters[idx];
                            final selected = forReciteReply
                                ? r.id == activeRec.id
                                : r.id == _selectedReciterId;
                            final hasCurrentSurah = forReciteReply
                                ? r.supportsAyah
                                : r.supportsSurah(currentSurah.number);
                            final String scopeLabel = r.isTeacher
                                ? 'معلم • سور وآية بآية وتلقين'
                                : (r.isComplete
                                    ? (r.supportsAyah
                                        ? 'مصحف كامل (١١٤) • سور وآية بآية'
                                        : 'مصحف كامل (١١٤) • سور كاملة فقط')
                                    : '${_toArabicDigits(r.surahCount)} سورة متوفرة • سور فقط');
                            final String riwayahSuffix =
                                r.riwayahLabel != 'حفص عن عاصم'
                                    ? ' • ${r.riwayahLabel}'
                                    : '';
                            final String availabilitySuffix = forReciteReply
                                ? (r.supportsAyah
                                    ? ''
                                    : ' • غير متاح للرد والتصحيح')
                                : (hasCurrentSurah ? '' : ' • غير متاح لهذه السورة');
                            return ListTile(
                              dense: true,
                              leading: CircleAvatar(
                                backgroundColor: (r.isTeacher
                                        ? const Color(0xFF0F766E)
                                        : primary)
                                    .withOpacity(selected ? 0.24 : 0.11),
                                child: Icon(
                                  r.isTeacher
                                      ? Icons.school_rounded
                                      : Icons.record_voice_over_rounded,
                                  color: hasCurrentSurah
                                      ? (r.isTeacher
                                          ? const Color(0xFF0F766E)
                                          : primary)
                                      : subColor,
                                  size: 19,
                                ),
                              ),
                              title: Text(
                                r.name,
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontWeight:
                                      selected ? FontWeight.bold : FontWeight.w600,
                                  fontSize: 13.8,
                                  color: selected
                                      ? (forReciteReply ? const Color(0xFF0F766E) : primary)
                                      : (hasCurrentSurah ? textColor : subColor),
                                ),
                              ),
                              subtitle: Text(
                                '$scopeLabel$riwayahSuffix$availabilitySuffix',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 11,
                                  color: !hasCurrentSurah
                                      ? Colors.orange.shade700
                                      : (r.supportsAyah
                                          ? const Color(0xFF0F766E)
                                          : subColor),
                                ),
                              ),
                              trailing: selected
                                  ? Icon(
                                      Icons.check_circle_rounded,
                                      color: forReciteReply
                                          ? const Color(0xFF0F766E)
                                          : primary,
                                    )
                                  : null,
                              onTap: () async {
                                if (forReciteReply) {
                                  if (!r.supportsAyah) {
                                    if (mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          behavior: SnackBarBehavior.floating,
                                          duration: const Duration(seconds: 2),
                                          content: Text(
                                            'هذا القارئ يدعم السور الكاملة فقط — اختر قارئاً يدعم آية بآية والتلقين',
                                            style: AppTheme.resolveFontStyle(
                                              widget.fontFamily,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      );
                                    }
                                    return;
                                  }
                                  setState(() {
                                    _reciteReplyReciterId = r.id;
                                    _lastAyahReciterId = r.id;
                                  });
                                  await _prefs?.setString(_prefReciteReplyReciterId, r.id);
                                  await _prefs?.setString(_prefAyahFallbackReciterId, r.id);
                                  onReplyReciterChanged?.call();
                                  if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                                  return;
                                }
                                setState(() {
                                  _selectedReciterId = r.id;
                                  if (r.supportsAyah) {
                                    _lastAyahReciterId = r.id;
                                  }
                                });
                                await _prefs?.setString(_prefReciterId, r.id);
                                if (r.supportsAyah) {
                                  await _prefs?.setString(
                                    _prefAyahFallbackReciterId,
                                    r.id,
                                  );
                                }
                                final _QuranAyah? activeAyah = _playingAyah;
                                final int? activeSurah = _playingSurahNumber;
                                if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                                if (activeAyah != null) {
                                  unawaited(_playAyah(activeAyah));
                                } else if (activeSurah != null) {
                                  await _stopSurahPlayback();
                                  unawaited(_playSurahInBackground(activeSurah));
                                } else if (r.supportsAyah) {
                                  if (!_pageMemoryCache.containsKey(_currentPage)) {
                                    await _ensurePageLoaded(_currentPage);
                                  }
                                  final targetAyah = _firstAyahOfSurahOnPage(
                                    _pageMemoryCache[_currentPage],
                                    selectedSurahNum,
                                  );
                                  if (targetAyah != null) {
                                    unawaited(_playAyah(targetAyah));
                                  } else {
                                    unawaited(_playSurahInBackground(selectedSurahNum));
                                  }
                                } else {
                                  unawaited(_playSurahInBackground(selectedSurahNum));
                                }
                              },
                            );
                          },
                        );
                      },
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

  void _schedulePageReadDwell(int page) {
    _readDwellTimer?.cancel();
    if (_pagesReadSet.contains(page)) return;
    _readDwellTimer = Timer(const Duration(seconds: 8), () {
      if (!mounted || _currentPage != page) return;
      unawaited(_markPageRead(page));
    });
  }

  Future<void> _markPageRead(int page) async {
    if (_pagesReadSet.contains(page)) return;
    if (!_pageMemoryCache.containsKey(page)) {
      await _ensurePageLoaded(page);
    }
    final ayahs = _pageMemoryCache[page];
    if (ayahs == null || ayahs.isEmpty) return;
    if (_pagesReadSet.contains(page)) return;

    _pagesReadSet.add(page);
    _lifetimePagesRead++;
    _totalAyahsRead += ayahs.length;

    bool completedKhatmah = false;
    if (_pagesReadSet.length >= _totalPages) {
      _khatmahCount++;
      _pagesReadSet.clear();
      completedKhatmah = true;
    }

    await _persistReadingProgress();
    if (!mounted) return;
    setState(() {});
    if (completedKhatmah) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 4),
          content: Text(
            'تبارك الله! أتممت الختمة رقم ${_toArabicDigits(_khatmahCount)} 🎉 — بدأت ختمة جديدة تلقائياً',
          ),
        ),
      );
    }
  }

  Future<void> _togglePageRead(int page) async {
    if (!_pageMemoryCache.containsKey(page)) {
      await _ensurePageLoaded(page);
    }
    final ayahs = _pageMemoryCache[page];
    final countOnPage = ayahs?.length ?? 0;
    final bool wasRead = _pagesReadSet.contains(page);
    bool completedKhatmah = false;

    if (wasRead) {
      _pagesReadSet.remove(page);
      _lifetimePagesRead = math.max(0, _lifetimePagesRead - 1);
      _totalAyahsRead = math.max(0, _totalAyahsRead - countOnPage);
    } else if (countOnPage > 0) {
      _pagesReadSet.add(page);
      _lifetimePagesRead++;
      _totalAyahsRead += countOnPage;
      if (_pagesReadSet.length >= _totalPages) {
        _khatmahCount++;
        _pagesReadSet.clear();
        completedKhatmah = true;
      }
    } else {
      return;
    }

    await _persistReadingProgress();
    if (!mounted) return;
    setState(() {});
    HapticFeedback.selectionClick();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: Duration(milliseconds: completedKhatmah ? 3600 : 1600),
        content: Text(
          completedKhatmah
              ? 'تبارك الله! أتممت الختمة رقم ${_toArabicDigits(_khatmahCount)} 🎉 — بدأت ختمة جديدة'
              : wasRead
                  ? 'تم إلغاء تسجيل صفحة ${_toArabicDigits(page)} كمقروءة'
                  : 'تم تسجيل صفحة ${_toArabicDigits(page)} مقروءة ✓ (${_pagesReadSet.length} / 604)',
        ),
      ),
    );
  }

  Future<void> _persistReadingProgress() async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    _prefs = prefs;
    await prefs.setStringList(
      _prefPagesReadSet,
      _pagesReadSet.map((p) => p.toString()).toList(),
    );
    await prefs.setInt(_prefTotalAyahsRead, _totalAyahsRead);
    await prefs.setInt(_prefKhatmahCount, _khatmahCount);
    await prefs.setInt(_prefLifetimePagesRead, _lifetimePagesRead);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _readDwellTimer?.cancel();
    _reciteRestartTimer?.cancel();
    _talqeenPauseTimer?.cancel();
    _correctionClipTimer?.cancel();
    _fontSaveDebounce?.cancel();
    _eyeDimSaveDebounce?.cancel();
    _reciteSessionId++;
    _setKeepScreenOn(false);
    _ayahCompleteSub?.cancel();
    _surahAudioSub?.cancel();
    unawaited(OfflineQuranAsrService.instance.stopListening());
    unawaited(_speech.cancel());
    _ayahPlayer.dispose();
    for (final rec in _ayahRecognizers.values) {
      rec.dispose();
    }
    _ayahRecognizers.clear();
    for (final rec in _ayahLongRecognizers.values) {
      rec.dispose();
    }
    _ayahLongRecognizers.clear();
    for (final rec in _wordRecognizers.values) {
      rec.dispose();
    }
    _wordRecognizers.clear();
    _pageController?.dispose();
    super.dispose();
  }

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
      setState(() {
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
    setState(() {
      if (_selectedAyah?.key == ayah.key) {
        _selectedAyah = null;
      } else {
        _selectedAyah = ayah;
      }
    });
  }

  void _putPageMemoryCache(int page, List<_QuranAyah> ayahs) {
    _pageMemoryCache.remove(page);
    _pageMemoryCache[page] = ayahs;
    // نُقيّد حجم الكاش في الذاكرة فقط عند التحميل الشبكي (وليس عند تحميل المصحف المحلي الكامل)
    if (_offlinePages == null) {
      while (_pageMemoryCache.length > _maxCachedPages) {
        final oldestKey = _pageMemoryCache.keys.firstWhere(
          (p) => (p - _currentPage).abs() > 2,
          orElse: () => _pageMemoryCache.keys.first,
        );
        if (oldestKey == page) break;
        _pageMemoryCache.remove(oldestKey);
      }
    }
  }

  void _scheduleFontSave(double value) {
    _fontSaveDebounce?.cancel();
    _fontSaveDebounce = Timer(const Duration(milliseconds: 280), () {
      _prefs?.setDouble(_prefFontSize, value);
    });
  }

  void _scheduleEyeDimSave(double value) {
    _eyeDimSaveDebounce?.cancel();
    _eyeDimSaveDebounce = Timer(const Duration(milliseconds: 280), () {
      _prefs?.setDouble(_prefEyeDim, value);
    });
  }

  Future<void> _ensurePageLoaded(int page, {bool forceRetry = false}) async {
    if (page < 1 || page > _totalPages) return;
    if (_offlinePages != null && _offlinePages!.containsKey(page)) {
      _putPageMemoryCache(page, _offlinePages![page]!);
      return;
    }
    if (!forceRetry && _pageMemoryCache.containsKey(page)) {
      return;
    }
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
          try {
            final list = jsonDecode(cached);
            if (list is List && list.isNotEmpty) {
              final parsed = list
                  .whereType<Map>()
                  .map((m) => _QuranAyah.fromJson(Map<String, dynamic>.from(m)))
                  .toList();
              if (parsed.isNotEmpty) {
                _putPageMemoryCache(page, parsed);
                _pageErrors.remove(page);
                if (mounted) setState(() {});
                return;
              }
            }
          } catch (_) {
            // إذا تلف الكاش المحلي للصفحة نعيد جلبها من الخادم
            await prefs.remove('$_prefCachePrefix$page');
          }
        }
      }

      final uri = Uri.parse('https://api.alquran.cloud/v1/page/$page/quran-uthmani');
      final res = await http.get(uri).timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        throw HttpException('HTTP ${res.statusCode}', uri: uri);
      }
      final body = jsonDecode(res.body);
      final rawAyahs = body['data']?['ayahs'];
      if (rawAyahs is! List || rawAyahs.isEmpty) {
        throw const FormatException('بيانات الصفحة غير مكتملة');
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

      _putPageMemoryCache(page, ayahs);
      _pageErrors.remove(page);
      unawaited(_persistPageCache(prefs, page, ayahs));
      if (mounted) setState(() {});
    } on TimeoutException {
      _pageErrors[page] =
          'انتهت مهلة الاتصال بالخادم.\nتحقق من جودة الإنترنت ثم أعد المحاولة.';
      if (mounted) setState(() {});
    } on SocketException {
      _pageErrors[page] =
          'لا يوجد اتصال بالإنترنت حالياً.\nتحقق من الشبكة أو تأكد من إضافة ملف المصحف المحلي.';
      if (mounted) setState(() {});
    } on FormatException {
      _pageErrors[page] =
          'تعذر تحليل بيانات الصفحة.\nأعد المحاولة بعد قليل.';
      if (mounted) setState(() {});
    } catch (_) {
      _pageErrors[page] =
          'تعذر تحميل الصفحة من الخادم.\nتحقق من الاتصال بالإنترنت ثم أعد المحاولة.';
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

  Future<void> _ensureOfflineTafsirLoaded() async {
    if (_offlineTafsir != null) return;
    if (_offlineTafsirLoadFuture != null) {
      await _offlineTafsirLoadFuture;
      return;
    }
    if (_offlineTafsirLoadAttempted) return;
    _offlineTafsirLoadAttempted = true;
    final loader = () async {
      try {
        final bd = await rootBundle.load(_offlineTafsirAssetPath);
        final compressed = bd.buffer.asUint8List(bd.offsetInBytes, bd.lengthInBytes);
        final decoded = await compute(_decodeOfflineTafsirGzip, compressed);
        if (decoded != null && decoded.isNotEmpty) {
          _offlineTafsir = decoded;
        }
      } catch (_) {
      } finally {
        _offlineTafsirLoadFuture = null;
      }
    }();
    _offlineTafsirLoadFuture = loader;
    await loader;
  }

  Future<String> _fetchTafsir(_QuranAyah ayah, _TafsirSource source) async {
    if (source.supportsOffline) {
      await _ensureOfflineTafsirLoaded();
      final surahList = _offlineTafsir?[ayah.surahNumber.toString()];
      final idx = ayah.numberInSurah - 1;
      if (surahList != null && idx >= 0 && idx < surahList.length) {
        final offlineText = surahList[idx].trim();
        if (offlineText.isNotEmpty) return offlineText;
      }
    }

    final prefs = _prefs ?? await SharedPreferences.getInstance();
    final cacheKey = '$_prefTafsirPrefix${source.id}_${ayah.key}';
    final cached = prefs.getString(cacheKey);
    if (cached != null && cached.isNotEmpty) return cached;

    final uri = Uri.parse(
      'https://api.alquran.cloud/v1/ayah/${ayah.surahNumber}:${ayah.numberInSurah}/${source.id}',
    );
    final res = await http.get(uri).timeout(const Duration(seconds: 12));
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
    unawaited(_markPageRead(page));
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

  void _jumpToPage(int page, {_QuranAyah? selectAyah, bool animate = false}) {
    final target = page.clamp(1, _totalPages);
    setState(() {
      _currentPage = target;
      _selectedAyah = selectAyah;
    });
    if (animate && _pageController != null && _pageController!.hasClients) {
      unawaited(
        _pageController!.animateToPage(
          target - 1,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeInOutCubic,
        ),
      );
    } else {
      _pageController?.jumpToPage(target - 1);
    }
    _prefs?.setInt(_prefLastPage, target);
    unawaited(_ensurePageLoaded(target));
    if (target + 1 <= _totalPages) unawaited(_ensurePageLoaded(target + 1));
    if (target - 1 >= 1) unawaited(_ensurePageLoaded(target - 1));
    _disposeRecognizersOutsideWindow(target);
    _schedulePageReadDwell(target);
  }

  Future<void> _saveAndScheduleQuranWird(Color calmPrimary) async {
    final prefs = _prefs ?? await SharedPreferences.getInstance();
    await prefs.setBool(_prefWirdEnabled, _wirdEnabled);
    await prefs.setInt(_prefWirdHour, _wirdTime.hour);
    await prefs.setInt(_prefWirdMinute, _wirdTime.minute);
    await prefs.setString(_prefWirdGoal, _wirdGoal);

    await NotificationService.scheduleQuranWirdReminder(
      enabled: _wirdEnabled,
      hour: _wirdTime.hour,
      minute: _wirdTime.minute,
      goal: _wirdGoal,
      page: _bookmarkPage ?? _currentPage,
      // ملاحظة: نبقي .value للتوافق التام مع Flutter 3.24.5 المستخدم في GitHub Actions (toARGB32 أُضيفت في 3.27).
      colorValue: calmPrimary.value,
    );
  }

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
                          setState(() {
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
                        setState(() {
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
                                setState(() => _tafsirSource = src);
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

  List<_QuranSearchResult> _searchOffline(String query) {
    final all = _offlineAllAyahs;
    if (all == null || all.isEmpty) return const [];
    final q = _normalizeSearchText(query);
    if (q.length < 2) return const [];
    final results = <_QuranSearchResult>[];
    for (final a in all) {
      if (_normalizeSearchText(a.text).contains(q)) {
        results.add(
          _QuranSearchResult(
            surahNumber: a.surahNumber,
            surahName: a.surahName,
            numberInSurah: a.numberInSurah,
            page: a.page,
            text: _cleanAyahText(a),
          ),
        );
        if (results.length >= 60) break;
      }
    }
    return results;
  }

  void _openMenuSheet({int initialTab = 0}) {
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
                                              tooltip: 'استماع للسورة كاملة',
                                              icon: Icon(
                                                Icons.headphones_rounded,
                                                size: 19,
                                                color: primary,
                                              ),
                                              onPressed: () {
                                                Navigator.pop(sheetCtx);
                                                unawaited(_playSurahInBackground(s.number));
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
                                        setState(() => _fontSize = v);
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
                                        setState(() => _eyeDimLevel = v);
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
                                            setState(() => _bookmarkShape = shape);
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
                                        setState(() => _wirdEnabled = v);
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
                                            setState(() => _wirdTime = picked);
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
                                              setState(() => _wirdGoal = g);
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
      onTap: () => setState(() => _showChrome = !_showChrome),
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
                onPressed: () => setState(() => _selectedAyah = null),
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
          setState(() => _reciteBarAtTop = true);
        } else if (v > 220 && _reciteBarAtTop) {
          setState(() => _reciteBarAtTop = false);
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
                  onTap: () => setState(() => _reciteBarAtTop = !_reciteBarAtTop),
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
                    setState(() {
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = _calmThemeAccent(theme.colorScheme.primary);
    final barColor = _isMadinah ? _madinahFrameDark : primary;
    final currentAyahs = _pageMemoryCache[_currentPage];
    final currentSurah = _surahForPage(_currentPage, currentAyahs);
    final isBookmarkedHere = _bookmarkPage == _currentPage;
    final hasActiveAudio = _playingAyah != null || _playingSurahNumber != null;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: _activePaperColor,
        body: SafeArea(
          child: Listener(
            onPointerDown: (e) {
              _activePointers[e.pointer] = e.position;
              if (_activePointers.length == 2) {
                final pts = _activePointers.values.toList();
                _pinchBaseDist = (pts[0] - pts[1]).distance;
                _pinchBaseFont = _fontSize;
                setState(() => _isPinching = true);
              }
            },
            onPointerMove: (e) {
              if (!_activePointers.containsKey(e.pointer)) return;
              _activePointers[e.pointer] = e.position;
              if (_activePointers.length == 2 &&
                  _pinchBaseDist != null &&
                  _pinchBaseFont != null &&
                  _pinchBaseDist! > 12) {
                final pts = _activePointers.values.toList();
                final dist = (pts[0] - pts[1]).distance;
                final nextSize = (_pinchBaseFont! * (dist / _pinchBaseDist!))
                    .clamp(17.0, 40.0);
                if ((nextSize - _fontSize).abs() > 0.25) {
                  setState(() => _fontSize = nextSize);
                }
              }
            },
            onPointerUp: (e) {
              _activePointers.remove(e.pointer);
              if (_activePointers.length < 2 && _isPinching) {
                _pinchBaseDist = null;
                _pinchBaseFont = null;
                setState(() => _isPinching = false);
                _fontSaveDebounce?.cancel();
                _prefs?.setDouble(_prefFontSize, _fontSize);
              }
            },
            onPointerCancel: (e) {
              _activePointers.remove(e.pointer);
              if (_activePointers.length < 2 && _isPinching) {
                _pinchBaseDist = null;
                _pinchBaseFont = null;
                setState(() => _isPinching = false);
                _fontSaveDebounce?.cancel();
                _prefs?.setDouble(_prefFontSize, _fontSize);
              }
            },
            child: Stack(
              children: [
                if (!_prefsLoaded || _pageController == null)
                  Center(child: CircularProgressIndicator(color: primary))
                else
                  PageView.builder(
                    controller: _pageController,
                    physics: _isPinching
                        ? const NeverScrollableScrollPhysics()
                        : null,
                    itemCount: _totalPages,
                    onPageChanged: (index) {
                      final p = index + 1;
                      setState(() {
                        _currentPage = p;
                        _selectedAyah = null;
                      });
                      _prefs?.setInt(_prefLastPage, p);
                      unawaited(_ensurePageLoaded(p));
                      if (p + 1 <= _totalPages) unawaited(_ensurePageLoaded(p + 1));
                      if (p - 1 >= 1) unawaited(_ensurePageLoaded(p - 1));
                      _disposeRecognizersOutsideWindow(p);
                      _schedulePageReadDwell(p);
                    },
                    itemBuilder: (_, index) => _buildMushafPage(index + 1, primary),
                  ),

                if (_eyeDimLevel > 0.001)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: Container(
                        color: const Color(0xFF4A3820).withOpacity(_eyeDimLevel),
                      ),
                    ),
                  ),

                AnimatedPositioned(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  top: _showChrome ? 0 : -72,
                  left: 0,
                  right: 0,
                  child: Material(
                    color: barColor.withOpacity(0.96),
                    elevation: 3,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      child: Row(
                        children: [
                          if (!widget.isEmbeddedTab)
                            IconButton(
                              tooltip: 'رجوع',
                              icon: const Icon(Icons.arrow_forward_rounded, color: Colors.white),
                              onPressed: () => Navigator.of(context).pop(),
                            )
                          else
                            const SizedBox(width: 8),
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
                                  _isReciteMode
                                      ? 'ص ${_toArabicDigits(_currentPage)} • جزء ${_toArabicDigits(_juzForPage(_currentPage))} • ${_reciteScopeMode == _ReciteScopeMode.talqeen ? 'تلقين' : 'تسميع'}'
                                      : 'ص ${_toArabicDigits(_currentPage)} • جزء ${_toArabicDigits(_juzForPage(_currentPage))}',
                                  style: AppTheme.resolveFontStyle(
                                    widget.fontFamily,
                                    fontSize: 11,
                                    color: Colors.white.withOpacity(0.9),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => unawaited(
                              _setMushafStyle(
                                _isMadinah
                                    ? _MushafStyle.classic
                                    : _MushafStyle.madinah,
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.18),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: Colors.white.withOpacity(0.45),
                                ),
                              ),
                              child: Text(
                                _isMadinah ? 'المدينة' : 'ملوّن',
                                style: AppTheme.resolveFontStyle(
                                  widget.fontFamily,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'التسميع والتلقين',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.mic_rounded,
                              color: _isReciteMode
                                  ? const Color(0xFF6EE7B7)
                                  : Colors.white,
                            ),
                            onPressed: () => _openReciteSettingsSheet(primary),
                          ),
                          IconButton(
                            tooltip: 'القراء والاستماع',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              hasActiveAudio
                                  ? Icons.graphic_eq_rounded
                                  : Icons.headphones_rounded,
                              color: Colors.white,
                            ),
                            onPressed: () => _openAudioReciterSheet(primary),
                          ),
                          IconButton(
                            tooltip: 'بحث في القرآن',
                            icon: const Icon(Icons.search_rounded, color: Colors.white),
                            onPressed: () => _openMenuSheet(initialTab: 2),
                          ),
                          IconButton(
                            tooltip: 'وضع علامة المصحف',
                            icon: Icon(
                              isBookmarkedHere
                                  ? Icons.bookmark_rounded
                                  : Icons.bookmark_border_rounded,
                              color: Colors.white,
                            ),
                            onPressed: () => _saveBookmark(_currentPage, null),
                          ),
                          IconButton(
                            tooltip: 'الفهرس والضبط',
                            icon: const Icon(Icons.tune_rounded, color: Colors.white),
                            onPressed: () => _openMenuSheet(initialTab: 0),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                if (_isReciteMode)
                  Positioned(
                    top: _reciteBarAtTop ? (_showChrome ? 64 : 12) : null,
                    bottom: _reciteBarAtTop ? null : (_selectedAyah != null ? 74 : 12),
                    left: 12,
                    right: 12,
                    child: _buildReciteMiniBar(primary),
                  )
                else if (hasActiveAudio)
                  Positioned(
                    bottom: _selectedAyah != null ? 74 : 12,
                    left: 12,
                    right: 12,
                    child: _buildAudioMiniBar(primary),
                  ),

                if (_pointPopSeq > 0 && _pointPopText.isNotEmpty)
                  Positioned(
                    top: _reciteBarAtTop ? (_showChrome ? 196 : 148) : null,
                    bottom: _reciteBarAtTop ? null : (_selectedAyah != null ? 210 : 152),
                    left: 0,
                    right: 0,
                    child: IgnorePointer(
                      child: Center(
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey<int>(_pointPopSeq),
                          tween: Tween<double>(begin: 0.0, end: 1.0),
                          duration: const Duration(milliseconds: 950),
                          curve: Curves.easeOutCubic,
                          builder: (context, t, child) {
                            final double opacity = t < 0.25
                                ? (t / 0.25)
                                : (1.0 - ((t - 0.25) / 0.75)).clamp(0.0, 1.0);
                            return Opacity(
                              opacity: opacity * 0.88,
                              child: Transform.translate(
                                offset: Offset(0, -46 * t),
                                child: Transform.scale(
                                  scale: 0.88 + 0.16 * (t < 0.35 ? t / 0.35 : 1.0),
                                  child: child,
                                ),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                            decoration: BoxDecoration(
                              color: const Color(0xFFD97706).withOpacity(0.18),
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(
                                color: const Color(0xFFFDE68A).withOpacity(0.45),
                              ),
                            ),
                            child: Text(
                              _pointPopText,
                              style: AppTheme.resolveFontStyle(
                                widget.fontFamily,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: const Color(0xFFD97706),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),

                if (_selectedAyah != null)
                  Positioned(
                    bottom: 12,
                    left: 12,
                    right: 12,
                    child: Center(
                      child: _buildSelectedAyahActionBar(_selectedAyah!, primary),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AyahMarkerPainter extends CustomPainter {
  final Color color;
  final String numberText;
  final bool isMadinah;

  const _AyahMarkerPainter({
    required this.color,
    required this.numberText,
    this.isMadinah = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.46;

    final outerStrokeColor =
        isMadinah ? const Color(0xFF5A3B1E) : color.withOpacity(0.86);
    final fillTint = isMadinah
        ? const Color(0xFFE7C983)
        : color.withOpacity(0.12);
    final innerRingColor = isMadinah
        ? const Color(0xFF9C7233)
        : const Color(0xFFB59449).withOpacity(0.75);
    final centerPaper =
        isMadinah ? const Color(0xFFFDF8EB) : const Color(0xFFFAF6EE).withOpacity(0.85);

    final rosette = Path();
    const lobes = 8;
    for (int i = 0; i < lobes * 2; i++) {
      final radius = i.isEven ? r : r * 0.78;
      final angle = -math.pi / 2 + i * (math.pi / lobes);
      final x = center.dx + radius * math.cos(angle);
      final y = center.dy + radius * math.sin(angle);
      if (i == 0) {
        rosette.moveTo(x, y);
      } else {
        rosette.lineTo(x, y);
      }
    }
    rosette.close();

    canvas.drawPath(
      rosette,
      Paint()
        ..color = fillTint
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      rosette,
      Paint()
        ..color = outerStrokeColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = isMadinah ? 1.25 : 1.15,
    );

    canvas.drawCircle(
      center,
      r * 0.62,
      Paint()
        ..color = centerPaper
        ..style = PaintingStyle.fill,
    );
    canvas.drawCircle(
      center,
      r * 0.62,
      Paint()
        ..color = innerRingColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8,
    );

    if (isMadinah) {
      final dotPaint = Paint()..color = outerStrokeColor;
      for (int i = 0; i < 8; i++) {
        final angle = -math.pi / 2 + i * (math.pi / 4);
        final dx = center.dx + (r * 0.88) * math.cos(angle);
        final dy = center.dy + (r * 0.88) * math.sin(angle);
        canvas.drawCircle(Offset(dx, dy), 0.75, dotPaint);
      }
    }

    final tp = TextPainter(
      text: TextSpan(
        text: numberText,
        style: TextStyle(
          fontSize: (size.height * 0.34).clamp(8.5, 13.5),
          fontWeight: FontWeight.bold,
          color: isMadinah ? const Color(0xFF111111) : const Color(0xFF1F2220),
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
      old.color != color ||
      old.numberText != numberText ||
      old.isMadinah != isMadinah;
}

class _SurahHeaderBannerPainter extends CustomPainter {
  final Color primary;
  final Color accent;
  final Color paperColor;

  const _SurahHeaderBannerPainter({
    required this.primary,
    required this.accent,
    this.paperColor = const Color(0xFFFAF6EE),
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
    canvas.drawRRect(bgRect, Paint()..color = primary.withOpacity(0.10));
    canvas.drawRRect(
      bgRect,
      Paint()
        ..color = primary.withOpacity(0.72)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.35,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(5, 6, w - 10, h - 12),
        const Radius.circular(6),
      ),
      Paint()
        ..color = accent.withOpacity(0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9,
    );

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
          ..strokeWidth = 1.05,
      );
      canvas.drawCircle(Offset(cx, midY), 4.0, Paint()..color = paperColor);
      canvas.drawCircle(Offset(cx, midY), 2.1, Paint()..color = primary);
    }

    final centerRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(50, 5, w - 100, h - 10),
      const Radius.circular(6),
    );
    canvas.drawRRect(centerRect, Paint()..color = paperColor);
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
      old.primary != primary ||
      old.accent != accent ||
      old.paperColor != paperColor;
}

class _AnimatedHangingBookmark3D extends StatefulWidget {
  final _BookmarkShape shape;
  final Color primary;
  final double restHeight;

  const _AnimatedHangingBookmark3D({
    super.key,
    required this.shape,
    required this.primary,
    required this.restHeight,
  });

  @override
  State<_AnimatedHangingBookmark3D> createState() =>
      _AnimatedHangingBookmark3DState();
}

class _AnimatedHangingBookmark3DState extends State<_AnimatedHangingBookmark3D>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1150),
    )..forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _ctrl,
        builder: (context, child) {
          final t = _ctrl.value;
          final dropT = Curves.easeOutCubic.transform(t);
          final sway = math.sin(t * math.pi * 3.5) * (1.0 - t) * 0.085;
          final currentHeight = (46.0 + (widget.restHeight - 46.0) * dropT);
          return Transform.rotate(
            angle: sway,
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: 30,
              height: currentHeight,
              child: CustomPaint(
                painter: _HangingBookmark3DPainter(
                  shape: widget.shape,
                  primary: widget.primary,
                  longCord: true,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _HangingBookmark3DPainter extends CustomPainter {
  final _BookmarkShape shape;
  final Color primary;
  final bool longCord;

  const _HangingBookmark3DPainter({
    required this.shape,
    required this.primary,
    this.longCord = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = w / 2;
    final darkShade = Color.lerp(primary, Colors.black, 0.36)!;
    final lightShade = Color.lerp(primary, Colors.white, 0.42)!;
    final gold = const Color(0xFFC5A254);

    final cordBottom = longCord ? math.max(18.0, h - 40.0) : h * 0.40;
    canvas.drawLine(
      Offset(cx + 1.5, 4),
      Offset(cx + 1.5, cordBottom),
      Paint()
        ..color = Colors.black.withOpacity(0.24)
        ..strokeWidth = 2.7
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      Offset(cx, 2),
      Offset(cx, cordBottom),
      Paint()
        ..shader = LinearGradient(
          colors: <Color>[lightShade, primary, darkShade],
        ).createShader(Rect.fromLTWH(cx - 2, 0, 4, cordBottom))
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round,
    );

    canvas.drawCircle(
      Offset(cx, cordBottom),
      3.8,
      Paint()
        ..shader = RadialGradient(
          colors: <Color>[const Color(0xFFFFF3C4), gold, const Color(0xFF7D6224)],
        ).createShader(Rect.fromCircle(center: Offset(cx, cordBottom), radius: 3.8)),
    );

    final topY = cordBottom + 2;
    final charmH = h - topY - 4;
    final charmCenter = Offset(cx, topY + charmH * 0.48);
    final charmR = math.min(w * 0.42, charmH * 0.48);

    final bodyShader = LinearGradient(
      begin: Alignment.topRight,
      end: Alignment.bottomLeft,
      colors: <Color>[lightShade, primary, darkShade],
      stops: const <double>[0.0, 0.5, 1.0],
    );

    void drawWithShadow(Path path) {
      canvas.drawShadow(path, Colors.black.withOpacity(0.58), 4.5, true);
      canvas.drawPath(
        path,
        Paint()..shader = bodyShader.createShader(path.getBounds()),
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = gold.withOpacity(0.82)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.95,
      );
    }

    switch (shape) {
      case _BookmarkShape.ribbon:
        final rw = w * 0.62;
        final path = Path()
          ..moveTo(cx - rw / 2, topY)
          ..lineTo(cx + rw / 2, topY)
          ..lineTo(cx + rw / 2, h - 4)
          ..lineTo(cx, h - 13)
          ..lineTo(cx - rw / 2, h - 4)
          ..close();
        drawWithShadow(path);
        canvas.drawLine(
          Offset(cx - rw * 0.12, topY + 2),
          Offset(cx - rw * 0.12, h - 15),
          Paint()
            ..color = Colors.white.withOpacity(0.32)
            ..strokeWidth = 2.1,
        );
        break;
      case _BookmarkShape.tassel:
        final headRect = Rect.fromCenter(
          center: Offset(cx, topY + 6),
          width: charmR * 0.95,
          height: charmR * 0.72,
        );
        drawWithShadow(Path()..addOval(headRect));
        final tasselTop = topY + 11;
        final tasselBottom = h - 3;
        final tasselPath = Path()
          ..moveTo(cx - 5, tasselTop)
          ..lineTo(cx + 5, tasselTop)
          ..lineTo(cx + charmR * 0.92, tasselBottom)
          ..quadraticBezierTo(cx, tasselBottom + 3, cx - charmR * 0.92, tasselBottom)
          ..close();
        drawWithShadow(tasselPath);
        for (int i = -2; i <= 2; i++) {
          final bx = cx + i * (charmR * 0.30);
          canvas.drawLine(
            Offset(cx + i * 1.4, tasselTop + 1),
            Offset(bx, tasselBottom - 1),
            Paint()
              ..color = i.isEven
                  ? Colors.white.withOpacity(0.30)
                  : Colors.black.withOpacity(0.20)
              ..strokeWidth = 0.95,
          );
        }
        canvas.drawRect(
          Rect.fromCenter(center: Offset(cx, tasselTop + 1), width: 11, height: 3.0),
          Paint()..color = gold,
        );
        break;
      case _BookmarkShape.crescent:
        final outer = Path()
          ..addOval(Rect.fromCircle(center: charmCenter, radius: charmR));
        final inner = Path()
          ..addOval(
            Rect.fromCircle(
              center: Offset(charmCenter.dx - charmR * 0.34, charmCenter.dy - charmR * 0.14),
              radius: charmR * 0.80,
            ),
          );
        drawWithShadow(Path.combine(PathOperation.difference, outer, inner));
        canvas.drawCircle(
          Offset(charmCenter.dx + charmR * 0.12, charmCenter.dy - charmR * 0.1),
          2.2,
          Paint()..color = const Color(0xFFFFEBA8),
        );
        break;
      case _BookmarkShape.star:
        final path = Path();
        final outerR = charmR * 1.05;
        final innerR = charmR * 0.56;
        for (int i = 0; i < 16; i++) {
          final r = i.isEven ? outerR : innerR;
          final a = -math.pi / 2 + i * math.pi / 8;
          final x = charmCenter.dx + r * math.cos(a);
          final y = charmCenter.dy + r * math.sin(a);
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
        }
        path.close();
        drawWithShadow(path);
        canvas.drawCircle(
          charmCenter,
          charmR * 0.28,
          Paint()
            ..shader = RadialGradient(
              colors: <Color>[Colors.white.withOpacity(0.92), gold],
            ).createShader(Rect.fromCircle(center: charmCenter, radius: charmR * 0.28)),
        );
        break;
      case _BookmarkShape.lantern:
        final path = Path()
          ..moveTo(cx, topY)
          ..lineTo(cx + charmR * 0.92, charmCenter.dy)
          ..lineTo(cx, h - 4)
          ..lineTo(cx - charmR * 0.92, charmCenter.dy)
          ..close();
        drawWithShadow(path);
        final facet = Path()
          ..moveTo(cx, topY + 2)
          ..lineTo(cx + charmR * 0.5, charmCenter.dy)
          ..lineTo(cx, h - 6)
          ..lineTo(cx - charmR * 0.25, charmCenter.dy)
          ..close();
        canvas.drawPath(facet, Paint()..color = Colors.white.withOpacity(0.24));
        canvas.drawCircle(
          charmCenter,
          3.3,
          Paint()..color = const Color(0xFFFFF3C4),
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _HangingBookmark3DPainter old) =>
      old.shape != shape || old.primary != primary || old.longCord != longCord;
}
