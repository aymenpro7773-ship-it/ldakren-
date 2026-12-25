part of '../quran_tab.dart';

// قاموس توحيد الرسم العثماني وخوارزميات مطابقة التسميع والتنقية والمساعدات

bool _isSacredNameWord(String rawWord) {
  final clean =
      _stripTashkeel(rawWord).replaceAll(RegExp(r'[^\u0621-\u064A]'), '');
  if (clean.isEmpty) return false;
  return RegExp(
    r'^(الله|لله|بالله|والله|تالله|فالله|ءالله|االله|رب|ربي|ربك|ربه|ربها|ربهم|ربكم|ربنا|ربهما|ربهن|ربكن)$',
  ).hasMatch(clean);
}


// قاموس توحيد أشهر فروق الرسم العثماني مع مخرجات التعرّف الصوتي الإملائي
const Map<String, String> _uthmaniToImlaeiMap = <String, String>{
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

final RegExp _reQuranDiacritics =
    RegExp(r'[\u0610-\u061A\u064B-\u065F\u06D6-\u06DF\u06E0-\u06ED]');
final RegExp _reTashkeelStrip =
    RegExp(r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED]');
final RegExp _reAlefVariants = RegExp(r'[أإآ]');
final RegExp _reNonArabicLetters = RegExp(r'[^\u0621-\u064A]');
final RegExp _reWhitespace = RegExp(r'\s+');

const Set<String> _muqattaatSet = <String>{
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

const Map<String, List<String>> _muqattaatLetterSpoken =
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

String _normBasicWord(String raw) {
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
int _matchMuqattaatAt(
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
// ذاكرة مؤقتة: تُستدعى الدالة مئات المرات لكل نتيجة صوتية
final Map<String, List<String>> _quranFormsCache = <String, List<String>>{};

List<String> _normalizeQuranWordForms(String raw) {
  final cached = _quranFormsCache[raw];
  if (cached != null) return cached;
  if (_quranFormsCache.length > 4000) _quranFormsCache.clear();
  return _quranFormsCache[raw] = _computeQuranWordForms(raw);
}

List<String> _computeQuranWordForms(String raw) {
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

int _editDistance(String a, String b) {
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
String _quranPhoneticSkeleton(String normalized) {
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
double _quranPhoneticScore(String spokenRaw, String expectedRaw) {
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
      if (skS == skE && skS.length >= 3) {
        if (0.92 > best) best = 0.92;
      } else {
        final skMax = math.max(skS.length, skE.length);
        if (skMax >= 4) {
          final skScore = 1.0 - (_editDistance(skS, skE) / skMax) - 0.06;
          if (skScore > best) best = skScore;
        }
      }
    }
  }
  return best.clamp(0.0, 1.0);
}

/// تطبيع خفيف للتجويد العادي/المدّ الطبيعي والغنة فقط (للتمييز الكهرماني المريح دون التساهل في الأخضر)
String _mildTajweedSkeleton(String normalized) {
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
double _mildTajweedScore(String spokenRaw, String expectedRaw) {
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

bool _wordsMatchQuran(String spokenRaw, String expectedRaw) {
  final spokenForms = _normalizeQuranWordForms(spokenRaw);
  final expectedForms = _normalizeQuranWordForms(expectedRaw);
  if (spokenForms.isEmpty || expectedForms.isEmpty) return false;
  for (final sf in spokenForms) {
    for (final ef in expectedForms) {
      if (sf == ef) return true;
      // فروق الألف (الرسم العثماني) والهمزة والحروف المتقاربة مخرجاً
      final sk = _quranPhoneticSkeleton(sf).replaceAll('ا', '');
      if (sk.length >= 4 &&
          sk == _quranPhoneticSkeleton(ef).replaceAll('ا', '')) {
        return true;
      }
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


String _toArabicDigits(int value) {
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

String _stripTashkeel(String s) {
  return s
      .replaceAll('\ufeff', '')
      .replaceAll(RegExp(r'[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED]'), '')
      .replaceAll('ٱ', 'ا')
      .replaceAll(RegExp(r'[أإآ]'), 'ا')
      .trim();
}

/// توحيد حروف البحث الأوفلاين ليتطابق مع _normalizeQuranWordForms (ى->ي، ة->ه، ؤ->و، ئ->ي، إزالة التطويل).
String _normalizeSearchText(String s) {
  return _stripTashkeel(s)
      .replaceAll('ـ', '')
      .replaceAll('ى', 'ي')
      .replaceAll('ة', 'ه')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

String _cleanAyahText(_QuranAyah ayah) {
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

_SurahInfo _surahByNumber(int number) {
  if (number >= 1 && number <= _surahs.length) return _surahs[number - 1];
  return _surahs.first;
}

int _juzForPage(int page) {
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

_SurahInfo _surahForPage(int page, List<_QuranAyah>? ayahs) {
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

