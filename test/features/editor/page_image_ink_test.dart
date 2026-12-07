import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:quill_notes/features/editor/application/page_images_controller.dart';
import 'package:quill_notes/features/editor/data/in_memory_page_repository.dart';
import 'package:quill_notes/features/editor/domain/page_image.dart';
import 'package:quill_notes/features/editor/domain/stroke.dart';
import 'package:quill_notes/features/editor/domain/stroke_point.dart';
import 'package:quill_notes/features/editor/domain/stroke_tool.dart';

void main() {
  test(
    'image-local ink round trips and stays attached through transforms',
    () async {
      final repository = InMemoryPageRepository();
      final stroke = Stroke(
        id: 'ink-1',
        tool: StrokeTool.pen,
        colorValue: 0xFF123456,
        width: 3,
        points: const [StrokePoint(x: 12, y: 18), StrokePoint(x: 30, y: 42)],
      );
      final original = PageImage(
        id: 'image-1',
        path: 'image.png',
        x: 40,
        y: 60,
        width: 200,
        height: 120,
        inkWidth: 200,
        inkHeight: 120,
        strokes: [stroke],
      );
      final controller = PageImagesController(
        repository: repository,
        notebookId: 'book',
        pageIndex: 0,
        pageSize: const Size(800, 1100),
        initial: [original],
      );

      controller.beginInteraction();
      controller.moveBy('image-1', 25, 35);
      controller.endInteraction();
      controller.beginInteraction();
      controller.resizeBy('image-1', ImageCorner.bottomRight, 100, 60);
      controller.endInteraction();
      final transformed = controller.images.single;
      expect(transformed.x, 65);
      expect(transformed.y, 95);
      expect(transformed.strokes, [stroke]);
      expect(transformed.inkWidth, 200);
      expect(transformed.inkHeight, 120);

      expect(controller.undo(), isTrue);
      expect(
        (controller.images.single.x, controller.images.single.y),
        (65, 95),
      );
      expect(controller.images.single.width, 200);
      expect(controller.images.single.strokes, [stroke]);
      expect(controller.redo(), isTrue);
      expect(controller.images.single.width, greaterThan(200));

      await controller.close();
      final restored = (await repository.loadImages(
        'book',
        pageIndex: 0,
      )).single;
      expect(
        PageImage.decodeList(PageImage.encodeList([restored])).single,
        restored,
      );
      expect(restored.strokes, [stroke]);
    },
  );
}
