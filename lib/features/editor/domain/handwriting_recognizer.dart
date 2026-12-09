import 'handwriting_language.dart';
import 'stroke.dart';

final class RecognizedText {
  const RecognizedText(this.text, this.language, {this.confidence = 1.0});

  final String text;
  final HandwritingLanguage language;

  /// 0..1. Below RecognitionPolicy.minConfidence the ink is kept.
  final double confidence;
}

abstract interface class HandwritingRecognizer {
  bool get isSupported;

  /// Returns null when nothing was recognized. Throws when the engine or
  /// its language model is unavailable.
  Future<RecognizedText?> recognize(
    List<Stroke> strokes, {
    required HandwritingLanguage language,
    void Function(String message)? onStatus,
  });

  Future<void> dispose();
}

/// Used on platforms without an on-device engine (Windows).
final class UnsupportedHandwritingRecognizer implements HandwritingRecognizer {
  const UnsupportedHandwritingRecognizer();

  @override
  bool get isSupported => false;

  @override
  Future<RecognizedText?> recognize(
    List<Stroke> strokes, {
    required HandwritingLanguage language,
    void Function(String message)? onStatus,
  }) async => null;

  @override
  Future<void> dispose() async {}
}

/// A language model is missing, still downloading or failed to download.
final class HandwritingModelException implements Exception {
  const HandwritingModelException(this.language, this.message);

  final HandwritingLanguage language;
  final String message;

  @override
  String toString() => 'HandwritingModelException: $message';
}
