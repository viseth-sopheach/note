import 'package:flutter_test/flutter_test.dart';
import 'package:quill_notes/features/editor/domain/khmer_script.dart';
import 'package:quill_notes/features/editor/domain/stroke.dart';
import 'package:quill_notes/features/editor/domain/stroke_grouper.dart';
import 'package:quill_notes/features/editor/domain/stroke_point.dart';
import 'package:quill_notes/features/editor/domain/stroke_tool.dart';

Stroke _s(String id, List<(double, double)> p) => Stroke(
  id: id,
  tool: StrokeTool.autoPen,
  colorValue: 0xFF000000,
  width: 2,
  points: [for (final q in p) StrokePoint(x: q.$1, y: q.$2)],
);

void main() {
  test('script detection', () {
    expect(KhmerScript.isMostlyKhmer('សួស្តី'), isTrue);
    expect(KhmerScript.isMostlyKhmer('hello'), isFalse);
    expect(KhmerScript.isMostlyKhmer('ខ្មែរ'), isTrue);
  });

  test('khmer profile keeps a subscript with its base, latin splits it', () {
    final base = _s('b', [(0, 0), (40, 0), (40, 40), (0, 40)]);
    final sub = _s('s', [(10, 85), (30, 85)]);
    expect(StrokeGrouper.group([base, sub]), hasLength(2));
    expect(
      StrokeGrouper.group([base, sub], profile: GroupProfile.khmer),
      hasLength(1),
    );
  });
}
