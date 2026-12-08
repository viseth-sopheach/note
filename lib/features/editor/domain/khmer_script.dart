abstract final class KhmerScript {
  static bool isKhmerRune(int r) =>
      (r >= 0x1780 && r <= 0x17FF) || (r >= 0x19E0 && r <= 0x19FF);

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