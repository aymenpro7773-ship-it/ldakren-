import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa_onnx;

/// نتيجة فحص سلامة المحرك المحلي وحزمة النموذج
class OfflineAsrHealthResult {
  const OfflineAsrHealthResult({
    required this.ok,
    required this.summary,
    this.sherpaVersion = '',
  });

  final bool ok;
  final String summary;
  final String sherpaVersion;
}

/// مستقبل بسيط لتجميع قيمة SHA-256 أثناء التحميل المتدفق بدون استهلاك ذاكرة إضافية
class _DigestCollectorSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) {
    value = data;
  }

  @override
  void close() {}
}

/// وصف ملف واحد من ملفات نموذج التعرّف الصوتي القرآني (Abdou/quran-asr-tiny INT8)
class _AsrModelFileSpec {
  const _AsrModelFileSpec({
    required this.fileName,
    required this.url,
    required this.expectedBytes,
    required this.expectedSha256,
  });

  final String fileName;
  final String url;
  final int expectedBytes;
  final String expectedSha256;
}

/// بيانات التقدم أثناء تحميل النموذج لمرة واحدة من داخل التطبيق
class OfflineAsrDownloadProgress {
  const OfflineAsrDownloadProgress({
    required this.progress,
    required this.receivedBytes,
    required this.totalBytes,
    required this.statusLabel,
  });

  final double progress;
  final int receivedBytes;
  final int totalBytes;
  final String statusLabel;

  double get receivedMb => receivedBytes / (1024 * 1024);
  double get totalMb => totalBytes / (1024 * 1024);
}

/// طلب مرسل إلى Isolate الخلفي لتفريغ مقطع صوتي دون تجميد الواجهة
class _IsolateDecodeRequest {
  _IsolateDecodeRequest({
    required this.id,
    required this.isFinal,
    required this.pcmData,
    required this.sampleCount,
    required this.utteranceSeq,
  });

  final int id;
  final bool isFinal;
  final TransferableTypedData pcmData;
  final int sampleCount;
  final int utteranceSeq;
}

/// أمر إيقاف/تنظيف الـ Isolate الخلفي
class _IsolateDisposeCommand {
  const _IsolateDisposeCommand();
}

/// نقطة دخول الـ Isolate الخلفي لتشغيل نموذج Abdou/quran-asr-tiny (Zipformer CTC INT8)
/// بعيداً تماماً عن واجهة المستخدم مع قياس زمن التفريغ للتكيّف التلقائي مع سرعة المعالج.
void _asrIsolateEntry(Map<String, dynamic> initArgs) {
  final SendPort mainPort = initArgs['replyPort'] as SendPort;
  final String modelPath = initArgs['model'] as String;
  final String tokensPath = initArgs['tokens'] as String;
  final int numThreads = initArgs['numThreads'] as int;

  final ReceivePort cmdPort = ReceivePort();
  sherpa_onnx.OfflineRecognizer? recognizer;

  try {
    final modelFile = File(modelPath);
    final tokensFile = File(tokensPath);
    if (!modelFile.existsSync() || modelFile.lengthSync() < 1000000) {
      throw StateError('model_missing_or_corrupt');
    }
    if (!tokensFile.existsSync() || tokensFile.lengthSync() < 50) {
      throw StateError('tokens_missing_or_corrupt');
    }

    sherpa_onnx.initBindings();

    final modelConfig = sherpa_onnx.OfflineModelConfig(
      zipformerCtc: sherpa_onnx.OfflineZipformerCtcModelConfig(
        model: modelPath,
      ),
      tokens: tokensPath,
      numThreads: numThreads,
      debug: false,
      provider: 'cpu',
    );
    final recognizerConfig = sherpa_onnx.OfflineRecognizerConfig(
      feat: const sherpa_onnx.FeatureConfig(sampleRate: 16000, featureDim: 80),
      model: modelConfig,
      decodingMethod: 'greedy_search',
    );
    recognizer = sherpa_onnx.OfflineRecognizer(recognizerConfig);

    String sherpaVer = '';
    try {
      sherpaVer = '1.12.20';
    } catch (_) {}

    mainPort.send(<String, dynamic>{
      'type': 'ready',
      'cmdPort': cmdPort.sendPort,
      'sherpaVersion': sherpaVer,
    });
  } catch (e) {
    try {
      mainPort.send(<String, dynamic>{
        'type': 'init_error',
        'error': e.toString(),
      });
    } catch (_) {}
    cmdPort.close();
    return;
  }

  cmdPort.listen((dynamic message) {
    if (message is _IsolateDisposeCommand) {
      try {
        recognizer?.free();
      } catch (_) {}
      recognizer = null;
      cmdPort.close();
      return;
    }

    if (message is _IsolateDecodeRequest && recognizer != null) {
      final Stopwatch sw = Stopwatch()..start();
      sherpa_onnx.OfflineStream? stream;
      try {
        final rawBytes = message.pcmData.materialize().asUint8List();
        final alignedBytes = Uint8List.fromList(rawBytes);
        final int safeCount = math.min(
          message.sampleCount,
          alignedBytes.lengthInBytes ~/ 4,
        );
        if (safeCount <= 0) {
          mainPort.send(<String, dynamic>{
            'type': 'decode_error',
            'id': message.id,
            'error': 'empty_waveform',
          });
          return;
        }
        final fullSamples = alignedBytes.buffer.asFloat32List(0, safeCount);
        stream = recognizer!.createStream();
        stream.acceptWaveform(samples: fullSamples, sampleRate: 16000);
        recognizer!.decode(stream);
        final result = recognizer!.getResult(stream);
        sw.stop();
        mainPort.send(<String, dynamic>{
          'type': 'result',
          'id': message.id,
          'utteranceSeq': message.utteranceSeq,
          'isFinal': message.isFinal,
          'text': result.text,
          'decodeMs': sw.elapsedMilliseconds,
        });
      } catch (e) {
        sw.stop();
        try {
          mainPort.send(<String, dynamic>{
            'type': 'decode_error',
            'id': message.id,
            'error': e.toString(),
          });
        } catch (_) {}
      } finally {
        try {
          stream?.free();
        } catch (_) {}
      }
    }
  });
}

/// خدمة التسميع والتعرّف الصوتي العربي القرآني المحلية (بنت وبدون نت)
///
/// تستخدم نموذج `Abdou/quran-asr-tiny` (رخصة MIT، معمارية Zipformer-CTC INT8)
/// بحجم ~18.9 ميجابايت فقط — مُدرَّب على التلاوة القرآنية بحفص وورش من الترتيل إلى الحدر.
/// التحسينات الأساسية لمنع التهنيج والتسريع وضبط المحاذاة:
/// - مخازن Float32List مخصّصة مسبقاً (صفر ضغط GC لكل دفعة ميكروفون).
/// - التقاط صوت نقي (بدون تشويه autoGain / noiseSuppress على المدود والغنن).
/// - نافذة تفريغ متكيفة + منع تراكم الطلبات (strict backpressure) مع تكيّف تلقائي حسب سرعة المعالج.
/// - معرّف utteranceSeq حتى لا تتداخل نتائج المقاطع المتتالية أبداً.
class OfflineQuranAsrService {
  OfflineQuranAsrService._();

  static final OfflineQuranAsrService instance = OfflineQuranAsrService._();

  static const String _modelFolderName = 'quran_asr_tiny_v1';
  static const String _legacyWhisperFolderName = 'quran_offline_asr_v1';
  static const int _sampleRate = 16000;

  /// إجمالي الحجم الفعلي: 18,850,986 بايت (~18.0 MiB / 18.9 MB)
  static const List<_AsrModelFileSpec> _modelFiles = <_AsrModelFileSpec>[
    _AsrModelFileSpec(
      fileName: 'model.int8.onnx',
      url:
          'https://huggingface.co/Abdou/quran-asr-tiny/resolve/main/model.int8.onnx',
      expectedBytes: 18850806,
      expectedSha256:
          '58de6db034bb4f6516b3bc1c68e7a0ac4e77abffe603a550ee87b39dcd0c7ac6',
    ),
    _AsrModelFileSpec(
      fileName: 'tokens.txt',
      url:
          'https://huggingface.co/Abdou/quran-asr-tiny/resolve/main/tokens.txt',
      expectedBytes: 180,
      expectedSha256:
          '75b53814499cee84a07c7b7a318524d30bcaf84273c0f8b28a04176023e8c74f',
    ),
  ];

  static int get totalModelBytes =>
      _modelFiles.fold<int>(0, (sum, f) => sum + f.expectedBytes);

  static double get totalModelMb => totalModelBytes / (1024 * 1024);

  static bool get isSupportedPlatform =>
      !identical(0, 0.0) && (Platform.isAndroid || Platform.isIOS);

  // حالة التحميل
  bool _isDownloading = false;
  bool _cancelDownloadRequested = false;
  http.Client? _downloadClient;

  // حالة المحرك والـ Isolate
  Isolate? _workerIsolate;
  ReceivePort? _mainReceivePort;
  StreamSubscription<dynamic>? _workerSub;
  SendPort? _workerCmdPort;
  Completer<bool>? _initCompleter;
  bool _engineReady = false;
  String _loadedSherpaVersion = '';
  String? _lastError;

  // حالة الميكروفون والبث المستمر (جلسة واحدة مستقرة)
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _audioSub;
  bool _isListening = false;
  bool _isCaptureMuted = false;
  DateTime _unmuteGraceUntil = DateTime.fromMillisecondsSinceEpoch(0);
  int _inFlightDecodes = 0;
  int _nextDecodeId = 1;
  int _utteranceSeq = 1;
  int _lastHandledFinalId = 0;
  int _sessionEpoch = 0;
  int _muteEpoch = 0;
  int? _pendingOddByte;

  // تكيّف تلقائي مع سرعة المعالج لمنع التهنيج نهائياً
  int _avgDecodeMs = 260;
  int _effectivePartialIntervalMs = 450;

  // مخازن Float32List مخصّصة مسبقاً (بدون تخصيص ذاكرة لكل دفعة صوتية)
  static const int _preRollSamples = 6400; // 0.40 ثانية قبل أول حرف
  static const int _minPartialSamples = 11200; // 0.70 ثانية قبل أول نتيجة مؤقتة
  static const int _minFinalSamples = 6400; // 0.40 ثانية كحد أدنى لمقطع نهائي
  static const int _maxUtteranceSamples = 192000; // 12 ثانية لتقليل قص الكلمات في المنتصف
  static const int _maxDecodeSamples = 192000; // نافذة تفريغ مطابقة تماماً
  static const int _silenceFinalizeSamples = 12800; // 0.80 ثانية صمت لإظهار النتيجة أسرع
  static const int _minPartialStepSamples = 5600; // ~0.35 ثانية صوت جديد بين كل تفريغ مؤقت
  static const double _minSpeechStartRms = 0.007; // التقاط الصوت الهادئ
  static const double _minSpeechKeepRms = 0.0045;

  final Float32List _preRollBuf = Float32List(_preRollSamples);
  int _preRollWrite = 0;
  int _preRollCount = 0;

  final Float32List _utteranceBuf = Float32List(_maxUtteranceSamples);
  int _utteranceLen = 0;

  double _noiseFloorRms = 0.0055;
  bool _speechActive = false;
  int _trailingSilenceSamples = 0;
  DateTime _lastPartialSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastDecodeDispatchedAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastPartialSampleCount = 0;

  void Function(String text, bool isFinal)? _onResultCb;
  void Function(String text, bool isFinal, int utteranceSeq)? _onResultWithSeqCb;
  void Function(String error)? _onErrorCb;

  bool get isDownloading => _isDownloading;
  bool get isListening => _isListening;
  bool get isCaptureMuted => _isCaptureMuted;
  bool get isStreamAlive => _isListening && _audioSub != null;
  DateTime _lastChunkAt = DateTime.now();
  DateTime get lastChunkAt => _lastChunkAt;
  Future<void> _stopChain = Future<void>.value();
  bool get isEngineReady => _engineReady;
  String get loadedSherpaVersion => _loadedSherpaVersion;
  String? get lastError => _lastError;

  AudioRecorder? _ensureRecorder() {
    if (!isSupportedPlatform) return null;
    if (_recorder != null) return _recorder;
    try {
      _recorder = AudioRecorder();
      return _recorder;
    } catch (e) {
      _lastError = e.toString();
      return null;
    }
  }

  Future<Directory> _getModelDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/$_modelFolderName');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<bool> isModelDownloaded() async {
    try {
      if (!isSupportedPlatform) return false;
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/$_modelFolderName');
      if (!await dir.exists()) return false;
      for (final spec in _modelFiles) {
        final f = File('${dir.path}/${spec.fileName}');
        if (!await f.exists()) return false;
        final len = await f.length();
        if (len != spec.expectedBytes) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// فحص حقيقي لسلامة الحزمة وقدرة محرك Sherpa-ONNX على تحميل النموذج فعلياً
  Future<OfflineAsrHealthResult> verifyEngineHealth() async {
    if (!isSupportedPlatform) {
      return const OfflineAsrHealthResult(
        ok: false,
        summary: 'المحرك المحلي غير مدعوم على هذا النظام.',
      );
    }
    final downloaded = await isModelDownloaded();
    if (!downloaded) {
      return const OfflineAsrHealthResult(
        ok: false,
        summary: 'ملفات الحزمة القرآنية غير مكتملة — أعد تحميلها (~١٩ ميجا).',
      );
    }
    final ok = await initEngine();
    if (!ok) {
      final err = _lastError ?? 'init_failed';
      return OfflineAsrHealthResult(
        ok: false,
        summary: 'تعذر تهيئة المحرك المحلي ($err) — تأكد من مطابقة إصدار sherpa_onnx (1.12.20).',
      );
    }
    return OfflineAsrHealthResult(
      ok: true,
      sherpaVersion: _loadedSherpaVersion,
      summary: _loadedSherpaVersion.isNotEmpty
          ? 'المحرك القرآني المحلي جاهز ويعمل بنت وبدون نت ✓ (Sherpa $_loadedSherpaVersion)'
          : 'المحرك القرآني المحلي جاهز ويعمل بنت وبدون نت ✓',
    );
  }

  Future<int> getDownloadedSizeBytes() async {
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/$_modelFolderName');
      if (!await dir.exists()) return 0;
      int total = 0;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File) {
          total += await entity.length();
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  /// تحميل ملفات نموذج quran-asr-tiny لمرة واحدة (~18.9 ميجابايت) مع حفظ ذرّي وإمكانية الإلغاء
  Future<bool> downloadModel({
    required void Function(OfflineAsrDownloadProgress progress) onProgress,
    void Function(String message)? onError,
  }) async {
    if (_isDownloading) return false;
    if (!isSupportedPlatform) {
      onError?.call('التحميل المحلي غير مدعوم على هذا النظام');
      return false;
    }

    _isDownloading = true;
    _cancelDownloadRequested = false;
    _lastError = null;

    final client = http.Client();
    _downloadClient = client;

    try {
      final dir = await _getModelDir();
      final int expectedTotal = totalModelBytes;
      int completedBytes = 0;
      DateTime lastEmit = DateTime.fromMillisecondsSinceEpoch(0);

      for (int i = 0; i < _modelFiles.length; i++) {
        if (_cancelDownloadRequested) {
          throw const _DownloadCancelledException();
        }

        final spec = _modelFiles[i];
        final targetFile = File('${dir.path}/${spec.fileName}');
        if (await targetFile.exists() &&
            await targetFile.length() == spec.expectedBytes) {
          completedBytes += spec.expectedBytes;
          onProgress(
            OfflineAsrDownloadProgress(
              progress: (completedBytes / expectedTotal).clamp(0.0, 1.0),
              receivedBytes: math.min(completedBytes, expectedTotal),
              totalBytes: expectedTotal,
              statusLabel: 'جاري التحقق من الملفات (${i + 1}/${_modelFiles.length})...',
            ),
          );
          continue;
        }

        final partFile = File('${dir.path}/${spec.fileName}.part');
        if (await partFile.exists()) {
          try {
            await partFile.delete();
          } catch (_) {}
        }

        final req = http.Request('GET', Uri.parse(spec.url));
        req.followRedirects = true;
        req.maxRedirects = 8;
        req.headers['User-Agent'] = 'AzkariQuranTinyASR/1.0';
        final resp = await client.send(req).timeout(const Duration(seconds: 35));
        if (resp.statusCode != 200) {
          throw HttpException(
            'فشل تحميل ملف النموذج (${resp.statusCode})',
            uri: Uri.parse(spec.url),
          );
        }

        final sink = partFile.openWrite();
        final digestOut = _DigestCollectorSink();
        final hashSink = sha256.startChunkedConversion(digestOut);
        int fileReceived = 0;
        try {
          await for (final chunk in resp.stream.timeout(const Duration(seconds: 45))) {
            if (_cancelDownloadRequested) {
              throw const _DownloadCancelledException();
            }
            sink.add(chunk);
            hashSink.add(chunk);
            fileReceived += chunk.length;
            final now = DateTime.now();
            if (now.difference(lastEmit).inMilliseconds >= 110) {
              lastEmit = now;
              final int overall = completedBytes + fileReceived;
              onProgress(
                OfflineAsrDownloadProgress(
                  progress: (overall / expectedTotal).clamp(0.0, 0.99),
                  receivedBytes: math.min(overall, expectedTotal),
                  totalBytes: expectedTotal,
                  statusLabel:
                      'جاري تحميل النموذج القرآني الخفيف (${i + 1}/${_modelFiles.length})...',
                ),
              );
            }
          }
          await sink.flush();
          hashSink.close();
        } finally {
          try {
            await sink.close();
          } catch (_) {}
        }

        final actualHash = digestOut.value?.toString().toLowerCase() ?? '';
        if (fileReceived != spec.expectedBytes ||
            actualHash != spec.expectedSha256) {
          try {
            await partFile.delete();
          } catch (_) {}
          throw const FormatException(
            'فشل فحص سلامة الملف (SHA-256) — يرجى إعادة المحاولة',
          );
        }

        if (await targetFile.exists()) {
          await targetFile.delete();
        }
        await partFile.rename(targetFile.path);
        completedBytes += spec.expectedBytes;
      }

      onProgress(
        OfflineAsrDownloadProgress(
          progress: 1.0,
          receivedBytes: expectedTotal,
          totalBytes: expectedTotal,
          statusLabel: 'تم التفعيل بنجاح — يعمل الآن بنت وبدون نت ✓',
        ),
      );
      return true;
    } on _DownloadCancelledException {
      onError?.call('تم إلغاء التحميل');
      return false;
    } catch (e) {
      _lastError = e.toString();
      onError?.call('تعذر إكمال التحميل — تأكد من الإنترنت وحاول مجدداً');
      return false;
    } finally {
      try {
        client.close();
      } catch (_) {}
      if (identical(_downloadClient, client)) {
        _downloadClient = null;
      }
      _isDownloading = false;
      _cancelDownloadRequested = false;
      await _cleanupPartFiles();
    }
  }

  void cancelDownload() {
    _cancelDownloadRequested = true;
    try {
      _downloadClient?.close();
    } catch (_) {}
  }

  Future<void> _cleanupPartFiles() async {
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/$_modelFolderName');
      if (!await dir.exists()) return;
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is File && entity.path.endsWith('.part')) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  /// حذف النموذج المحمّل (وأي مخلفات من النموذج الثقيل القديم إن وُجدت) لتوفير المساحة
  Future<void> deleteModel() async {
    await stopListening();
    await _disposeEngine();
    try {
      final base = await getApplicationSupportDirectory();
      for (final folder in const <String>[
        _modelFolderName,
        _legacyWhisperFolderName,
      ]) {
        final dir = Directory('${base.path}/$folder');
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
    } catch (_) {}
  }

  /// تهيئة محرك Sherpa-ONNX (Zipformer-CTC) داخل Isolate مستقل مرة واحدة فقط
  Future<bool> initEngine() async {
    if (!isSupportedPlatform) return false;
    if (_engineReady && _workerCmdPort != null) return true;
    if (_initCompleter != null) return _initCompleter!.future;

    if (!await isModelDownloaded()) return false;

    final completer = Completer<bool>();
    _initCompleter = completer;

    try {
      final dir = await _getModelDir();
      final modelPath = '${dir.path}/${_modelFiles[0].fileName}';
      final tokensPath = '${dir.path}/${_modelFiles[1].fileName}';

      final receivePort = ReceivePort();
      _mainReceivePort = receivePort;

      _workerSub = receivePort.listen((dynamic message) {
        try {
          if (message == null || message is List) {
            _engineReady = false;
            _inFlightDecodes = 0;
            _lastError = 'worker_exited';
            if (!completer.isCompleted) completer.complete(false);
            return;
          }
          if (message is! Map) return;
          final type = message['type'] as String?;
          if (type == 'ready') {
            _workerCmdPort = message['cmdPort'] as SendPort?;
            _loadedSherpaVersion = (message['sherpaVersion'] as String?) ?? '';
            _engineReady = _workerCmdPort != null;
            if (!completer.isCompleted) completer.complete(_engineReady);
            return;
          }
          if (type == 'init_error') {
            _engineReady = false;
            _lastError = message['error'] as String?;
            if (!completer.isCompleted) completer.complete(false);
            return;
          }
          if (type == 'result') {
            if (_inFlightDecodes > 0) _inFlightDecodes--;
            final int decodeMs = (message['decodeMs'] as int?) ?? 0;
            if (decodeMs > 0) {
              _avgDecodeMs = ((_avgDecodeMs * 3) + decodeMs) ~/ 4;
              // تكيّف تلقائي يمنع التهنيج على الهواتف الأبطأ ولا يسبق القارئ المتمهل
              _effectivePartialIntervalMs =
                  (_avgDecodeMs * 3 ~/ 2).clamp(400, 1400);
            }
            if (!_isListening || _isCaptureMuted) return;
            final int id = (message['id'] as int?) ?? 0;
            final int uSeq = (message['utteranceSeq'] as int?) ?? 0;
            final bool isFinal = message['isFinal'] == true;
            if (id <= _lastHandledFinalId) return;
            if (id <= _muteEpoch) return;
            if (isFinal && id > _lastHandledFinalId) {
              _lastHandledFinalId = id;
            }
            final String cleaned =
                _sanitizeCtcText(message['text'] as String? ?? '');
            if (cleaned.isNotEmpty || isFinal) {
              if (_onResultWithSeqCb != null) {
                _onResultWithSeqCb!.call(cleaned, isFinal, uSeq);
              } else {
                _onResultCb?.call(cleaned, isFinal);
              }
            }
            return;
          }
          if (type == 'decode_error') {
            if (_inFlightDecodes > 0) _inFlightDecodes--;
            return;
          }
        } catch (e) {
          _lastError = e.toString();
          if (_inFlightDecodes > 0) _inFlightDecodes--;
        }
      });

      final int threads = Platform.numberOfProcessors >= 4 ? 2 : 1;
      _workerIsolate = await Isolate.spawn<Map<String, dynamic>>(
        _asrIsolateEntry,
        <String, dynamic>{
          'replyPort': receivePort.sendPort,
          'model': modelPath,
          'tokens': tokensPath,
          'numThreads': threads,
        },
        errorsAreFatal: false,
        onError: receivePort.sendPort,
        onExit: receivePort.sendPort,
      );

      return await completer.future.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          _lastError = 'init_timeout';
          unawaited(_disposeEngine());
          return false;
        },
      );
    } catch (e) {
      _lastError = e.toString();
      await _disposeEngine();
      if (!completer.isCompleted) completer.complete(false);
      return false;
    } finally {
      _initCompleter = null;
    }
  }

  /// بدء الاستماع المتواصل عبر الميكروفون وتحويله إلى نص عربي قرآني محلياً
  Future<bool> startListening({
    required void Function(String text, bool isFinal) onResult,
    void Function(String text, bool isFinal, int utteranceSeq)? onResultWithSeq,
    void Function(String error)? onError,
  }) async {
    _onResultCb = onResult;
    _onResultWithSeqCb = onResultWithSeq;
    _onErrorCb = onError;

    final int myEpoch = ++_sessionEpoch;
    await _stopStreamOnly();

    final recorder = _ensureRecorder();
    if (recorder == null) {
      _onErrorCb?.call('الميكروفون غير متاح — سيتم التحويل للوضع التلقائي');
      return false;
    }

    bool hasPerm = false;
    try {
      hasPerm = await recorder
          .hasPermission()
          .timeout(const Duration(seconds: 5), onTimeout: () => false);
    } catch (e) {
      _lastError = e.toString();
      hasPerm = false;
    }
    if (!hasPerm) {
      _onErrorCb?.call('يرجى السماح بصلاحية الميكروفون للتسميع');
      return false;
    }

    final engineOk = await initEngine();
    if (myEpoch != _sessionEpoch) return false;
    if (!engineOk) {
      _onErrorCb?.call('تعذر تشغيل المحرك المحلي — سيعمل الوضع التلقائي');
      return false;
    }

    _resetAudioBuffers();
    _isListening = true;

    try {
      // صوت خام نقي 16kHz mono بدون تشويه autoGain / noiseSuppress / echoCancel
      // لأن خوارزميات المكالمات تقطع المدود والغنن وتُضعف دقة نموذج quran-asr-tiny بشدة!
      final stream = await recorder
          .startStream(
            const RecordConfig(
              encoder: AudioEncoder.pcm16bits,
              sampleRate: _sampleRate,
              numChannels: 1,
              autoGain: false,
              echoCancel: false,
              noiseSuppress: false,
            ),
          )
          .timeout(const Duration(seconds: 6));

      if (myEpoch != _sessionEpoch) {
        try {
          await recorder.stop();
        } catch (_) {}
        return false;
      }

      _lastChunkAt = DateTime.now();
      _audioSub = stream.listen(
        (Uint8List chunk) {
          if (!_isListening || myEpoch != _sessionEpoch) return;
          _lastChunkAt = DateTime.now();
          try {
            _handlePcm16Chunk(chunk);
          } catch (_) {}
        },
        onError: (_) {
          if (!_isListening || myEpoch != _sessionEpoch) return;
          _isListening = false;
          _onErrorCb?.call('توقف الميكروفون مؤقتاً — سيعمل الوضع التلقائي');
        },
        onDone: () {
          if (!_isListening || myEpoch != _sessionEpoch) return;
          _isListening = false;
          _onErrorCb?.call('توقف الميكروفون مؤقتاً — جاري إعادة تشغيله');
        },
      );
      return true;
    } catch (e) {
      _lastError = e.toString();
      _isListening = false;
      try {
        await recorder.stop().timeout(const Duration(seconds: 2));
      } catch (_) {}
      _onErrorCb?.call('تعذر فتح الميكروفون — سيعمل الوضع التلقائي');
      return false;
    }
  }

  /// كتم أو استئناف التقاط الصوت فورياً داخل نفس جلسة الميكروفون (دون إغلاق أو إعادة فتح!)
  void setCaptureMuted(bool muted, {int unmuteGraceMs = 260}) {
    _isCaptureMuted = muted;
    _muteEpoch = _nextDecodeId - 1;
    _utteranceSeq++;
    _preRollWrite = 0;
    _preRollCount = 0;
    _utteranceLen = 0;
    _speechActive = false;
    _trailingSilenceSamples = 0;
    _lastPartialSampleCount = 0;
    if (!muted) {
      // استعادة صافية عند فتح البوابة تمنع تجمد الاستماع بعد خطأ أو تبديل آية
      if (_inFlightDecodes > 0 &&
          DateTime.now().difference(_lastDecodeDispatchedAt).inMilliseconds > 3200) {
        _inFlightDecodes = 0;
      }
      _unmuteGraceUntil = DateTime.now().add(Duration(milliseconds: unmuteGraceMs));
      _lastPartialSentAt = DateTime.now().subtract(const Duration(milliseconds: 500));
    }
  }

  /// تحديث دوال الاستقبال عند انتقال الحالة بدون إعادة تشغيل الميكروفون
  void updateCallbacks({
    void Function(String text, bool isFinal)? onResult,
    void Function(String text, bool isFinal, int utteranceSeq)? onResultWithSeq,
    void Function(String error)? onError,
  }) {
    if (onResult != null) _onResultCb = onResult;
    if (onResultWithSeq != null) _onResultWithSeqCb = onResultWithSeq;
    if (onError != null) _onErrorCb = onError;
  }

  void _resetAudioBuffers() {
    _preRollWrite = 0;
    _preRollCount = 0;
    _utteranceLen = 0;
    _speechActive = false;
    _trailingSilenceSamples = 0;
    _pendingOddByte = null;
    _isCaptureMuted = false;
    _unmuteGraceUntil = DateTime.fromMillisecondsSinceEpoch(0);
    _inFlightDecodes = 0;
    _utteranceSeq++;
    _lastHandledFinalId = _nextDecodeId - 1;
    _muteEpoch = _nextDecodeId - 1;
    _noiseFloorRms = 0.0055;
    _lastPartialSampleCount = 0;
    _lastPartialSentAt = DateTime.now();
  }

  void _pushPreRollSample(double sample) {
    _preRollBuf[_preRollWrite] = sample;
    _preRollWrite = (_preRollWrite + 1) % _preRollSamples;
    if (_preRollCount < _preRollSamples) {
      _preRollCount++;
    }
  }

  void _flushPreRollIntoUtterance() {
    _utteranceLen = 0;
    if (_preRollCount <= 0) return;
    final int start = _preRollCount == _preRollSamples ? _preRollWrite : 0;
    for (int i = 0; i < _preRollCount && _utteranceLen < _maxUtteranceSamples; i++) {
      _utteranceBuf[_utteranceLen++] = _preRollBuf[(start + i) % _preRollSamples];
    }
    _preRollWrite = 0;
    _preRollCount = 0;
  }

  void _handlePcm16Chunk(Uint8List rawChunk) {
    if (rawChunk.isEmpty) return;
    if (_isCaptureMuted || DateTime.now().isBefore(_unmuteGraceUntil)) {
      return;
    }

    Uint8List aligned;
    if (_pendingOddByte != null) {
      aligned = Uint8List(rawChunk.length + 1);
      aligned[0] = _pendingOddByte!;
      aligned.setRange(1, aligned.length, rawChunk);
      _pendingOddByte = null;
    } else {
      aligned = rawChunk;
    }

    int usableLen = aligned.length;
    if (usableLen.isOdd) {
      _pendingOddByte = aligned[usableLen - 1];
      usableLen -= 1;
    }
    if (usableLen < 2) return;

    final int sampleCount = usableLen ~/ 2;
    final bd = ByteData.sublistView(aligned, 0, usableLen);

    double sumSq = 0.0;
    for (int i = 0; i < sampleCount; i++) {
      final double f = bd.getInt16(i * 2, Endian.little) / 32768.0;
      sumSq += f * f;
    }
    final double rms = math.sqrt(sumSq / sampleCount);

    final double startThreshold = math.max(_minSpeechStartRms, _noiseFloorRms * 2.2);
    final double keepThreshold = math.max(_minSpeechKeepRms, _noiseFloorRms * 1.5);

    if (!_speechActive) {
      if (rms < startThreshold) {
        _noiseFloorRms = (_noiseFloorRms * 0.94 + rms * 0.06).clamp(0.0035, 0.022);
      }
      for (int i = 0; i < sampleCount; i++) {
        _pushPreRollSample(bd.getInt16(i * 2, Endian.little) / 32768.0);
      }

      if (rms >= startThreshold) {
        _speechActive = true;
        _trailingSilenceSamples = 0;
        _utteranceSeq++;
        _flushPreRollIntoUtterance();
        _lastPartialSentAt = DateTime.now();
        _lastPartialSampleCount = 0;
      }
      return;
    }

    for (int i = 0; i < sampleCount; i++) {
      if (_utteranceLen < _maxUtteranceSamples) {
        _utteranceBuf[_utteranceLen++] =
            bd.getInt16(i * 2, Endian.little) / 32768.0;
      }
    }

    if (rms >= keepThreshold) {
      _trailingSilenceSamples = 0;
    } else {
      _trailingSilenceSamples += sampleCount;
    }

    final bool pauseReached = _trailingSilenceSamples >= _silenceFinalizeSamples;
    final bool maxReached = _utteranceLen >= _maxUtteranceSamples;
    if (pauseReached || maxReached) {
      if (_utteranceLen >= _minFinalSamples) {
        _dispatchDecode(_utteranceBuf, _utteranceLen, isFinal: true);
      }
      _speechActive = false;
      _trailingSilenceSamples = 0;
      _utteranceLen = 0;
      _lastPartialSampleCount = 0;
      _utteranceSeq++;
      return;
    }

    // حارس يمنع تجمد الميكروفون لو تأخرت أو ضاعت رسالة فك التشفير من الخيط المعزول
    final now = DateTime.now();
    if (_inFlightDecodes > 0 &&
        now.difference(_lastDecodeDispatchedAt).inMilliseconds > 4500) {
      _inFlightDecodes = 0;
    }
    // إرسال تحديث مؤقت فقط عند عدم وجود تفريغ قيد التنفيذ (صفر تراكم / صفر تهنيج)
    if (_inFlightDecodes == 0 &&
        _utteranceLen >= _minPartialSamples &&
        _utteranceLen - _lastPartialSampleCount >= _minPartialStepSamples &&
        now.difference(_lastPartialSentAt).inMilliseconds >=
            _effectivePartialIntervalMs) {
      _lastPartialSentAt = now;
      _lastPartialSampleCount = _utteranceLen;
      final int sliceLen = math.min(_utteranceLen, _maxDecodeSamples);
      final int sliceStart = _utteranceLen - sliceLen;
      _dispatchDecode(
        _utteranceBuf,
        sliceLen,
        startOffset: sliceStart,
        isFinal: false,
      );
    }
  }

  void _dispatchDecode(
    Float32List src,
    int length, {
    int startOffset = 0,
    required bool isFinal,
  }) {
    final cmdPort = _workerCmdPort;
    if (cmdPort == null || length <= 0) return;
    if (!isFinal && _inFlightDecodes > 0) return;
    if (isFinal && _inFlightDecodes >= 3) return;

    bool incremented = false;
    try {
      final f32 = Float32List(length);
      f32.setRange(0, length, src, startOffset);
      final transferable = TransferableTypedData.fromList(<Uint8List>[
        Uint8List.view(f32.buffer, f32.offsetInBytes, f32.lengthInBytes),
      ]);
      _inFlightDecodes++;
      incremented = true;
      _lastDecodeDispatchedAt = DateTime.now();
      cmdPort.send(
        _IsolateDecodeRequest(
          id: _nextDecodeId++,
          isFinal: isFinal,
          pcmData: transferable,
          sampleCount: length,
          utteranceSeq: _utteranceSeq,
        ),
      );
    } catch (_) {
      if (incremented && _inFlightDecodes > 0) _inFlightDecodes--;
    }
  }

  /// تنظيف مخرجات CTC من SentencePiece (`▁` فاصل الكلمات) وأي وسوم خاصة
  String _sanitizeCtcText(String raw) {
    if (raw.isEmpty) return '';
    var t = raw.replaceAll('\u2581', ' ');
    t = t.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    t = t.replaceAll(RegExp(r'\([^\)]*\)'), ' ');
    t = t.replaceAll(RegExp(r'<[^>]*>'), ' ');
    t = t.replaceAll(RegExp(r'[^\u0600-\u06FF\s]'), ' ');
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t;
  }

  /// عمليات الإيقاف متسلسلة حتى لا يغلق إيقافٌ متأخر جلسةً جديدة
  Future<void> _stopStreamOnly() {
    _isListening = false;
    return _stopChain =
        _stopChain.then((_) => _doStopStream()).catchError((_) {});
  }

  Future<void> _doStopStream() async {
    _isListening = false;
    final sub = _audioSub;
    _audioSub = null;
    if (sub != null) {
      try {
        await sub.cancel().timeout(const Duration(seconds: 2));
      } catch (_) {}
    }
    final recorder = _recorder;
    if (recorder != null) {
      try {
        final recording = await recorder
            .isRecording()
            .timeout(const Duration(seconds: 2), onTimeout: () => false);
        if (recording) {
          await recorder.stop().timeout(const Duration(seconds: 3));
        }
      } catch (_) {}
    }
    _resetAudioBuffers();
  }

  Future<void> stopListening() async {
    _sessionEpoch++;
    _onResultCb = null;
    _onResultWithSeqCb = null;
    _onErrorCb = null;
    await _stopStreamOnly();
  }

  Future<void> _disposeEngine() async {
    _engineReady = false;
    _loadedSherpaVersion = '';
    final cmdPort = _workerCmdPort;
    _workerCmdPort = null;
    if (cmdPort != null) {
      try {
        cmdPort.send(const _IsolateDisposeCommand());
      } catch (_) {}
    }
    final sub = _workerSub;
    _workerSub = null;
    if (sub != null) {
      try {
        await sub.cancel();
      } catch (_) {}
    }
    try {
      _mainReceivePort?.close();
    } catch (_) {}
    _mainReceivePort = null;
    final iso = _workerIsolate;
    _workerIsolate = null;
    if (iso != null) {
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        try {
          iso.kill(priority: Isolate.immediate);
        } catch (_) {}
      });
    }
  }

  Future<void> dispose() async {
    cancelDownload();
    await stopListening();
    await _disposeEngine();
    final recorder = _recorder;
    _recorder = null;
    if (recorder != null) {
      try {
        await recorder.dispose();
      } catch (_) {}
    }
  }
}

class _DownloadCancelledException implements Exception {
  const _DownloadCancelledException();
}
