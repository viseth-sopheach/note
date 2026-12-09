import 'package:flutter/material.dart';

/// Semantic colors of the library / favorites / sidebar screens.
@immutable
class HomePalette extends ThemeExtension<HomePalette> {
  const HomePalette({
    required this.bg,
    required this.text,
    required this.muted,
    required this.accent,
    required this.accent2,
    required this.orbOne,
    required this.orbTwo,
    required this.orbThree,
    required this.badgeFill,
  });

  final Color bg;
  final Color text;
  final Color muted;
  final Color accent;
  final Color accent2;
  final Color orbOne;
  final Color orbTwo;
  final Color orbThree;
  final Color badgeFill;

  static const HomePalette dark = HomePalette(
    bg: Color(0xFF0B0D17),
    text: Color(0xFFFFFFFF),
    muted: Color(0xFF9AA0B4),
    accent: Color(0xFF7C6CFF),
    accent2: Color(0xFF3FA9F5),
    orbOne: Color(0x597C6CFF),
    orbTwo: Color(0x403FA9F5),
    orbThree: Color(0x24E05CC8),
    badgeFill: Color(0x14FFFFFF),
  );

  static const HomePalette light = HomePalette(
    bg: Color(0xFFF2F3F8),
    text: Color(0xFF11131C),
    muted: Color(0xFF5F6578),
    accent: Color(0xFF7C6CFF),
    accent2: Color(0xFF3FA9F5),
    orbOne: Color(0x387C6CFF),
    orbTwo: Color(0x2E3FA9F5),
    orbThree: Color(0x1AE05CC8),
    badgeFill: Color(0x14000000),
  );

  @override
  HomePalette copyWith({
    Color? bg,
    Color? text,
    Color? muted,
    Color? accent,
    Color? accent2,
    Color? orbOne,
    Color? orbTwo,
    Color? orbThree,
    Color? badgeFill,
  }) => HomePalette(
    bg: bg ?? this.bg,
    text: text ?? this.text,
    muted: muted ?? this.muted,
    accent: accent ?? this.accent,
    accent2: accent2 ?? this.accent2,
    orbOne: orbOne ?? this.orbOne,
    orbTwo: orbTwo ?? this.orbTwo,
    orbThree: orbThree ?? this.orbThree,
    badgeFill: badgeFill ?? this.badgeFill,
  );

  @override
  HomePalette lerp(ThemeExtension<HomePalette>? other, double t) {
    if (other is! HomePalette) return this;
    return HomePalette(
      bg: Color.lerp(bg, other.bg, t)!,
      text: Color.lerp(text, other.text, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accent2: Color.lerp(accent2, other.accent2, t)!,
      orbOne: Color.lerp(orbOne, other.orbOne, t)!,
      orbTwo: Color.lerp(orbTwo, other.orbTwo, t)!,
      orbThree: Color.lerp(orbThree, other.orbThree, t)!,
      badgeFill: Color.lerp(badgeFill, other.badgeFill, t)!,
    );
  }
}

extension HomePaletteContext on BuildContext {
  HomePalette get home {
    final theme = Theme.of(this);
    return theme.extension<HomePalette>() ??
        (theme.brightness == Brightness.dark
            ? HomePalette.dark
            : HomePalette.light);
  }
}
