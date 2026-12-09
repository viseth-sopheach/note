import 'dart:math' as math;

import 'stroke.dart';
import 'stroke_selection.dart';

/// Cheap geometric guess of how Khmer-like a group of strokes is.
/// Khmer stacks marks above and below a base line; Latin mostly does not.
/// Returns 0.25..0.75. It only nudges the choice, it never decides alone.
abstract final class ScriptPrior {
  static double khmerLikelihood(List<Stroke> strokes) {
    final boxes = <Bounds>[];
    for (final s in strokes) {
      final b = StrokeSelection.pointBoundsOf([s]);
      if (b != null) boxes.add(b);
    }
    if (boxes.length < 3) return 0.45;

    final heights = [for (final b in boxes) b.bottom - b.top]..sort();
    final ref = math.max(12.0, heights[heights.length ~/ 2]);
    final centers = [for (final b in boxes) (b.top + b.bottom) / 2]..sort();
    final band = centers[centers.length ~/ 2];

    var stacked = 0;
    for (final c in centers) {
      if ((c - band).abs() > ref * 0.6) stacked++;
    }
    final f = stacked / boxes.length;
    return (0.4 + 0.35 * f).clamp(0.25, 0.75).toDouble();
  }
}
