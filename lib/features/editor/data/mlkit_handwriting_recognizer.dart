import 'dart:async';
import 'dart:developer' as developer;

import 'package:google_mlkit_digital_ink_recognition/google_mlkit_digital_ink_recognition.dart'
    as ink;

import '../domain/handwriting_language.dart';
import '../domain/handwriting_recognizer.dart';
import '../domain/ink_normalizer.dart';
import '../domain/khmer_script.dart';
import '../domain/stroke.dart';

class _Scored {
  const _Scored(this.value, this.score);

  final RecognizedText value;
  final double score;
}

/// On-device recognition (Android and iOS). Each language model is
/// downloaded once, so the first conversion needs internet.
/// Recognition calls run one at a time (shared by every page); model
/// downloads are shared and de-duplicated across pages.
class MlKitHandwritingRecognizer implements HandwritingRecognizer {
  static const String _english = 'en-US';
  static const String _khmer = 'km';

  final ink.DigitalInkRecognizerModelManager _models =
      ink.DigitalInkRecognizerModelManager();
  final Map<String, ink.DigitalInkRecognizer> _engines = {};
  final Set<String> _ready = {};
  final Map<String, Future<bool>> _downloads = {};
  Future<void> _lock = Future<void>.value();

  @override
  bool get isSupported => true;

  Future<T> _exclusive<T>(Future<T> Function() body) {
    final done = Completer<void>();
    final prev = _lock;
    _lock = done.future;
    return prev.then((_) => body()).whenComplete(done.complete);
  }

  @override
  Future<RecognizedText?> recognize(
    List<Stroke> strokes, {
    required HandwritingLanguage language,
    void Function(String message)? onStatus,
  }) => _exclusive(() => _recognize(strokes, language, onStatus));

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
        return (await _run(
          _english,
          HandwritingLanguage.english,
          data,
          onStatus,
        ))?.value;
      case HandwritingLanguage.khmer:
        return (await _run(
          _khmer,
          HandwritingLanguage.khmer,
          data,
          onStatus,
        ))?.value;
      case HandwritingLanguage.auto:
        return _recognizeAuto(data, onStatus);
    }
  }

  Future<RecognizedText?> _recognizeAuto(
    ink.Ink data,
    void Function(String)? onStatus,
  ) async {
    const models = [
      (_english, HandwritingLanguage.english),
      (_khmer, HandwritingLanguage.khmer),
    ];

    // Never wait for a download when another model is already usable;
    // fetch the missing one in the background instead.
    final ready = <(String, HandwritingLanguage)>[];
    for (final m in models) {
      if (await _isDownloaded(m.$1)) {
        ready.add(m);
      } else {
        unawaited(_ensureModel(m.$1, onStatus));
      }
    }

    _Scored? best;
    var tiedAcrossScripts = false;
    var ok = 0;
    HandwritingModelException? modelError;
    for (final (code, lang) in ready.isEmpty ? models : ready) {
      try {
        final r = await _run(code, lang, data, onStatus);
        ok++;
        if (r == null) continue;
        // ML Kit ranks candidates by ascending score. Do not give Khmer a
        // blanket preference: that made Latin loops and bowls become Khmer
        // whenever the Khmer model returned any plausible text.
        if (best == null || r.score < best.score) {
          best = r;
          tiedAcrossScripts = false;
        } else if (r.score == best.score &&
            KhmerScript.isMostlyKhmer(r.value.text) !=
                KhmerScript.isMostlyKhmer(best.value.text)) {
          tiedAcrossScripts = true;
        }
      } on HandwritingModelException catch (e) {
        modelError ??= e;
      } catch (_) {}
    }
    if (ok == 0) {
      throw modelError ??
          StateError('No handwriting language model is available.');
    }
    // Equal-scoring candidates from different scripts do not provide enough
    // evidence for a destructive ink-to-text conversion.
    return tiedAcrossScripts ? null : best?.value;
  }

  Future<_Scored?> _run(
    String code,
    HandwritingLanguage lang,
    ink.Ink data,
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

      if (lang == HandwritingLanguage.khmer) {
        // Never accept Latin output from the Khmer pipeline.
        for (final c in candidates) {
          if (KhmerScript.isMostlyKhmer(c.text)) {
            return _Scored(RecognizedText(c.text, lang), c.score);
          }
        }
        return null;
      }
      final best = candidates.first;
      return _Scored(RecognizedText(best.text, lang), best.score);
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

  /// Concurrent callers wait for the same download; later strokes retry a
  /// failed download immediately.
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
    });
  }
}
