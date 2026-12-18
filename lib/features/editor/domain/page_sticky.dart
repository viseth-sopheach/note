import 'dart:convert';

/// Append-only visual styles for sticky notes. Keep existing indexes stable.
enum StickyStyle {
  classic,
  lined,
  grid,
  dotted,
  folded,
  tape,
  pushpin,
  indexCard,
  torn,
}

/// A colored note attached to a page, in paper coordinates.
final class PageSticky {
  const PageSticky({
    required this.id,
    required this.text,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.colorValue,
    this.styleIndex = 0,
    this.fontSize = 18,
    this.rotation = 0,
  });

  final String id;
  final String text;
  final double x, y, width, height;
  final int colorValue, styleIndex;
  final double fontSize, rotation;

  PageSticky copyWith({
    String? text,
    double? x,
    double? y,
    double? width,
    double? height,
    int? colorValue,
    int? styleIndex,
    double? fontSize,
    double? rotation,
  }) => PageSticky(
    id: id,
    text: text ?? this.text,
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    height: height ?? this.height,
    colorValue: colorValue ?? this.colorValue,
    styleIndex: styleIndex ?? this.styleIndex,
    fontSize: fontSize ?? this.fontSize,
    rotation: rotation ?? this.rotation,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'text': text,
    'x': x,
    'y': y,
    'w': width,
    'h': height,
    'c': colorValue,
    'style': styleIndex,
    's': fontSize,
    'r': rotation,
  };

  static PageSticky? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], text = raw['text'];
    if (id is! String || text is! String) return null;
    double? n(Object? v) => v is num && v.isFinite ? v.toDouble() : null;
    final x = n(raw['x']), y = n(raw['y']), w = n(raw['w']), h = n(raw['h']);
    if (x == null || y == null || w == null || h == null || w <= 0 || h <= 0) {
      return null;
    }
    final size = n(raw['s']), rotation = n(raw['r']);
    final style = raw['style'];
    return PageSticky(
      id: id,
      text: text,
      x: x,
      y: y,
      width: w,
      height: h,
      colorValue: raw['c'] is int ? raw['c'] as int : 0xFFFFF3A6,
      styleIndex:
          style is int && style >= 0 && style < StickyStyle.values.length
          ? style
          : 0,
      fontSize: size != null && size > 0 ? size : 18,
      rotation: rotation ?? 0,
    );
  }

  static String encodeList(List<PageSticky> values) =>
      jsonEncode([for (final v in values) v.toJson()]);
  static List<PageSticky> decodeList(String? raw) {
    if (raw == null || raw.isEmpty) return const [];
    try {
      final data = jsonDecode(raw);
      if (data is! List) return const [];
      return [for (final e in data) ?tryFromJson(e)];
    } on FormatException {
      return const [];
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PageSticky &&
      other.id == id &&
      other.text == text &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height &&
      other.colorValue == colorValue &&
      other.styleIndex == styleIndex &&
      other.fontSize == fontSize &&
      other.rotation == rotation;
  @override
  int get hashCode => Object.hash(
    id,
    text,
    x,
    y,
    width,
    height,
    colorValue,
    styleIndex,
    fontSize,
    rotation,
  );
}
