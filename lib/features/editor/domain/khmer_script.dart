enum KhmerClass {
  consonant,
  independentVowel,
  dependentVowel,
  shifter,
  sign,
  coeng,
  digit,
  other,
}

abstract final class KhmerScript {
  static const Set<int> _deprecated = {0x17A3, 0x17A4, 0x17B4, 0x17B5, 0x17D8};

  static bool isKhmerRune(int r) =>
      (r >= 0x1780 && r <= 0x17FF) || (r >= 0x19E0 && r <= 0x19FF);

  static KhmerClass classify(int r) {
    if (r >= 0x1780 && r <= 0x17A2) return KhmerClass.consonant;
    if (r >= 0x17A3 && r <= 0x17B3) return KhmerClass.independentVowel;
    if (r >= 0x17B4 && r <= 0x17C5) return KhmerClass.dependentVowel;
    if (r == 0x17D2) return KhmerClass.coeng;
    if (r == 0x17C9 || r == 0x17CA) return KhmerClass.shifter;
    if ((r >= 0x17C6 && r <= 0x17D1) || r == 0x17D3 || r == 0x17DD) {
      return KhmerClass.sign;
    }
    if (r >= 0x17E0 && r <= 0x17E9) return KhmerClass.digit;
    return KhmerClass.other;
  }

  /// Rejects structurally impossible Khmer: bad coeng, marks without a base,
  /// two dependent vowels or two shifters in one syllable, deprecated codes.
  static bool isWellFormed(String s) {
    final runes = s.runes.toList();
    var prev = KhmerClass.other;
    var vowels = 0, shifters = 0;
    for (var i = 0; i < runes.length; i++) {
      final r = runes[i];
      if (!isKhmerRune(r)) {
        prev = KhmerClass.other;
        continue;
      }
      if (_deprecated.contains(r)) return false;
      final c = classify(r);
      final noBase =
          prev == KhmerClass.other ||
          prev == KhmerClass.coeng ||
          prev == KhmerClass.digit;
      switch (c) {
        case KhmerClass.coeng:
          final next = i + 1 < runes.length ? classify(runes[i + 1]) : null;
          if (prev != KhmerClass.consonant || next != KhmerClass.consonant) {
            return false;
          }
        case KhmerClass.dependentVowel:
          if (noBase || ++vowels > 1) return false;
        case KhmerClass.shifter:
          if (noBase || ++shifters > 1) return false;
        case KhmerClass.sign:
          if (noBase) return false;
        case KhmerClass.consonant:
        case KhmerClass.independentVowel:
        case KhmerClass.digit:
          vowels = 0;
          shifters = 0;
        case KhmerClass.other:
          break;
      }
      prev = c;
    }
    return true;
  }

  /// Share of non-space characters that are Khmer (0..1).
  static double ratio(String s) {
    var khmer = 0, total = 0;
    for (final r in s.runes) {
      if (r == 0x20 || r == 0x0A || r == 0x200B) continue;
      total++;
      if (isKhmerRune(r)) khmer++;
    }
    return total == 0 ? 0 : khmer / total;
  }

  static bool isMostlyKhmer(String s) => ratio(s) >= 0.6;
}

abstract final class LatinScript {
  static final RegExp _re = RegExp(r'^[\u0020-\u007E\u00A0-\u024F]+$');

  static bool isPlausible(String s) => s.trim().isNotEmpty && _re.hasMatch(s);
}