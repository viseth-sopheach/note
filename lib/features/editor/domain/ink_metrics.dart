import 'dart:math' as math;

import 'khmer_script.dart';

typedef GlyphExtent = ({double above, double below});

/// Rough glyph proportions of the handwriting fonts, in em. They only turn
/// ink size into a font size. Tune on a device if sizes look off.
abstract final class InkMetrics {
  static const double xHeight = 0.42;
  static const double capHeight = 0.66;
  static const double descender = 0.24;
  static const double khmerBody = 0.62;
  static const double khmerAbove = 0.30;
  static const double khmerBelow = 0.38;

  static const String _tall = 'bdfhklt';
  static const String _deep = 'gjpqy';
  static const Set<int> _belowVowels = {0x17BB, 0x17BC, 0x17BD};
  static const Set<int> _aboveMarks = {
    0x17B7, 0x17B8, 0x17B9, 0x17BA, 0x17BE, 0x17BF, 0x17C6, 0x17C9,
    0x17CA, 0x17CB, 0x17CD, 0x17CE, 0x17CF, 0x17D0,
  };

  /// Height above and below the baseline that [text] occupies, in em.
  static GlyphExtent extent(String text) {
    var above = 0.0, below = 0.0;
    var afterCoeng = false;
    for (final r in text.runes) {
      if (KhmerScript.isKhmerRune(r)) {
        if (afterCoeng) {
          below = math.max(below, khmerBelow);
          afterCoeng = false;
          continue;
        }
        switch (KhmerScript.classify(r)) {
          case KhmerClass.coeng:
            afterCoeng = true;
          case KhmerClass.consonant:
          case KhmerClass.independentVowel:
          case KhmerClass.digit:
            above = math.max(above, khmerBody);
          default:
            if (_aboveMarks.contains(r)) {
              above = math.max(above, khmerBody + khmerAbove);
            }
            if (_belowVowels.contains(r)) {
              below = math.max(below, khmerBelow * 0.8);
            }
        }
        continue;
      }
      afterCoeng = false;
      final upper = r >= 0x41 && r <= 0x5A;
      final digit = r >= 0x30 && r <= 0x39;
      final lower = r >= 0x61 && r <= 0x7A;
      final ch = String.fromCharCode(r);
      if (upper || digit || _tall.contains(ch)) {
        above = math.max(above, capHeight);
      } else if (lower) {
        above = math.max(above, xHeight);
        if (_deep.contains(ch)) below = math.max(below, descender);
      }
    }
    if (above == 0) above = xHeight;
    return (above: above, below: below);
  }
}