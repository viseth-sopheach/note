import 'dart:math' as math;

import 'stroke.dart';
import 'stroke_point.dart';

typedef Candidate = ({String text, double score});

/// Re-ranks look-alike single Latin letters from stroke geometry. It only
/// promotes a letter that is already among the recognizer's candidates and
/// stays silent when the geometry is not clear. No Flutter imports.
abstract final class LatinDisambiguator {
  static const Set<String> _pairs = {'b', 'd', 'p', 'q', 'u', 'v', 'i', 'l'};

  static List<Candidate> rerank(
    List<Candidate> candidates,
    List<Stroke> strokes,
  ) {
    if (candidates.length < 2 || candidates.first.text.length != 1) {
      return candidates;
    }
    final top = candidates.first.text;
    if (!_pairs.contains(top)) return candidates;
    final pts = [for (final s in strokes) ...s.points];
    if (pts.length < 6) return candidates;

    var l = pts.first.x, r = l, t = pts.first.y, b = t;
    for (final p in pts) {
      l = math.min(l, p.x);
      r = math.max(r, p.x);
      t = math.min(t, p.y);
      b = math.max(b, p.y);
    }
    final w = r - l, h = b - t;
    if (w <= 0 || h <= 0) return candidates;

    final String? favored = switch (top) {
      'b' || 'd' => _side(pts, l, w, atTop: true, first: 'b', second: 'd'),
      'p' || 'q' => _side(pts, l, w, atTop: false, first: 'p', second: 'q'),
      'u' || 'v' => _uv(strokes),
      _ => _dot(strokes, t, h),
    };
    if (favored == null || favored == top) return candidates;
    final at = candidates.indexWhere((c) => c.text == favored);
    if (at < 0) return candidates;
    return [
      candidates[at],
      for (var i = 0; i < candidates.length; i++)
        if (i != at) candidates[i],
    ];
  }

  /// The stem end (top for b/d, bottom for p/q) sits on the stem side.
  static String? _side(
    List<StrokePoint> pts,
    double minX,
    double width, {
    required bool atTop,
    required String first,
    required String second,
  }) {
    var end = pts.first;
    for (final p in pts) {
      if (atTop ? p.y < end.y : p.y > end.y) end = p;
    }
    final f = (end.x - minX) / width;
    if ((f - 0.5).abs() < 0.2) return null;
    return f < 0.5 ? first : second;
  }

  /// A round bottom is u, a sharp one is v. Single stroke only.
  static String? _uv(List<Stroke> strokes) {
    if (strokes.length != 1) return null;
    final p = strokes.first.points;
    final n = p.length;
    var low = 0;
    for (var i = 0; i < n; i++) {
      if (p[i].y > p[low].y) low = i;
    }
    final k = math.max(2, n ~/ 8);
    if (low < k || low > n - 1 - k) return null;
    final m = p[low], a = p[low - k], c = p[low + k];
    final ax = a.x - m.x, ay = a.y - m.y, cx = c.x - m.x, cy = c.y - m.y;
    final len = math.sqrt(ax * ax + ay * ay) * math.sqrt(cx * cx + cy * cy);
    if (len < 1e-6) return null;
    final angle = math.acos(((ax * cx + ay * cy) / len).clamp(-1.0, 1.0));
    if (angle < 1.2) return 'v';
    if (angle > 1.75) return 'u';
    return null;
  }

  /// A small separate stroke above the stem is the dot of an i.
  static String? _dot(List<Stroke> strokes, double top, double height) {
    if (strokes.length < 2) return null;
    for (final s in strokes) {
      if (s.points.isEmpty) continue;
      var t = s.points.first.y, b = t;
      for (final p in s.points) {
        t = math.min(t, p.y);
        b = math.max(b, p.y);
      }
      final center = (t + b) / 2;
      if (b - t < 0.3 * height && center < top + 0.4 * height) return 'i';
    }
    return null;
  }
}