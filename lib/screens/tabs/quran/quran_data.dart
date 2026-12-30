part of '../quran_tab.dart';

// الثوابت ومفاتيح الحفظ وقائمة القراء والسور والأجزاء وذاكرة الحزمة المحلية

const int _totalPages = 604;
const int _maxCachedPages = 120;
const String _offlineAssetPath = 'assets/quran/quran_uthmani.json.gz';
const String _offlineTafsirAssetPath = 'assets/quran/tafsir_muyassar.json.gz';
const String _madinahLayoutAssetPath = 'assets/quran/madinah_15lines_layout.json.gz';
Map<String, List<String>>? _offlineTafsir;
bool _offlineTafsirLoadAttempted = false;
Future<void>? _offlineTafsirLoadFuture;
List<List<_MadinahLineSpec>>? _madinahLayoutPages;
Map<int, _MadinahWordToken>? _madinahWordTokens;
bool _madinahLayoutLoadAttempted = false;
bool _madinahLayoutReady = false;

// صور صفحات مصحف المدينة الرسمية الملوّن المزخرف (604 صفحة WebP مضغوطة عالية الوضوح ~43 ميجا فقط — تُحمّل بصمت لمرة واحدة فقط وتعمل بعدها بدون إنترنت، ولا تزيد حجم التطبيق في المتجر)
const String _officialPagesCompressedPrefix =
    'https://wsrv.nl/?url=cdn.jsdelivr.net/gh/AhmedMohamedGaber/motakafi-mushaf@main/images/hafs/';
const String _officialPagesCompressedSuffix = '&w=480&q=40&output=webp';
const String _officialPagesCdnBase =
    'https://cdn.jsdelivr.net/gh/AhmedMohamedGaber/motakafi-mushaf@main/images/hafs';
const String _officialPagesFallbackBase =
    'https://raw.githubusercontent.com/AhmedMohamedGaber/motakafi-mushaf/main/images/hafs';
const String _prefOfficialPagesDone = 'quran_official_pages_done_v1';
Directory? _officialPagesDir;
final Set<int> _officialPagesCached = <int>{};
final Set<int> _officialPagesInFlight = <int>{};
bool _officialPagesBgRunning = false;
bool _officialPagesAllDone = false;
bool _officialPagesScanDone = false;
bool _officialPagesPrefetchScheduled = false;
bool _officialPagesOfflinePaused = false;
int _officialPagesDownloadedCount = 0;

const String _prefLastPage = 'quran_last_page_v1';
const String _prefBookmarkPage = 'quran_bookmark_page_v1';
const String _prefBookmarkAyah = 'quran_bookmark_ayah_v1';
const String _prefWirdBookmarkPage = 'quran_wird_bookmark_page_v1';
const String _prefWirdBookmarkAyah = 'quran_wird_bookmark_ayah_v1';
const String _prefMushafDarkMode = 'quran_mushaf_dark_mode_v1';
const String _prefActiveReadingMode = 'quran_active_reading_mode_v1';
const String _prefModePagePrefix = 'quran_mode_page_v1_';
const String _prefModeMarkPagePrefix = 'quran_mode_mark_page_v1_';
const String _prefModeAyahPrefix = 'quran_mode_ayah_v1_';
const String _prefFloatingBtnX = 'quran_floating_btn_x_v1';
const String _prefFloatingBtnY = 'quran_floating_btn_y_v1';
const String _prefKidsReciterId = 'quran_kids_reciter_id_v1';
const String _prefKidsRepeats = 'quran_kids_repeats_v1';
const String _prefBookmarkShape = 'quran_bookmark_shape_v1';
const String _prefMushafStyle = 'quran_mushaf_style_v1';
const String _prefFontSize = 'quran_font_size_v1';
const String _prefEyeDim = 'quran_eye_comfort_dim_v1';
const String _prefTafsirSource = 'quran_tafsir_source_v1';
const String _prefHighlights = 'quran_ayah_highlights_v1';
const String _prefCachePrefix = 'quran_page_cache_v1_';
const String _prefCacheOrder = 'quran_page_cache_order_v1';
const String _prefTafsirPrefix = 'quran_tafsir_cache_v2_';
const String _prefWirdEnabled = 'quran_wird_reminder_enabled_v1';
const String _prefWirdHour = 'quran_wird_reminder_hour_v1';
const String _prefWirdMinute = 'quran_wird_reminder_minute_v1';
const String _prefWirdGoal = 'quran_wird_reminder_goal_v1';
const String _prefPagesReadSet = 'quran_pages_read_set_v1';
const String _prefTotalAyahsRead = 'quran_total_ayahs_read_v1';
const String _prefKhatmahCount = 'quran_khatmah_count_v1';
const String _prefLifetimePagesRead = 'quran_lifetime_pages_read_v1';
const String _prefReciterId = 'quran_selected_reciter_v1';
const String _prefReciteScope = 'quran_recite_scope_v1';
const String _prefReciteHideMode = 'quran_recite_hide_mode_v1';
const String _prefReciteAutoCorrect = 'quran_recite_auto_correct_v1';
const String _prefReciteAutoResume = 'quran_recite_auto_resume_v1';
const String _prefReciteAutoRestart = 'quran_recite_auto_restart_v1';
const String _prefReciteHintFirstLetter = 'quran_recite_hint_first_letter_v1';
const String _prefAyahFallbackReciterId = 'quran_ayah_fallback_reciter_v1';
const String _prefReciteTalqeenRepeats = 'quran_recite_talqeen_repeats_v1';
const String _prefReciteTalqeenListenOnly = 'quran_recite_talqeen_listen_only_v1';
const String _prefReciteAudioRate = 'quran_recite_audio_rate_v1';
const String _prefRecitePreferOffline = 'quran_recite_prefer_offline_v2';
const String _prefReciteFullAyahOnMistake = 'quran_recite_full_ayah_mistake_v1';
const String _prefReciteUseLocalAsr = 'quran_recite_use_local_asr_v1';
const String _prefReciteLocalAsrUserDisabled = 'quran_recite_local_asr_user_disabled_v1';
const String _prefReciteReplyReciterId = 'quran_recite_reply_reciter_v1';
const String _prefReciteTotalPoints = 'quran_recite_total_points_v1';
const String _prefReciteLastPage = 'quran_recite_last_page_v1';
const String _prefReciteLastAyahKey = 'quran_recite_last_ayah_key_v1';
const String _prefReciteLastSurahNum = 'quran_recite_last_surah_v1';
const String _prefReciteLastAyahNum = 'quran_recite_last_ayah_num_v1';
const String _prefReciteVibrateOnMistake = 'quran_recite_vibrate_mistake_v1';
const String _prefReciteSilentCorrection = 'quran_recite_silent_correction_v1';
const String _prefReciteAdvanceDelayMs = 'quran_recite_advance_delay_ms_v1';
const String _prefReciteRepeatWaitMs = 'quran_recite_repeat_wait_ms_v1';
const String _prefReciteManualNextAfterAyah = 'quran_recite_manual_next_v1';
const String _prefReciteBeepOnTurn = 'quran_recite_beep_on_turn_v1';
const String _prefReciteShowWhileListening = 'quran_recite_show_while_listen_v1';
const String _prefReciteLenientMode = 'quran_recite_lenient_mode_v1';
const String _prefReciteLessonDone = 'quran_recite_lesson_done_v1';

const String _madinahFontFamily = 'KFGQPCUthmanicHafs';

const List<_QuranReciter> _reciters = <_QuranReciter>[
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

const String _bismillahDisplay =
    'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ';

const Color _mushafPaper = Color(0xFFFAF6EE);
const Color _mushafInk = Color(0xFF1F2220);

const Color _madinahPaper = Color(0xFFFFFDF7);
const Color _madinahInk = Color(0xFF111111);
// ألوان الإطار الكلاسيكي لمصحف المدينة ثابتة دائماً ولا تتغير مع سمة التطبيق
const Color _madinahFrameDark = Color(0xFF0F6B5B);
const Color _madinahFrameDeep = Color(0xFF0B4F43);
const Color _madinahFrameGold = Color(0xFFC59B3B);
const Color _madinahFrameGoldSoft = Color(0xFFE7D39B);
const Color _madinahFrameTint = Color(0xFFF3EFE2);
const Color _madinahSacredRed = Color(0xFFB32020);

const List<int> _juzStartPages = <int>[
  1, 22, 42, 62, 82, 102, 121, 142, 162, 182,
  201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
  402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
];

const List<_SurahInfo> _surahs = <_SurahInfo>[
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

Map<int, List<_QuranAyah>>? _offlinePages;
List<_QuranAyah>? _offlineAllAyahs;
bool _offlineLoadAttempted = false;

