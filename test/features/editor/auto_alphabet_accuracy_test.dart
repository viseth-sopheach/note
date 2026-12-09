import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:quill_notes/features/editor/application/auto_alphabet_controller.dart';
import 'package:quill_notes/features/editor/application/drawing_controller.dart';
import 'package:quill_notes/features/editor/application/page_texts_controller.dart';
import 'package:quill_notes/features/editor/application/tool_settings.dart';
import 'package:quill_notes/features/editor/data/in_memory_page_repository.dart';
import 'package:quill_notes/features/editor/domain/handwriting_language.dart';
import 'package:quill_notes/features/editor/domain/handwriting_recognizer.dart';
import 'package:quill_notes/features/editor/domain/khmer_script.dart';
import 'package:quill_notes/features/editor/domain/recognition_arbiter.dart';
import 'package:quill_notes/features/editor/domain/script_prior.dart';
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

class _Scripted implements HandwritingRecognizer {
  _Scripted(this.reply);
  final RecognizedText? Function(List<Stroke>) reply;
  int calls = 0;

  @override
  bool get isSupported => true;

  @override
  Future<RecognizedText?> recognize(
    List<Stroke> strokes, {
    required HandwritingLanguage language,
    void Function(String message)? onStatus,
  }) async {
    calls++;
    return reply(strokes);
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  group('Khmer structure', () {
    test('classifies consonants, vowels, signs, coeng', () {
      expect(KhmerScript.classify('ក'.runes.first), KhmerClass.consonant);
      expect(KhmerScript.classify('អ'.runes.first), KhmerClass.consonant);
      expect(
        KhmerScript.classify('ឥ'.runes.first),
        KhmerClass.independentVowel,
      );
      expect(KhmerScript.classify('ា'.runes.first), KhmerClass.dependentVowel);
      expect(KhmerScript.classify('ំ'.runes.first), KhmerClass.sign);
      expect(KhmerScript.classify(0x17D2), KhmerClass.coeng);
      expect(KhmerScript.classify('a'.runes.first), KhmerClass.other);
    });

    test('accepts valid combinations', () {
      expect(KhmerScript.isWellFormed('ក្ក'), isTrue); // subscript
      expect(KhmerScript.isWellFormed('កា'), isTrue); // dependent vowel
      expect(KhmerScript.isWellFormed('កំ'), isTrue); // sign
      expect(KhmerScript.isWellFormed('ខ្ញុំ'), isTrue);
      expect(KhmerScript.isWellFormed('សួស្តី'), isTrue);
    });

    test('rejects malformed combinations', () {
      expect(KhmerScript.isWellFormed('្ក'), isFalse); // leading coeng
      expect(KhmerScript.isWellFormed('ក្'), isFalse); // dangling coeng
      expect(KhmerScript.isWellFormed('ា'), isFalse); // vowel without base
      expect(KhmerScript.isWellFormed('a ា'), isFalse);
    });
  });

  group('Latin', () {
    test('plausibility', () {
      for (final t in [
        'hello',
        'a',
        'o',
        'c',
        'e',
        'i',
        'l',
        'u',
        'v',
        'm',
        'n',
        'AbC',
      ]) {
        expect(LatinScript.isPlausible(t), isTrue, reason: t);
      }
      expect(LatinScript.isPlausible('សួ'), isFalse);
      expect(LatinScript.isPlausible('hi សួ'), isFalse);
      expect(LatinScript.isPlausible('   '), isFalse);
    });
  });

  group('RecognitionArbiter', () {
    test('skips malformed Khmer candidates and lowers confidence', () {
      final r = RecognitionArbiter.pick([
        (text: 'ក្', score: 1.0),
        (text: 'ក', score: 1.2),
      ], HandwritingLanguage.khmer)!;
      expect(r.text, 'ក');
      expect(r.confidence, lessThan(0.6));
    });

    test('Latin candidates never contain Khmer', () {
      final r = RecognitionArbiter.pick([
        (text: 'សួ', score: 1.0),
        (text: 'su', score: 2.0),
      ], HandwritingLanguage.english)!;
      expect(r.text, 'su');
    });

    test('a clear score gap gives high confidence', () {
      final r = RecognitionArbiter.pick([
        (text: 'a', score: 1.0),
        (text: 'o', score: 5.0),
      ], HandwritingLanguage.english)!;
      expect(r.confidence, greaterThan(0.9));
    });

    test('no valid candidate gives null', () {
      expect(
        RecognitionArbiter.pick([
          (text: '្ក', score: 1),
        ], HandwritingLanguage.khmer),
        isNull,
      );
    });

    test('ties go to Latin; strong Khmer wins; prior shifts the result', () {
      const l = RecognizedText(
        'hello',
        HandwritingLanguage.english,
        confidence: 0.6,
      );
      const k = RecognizedText('ក', HandwritingLanguage.khmer, confidence: 0.6);
      expect(
        RecognitionArbiter.choose(latin: l, khmer: k)!.language,
        HandwritingLanguage.english,
      );
      const kStrong = RecognizedText(
        'ក',
        HandwritingLanguage.khmer,
        confidence: 0.95,
      );
      expect(
        RecognitionArbiter.choose(latin: l, khmer: kStrong)!.language,
        HandwritingLanguage.khmer,
      );
      expect(
        RecognitionArbiter.choose(
          latin: l,
          khmer: k,
          khmerPrior: 0.75,
        )!.language,
        HandwritingLanguage.khmer,
      );
      expect(RecognitionArbiter.choose(latin: l), l);
      expect(RecognitionArbiter.choose(khmer: k), k);
    });
  });

  group('ScriptPrior', () {
    test('stacked marks raise the Khmer prior', () {
      final flat = [
        for (var i = 0; i < 5; i++)
          _s('f$i', [(i * 30.0, 0), (i * 30.0 + 20, 40)]),
      ];
      final stacked = [
        _s('b1', [(0, 0), (40, 40)]),
        _s('b2', [(50, 0), (90, 40)]),
        _s('t1', [(10, -60), (30, -50)]),
        _s('t2', [(60, -60), (80, -50)]),
        _s('u1', [(10, 100), (30, 110)]),
        _s('u2', [(60, 100), (80, 110)]),
      ];
      expect(
        ScriptPrior.khmerLikelihood(stacked),
        greaterThan(ScriptPrior.khmerLikelihood(flat)),
      );
      expect(ScriptPrior.khmerLikelihood(flat), inInclusiveRange(0.25, 0.75));
    });
  });

  group('StrokeGrouper.splitColumns', () {
    test('keeps a subscript with its base and splits distant words', () {
      final base = _s('base', [(0, 0), (40, 40)]);
      final sub = _s('sub', [(10, 60), (30, 62)]);
      final far = _s('far', [(200, 0), (240, 40)]);
      final cols = StrokeGrouper.splitColumns([base, sub, far]);
      expect(cols, hasLength(2));
      expect(cols.first.map((s) => s.id), ['base', 'sub']);
      expect(cols.last.map((s) => s.id), ['far']);
    });

    test('a single stroke stays whole', () {
      expect(
        StrokeGrouper.splitColumns([
          _s('a', [(0, 0), (10, 10)]),
        ]),
        hasLength(1),
      );
    });
  });

  group('AutoAlphabetController policy', () {
    late ToolSettings settings;
    late DrawingController c;
    late PageTextsController texts;
    late List<String> messages;
    var n = 0;

    AutoAlphabetController build(
      HandwritingRecognizer rec,
      HandwritingLanguage lang,
    ) => AutoAlphabetController(
      drawing: c,
      texts: texts,
      recognizer: rec,
      language: () => lang,
      measure: (t, s) => (width: t.length * s * 0.5, height: s * 1.25),
      idleDelay: const Duration(milliseconds: 30),
      khmerExtraDelay: Duration.zero,
      onMessage: messages.add,
    );

    void diagonal(double x, double y) {
      c.beginStroke(pointer: 1, x: x, y: y, pressure: 1, timeMs: 0);
      c.extendStroke(pointer: 1, x: x + 20, y: y + 20, pressure: 1, timeMs: 16);
      c.endStroke(pointer: 1, x: x + 40, y: y + 40, pressure: 1, timeMs: 32);
    }

    setUp(() {
      n = 0;
      messages = [];
      settings = ToolSettings(tool: StrokeTool.autoPen);
      c = DrawingController(idGenerator: () => 'id${n++}', settings: settings);
      texts = PageTextsController(
        repository: InMemoryPageRepository(),
        notebookId: 'n',
        pageIndex: 0,
        pageSize: const Size(794, 1123),
        idGenerator: () => 't${n++}',
      );
    });

    tearDown(() async {
      await texts.close();
      c.dispose();
      settings.dispose();
    });

    test('low confidence keeps the original ink', () async {
      final auto = build(
        _Scripted(
          (_) => const RecognizedText(
            'x',
            HandwritingLanguage.english,
            confidence: 0.1,
          ),
        ),
        HandwritingLanguage.english,
      );
      diagonal(10, 10);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(c.strokes, hasLength(1));
      expect(texts.texts, isEmpty);
      expect(messages.single, contains('ink was kept'));
      auto.dispose();
    });

    test('a weak mixed cluster is split and each part decided alone', () async {
      final rec = _Scripted((strokes) {
        if (strokes.length > 1) {
          return const RecognizedText(
            'mess',
            HandwritingLanguage.khmer,
            confidence: 0.2,
          );
        }
        final x = strokes.single.points.first.x;
        return x < 80
            ? const RecognizedText(
                'A',
                HandwritingLanguage.english,
                confidence: 0.9,
              )
            : const RecognizedText(
                'ក',
                HandwritingLanguage.khmer,
                confidence: 0.9,
              );
      });
      final auto = build(rec, HandwritingLanguage.auto);
      diagonal(10, 10);
      diagonal(110, 10);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(c.strokes, isEmpty);
      expect({for (final t in texts.texts) t.text}, {'A', 'ក'});
      auto.dispose();
    });

    test('a strong whole result is not split or re-recognized', () async {
      final rec = _Scripted(
        (_) => const RecognizedText(
          'hi',
          HandwritingLanguage.english,
          confidence: 0.9,
        ),
      );
      final auto = build(rec, HandwritingLanguage.auto);
      diagonal(10, 10);
      diagonal(110, 10);
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(rec.calls, 1);
      expect(texts.texts.single.text, 'hi');
      auto.dispose();
    });

    test('long writing stays responsive', () async {
      final rec = _Scripted(
        (_) => const RecognizedText(
          'w',
          HandwritingLanguage.english,
          confidence: 0.9,
        ),
      );
      final auto = build(rec, HandwritingLanguage.english);
      final sw = Stopwatch()..start();
      for (var i = 0; i < 40; i++) {
        diagonal(10.0 + i * 15, 10);
      }
      expect(sw.elapsedMilliseconds, lessThan(1000));
      await Future<void>.delayed(const Duration(milliseconds: 300));
      auto.dispose();
    });
  });
}
