import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quill_notes/features/editor/application/page_images_controller.dart';
import 'package:quill_notes/features/editor/data/in_memory_page_repository.dart';
import 'package:quill_notes/features/editor/domain/page_image.dart';

void main() {
  test('sticky image round trips and resizes with ink space intact', () async {
    final repo = InMemoryPageRepository();
    final c = PageImagesController(
      repository: repo,
      notebookId: 'n',
      pageIndex: 0,
      pageSize: const Size(794, 1123),
      idGenerator: () => 's1',
    );
    final note = c.addSticky(
      center: const Offset(300, 300),
      colorValue: 0xFFFFD6E7,
    );
    expect(note.isSticky, isTrue);
    expect(c.selectedId, 's1');

    c.beginInteraction();
    c.resizeBy('s1', ImageCorner.bottomRight, 80, 80);
    c.endInteraction();
    expect(c.images.single.inkWidth, 230);
    expect(c.images.single.width, greaterThan(230));

    expect(
      PageImage.decodeList(PageImage.encodeList(c.images)).single,
      c.images.single,
    );
    await c.close();
  });
}
