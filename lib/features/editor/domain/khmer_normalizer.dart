import 'khmer_script.dart';

/// Canonical Khmer syllable order: base, subscripts, shifter, vowel, signs.
abstract final class KhmerNormalizer {
  static const Set<int> _ignorable = {0x200B, 0x200C, 0x200D, 0xFEFF};

  static bool _isBase(KhmerClass c) =>
      c == KhmerClass.consonant ||
      c == KhmerClass.independentVowel ||
      c == KhmerClass.digit;

  static int _rank(int r) => switch (KhmerScript.classify(r)) {
    KhmerClass.shifter => 0,
    KhmerClass.dependentVowel => 1,
    _ => 2,
  };

  static String normalize(String input) {
    final runes = [
      for (final r in input.runes)
        if (!_ignorable.contains(r)) r,
    ];
    final out = <int>[];
    var i = 0;
    while (i < runes.length) {
      final r = runes[i];
      if (!KhmerScript.isKhmerRune(r) || !_isBase(KhmerScript.classify(r))) {
        out.add(r);
        i++;
        continue;
      }
      out.add(r);
      i++;
      final subs = <int>[];
      final marks = <int>[];
      while (i < runes.length) {
        final c = KhmerScript.classify(runes[i]);
        if (c == KhmerClass.coeng &&
            marks.isEmpty &&
            i + 1 < runes.length &&
            KhmerScript.classify(runes[i + 1]) == KhmerClass.consonant) {
          subs
            ..add(runes[i])
            ..add(runes[i + 1]);
          i += 2;
        } else if (c == KhmerClass.dependentVowel ||
            c == KhmerClass.sign ||
            c == KhmerClass.shifter) {
          if (marks.isEmpty || marks.last != runes[i]) marks.add(runes[i]);
          i++;
        } else {
          break;
        }
      }
      final order = List<int>.generate(marks.length, (k) => k)
        ..sort((a, b) {
          final byRank = _rank(marks[a]).compareTo(_rank(marks[b]));
          return byRank != 0 ? byRank : a.compareTo(b);
        });
      out
        ..addAll(subs)
        ..addAll([for (final k in order) marks[k]]);
    }
    return String.fromCharCodes(out);
  }

  /// Visible characters (a base with its subscripts and marks counts once).
  static int clusterCount(String s) {
    var n = 0;
    var prev = 0;
    for (final r in s.runes) {
      if (r == 0x20 || r == 0x0A || r == 0x200B) {
        prev = r;
        continue;
      }
      final c = KhmerScript.isKhmerRune(r)
          ? KhmerScript.classify(r)
          : KhmerClass.other;
      final base = _isBase(c) || c == KhmerClass.other;
      final afterCoeng =
          KhmerScript.isKhmerRune(prev) &&
          KhmerScript.classify(prev) == KhmerClass.coeng;
      if (base && !afterCoeng) n++;
      prev = r;
    }
    return n;
  }
}

abstract final class KhmerStructure {
  /// 0..1 multiplier: does the stroke count fit the number of characters?
  static double agreement(String text, int strokeCount) {
    final c = KhmerNormalizer.clusterCount(text);
    if (c == 0 || strokeCount == 0) return 1.0;
    if (c > strokeCount * 1.5) return 0.6;
    if (strokeCount > c * 8) return 0.7;
    return 1.0;
  }
}