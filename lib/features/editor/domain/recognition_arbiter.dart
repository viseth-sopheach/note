import 'handwriting_language.dart';
import 'handwriting_recognizer.dart';
import 'khmer_normalizer.dart';
import 'khmer_script.dart';

/// All tunables in one place. Adjust with real handwriting samples.
abstract final class RecognitionPolicy {
  /// Below this the ink is kept as handwriting.
  static const double minConfidence = 0.35;

  /// Below this a mixed group is split into word columns and retried.
  static const double splitBelow = 0.55;

  /// Between minConfidence and this, the row neighbours are consulted.
  static const double contextBelow = 0.7;

  static const double priorWeight = 0.3;
  static const double switchMargin = 0.05;
}

abstract final class RecognitionArbiter {
  /// First candidate that is valid for [language], with a confidence from the
  /// gap to the next valid candidate. Candidates are best first.
  static ({String text, double confidence})? pick(
    List<({String text, double score})> candidates,
    HandwritingLanguage language,
  ) {
    final khmer = language == HandwritingLanguage.khmer;
    final texts = [
      for (final c in candidates)
        khmer ? KhmerNormalizer.normalize(c.text) : c.text,
    ];
    bool valid(String t) => khmer
        ? KhmerScript.isMostlyKhmer(t) && KhmerScript.isWellFormed(t)
        : LatinScript.isPlausible(t);

    final passing = <int>[
      for (var i = 0; i < texts.length; i++)
        if (valid(texts[i])) i,
    ];
    if (passing.isEmpty) return null;

    final first = passing.first;
    var confidence = 0.6;
    if (passing.length > 1) {
      final a = candidates[first].score;
      final b = candidates[passing[1]].score;
      if (a.isFinite && b.isFinite) {
        final rel = (b - a).abs() / (a.abs() + b.abs() + 1e-6);
        confidence = (0.4 + 1.2 * rel).clamp(0.0, 1.0).toDouble();
      }
    }
    if (first > 0) confidence *= 0.8;
    return (text: texts[first], confidence: confidence);
  }

  /// Latin wins ties, so English is never turned into Khmer by accident.
  static RecognizedText? choose({
    RecognizedText? latin,
    RecognizedText? khmer,
    double khmerPrior = 0.5,
  }) {
    if (latin == null) return khmer;
    if (khmer == null) return latin;
    final adj = (khmerPrior - 0.5) * 2 * RecognitionPolicy.priorWeight;
    final khmerWins =
        khmer.confidence + adj >
        latin.confidence - adj + RecognitionPolicy.switchMargin;
    return khmerWins ? khmer : latin;
  }
}