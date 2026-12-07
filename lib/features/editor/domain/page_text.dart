import 'dart:convert';

import 'stroke.dart';
import 'stroke_codec.dart';

/// One text box on a page. Coordinates are paper units (A4 at 96 dpi),
/// relative to the paper's top-left corner.
final class PageText {
  const PageText({
    required this.id,
    required this.text,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.colorValue,
    this.fontSize = 20,
    this.align = 0,
    this.handwriting = false,
    this.sticky = false,
    this.stickyColorValue = 0xFFFFF3A6,
    this.stickyInkWidth = 0,
    this.stickyInkHeight = 0,
    this.stickyStrokes = const [],
  });

  final String id;
  final String text;
  final double x;
  final double y;
  final double width;
  final double height;
  final int colorValue;
  final double fontSize;

  /// 0 left, 1 center, 2 right.
  final int align;

  /// Drawn with the handwriting fonts (Auto Alphabet Pen result).
  final bool handwriting;

  /// Render this text box as an editable paper note.
  final bool sticky;
  final int stickyColorValue;
  final double stickyInkWidth;
  final double stickyInkHeight;
  final List<Stroke> stickyStrokes;

  PageText copyWith({
    String? text,
    double? x,
    double? y,
    double? width,
    double? height,
    double? fontSize,
    int? colorValue,
    int? align,
    bool? handwriting,
    bool? sticky,
    int? stickyColorValue,
    double? stickyInkWidth,
    double? stickyInkHeight,
    List<Stroke>? stickyStrokes,
  }) => PageText(
    id: id,
    text: text ?? this.text,
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    height: height ?? this.height,
    colorValue: colorValue ?? this.colorValue,
    fontSize: fontSize ?? this.fontSize,
    align: align ?? this.align,
    handwriting: handwriting ?? this.handwriting,
    sticky: sticky ?? this.sticky,
    stickyColorValue: stickyColorValue ?? this.stickyColorValue,
    stickyInkWidth: stickyInkWidth ?? this.stickyInkWidth,
    stickyInkHeight: stickyInkHeight ?? this.stickyInkHeight,
    stickyStrokes: stickyStrokes ?? this.stickyStrokes,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'text': text,
    'x': x,
    'y': y,
    'w': width,
    'h': height,
    'c': colorValue,
    's': fontSize,
    'a': align,
    if (handwriting) 'hw': true,
    if (sticky) 'sticky': true,
    if (sticky) 'stickyColor': stickyColorValue,
    if (sticky && stickyInkWidth > 0 && stickyInkHeight > 0) ...{
      'inkWidth': stickyInkWidth,
      'inkHeight': stickyInkHeight,
      'ink': base64Encode(StrokeCodec.encode(stickyStrokes)),
    },
  };

  /// Returns null for malformed entries instead of throwing.
  static PageText? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final text = raw['text'];
    if (id is! String || text is! String) return null;

    double? number(Object? v) => v is num && v.isFinite ? v.toDouble() : null;
    final x = number(raw['x']);
    final y = number(raw['y']);
    final w = number(raw['w']);
    final h = number(raw['h']);
    if (x == null || y == null || w == null || h == null) return null;
    if (w <= 0 || h <= 0) return null;
    final c = raw['c'];
    final s = number(raw['s']);
    final a = raw['a'];
    final sticky = raw['sticky'] == true;
    final inkWidth = number(raw['inkWidth']);
    final inkHeight = number(raw['inkHeight']);
    var strokes = const <Stroke>[];
    final encodedInk = raw['ink'];
    if (sticky && encodedInk is String && encodedInk.isNotEmpty) {
      try {
        strokes = StrokeCodec.decode(base64Decode(encodedInk));
      } on FormatException {
        strokes = const [];
      }
    }
    return PageText(
      id: id,
      text: text,
      x: x,
      y: y,
      width: w,
      height: h,
      colorValue: c is int ? c : 0xFF1B1B1F,
      fontSize: s != null && s > 0 ? s : 20,
      align: a is int && a >= 0 && a <= 2 ? a : 0,
      handwriting: raw['hw'] == true,
      sticky: sticky,
      stickyColorValue: raw['stickyColor'] is int
          ? raw['stickyColor'] as int
          : 0xFFFFF3A6,
      stickyInkWidth: sticky
          ? inkWidth != null && inkWidth > 0
                ? inkWidth
                : w
          : 0,
      stickyInkHeight: sticky
          ? inkHeight != null && inkHeight > 0
                ? inkHeight
                : h
          : 0,
      stickyStrokes: strokes,
    );
  }

  static String encodeList(List<PageText> texts) =>
      jsonEncode([for (final t in texts) t.toJson()]);

  static List<PageText> decodeList(String? raw) {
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
      other is PageText &&
      other.id == id &&
      other.text == text &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height &&
      other.colorValue == colorValue &&
      other.fontSize == fontSize &&
      other.align == align &&
      other.handwriting == handwriting &&
      other.sticky == sticky &&
      other.stickyColorValue == stickyColorValue &&
      other.stickyInkWidth == stickyInkWidth &&
      other.stickyInkHeight == stickyInkHeight &&
      _strokesEqual(other.stickyStrokes, stickyStrokes);

  @override
  int get hashCode => Object.hash(
    id,
    text,
    x,
    y,
    width,
    height,
    colorValue,
    fontSize,
    align,
    handwriting,
    sticky,
    stickyColorValue,
    stickyInkWidth,
    stickyInkHeight,
    Object.hashAll(stickyStrokes),
  );

  static bool _strokesEqual(List<Stroke> a, List<Stroke> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
