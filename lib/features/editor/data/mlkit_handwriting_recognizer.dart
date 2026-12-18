import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;

import 'package:google_mlkit_digital_ink_recognition/google_mlkit_digital_ink_recognition.dart'
    as ink;

import '../domain/handwriting_language.dart';
import '../domain/handwriting_recognizer.dart';
import '../domain/ink_normalizer.dart';
import '../domain/khmer_normalizer.dart';
import '../domain/latin_disambiguator.dart';
import '../domain/recognition_arbiter.dart';
import '../domain/script_prior.dart';
import '../domain/stroke.dart';

/// On-device recognition (Android and iOS). Each language model is
/// downloaded once, so the first conversion needs internet.
/// Recognition calls run one at a time; downloads are shared across pages.
class MlKitHandwritingRecognizer implements HandwritingRecognizer {
  static const String _english = 'en-US';
  static const String _khmer = 'km';
  static const int _cacheSize = 32;

  final ink.DigitalInkRecognizerModelManager _models =
      ink.DigitalInkRecognizerModelManager();
  final Map<String, ink.DigitalInkRecognizer> _engines = {};
  final Set<String> _ready = {};
  final Map<String, Future<bool>> _downloads = {};
  final LinkedHashMap<int, RecognizedText?> _cache =
      LinkedHashMap<int, RecognizedText?>();
  Future<void> _lock = Future<void>.value();

  @override
  bool get isSupported => true;

  Future<T> _exclusive<T>(Future<T> Function() body) {
    final done = Completer<void>();
    final prev = _lock;
    _lock = done.future;
    return prev.then((_) => body()).whenComplete(done.complete);
  }

  static int _key(List<Stroke> strokes, HandwritingLanguage language) {
    var h = language.index;
    for (final s in strokes) {
      h = Object.hash(h, s.points.length);
      for (final p in s.points) {
        h = Object.hash(h, p.x.round(), p.y.round());
      }
    }
    return h;
  }

  @override
  Future<RecognizedText?> recognize(
    List<Stroke> strokes, {
    required HandwritingLanguage language,
    void Function(String message)? onStatus,
  }) => _exclusive(() async {
    final key = _key(strokes, language);
    if (_cache.containsKey(key)) return _cache[key];
    final result = await _recognize(strokes, language, onStatus);
    _cache[key] = result;
    if (_cache.length > _cacheSize) _cache.remove(_cache.keys.first);
    return result;
  });

  Future<RecognizedText?> _recognize(
    List<Stroke> strokes,
    HandwritingLanguage language,
    void Function(String message)? onStatus,
  ) async {
    final data = _toInk(strokes);
    final pointCount = data.strokes.fold<int>(0, (n, s) => n + s.points.length);
    if (pointCount < 2) return null;

    switch (language) {
      case HandwritingLanguage.english:
        return _run(
          _english,
          HandwritingLanguage.english,
          data,
          strokes,
          onStatus,
        );
      case HandwritingLanguage.khmer:
        return _run(
          _khmer,
          HandwritingLanguage.khmer,
          data,
          strokes,
          onStatus,
        );
      case HandwritingLanguage.auto:
        return _recognizeAuto(data, strokes, onStatus);
    }
  }

  Future<RecognizedText?> _recognizeAuto(
    ink.Ink data,
    List<Stroke> strokes,
    void Function(String)? onStatus,
  ) async {
    const models = [
      (_english, HandwritingLanguage.english),
      (_khmer, HandwritingLanguage.khmer),
    ];

    final ready = <(String, HandwritingLanguage)>[];
    for (final m in models) {
      if (await _isDownloaded(m.$1)) {
        ready.add(m);
      } else {
        unawaited(_ensureModel(m.$1, onStatus));
      }
    }

    RecognizedText? latin, khmer;
    var ok = 0;
    HandwritingModelException? modelError;
    for (final (code, lang) in ready.isEmpty ? models : ready) {
      try {
        final r = await _run(code, lang, data, strokes, onStatus);
        ok++;
        if (r == null) continue;
        if (lang == HandwritingLanguage.khmer) {
          khmer = r;
        } else {
          latin = r;
        }
      } on HandwritingModelException catch (e) {
        modelError ??= e;
      } catch (_) {}
    }
    if (ok == 0) {
      throw modelError ??
          StateError('No handwriting language model is available.');
    }
    return RecognitionArbiter.choose(
      latin: latin,
      khmer: khmer,
      khmerPrior: ScriptPrior.khmerLikelihood(strokes),
    );
  }

  Future<RecognizedText?> _run(
    String code,
    HandwritingLanguage lang,
    ink.Ink data,
    List<Stroke> strokes,
    void Function(String message)? onStatus,
  ) async {
    if (!await _ensureModel(code, onStatus)) {
      final name = lang == HandwritingLanguage.khmer ? 'Khmer' : 'English';
      throw HandwritingModelException(
        lang,
        'The $name handwriting model is not ready. '
        'Connect to the internet once so it can download, then try again.',
      );
    }
    final engine = _engines.putIfAbsent(
      code,
      () => ink.DigitalInkRecognizer(languageCode: code),
    );
    try {
      final candidates = await engine
          .recognize(data)
          .timeout(const Duration(seconds: 20));
      if (candidates.isEmpty) return null;
      var ranked = [
        for (final c in candidates) (text: c.text, score: c.score),
      ];
      if (lang != HandwritingLanguage.khmer) {
        ranked = LatinDisambiguator.rerank(ranked, strokes);
      }
      final picked = RecognitionArbiter.pick(ranked, lang);
      if (picked == null) return null;
      var confidence = picked.confidence;
      if (lang == HandwritingLanguage.khmer) {
        confidence *= KhmerStructure.agreement(picked.text, strokes.length);
      }
      return RecognizedText(picked.text, lang, confidence: confidence);
    } catch (_) {
      _engines.remove(code);
      try {
        await engine.close();
      } catch (_) {}
      rethrow;
    }
  }

  Future<bool> _isDownloaded(String code) async {
    if (_ready.contains(code)) return true;
    try {
      final ok = await _models
          .isModelDownloaded(code)
          .timeout(const Duration(seconds: 10));
      if (ok) _ready.add(code);
      return ok;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _ensureModel(String code, [void Function(String)? onStatus]) {
    if (_ready.contains(code)) return Future<bool>.value(true);
    return _downloads.putIfAbsent(
      code,
      () =>
          _download(code, onStatus).whenComplete(() => _downloads.remove(code)),
    );
  }

  Future<bool> _download(String code, void Function(String)? onStatus) async {
    try {
      if (!await _isDownloaded(code)) {
        onStatus?.call(
          'Downloading the ${_modelName(code)} handwriting model (~20 MB). '
          'Keep the device connected to the internet.',
        );
        final ok = await _models
            .downloadModel(code, isWifiRequired: false)
            .timeout(const Duration(minutes: 5));
        if (!ok) {
          onStatus?.call(
            _downloadFailureMessage(StateError('Download failed.'), code),
          );
          return false;
        }
      }
      _ready.add(code);
      onStatus?.call('Handwriting model ready.');
      return true;
    } catch (error) {
      developer.log('Model download failed', name: 'editor', error: error);
      onStatus?.call(_downloadFailureMessage(error, code));
      return false;
    }
  }

  String _downloadFailureMessage(Object error, String code) {
    if (error is TimeoutException) {
      return 'The ${_modelName(code)} handwriting model download timed out. '
          'Check internet access, or select English or Khmer in Settings > '
          'Note-taking & Paper to download only one model.';
    }
    if (error.toString().contains('download_in_progress')) {
      return 'The handwriting model is still downloading. Keep internet access '
          'available; it will be checked again on the next stroke.';
    }
    return 'Handwriting model download failed. Check your internet connection, '
        'then write again to retry. You can select English or Khmer in Settings '
        '> Note-taking & Paper to download only one model.';
  }

  String _modelName(String code) => code == _khmer ? 'Khmer' : 'English';

  ink.Ink _toInk(List<Stroke> strokes) {
    final data = ink.Ink();
    for (final points in InkNormalizer.normalize(strokes)) {
      final out = ink.Stroke();
      for (final p in points) {
        out.points.add(ink.StrokePoint(x: p.x, y: p.y, t: p.t));
      }
      data.strokes.add(out);
    }
    return data;
  }

  @override
  Future<void> dispose() async {
    await _exclusive(() async {
      for (final e in _engines.values) {
        try {
          await e.close();
        } catch (_) {}
      }
      _engines.clear();
      _cache.clear();
    });
  }
}