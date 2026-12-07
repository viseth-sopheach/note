import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quill_notes/features/editor/application/drawing_controller.dart';
import 'package:quill_notes/features/editor/application/page_texts_controller.dart';
import 'package:quill_notes/features/editor/application/sticky_ink_controllers.dart';
import 'package:quill_notes/features/editor/application/tool_settings.dart';
import 'package:quill_notes/features/editor/data/in_memory_page_repository.dart';
import 'package:quill_notes/features/editor/domain/page_text.dart';
import 'package:quill_notes/features/editor/domain/stroke_tool.dart';
import 'package:quill_notes/features/editor/presentation/drawing/text_layer.dart';

void main() {
  late InMemoryPageRepository repository;

  setUp(() => repository = InMemoryPageRepository());

  test(
    'sticky notes keep paper coordinates, color, and text after reload',
    () async {
      final page = PageTextsController(
        repository: repository,
        notebookId: 'notebook',
        pageIndex: 2,
        pageSize: const Size(794, 1123),
        idGenerator: () => 'note',
      );
      const color = 0xFFFFD6E7;

      final note = page.add(
        at: const Offset(120, 220),
        colorValue: 0xFF1B1B1F,
        width: 230,
        height: 180,
        sticky: true,
        stickyColorValue: color,
      );
      page.setStyle(note.id, stickyColorValue: color, neededHeight: 180);
      page.setText(note.id, 'Review these notes', neededHeight: 180);
      await page.flush();

      final restored = PageTextsController(
        repository: repository,
        notebookId: 'notebook',
        pageIndex: 2,
        pageSize: const Size(794, 1123),
        initial: await repository.loadTexts('notebook', pageIndex: 2),
      );

      expect(restored.texts.single, note.copyWith(text: 'Review these notes'));
      expect(restored.texts.single.stickyColorValue, color);
      expect(
        PageText.decodeList(PageText.encodeList(restored.texts)).single,
        restored.texts.single,
      );
      await page.close();
      await restored.close();
    },
  );

  test('placement and movement stay inside paper bounds', () async {
    final page = PageTextsController(
      repository: repository,
      notebookId: 'notebook',
      pageIndex: 0,
      pageSize: const Size(794, 1123),
      idGenerator: () => 'edge-note',
    );
    final note = page.add(
      at: const Offset(790, 1120),
      colorValue: 0xFF1B1B1F,
      width: 230,
      height: 180,
      sticky: true,
    );

    expect((note.x, note.y), (564, 943));
    expect(
      page.claims(const Offset(600, 980), selectToolActive: false),
      isTrue,
    );
    page.moveBy(note.id, 1000, 1000);
    expect((page.texts.single.x, page.texts.single.y), (564, 943));
    page.resize(note.id, 1, 1, 500, 500);
    expect((page.texts.single.width, page.texts.single.height), (230, 180));
    page.moveBy(note.id, -1000, -1000);
    expect((page.texts.single.x, page.texts.single.y), (0, 0));
    await page.close();
  });

  test('sticky object edits and transforms support undo and redo', () async {
    final page = PageTextsController(
      repository: repository,
      notebookId: 'history-book',
      pageIndex: 0,
      pageSize: const Size(794, 1123),
      idGenerator: () => 'history-note',
    );
    final note = page.add(
      at: const Offset(100, 120),
      colorValue: 0xFF1B1B1F,
      width: 230,
      height: 180,
      sticky: true,
    );
    page.beginInteraction();
    page.moveBy(note.id, 35, 25);
    page.endInteraction();
    expect((page.texts.single.x, page.texts.single.y), (135, 145));
    expect(page.undo(), isTrue);
    expect((page.texts.single.x, page.texts.single.y), (100, 120));
    expect(page.redo(), isTrue);
    expect((page.texts.single.x, page.texts.single.y), (135, 145));

    page.setStyle(note.id, stickyColorValue: 0xFFAACCEE, neededHeight: 180);
    expect(page.undo(), isTrue);
    expect(page.texts.single.stickyColorValue, 0xFFFFF3A6);
    expect(page.redo(), isTrue);
    expect(page.texts.single.stickyColorValue, 0xFFAACCEE);
    await page.close();
  });

  test(
    'note-local drawing is saved and uses independent undo and redo',
    () async {
      final page = PageTextsController(
        repository: repository,
        notebookId: 'notebook',
        pageIndex: 0,
        pageSize: const Size(794, 1123),
        idGenerator: () => 'note',
      );
      final note = page.add(
        at: const Offset(80, 120),
        colorValue: 0xFF1B1B1F,
        width: 230,
        height: 180,
        sticky: true,
      );
      final settings = ToolSettings(tool: StrokeTool.pen);
      final ink = StickyInkControllers(
        texts: page,
        settings: settings,
        undoLimit: 20,
      );
      final local = ink.controllerFor(note);

      local.beginStroke(pointer: 1, x: 12, y: 18, pressure: 1, timeMs: 100);
      local.extendStroke(pointer: 1, x: 28, y: 34, pressure: 1, timeMs: 116);
      local.endStroke(pointer: 1, x: 44, y: 48, pressure: 1, timeMs: 132);

      expect(page.texts.single.stickyStrokes, hasLength(1));
      expect(page.texts.single.stickyStrokes.single.points.first.x, 12);
      local.undo();
      expect(page.texts.single.stickyStrokes, isEmpty);
      local.redo();
      expect(page.texts.single.stickyStrokes, hasLength(1));

      await page.flush();
      final saved = await repository.loadTexts('notebook');
      final restored = PageText.decodeList(PageText.encodeList(saved)).single;
      expect(restored.stickyStrokes, hasLength(1));
      final savedStroke = page.texts.single.stickyStrokes.single;
      final loadedStroke = restored.stickyStrokes.single;
      expect(loadedStroke.id, savedStroke.id);
      expect(loadedStroke.tool, savedStroke.tool);
      expect(loadedStroke.points, hasLength(savedStroke.points.length));
      expect(
        loadedStroke.points.first.x,
        closeTo(savedStroke.points.first.x, 0.001),
      );
      expect(
        loadedStroke.points.first.y,
        closeTo(savedStroke.points.first.y, 0.001),
      );
      expect(restored.stickyInkWidth, 230);
      ink.dispose();
      settings.dispose();
      await page.close();
    },
  );

  testWidgets('pen strokes stay attached while a sticky note is moved', (
    tester,
  ) async {
    final page = PageTextsController(
      repository: repository,
      notebookId: 'notebook',
      pageIndex: 0,
      pageSize: const Size(794, 1123),
      idGenerator: () => 'note',
    );
    page.add(
      at: const Offset(80, 100),
      colorValue: 0xFF1B1B1F,
      width: 230,
      height: 180,
      sticky: true,
    );
    final settings = ToolSettings(tool: StrokeTool.pen);
    final pageDrawing = DrawingController(settings: settings);
    final stickyInk = StickyInkControllers(
      texts: page,
      settings: settings,
      undoLimit: 20,
    );

    Widget buildLayer() => MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 600,
          height: 600,
          child: TextLayer(
            controller: page,
            stickyInk: stickyInk,
            drawing: pageDrawing,
            scale: () => 1,
            allowTouch: true,
            textMode: false,
            onCreate: (_) {},
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildLayer());
    final localDrawing = stickyInk.controllerFor(page.texts.single);
    final pen = await tester.startGesture(
      const Offset(120, 140),
      kind: PointerDeviceKind.mouse,
    );
    await pen.moveTo(const Offset(180, 170));
    await pen.up();
    await tester.pump();

    expect(pageDrawing.strokes, isEmpty);
    expect(localDrawing.strokes, hasLength(1));
    expect(page.texts.single.stickyStrokes, hasLength(1));
    final localPoint = page.texts.single.stickyStrokes.single.points.first;
    expect(localPoint.x, closeTo(40, 1));
    expect(localPoint.y, closeTo(40, 1));

    settings.selectTool(StrokeTool.select);
    await tester.pumpWidget(buildLayer());
    final drag = await tester.startGesture(
      const Offset(130, 150),
      kind: PointerDeviceKind.mouse,
    );
    await drag.moveTo(const Offset(205, 205));
    await drag.up();
    await tester.pump();

    expect((page.texts.single.x, page.texts.single.y), (155, 155));
    expect(page.texts.single.stickyStrokes.single.points.first.x, 40);
    expect(page.texts.single.stickyStrokes.single.points.first.y, 40);

    stickyInk.dispose();
    pageDrawing.dispose();
    settings.dispose();
    await page.close();
  });
}
