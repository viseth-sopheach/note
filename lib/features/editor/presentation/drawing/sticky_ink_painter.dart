import 'package:flutter/rendering.dart';

import '../../domain/page_text.dart';
import 'ink_renderer.dart';

/// Paints a sticky note's saved local ink into its current display size.
class StickyInkPainter extends CustomPainter {
  const StickyInkPainter(this.note);

  final PageText note;

  @override
  void paint(Canvas canvas, Size size) {
    if (note.stickyStrokes.isEmpty) return;
    final baseWidth = note.stickyInkWidth > 0
        ? note.stickyInkWidth
        : note.width;
    final baseHeight = note.stickyInkHeight > 0
        ? note.stickyInkHeight
        : note.height;
    if (baseWidth <= 0 || baseHeight <= 0) return;

    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(size.width / baseWidth, size.height / baseHeight);
    for (final stroke in note.stickyStrokes) {
      InkRenderer.paintStroke(
        canvas,
        points: stroke.points,
        tool: stroke.tool,
        colorValue: stroke.colorValue,
        width: stroke.width,
        fillColorValue: stroke.fillColorValue,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(StickyInkPainter oldDelegate) => oldDelegate.note != note;
}
