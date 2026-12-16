import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/adhkar/adhkar_bundle.dart';
import '../../services/dynamic_catalog_service.dart';
import '../../services/notification_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/open_catalog_sheet.dart';

class AdhkarTextFileSpec {
  final String key;
  final String title;
  final String fileName;
  final String category;
  final String? audioTitle;
  final List<AudioReciterOption> audioOptions;
  final bool isDynamic;

  const AdhkarTextFileSpec({
    required this.key,
    required this.title,
    required this.fileName,
    required this.category,
    this.audioTitle,
    this.audioOptions = const [],
    this.isDynamic = false,
  });

  bool get hasDedicatedTopAudio =>
      audioTitle != null && audioOptions.isNotEmpty;
}

class AdhkarEntryRecord {
  final String id;
  final String fileKey;
  final String text;
  final int count;
  final String reward;
  final String? customAudioUrl;
  final String? customAudioTitle;

  const AdhkarEntryRecord({
    required this.id,
    required this.fileKey,
    required this.text,
    required this.count,
    required this.reward,
    this.customAudioUrl,
    this.customAudioTitle,
  });

  AdhkarEntryRecord copyWith({
    String? id,
    String? fileKey,
    String? text,
    int? count,
    String? reward,
    String? customAudioUrl,
    String? customAudioTitle,
  }) {
    return AdhkarEntryRecord(
      id: id ?? this.id,
      fileKey: fileKey ?? this.fileKey,
      text: text ?? this.text,
      count: count ?? this.count,
      reward: reward ?? this.reward,
      customAudioUrl: customAudioUrl ?? this.customAudioUrl,
      customAudioTitle: customAudioTitle ?? this.customAudioTitle,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'fileKey': fileKey,
        'text': text,
        'count': count,
        'reward': reward,
        'customAudioUrl': customAudioUrl,
        'customAudioTitle': customAudioTitle,
      };

  factory AdhkarEntryRecord.fromJson(
    Map<String, dynamic> map,
    String fileKey,
  ) {
    return AdhkarEntryRecord(
      id: (map['id'] ?? '').toString(),
      fileKey: (map['fileKey'] ?? fileKey).toString(),
      text: (map['text'] ?? '').toString(),
      count: (map['count'] as num?)?.toInt() ?? 1,
      reward: (map['reward'] ?? '').toString(),
      customAudioUrl: map['customAudioUrl'] as String?,
      customAudioTitle: map['customAudioTitle'] as String?,
    );
  }
}

class _BubbleBurstCard extends StatefulWidget {
  final Widget child;
  final bool isPopping;
  final VoidCallback onPopFinished;

  const _BubbleBurstCard({
    super.key,
    required this.child,
    required this.isPopping,
    required this.onPopFinished,
  });

  @override
  State<_BubbleBurstCard> createState() => _BubbleBurstCardState();
}

class _BubbleBurstCardState extends State<_BubbleBurstCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _scaleAnim;
  late final Animation<double> _opacityAnim;
  late final Animation<double> _sizeAnim;
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );

    _scaleAnim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 1.07)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 32,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.07, end: 0.72)
            .chain(CurveTween(curve: Curves.easeInBack)),
        weight: 68,
      ),
    ]).animate(_ctrl);

    _opacityAnim = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 1.0),
        weight: 28,
      ),
      TweenSequenceItem(
        tween: Tween<double>(begin: 1.0, end: 0.0)
            .chain(CurveTween(curve: Curves.easeOutCubic)),
        weight: 72,
      ),
    ]).animate(_ctrl);

    _sizeAnim = CurvedAnimation(
      parent: _ctrl,
      curve: const Interval(0.45, 1.0, curve: Curves.easeInOutCubic),
    );

    _ctrl.addStatusListener((status) {
      if (status == AnimationStatus.completed && !_completed) {
        _completed = true;
        widget.onPopFinished();
      }
    });

    if (widget.isPopping) {
      _ctrl.forward();
    }
  }

  @override
  void didUpdateWidget(covariant _BubbleBurstCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPopping && !oldWidget.isPopping && !_completed) {
      _ctrl.forward(from: 0);
    } else if (!widget.isPopping && oldWidget.isPopping) {
      _completed = false;
      _ctrl.reset();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, child) {
        final double heightFactor = (1.0 - _sizeAnim.value).clamp(0.0, 1.0);
        return ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: heightFactor,
            child: Opacity(
              opacity: _opacityAnim.value.clamp(0.0, 1.0),
              child: Transform.scale(
                scale: _scaleAnim.value,
                child: child,
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}

class AdhkarTab extends StatefulWidget {
  final int initialCategoryIndex;
  final String fontFamily;
  final double appFontScale;
  final Future<void> Function() onDhikrDone;

  const AdhkarTab({
    super.key,
    required this.initialCategoryIndex,
    required this.fontFamily,
    required this.appFontScale,
    required this.onDhikrDone,
  });

  @override
  State<AdhkarTab> createState() => _AdhkarTabState();
}

class _AdhkarTabState extends State<AdhkarTab> {
  static const String _customEntriesKey = 'azkari_custom_adhkar_entries_v1';
  static const String _customAudiosKey = 'azkari_custom_adhkar_audios_v1';
  static const String _replacedEntriesKey = 'azkari_replaced_adhkar_entries_v1';
  static const String _selectedRecitersKey = 'azkari_selected_reciters_v1';
  static const String _downloadedAudiosKey = 'azkari_downloaded_adhkar_audios_v1';
  static const String _cachedSurahPrefix = 'azkari_cached_surah_v1_';

  static const MethodChannel _deviceAudioChannel =
      MethodChannel('azkari/device_audio_picker');

  static const List<AdhkarTextFileSpec> _defaultAdhkarFiles = [
    AdhkarTextFileSpec(
      key: 'my_notifications',
      title: 'أذكاري',
      category: 'أذكاري',
      fileName: 'adhkar_my_notifications.dart',
      audioTitle: 'أذكاري والتسبيح',
      audioOptions: [
        AudioReciterOption(
          id: 'my_notif_afasy_morning',
          reciterName: 'مشاري العفاسي',
          title: 'مختارات الأذكار (محلي)',
          source: 'audio/morning_adhkar.mp3',
        ),
        AudioReciterOption(
          id: 'my_notif_istighfar',
          reciterName: 'سيد الاستغفار',
          title: 'سيد الاستغفار - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/79.mp3',
        ),
        AudioReciterOption(
          id: 'my_notif_kursi',
          reciterName: 'آية الكرسي',
          title: 'آية الكرسي - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/75.mp3',
        ),
        AudioReciterOption(
          id: 'my_notif_ghamdi_morning',
          reciterName: 'سعد الغامدي',
          title: 'أذكار الصباح كاملة - سعد الغامدي',
          source: 'https://archive.org/download/20250607_20250607_1005/%D8%A3%D8%B0%D9%83%D8%A7%D8%B1%20%D8%A7%D9%84%D8%B5%D8%A8%D8%A7%D8%AD%20%D9%84%D9%84%D8%B4%D9%8A%D8%AE%20%D8%B3%D8%B9%D8%AF%20%D8%A7%D9%84%D8%BA%D8%A7%D9%85%D8%AF%D9%8A.mp3',
        ),
        AudioReciterOption(
          id: 'my_notif_ghamdi_dhakirin',
          reciterName: 'سعد الغامدي • الذاكرون',
          title: 'الذاكرون الله كثيراً - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr58.mp3',
        ),
        AudioReciterOption(
          id: 'my_notif_qatami_adhkar',
          reciterName: 'ناصر القطامي',
          title: 'أذكار اليوم والليلة كاملة - ناصر القطامي',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_02.mp3',
        ),
        AudioReciterOption(
          id: 'my_notif_maher_adhkar',
          reciterName: 'ماهر المعيقلي',
          title: 'أذكار الصباح والمساء كاملة - ماهر المعيقلي',
          source: 'https://archive.org/download/Islamic_Tape-657_uP_bY_mUSLEm/azkarasabah.mp3',
        ),
        AudioReciterOption(
          id: 'my_notif_fares_adhkar',
          reciterName: 'فارس عباد',
          title: 'أذكار الصباح والمساء كاملة - فارس عباد',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_14.mp3',
        ),
        AudioReciterOption(
          id: 'my_notif_balushi_dua',
          reciterName: 'هزاع البلوشي',
          title: 'دعاء خاشع مؤثر - هزاع البلوشي',
          source: 'https://archive.org/download/20240310_20240310_1340/001%20%20%D8%AF%D8%B9%D8%A7%D8%A1%20%D9%85%D8%A4%D8%AB%D8%B1%20%D8%AC%D8%AF%D9%8B%D8%A7%20%D9%84%D9%84%D8%B4%D9%8A%D8%AE%20%D9%87%D8%B2%D8%A7%D8%B9%20%D8%A7%D9%84%D8%A8%D9%84%D9%88%D8%B4%D9%8A.mp3',
        ),
        AudioReciterOption(
          id: 'my_notif_minshawi_ruqyah',
          reciterName: 'محمد صديق المنشاوي',
          title: 'الرقية والتحصين كاملة - المنشاوي',
          source: 'https://archive.org/download/roqya-shar2ya/43_Minshawe.mp3',
        ),
        AudioReciterOption(
          id: 'my_notif_darbali_kursi',
          reciterName: 'بلال دربلي',
          title: 'آية الكرسي مكررة 25 مرة للتحصين - بلال دربلي',
          source: 'https://archive.org/download/ayatul-kursi-bilal-darbali-25-x-repeated-quran-recitation-4-k-sahih-ummah/Ayatul%20Kursi%20%28%D8%A2%DB%8C%D8%AA%20%D8%A7%D9%84%DA%A9%D8%B1%D8%B3%DB%8C%29%20-%20%D8%A8%D9%84%D8%A7%D9%84%20%D8%AF%D8%B1%D8%A8%D8%A7%D9%84%D9%8A%20_%20Bilal%20Darbali%20_%2025X%20Repeated%20_%20Quran%20Recitation%20%284K%29%20-%20Sahih%20Ummah.mp3',
        ),
      ],
    ),
    AdhkarTextFileSpec(
      key: 'morning',
      title: 'أذكار الصباح',
      category: 'أذكار الصباح',
      fileName: 'morning_adhkar.dart',
      audioTitle: 'أذكار الصباح كاملة',
      audioOptions: [
        AudioReciterOption(
          id: 'morning_afasy_offline',
          reciterName: 'مشاري العفاسي',
          title: 'أذكار الصباح (محلي)',
          source: 'audio/morning_adhkar.mp3',
        ),
        AudioReciterOption(
          id: 'morning_ghamdi_full',
          reciterName: 'سعد الغامدي',
          title: 'أذكار الصباح كاملة - سعد الغامدي',
          source: 'https://archive.org/download/20250607_20250607_1005/%D8%A3%D8%B0%D9%83%D8%A7%D8%B1%20%D8%A7%D9%84%D8%B5%D8%A8%D8%A7%D8%AD%20%D9%84%D9%84%D8%B4%D9%8A%D8%AE%20%D8%B3%D8%B9%D8%AF%20%D8%A7%D9%84%D8%BA%D8%A7%D9%85%D8%AF%D9%8A.mp3',
        ),
        AudioReciterOption(
          id: 'morning_qatami_full',
          reciterName: 'ناصر القطامي',
          title: 'أذكار الصباح والمساء كاملة - ناصر القطامي',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_20.mp3',
        ),
        AudioReciterOption(
          id: 'morning_maher_full',
          reciterName: 'ماهر المعيقلي',
          title: 'أذكار الصباح والمساء كاملة - ماهر المعيقلي',
          source: 'https://archive.org/download/Islamic_Tape-657_uP_bY_mUSLEm/azkarasabah.mp3',
        ),
        AudioReciterOption(
          id: 'morning_fares_full',
          reciterName: 'فارس عباد',
          title: 'أذكار الصباح كاملة - فارس عباد',
          source: 'https://archive.org/download/fares-athkar/9ba7.mp3',
        ),
        AudioReciterOption(
          id: 'morning_fares_alt',
          reciterName: 'فارس عباد • الصباح',
          title: 'أذكار الصباح كاملة (تسجيل آخر) - فارس عباد',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_05.mp3',
        ),
        AudioReciterOption(
          id: 'morning_afasy_full_online',
          reciterName: 'العفاسي • كاملة',
          title: 'أذكار الصباح كاملة - مشاري العفاسي',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_03.mp3',
        ),
        AudioReciterOption(
          id: 'morning_jibril_full',
          reciterName: 'محمد جبريل',
          title: 'أذكار الصباح كاملة - محمد جبريل',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_07.mp3',
        ),
        AudioReciterOption(
          id: 'morning_otaibi_full',
          reciterName: 'سلمان العتيبي',
          title: 'أذكار الصباح كاملة - سلمان العتيبي',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_22.mp3',
        ),
        AudioReciterOption(
          id: 'morning_abkar_full',
          reciterName: 'إدريس أبكر',
          title: 'أذكار الصباح والمساء كاملة - إدريس أبكر',
          source: 'https://archive.org/download/AthkarAlsa247445724724747bahAbdulazizBinIbrahim/Athkar%20Idrees%20Abkar.mp3',
        ),
        AudioReciterOption(
          id: 'morning_hani_full',
          reciterName: 'هاني محمد نصر',
          title: 'أذكار الصباح كاملة - هاني محمد نصر',
          source: 'https://archive.org/download/Ad3ya-Adkar_Mawsoa-mp3/061-.mp3',
        ),
        AudioReciterOption(
          id: 'morning_darbali_kursi',
          reciterName: 'بلال دربلي • التحصين',
          title: 'آية الكرسي مكررة 25 مرة لتحصين الصباح - بلال دربلي',
          source: 'https://archive.org/download/ayatul-kursi-bilal-darbali-25-x-repeated-quran-recitation-4-k-sahih-ummah/Ayatul%20Kursi%20%28%D8%A2%DB%8C%D8%AA%20%D8%A7%D9%84%DA%A9%D8%B1%D8%B3%DB%8C%29%20-%20%D8%A8%D9%84%D8%A7%D9%84%20%D8%AF%D8%B1%D8%A8%D8%A7%D9%84%D9%8A%20_%20Bilal%20Darbali%20_%2025X%20Repeated%20_%20Quran%20Recitation%20%284K%29%20-%20Sahih%20Ummah.mp3',
        ),
        AudioReciterOption(
          id: 'morning_ghamdi_hisn',
          reciterName: 'الغامدي • الصباح والمساء',
          title: 'أذكار الصباح والمساء - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr86.mp3',
        ),
        AudioReciterOption(
          id: 'morning_qatami_alt',
          reciterName: 'القطامي • اليومية',
          title: 'أذكار اليوم والليلة - ناصر القطامي',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_02.mp3',
        ),
        AudioReciterOption(
          id: 'morning_hisn_full',
          reciterName: 'حصن المسلم كاملة',
          title: 'أذكار الصباح والمساء كاملة - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/ar_7esn_AlMoslem_by_Doors_028.mp3',
        ),
        AudioReciterOption(
          id: 'morning_istighfar_online',
          reciterName: 'سيد الاستغفار',
          title: 'سيد الاستغفار - أذكار الصباح',
          source: 'https://www.hisnmuslim.com/audio/ar/79.mp3',
        ),
        AudioReciterOption(
          id: 'morning_kursi_online',
          reciterName: 'آية الكرسي',
          title: 'آية الكرسي - أذكار الصباح',
          source: 'https://www.hisnmuslim.com/audio/ar/75.mp3',
        ),
        AudioReciterOption(
          id: 'morning_ikhlas_online',
          reciterName: 'الإخلاص • العفاسي',
          title: 'سورة الإخلاص - مشاري العفاسي',
          source: 'https://server8.mp3quran.net/afs/112.mp3',
        ),
      ],
    ),
    AdhkarTextFileSpec(
      key: 'evening',
      title: 'أذكار المساء',
      category: 'أذكار المساء',
      fileName: 'evening_adhkar.dart',
      audioTitle: 'أذكار المساء كاملة',
      audioOptions: [
        AudioReciterOption(
          id: 'evening_afasy_offline',
          reciterName: 'مشاري العفاسي',
          title: 'أذكار المساء (محلي)',
          source: 'audio/evening_adhkar.mp3',
        ),
        AudioReciterOption(
          id: 'evening_ghamdi_full',
          reciterName: 'سعد الغامدي',
          title: 'أذكار المساء والصباح كاملة - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr86.mp3',
        ),
        AudioReciterOption(
          id: 'evening_qatami_full',
          reciterName: 'ناصر القطامي',
          title: 'أذكار المساء والصباح كاملة - ناصر القطامي',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_20.mp3',
        ),
        AudioReciterOption(
          id: 'evening_maher_full',
          reciterName: 'ماهر المعيقلي',
          title: 'أذكار المساء والصباح كاملة - ماهر المعيقلي',
          source: 'https://archive.org/download/Islamic_Tape-657_uP_bY_mUSLEm/azkarasabah.mp3',
        ),
        AudioReciterOption(
          id: 'evening_fares_full',
          reciterName: 'فارس عباد',
          title: 'أذكار المساء كاملة - فارس عباد',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_06.mp3',
        ),
        AudioReciterOption(
          id: 'evening_fares_complete',
          reciterName: 'فارس عباد • مطوّلة',
          title: 'أذكار المساء والصباح كاملة - فارس عباد',
          source: 'https://archive.org/download/20240229_20240229_0237/002%20%202%20%20%D8%A7%D8%B0%D9%83%D8%A7%D8%B1%20%D8%A7%D9%84%D8%B5%D8%A8%D8%A7%D8%AD%20%D9%88%D8%A7%D9%84%D9%85%D8%B3%D8%A7%D8%A1%20%D9%83%D8%A7%D9%85%D9%84%D9%87%20%D9%81%D8%A7%D8%B1%D8%B3%20%D8%B9%D8%A8%D8%A7%D8%AF.mp3',
        ),
        AudioReciterOption(
          id: 'evening_afasy_full_online',
          reciterName: 'العفاسي • كاملة',
          title: 'أذكار المساء كاملة - مشاري العفاسي',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_04.mp3',
        ),
        AudioReciterOption(
          id: 'evening_jibril_full',
          reciterName: 'محمد جبريل',
          title: 'أذكار المساء كاملة - محمد جبريل',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_08.mp3',
        ),
        AudioReciterOption(
          id: 'evening_otaibi_full',
          reciterName: 'سلمان العتيبي',
          title: 'أذكار المساء كاملة - سلمان العتيبي',
          source: 'https://archive.org/download/way2sona_20160320_2316/athkar_21.mp3',
        ),
        AudioReciterOption(
          id: 'evening_abkar_full',
          reciterName: 'إدريس أبكر',
          title: 'أذكار المساء والصباح كاملة - إدريس أبكر',
          source: 'https://archive.org/download/AthkarAlsa247445724724747bahAbdulazizBinIbrahim/Athkar%20Idrees%20Abkar.mp3',
        ),
        AudioReciterOption(
          id: 'evening_darbali_night',
          reciterName: 'بلال دربلي',
          title: 'أذكار المساء والنوم كاملة - بلال دربلي',
          source: 'https://archive.org/download/20240301_308/00%20%20%D8%A3%D8%B0%D9%83%D8%A7%D8%B1%20%D8%A7%D9%84%D9%86%D9%88%D9%85%20%D8%A8%D8%B5%D9%88%D8%AA%20%D8%AC%D9%85%D9%8A%D9%84%20%D9%8A%D8%B1%D9%8A%D8%AD%20%D8%A7%D9%84%D9%82%D9%84%D8%A8%20%E2%9D%A4%EF%B8%8F%20%D8%AA%D9%85%D8%AA%D8%B9%20%D8%A8%D8%A7%D9%84%D9%87%D8%AF%D9%88%D8%A1%20%D9%88%D8%A7%D9%84%D8%B3%D9%83%D9%8A%D9%86%D8%A9%20%D9%88%D8%B1%D8%A7%D8%AD%D8%A9%20%D8%A7%D9%84%D9%82%D9%84%D8%A8%20%D9%82%D8%A8%D9%84%20%D9%86%D9%88%D9%85%D9%83%20%20%D8%A7%D9%84%D9%82%D8%A7%D8%B1%D8%A6%20%D8%A8%D9%84%D8%A7%D9%84%20%D8%AF%D8%B1%D8%A8%D8%A7%D9%84%D9%8A.mp3',
        ),
        AudioReciterOption(
          id: 'evening_hisn_full',
          reciterName: 'حصن المسلم كاملة',
          title: 'أذكار المساء والصباح كاملة - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/ar_7esn_AlMoslem_by_Doors_028.mp3',
        ),
        AudioReciterOption(
          id: 'evening_kursi_online',
          reciterName: 'آية الكرسي',
          title: 'آية الكرسي - أذكار المساء',
          source: 'https://www.hisnmuslim.com/audio/ar/75.mp3',
        ),
        AudioReciterOption(
          id: 'evening_falaq_online',
          reciterName: 'الفلق • العفاسي',
          title: 'سورة الفلق - مشاري العفاسي',
          source: 'https://server8.mp3quran.net/afs/113.mp3',
        ),
        AudioReciterOption(
          id: 'evening_nas_online',
          reciterName: 'الناس • العفاسي',
          title: 'سورة الناس - مشاري العفاسي',
          source: 'https://server8.mp3quran.net/afs/114.mp3',
        ),
      ],
    ),
    AdhkarTextFileSpec(
      key: 'ruqyah',
      title: 'الرقية الشرعية',
      category: 'الرقية الشرعية',
      fileName: 'ruqyah_adhkar.dart',
      audioTitle: 'الرقية الشرعية',
      audioOptions: [
        AudioReciterOption(
          id: 'ruqyah_tariq_offline',
          reciterName: 'طارق محمد',
          title: 'الرقية الشرعية (محلي)',
          source: 'audio/ruqyah.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_ghamdi_full',
          reciterName: 'سعد الغامدي',
          title: 'الرقية الشرعية كاملة - سعد الغامدي',
          source: 'https://archive.org/download/roqya-shar2ya/08-saad.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_qatami_full',
          reciterName: 'ناصر القطامي',
          title: 'الرقية الشرعية كاملة - ناصر القطامي',
          source: 'https://archive.org/download/roqya-shar2ya/07-NassrQatami.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_maher_full',
          reciterName: 'ماهر المعيقلي',
          title: 'الرقية الشرعية كاملة - ماهر المعيقلي',
          source: 'https://archive.org/download/roqya-shar2ya/02-maher.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_fares_full',
          reciterName: 'فارس عباد',
          title: 'الرقية الشرعية كاملة - فارس عباد',
          source: 'https://archive.org/download/roqya-shar2ya/01-Fares.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_fares_complete',
          reciterName: 'فارس عباد • مطوّلة',
          title: 'الرقية الشرعية كاملة (ساعة) - فارس عباد',
          source: 'https://archive.org/download/20240229_20240229_0237/001%20%201%20%20%20%D8%A7%D9%84%D8%B1%D9%82%D9%8A%D8%A9%20%D8%A7%D9%84%D8%B4%D8%B1%D8%B9%D9%8A%D8%A9%20%D9%83%D8%A7%D9%85%D9%84%D8%A9%20%D8%A8%D8%B5%D9%88%D8%AA%20%D8%A7%D9%84%D8%B4%D9%8A%D8%AE%20%D9%81%D8%A7%D8%B1%D8%B3%20%D8%B9%D8%A8%D8%A7%D8%AF%20%D8%AD%D8%B5%D9%86%20%D9%86%D9%81%D8%B3%D9%83%20%D9%85%D9%86%20%D8%A7%D9%84%D8%B3%D8%AD%D8%B1%20%D9%88%D8%A7%D9%84%D8%AC%D9%86%20%D9%88%D8%A7%D9%84%D9%85%D8%B3%20%D9%88%D8%A7%D9%84%D8%B9%D9%8A%D9%86%20%D9%88%D8%A7%D9%84%D8%AD%D8%B3%D8%AF.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_minshawi_full',
          reciterName: 'محمد صديق المنشاوي',
          title: 'الرقية الشرعية كاملة - محمد صديق المنشاوي',
          source: 'https://archive.org/download/roqya-shar2ya/43_Minshawe.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_darbali_full',
          reciterName: 'بلال دربلي',
          title: 'الرقية الشرعية كاملة - بلال دربلي',
          source: 'https://archive.org/download/20240301_308/001%20%20%20%D8%A7%D9%84%D8%B1%D9%82%D9%8A%D8%A9%20%D8%A7%D9%84%D8%B4%D8%B1%D8%B9%D9%8A%D8%A9%20%D8%A8%D8%B5%D9%88%D8%AA%20%D9%85%D8%A4%D8%AB%D8%B1%20%E2%88%9A%20%20%D8%A7%D9%84%D9%82%D8%A7%D8%B1%D8%A6%20%D8%A8%D9%84%D8%A7%D9%84%20%D8%AF%D8%B1%D8%A8%D8%A7%D9%84%D9%8A.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_balushi_baqarah',
          reciterName: 'هزاع البلوشي • البقرة',
          title: 'سورة البقرة للتحصين والرقية - هزاع البلوشي',
          source: 'https://archive.org/download/alberkhair_gmail_002/002.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_afasy_full',
          reciterName: 'مشاري العفاسي',
          title: 'الرقية الشرعية كاملة - مشاري العفاسي',
          source: 'https://archive.org/download/roqya-shar2ya/04-afasy.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_abkar_full',
          reciterName: 'إدريس أبكر',
          title: 'الرقية الشرعية من الكتاب والسنة كاملة - إدريس أبكر',
          source: 'https://archive.org/download/roqia_media/abkar.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_baqarah_afasy',
          reciterName: 'البقرة • العفاسي',
          title: 'سورة البقرة كاملة - مشاري العفاسي',
          source: 'https://server8.mp3quran.net/afs/002.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_baqarah_maher',
          reciterName: 'البقرة • المعيقلي',
          title: 'سورة البقرة كاملة - ماهر المعيقلي',
          source: 'https://server12.mp3quran.net/maher/002.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_baqarah_dosari',
          reciterName: 'البقرة • الدوسري',
          title: 'سورة البقرة كاملة - ياسر الدوسري',
          source: 'https://server11.mp3quran.net/yasser/002.mp3',
        ),
        AudioReciterOption(
          id: 'ruqyah_baqarah_darbali',
          reciterName: 'البقرة • بلال دربلي',
          title: 'سورة البقرة كاملة - بلال دربلي',
          source: 'https://archive.org/download/bilal-darbali/002.mp3',
        ),
      ],
    ),
    AdhkarTextFileSpec(
      key: 'maathura',
      title: 'أدعية مأثورة',
      category: 'أدعية مأثورة',
      fileName: 'maathura_supplications.dart',
      audioTitle: 'أدعية مأثورة مختارة',
      audioOptions: [
        AudioReciterOption(
          id: 'maathura_hamm_online',
          reciterName: 'دعاء الهم والحزن',
          title: 'دعاء الهم والحزن - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/121.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_istighfar_online',
          reciterName: 'سيد الاستغفار',
          title: 'سيد الاستغفار - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/79.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_fatiha_afasy',
          reciterName: 'الفاتحة • العفاسي',
          title: 'سورة الفاتحة - مشاري العفاسي',
          source: 'https://server8.mp3quran.net/afs/001.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_ghamdi_dua',
          reciterName: 'سعد الغامدي',
          title: 'دعاء خاشع ومؤثر - سعد الغامدي',
          source: 'https://archive.org/download/20240310_20240310_1623/001%20%20%D8%A3%D8%AC%D9%85%D9%84%20%D8%AF%D8%B9%D8%A7%D8%A1%20%D8%AA%D8%B3%D9%85%D8%B9%D9%87%20%D9%81%D9%8A%20%D8%AD%D9%8A%D8%A7%D8%AA%D9%83%20%D8%B3%D8%B9%D8%AF%20%D8%A7%D9%84%D8%BA%D8%A7%D9%85%D8%AF%D9%8A.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_ghamdi_hamm',
          reciterName: 'الغامدي • الهم والكرب',
          title: 'دعاء الهم والحزن - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr42.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_qatami_dua',
          reciterName: 'ناصر القطامي',
          title: 'دعاء خاشع مبكي - ناصر القطامي',
          source: 'https://archive.org/download/alsahmalqatl3_gmail/%25D8%25AF%25D8%25B9%25D8%25A7%25D8%25A1%20%25D8%25A7%25D9%2584%25D8%25B4%25D9%258A%25D8%25AE%20%25D9%2586%25D8%25A7%25D8%25B5%25D8%25B1%20%25D8%25A7%25D9%2584%25D9%2582%25D8%25B7%25D8%25A7%25D9%2585%25D9%258A%20%25D9%2584%25D9%258A%25D9%2584%25D8%25A9%20%25D8%25A7%25D9%2584%25D8%25A7%25D9%2588%25D9%2584%25D9%2589%20%25D8%25A8%25D8%25A7%25D9%2583%25D9%258A.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_maher_dua',
          reciterName: 'ماهر المعيقلي',
          title: 'دعاء مميز خاشع - ماهر المعيقلي',
          source: 'https://archive.org/download/nice_bluerose_hotmail_22/%D8%AF%D8%B9%D8%A7%D8%A1%20%D9%85%D9%85%D9%8A%D8%B2%202%20-%20%D9%85%D8%A7%D9%87%D8%B1%20%D8%A7%D9%84%D9%85%D8%B9%D9%8A%D9%82%D9%84%D9%8A.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_maher_khashi',
          reciterName: 'المعيقلي • دعاء طويل',
          title: 'دعاء خاشع مطوّل - ماهر المعيقلي',
          source: 'https://archive.org/download/Ad3ya-Adkar_Mawsoa-mp3/089-.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_fares_dua',
          reciterName: 'فارس عباد',
          title: 'أجمل الأدعية المختارة كاملة - فارس عباد',
          source: 'https://archive.org/download/20240310_20240310_1616/001%20%20%D8%A7%D8%AC%D9%85%D9%84%20%D8%A7%D9%84%D8%A7%D8%AF%D8%B9%D9%8A%D9%87%20%D8%A7%D9%84%D9%85%D8%AE%D8%AA%D8%A7%D8%B1%D9%87%20%D8%A8%D8%B5%D9%88%D8%AA%20%20-%20%D8%A7%D9%84%D9%82%D8%A7%D8%B1%D8%A6%20%D9%81%D8%A7%D8%B1%D8%B3%20%D8%B9%D8%A8%D8%A7%D8%AF.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_fares_rizq',
          reciterName: 'فارس عباد • الفرج والرزق',
          title: 'دعاء الرزق والفرج - فارس عباد',
          source: 'https://archive.org/download/20240310_20240310_1616/006%20%20%D8%AF%D8%B9%D8%A7%D8%A1%20%D8%A7%D9%84%D8%B1%D8%B2%D9%82%20%D9%88%20%D8%A7%D9%84%D9%81%D8%B1%D8%AC%20%D8%A8%D8%B5%D9%88%D8%AA%20%D8%A7%D9%84%D8%B4%D9%8A%D8%AE%20%D9%81%D8%A7%D8%B1%D8%B3%20%D8%B9%D8%A8%D8%A7%D8%AF%20%F0%9F%A4%B2.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_balushi_dua',
          reciterName: 'هزاع البلوشي',
          title: 'دعاء مؤثر طويل - هزاع البلوشي',
          source: 'https://archive.org/download/20240310_20240310_1340/001%20%20%D8%AF%D8%B9%D8%A7%D8%A1%20%D9%85%D8%A4%D8%AB%D8%B1%20%D8%AC%D8%AF%D9%8B%D8%A7%20%D9%84%D9%84%D8%B4%D9%8A%D8%AE%20%D9%87%D8%B2%D8%A7%D8%B9%20%D8%A7%D9%84%D8%A8%D9%84%D9%88%D8%B4%D9%8A.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_darbali_dua',
          reciterName: 'بلال دربلي',
          title: 'دعاء خاشع لا يُرد بإذن الله - بلال دربلي',
          source: 'https://archive.org/download/20240301_308/00%20%20%D8%AF%D8%B9%D8%A7%D8%A1%20%D9%81%D9%8A%20%D8%B1%D9%85%D8%B6%D8%A7%D9%86%20%D9%84%D8%A7%20%D9%8A%D8%B1%D8%AF%20%D8%A8%D8%A5%D8%B0%D9%86%20%D8%A7%D9%84%D9%84%D9%87%20%20%D8%A7%D9%84%D9%82%D8%A7%D8%B1%D9%89%20%D8%A8%D9%84%D8%A7%D9%84%20%D8%AF%D8%B1%D8%A8%D8%A7%D9%84%D9%8A.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_abkar_dua',
          reciterName: 'إدريس أبكر',
          title: 'دعاء خاشع كامل - إدريس أبكر',
          source: 'https://archive.org/download/Ad3ya-Adkar_Mawsoa-mp3/057-.mp3',
        ),
        AudioReciterOption(
          id: 'maathura_jaleel_dua',
          reciterName: 'خالد الجليل',
          title: 'دعاء طويل مؤثر - خالد الجليل',
          source: 'https://archive.org/download/Ad3ya-Adkar_Mawsoa-mp3/068-.mp3',
        ),
      ],
    ),
    AdhkarTextFileSpec(
      key: 'friday_kahf',
      title: 'الجمعة',
      category: 'الكهف والجمعة',
      fileName: 'kahf_friday_adhkar.dart',
      audioTitle: 'الكهف • الدخان • تبارك',
      audioOptions: [
        AudioReciterOption(
          id: 'kahf_dibrov_offline',
          reciterName: 'محمد ديبروف',
          title: 'سورة الكهف (محلي)',
          source: 'audio/kahf_dibrov.mp3',
        ),
        AudioReciterOption(
          id: 'kahf_afasy_online',
          reciterName: 'الكهف • العفاسي',
          title: 'سورة الكهف كاملة - مشاري العفاسي',
          source: 'https://server8.mp3quran.net/afs/018.mp3',
        ),
        AudioReciterOption(
          id: 'kahf_muaiqly_online',
          reciterName: 'الكهف • المعيقلي',
          title: 'سورة الكهف كاملة - ماهر المعيقلي',
          source: 'https://server12.mp3quran.net/maher/018.mp3',
        ),
        AudioReciterOption(
          id: 'kahf_dosari_online',
          reciterName: 'الكهف • الدوسري',
          title: 'سورة الكهف كاملة - ياسر الدوسري',
          source: 'https://server11.mp3quran.net/yasser/018.mp3',
        ),
        AudioReciterOption(
          id: 'kahf_ghamdi_online',
          reciterName: 'الكهف • سعد الغامدي',
          title: 'سورة الكهف كاملة - سعد الغامدي',
          source: 'https://server7.mp3quran.net/s_gmd/018.mp3',
        ),
        AudioReciterOption(
          id: 'kahf_qatami_online',
          reciterName: 'الكهف • ناصر القطامي',
          title: 'سورة الكهف كاملة - ناصر القطامي',
          source: 'https://server6.mp3quran.net/qtm/018.mp3',
        ),
        AudioReciterOption(
          id: 'kahf_fares_online',
          reciterName: 'الكهف • فارس عباد',
          title: 'سورة الكهف كاملة - فارس عباد',
          source: 'https://cdn.mp3quran.net/audio/fares-abbad/r1/018.mp3',
        ),
        AudioReciterOption(
          id: 'kahf_balushi_online',
          reciterName: 'الكهف • هزاع البلوشي',
          title: 'سورة الكهف كاملة - هزاع البلوشي',
          source: 'https://cdn.mp3quran.net/audio/hazza-balushi/r1/018.mp3',
        ),
        AudioReciterOption(
          id: 'kahf_minshawi_online',
          reciterName: 'الكهف • المنشاوي',
          title: 'سورة الكهف كاملة - محمد صديق المنشاوي',
          source: 'https://cdn.mp3quran.net/audio/muhammad-minshawi/r1/018.mp3',
        ),
        AudioReciterOption(
          id: 'kahf_darbali_online',
          reciterName: 'الكهف • بلال دربلي',
          title: 'سورة الكهف كاملة - بلال دربلي',
          source: 'https://archive.org/download/bilal-darbali/018.mp3',
        ),
        AudioReciterOption(
          id: 'friday_dua_darbali',
          reciterName: 'دعاء الجمعة • بلال دربلي',
          title: 'دعاء يوم الجمعة - بلال دربلي',
          source: 'https://archive.org/download/20240301_308/00%20%2000%20%20%D8%AF%D8%B9%D8%A7%D8%A1%20%D8%AC%D9%85%D9%8A%D9%84%20%D9%8A%D9%88%D9%85%20%D8%A7%D9%84%D8%AC%D9%85%D8%B9%D8%A9%20%F0%9F%A4%B2%F0%9F%A4%B2%20%20%D8%A7%D9%84%D9%82%D8%A7%D8%B1%D8%A6%20%D8%A8%D9%84%D8%A7%D9%84%20%D8%AF%D8%B1%D8%A8%D8%A7%D9%84%D9%8A_.mp3',
        ),
        AudioReciterOption(
          id: 'kahf_ajmi_online',
          reciterName: 'الكهف • العجمي',
          title: 'سورة الكهف كاملة - أحمد العجمي',
          source: 'https://server10.mp3quran.net/ajm/128/018.mp3',
        ),
        AudioReciterOption(
          id: 'kahf_husary_online',
          reciterName: 'الكهف • الحصري',
          title: 'سورة الكهف كاملة - محمود خليل الحصري',
          source: 'https://server13.mp3quran.net/husr/018.mp3',
        ),
        AudioReciterOption(
          id: 'kahf_abkar_online',
          reciterName: 'الكهف • إدريس أبكر',
          title: 'سورة الكهف كاملة - إدريس أبكر',
          source: 'https://server6.mp3quran.net/abkr/018.mp3',
        ),
        AudioReciterOption(
          id: 'dukhan_afasy_online',
          reciterName: 'الدخان • العفاسي',
          title: 'سورة الدخان كاملة - مشاري العفاسي',
          source: 'https://server8.mp3quran.net/afs/044.mp3',
        ),
        AudioReciterOption(
          id: 'dukhan_muaiqly_online',
          reciterName: 'الدخان • المعيقلي',
          title: 'سورة الدخان كاملة - ماهر المعيقلي',
          source: 'https://server12.mp3quran.net/maher/044.mp3',
        ),
        AudioReciterOption(
          id: 'dukhan_dosari_online',
          reciterName: 'الدخان • الدوسري',
          title: 'سورة الدخان كاملة - ياسر الدوسري',
          source: 'https://server11.mp3quran.net/yasser/044.mp3',
        ),
        AudioReciterOption(
          id: 'dukhan_ghamdi_online',
          reciterName: 'الدخان • سعد الغامدي',
          title: 'سورة الدخان كاملة - سعد الغامدي',
          source: 'https://server7.mp3quran.net/s_gmd/044.mp3',
        ),
        AudioReciterOption(
          id: 'dukhan_minshawi_online',
          reciterName: 'الدخان • المنشاوي',
          title: 'سورة الدخان كاملة - المنشاوي',
          source: 'https://server10.mp3quran.net/minsh/044.mp3',
        ),
        AudioReciterOption(
          id: 'dukhan_qatami_online',
          reciterName: 'الدخان • ناصر القطامي',
          title: 'سورة الدخان كاملة - ناصر القطامي',
          source: 'https://cdn.mp3quran.net/audio/nasser-qatami/r1/044.mp3',
        ),
        AudioReciterOption(
          id: 'dukhan_fares_online',
          reciterName: 'الدخان • فارس عباد',
          title: 'سورة الدخان كاملة - فارس عباد',
          source: 'https://cdn.mp3quran.net/audio/fares-abbad/r1/044.mp3',
        ),
        AudioReciterOption(
          id: 'dukhan_balushi_online',
          reciterName: 'الدخان • هزاع البلوشي',
          title: 'سورة الدخان كاملة - هزاع البلوشي',
          source: 'https://cdn.mp3quran.net/audio/hazza-balushi/r1/044.mp3',
        ),
        AudioReciterOption(
          id: 'mulk_afasy_online',
          reciterName: 'تبارك • العفاسي',
          title: 'سورة تبارك (الملك) كاملة - مشاري العفاسي',
          source: 'https://server8.mp3quran.net/afs/067.mp3',
        ),
        AudioReciterOption(
          id: 'mulk_muaiqly_online',
          reciterName: 'تبارك • المعيقلي',
          title: 'سورة تبارك (الملك) كاملة - ماهر المعيقلي',
          source: 'https://server12.mp3quran.net/maher/067.mp3',
        ),
        AudioReciterOption(
          id: 'mulk_dosari_online',
          reciterName: 'تبارك • الدوسري',
          title: 'سورة تبارك (الملك) كاملة - ياسر الدوسري',
          source: 'https://server11.mp3quran.net/yasser/067.mp3',
        ),
        AudioReciterOption(
          id: 'mulk_ghamdi_online',
          reciterName: 'تبارك • سعد الغامدي',
          title: 'سورة تبارك (الملك) كاملة - سعد الغامدي',
          source: 'https://server7.mp3quran.net/s_gmd/067.mp3',
        ),
        AudioReciterOption(
          id: 'mulk_minshawi_online',
          reciterName: 'تبارك • المنشاوي',
          title: 'سورة تبارك (الملك) كاملة - المنشاوي',
          source: 'https://server10.mp3quran.net/minsh/067.mp3',
        ),
        AudioReciterOption(
          id: 'mulk_qatami_online',
          reciterName: 'تبارك • ناصر القطامي',
          title: 'سورة تبارك (الملك) كاملة - ناصر القطامي',
          source: 'https://cdn.mp3quran.net/audio/nasser-qatami/r1/067.mp3',
        ),
        AudioReciterOption(
          id: 'mulk_fares_online',
          reciterName: 'تبارك • فارس عباد',
          title: 'سورة تبارك (الملك) كاملة - فارس عباد',
          source: 'https://cdn.mp3quran.net/audio/fares-abbad/r1/067.mp3',
        ),
        AudioReciterOption(
          id: 'mulk_balushi_online',
          reciterName: 'تبارك • هزاع البلوشي',
          title: 'سورة تبارك (الملك) كاملة - هزاع البلوشي',
          source: 'https://cdn.mp3quran.net/audio/hazza-balushi/r1/067.mp3',
        ),
        AudioReciterOption(
          id: 'mulk_darbali_online',
          reciterName: 'تبارك • بلال دربلي',
          title: 'سورة تبارك (الملك) كاملة - بلال دربلي',
          source: 'https://archive.org/download/bilal-darbali/067.mp3',
        ),
      ],
    ),
    AdhkarTextFileSpec(
      key: 'after_prayer',
      title: 'أذكار بعد الصلاة',
      category: 'أذكار بعد الصلاة',
      fileName: 'after_prayer_adhkar.dart',
      audioTitle: 'أذكار بعد الصلاة',
      audioOptions: [
        AudioReciterOption(
          id: 'after_prayer_hisn_full',
          reciterName: 'حصن المسلم كاملة',
          title: 'الأذكار بعد السلام من الصلاة كاملة - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/ar_7esn_AlMoslem_by_Doors_026.mp3',
        ),
        AudioReciterOption(
          id: 'after_prayer_ghamdi_1',
          reciterName: 'سعد الغامدي',
          title: 'أذكار بعد السلام من الصلاة - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr82.mp3',
        ),
        AudioReciterOption(
          id: 'after_prayer_ghamdi_kursi',
          reciterName: 'سعد الغامدي • الكرسي',
          title: 'آية الكرسي بعد الصلاة - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr80.mp3',
        ),
        AudioReciterOption(
          id: 'after_prayer_ghamdi_muawwidhat',
          reciterName: 'سعد الغامدي • المعوذات',
          title: 'المعوذات بعد الصلاة - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr79.mp3',
        ),
        AudioReciterOption(
          id: 'after_prayer_afasy_dua',
          reciterName: 'مشاري العفاسي • الدعاء',
          title: 'الدعاء المعلّم وأذكار الصلاة - العفاسي',
          source: 'https://archive.org/download/Ad3ya-Adkar_Mawsoa-mp3/064.mp3',
        ),
        AudioReciterOption(
          id: 'after_prayer_kursi',
          reciterName: 'آية الكرسي',
          title: 'آية الكرسي بعد الصلاة',
          source: 'https://www.hisnmuslim.com/audio/ar/75.mp3',
        ),
        AudioReciterOption(
          id: 'after_prayer_ikhlas',
          reciterName: 'الإخلاص • العفاسي',
          title: 'سورة الإخلاص بعد الصلاة',
          source: 'https://server8.mp3quran.net/afs/112.mp3',
        ),
        AudioReciterOption(
          id: 'after_prayer_falaq',
          reciterName: 'الفلق • العفاسي',
          title: 'سورة الفلق بعد الصلاة',
          source: 'https://server8.mp3quran.net/afs/113.mp3',
        ),
        AudioReciterOption(
          id: 'after_prayer_nas',
          reciterName: 'الناس • العفاسي',
          title: 'سورة الناس بعد الصلاة',
          source: 'https://server8.mp3quran.net/afs/114.mp3',
        ),
      ],
    ),
    AdhkarTextFileSpec(
      key: 'istikhara',
      title: 'الاستخارة',
      category: 'الاستخارة',
      fileName: 'istikhara_adhkar.dart',
      audioTitle: 'دعاء الاستخارة',
      audioOptions: [
        AudioReciterOption(
          id: 'istikhara_hisn_full',
          reciterName: 'حصن المسلم كاملة',
          title: 'دعاء صلاة الاستخارة كاملاً - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/ar_7esn_AlMoslem_by_Doors_027.mp3',
        ),
        AudioReciterOption(
          id: 'istikhara_ghamdi_dua',
          reciterName: 'سعد الغامدي',
          title: 'دعاء الاستخارة كاملاً - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr53.mp3',
        ),
        AudioReciterOption(
          id: 'istikhara_clear_recitation',
          reciterName: 'دعاء الاستخارة مجوّد',
          title: 'دعاء صلاة الاستخارة من حصن المسلم',
          source: 'https://archive.org/download/1443-mp-3-160-k_202211/%D8%AF%D8%B9%D8%A7%D8%A1%20%D8%B5%D9%84%D8%A7%D8%A9%20%D8%A7%D9%84%D8%A7%D8%B3%D8%AA%D8%AE%D8%A7%D8%B1%D8%A9%20_%201443%20%D9%85%D9%86%20%D8%A3%D8%B0%D9%83%D8%A7%D8%B1%20%D8%AD%D8%B5%D9%86%20%D8%A7%D9%84%D9%85%D8%B3%D9%84%D9%85(MP3_160K).mp3',
        ),
        AudioReciterOption(
          id: 'istikhara_hani_dua',
          reciterName: 'هاني محمد نصر',
          title: 'دعاء صلاة الاستخارة - هاني محمد نصر',
          source: 'https://archive.org/download/Ad3ya-Adkar_Mawsoa-mp3/059-.mp3',
        ),
        AudioReciterOption(
          id: 'istikhara_hamm',
          reciterName: 'دعاء الكرب والهم',
          title: 'دعاء الكرب والهم - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/121.mp3',
        ),
        AudioReciterOption(
          id: 'istikhara_istighfar',
          reciterName: 'سيد الاستغفار',
          title: 'سيد الاستغفار - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/79.mp3',
        ),
      ],
    ),
    AdhkarTextFileSpec(
      key: 'travel',
      title: 'السفر',
      category: 'دعاء السفر',
      fileName: 'travel_adhkar.dart',
      audioTitle: 'دعاء السفر',
      audioOptions: [
        AudioReciterOption(
          id: 'travel_hisn_full',
          reciterName: 'حصن المسلم كاملة',
          title: 'دعاء السفر كاملاً - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/ar_7esn_AlMoslem_by_Doors_097.mp3',
        ),
        AudioReciterOption(
          id: 'travel_ghamdi_dua',
          reciterName: 'سعد الغامدي',
          title: 'دعاء ركوب الدابة والسفر - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr44.mp3',
        ),
        AudioReciterOption(
          id: 'travel_afasy_full',
          reciterName: 'مشاري العفاسي',
          title: 'دعاء السفر كاملاً - مشاري العفاسي',
          source: 'https://archive.org/download/mp-3-160-k_20221128/%D8%AF%D8%B9%D8%A7%D8%A1%20%D8%A7%D9%84%D8%B3%D9%81%D8%B1%20%D8%A7%D9%84%D8%B4%D9%8A%D8%AE%20%D9%85%D8%B4%D8%A7%D8%B1%D9%8A%20%D8%A7%D9%84%D8%B9%D9%81%D8%A7%D8%B3%D9%8A%28MP3_160K%29.mp3',
        ),
        AudioReciterOption(
          id: 'travel_saudia_dua',
          reciterName: 'دعاء السفر كاملاً',
          title: 'دعاء السفر الكامل المأثور',
          source: 'https://archive.org/download/20251008_20251008_1249/%D8%AF%D8%B9%D8%A7%D8%A1%20%D8%A7%D9%84%D8%B3%D9%81%D8%B1%20%D9%85%D9%86%20%D8%A7%D9%84%D8%AE%D8%B7%D9%88%D8%B7%20%D8%A7%D9%84%D8%AC%D9%88%D9%8A%D8%A9%20%D8%A7%D9%84%D8%B3%D8%B9%D9%88%D8%AF%D9%8A%D8%A9.mp3',
        ),
        AudioReciterOption(
          id: 'travel_ghamdi_exit',
          reciterName: 'الغامدي • الخروج',
          title: 'أذكار الخروج من المنزل - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr2.mp3',
        ),
        AudioReciterOption(
          id: 'travel_ghamdi_return',
          reciterName: 'الغامدي • الرجوع',
          title: 'دعاء الرجوع من السفر - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr51.mp3',
        ),
        AudioReciterOption(
          id: 'travel_ghamdi_thanaya',
          reciterName: 'الغامدي • الطريق',
          title: 'ما يقول المسافر إذا صعد الثنايا - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr18.mp3',
        ),
        AudioReciterOption(
          id: 'travel_darbali_kursi',
          reciterName: 'بلال دربلي • التحصين',
          title: 'آية الكرسي للحفظ في السفر (25 مرة) - بلال دربلي',
          source: 'https://archive.org/download/ayatul-kursi-bilal-darbali-25-x-repeated-quran-recitation-4-k-sahih-ummah/Ayatul%20Kursi%20%28%D8%A2%DB%8C%D8%AA%20%D8%A7%D9%84%DA%A9%D8%B1%D8%B3%DB%8C%29%20-%20%D8%A8%D9%84%D8%A7%D9%84%20%D8%AF%D8%B1%D8%A8%D8%A7%D9%84%D9%8A%20_%20Bilal%20Darbali%20_%2025X%20Repeated%20_%20Quran%20Recitation%20%284K%29%20-%20Sahih%20Ummah.mp3',
        ),
        AudioReciterOption(
          id: 'travel_exit',
          reciterName: 'دعاء الخروج',
          title: 'دعاء الخروج من المنزل - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/16.mp3',
        ),
        AudioReciterOption(
          id: 'travel_kursi',
          reciterName: 'آية الكرسي',
          title: 'آية الكرسي للحفظ - حصن المسلم',
          source: 'https://www.hisnmuslim.com/audio/ar/75.mp3',
        ),
      ],
    ),
    AdhkarTextFileSpec(
      key: 'wird',
      title: 'الورد',
      category: 'الورد',
      fileName: 'wird_items.dart',
      audioTitle: 'الورد والذكر',
      audioOptions: [
        AudioReciterOption(
          id: 'wird_istighfar',
          reciterName: 'سيد الاستغفار',
          title: 'سيد الاستغفار - الورد اليومي',
          source: 'https://www.hisnmuslim.com/audio/ar/79.mp3',
        ),
        AudioReciterOption(
          id: 'wird_mulk_afasy',
          reciterName: 'الملك • العفاسي',
          title: 'سورة الملك كاملة - مشاري العفاسي',
          source: 'https://server8.mp3quran.net/afs/067.mp3',
        ),
        AudioReciterOption(
          id: 'wird_mulk_ghamdi',
          reciterName: 'الملك • سعد الغامدي',
          title: 'سورة الملك كاملة - سعد الغامدي',
          source: 'https://cdn.mp3quran.net/audio/saad-ghamdi/r1/067.mp3',
        ),
        AudioReciterOption(
          id: 'wird_mulk_qatami',
          reciterName: 'الملك • ناصر القطامي',
          title: 'سورة الملك كاملة - ناصر القطامي',
          source: 'https://cdn.mp3quran.net/audio/nasser-qatami/r1/067.mp3',
        ),
        AudioReciterOption(
          id: 'wird_mulk_maher',
          reciterName: 'الملك • ماهر المعيقلي',
          title: 'سورة الملك كاملة - ماهر المعيقلي',
          source: 'https://cdn.mp3quran.net/audio/maher-muaiqly/r1/067.mp3',
        ),
        AudioReciterOption(
          id: 'wird_mulk_fares',
          reciterName: 'الملك • فارس عباد',
          title: 'سورة الملك كاملة - فارس عباد',
          source: 'https://cdn.mp3quran.net/audio/fares-abbad/r1/067.mp3',
        ),
        AudioReciterOption(
          id: 'wird_mulk_balushi',
          reciterName: 'الملك • هزاع البلوشي',
          title: 'سورة الملك كاملة - هزاع البلوشي',
          source: 'https://cdn.mp3quran.net/audio/hazza-balushi/r1/067.mp3',
        ),
        AudioReciterOption(
          id: 'wird_mulk_minshawi',
          reciterName: 'الملك • المنشاوي',
          title: 'سورة الملك كاملة - محمد صديق المنشاوي',
          source: 'https://cdn.mp3quran.net/audio/muhammad-minshawi/r1/067.mp3',
        ),
        AudioReciterOption(
          id: 'wird_mulk_darbali',
          reciterName: 'الملك • بلال دربلي',
          title: 'سورة الملك كاملة - بلال دربلي',
          source: 'https://archive.org/download/bilal-darbali/067.mp3',
        ),
        AudioReciterOption(
          id: 'wird_ghamdi_dhakirin',
          reciterName: 'الغامدي • الذاكرون',
          title: 'الذاكرون الله كثيراً - سعد الغامدي',
          source: 'https://archive.org/download/aldker/Adkr58.mp3',
        ),
      ],
    ),
  ];

  StreamSubscription<ExternalAudioSession?>? _audioSessionSub;
  StreamSubscription<void>? _catalogSub;
  Timer? _audioProgressTimer;
  late final PageController _pageController;

  int _selectedIndex = 0;
  int _audioPositionMs = 0;
  int _audioDurationMs = 0;

  bool _loading = true;
  bool _audioLoading = false;
  bool _isPaused = false;
  bool _showFullAudioBar = false;

  DynamicCatalogData _dynamicCatalog = DynamicCatalogData.empty();
  Map<String, List<AudioReciterOption>> _officialAudioOptionsByKey = {};
  List<AdhkarTextFileSpec> _allSpecs = _defaultAdhkarFiles;

  Map<String, List<AdhkarEntryRecord>> _entriesByFileKey = {};
  Map<String, String> _customAudioUrlsByFileKey = {};
  Map<String, String> _selectedReciterIdByFileKey = {};
  Map<String, List<AdhkarEntryRecord>> _unmappedLegacyEntries = {};
  Map<String, List<String>> _replacedBaseIds = {};

  Map<String, String> _downloadedPathsByOptionId = {};
  Map<String, int> _downloadedFileSizeByOptionId = {};
  final Set<String> _downloadingOptionIds = {};
  final Set<String> _autoCachingOptionIds = {};
  final Map<String, int> _downloadReceivedBytesByOptionId = {};
  final Map<String, int> _downloadTotalBytesByOptionId = {};
  final Map<String, Future<String?>> _activeDownloadFutures = {};
  final ValueNotifier<int> _downloadUiNotifier = ValueNotifier<int>(0);

  void _notifyDownloadUi() {
    _downloadUiNotifier.value = _downloadUiNotifier.value + 1;
  }

  final Map<String, int> _remainingCounts = {};
  final Set<String> _poppingEntryIds = {};
  final Set<String> _dismissedEntryIds = {};

  String? _playingKey;
  int _audioPlayReqToken = 0;

  String get _activeFont => widget.fontFamily;

  void _selectCategoryIndex(int targetIndex, {bool animatePage = true}) {
    final clamped = targetIndex.clamp(0, _allSpecs.length - 1).toInt();
    final changed = _selectedIndex != clamped;
    if (changed) {
      _resetSessionProgress();
      setState(() => _selectedIndex = clamped);
    }
    if (animatePage && _pageController.hasClients) {
      final currentPage = _pageController.page?.round() ?? _pageController.initialPage;
      if (currentPage != clamped) {
        unawaited(
          _pageController.animateToPage(
            clamped,
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
          ),
        );
      }
    }
  }

  String _cleanLeadingDhikrNumber(String rawText) {
    final trimmed = rawText.trimLeft();
    return trimmed.replaceFirst(
      RegExp(r'^[0-9٠-٩]{1,3}\s*[-–—).:：]\s*'),
      '',
    );
  }

  String _sanitizeFileSlug(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return cleaned.isEmpty ? 'audio_track' : cleaned;
  }

  bool _isLocalFileSource(String source) {
    final trimmed = source.trim();
    if (trimmed.isEmpty) return false;
    return trimmed.startsWith('/') ||
        trimmed.startsWith('file://') ||
        trimmed.contains(':\\') ||
        trimmed.contains(':/');
  }

  bool _isAvailableOffline(AudioReciterOption option) {
    if (!option.isOnline) return true;
    return _localPathForOption(option) != null;
  }

  String? _localPathForOption(AudioReciterOption option) {
    final saved = _downloadedPathsByOptionId[option.id];
    if (saved != null && saved.isNotEmpty) {
      final f = File(saved);
      if (f.existsSync() && f.lengthSync() >= 1024) {
        return saved;
      }
    }
    return null;
  }

  Future<void> _persistDownloadedAudios() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _downloadedAudiosKey,
      jsonEncode(_downloadedPathsByOptionId),
    );
  }

  bool _isDownloadingOption(String optionId) {
    return _downloadingOptionIds.contains(optionId) ||
        _autoCachingOptionIds.contains(optionId);
  }

  String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(0)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  double? _downloadRatioFor(String optionId) {
    final total = _downloadTotalBytesByOptionId[optionId] ?? 0;
    if (total <= 0) return null;
    final received = _downloadReceivedBytesByOptionId[optionId] ?? 0;
    return (received / total).clamp(0.0, 1.0);
  }

  String _downloadProgressText(AudioReciterOption option) {
    if (_isDownloadingOption(option.id)) {
      final received = _downloadReceivedBytesByOptionId[option.id] ?? 0;
      final total = _downloadTotalBytesByOptionId[option.id] ?? 0;
      if (total > 0) {
        final pct = ((received / total) * 100).clamp(0, 100).round();
        return '$pct% • ${_formatBytes(received)} / ${_formatBytes(total)}';
      }
      if (received > 0) {
        return 'تم تحميل ${_formatBytes(received)}';
      }
      return 'جاري بدء التحميل...';
    }
    if (!option.isOnline) {
      return 'محلي داخل التطبيق (بدون نت)';
    }
    if (_localPathForOption(option) != null) {
      final savedSize = _downloadedFileSizeByOptionId[option.id] ?? 0;
      return savedSize > 0
          ? 'محفوظ ويعمل بدون نت (${_formatBytes(savedSize)})'
          : 'محفوظ ويعمل بدون نت';
    }
    return 'بالنت (استمع مرة ليُحفظ بدون نت)';
  }

  bool _isDirectDownloadableUrl(String source) {
    final uri = Uri.tryParse(source.trim());
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
      return false;
    }
    final lowerPath = uri.path.toLowerCase();
    if (lowerPath.contains('/radio/')) return false;
    return lowerPath.endsWith('.mp3') ||
        lowerPath.endsWith('.m4a') ||
        lowerPath.endsWith('.aac') ||
        lowerPath.endsWith('.ogg') ||
        lowerPath.endsWith('.wav') ||
        !lowerPath.contains('.');
  }

  Future<String?> _downloadAudioToLocalStorage(
    AudioReciterOption option, {
    bool silentAutoCache = false,
    bool forceRedownload = false,
  }) async {
    if (!forceRedownload) {
      final existing = _localPathForOption(option);
      if (existing != null) return existing;
    }

    if (!_isDirectDownloadableUrl(option.source)) {
      if (!silentAutoCache && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'هذا الرابط بث إذاعي مباشر ولا يُحفظ كملف ثابت.',
              style: TextStyle(fontFamily: _activeFont),
            ),
          ),
        );
      }
      return null;
    }

    final inFlight = _activeDownloadFutures[option.id];
    if (inFlight != null) {
      if (!silentAutoCache && mounted) {
        setState(() {
          _autoCachingOptionIds.remove(option.id);
          _downloadingOptionIds.add(option.id);
        });
      }
      return await inFlight;
    }

    final future = _performAudioDownload(
      option,
      silentAutoCache: silentAutoCache,
    );
    _activeDownloadFutures[option.id] = future;
    try {
      return await future;
    } finally {
      _activeDownloadFutures.remove(option.id);
    }
  }

  Future<String?> _performAudioDownload(
    AudioReciterOption option, {
    required bool silentAutoCache,
  }) async {
    if (silentAutoCache) {
      if (mounted) {
        setState(() {
          _autoCachingOptionIds.add(option.id);
          _downloadReceivedBytesByOptionId[option.id] = 0;
          _downloadTotalBytesByOptionId.remove(option.id);
        });
      } else {
        _autoCachingOptionIds.add(option.id);
      }
    } else {
      if (mounted) {
        setState(() {
          _downloadingOptionIds.add(option.id);
          _downloadReceivedBytesByOptionId[option.id] = 0;
          _downloadTotalBytesByOptionId.remove(option.id);
        });
      } else {
        _downloadingOptionIds.add(option.id);
      }
    }
    _notifyDownloadUi();

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    File? tmpFile;
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final audioDir = Directory('${docsDir.path}/azkari_downloaded_audio');
      if (!await audioDir.exists()) {
        await audioDir.create(recursive: true);
      }

      final uri = Uri.parse(option.source.trim());
      final req = await client.getUrl(uri);
      req.headers.set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36',
      );
      final resp = await req.close().timeout(const Duration(seconds: 40));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw HttpException('HTTP ${resp.statusCode}');
      }

      final contentType =
          (resp.headers.contentType?.mimeType ?? '').toLowerCase();
      if (contentType.startsWith('text/html')) {
        throw const FormatException('الرابط ليس ملفاً صوتياً مباشراً');
      }

      final ext = uri.path.toLowerCase().endsWith('.m4a')
          ? 'm4a'
          : uri.path.toLowerCase().endsWith('.ogg')
              ? 'ogg'
              : 'mp3';
      final fileName =
          '${_sanitizeFileSlug(option.id)}_${uri.path.hashCode.abs()}.$ext';
      final outFile = File('${audioDir.path}/$fileName');
      tmpFile = File('${outFile.path}.part');

      final int totalBytes = resp.contentLength;
      if (mounted && totalBytes > 0) {
        setState(() {
          _downloadTotalBytesByOptionId[option.id] = totalBytes;
        });
        _notifyDownloadUi();
      }

      int receivedBytes = 0;
      DateTime lastUiUpdate = DateTime.now();
      final sink = tmpFile.openWrite();
      try {
        await for (final chunk in resp.timeout(const Duration(seconds: 45))) {
          sink.add(chunk);
          receivedBytes += chunk.length;
          final now = DateTime.now();
          if (mounted && now.difference(lastUiUpdate).inMilliseconds >= 150) {
            lastUiUpdate = now;
            setState(() {
              _downloadReceivedBytesByOptionId[option.id] = receivedBytes;
            });
            _notifyDownloadUi();
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }

      if (!await tmpFile.exists() || await tmpFile.length() < 1024) {
        if (await tmpFile.exists()) await tmpFile.delete();
        throw const FormatException('الملف المحمّل غير مكتمل');
      }

      if (await outFile.exists()) {
        await outFile.delete();
      }
      await tmpFile.rename(outFile.path);
      final int finalSize = await outFile.length();

      if (mounted) {
        setState(() {
          _downloadedPathsByOptionId[option.id] = outFile.path;
          _downloadedFileSizeByOptionId[option.id] = finalSize;
        });
      } else {
        _downloadedPathsByOptionId[option.id] = outFile.path;
        _downloadedFileSizeByOptionId[option.id] = finalSize;
      }
      _notifyDownloadUi();
      await _persistDownloadedAudios();

      final bool notifyUser =
          !silentAutoCache || _downloadingOptionIds.contains(option.id);
      if (notifyUser && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تم تحميل (${option.reciterName}) بحجم ${_formatBytes(finalSize)} للعمل بدون نت.',
              style: TextStyle(fontFamily: _activeFont),
            ),
          ),
        );
      }
      return outFile.path;
    } catch (_) {
      try {
        if (tmpFile != null && await tmpFile.exists()) {
          await tmpFile.delete();
        }
      } catch (_) {}
      final bool notifyError =
          !silentAutoCache || _downloadingOptionIds.contains(option.id);
      if (notifyError && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تعذر تحميل الصوت الآن. تأكد من الاتصال بالإنترنت.',
              style: TextStyle(fontFamily: _activeFont),
            ),
          ),
        );
      }
      return null;
    } finally {
      client.close(force: true);
      if (mounted) {
        setState(() {
          _autoCachingOptionIds.remove(option.id);
          _downloadingOptionIds.remove(option.id);
          _downloadReceivedBytesByOptionId.remove(option.id);
          _downloadTotalBytesByOptionId.remove(option.id);
        });
      } else {
        _autoCachingOptionIds.remove(option.id);
        _downloadingOptionIds.remove(option.id);
        _downloadReceivedBytesByOptionId.remove(option.id);
        _downloadTotalBytesByOptionId.remove(option.id);
      }
      _notifyDownloadUi();
    }
  }

  Future<void> _deleteDownloadedAudio(AudioReciterOption option) async {
    final path = _downloadedPathsByOptionId.remove(option.id);
    _downloadedFileSizeByOptionId.remove(option.id);
    if (path != null && path.isNotEmpty) {
      try {
        final f = File(path);
        if (await f.exists()) {
          await f.delete();
        }
      } catch (_) {}
    }
    _notifyDownloadUi();
    await _persistDownloadedAudios();
    if (mounted) {
      setState(() {});
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تم حذف النسخة المحمّلة من (${option.reciterName}).',
            style: TextStyle(fontFamily: _activeFont),
          ),
        ),
      );
    }
  }

  Future<List<FileSystemEntity>> _listLocalAudioFiles() async {
    final results = <FileSystemEntity>[];
    try {
      final docsDir = await getApplicationDocumentsDirectory();
      final appAudioDir = Directory('${docsDir.path}/azkari_downloaded_audio');
      if (await appAudioDir.exists()) {
        for (final entity in appAudioDir.listSync()) {
          if (entity is File && !entity.path.endsWith('.part')) {
            results.add(entity);
          }
        }
      }
    } catch (_) {}
    return results;
  }

  Future<Map<String, String>?> _pickAudioFromDevice() async {
    try {
      final res = await _deviceAudioChannel.invokeMethod<dynamic>('pickAudio');
      if (res is Map) {
        final path = (res['path'] ?? res['uri'] ?? '').toString().trim();
        final name = (res['name'] ?? '').toString().trim();
        if (path.isNotEmpty) {
          return {'path': path, 'name': name};
        }
      } else if (res is String && res.trim().isNotEmpty) {
        return {'path': res.trim(), 'name': ''};
      }
    } catch (_) {}
    return null;
  }

  void _resetSessionProgress({bool notify = false}) {
    _remainingCounts.clear();
    _poppingEntryIds.clear();
    _dismissedEntryIds.clear();
    if (notify && mounted) {
      setState(() {});
    }
  }

  int _effectiveRemainingFor(AdhkarEntryRecord item) {
    final base = item.count < 1 ? 1 : item.count;
    return _remainingCounts[item.id] ?? base;
  }

  Future<void> _handleDhikrStep(AdhkarEntryRecord item) async {
    if (_poppingEntryIds.contains(item.id) ||
        _dismissedEntryIds.contains(item.id)) {
      return;
    }

    final currentRemaining = _effectiveRemainingFor(item);
    HapticFeedback.lightImpact();

    if (currentRemaining > 1) {
      setState(() {
        _remainingCounts[item.id] = currentRemaining - 1;
      });
      return;
    }

    setState(() {
      _remainingCounts[item.id] = 0;
      _poppingEntryIds.add(item.id);
    });

    unawaited(widget.onDhikrDone());
  }

  void _finishBubblePop(String entryId) {
    if (!mounted) return;
    setState(() {
      _poppingEntryIds.remove(entryId);
      _dismissedEntryIds.add(entryId);
    });
  }

  /// تحميل روابط التلاوات من واجهة MP3Quran الرسمية.
  /// لا يتم تركيب روابط MP3 يدوياً؛ نعتمد على الخادم وقائمة السور
  /// التي يعيدها الموقع، وبذلك لا نعرض سورة غير موجودة للقارئ.
  Future<void> _loadOfficialAudioCatalog() async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);

    try {
      final request = await client
          .getUrl(Uri.parse('https://mp3quran.net/api/v3/reciters?language=ar'))
          .timeout(const Duration(seconds: 12));
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');

      final response = await request.close().timeout(
            const Duration(seconds: 15),
          );
      if (response.statusCode != HttpStatus.ok) return;

      final body = await response.transform(utf8.decoder).join().timeout(
            const Duration(seconds: 15),
          );
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['reciters'] is! List) return;

      const requestedReciters = <String, List<String>>{
        'maher': ['ماهر المعيقلي', 'maher almuaiqly', 'maher al-muaiqly'],
        'faris': ['فارس عباد', 'fares abbad', 'faris abbad'],
        'qatami': ['ناصر القطامي', 'nasser al qatami', 'nasser al-qatami'],
        'ghamdi': ['سعد الغامدي', 'saad al ghamdi', 'saad al-ghamdi'],
        'islam_sobhi': ['إسلام صبحي', 'اسلام صبحي', 'islam sobhi'],
        'minshawi': [
          'محمد صديق المنشاوي',
          'محمد صديق المنشاوى',
          'mohamed siddiq al-minshawi',
          'mohammad siddiq al-minshawi',
          'minshawi',
        ],
        'balushi': ['هزاع البلوشي', 'hazza al-balushi', 'hazza al balushi'],
        'bilal_darbali': ['بلال دربالي', 'بلال الدربلي', 'bilal darbali'],
      };

      String normalize(String value) => value
          .toLowerCase()
          .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();

      const categorySurahs = <String, List<int>>{
        'my_notifications': [112, 113, 114, 67],
        'morning': [112, 113, 114],
        'evening': [112, 113, 114],
        'ruqyah': [1, 2, 113, 114],
        'maathura': [1],
        'friday_kahf': [62, 18, 67],
        'after_prayer': [112, 113, 114],
        'istikhara': [1, 112],
        'travel': [112, 113, 114],
        'wird': [67, 112, 113, 114],
      };

      const surahNames = <int, String>{
        1: 'الفاتحة',
        2: 'البقرة',
        18: 'الكهف',
        62: 'الجمعة',
        67: 'الملك',
        112: 'الإخلاص',
        113: 'الفلق',
        114: 'الناس',
      };

      final result = <String, List<AudioReciterOption>>{};
      for (final rawReciter in decoded['reciters'] as List) {
        if (rawReciter is! Map) continue;
        final rawName = (rawReciter['name'] ?? '').toString();
        final normalizedName = normalize(rawName);
        if (normalizedName.isEmpty) continue;

        String? requestedId;
        String? displayName;
        for (final entry in requestedReciters.entries) {
          if (entry.value.any(
            (alias) => normalizedName.contains(normalize(alias)),
          )) {
            requestedId = entry.key;
            displayName = entry.value.first;
            break;
          }
        }
        if (requestedId == null || displayName == null) continue;

        final reads = rawReciter['moshaf'];
        if (reads is! List) continue;

        for (final rawRead in reads) {
          if (rawRead is! Map) continue;
          final rawServer = (rawRead['server'] ?? '').toString().trim();
          if (rawServer.isEmpty) continue;

          final serverUri = Uri.tryParse(
            rawServer.endsWith('/') ? rawServer : '$rawServer/',
          );
          if (serverUri == null ||
              (serverUri.scheme != 'https' && serverUri.scheme != 'http')) {
            continue;
          }

          final rawSurahList = (rawRead['surah_list'] ?? '').toString();
          final availableSurahs = rawSurahList
              .split(',')
              .map((value) => int.tryParse(value.trim()))
              .whereType<int>()
              .toSet();
          final readId = (rawRead['id'] ?? 'read').toString();

          for (final categoryEntry in categorySurahs.entries) {
            final options = result.putIfAbsent(
              categoryEntry.key,
              () => <AudioReciterOption>[],
            );

            for (final surahNumber in categoryEntry.value) {
              if (!availableSurahs.contains(surahNumber)) continue;
              final surahName = surahNames[surahNumber] ?? 'رقم $surahNumber';
              final surahFile = surahNumber.toString().padLeft(3, '0');
              final source = serverUri.resolve('$surahFile.mp3').toString();

              options.add(
                AudioReciterOption(
                  id: 'mp3quran_${categoryEntry.key}_${requestedId}_${readId}_$surahFile',
                  reciterName: '$surahName • $displayName',
                  title: 'سورة $surahName - $displayName',
                  source: source,
                ),
              );
            }
          }
        }
      }

      if (!mounted || result.isEmpty) return;
      for (final entry in result.entries) {
        final seen = <String>{};
        entry.value.removeWhere((option) => !seen.add(option.source));
      }

      setState(() {
        _officialAudioOptionsByKey = result;
      });
    } catch (_) {
      // انقطاع الإنترنت لا يعطل التطبيق؛ تبقى الخيارات الصوتية الأصلية.
    } finally {
      client.close(force: true);
    }
  }

  List<AudioReciterOption> _audioOptionsFor(AdhkarTextFileSpec spec) {
    final options = <AudioReciterOption>[...spec.audioOptions];
    final existingIds = options.map((e) => e.id).toSet();
    final existingSources = options.map((e) => e.source).toSet();
    final officialOptions =
        _officialAudioOptionsByKey[spec.key] ?? const <AudioReciterOption>[];
    for (final option in officialOptions) {
      if (!existingSources.contains(option.source) &&
          !existingIds.contains(option.id)) {
        options.add(option);
        existingIds.add(option.id);
        existingSources.add(option.source);
      }
    }

    final extra = _dynamicCatalog.extraRecitersByKey[spec.key] ?? const [];

    for (final opt in extra) {
      if (!existingSources.contains(opt.source) &&
          !existingIds.contains(opt.id)) {
        options.add(opt);
        existingIds.add(opt.id);
        existingSources.add(opt.source);
      }
    }

    final customUrl = _customAudioUrlsByFileKey[spec.key];
    if (customUrl != null &&
        customUrl.trim().isNotEmpty &&
        !existingSources.contains(customUrl.trim())) {
      final isLocal = _isLocalFileSource(customUrl.trim());
      final localName = customUrl.trim().split(RegExp(r'[/\\]')).last;
      options.insert(
        0,
        AudioReciterOption(
          id: 'custom_url_${spec.key}',
          reciterName: isLocal ? 'صوت محلي' : 'رابط مخصص',
          title: isLocal && localName.isNotEmpty
              ? localName
              : (spec.audioTitle ?? spec.title),
          source: customUrl.trim(),
          isCustom: true,
        ),
      );
    }
    return options;
  }

  AudioReciterOption? _activeReciterOption(AdhkarTextFileSpec spec) {
    final options = _audioOptionsFor(spec);
    if (options.isEmpty) return null;
    final selectedId = _selectedReciterIdByFileKey[spec.key];
    if (selectedId != null) {
      for (final opt in options) {
        if (opt.id == selectedId) return opt;
      }
    }
    final customUrl = _customAudioUrlsByFileKey[spec.key];
    if (customUrl != null && customUrl.trim().isNotEmpty) {
      for (final opt in options) {
        if (opt.source == customUrl.trim()) return opt;
      }
    }
    return options.first;
  }

  void _syncFromExternalSession(ExternalAudioSession? session) {
    if (!mounted) return;
    if (session == null) {
      _audioProgressTimer?.cancel();
      setState(() {
        _playingKey = null;
        _isPaused = false;
        _audioLoading = false;
        _audioPositionMs = 0;
        _audioDurationMs = 0;
      });
      return;
    }

    setState(() {
      _playingKey = session.id;
      _isPaused = !session.isPlaying;
      _audioLoading = false;
    });
    _startAudioProgressPolling();
  }

  Future<void> _refreshAudioProgressOnce() async {
    final progress = await NotificationService.getAudioProgress();
    if (!mounted || progress == null) return;
    setState(() {
      _audioPositionMs = progress['positionMs'] ?? 0;
      _audioDurationMs = progress['durationMs'] ?? 0;
      _isPaused = (progress['isPlaying'] ?? 0) == 0;
    });
  }

  void _startAudioProgressPolling() {
    _audioProgressTimer?.cancel();
    unawaited(_refreshAudioProgressOnce());
    _audioProgressTimer = Timer.periodic(
      const Duration(milliseconds: 700),
      (_) => unawaited(_refreshAudioProgressOnce()),
    );
  }

  String _formatAudioTime(int milliseconds) {
    final seconds = (milliseconds ~/ 1000).clamp(0, 86400);
    final minutes = seconds ~/ 60;
    return '${minutes.toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  void initState() {
    super.initState();

    _selectedIndex =
        widget.initialCategoryIndex.clamp(0, _allSpecs.length - 1).toInt();
    _pageController = PageController(initialPage: _selectedIndex);

    unawaited(_loadAllAdhkar());
    unawaited(_loadOfficialAudioCatalog());
    _syncFromExternalSession(NotificationService.currentAudioSession);

    _audioSessionSub = NotificationService.audioSessionStream.listen(
      _syncFromExternalSession,
    );
    _catalogSub = DynamicCatalogService.catalogUpdatedStream.listen((_) {
      unawaited(_loadAllAdhkar());
    });
  }

  @override
  void didUpdateWidget(covariant AdhkarTab oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.initialCategoryIndex != widget.initialCategoryIndex) {
      _selectCategoryIndex(widget.initialCategoryIndex, animatePage: true);
    }
  }

  @override
  void dispose() {
    _resetSessionProgress();
    _pageController.dispose();
    _downloadUiNotifier.dispose();
    _audioSessionSub?.cancel();
    _catalogSub?.cancel();
    _audioProgressTimer?.cancel();
    super.dispose();
  }

  String _keyForCategory(String category) {
    for (final spec in _defaultAdhkarFiles) {
      if (spec.category == category) {
        return spec.key;
      }
    }
    return '';
  }

  Future<void> _loadAllAdhkar() async {
    if (mounted) {
      setState(() => _loading = true);
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final dynamicCatalog = await DynamicCatalogService.loadCatalog();

      final combinedSpecs = <AdhkarTextFileSpec>[
        ..._defaultAdhkarFiles,
        for (final dynCat in dynamicCatalog.extraCategories)
          if (!_defaultAdhkarFiles.any((d) => d.key == dynCat.key))
            AdhkarTextFileSpec(
              key: dynCat.key,
              title: dynCat.title,
              category: dynCat.title,
              fileName: 'محتوى مفتوح',
              audioTitle: dynCat.audioTitle,
              audioOptions: dynCat.audioOptions,
              isDynamic: true,
            ),
      ];

      final defaultBundle = AdhkarBundleRepository.buildDefaultBundle();
      final entriesMap = <String, List<AdhkarEntryRecord>>{};
      final seenIdsByKey = <String, Set<String>>{};

      for (final spec in combinedSpecs) {
        entriesMap[spec.key] = [];
        seenIdsByKey[spec.key] = <String>{};
      }

      for (final item in defaultBundle) {
        final key = _keyForCategory(item.category);
        if (key.isEmpty || !entriesMap.containsKey(key)) continue;
        if (seenIdsByKey[key]!.contains(item.id)) continue;

        final cachedSurahText = item.id == 'jf_kahf_full'
            ? prefs.getString('${_cachedSurahPrefix}18')
            : item.id == 'jf_dukhan_full'
                ? prefs.getString('${_cachedSurahPrefix}44')
                : item.id == 'jf_mulk'
                    ? prefs.getString('${_cachedSurahPrefix}67')
                    : null;

        seenIdsByKey[key]!.add(item.id);
        entriesMap[key]!.add(
          AdhkarEntryRecord(
            id: item.id,
            fileKey: key,
            text: (cachedSurahText != null && cachedSurahText.trim().isNotEmpty)
                ? cachedSurahText
                : item.text,
            count: item.count < 1 ? 1 : item.count,
            reward: item.reward,
          ),
        );
      }

      for (final dynEntry in dynamicCatalog.extraEntries) {
        final list = entriesMap[dynEntry.categoryKey];
        final seen = seenIdsByKey[dynEntry.categoryKey];
        if (list != null && seen != null && !seen.contains(dynEntry.id)) {
          seen.add(dynEntry.id);
          list.add(
            AdhkarEntryRecord(
              id: dynEntry.id,
              fileKey: dynEntry.categoryKey,
              text: dynEntry.text,
              count: dynEntry.count < 1 ? 1 : dynEntry.count,
              reward: dynEntry.reward,
            ),
          );
        }
      }

      final customEntriesByKey = <String, List<AdhkarEntryRecord>>{};
      final customEntriesRaw = prefs.getString(_customEntriesKey);

      if (customEntriesRaw != null && customEntriesRaw.isNotEmpty) {
        try {
          final decoded = jsonDecode(customEntriesRaw);
          if (decoded is Map) {
            decoded.forEach((key, value) {
              if (value is! List) return;
              final list = <AdhkarEntryRecord>[];
              for (final item in value) {
                if (item is Map) {
                  final rec = AdhkarEntryRecord.fromJson(
                    Map<String, dynamic>.from(item),
                    key.toString(),
                  );
                  if (rec.fileKey.isNotEmpty && rec.fileKey != key.toString()) {
                    continue;
                  }
                  list.add(rec.copyWith(count: rec.count < 1 ? 1 : rec.count));
                }
              }
              customEntriesByKey[key.toString()] = list;
            });
          }
        } catch (_) {}
      }

      final unmapped = <String, List<AdhkarEntryRecord>>{};
      for (final entry in customEntriesByKey.entries) {
        final isKnown = combinedSpecs.any((spec) => spec.key == entry.key);
        if (!isKnown) {
          unmapped[entry.key] = entry.value;
        }
      }

      for (final spec in combinedSpecs) {
        final customItems = customEntriesByKey[spec.key] ?? const [];
        final seen = seenIdsByKey[spec.key]!;
        for (final item in customItems) {
          if (!seen.contains(item.id)) {
            seen.add(item.id);
            entriesMap[spec.key]!.add(item);
          }
        }
      }

      final replaced = <String, List<String>>{};
      final replacedRaw = prefs.getString(_replacedEntriesKey);

      if (replacedRaw != null) {
        try {
          final decoded = jsonDecode(replacedRaw);
          if (decoded is Map) {
            decoded.forEach((key, value) {
              if (value is List) {
                replaced[key.toString()] =
                    value.map((e) => e.toString()).toList();
              }
            });
          }
        } catch (_) {}
      }

      for (final spec in combinedSpecs) {
        final hiddenIds = replaced[spec.key] ?? const [];
        entriesMap[spec.key]!.removeWhere(
          (entry) =>
              hiddenIds.contains(entry.id) && !entry.id.startsWith('custom_'),
        );
      }

      final customAudios = <String, String>{};
      final customAudiosRaw = prefs.getString(_customAudiosKey);

      if (customAudiosRaw != null && customAudiosRaw.isNotEmpty) {
        try {
          final decoded = jsonDecode(customAudiosRaw);
          if (decoded is Map) {
            decoded.forEach((key, value) {
              if (value != null && value.toString().trim().isNotEmpty) {
                customAudios[key.toString()] = value.toString().trim();
              }
            });
          }
        } catch (_) {}
      }

      final selectedReciters = <String, String>{};
      final selectedRecitersRaw = prefs.getString(_selectedRecitersKey);
      if (selectedRecitersRaw != null && selectedRecitersRaw.isNotEmpty) {
        try {
          final decoded = jsonDecode(selectedRecitersRaw);
          if (decoded is Map) {
            decoded.forEach((key, value) {
              if (value != null && value.toString().trim().isNotEmpty) {
                selectedReciters[key.toString()] = value.toString().trim();
              }
            });
          }
        } catch (_) {}
      }

      final downloadedAudios = <String, String>{};
      final downloadedSizes = <String, int>{};
      final downloadedRaw = prefs.getString(_downloadedAudiosKey);
      if (downloadedRaw != null && downloadedRaw.isNotEmpty) {
        try {
          final decoded = jsonDecode(downloadedRaw);
          if (decoded is Map) {
            decoded.forEach((key, value) {
              final pathStr = value?.toString().trim() ?? '';
              if (pathStr.isNotEmpty) {
                final f = File(pathStr);
                if (f.existsSync()) {
                  final len = f.lengthSync();
                  if (len >= 1024) {
                    downloadedAudios[key.toString()] = pathStr;
                    downloadedSizes[key.toString()] = len;
                  }
                }
              }
            });
          }
        } catch (_) {}
      }

      if (!mounted) return;

      final nextIdx =
          _selectedIndex.clamp(0, combinedSpecs.length - 1).toInt();
      _resetSessionProgress();

      setState(() {
        _dynamicCatalog = dynamicCatalog;
        _allSpecs = combinedSpecs;
        _selectedIndex = nextIdx;
        _entriesByFileKey = entriesMap;
        _customAudioUrlsByFileKey = customAudios;
        _selectedReciterIdByFileKey = selectedReciters;
        _downloadedPathsByOptionId = downloadedAudios;
        _downloadedFileSizeByOptionId = downloadedSizes;
        _unmappedLegacyEntries = unmapped;
        _replacedBaseIds = replaced;
        _loading = false;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pageController.hasClients) {
          final currentPage =
              _pageController.page?.round() ?? _pageController.initialPage;
          if (currentPage != nextIdx) {
            _pageController.jumpToPage(nextIdx);
          }
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تعذر تحميل الأذكار: $e',
            style: TextStyle(fontFamily: _activeFont),
          ),
        ),
      );
    }
  }

  Future<void> _persistCustomEntries() async {
    final prefs = await SharedPreferences.getInstance();
    final savedMap = <String, dynamic>{};

    for (final entry in _unmappedLegacyEntries.entries) {
      savedMap[entry.key] = entry.value.map((e) => e.toJson()).toList();
    }

    _entriesByFileKey.forEach((key, list) {
      final serializedItems = <dynamic>[];
      for (final entry in list) {
        if (entry.id.startsWith('custom_')) {
          serializedItems.add(entry.toJson());
        }
      }
      if (serializedItems.isNotEmpty) {
        savedMap[key] = serializedItems;
      }
    });

    await prefs.setString(_customEntriesKey, jsonEncode(savedMap));
    await prefs.setString(_replacedEntriesKey, jsonEncode(_replacedBaseIds));
  }

  Future<void> _persistCustomAudios() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
        _customAudiosKey, jsonEncode(_customAudioUrlsByFileKey));
  }

  Future<void> _persistSelectedReciters() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _selectedRecitersKey,
      jsonEncode(_selectedReciterIdByFileKey),
    );
  }

  Future<void> _stopAudio() async {
    _audioPlayReqToken++;
    await NotificationService.stopAudioTrack();
    if (!mounted) return;
    setState(() {
      _playingKey = null;
      _isPaused = false;
      _audioLoading = false;
      _audioPositionMs = 0;
      _audioDurationMs = 0;
    });
  }

  Future<bool> _tryPlaySingleCandidate({
    required String sessionKey,
    required String title,
    required String assetPath,
    required String url,
  }) async {
    try {
      await NotificationService.playAudioTrack(
        id: sessionKey,
        title: title,
        assetPath: assetPath,
        url: url,
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _playAudioSource({
    required String sessionKey,
    required String displayTitle,
    required String rawSource,
    required bool isOnlineSource,
    AudioReciterOption? cacheableOption,
  }) async {
    final int reqToken = ++_audioPlayReqToken;
    final String? localPath =
        cacheableOption != null ? _localPathForOption(cacheableOption) : null;

    if (mounted) {
      setState(() {
        _playingKey = sessionKey;
        _audioLoading = true;
        _audioPositionMs = 0;
        _audioDurationMs = 0;
      });
    }

    bool played = false;

    if (localPath != null && localPath.isNotEmpty) {
      played = await _tryPlaySingleCandidate(
        sessionKey: sessionKey,
        title: '$displayTitle • محفوظ',
        assetPath: '',
        url: localPath,
      );
      if (!played && reqToken == _audioPlayReqToken) {
        played = await _tryPlaySingleCandidate(
          sessionKey: sessionKey,
          title: '$displayTitle • محفوظ',
          assetPath: '',
          url: Uri.file(localPath).toString(),
        );
      }
    }

    if (!played && reqToken == _audioPlayReqToken) {
      final trimmed = rawSource.trim();
      final isDirectFile = !isOnlineSource && _isLocalFileSource(trimmed);
      played = await _tryPlaySingleCandidate(
        sessionKey: sessionKey,
        title: displayTitle,
        assetPath: (isOnlineSource || isDirectFile) ? '' : trimmed,
        url: (isOnlineSource || isDirectFile) ? trimmed : '',
      );
    }

    if (!played &&
        localPath != null &&
        isOnlineSource &&
        cacheableOption != null &&
        reqToken == _audioPlayReqToken) {
      final freshLocal = await _downloadAudioToLocalStorage(
        cacheableOption,
        silentAutoCache: true,
        forceRedownload: true,
      );
      if (freshLocal != null && reqToken == _audioPlayReqToken) {
        played = await _tryPlaySingleCandidate(
          sessionKey: sessionKey,
          title: '$displayTitle • محفوظ',
          assetPath: '',
          url: freshLocal,
        );
      }
    }

    if (!mounted || reqToken != _audioPlayReqToken) {
      return;
    }

    if (played) {
      setState(() {
        _playingKey = sessionKey;
        _isPaused = false;
        _audioLoading = false;
      });
      _startAudioProgressPolling();

      if ((localPath == null || localPath.isEmpty) &&
          isOnlineSource &&
          cacheableOption != null) {
        unawaited(
          _downloadAudioToLocalStorage(cacheableOption, silentAutoCache: true),
        );
      }
    } else {
      setState(() {
        _playingKey = null;
        _isPaused = false;
        _audioLoading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          action: (cacheableOption != null && isOnlineSource)
              ? SnackBarAction(
                  label: 'إعادة تحميل',
                  onPressed: () => unawaited(
                    _downloadAudioToLocalStorage(
                      cacheableOption,
                      forceRedownload: true,
                    ),
                  ),
                )
              : null,
          content: Text(
            'تعذر تشغيل ($displayTitle). تأكد من توفر الملف أو اتصال الإنترنت.',
            style: TextStyle(fontFamily: _activeFont),
          ),
        ),
      );
    }
  }

  Future<void> _playAudioOption(
    AdhkarTextFileSpec spec,
    AudioReciterOption option,
  ) async {
    final key = 'top_${spec.key}';
    await _playAudioSource(
      sessionKey: key,
      displayTitle: '${option.title} (${option.reciterName})',
      rawSource: option.source,
      isOnlineSource: option.isOnline,
      cacheableOption: option,
    );
  }

  Future<void> _toggleDhikrEntryAudio(
    AdhkarTextFileSpec spec,
    AdhkarEntryRecord item,
  ) async {
    final url = (item.customAudioUrl ?? '').trim();
    if (url.isEmpty) {
      return;
    }

    final entryKey = 'entry_${item.id}';
    if (_playingKey == entryKey) {
      await NotificationService.pauseOrResumeAudioTrack();
      return;
    }

    final title = (item.customAudioTitle ?? '').trim().isNotEmpty
        ? item.customAudioTitle!.trim()
        : 'مقطع صوتي — ${spec.title}';
    final isOnline = url.startsWith('http://') || url.startsWith('https://');
    final opt = isOnline
        ? AudioReciterOption(
            id: 'entry_audio_${item.id}',
            reciterName: title,
            title: title,
            source: url,
            isCustom: true,
          )
        : null;

    await _playAudioSource(
      sessionKey: entryKey,
      displayTitle: title,
      rawSource: url,
      isOnlineSource: isOnline,
      cacheableOption: opt,
    );
  }

  Future<void> _toggleDedicatedTopAudio(AdhkarTextFileSpec spec) async {
    final activeOption = _activeReciterOption(spec);
    if (activeOption == null) {
      return;
    }

    final key = 'top_${spec.key}';

    if (_playingKey == key) {
      await NotificationService.pauseOrResumeAudioTrack();
      return;
    }

    await _playAudioOption(spec, activeOption);
  }

  Future<void> _selectReciter(
    AdhkarTextFileSpec spec,
    AudioReciterOption option,
  ) async {
    final previousId = _selectedReciterIdByFileKey[spec.key];
    setState(() {
      _selectedReciterIdByFileKey[spec.key] = option.id;
    });
    await _persistSelectedReciters();

    if (_playingKey == 'top_${spec.key}' && previousId != option.id) {
      await _playAudioOption(spec, option);
    }
  }

  Future<void> _openAllRecitersSheet(
    AdhkarTextFileSpec spec,
    List<AudioReciterOption> options,
    AudioReciterOption? activeReciter,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final isDark = Theme.of(ctx).brightness == Brightness.dark;
        final primary = Theme.of(ctx).colorScheme.primary;
        final gold = isDark ? AppColors.darkGold : AppColors.warmGold;

        return Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: AnimatedBuilder(
              animation: _downloadUiNotifier,
              builder: (_, __) {
                int totalOfflineBytes = 0;
                for (final o in options) {
                  if (o.isOnline && _localPathForOption(o) != null) {
                    totalOfflineBytes +=
                        _downloadedFileSizeByOptionId[o.id] ?? 0;
                  }
                }
                return Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.record_voice_over_rounded, color: gold),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'مقاطع وتلاوات (${spec.title})',
                                  style: TextStyle(
                                    fontFamily: _activeFont,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15 * widget.appFontScale,
                                  ),
                                ),
                                if (totalOfflineBytes > 0)
                                  Text(
                                    'المحفوظ بدون نت في هذا القسم: ${_formatBytes(totalOfflineBytes)}',
                                    style: TextStyle(
                                      fontFamily: _activeFont,
                                      fontSize: 11.2 * widget.appFontScale,
                                      color: Colors.green,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.of(ctx).size.height * 0.56,
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: options.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, idx) {
                            final opt = options[idx];
                            final selected = activeReciter?.id == opt.id;
                            final isOfflineReady = _isAvailableOffline(opt);
                            final isDownloading = _isDownloadingOption(opt.id);
                            final dlRatio = _downloadRatioFor(opt.id);
                            final canDownload = opt.isOnline &&
                                !isOfflineReady &&
                                !isDownloading &&
                                _isDirectDownloadableUrl(opt.source);

                            return ListTile(
                              leading: CircleAvatar(
                                backgroundColor: (isOfflineReady
                                        ? Colors.green
                                        : selected
                                            ? primary
                                            : gold)
                                    .withOpacity(0.16),
                                child: isDownloading
                                    ? SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          value: dlRatio,
                                          strokeWidth: 2,
                                          color: primary,
                                        ),
                                      )
                                    : Icon(
                                        isOfflineReady
                                            ? Icons.offline_pin_rounded
                                            : Icons.record_voice_over_rounded,
                                        size: 20,
                                        color: isOfflineReady
                                            ? Colors.green
                                            : selected
                                                ? primary
                                                : gold,
                                      ),
                              ),
                              title: Text(
                                opt.reciterName,
                                style: TextStyle(
                                  fontFamily: _activeFont,
                                  fontWeight: selected
                                      ? FontWeight.bold
                                      : FontWeight.w600,
                                ),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '${opt.title} • ${_downloadProgressText(opt)}',
                                    style: TextStyle(
                                      fontFamily: _activeFont,
                                      fontSize: 11.5,
                                      color: isDownloading
                                          ? primary
                                          : isOfflineReady
                                              ? Colors.green
                                              : null,
                                    ),
                                  ),
                                  if (isDownloading) ...[
                                    const SizedBox(height: 4),
                                    LinearProgressIndicator(
                                      value: dlRatio,
                                      minHeight: 3.5,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ],
                                ],
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (isDownloading)
                                    SizedBox(
                                      width: 22,
                                      height: 22,
                                      child: CircularProgressIndicator(
                                        value: dlRatio,
                                        strokeWidth: 2.2,
                                        color: primary,
                                      ),
                                    )
                                  else if (canDownload)
                                    IconButton(
                                      tooltip: 'تحميل بدون نت',
                                      icon: Icon(
                                        Icons.download_rounded,
                                        color: primary,
                                      ),
                                      onPressed: () {
                                        unawaited(
                                          _downloadAudioToLocalStorage(opt),
                                        );
                                      },
                                    )
                                  else if (opt.isOnline &&
                                      _localPathForOption(opt) != null)
                                    IconButton(
                                      tooltip: 'حذف النسخة المحمّلة',
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        color: Colors.redAccent,
                                        size: 20,
                                      ),
                                      onPressed: () {
                                        unawaited(_deleteDownloadedAudio(opt));
                                      },
                                    ),
                                  if (selected)
                                    Icon(
                                      Icons.check_circle_rounded,
                                      color: primary,
                                    ),
                                ],
                              ),
                              onTap: () {
                                Navigator.pop(ctx);
                                unawaited(_selectReciter(spec, opt));
                                unawaited(_playAudioOption(spec, opt));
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
      },
    );
  }

  Future<void> _copyDhikrText(AdhkarEntryRecord item) async {
    final cleanText = _cleanLeadingDhikrNumber(item.text);
    await Clipboard.setData(ClipboardData(text: cleanText));
    HapticFeedback.selectionClick();
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 2),
        content: Text(
          'تم نسخ نص الذكر إلى الحافظة.',
          style: TextStyle(fontFamily: _activeFont),
        ),
      ),
    );
  }

  Future<void> _openAddOrEditDhikrDialog(
    AdhkarTextFileSpec spec, {
    AdhkarEntryRecord? existing,
  }) async {
    final textCtrl = TextEditingController(
      text: existing == null ? '' : _cleanLeadingDhikrNumber(existing.text),
    );
    final countCtrl =
        TextEditingController(text: (existing?.count ?? 1).toString());
    final rewardCtrl = TextEditingController(text: existing?.reward ?? '');
    final audioUrlCtrl =
        TextEditingController(text: existing?.customAudioUrl ?? '');
    final audioTitleCtrl =
        TextEditingController(text: existing?.customAudioTitle ?? '');

    final allAvailableOptions = _audioOptionsFor(spec);
    final localFiles = await _listLocalAudioFiles();

    if (!mounted) {
      return;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(
              existing == null
                  ? 'إضافة ذكر ومقطع صوتي (${spec.title})'
                  : 'تعديل الذكر والمقطع الصوتي',
              style: TextStyle(
                fontFamily: _activeFont,
                fontWeight: FontWeight.bold,
                fontSize: 15.5 * widget.appFontScale,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: textCtrl,
                    maxLines: 4,
                    style: TextStyle(fontFamily: _activeFont),
                    decoration: InputDecoration(
                      labelText: 'نص الذكر',
                      labelStyle: TextStyle(fontFamily: _activeFont),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: countCtrl,
                          keyboardType: TextInputType.number,
                          style: TextStyle(fontFamily: _activeFont),
                          decoration: InputDecoration(
                            labelText: 'عدد التكرار',
                            labelStyle: TextStyle(fontFamily: _activeFont),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: rewardCtrl,
                          style: TextStyle(fontFamily: _activeFont),
                          decoration: InputDecoration(
                            labelText: 'الفضل أو المصدر',
                            labelStyle: TextStyle(fontFamily: _activeFont),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'مقطع صوتي للذكر (اختياري):',
                          style: TextStyle(
                            fontFamily: _activeFont,
                            fontWeight: FontWeight.bold,
                            fontSize: 12.2 * widget.appFontScale,
                          ),
                        ),
                      ),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () async {
                          final picked = await _pickAudioFromDevice();
                          if (picked != null && picked['path']!.isNotEmpty) {
                            setDialogState(() {
                              audioUrlCtrl.text = picked['path']!;
                              if (audioTitleCtrl.text.trim().isEmpty) {
                                final rawName = picked['name']!.isNotEmpty
                                    ? picked['name']!
                                    : picked['path']!
                                        .split(RegExp(r'[/\\]'))
                                        .last;
                                audioTitleCtrl.text = rawName;
                              }
                            });
                          } else if (localFiles.isNotEmpty && ctx.mounted) {
                            await showModalBottomSheet<void>(
                              context: ctx,
                              builder: (sheetCtx) => Directionality(
                                textDirection: TextDirection.rtl,
                                child: ListView.builder(
                                  shrinkWrap: true,
                                  itemCount: localFiles.length,
                                  itemBuilder: (_, i) {
                                    final f = localFiles[i];
                                    final fileName =
                                        f.path.split(RegExp(r'[/\\]')).last;
                                    return ListTile(
                                      leading: const Icon(
                                        Icons.audiotrack_rounded,
                                      ),
                                      title: Text(
                                        fileName,
                                        style: TextStyle(
                                          fontFamily: _activeFont,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                      subtitle: Text(
                                        f.path,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 10.5),
                                      ),
                                      onTap: () {
                                        setDialogState(() {
                                          audioUrlCtrl.text = f.path;
                                          if (audioTitleCtrl.text
                                              .trim()
                                              .isEmpty) {
                                            audioTitleCtrl.text = fileName;
                                          }
                                        });
                                        Navigator.pop(sheetCtx);
                                      },
                                    );
                                  },
                                ),
                              ),
                            );
                          } else if (ctx.mounted) {
                            ScaffoldMessenger.of(ctx).showSnackBar(
                              SnackBar(
                                content: Text(
                                  'أدخل مسار أو رابط الصوت مباشرة أو فعّل قناة اختيار الصوت في MainActivity.',
                                  style: TextStyle(fontFamily: _activeFont),
                                ),
                              ),
                            );
                          }
                        },
                        icon: const Icon(Icons.folder_open_rounded, size: 16),
                        label: Text(
                          'صوت من الهاتف',
                          style: TextStyle(
                            fontFamily: _activeFont,
                            fontSize: 11 * widget.appFontScale,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (allAvailableOptions.isNotEmpty)
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: null,
                      decoration: InputDecoration(
                        labelText: 'اختيار مقطع خاص بـ (${spec.title})',
                        labelStyle: TextStyle(fontFamily: _activeFont),
                        border: const OutlineInputBorder(),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      items: [
                        for (final opt in allAvailableOptions)
                          DropdownMenuItem<String>(
                            value: opt.source,
                            child: Text(
                              '${opt.reciterName} — ${opt.title}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: _activeFont,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                      onChanged: (val) {
                        if (val == null) return;
                        AudioReciterOption? picked;
                        for (final o in allAvailableOptions) {
                          if (o.source == val) {
                            picked = o;
                            break;
                          }
                        }
                        setDialogState(() {
                          audioUrlCtrl.text = val;
                          if (picked != null &&
                              audioTitleCtrl.text.trim().isEmpty) {
                            audioTitleCtrl.text =
                                '${picked.title} (${picked.reciterName})';
                          }
                        });
                      },
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: audioTitleCtrl,
                    style: TextStyle(fontFamily: _activeFont),
                    decoration: InputDecoration(
                      labelText: 'اسم المقطع الصوتي',
                      labelStyle: TextStyle(fontFamily: _activeFont),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: audioUrlCtrl,
                    keyboardType: TextInputType.url,
                    style: TextStyle(fontFamily: _activeFont),
                    decoration: InputDecoration(
                      labelText: 'رابط الصوت / مسار ملف من الهاتف',
                      labelStyle: TextStyle(fontFamily: _activeFont),
                      hintText: 'https://example.com/dhikr.mp3 أو /storage/...',
                      hintStyle: TextStyle(fontFamily: _activeFont),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text('إلغاء', style: TextStyle(fontFamily: _activeFont)),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('حفظ', style: TextStyle(fontFamily: _activeFont)),
              ),
            ],
          ),
        ),
      ),
    );

    if (saved != true) {
      return;
    }

    final cleanText = _cleanLeadingDhikrNumber(textCtrl.text).trim();
    if (cleanText.isEmpty) {
      return;
    }

    final parsedCount = int.tryParse(countCtrl.text.trim()) ?? 1;
    final safeCount = parsedCount < 1 ? 1 : parsedCount;
    final cleanReward = rewardCtrl.text.trim();
    final cleanAudioUrl = audioUrlCtrl.text.trim();
    final cleanAudioTitle = audioTitleCtrl.text.trim();

    final currentList = List<AdhkarEntryRecord>.from(
      _entriesByFileKey[spec.key] ?? const [],
    );

    if (existing == null) {
      currentList.add(
        AdhkarEntryRecord(
          id: 'custom_${spec.key}_${DateTime.now().microsecondsSinceEpoch}',
          fileKey: spec.key,
          text: cleanText,
          count: safeCount,
          reward: cleanReward,
          customAudioUrl: cleanAudioUrl.isEmpty ? null : cleanAudioUrl,
          customAudioTitle: cleanAudioTitle.isEmpty ? null : cleanAudioTitle,
        ),
      );
    } else {
      final idx = currentList.indexWhere((e) => e.id == existing.id);
      if (idx != -1) {
        final target = currentList[idx];
        final newId = target.id.startsWith('custom_')
            ? target.id
            : 'custom_${target.id}_${DateTime.now().microsecondsSinceEpoch}';

        if (!target.id.startsWith('custom_')) {
          final hidden = List<String>.from(_replacedBaseIds[spec.key] ?? []);
          if (!hidden.contains(target.id)) {
            hidden.add(target.id);
          }
          _replacedBaseIds[spec.key] = hidden;
        }

        currentList[idx] = target.copyWith(
          id: newId,
          fileKey: spec.key,
          text: cleanText,
          count: safeCount,
          reward: cleanReward,
          customAudioUrl: cleanAudioUrl.isEmpty ? null : cleanAudioUrl,
          customAudioTitle: cleanAudioTitle.isEmpty ? null : cleanAudioTitle,
        );
      }
    }

    setState(() {
      _entriesByFileKey[spec.key] = currentList;
    });

    await _persistCustomEntries();
  }

  Future<void> _openAudioUrlDialog(AdhkarTextFileSpec spec) async {
    final urlCtrl = TextEditingController(
      text: _customAudioUrlsByFileKey[spec.key] ?? '',
    );
    final localFiles = await _listLocalAudioFiles();

    if (!mounted) {
      return;
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(
              'ربط أو تعديل صوت (${spec.title})',
              style: TextStyle(
                fontFamily: _activeFont,
                fontWeight: FontWeight.bold,
                fontSize: 15 * widget.appFontScale,
              ),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await _pickAudioFromDevice();
                      if (picked != null && picked['path']!.isNotEmpty) {
                        setDialogState(() {
                          urlCtrl.text = picked['path']!;
                        });
                      } else if (localFiles.isNotEmpty && ctx.mounted) {
                        await showModalBottomSheet<void>(
                          context: ctx,
                          builder: (sheetCtx) => Directionality(
                            textDirection: TextDirection.rtl,
                            child: ListView.builder(
                              shrinkWrap: true,
                              itemCount: localFiles.length,
                              itemBuilder: (_, i) {
                                final f = localFiles[i];
                                final fileName =
                                    f.path.split(RegExp(r'[/\\]')).last;
                                return ListTile(
                                  leading: const Icon(
                                    Icons.audiotrack_rounded,
                                  ),
                                  title: Text(
                                    fileName,
                                    style: TextStyle(
                                      fontFamily: _activeFont,
                                      fontSize: 12.5,
                                    ),
                                  ),
                                  subtitle: Text(
                                    f.path,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 10.5),
                                  ),
                                  onTap: () {
                                    setDialogState(() {
                                      urlCtrl.text = f.path;
                                    });
                                    Navigator.pop(sheetCtx);
                                  },
                                );
                              },
                            ),
                          ),
                        );
                      } else if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(
                            content: Text(
                              'أدخل مسار الملف المحلي أو رابط الصوت مباشرة.',
                              style: TextStyle(fontFamily: _activeFont),
                            ),
                          ),
                        );
                      }
                    },
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: Text(
                      'اختيار صوت محلي من الهاتف',
                      style: TextStyle(fontFamily: _activeFont),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: urlCtrl,
                    keyboardType: TextInputType.url,
                    style: TextStyle(fontFamily: _activeFont),
                    decoration: InputDecoration(
                      labelText: 'رابط الصوت أو مسار ملف محلي',
                      labelStyle: TextStyle(fontFamily: _activeFont),
                      hintText: 'https://.../audio.mp3 أو /storage/.../audio.mp3',
                      hintStyle: TextStyle(fontFamily: _activeFont),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text('إلغاء', style: TextStyle(fontFamily: _activeFont)),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text('حفظ', style: TextStyle(fontFamily: _activeFont)),
              ),
            ],
          ),
        ),
      ),
    );

    if (saved != true) {
      return;
    }

    final val = urlCtrl.text.trim();

    if (val.isNotEmpty) {
      final isHttp = val.startsWith('http://') || val.startsWith('https://');
      final isLocal = _isLocalFileSource(val);

      if (!isHttp && !isLocal) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'أدخل رابط HTTP/HTTPS صحيح أو مسار ملف صوتي محلي.',
              style: TextStyle(fontFamily: _activeFont),
            ),
          ),
        );
        return;
      }
    }

    setState(() {
      if (val.isEmpty) {
        _customAudioUrlsByFileKey.remove(spec.key);
        if (_selectedReciterIdByFileKey[spec.key] == 'custom_url_${spec.key}') {
          _selectedReciterIdByFileKey.remove(spec.key);
        }
      } else {
        _customAudioUrlsByFileKey[spec.key] = val;
        _selectedReciterIdByFileKey[spec.key] = 'custom_url_${spec.key}';
      }
    });

    await _persistCustomAudios();
    await _persistSelectedReciters();
  }

  Future<void> _openCatalogManager(AdhkarTextFileSpec activeSpec) async {
    await showOpenCatalogManagerSheet(
      context,
      fontFamily: _activeFont,
      fontScale: widget.appFontScale,
      categories: [
        for (final s in _allSpecs) (key: s.key, title: s.title),
      ],
      activeCategoryKey: activeSpec.key,
    );
  }

  Future<String> _fetchSurahTextFromApis(
    int surahNumber,
    String surahTitle,
  ) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      try {
        final uri = Uri.parse(
          'https://api.alquran.cloud/v1/surah/$surahNumber/quran-simple',
        );
        final req = await client.getUrl(uri);
        final resp = await req.close().timeout(const Duration(seconds: 12));
        if (resp.statusCode >= 200 && resp.statusCode < 300) {
          final raw = await resp.transform(utf8.decoder).join();
          final decoded = jsonDecode(raw);
          final ayahs = decoded['data']?['ayahs'];
          if (ayahs is List && ayahs.isNotEmpty) {
            final buffer = StringBuffer(
              '$surahTitle كاملة:\nبِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ\n\n﴿',
            );
            for (int i = 0; i < ayahs.length; i++) {
              final item = ayahs[i];
              var txt = (item['text'] ?? '').toString().trim();
              final num = (item['numberInSurah'] ?? (i + 1)).toString();
              if (i == 0 && surahNumber != 1) {
                txt = txt
                    .replaceFirst('بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ ', '')
                    .replaceFirst('بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ ', '')
                    .trim();
              }
              if (i > 0) buffer.write('\n');
              buffer.write('$txt ($num)');
            }
            buffer.write('﴾');
            return buffer.toString();
          }
        }
      } catch (_) {}

      final qUri = Uri.parse(
        'https://api.quran.com/api/v4/verses/by_chapter/$surahNumber?fields=text_uthmani&per_page=300',
      );
      final qReq = await client.getUrl(qUri);
      final qResp = await qReq.close().timeout(const Duration(seconds: 12));
      if (qResp.statusCode < 200 || qResp.statusCode >= 300) {
        throw HttpException('HTTP ${qResp.statusCode}');
      }
      final qRaw = await qResp.transform(utf8.decoder).join();
      final qDecoded = jsonDecode(qRaw);
      final verses = qDecoded['verses'];
      if (verses is! List || verses.isEmpty) {
        throw const FormatException('بيانات السورة غير مكتملة');
      }
      final buffer = StringBuffer(
        '$surahTitle كاملة:\nبِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ\n\n﴿',
      );
      for (int i = 0; i < verses.length; i++) {
        final item = verses[i];
        final txt = (item['text_uthmani'] ?? '').toString().trim();
        final verseKey = (item['verse_key'] ?? '').toString();
        final num = verseKey.contains(':')
            ? verseKey.split(':').last
            : (i + 1).toString();
        if (i > 0) buffer.write('\n');
        buffer.write('$txt ($num)');
      }
      buffer.write('﴾');
      return buffer.toString();
    } finally {
      client.close(force: true);
    }
  }

  Future<void> _refreshFridaySurahFromNet(
    AdhkarTextFileSpec spec,
    AdhkarEntryRecord entry,
    int surahNumber,
    String surahTitle,
  ) async {
    try {
      final freshText = await _fetchSurahTextFromApis(surahNumber, surahTitle);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('$_cachedSurahPrefix$surahNumber', freshText);

      final list =
          List<AdhkarEntryRecord>.from(_entriesByFileKey[spec.key] ?? const []);
      final idx = list.indexWhere((e) => e.id == entry.id);
      if (idx != -1 && mounted) {
        setState(() {
          list[idx] = list[idx].copyWith(text: freshText);
          _entriesByFileKey[spec.key] = list;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'تم تحديث وحفظ نص $surahTitle بدقة من الإنترنت.',
              style: TextStyle(fontFamily: _activeFont),
            ),
          ),
        );
      }
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تعذر التحديث من الإنترنت، يتم عرض النص المحفوظ الموثّق محلياً.',
            style: TextStyle(fontFamily: _activeFont),
          ),
        ),
      );
    }
  }

  Color _warmSoftThemeColor({
    required Color accent,
    required Color baseSurface,
    required bool isDark,
    double tintStrength = 0.08,
  }) {
    const Color warmCream = Color(0xFFF6EFE4);
    const Color warmUmber = Color(0xFF231C17);
    final Color warmBase = Color.alphaBlend(
      (isDark ? warmUmber : warmCream).withOpacity(isDark ? 0.36 : 0.45),
      baseSurface,
    );
    return Color.alphaBlend(
      accent.withOpacity(tintStrength.clamp(0.02, 0.25)),
      warmBase,
    );
  }

  Widget _build3DTopTabCard({
    required String label,
    required IconData icon,
    required bool isSelected,
    required bool isAddAction,
    required Color accent,
    required Color cardColor,
    required Color textColor,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final Color softAccent = Color.alphaBlend(
      (isDark ? const Color(0xFFE6C79C) : const Color(0xFFF5E6CF))
          .withOpacity(isDark ? 0.14 : 0.24),
      accent,
    );
    final bool useLightInk = softAccent.computeLuminance() > 0.56;
    final Color onAccent =
        useLightInk ? const Color(0xFF1E1914) : const Color(0xFFFAF6F0);

    final Color unselectedStart = _warmSoftThemeColor(
      accent: accent,
      baseSurface: cardColor,
      isDark: isDark,
      tintStrength: isAddAction ? 0.11 : 0.065,
    );
    final Color unselectedEnd = Color.alphaBlend(
      Colors.black.withOpacity(isDark ? 0.18 : 0.05),
      unselectedStart,
    );

    final List<Color> bgColors = isSelected
        ? [
            Color.alphaBlend(
              Colors.white.withOpacity(isDark ? 0.08 : 0.14),
              softAccent,
            ),
            Color.alphaBlend(
              Colors.black.withOpacity(isDark ? 0.24 : 0.16),
              softAccent,
            ),
          ]
        : [unselectedStart, unselectedEnd];

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      transform: Matrix4.translationValues(0.0, isSelected ? -1.5 : 0.0, 0.0),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: bgColors,
        ),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isSelected
              ? softAccent.withOpacity(0.75)
              : accent.withOpacity(isAddAction ? 0.35 : 0.20),
          width: isSelected ? 1.25 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isSelected ? 0.24 : 0.12),
            blurRadius: isSelected ? 7 : 4,
            offset: Offset(0, isSelected ? 3 : 2),
          ),
          BoxShadow(
            color: accent.withOpacity(isSelected ? 0.16 : 0.05),
            blurRadius: isSelected ? 8 : 3,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  size: 15,
                  color: isSelected
                      ? onAccent
                      : Color.alphaBlend(accent.withOpacity(0.72), textColor),
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: _activeFont,
                    fontSize: 11.8 * widget.appFontScale,
                    fontWeight: isSelected || isAddAction
                        ? FontWeight.bold
                        : FontWeight.w600,
                    color: isSelected ? onAccent : textColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCircularReciterItem({
    required AudioReciterOption option,
    required bool isSelected,
    required Color primary,
    required Color gold,
    required Color cardColor,
    required Color textColor,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final bool isOfflineReady = _isAvailableOffline(option);
    final bool isDownloading = _isDownloadingOption(option.id);
    final double? dlRatio = _downloadRatioFor(option.id);
    final int? dlPercent =
        dlRatio != null ? (dlRatio * 100).clamp(0, 100).round() : null;
    final bool canDownload = option.isOnline &&
        !isOfflineReady &&
        !isDownloading &&
        _isDirectDownloadableUrl(option.source);

    final Color borderColor = isSelected
        ? primary
        : isOfflineReady
            ? Colors.green.withOpacity(0.65)
            : gold.withOpacity(0.45);

    final Color chipBg = _warmSoftThemeColor(
      accent: isSelected ? primary : gold,
      baseSurface: cardColor,
      isDark: isDark,
      tintStrength: isSelected ? 0.22 : 0.08,
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      decoration: BoxDecoration(
        color: chipBg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(
          color: borderColor,
          width: isSelected ? 1.8 : 1.1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.22 : 0.07),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (isDownloading) ...[
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      value: dlRatio,
                      strokeWidth: 2.2,
                      color: primary,
                    ),
                  ),
                  const SizedBox(width: 6),
                ] else if (canDownload) ...[
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => unawaited(_downloadAudioToLocalStorage(option)),
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: primary.withOpacity(0.14),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.download_rounded,
                        size: 14,
                        color: primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ] else if (option.isOnline && _localPathForOption(option) != null) ...[
                  InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => unawaited(_deleteDownloadedAudio(option)),
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: Colors.green.withOpacity(0.16),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.offline_pin_rounded,
                        size: 14,
                        color: Colors.green,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                ] else ...[
                  Icon(
                    Icons.headphones_rounded,
                    size: 15,
                    color: isSelected ? primary : gold,
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  isDownloading && dlPercent != null
                      ? '${option.reciterName} ($dlPercent%)'
                      : option.reciterName,
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: _activeFont,
                    fontSize: 11.8 * widget.appFontScale,
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
                    color: isDownloading
                        ? primary
                        : isSelected
                            ? primary
                            : textColor,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDhikrHeaderBar({
    required int index,
    required AdhkarEntryRecord item,
    required int remainingCount,
    required AdhkarTextFileSpec activeSpec,
    required Color primary,
    required Color gold,
    required Color cardColor,
    required Color textColor,
    required bool isDark,
  }) {
    final int displayNumber = index + 1;
    final Color barBg = _warmSoftThemeColor(
      accent: primary,
      baseSurface: cardColor,
      isDark: isDark,
      tintStrength: 0.09,
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: barBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: primary.withOpacity(isDark ? 0.24 : 0.16),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.18 : 0.05),
            blurRadius: 5,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  primary.withOpacity(isDark ? 0.34 : 0.20),
                  primary.withOpacity(isDark ? 0.20 : 0.10),
                ],
              ),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: primary.withOpacity(0.42)),
            ),
            child: Text(
              '$displayNumber',
              style: TextStyle(
                fontFamily: _activeFont,
                fontSize: 13 * widget.appFontScale,
                fontWeight: FontWeight.bold,
                color: primary,
              ),
            ),
          ),
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => unawaited(_handleDhikrStep(item)),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 160),
              transitionBuilder: (child, anim) =>
                  ScaleTransition(scale: anim, child: child),
              child: Container(
                key: ValueKey('${activeSpec.key}_${item.id}_rem_$remainingCount'),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: gold.withOpacity(isDark ? 0.18 : 0.13),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: gold.withOpacity(0.38)),
                ),
                child: Text(
                  'المتبقي: $remainingCount',
                  style: TextStyle(
                    fontFamily: _activeFont,
                    fontSize: 11.5 * widget.appFontScale,
                    fontWeight: FontWeight.bold,
                    color: gold,
                  ),
                ),
              ),
            ),
          ),
          const Spacer(),
          InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () =>
                unawaited(_openAddOrEditDhikrDialog(activeSpec, existing: item)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.edit_outlined,
                    size: 16,
                    color: primary,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    'تعديل',
                    style: TextStyle(
                      fontFamily: _activeFont,
                      fontSize: 11.5 * widget.appFontScale,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 2),
          InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => unawaited(_copyDhikrText(item)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.copy_rounded,
                    size: 15,
                    color: gold,
                  ),
                  const SizedBox(width: 3),
                  Text(
                    'نسخ',
                    style: TextStyle(
                      fontFamily: _activeFont,
                      fontSize: 11.5 * widget.appFontScale,
                      fontWeight: FontWeight.w600,
                      color: textColor,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDhikrSectionBlock({
    required int index,
    required AdhkarEntryRecord item,
    required AdhkarTextFileSpec activeSpec,
    required Color primary,
    required Color gold,
    required Color cardColor,
    required Color textColor,
    required Color subColor,
    required bool isDark,
  }) {
    final String cleanText = _cleanLeadingDhikrNumber(item.text);
    final int remainingCount = _effectiveRemainingFor(item);
    final bool isPopping = _poppingEntryIds.contains(item.id);
    final String entryAudioUrl = (item.customAudioUrl ?? '').trim();
    final bool hasEntryAudio = entryAudioUrl.isNotEmpty;
    final bool isEntryPlaying = _playingKey == 'entry_${item.id}';

    final Color softTintStart = _warmSoftThemeColor(
      accent: primary,
      baseSurface: cardColor,
      isDark: isDark,
      tintStrength: 0.055,
    );
    final Color softTintEnd = Color.alphaBlend(
      Colors.black.withOpacity(isDark ? 0.18 : 0.03),
      softTintStart,
    );

    final blockContent = Container(
      margin: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildDhikrHeaderBar(
            index: index,
            item: item,
            remainingCount: remainingCount,
            activeSpec: activeSpec,
            primary: primary,
            gold: gold,
            cardColor: cardColor,
            textColor: textColor,
            isDark: isDark,
          ),
          const SizedBox(height: 6),
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: isPopping ? null : () => unawaited(_handleDhikrStep(item)),
            child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [softTintStart, softTintEnd],
                ),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(
                  color: primary.withOpacity(isDark ? 0.22 : 0.15),
                  width: 1.1,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(isDark ? 0.26 : 0.07),
                    blurRadius: 9,
                    offset: const Offset(0, 4),
                  ),
                  BoxShadow(
                    color: primary.withOpacity(isDark ? 0.08 : 0.04),
                    blurRadius: 5,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      cleanText,
                      style: TextStyle(
                        fontFamily: _activeFont,
                        fontSize: 19.5 * widget.appFontScale,
                        height: 1.75,
                        color: textColor,
                      ),
                    ),
                    if (item.reward.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        item.reward,
                        style: TextStyle(
                          fontFamily: _activeFont,
                          fontSize: 12 * widget.appFontScale,
                          color: subColor,
                        ),
                      ),
                    ],
                    if (hasEntryAudio) ...[
                      const SizedBox(height: 10),
                      Builder(
                        builder: (_) {
                          final rawEntryUrl = (item.customAudioUrl ?? '').trim();
                          final entryIsOnline =
                              rawEntryUrl.startsWith('http://') ||
                                  rawEntryUrl.startsWith('https://');
                          final entryOpt = entryIsOnline
                              ? AudioReciterOption(
                                  id: 'entry_audio_${item.id}',
                                  reciterName:
                                      (item.customAudioTitle ?? '').trim().isNotEmpty
                                          ? item.customAudioTitle!.trim()
                                          : 'مقطع صوتي — ${activeSpec.title}',
                                  title:
                                      (item.customAudioTitle ?? '').trim().isNotEmpty
                                          ? item.customAudioTitle!.trim()
                                          : 'مقطع صوتي للذكر',
                                  source: rawEntryUrl,
                                  isCustom: true,
                                )
                              : null;
                          final entryIsDownloading = entryOpt != null &&
                              _isDownloadingOption(entryOpt.id);
                          final entryOffline = entryOpt != null &&
                              _localPathForOption(entryOpt) != null;
                          final entryDlRatio = entryOpt != null
                              ? _downloadRatioFor(entryOpt.id)
                              : null;

                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: gold.withOpacity(isDark ? 0.14 : 0.09),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: gold.withOpacity(0.30)),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      entryOffline
                                          ? Icons.offline_pin_rounded
                                          : Icons.audiotrack_rounded,
                                      size: 17,
                                      color: entryOffline ? Colors.green : gold,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            (item.customAudioTitle ?? '')
                                                    .trim()
                                                    .isNotEmpty
                                                ? item.customAudioTitle!.trim()
                                                : 'مقطع صوتي للذكر',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontFamily: _activeFont,
                                              fontSize:
                                                  11.5 * widget.appFontScale,
                                              fontWeight: FontWeight.w600,
                                              color: textColor,
                                            ),
                                          ),
                                          if (entryOpt != null)
                                            Text(
                                              _downloadProgressText(entryOpt),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontFamily: _activeFont,
                                                fontSize:
                                                    9.8 * widget.appFontScale,
                                                color: entryIsDownloading
                                                    ? primary
                                                    : entryOffline
                                                        ? Colors.green
                                                        : subColor,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (entryOpt != null &&
                                        !entryOffline &&
                                        !entryIsDownloading &&
                                        _isDirectDownloadableUrl(rawEntryUrl))
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        tooltip: 'حفظ بدون نت',
                                        icon: Icon(
                                          Icons.download_rounded,
                                          size: 18,
                                          color: primary,
                                        ),
                                        onPressed: () => unawaited(
                                          _downloadAudioToLocalStorage(
                                              entryOpt),
                                        ),
                                      )
                                    else if (entryIsDownloading)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6),
                                        child: SizedBox(
                                          width: 15,
                                          height: 15,
                                          child: CircularProgressIndicator(
                                            value: entryDlRatio,
                                            strokeWidth: 2,
                                            color: primary,
                                          ),
                                        ),
                                      ),
                                    TextButton.icon(
                                      onPressed: () => unawaited(
                                          _toggleDhikrEntryAudio(
                                              activeSpec, item)),
                                      icon: Icon(
                                        isEntryPlaying && !_isPaused
                                            ? Icons.pause_rounded
                                            : Icons.play_arrow_rounded,
                                        size: 18,
                                        color: primary,
                                      ),
                                      label: Text(
                                        isEntryPlaying && !_isPaused
                                            ? 'إيقاف'
                                            : 'استماع',
                                        style: TextStyle(
                                          fontFamily: _activeFont,
                                          fontSize: 11.5 * widget.appFontScale,
                                          fontWeight: FontWeight.bold,
                                          color: primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (entryIsDownloading) ...[
                                  const SizedBox(height: 4),
                                  LinearProgressIndicator(
                                    value: entryDlRatio,
                                    minHeight: 3,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ],
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        if (activeSpec.key == 'friday_kahf' &&
                            (item.id == 'jf_kahf_full' ||
                                item.id == 'jf_dukhan_full' ||
                                item.id == 'jf_mulk')) ...[
                          IconButton(
                            tooltip: 'استماع للسورة',
                            icon: Icon(
                              Icons.headphones_rounded,
                              size: 19,
                              color: primary,
                            ),
                            onPressed: () {
                              final optId = item.id == 'jf_dukhan_full'
                                  ? 'dukhan_afasy_online'
                                  : item.id == 'jf_mulk'
                                      ? 'mulk_afasy_online'
                                      : 'kahf_afasy_online';
                              final opts = _audioOptionsFor(activeSpec);
                              AudioReciterOption? match;
                              for (final o in opts) {
                                if (o.id == optId) {
                                  match = o;
                                  break;
                                }
                              }
                              if (match != null) {
                                setState(() {
                                  _selectedReciterIdByFileKey[activeSpec.key] =
                                      match!.id;
                                });
                                unawaited(_persistSelectedReciters());
                                unawaited(_playAudioOption(activeSpec, match));
                              }
                            },
                          ),
                          IconButton(
                            tooltip: 'تحديث آيات السورة من الإنترنت',
                            icon: Icon(
                              Icons.cloud_sync_outlined,
                              size: 19,
                              color: gold,
                            ),
                            onPressed: () {
                              final surahNum = item.id == 'jf_dukhan_full'
                                  ? 44
                                  : item.id == 'jf_mulk'
                                      ? 67
                                      : 18;
                              final surahTitle = item.id == 'jf_dukhan_full'
                                  ? 'سورة الدخان'
                                  : item.id == 'jf_mulk'
                                      ? 'سورة تبارك (الملك)'
                                      : 'سورة الكهف';
                              unawaited(
                                _refreshFridaySurahFromNet(
                                  activeSpec,
                                  item,
                                  surahNum,
                                  surahTitle,
                                ),
                              );
                            },
                          ),
                        ],
                        TextButton.icon(
                          onPressed: isPopping
                              ? null
                              : () => unawaited(_handleDhikrStep(item)),
                          icon: const Icon(
                            Icons.check_circle_outline,
                            size: 18,
                          ),
                          label: Text(
                            remainingCount > 1
                                ? 'تم ($remainingCount)'
                                : 'تم',
                            style: TextStyle(
                              fontFamily: _activeFont,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return _BubbleBurstCard(
      key: ValueKey('bubble_${activeSpec.key}_${item.id}'),
      isPopping: isPopping,
      onPopFinished: () => _finishBubblePop(item.id),
      child: blockContent,
    );
  }

  Widget _buildCategoryPageBody({
    required AdhkarTextFileSpec spec,
    required Color primary,
    required Color gold,
    required Color cardColor,
    required Color textColor,
    required Color subColor,
    required bool isDark,
  }) {
    final allEntries = _entriesByFileKey[spec.key] ?? const [];
    final visibleEntries =
        allEntries.where((e) => !_dismissedEntryIds.contains(e.id)).toList();

    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (visibleEntries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                allEntries.isEmpty
                    ? 'لا توجد أذكار مسجلة في هذا القسم حالياً، يمكنك الضغط على «إضافة».'
                    : 'أتممت أذكار هذا القسم، تقبّل الله منك.\nستعود القائمة تلقائياً عند تبديل التبويب أو العودة للصفحة.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: _activeFont,
                  height: 1.6,
                  color: subColor,
                ),
              ),
              if (allEntries.isNotEmpty) ...[
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: () => _resetSessionProgress(notify: true),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(
                    'إظهار القائمة الآن',
                    style: TextStyle(fontFamily: _activeFont),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      key: ValueKey('list_${spec.key}'),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
      itemCount: visibleEntries.length,
      itemBuilder: (_, idx) {
        return _buildDhikrSectionBlock(
          index: idx,
          item: visibleEntries[idx],
          activeSpec: spec,
          primary: primary,
          gold: gold,
          cardColor: cardColor,
          textColor: textColor,
          subColor: subColor,
          isDark: isDark,
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primary = Theme.of(context).colorScheme.primary;
    final gold = isDark ? AppColors.darkGold : AppColors.warmGold;
    final cardColor = Theme.of(context).cardColor;
    final textColor = isDark ? AppColors.darkText : AppColors.lightText;
    final subColor = isDark ? AppColors.darkSubtext : AppColors.lightSubtext;

    final safeIdx = _selectedIndex.clamp(0, _allSpecs.length - 1).toInt();
    final activeSpec = _allSpecs[safeIdx];
    final audioOptions = _audioOptionsFor(activeSpec);
    final activeReciter = _activeReciterOption(activeSpec);
    final activeIsOfflineReady =
        activeReciter != null && _isAvailableOffline(activeReciter);
    final activeIsDownloading =
        activeReciter != null && _isDownloadingOption(activeReciter.id);
    final activeDownloadRatio =
        activeReciter != null ? _downloadRatioFor(activeReciter.id) : null;
    final activeCanDownload = activeReciter != null &&
        activeReciter.isOnline &&
        _localPathForOption(activeReciter) == null &&
        !activeIsDownloading &&
        _isDirectDownloadableUrl(activeReciter.source);
    AudioReciterOption? downloadingTabOption;
    for (final opt in audioOptions) {
      if (_isDownloadingOption(opt.id)) {
        downloadingTabOption = opt;
        break;
      }
    }
    final topAudioKey = 'top_${activeSpec.key}';
    final isTopPlaying = _playingKey == topAudioKey;
    final anyAudioActive = _playingKey != null;

    final Color panelSurface = _warmSoftThemeColor(
      accent: primary,
      baseSurface: cardColor,
      isDark: isDark,
      tintStrength: 0.055,
    );

    return Column(
      children: [
        SizedBox(
          height: 50,
          child: ListView.separated(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            scrollDirection: Axis.horizontal,
            itemCount: _allSpecs.length + 1,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              if (i == _allSpecs.length) {
                return _build3DTopTabCard(
                  label: 'قسم جديد',
                  icon: Icons.add_circle_outline_rounded,
                  isSelected: false,
                  isAddAction: true,
                  accent: gold,
                  cardColor: cardColor,
                  textColor: textColor,
                  isDark: isDark,
                  onTap: () => unawaited(_openCatalogManager(activeSpec)),
                );
              }
              final spec = _allSpecs[i];
              return _build3DTopTabCard(
                label: '${i + 1}. ${spec.title}',
                icon: spec.isDynamic
                    ? Icons.auto_awesome_rounded
                    : Icons.menu_book_rounded,
                isSelected: i == safeIdx,
                isAddAction: false,
                accent: primary,
                cardColor: cardColor,
                textColor: textColor,
                isDark: isDark,
                onTap: () => _selectCategoryIndex(i, animatePage: true),
              );
            },
          ),
        ),
        Container(
          margin: const EdgeInsets.fromLTRB(12, 2, 12, 6),
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            color: panelSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: primary.withOpacity(0.20)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(isDark ? 0.22 : 0.06),
                blurRadius: 7,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          activeReciter != null
                              ? '${activeReciter.reciterName} • ${_downloadProgressText(activeReciter)}'
                              : activeSpec.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: _activeFont,
                            fontWeight: FontWeight.bold,
                            fontSize: 12.0 * widget.appFontScale,
                            color: activeIsDownloading
                                ? primary
                                : activeIsOfflineReady
                                    ? Colors.green
                                    : textColor,
                          ),
                        ),
                        Text(
                          activeSpec.audioTitle ?? activeSpec.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: _activeFont,
                            fontSize: 10.8 * widget.appFontScale,
                            color: subColor,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (activeReciter != null &&
                      (activeCanDownload || activeIsDownloading))
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: activeIsDownloading
                          ? 'جاري التحميل: ${_downloadProgressText(activeReciter)}'
                          : 'تحميل الصوت للعمل بدون نت',
                      icon: activeIsDownloading
                          ? SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                value: activeDownloadRatio,
                                strokeWidth: 2,
                                color: primary,
                              ),
                            )
                          : Icon(
                              Icons.download_rounded,
                              color: primary,
                              size: 20,
                            ),
                      onPressed: activeIsDownloading
                          ? null
                          : () => unawaited(
                                _downloadAudioToLocalStorage(activeReciter),
                              ),
                    )
                  else if (activeReciter != null &&
                      activeReciter.isOnline &&
                      activeIsOfflineReady)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'محفوظ بدون نت (اضغط لحذف النسخة المحمّلة)',
                      icon: const Icon(
                        Icons.offline_pin_rounded,
                        color: Colors.green,
                        size: 20,
                      ),
                      onPressed: () => unawaited(
                        _deleteDownloadedAudio(activeReciter),
                      ),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'إضافة رابط صوتي للقسم',
                    icon: Icon(
                      Icons.add_link_rounded,
                      color: gold,
                      size: 20,
                    ),
                    onPressed: () => unawaited(_openAudioUrlDialog(activeSpec)),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: 'تفاصيل المشغل والشريط',
                    icon: Icon(
                      _showFullAudioBar
                          ? Icons.expand_less_rounded
                          : Icons.tune_rounded,
                      color: subColor,
                      size: 20,
                    ),
                    onPressed: () =>
                        setState(() => _showFullAudioBar = !_showFullAudioBar),
                  ),
                  if (audioOptions.isNotEmpty)
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            isTopPlaying ? Colors.orange.shade800 : primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        minimumSize: const Size(0, 34),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _audioLoading
                          ? null
                          : () => unawaited(_toggleDedicatedTopAudio(activeSpec)),
                      icon: _audioLoading
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(
                              isTopPlaying && !_isPaused
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 18,
                            ),
                      label: Text(
                        _audioLoading
                            ? '...'
                            : isTopPlaying && !_isPaused
                                ? 'إيقاف'
                                : isTopPlaying && _isPaused
                                    ? 'استئناف'
                                    : 'تشغيل',
                        style: TextStyle(
                          fontFamily: _activeFont,
                          fontSize: 11.5 * widget.appFontScale,
                        ),
                      ),
                    ),
                  const SizedBox(width: 6),
                  ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: gold,
                      foregroundColor: const Color(0xFF1E1914),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () =>
                        unawaited(_openAddOrEditDhikrDialog(activeSpec)),
                    icon: const Icon(Icons.add_rounded, size: 17),
                    label: Text(
                      'إضافة',
                      style: TextStyle(
                        fontFamily: _activeFont,
                        fontSize: 11.5 * widget.appFontScale,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              if (audioOptions.isNotEmpty) ...[
                const SizedBox(height: 8),
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: audioOptions.length + 1,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (_, idx) {
                      if (idx == audioOptions.length) {
                        return Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(22),
                            onTap: () => unawaited(
                              _openAllRecitersSheet(
                                activeSpec,
                                audioOptions,
                                activeReciter,
                              ),
                            ),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(22),
                                color: gold.withOpacity(0.14),
                                border: Border.all(
                                  color: gold.withOpacity(0.45),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.more_horiz_rounded,
                                    color: gold,
                                    size: 18,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    'كل القراء (${audioOptions.length})',
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontFamily: _activeFont,
                                      fontSize: 11.2 * widget.appFontScale,
                                      fontWeight: FontWeight.w600,
                                      color: subColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }

                      final opt = audioOptions[idx];
                      return _buildCircularReciterItem(
                        option: opt,
                        isSelected: activeReciter?.id == opt.id,
                        primary: primary,
                        gold: gold,
                        cardColor: cardColor,
                        textColor: textColor,
                        isDark: isDark,
                        onTap: () => unawaited(_selectReciter(activeSpec, opt)),
                      );
                    },
                  ),
                ),
              ],
              if (downloadingTabOption != null) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(
                      Icons.downloading_rounded,
                      size: 16,
                      color: primary,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'قدر التحميل (${downloadingTabOption.reciterName}): ${_downloadProgressText(downloadingTabOption)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: _activeFont,
                          fontSize: 11 * widget.appFontScale,
                          fontWeight: FontWeight.w600,
                          color: primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                LinearProgressIndicator(
                  value: _downloadRatioFor(downloadingTabOption.id),
                  minHeight: 4,
                  borderRadius: BorderRadius.circular(4),
                ),
              ],
              if (anyAudioActive || _showFullAudioBar) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (anyAudioActive)
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'إيقاف الصوت',
                        onPressed: () => unawaited(_stopAudio()),
                        icon: const Icon(
                          Icons.stop_circle_outlined,
                          color: Colors.red,
                          size: 20,
                        ),
                      ),
                    if (_audioDurationMs > 0) ...[
                      Text(
                        _formatAudioTime(_audioPositionMs),
                        style: TextStyle(fontSize: 10.5 * widget.appFontScale),
                      ),
                      Expanded(
                        child: Slider(
                          min: 0,
                          max: _audioDurationMs.toDouble(),
                          value: _audioPositionMs
                              .clamp(0, _audioDurationMs)
                              .toDouble(),
                          onChanged: (value) => setState(
                            () => _audioPositionMs = value.round(),
                          ),
                          onChangeEnd: (value) => unawaited(
                            NotificationService.seekAudioTrackTo(
                              Duration(milliseconds: value.round()),
                            ),
                          ),
                        ),
                      ),
                      Text(
                        _formatAudioTime(_audioDurationMs),
                        style: TextStyle(fontSize: 10.5 * widget.appFontScale),
                      ),
                    ] else
                      Expanded(
                        child: Text(
                          'اسحب يميناً أو يساراً للتنقل بين الأقسام، والمحفوظ منها يعمل بدون نت',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontFamily: _activeFont,
                            fontSize: 10.5 * widget.appFontScale,
                            color: subColor,
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: PageView.builder(
            controller: _pageController,
            itemCount: _allSpecs.length,
            onPageChanged: (pageIdx) {
              if (_selectedIndex != pageIdx) {
                _resetSessionProgress();
                setState(() => _selectedIndex = pageIdx);
              }
            },
            itemBuilder: (_, pageIdx) {
              return _buildCategoryPageBody(
                spec: _allSpecs[pageIdx],
                primary: primary,
                gold: gold,
                cardColor: cardColor,
                textColor: textColor,
                subColor: subColor,
                isDark: isDark,
              );
            },
          ),
        ),
      ],
    );
  }
}
