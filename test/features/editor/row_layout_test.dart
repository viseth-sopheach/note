import 'package:flutter_test/flutter_test.dart';
import 'package:quill_notes/features/editor/domain/latin_disambiguator.dart';
import 'package:quill_notes/features/editor/domain/row_layout.dart';
import 'package:quill_notes/features/editor/domain/stroke.dart';
import 'package:quill_notes/features/editor/domain/stroke_point.dart';
import 'package:quill_notes/features/editor/domain/stroke_tool.dart';

LayoutPiece _p(String t, double l, double top, double r, double b,
        {double c = 0.9}) =>
    LayoutPiece(text: t, left: l, top: top, right: r, bottom: b, confidence: c);

Stroke _s(String id, List<(double, double)> pts) => Stroke(
  id: id,
  tool: StrokeTool.autoPen,
  colorValue: 0xFF000000,
  width: 2,
  points: [for (final q in pts) StrokePoint(x: q.$1, y: q.$2)],
);

void main() {
  group('RowLayout', () {
    test('letters of one row share a size and a baseline', () {
      final placed = RowLayout.place([
        _p('a', 0, 20, 20, 42),
        _p('c', 30, 12, 50, 44),
        _p('e', 60, 24, 80, 40),
      ]);
      final fonts = placed.values.map((v) => v.fontSize).toList();
      final bases = placed.values.map((v) => v.baseline).toList();
      expect(fonts.reduce((a, b) => a > b ? a : b) -
          fonts.reduce((a, b) => a < b ? a : b), lessThan(0.01));
      expect(bases.reduce((a, b) => a > b ? a : b) -
          bases.reduce((a, b) => a < b ? a : b), lessThan(2));
    });

    test('separate rows stay separate', () {
      final placed = RowLayout.place([
        _p('a', 0, 20, 20, 42),
        _p('b', 0, 120, 20, 142),
      ]);
      expect((placed[1]!.baseline - placed[0]!.baseline).abs(), greaterThan(90));
    });

    test('a raised small piece keeps its height', () {
      final placed = RowLayout.place([
        _p('a', 0, 20, 20, 42),
        _p('c', 30, 20, 50, 42),
        _p('e', 60, 20, 80, 42),
        _p('x', 90, 12, 100, 22),
      ]);
      expect(placed[3]!.baseline, closeTo(22, 0.01));
      expect(placed[3]!.fontSize, lessThan(placed[0]!.fontSize));
    });

    test('existing text on the row pulls the size toward it', () {
      final alone = RowLayout.place([_p('a', 100, 20, 120, 42)]);
      final anchored = RowLayout.place(
        [_p('a', 100, 20, 120, 42)],
        anchors: const [LayoutAnchor(fontSize: 30, baseline: 42)],
      );
      expect(anchored[0]!.fontSize, lessThan(alone[0]!.fontSize));
    });

    test('rowsOf orders each row left to right', () {
      final rows = RowLayout.rowsOf([
        _p('b', 60, 20, 80, 42),
        _p('a', 0, 20, 20, 42),
      ]);
      expect(rows, [
        [1, 0],
      ]);
    });
  });

  group('LatinDisambiguator', () {
    test('stem on the right favors d, on the left favors b', () {
      final d = _s('d', [(40, 0), (40, 30), (40, 60), (20, 60), (0, 45), (20, 30), (40, 40)]);
      final b = _s('b', [(0, 0), (0, 30), (0, 60), (20, 60), (40, 45), (20, 30), (0, 40)]);
      expect(
        LatinDisambiguator.rerank([(text: 'b', score: 1.0), (text: 'd', score: 2.0)], [d]).first.text,
        'd',
      );
      expect(
        LatinDisambiguator.rerank([(text: 'd', score: 1.0), (text: 'b', score: 2.0)], [b]).first.text,
        'b',
      );
    });

    test('a dot above the stem favors i; unknown letters are not invented', () {
      final stem = _s('s', [(20, 20), (20, 40), (20, 60), (20, 70), (20, 80), (20, 90)]);
      final dot = _s('d', [(18, 0), (22, 2), (20, 4)]);
      expect(
        LatinDisambiguator.rerank([(text: 'l', score: 1.0), (text: 'i', score: 2.0)], [stem, dot]).first.text,
        'i',
      );
      expect(
        LatinDisambiguator.rerank([(text: 'l', score: 1.0), (text: 'x', score: 2.0)], [stem, dot]).first.text,
        'l',
      );
    });
  });
}