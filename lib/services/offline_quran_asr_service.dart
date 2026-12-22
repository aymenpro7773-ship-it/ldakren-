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

/// وصف ملف واحد من ملفات نموذج التعرّف الصوتي القرآني (Whisper Tiny AR Quran INT8)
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
  });

  final int id;
  final bool isFinal;
  final TransferableTypedData pcmData;
  final int sampleCount;
}

/// أمر إيقاف/تنظيف الـ Isolate الخلفي
class _IsolateDisposeCommand {
  const _IsolateDisposeCommand();
}

/// نقطة دخول الـ Isolate الخلفي لتشغيل Sherpa-ONNX Whisper بعيداً عن واجهة المستخدم
void _asrIsolateEntry(Map<String, dynamic> initArgs) {
  final SendPort mainPort = initArgs['replyPort'] as SendPort;
  final String encoderPath = initArgs['encoder'] as String;
  final String decoderPath = initArgs['decoder'] as String;
  final String tokensPath = initArgs['tokens'] as String;
  final int numThreads = initArgs['numThreads'] as int;

  final ReceivePort cmdPort = ReceivePort();
  sherpa_onnx.OfflineRecognizer? recognizer;

  try {
    sherpa_onnx.initBindings();
    final whisperConfig = sherpa_onnx.OfflineWhisperModelConfig(
      encoder: encoderPath,
      decoder: decoderPath,
      language: 'ar',
      task: 'transcribe',
    );
    final modelConfig = sherpa_onnx.OfflineModelConfig(
      whisper: whisperConfig,
      tokens: tokensPath,
      numThreads: numThreads,
      debug: false,
      provider: 'cpu',
      modelType: 'whisper',
    );
    final recognizerConfig = sherpa_onnx.OfflineRecognizerConfig(
      feat: const sherpa_onnx.FeatureConfig(sampleRate: 16000, featureDim: 80),
      model: modelConfig,
      decodingMethod: 'greedy_search',
    );
    recognizer = sherpa_onnx.OfflineRecognizer(recognizerConfig);
    mainPort.send(<String, dynamic>{
      'type': 'ready',
      'cmdPort': cmdPort.sendPort,
    });
  } catch (e) {
    mainPort.send(<String, dynamic>{
      'type': 'init_error',
      'error': e.toString(),
    });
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
      sherpa_onnx.OfflineStream? stream;
      try {
        final rawBytes = message.pcmData.materialize().asUint8List();
        final alignedBytes = Uint8List.fromList(rawBytes);
        final int safeCount = math.min(
          message.sampleCount,
          alignedBytes.lengthInBytes ~/ 4,
        );
        if (safeCount <= 0) return;
        final fullSamples = alignedBytes.buffer.asFloat32List(0, safeCount);
        stream = recognizer!.createStream();
        stream.acceptWaveform(samples: fullSamples, sampleRate: 16000);
        recognizer!.decode(stream);
        final result = recognizer!.getResult(stream);
        mainPort.send(<String, dynamic>{
          'type': 'result',
          'id': message.id,
          'isFinal': message.isFinal,
          'text': result.text,
        });
      } catch (e) {
        mainPort.send(<String, dynamic>{
          'type': 'decode_error',
          'id': message.id,
          'error': e.toString(),
        });
      } finally {
        try {
          stream?.free();
        } catch (_) {}
      }
    }
  });
}

/// خدمة التسميع والتعرّف الصوتي العربي القرآني بدون نت داخل التطبيق (Sherpa-ONNX)
///
/// تستخدم نموذج `Synthesium/quran-whisper-sherpa-onnx` (Whisper Tiny مُدرَّب على القرآن الكريم)
/// مع تحميل لمرة واحدة فقط من داخل التطبيق وحفظ دائم داخل مجلد التطبيق الخاص.
class OfflineQuranAsrService {
  OfflineQuranAsrService._();

  static final OfflineQuranAsrService instance = OfflineQuranAsrService._();

  static const String _modelFolderName = 'quran_offline_asr_v1';
  static const int _sampleRate = 16000;

  /// إجمالي الحجم الفعلي: ~98.8 ميجابايت (تحميل لمرة واحدة مع تحقق SHA-256 حقيقي)
  static const List<_AsrModelFileSpec> _modelFiles = <_AsrModelFileSpec>[
    _AsrModelFileSpec(
      fileName: 'tiny-ar-quran-encoder.int8.onnx',
      url:
          'https://huggingface.co/Synthesium/quran-whisper-sherpa-onnx/resolve/main/tiny-ar-quran-encoder.int8.onnx',
      expectedBytes: 12926479,
      expectedSha256:
          '156a0ad2ce73115311cb0d3d206fa574625bbb668c59304766ee2dc6c1212720',
    ),
    _AsrModelFileSpec(
      fileName: 'tiny-ar-quran-decoder.int8.onnx',
      url:
          'https://huggingface.co/Synthesium/quran-whisper-sherpa-onnx/resolve/main/tiny-ar-quran-decoder.int8.onnx',
      expectedBytes: 89846458,
      expectedSha256:
          '5a26d9ccfd65cdc2be8972290a002616e95832add32ba3f4e03cac91f8b43dcc',
    ),
    _AsrModelFileSpec(
      fileName: 'tiny-ar-quran-tokens.txt',
      url:
          'https://huggingface.co/Synthesium/quran-whisper-sherpa-onnx/resolve/main/tiny-ar-quran-tokens.txt',
      expectedBytes: 816730,
      expectedSha256:
          'b34b360dbb493e781e479794586d661700670d65564001f23024971d1f2fa126',
    ),
  ];

  static int get totalModelBytes =>
      _modelFiles.fold<int>(0, (sum, f) => sum + f.expectedBytes);

  static double get totalModelMb => totalModelBytes / (1024 * 1024);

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

  // حالة الميكروفون والبث المستمر (جلسة واحدة مستقرة بلا إطفاء/تشغيل متكرر)
  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Uint8List>? _audioSub;
  bool _isListening = false;
  bool _isCaptureMuted = false;
  DateTime _unmuteGraceUntil = DateTime.fromMillisecondsSinceEpoch(0);
  int _inFlightDecodes = 0;
  int _nextDecodeId = 1;
  int _lastHandledFinalId = 0;
  int _sessionEpoch = 0;
  int _muteEpoch = 0;
  int? _pendingOddByte;

  // مخازن VAD التكيّفي والتدفق الصوتي (16kHz mono float32)
  static const int _preRollSamples = 4000; // 0.25 ثانية قبل بدء الكلام
  static const int _minPartialSamples = 13600; // 0.85 ثانية قبل أول تفريغ مؤقت
  static const int _maxUtteranceSamples = 120000; // 7.5 ثانية كحد أقصى لكل مقطع
  static const int _silenceFinalizeSamples = 10400; // 0.65 ثانية صمت لانتقال أسرع
  static const int _partialIntervalMs = 1150; // تحديث مؤقت أسرع كل ~1.15 ثانية
  static const double _minSpeechStartRms = 0.013;
  static const double _minSpeechKeepRms = 0.0085;

  double _noiseFloorRms = 0.006;
  final List<double> _preRollBuffer = <double>[];
  final List<double> _utteranceBuffer = <double>[];
  bool _speechActive = false;
  int _trailingSilenceSamples = 0;
  DateTime _lastPartialSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  int _lastPartialSampleCount = 0;

  void Function(String text, bool isFinal)? _onResultCb;
  void Function(String error)? _onErrorCb;

  bool get isDownloading => _isDownloading;
  bool get isListening => _isListening;
  bool get isCaptureMuted => _isCaptureMuted;
  bool get isStreamAlive => _isListening && _audioSub != null;
  bool get isEngineReady => _engineReady;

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

  /// تحميل ملفات النموذج القرآني لمرة واحدة مع حفظ ذرّي وإمكانية الإلغاء
  Future<bool> downloadModel({
    required void Function(OfflineAsrDownloadProgress progress) onProgress,
    void Function(String message)? onError,
  }) async {
    if (_isDownloading) return false;
    _isDownloading = true;
    _cancelDownloadRequested = false;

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
        req.headers['User-Agent'] = 'AzkariQuranOfflineASR/1.0';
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
            if (now.difference(lastEmit).inMilliseconds >= 120) {
              lastEmit = now;
              final int overall = completedBytes + fileReceived;
              onProgress(
                OfflineAsrDownloadProgress(
                  progress: (overall / expectedTotal).clamp(0.0, 0.99),
                  receivedBytes: math.min(overall, expectedTotal),
                  totalBytes: expectedTotal,
                  statusLabel:
                      'جاري تحميل النموذج القرآني (${i + 1}/${_modelFiles.length})...',
                ),
              );
            }
          }
          await sink.flush();
          hashSink.close();
        } finally {
          await sink.close();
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
          statusLabel: 'تم التفعيل بنجاح — يعمل الآن بدون نت ✓',
        ),
      );
      return true;
    } on _DownloadCancelledException {
      onError?.call('تم إلغاء التحميل');
      return false;
    } catch (_) {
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

  /// حذف النموذج المحمّل لتوفير مساحة الهاتف
  Future<void> deleteModel() async {
    await stopListening();
    await _disposeEngine();
    try {
      final base = await getApplicationSupportDirectory();
      final dir = Directory('${base.path}/$_modelFolderName');
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// تهيئة محرك Sherpa-ONNX داخل Isolate مستقل مرة واحدة فقط
  Future<bool> initEngine() async {
    if (_engineReady && _workerCmdPort != null) return true;
    if (_initCompleter != null) return _initCompleter!.future;

    if (!await isModelDownloaded()) return false;

    final completer = Completer<bool>();
    _initCompleter = completer;

    try {
      final dir = await _getModelDir();
      final encoderPath = '${dir.path}/${_modelFiles[0].fileName}';
      final decoderPath = '${dir.path}/${_modelFiles[1].fileName}';
      final tokensPath = '${dir.path}/${_modelFiles[2].fileName}';

      final receivePort = ReceivePort();
      _mainReceivePort = receivePort;

      _workerSub = receivePort.listen((dynamic message) {
        if (message == null || message is List) {
          // انتهاء أو خطأ غير متوقع في مسار المعالجة الخلفية
          _engineReady = false;
          _inFlightDecodes = 0;
          if (!completer.isCompleted) completer.complete(false);
          return;
        }
        if (message is! Map) return;
        final type = message['type'] as String?;
        if (type == 'ready') {
          _workerCmdPort = message['cmdPort'] as SendPort?;
          _engineReady = _workerCmdPort != null;
          if (!completer.isCompleted) completer.complete(_engineReady);
          return;
        }
        if (type == 'init_error') {
          _engineReady = false;
          if (!completer.isCompleted) completer.complete(false);
          return;
        }
        if (type == 'result') {
          if (_inFlightDecodes > 0) _inFlightDecodes--;
          if (!_isListening || _isCaptureMuted) return;
          final int id = (message['id'] as int?) ?? 0;
          final bool isFinal = message['isFinal'] == true;
          // تجاهل أي نتيجة قديمة أو وصلت من مقطع قبل كتم/تغيير الحالة
          if (id <= _lastHandledFinalId) return;
          if (!isFinal && id <= _muteEpoch) return;
          if (isFinal && id <= _muteEpoch) return;
          if (isFinal && id > _lastHandledFinalId) {
            _lastHandledFinalId = id;
          }
          final String cleaned = _sanitizeWhisperText(message['text'] as String? ?? '');
          if (cleaned.isNotEmpty || isFinal) {
            _onResultCb?.call(cleaned, isFinal);
          }
          return;
        }
        if (type == 'decode_error') {
          if (_inFlightDecodes > 0) _inFlightDecodes--;
          return;
        }
      });

      final int threads = math.max(1, math.min(2, Platform.numberOfProcessors ~/ 2));
      _workerIsolate = await Isolate.spawn<Map<String, dynamic>>(
        _asrIsolateEntry,
        <String, dynamic>{
          'replyPort': receivePort.sendPort,
          'encoder': encoderPath,
          'decoder': decoderPath,
          'tokens': tokensPath,
          'numThreads': threads,
        },
        errorsAreFatal: false,
        onError: receivePort.sendPort,
        onExit: receivePort.sendPort,
      );

      return await completer.future.timeout(
        const Duration(seconds: 25),
        onTimeout: () {
          unawaited(_disposeEngine());
          return false;
        },
      );
    } catch (_) {
      await _disposeEngine();
      if (!completer.isCompleted) completer.complete(false);
      return false;
    } finally {
      _initCompleter = null;
    }
  }

  /// بدء الاستماع المتواصل عبر الميكروفون وتحويله إلى نص عربي قرآني بدون نت
  Future<bool> startListening({
    required void Function(String text, bool isFinal) onResult,
    void Function(String error)? onError,
  }) async {
    _onResultCb = onResult;
    _onErrorCb = onError;

    final int myEpoch = ++_sessionEpoch;
    await _stopStreamOnly();

    final hasPerm = await _recorder.hasPermission();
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
      final stream = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: _sampleRate,
          numChannels: 1,
          autoGain: true,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );

      if (myEpoch != _sessionEpoch) {
        try {
          await _recorder.stop();
        } catch (_) {}
        return false;
      }

      _audioSub = stream.listen(
        (Uint8List chunk) {
          if (!_isListening || myEpoch != _sessionEpoch) return;
          _handlePcm16Chunk(chunk);
        },
        onError: (_) {
          if (!_isListening || myEpoch != _sessionEpoch) return;
          _onErrorCb?.call('توقف الميكروفون مؤقتاً — أعد المحاولة');
        },
      );
      return true;
    } catch (_) {
      _isListening = false;
      _onErrorCb?.call('تعذر فتح الميكروفون على هذا الجهاز');
      return false;
    }
  }

  /// كتم أو استئناف التقاط الصوت فورياً داخل نفس جلسة الميكروفون (دون إغلاق أو إعادة فتح!)
  /// يمنع خطأ busy ويفصل التلقين والتصحيح الصوتي عن الاستماع بسلاسة تامة.
  void setCaptureMuted(bool muted, {int unmuteGraceMs = 240}) {
    _isCaptureMuted = muted;
    _muteEpoch = _nextDecodeId - 1;
    _preRollBuffer.clear();
    _utteranceBuffer.clear();
    _speechActive = false;
    _trailingSilenceSamples = 0;
    _lastPartialSampleCount = 0;
    if (!muted) {
      _unmuteGraceUntil = DateTime.now().add(Duration(milliseconds: unmuteGraceMs));
      _lastPartialSentAt = DateTime.now();
    }
  }

  /// تحديث دوال الاستقبال عند انتقال الحالة بدون إعادة تشغيل الميكروفون
  void updateCallbacks({
    void Function(String text, bool isFinal)? onResult,
    void Function(String error)? onError,
  }) {
    if (onResult != null) _onResultCb = onResult;
    if (onError != null) _onErrorCb = onError;
  }

  void _resetAudioBuffers() {
    _preRollBuffer.clear();
    _utteranceBuffer.clear();
    _speechActive = false;
    _trailingSilenceSamples = 0;
    _pendingOddByte = null;
    _isCaptureMuted = false;
    _unmuteGraceUntil = DateTime.fromMillisecondsSinceEpoch(0);
    _inFlightDecodes = 0;
    _lastHandledFinalId = _nextDecodeId - 1;
    _muteEpoch = _nextDecodeId - 1;
    _noiseFloorRms = 0.006;
    _lastPartialSampleCount = 0;
    _lastPartialSentAt = DateTime.now();
  }

  void _handlePcm16Chunk(Uint8List rawChunk) {
    if (rawChunk.isEmpty) return;
    // بوابة الكتم الفوري أثناء التلقين أو التصحيح أو فترة ذيل الصدى القصيرة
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
    final List<double> samples = List<double>.filled(sampleCount, 0.0);

    double sumSq = 0.0;
    for (int i = 0; i < sampleCount; i++) {
      final int s16 = bd.getInt16(i * 2, Endian.little);
      final double f = s16 / 32768.0;
      samples[i] = f;
      sumSq += f * f;
    }
    final double rms = math.sqrt(sumSq / sampleCount);

    // عتبات VAD تكيّفية مع ضجيج الغرفة الخلفي لتفادي الالتقاط الكاذب والبطء
    final double startThreshold = math.max(_minSpeechStartRms, _noiseFloorRms * 2.4);
    final double keepThreshold = math.max(_minSpeechKeepRms, _noiseFloorRms * 1.65);

    if (!_speechActive) {
      // تحديث مستوى ضجيج الغرفة ببطء أثناء الصمت فقط
      if (rms < startThreshold) {
        _noiseFloorRms = (_noiseFloorRms * 0.94 + rms * 0.06).clamp(0.004, 0.025);
      }
      _preRollBuffer.addAll(samples);
      if (_preRollBuffer.length > _preRollSamples) {
        _preRollBuffer.removeRange(0, _preRollBuffer.length - _preRollSamples);
      }

      if (rms >= startThreshold) {
        _speechActive = true;
        _trailingSilenceSamples = 0;
        _utteranceBuffer
          ..clear()
          ..addAll(_preRollBuffer);
        _preRollBuffer.clear();
        _lastPartialSentAt = DateTime.now();
        _lastPartialSampleCount = 0;
      }
      return;
    }

    _utteranceBuffer.addAll(samples);
    if (rms >= keepThreshold) {
      _trailingSilenceSamples = 0;
    } else {
      _trailingSilenceSamples += sampleCount;
    }

    // 1) إنهاء المقطع تلقائياً عند وقفة طبيعية أو بلوغ الحد الأقصى للتدفق
    final bool pauseReached = _trailingSilenceSamples >= _silenceFinalizeSamples;
    final bool maxReached = _utteranceBuffer.length >= _maxUtteranceSamples;
    if (pauseReached || maxReached) {
      if (_utteranceBuffer.length >= 6400) {
        _dispatchDecode(_utteranceBuffer, isFinal: true);
      }
      _speechActive = false;
      _trailingSilenceSamples = 0;
      _utteranceBuffer.clear();
      _lastPartialSampleCount = 0;
      return;
    }

    // 2) تفريغ مؤقت سريع أثناء التلاوة لتتلوّن الكلمات لحظياً
    final now = DateTime.now();
    if (_inFlightDecodes == 0 &&
        _utteranceBuffer.length >= _minPartialSamples &&
        _utteranceBuffer.length - _lastPartialSampleCount >= 8000 &&
        now.difference(_lastPartialSentAt).inMilliseconds >= _partialIntervalMs) {
      _lastPartialSentAt = now;
      _lastPartialSampleCount = _utteranceBuffer.length;
      _dispatchDecode(_utteranceBuffer, isFinal: false);
    }
  }

  void _dispatchDecode(List<double> samples, {required bool isFinal}) {
    final cmdPort = _workerCmdPort;
    if (cmdPort == null || samples.isEmpty) return;
    if (!isFinal && _inFlightDecodes > 0) return;

    final f32 = Float32List.fromList(samples);
    final transferable = TransferableTypedData.fromList(<Uint8List>[
      Uint8List.view(f32.buffer, f32.offsetInBytes, f32.lengthInBytes),
    ]);
    _inFlightDecodes++;
    cmdPort.send(
      _IsolateDecodeRequest(
        id: _nextDecodeId++,
        isFinal: isFinal,
        pcmData: transferable,
        sampleCount: f32.length,
      ),
    );
  }

  String _sanitizeWhisperText(String raw) {
    var t = raw.trim();
    if (t.isEmpty) return '';
    // إزالة وسوم Whisper الخاصة مثل [BLANK_AUDIO] أو (موسيقى) أو <...>
    t = t.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    t = t.replaceAll(RegExp(r'\([^\)]*\)'), ' ');
    t = t.replaceAll(RegExp(r'<[^>]*>'), ' ');
    t = t.replaceAll(RegExp(r'[^\u0600-\u06FF\s]'), ' ');
    t = t.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t;
  }

  Future<void> _stopStreamOnly() async {
    _isListening = false;
    final sub = _audioSub;
    _audioSub = null;
    if (sub != null) {
      try {
        await sub.cancel();
      } catch (_) {}
    }
    try {
      if (await _recorder.isRecording()) {
        await _recorder.stop();
      }
    } catch (_) {}
    _resetAudioBuffers();
  }

  Future<void> stopListening() async {
    _sessionEpoch++;
    _onResultCb = null;
    _onErrorCb = null;
    await _stopStreamOnly();
  }

  Future<void> _disposeEngine() async {
    _engineReady = false;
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
    _mainReceivePort?.close();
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
    try {
      await _recorder.dispose();
    } catch (_) {}
  }
}

class _DownloadCancelledException implements Exception {
  const _DownloadCancelledException();
}
