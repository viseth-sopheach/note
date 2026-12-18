import 'dart:math' as math;

import 'ink_metrics.dart';

/// One recognized piece of ink: its text, ink bounds and confidence.
final class LayoutPiece {
  const LayoutPiece({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
    this.confidence = 1,
    this.widthPerEm = 0,
  });

  final String text;
  final double left, top, right, bottom;
  final double confidence;

  /// Rendered width of [text] at font size 1 (0 when unknown).
  final double widthPerEm;
}

/// Text already on the page; it pulls new text on the same row to its size.
final class LayoutAnchor {
  const LayoutAnchor({required this.fontSize, required this.baseline});
  final double fontSize, baseline;
}

final class PlacedPiece {
  const PlacedPiece({
    required this.x,
    required this.baseline,
    required this.fontSize,
  });

  /// Left edge of the first glyph and the baseline, in page units.
  final double x, baseline, fontSize;
}

typedef _Fit = ({double font, double baseline, bool script});

final class _Item {
  _Item(this.index, this.piece, this.font, this.baseline);

  factory _Item.of(int index, LayoutPiece p) {
    final e = InkMetrics.extent(p.text);
    final em = e.above + e.below;
    final h = p.bottom - p.top;
    final font = em <= 0
        ? RowLayout.minFont
        : (h / em).clamp(RowLayout.minFont, RowLayout.maxFont).toDouble();
    return _Item(index, p, font, p.bottom - e.below * font);
  }

  final int index;
  final LayoutPiece piece;
  final double font;
  final double baseline;
}

/// Turns recognized pieces into one tidy line of text: shared size, shared
/// baseline, even spacing. No Flutter imports.
abstract final class RowLayout {
  static const double minFont = 18;
  static const double maxFont = 64;

  /// Share of the original baseline wobble that is kept (not rigid).
  static const double naturalness = 0.15;

  /// Within this deviation a piece takes the row size exactly.
  static const double snapRange = 0.4;

  /// Beyond [snapRange] the size is only limited to this deviation.
  static const double hardRange = 0.25;

  /// Small, raised or lowered pieces below this ratio are kept as scripts.
  static const double scriptRatio = 0.75;

  static const double wordGap = 0.45;
  static const double tightGap = 0.05;
  static const double maxDrift = 1.5;

  /// Piece indexes grouped into rows, each row sorted left to right.
  static List<List<int>> rowsOf(List<LayoutPiece> pieces) => [
    for (final row in _rows(_items(pieces)))
      [for (final it in _byLeft(row)) it.index],
  ];

  static Map<int, PlacedPiece> place(
    List<LayoutPiece> pieces, {
    List<LayoutAnchor> anchors = const [],
  }) {
    final out = <int, PlacedPiece>{};
    for (final row in _rows(_items(pieces))) {
      final font0 = _median([for (final i in row) i.font]);
      final base0 = _median([for (final i in row) i.baseline]);
      final near = [
        for (final a in anchors)
          if ((a.baseline - base0).abs() <= 0.6 * font0) a,
      ];
      final weights = [for (final i in row) _weight(i), for (final _ in near) 4.0];
      final rowFont = _median([
        for (final i in row) i.font,
        for (final a in near) a.fontSize,
      ], weights).clamp(minFont, maxFont).toDouble();
      final rowBase = _median([
        for (final i in row) i.baseline,
        for (final a in near) a.baseline,
      ], weights);

      final fit = <_Item, _Fit>{};
      for (final it in row) {
        final lift = rowBase - it.baseline;
        final script =
            it.piece.confidence >= 0.6 &&
            it.font < rowFont * scriptRatio &&
            lift.abs() > 0.3 * rowFont;
        var font = it.font;
        var baseline = it.baseline;
        if (!script) {
          final ratio = it.font / rowFont;
          final target = (ratio >= 1 - snapRange && ratio <= 1 + snapRange)
              ? rowFont
              : it.font
                    .clamp(rowFont * (1 - hardRange), rowFont * (1 + hardRange))
                    .toDouble();
          final k = _strength(it.piece.confidence);
          font = it.font + (target - it.font) * k;
          final wobble = ((it.baseline - rowBase) * naturalness)
              .clamp(-0.2 * rowFont, 0.2 * rowFont)
              .toDouble();
          baseline = it.baseline + (rowBase + wobble - it.baseline) * k;
          if (row.length == 1 && near.isEmpty && it.piece.widthPerEm > 0) {
            final w = it.piece.right - it.piece.left;
            font = math.min(
              font,
              math.max(minFont, w / it.piece.widthPerEm * 1.1),
            );
          }
        }
        fit[it] = (font: font, baseline: baseline, script: script);
      }

      for (final it in row) {
        final f = fit[it]!;
        if (f.script) {
          out[it.index] = PlacedPiece(
            x: it.piece.left,
            baseline: f.baseline,
            fontSize: f.font,
          );
        }
      }

      final chain = [
        for (final it in _byLeft(row))
          if (!fit[it]!.script) it,
      ];
      final gaps = [
        for (var j = 1; j < chain.length; j++)
          chain[j].piece.left - chain[j - 1].piece.right,
      ];
      final words = [
        for (final g in gaps)
          if (g >= wordGap * rowFont) g,
      ];
      final wordMedian = words.isEmpty
          ? 0.35 * rowFont
          : _median(words).clamp(0.3 * rowFont, 0.9 * rowFont).toDouble();

      double? prevRight;
      for (var j = 0; j < chain.length; j++) {
        final it = chain[j];
        final f = fit[it]!;
        var x = it.piece.left;
        if (j > 0 && prevRight != null) {
          final g = gaps[j - 1];
          final desired = g >= wordGap * rowFont
              ? g + (wordMedian - g) * 0.6
              : tightGap * rowFont;
          x = (prevRight + desired)
              .clamp(
                it.piece.left - maxDrift * rowFont,
                it.piece.left + maxDrift * rowFont,
              )
              .toDouble();
        }
        out[it.index] = PlacedPiece(
          x: x,
          baseline: f.baseline,
          fontSize: f.font,
        );
        final width = it.piece.widthPerEm > 0
            ? it.piece.widthPerEm * f.font
            : it.piece.right - it.piece.left;
        prevRight = x + width;
      }
    }
    return out;
  }

  // ---- Helpers ----

  static List<_Item> _items(List<LayoutPiece> pieces) => [
    for (var i = 0; i < pieces.length; i++) _Item.of(i, pieces[i]),
  ];

  static List<_Item> _byLeft(List<_Item> row) =>
      [...row]..sort((a, b) => a.piece.left.compareTo(b.piece.left));

  static List<List<_Item>> _rows(List<_Item> items) {
    if (items.isEmpty) return const [];
    final ref = math.max(minFont, _median([for (final i in items) i.font]));
    final sorted = [...items]..sort((a, b) => a.baseline.compareTo(b.baseline));
    final rows = <List<_Item>>[];
    var mean = 0.0;
    for (final it in sorted) {
      if (rows.isNotEmpty && (it.baseline - mean).abs() <= 0.55 * ref) {
        rows.last.add(it);
        mean =
            rows.last.fold<double>(0, (s, e) => s + e.baseline) /
            rows.last.length;
      } else {
        rows.add([it]);
        mean = it.baseline;
      }
    }
    return rows;
  }

  static double _weight(_Item it) =>
      math.max(1, it.piece.text.runes.length) * (0.5 + it.piece.confidence);

  /// Confident pieces are normalized fully; uncertain ones only halfway.
  static double _strength(double c) =>
      ((c - 0.35) / 0.35).clamp(0.0, 1.0).toDouble() * 0.5 + 0.5;

  static double _median(List<double> v, [List<double>? w]) {
    final idx = List<int>.generate(v.length, (i) => i)
      ..sort((a, b) => v[a].compareTo(v[b]));
    final total = idx.fold<double>(0, (s, i) => s + (w?[i] ?? 1));
    var acc = 0.0;
    for (final i in idx) {
      acc += w?[i] ?? 1;
      if (acc >= total / 2) return v[i];
    }
    return v[idx.last];
  }
}