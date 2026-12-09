import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:quill_notes/features/editor/application/auto_alphabet_controller.dart';
import 'package:quill_notes/features/editor/application/drawing_controller.dart';
import 'package:quill_notes/features/editor/application/page_texts_controller.dart';
import 'package:quill_notes/features/editor/application/tool_settings.dart';
import 'package:quill_notes/features/editor/data/in_memory_page_repository.dart';
import 'package:quill_notes/features/editor/domain/handwriting_language.dart';
import 'package:quill_notes/features/editor/domain/handwriting_recognizer.dart';
import 'package:quill_notes/features/editor/domain/khmer_normalizer.dart';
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

class _Scripted implements HandwritingRecognizer {
  _Scripted(this.reply);
  final RecognizedText? Function(List<Stroke>) reply;

  @override
  bool get isSupported => true;

  @override
  Future<RecognizedText?> recognize(
    List<Stroke> strokes, {
    required HandwritingLanguage language,
    void Function(String message)? onStatus,
  }) async => reply(strokes);

  @override
  Future<void> dispose() async {}
}

void main() {
  group('Khmer classification', () {
    test('all 33 consonants', () {
      const all = 'កខគឃងចឆជឈញដឋឌឍណតថទធនបផពភមយរលវសហឡអ';
      expect(all.runes.length, 33);
      for (final r in all.runes) {
        expect(KhmerScript.classify(r), KhmerClass.consonant);
      }
    });

    test('independent vowels, dependent vowels, signs, digits', () {
      for (var r = 0x17A5; r <= 0x17B3; r++) {
        expect(KhmerScript.classify(r), KhmerClass.independentVowel);
      }
      for (var r = 0x17B6; r <= 0x17C5; r++) {
        expect(KhmerScript.classify(r), KhmerClass.dependentVowel);
      }
      expect(KhmerScript.classify(0x17C9), KhmerClass.shifter);
      expect(KhmerScript.classify(0x17CA), KhmerClass.shifter);
      for (final r in [0x17C6, 0x17C7, 0x17CB, 0x17CC, 0x17D0]) {
        expect(KhmerScript.classify(r), KhmerClass.sign);
      }
      for (var r = 0x17E0; r <= 0x17E9; r++) {
        expect(KhmerScript.classify(r), KhmerClass.digit);
      }
    });
  });

  group('Khmer syllable rules', () {
    test('valid words and numerals', () {
      for (final w in [
        'ក្រ', 'គ្គ', 'ញ្ញ', 'ខ្ញុំ', 'សួស្តី', 'ស្ត្រី', 'ម៉ោង', 'ឥឡូវ', '១២៣',
      ]) {
        expect(KhmerScript.isWellFormed(w), isTrue, reason: w);
      }
    });

    test('invalid structures', () {
      expect(KhmerScript.isWellFormed('ក្'), isFalse);
      expect(KhmerScript.isWellFormed('ាក'), isFalse);
      expect(KhmerScript.isWellFormed('កាី'), isFalse); // two vowels
      expect(KhmerScript.isWellFormed('ក៉៊'), isFalse); // two shifters
      expect(KhmerScript.isWellFormed('១ា'), isFalse); // vowel on digit
      expect(KhmerScript.isWellFormed('ក\u17B4'), isFalse); // deprecated
    });
  });

  group('Khmer normalization', () {
    test('reorders shifter, vowel and sign', () {
      expect(KhmerNormalizer.normalize('ម\u17C4\u17C9ង'), 'ម\u17C9\u17C4ង');
      expect(KhmerNormalizer.normalize('ក\u17C6\u17BB'), 'ក\u17BB\u17C6');
    });

    test('keeps subscript order and drops zero-width marks', () {
      expect(KhmerNormalizer.normalize('ស្ត្រី'), 'ស្ត្រី');
      expect(KhmerNormalizer.normalize('ក\u200Bា'), 'កា');
    });

    test('cluster count and structure agreement', () {
      expect(KhmerNormalizer.clusterCount('ខ្ញុំ'), 1);
      expect(KhmerNormalizer.clusterCount('សួស្តី'), 2);
      expect(KhmerStructure.agreement('កខគឃង', 2), lessThan(1));
      expect(KhmerStructure.agreement('ក', 4), 1.0);
    });
  });

  group('StrokeGrouper.splitClusters', () {
    test('a mark above joins its base', () {
      final base = _s('b', [(0, 0), (40, 40)]);
      final mark = _s('m', [(10, -20), (22, -12)]);
      expect(StrokeGrouper.splitClusters([base, mark]), hasLength(1));
    });

    test('a narrow vowel stem beside a base joins it', () {
      final base = _s('b', [(0, 0), (40, 40)]);
      final stem = _s('s', [(46, 0), (52, 40)]);
      expect(StrokeGrouper.splitClusters([base, stem]), hasLength(1));
    });

    test('adjacent large characters stay separate', () {
      final a = _s('a', [(0, 0), (40, 40)]);
      final b = _s('b', [(52, 0), (92, 40)]);
      expect(StrokeGrouper.splitClusters([a, b]), hasLength(2));
    });

    test('write time breaks a spatial tie', () {
      final a = _s('a', [(0, 0), (40, 40)]);
      final b = _s('b', [(60, 0), (100, 40)]);
      final m = _s('m', [(42, -20), (54, -12)]);
      expect(
        StrokeGrouper.splitClusters([a, b, m]).first.map((s) => s.id),
        ['a', 'm'],
      );
      final timed = StrokeGrouper.splitClusters(
        [a, b, m],
        commitMs: {'a': 5000, 'b': 1000, 'm': 1000},
      );
      expect(timed.last.map((s) => s.id), ['b', 'm']);
    });
  });

  group('Controller splits weak Khmer into characters', () {
    late ToolSettings settings;
    late DrawingController c;
    late PageTextsController texts;
    var n = 0;

    setUp(() {
      n = 0;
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

    void diagonal(double x, double y) {
      c.beginStroke(pointer: 1, x: x, y: y, pressure: 1, timeMs: 0);
      c.extendStroke(pointer: 1, x: x + 20, y: y + 20, pressure: 1, timeMs: 16);
      c.endStroke(pointer: 1, x: x + 40, y: y + 40, pressure: 1, timeMs: 32);
    }

    test('two adjacent characters are recognized one by one', () async {
      final rec = _Scripted((strokes) {
        if (strokes.length > 1) {
          return const RecognizedText(
            'x',
            HandwritingLanguage.khmer,
            confidence: 0.2,
          );
        }
        return strokes.single.points.first.x < 40
            ? const RecognizedText('ក', HandwritingLanguage.khmer, confidence: 0.9)
            : const RecognizedText('ខ', HandwritingLanguage.khmer, confidence: 0.9);
      });
      final auto = AutoAlphabetController(
        drawing: c,
        texts: texts,
        recognizer: rec,
        language: () => HandwritingLanguage.auto,
        measure: (t, s) => (width: t.length * s * 0.5, height: s * 1.25),
        idleDelay: const Duration(milliseconds: 30),
        khmerExtraDelay: Duration.zero,
      );
      diagonal(10, 10);
      diagonal(60, 10);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(c.strokes, isEmpty);
      expect({for (final t in texts.texts) t.text}, {'ក', 'ខ'});
      auto.dispose();
    });
  });
}