import 'dart:convert';

import 'stroke.dart';
import 'stroke_codec.dart';

/// One image placed on a page. Coordinates are in paper units (A4 at 96 dpi),
/// relative to the paper's top-left corner.
final class PageImage {
  const PageImage({
    required this.id,
    required this.path,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    this.inkWidth = 0,
    this.inkHeight = 0,
    this.strokes = const [],
    this.stickyColorValue = 0,
  });

  final String id;

  /// Absolute path of the stored image file.
  final String path;
  final double x;
  final double y;
  final double width;
  final double height;
  final double inkWidth;
  final double inkHeight;
  final List<Stroke> strokes;

  /// ARGB color of a sticky note. 0 = normal image (path is used).
  final int stickyColorValue;
  bool get isSticky => stickyColorValue != 0;

  double get aspect => width / height;

  PageImage copyWith({
    double? x,
    double? y,
    double? width,
    double? height,
    double? inkWidth,
    double? inkHeight,
    List<Stroke>? strokes,
    int? stickyColorValue,
  }) => PageImage(
    id: id,
    path: path,
    x: x ?? this.x,
    y: y ?? this.y,
    width: width ?? this.width,
    height: height ?? this.height,
    inkWidth: inkWidth ?? this.inkWidth,
    inkHeight: inkHeight ?? this.inkHeight,
    strokes: strokes ?? this.strokes,
    stickyColorValue: stickyColorValue ?? this.stickyColorValue,
  );

  Map<String, Object> toJson() => {
    'id': id,
    'path': path,
    'x': x,
    'y': y,
    'w': width,
    'h': height,
    if (stickyColorValue != 0) 'sticky': stickyColorValue,
    // Ink coordinates are an independent space. Keep its dimensions even
    // while empty so the first stroke after a resize uses the original space.
    'inkWidth': inkWidth > 0 ? inkWidth : width,
    'inkHeight': inkHeight > 0 ? inkHeight : height,
    if (strokes.isNotEmpty) ...{
      'ink': base64Encode(StrokeCodec.encode(strokes)),
    },
  };

  /// Returns null for malformed entries instead of throwing.
  static PageImage? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    final path = raw['path'];
    if (id is! String || path is! String) return null;

    double? number(Object? v) => v is num && v.isFinite ? v.toDouble() : null;
    final x = number(raw['x']);
    final y = number(raw['y']);
    final w = number(raw['w']);
    final h = number(raw['h']);
    if (x == null || y == null || w == null || h == null) return null;
    if (w <= 0 || h <= 0) return null;
    final iw = number(raw['inkWidth']), ih = number(raw['inkHeight']);
    var strokes = const <Stroke>[];
    final ink = raw['ink'];
    if (ink is String && ink.isNotEmpty) {
      try {
        strokes = StrokeCodec.decode(base64Decode(ink));
      } on FormatException {
        strokes = const [];
      }
    }
    final stickyRaw = raw['sticky'];
    final sticky = stickyRaw is int ? stickyRaw : 0;
    return PageImage(
      id: id,
      path: path,
      x: x,
      y: y,
      width: w,
      height: h,
      inkWidth: iw != null && iw > 0 ? iw : w,
      inkHeight: ih != null && ih > 0 ? ih : h,
      strokes: strokes,
      stickyColorValue: sticky,
    );
  }

  static String encodeList(List<PageImage> images) =>
      jsonEncode([for (final i in images) i.toJson()]);

  static List<PageImage> decodeList(String? raw) {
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
      other is PageImage &&
      other.id == id &&
      other.path == path &&
      other.x == x &&
      other.y == y &&
      other.width == width &&
      other.height == height &&
      other.inkWidth == inkWidth &&
      other.inkHeight == inkHeight &&
      other.stickyColorValue == stickyColorValue &&
      other.strokes.length == strokes.length &&
      List.generate(
        strokes.length,
        (i) => strokes[i] == other.strokes[i],
      ).every((v) => v);

  @override
  int get hashCode => Object.hash(
    id,
    path,
    x,
    y,
    width,
    height,
    inkWidth,
    inkHeight,
    stickyColorValue,
    Object.hashAll(strokes),
  );
}
