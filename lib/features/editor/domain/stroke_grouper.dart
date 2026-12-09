import 'dart:math' as math;

import 'stroke.dart';
import 'stroke_selection.dart';

typedef _Item = ({int index, Stroke stroke, Bounds box});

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

  /// Splits a group into left-to-right columns separated by a clear gap.
  /// Marks stacked above or below a base overlap it in x, so they stay with it.
  static List<List<Stroke>> splitColumns(
    List<Stroke> strokes, {
    double gapFactor = 0.6,
  }) {
    final items = <_Item>[];
    for (var i = 0; i < strokes.length; i++) {
      final b = StrokeSelection.pointBoundsOf([strokes[i]]);
      if (b != null) items.add((index: i, stroke: strokes[i], box: b));
    }
    if (items.length < 2) return [List<Stroke>.of(strokes)];

    final ref = _reference([for (final it in items) it.box]);
    final sorted = [...items]..sort((a, b) => a.box.left.compareTo(b.box.left));

    final columns = <List<_Item>>[];
    var current = <_Item>[sorted.first];
    var right = sorted.first.box.right;
    for (final it in sorted.skip(1)) {
      if (it.box.left - right > ref * gapFactor) {
        columns.add(current);
        current = [it];
        right = it.box.right;
      } else {
        current.add(it);
        right = math.max(right, it.box.right);
      }
    }
    columns.add(current);

    return [
      for (final col in columns)
        [
          for (final it in ([
            ...col,
          ]..sort((a, b) => a.index.compareTo(b.index))))
            it.stroke,
        ],
    ];
  }

  /// Splits strokes into Khmer characters. Small marks and narrow vowel stems
  /// attach to the nearest base (space first, write-time second). Two large
  /// strokes side by side stay separate characters unless they overlap.
  static List<List<Stroke>> splitClusters(
    List<Stroke> strokes, {
    Map<String, int>? commitMs,
  }) {
    final items = <_Item>[];
    for (var i = 0; i < strokes.length; i++) {
      final b = StrokeSelection.pointBoundsOf([strokes[i]]);
      if (b != null) items.add((index: i, stroke: strokes[i], box: b));
    }
    final n = items.length;
    if (n < 2) return [List<Stroke>.of(strokes)];

    double w(Bounds b) => b.right - b.left;
    double h(Bounds b) => b.bottom - b.top;
    double ovX(Bounds a, Bounds b) =>
        math.max(0.0, math.min(a.right, b.right) - math.max(a.left, b.left));
    double ovY(Bounds a, Bounds b) =>
        math.max(0.0, math.min(a.bottom, b.bottom) - math.max(a.top, b.top));
    double gapX(Bounds a, Bounds b) =>
        math.max(0.0, math.max(a.left, b.left) - math.min(a.right, b.right));
    double gapY(Bounds a, Bounds b) =>
        math.max(0.0, math.max(a.top, b.top) - math.min(a.bottom, b.bottom));

    final sizes = [
      for (final it in items) math.max(w(it.box), h(it.box)),
    ]..sort();
    final ref = math.max(
      minReference,
      sizes[math.min(sizes.length - 1, (sizes.length * 0.7).floor())],
    );

    bool isMark(Bounds b) => math.max(w(b), h(b)) < 0.45 * ref;
    bool isSliver(Bounds b) => w(b) < 0.3 * ref && h(b) >= 0.45 * ref;
    bool isSmall(Bounds b) => isMark(b) || isSliver(b);

    final parent = List<int>.generate(n, (i) => i);
    int find(int i) {
      while (parent[i] != i) {
        parent[i] = parent[parent[i]];
        i = parent[i];
      }
      return i;
    }

    void union(int a, int b) {
      final x = find(a), y = find(b);
      if (x != y) parent[math.max(x, y)] = math.min(x, y);
    }

    final bases = [
      for (var p = 0; p < n; p++)
        if (!isSmall(items[p].box)) p,
    ];

    // Large strokes of one character overlap; neighbours do not.
    for (var a = 0; a < bases.length; a++) {
      for (var b = a + 1; b < bases.length; b++) {
        final A = items[bases[a]].box, B = items[bases[b]].box;
        final ox = ovX(A, B), oy = ovY(A, B);
        final minW = math.min(w(A), w(B)), minH = math.min(h(A), h(B));
        final inter = ox > 0 && oy > 0 && ox * oy >= 0.25 * minW * minH;
        final stacked = ox >= 0.5 * minW && gapY(A, B) <= 0.35 * ref;
        if (inter || stacked) union(bases[a], bases[b]);
      }
    }

    // Marks and vowel stems go to the best base.
    for (var p = 0; p < n; p++) {
      final box = items[p].box;
      if (!isSmall(box)) continue;
      int? best;
      var bestCost = double.infinity;
      for (final q in bases) {
        final other = items[q].box;
        final dx = gapX(box, other), dy = gapY(box, other);
        if (dx > 0.5 * ref || dy > 0.9 * ref) continue;
        if (!isMark(box) &&
            (dx > 0.3 * ref ||
                ovY(box, other) < 0.5 * math.min(h(box), h(other)))) {
          continue;
        }
        var cost = (dx + dy) / ref;
        final tp = commitMs?[items[p].stroke.id];
        final tq = commitMs?[items[q].stroke.id];
        if (tp != null && tq != null) {
          cost += 0.15 * math.min((tp - tq).abs(), 3000) / 1000;
        }
        if (cost < bestCost) {
          bestCost = cost;
          best = q;
        }
      }
      if (best != null) union(p, best);
    }

    // Marks with no base join each other when very close.
    final withBase = {for (final q in bases) find(q)};
    for (var a = 0; a < n; a++) {
      for (var b = a + 1; b < n; b++) {
        final A = items[a].box, B = items[b].box;
        if (!isSmall(A) || !isSmall(B)) continue;
        if (withBase.contains(find(a)) || withBase.contains(find(b))) continue;
        if (gapX(A, B) <= 0.3 * ref && gapY(A, B) <= 0.3 * ref) union(a, b);
      }
    }

    final groups = <int, List<_Item>>{};
    for (var p = 0; p < n; p++) {
      (groups[find(p)] ??= <_Item>[]).add(items[p]);
    }
    final ordered = groups.values.toList()
      ..sort(
        (a, b) => a
            .map((e) => e.box.left)
            .reduce(math.min)
            .compareTo(b.map((e) => e.box.left).reduce(math.min)),
      );
    return [
      for (final g in ordered)
        [
          for (final it in ([...g]..sort((a, b) => a.index.compareTo(b.index))))
            it.stroke,
        ],
    ];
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