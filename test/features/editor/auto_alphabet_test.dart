import 'dart:async';
import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:quill_notes/features/editor/application/auto_alphabet_controller.dart';
import 'package:quill_notes/features/editor/application/drawing_controller.dart';
import 'package:quill_notes/features/editor/application/page_texts_controller.dart';
import 'package:quill_notes/features/editor/application/tool_settings.dart';
import 'package:quill_notes/features/editor/data/in_memory_page_repository.dart';
import 'package:quill_notes/features/editor/domain/handwriting_language.dart';
import 'package:quill_notes/features/editor/domain/handwriting_recognizer.dart';
import 'package:quill_notes/features/editor/domain/stroke.dart';
import 'package:quill_notes/features/editor/domain/stroke_tool.dart';

class _Fake implements HandwritingRecognizer {
  int calls = 0;
  bool supported = true;
  String resultText = 'hello';
  HandwritingLanguage resultLanguage = HandwritingLanguage.english;
  Object? error;
  Completer<void>? gate;

  @override
  bool get isSupported => supported;

  @override
  Future<RecognizedText?> recognize(
    List<Stroke> strokes, {
    required HandwritingLanguage language,
    void Function(String message)? onStatus,
  }) async {
    calls++;
    await gate?.future;
    if (error != null) throw error!;
    return RecognizedText(resultText, resultLanguage);
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  late ToolSettings settings;
  late DrawingController c;
  late PageTextsController texts;
  late AutoAlphabetController auto;
  late _Fake fake;
  late List<String> messages;
  var selectedLanguage = HandwritingLanguage.auto;
  var n = 0;

  setUp(() {
    n = 0;
    selectedLanguage = HandwritingLanguage.auto;
    fake = _Fake();
    messages = [];
    settings = ToolSettings(tool: StrokeTool.autoPen);
    c = DrawingController(idGenerator: () => 'id${n++}', settings: settings);
    texts = PageTextsController(
      repository: InMemoryPageRepository(),
      notebookId: 'n',
      pageIndex: 0,
      pageSize: const Size(794, 1123),
      idGenerator: () => 'text',
    );
    auto = AutoAlphabetController(
      drawing: c,
      texts: texts,
      recognizer: fake,
      language: () => selectedLanguage,
      measure: (t, s) => (width: t.length * s * 0.5, height: s * 1.25),
      idleDelay: const Duration(milliseconds: 40),
      onMessage: messages.add,
    );
  });

  tearDown(() async {
    auto.dispose();
    await texts.close();
    c.dispose();
    settings.dispose();
  });

  void write() {
    c.beginStroke(pointer: 1, x: 10, y: 10, pressure: 1, timeMs: 0);
    c.extendStroke(pointer: 1, x: 60, y: 30, pressure: 1, timeMs: 16);
    c.endStroke(pointer: 1, x: 120, y: 12, pressure: 1, timeMs: 32);
  }

  test('converts after the idle delay; undo restores the ink', () async {
    write();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(c.strokes, isEmpty);
    expect(texts.texts.single.text, 'hello');
    expect(texts.texts.single.handwriting, isTrue);

    c.undo();
    expect(c.strokes, hasLength(1));
    expect(texts.texts, isEmpty);

    c.redo();
    expect(c.strokes, isEmpty);
    expect(texts.texts, hasLength(1));
  });

  test(
    'preserves Khmer Unicode sequences when inserting recognized text',
    () async {
      const khmer = 'ខ្ញុំសួស្តី';
      fake.resultText = khmer;
      fake.resultLanguage = HandwritingLanguage.khmer;
      write();
      await Future<void>.delayed(const Duration(milliseconds: 200));

      expect(c.strokes, isEmpty);
      expect(texts.texts.single.text, khmer);
      c.undo();
      expect(c.strokes, hasLength(1));
      expect(texts.texts, isEmpty);
    },
  );

  test('a stroke before the delay joins the same conversion', () async {
    write();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    write();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(fake.calls, 1);
    expect(c.strokes, isEmpty);
    expect(texts.texts, hasLength(1));
  });

  test('a stroke committed during recognition is retained for retry', () async {
    fake.gate = Completer<void>();
    write();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(fake.calls, 1);

    write();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    fake.gate!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 160));

    expect(fake.calls, 2);
    expect(c.strokes, isEmpty);
    expect(texts.texts, hasLength(1));
  });

  test('recognizer failure keeps ink and reports a message', () async {
    fake.error = StateError('recognizer failed');
    write();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(c.strokes, hasLength(1));
    expect(texts.texts, isEmpty);
    expect(messages, hasLength(1));
    expect(messages.single, contains('recognize'));
  });

  test('explicit English mode keeps ink for a Khmer result', () async {
    selectedLanguage = HandwritingLanguage.english;
    fake.resultText = 'ក';
    fake.resultLanguage = HandwritingLanguage.khmer;
    write();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(c.strokes, hasLength(1));
    expect(texts.texts, isEmpty);
    expect(messages.single, contains('No handwriting was recognized'));
  });

  test('missing model keeps ink and shows the download guidance', () async {
    fake.error = const HandwritingModelException(
      HandwritingLanguage.khmer,
      'The Khmer handwriting model is not ready. Connect to the internet once, then try again.',
    );
    write();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(c.strokes, hasLength(1));
    expect(texts.texts, isEmpty);
    expect(messages, hasLength(1));
    expect(messages.single, contains('Khmer handwriting model is not ready'));
  });

  test('unsupported recognizer reports on every use and keeps ink', () async {
    fake.supported = false;
    write();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    write();
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(c.strokes, hasLength(2));
    expect(messages, [
      'Auto Alphabet Pen needs Android or iOS.',
      'Auto Alphabet Pen needs Android or iOS.',
    ]);
  });

  test('short Auto Alphabet stroke is committed and converted', () async {
    c.beginStroke(pointer: 1, x: 10, y: 10, pressure: 1, timeMs: 0);
    c.endStroke(pointer: 1, x: 11, y: 10, pressure: 1, timeMs: 100);
    expect(c.strokes, hasLength(1));
    await Future<void>.delayed(const Duration(milliseconds: 200));

    expect(fake.calls, 1);
    expect(c.strokes, isEmpty);
    expect(texts.texts.single.text, 'hello');
  });
}
