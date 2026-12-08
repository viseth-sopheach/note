import 'dart:math' as math;

import 'stroke.dart';
import 'stroke_selection.dart';

enum GroupProfile {
  latin(1.2, 0.45, 0.25),
  balanced(1.8, 1.0, 0.45),

  /// Khmer: marks sit far above/below the base and words have no spaces.
  khmer(2.4, 1.3, 0.7);

  const GroupProfile(this.sideGap, this.stackedGap, this.lineGap);
  final double sideGap, stackedGap, lineGap;
}

abstract final class StrokeGrouper {
  static const double minReference = 12;

  static List<List<Stroke>> group(
    List<Stroke> strokes, {
    GroupProfile profile = GroupProfile.latin,
  }) {
    final kept = <Stroke>[];
    final boxes = <Bounds>[];
    for (final s in strokes) {
      final b = StrokeSelection.pointBoundsOf([s]);
      if (b == null) continue;
      kept.add(s);
      boxes.add(b);
    }
    if (kept.isEmpty) return const [];

    final ref = _reference(boxes);
    final parent = List<int>.generate(kept.length, (i) => i);
    int find(int i) {
      while (parent[i] != i) {
        parent[i] = parent[parent[i]];
        i = parent[i];
      }
      return i;
    }

    for (var i = 0; i < kept.length; i++) {
      for (var j = i + 1; j < kept.length; j++) {
        if (_linked(boxes[i], boxes[j], ref, profile)) {
          final a = find(i), b = find(j);
          if (a != b) parent[math.max(a, b)] = math.min(a, b);
        }
      }
    }

    final groups = <int, List<Stroke>>{};
    for (var i = 0; i < kept.length; i++) {
      (groups[find(i)] ??= <Stroke>[]).add(kept[i]);
    }
    return groups.values.toList();
  }

  static double _reference(List<Bounds> boxes) {
    final heights = [
      for (final b in boxes)
        if (b.bottom - b.top > 4) b.bottom - b.top,
    ]..sort();
    if (heights.isEmpty) return minReference;
    return math.max(minReference, heights[heights.length ~/ 2]);
  }

  static bool _linked(Bounds a, Bounds b, double ref, GroupProfile p) {
    final dx = math.max(
      0.0,
      math.max(a.left, b.left) - math.min(a.right, b.right),
    );
    final dy = math.max(
      0.0,
      math.max(a.top, b.top) - math.min(a.bottom, b.bottom),
    );
    // Treat touching/overlapping bounds as a relationship only when their
    // vertical separation is plausible for a mark attached to the same glyph.
    if (dx == 0) return dy <= ref * p.stackedGap;
    return dx <= ref * p.sideGap && dy <= ref * p.lineGap;
  }
}
