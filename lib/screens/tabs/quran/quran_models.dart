part of '../quran_tab.dart';

// النماذج والتعدادات الخاصة بشاشة القرآن والتسميع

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
  classic('المصحف الملون'),
  madinah('مصحف المدينة'),
  officialPages('المصحف المصوّر'),
  darkNight('المصحف الداكن');

  final String label;
  const _MushafStyle(this.label);
}

enum _QuranReadingMode {
  dailyWird(
    'الورد اليومي',
    'الورد',
    'لمتابعة وردك اليومي وحفظ آخر آية وصفحة له تلقائياً',
    Icons.auto_awesome_rounded,
    Color(0xFFD4AF5A),
  ),
  normalReading(
    'قراءة عادية',
    'القراءة',
    'المصحف المعتاد للتلاوة الحرة والتدبر مع علامة مستقلة',
    Icons.menu_book_rounded,
    Color(0xFF059669),
  ),
  idealReading(
    'قراءة مثالية',
    'مثالية',
    'تمرير وتلاوة آلية سلسة بلا لمس الشاشة أثناء القراءة',
    Icons.visibility_rounded,
    Color(0xFFD97706),
  ),
  memTest(
    'اختبر حفظك',
    'الحفظ',
    'إخفاء الآيات لاختبار ذاكرتك وإظهارها باللمس عند الحاجة',
    Icons.psychology_rounded,
    Color(0xFF7C3AED),
  ),
  recitation(
    'التسميع والتلقين',
    'التسميع',
    'تسميع صوتي مباشر وتصحيح فوري للأخطاء ومراجعة الحفظ',
    Icons.mic_rounded,
    Color(0xFF0284C7),
  ),
  kidsTeacher(
    'مصحف الأطفال المعلّم',
    'المعلّم',
    'تكرار الآيات وتلقين الصغار بأصوات المصحف المعلّم',
    Icons.school_rounded,
    Color(0xFF0F766E),
  );

  final String label;
  final String badgeLabel;
  final String desc;
  final IconData icon;
  final Color accent;
  const _QuranReadingMode(
    this.label,
    this.badgeLabel,
    this.desc,
    this.icon,
    this.accent,
  );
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

enum _MadinahLineType {
  surahName,
  basmallah,
  ayah,
}

class _MadinahLineSpec {
  final _MadinahLineType type;
  final bool isCentered;
  final int surahNumber;
  final int firstWordId;
  final int lastWordId;

  const _MadinahLineSpec({
    required this.type,
    required this.isCentered,
    this.surahNumber = 0,
    this.firstWordId = 0,
    this.lastWordId = 0,
  });
}

class _MadinahWordToken {
  final _QuranAyah ayah;
  final String text;
  final bool isAyahMarker;

  const _MadinahWordToken({
    required this.ayah,
    required this.text,
    this.isAyahMarker = false,
  });
}
