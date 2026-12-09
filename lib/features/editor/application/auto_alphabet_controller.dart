import 'dart:async';
import 'dart:developer' as developer;
import 'dart:math' as math;

import 'package:uuid/uuid.dart';

import '../domain/handwriting_language.dart';
import '../domain/khmer_script.dart';
import '../domain/handwriting_recognizer.dart';
import '../domain/page_text.dart';
import '../domain/recognition_arbiter.dart';
import '../domain/stroke.dart';
import '../domain/stroke_grouper.dart';
import '../domain/stroke_selection.dart';
import '../domain/stroke_tool.dart';
import 'drawing_controller.dart';
import 'page_texts_controller.dart';

typedef TextMeasurer = ({double width, double height}) Function(
  String text,
  double fontSize,
);

typedef _Recognized = ({List<Stroke> strokes, String text});

typedef _Outcome = ({List<_Recognized> pieces, double score});

/// Auto Alphabet Pen: [idleDelay] after the pen is lifted (plus
/// [khmerExtraDelay] for Khmer, whose vowels and subscripts are drawn as
/// separate strokes), the ink is split into spatial groups, each group is
/// recognized, and the whole batch is replaced by handwriting-font text
/// boxes. One undo step restores all the ink and removes all the text.
class AutoAlphabetController {
  AutoAlphabetController({
    required this.drawing,
    required this.texts,
    required this.recognizer,
    required this.language,
    required this.measure,
    this.onMessage,
    this.idleDelay = const Duration(milliseconds: 700),
    this.khmerExtraDelay = const Duration(milliseconds: 450),
    this.maxDelay = const Duration(milliseconds: 2000),
    String Function()? idGenerator,
  }) : _newId = idGenerator ?? (() => const Uuid().v4()) {
    drawing.onStrokeBegan = _onBegan;
    drawing.onStrokeCommitted = _onCommitted;
  }

  /// Tune if the converted text looks too small or large against the ink.
  static const double fontScale = 1.15;
  static const double minFont = 18;
  static const double maxFont = 64;

  static const int maxRecognitions = 24;

  final DrawingController drawing;
  final PageTextsController texts;
  final HandwritingRecognizer recognizer;
  final HandwritingLanguage Function() language;
  final TextMeasurer measure;
  final void Function(String message)? onMessage;
  final Duration idleDelay;
  final Duration khmerExtraDelay;
  final Duration maxDelay;
  final String Function() _newId;
  final Stopwatch _clock = Stopwatch()..start();
  final Map<String, int> _commitMs = {};
  int _calls = 0;

  final List<String> _pending = [];
  Timer? _timer;
  int _token = 0;
  bool _disposed = false;
  bool _running = false;
  bool _rerun = false;

  /// Waits longer for slow writers: 2.2x the median pause between strokes.
  Duration get _delay {
    final base = language() == HandwritingLanguage.khmer
        ? idleDelay + khmerExtraDelay
        : idleDelay;
    final times = [for (final id in _pending) ?_commitMs[id]];
    if (times.length >= 3) {
      final gaps = <int>[];
      for (var i = 1; i < times.length; i++) {
        final g = times[i] - times[i - 1];
        if (g > 0 && g < 2500) gaps.add(g);
      }
      if (gaps.length >= 2) {
        gaps.sort();
        final adaptive = Duration(
          milliseconds: (gaps[gaps.length ~/ 2] * 2.2).round(),
        );
        if (adaptive > base) return adaptive > maxDelay ? maxDelay : adaptive;
      }
    }
    return base;
  }

  void _schedule() {
    _timer?.cancel();
    _timer = Timer(_delay, () => unawaited(_flush()));
  }

  void _onBegan() {
    if (drawing.tool != StrokeTool.autoPen) return;
    developer.log('Auto Alphabet: stroke began', name: 'editor.auto_alphabet');
    _timer?.cancel();
    _timer = null;
    _token++; // a result that is still being computed becomes stale
  }

  void _onCommitted(Stroke stroke) {
    developer.log(
      'Auto Alphabet: stroke committed id=${stroke.id}, shape=${stroke.shape}',
      name: 'editor.auto_alphabet',
    );
    if (stroke.tool != StrokeTool.autoPen) return;
    _commitMs[stroke.id] = _clock.elapsedMilliseconds;
    _pending.add(stroke.id);
    developer.log(
      'Auto Alphabet: pending=${_pending.length}',
      name: 'editor.auto_alphabet',
    );
    _schedule();
  }

  Future<void> _flush() async {
    _timer = null;
    if (_disposed) return;
    developer.log('Auto Alphabet: flush started', name: 'editor.auto_alphabet');
    if (_running) {
      _rerun = true;
      return;
    }
    _running = true;
    try {
      await _flushOnce();
    } catch (error, stack) {
      developer.log(
        'Auto Alphabet Pen failed',
        name: 'editor',
        error: error,
        stackTrace: stack,
      );
      onMessage?.call(
        error is HandwritingModelException
            ? error.message
            : 'Could not recognize handwriting. Please try again.',
      );
      // The original strokes remain on the page. Keep commits that arrived
      // while recognition was running for the next batch.
    } finally {
      _running = false;
      final again = _rerun;
      _rerun = false;
      if (again && !_disposed && _pending.isNotEmpty && _timer == null) {
        _schedule();
      }
    }
  }

  Future<void> _flushOnce() async {
    final token = _token;
    _calls = 0;

    final queued = List<String>.of(_pending);
    _pending.clear();
    final alive = {for (final s in drawing.strokes) s.id: s};
    _commitMs.removeWhere((id, _) => !alive.containsKey(id));
    final strokes = [
      for (final id in queued)
        if (alive[id] != null) alive[id]!,
    ];
    if (strokes.isEmpty) return;

    if (!recognizer.isSupported) {
      onMessage?.call('Auto Alphabet Pen needs Android or iOS.');
      return;
    }

    final recognized = <_Recognized>[];
    String? failure;
    final khmerLike = language() != HandwritingLanguage.english;
    for (final group in StrokeGrouper.group(
      strokes,
      profile: khmerLike ? GroupProfile.khmer : GroupProfile.latin,
    )) {
      List<_Recognized> pieces;
      try {
        pieces = (await _recognizeGroup(group)).pieces;
      } catch (error, stack) {
        developer.log(
          'Handwriting recognition failed',
          name: 'editor',
          error: error,
          stackTrace: stack,
        );
        failure = error is HandwritingModelException
            ? error.message
            : 'Could not recognize handwriting.';
        break;
      }
      if (_disposed) return;
      if (token != _token) {
        _queueForRetry(strokes);
        _rerun = true; // the user kept writing: redo with all strokes
        return;
      }
      recognized.addAll(pieces);
    }

    if (recognized.isNotEmpty) {
      if (!_convert(recognized)) {
        _queueForRetry([for (final g in recognized) ...g.strokes]);
        _rerun = true;
      }
    } else if (failure == null) {
      onMessage?.call('No handwriting was recognized. Your ink was kept.');
    }
    if (failure != null) onMessage?.call(failure);
  }

  Future<RecognizedText?> _recognizeOne(List<Stroke> group) {
    _calls++;
    return recognizer.recognize(
      group,
      language: language(),
      onStatus: (message) {
        developer.log(
          'Auto Alphabet model: $message',
          name: 'editor.auto_alphabet',
        );
        onMessage?.call(message);
      },
    );
  }

  /// Null when the result is empty, too uncertain, or in the wrong script
  /// for an explicitly chosen language: the ink is then kept.
  String? _accepted(RecognizedText? r) {
    if (r == null || r.confidence < RecognitionPolicy.minConfidence) {
      return null;
    }
    final text = r.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return null;
    switch (language()) {
      case HandwritingLanguage.english:
        if (KhmerScript.ratio(text) > 0) return null;
      case HandwritingLanguage.khmer:
        if (!KhmerScript.isMostlyKhmer(text)) return null;
      case HandwritingLanguage.auto:
        break;
    }
    return text;
  }

  bool _canSplit(List<Stroke> group) =>
      language() != HandwritingLanguage.english &&
      group.length > 1 &&
      _calls < maxRecognitions;

  /// Word columns first, then single characters.
  List<List<Stroke>> _split(List<Stroke> group) {
    final cols = StrokeGrouper.splitColumns(group);
    if (cols.length > 1) return cols;
    return StrokeGrouper.splitClusters(group, commitMs: _commitMs);
  }

  /// Keeps the whole result when it is confident. Otherwise tries smaller
  /// parts and uses them only if they cover the ink with higher confidence.
  Future<_Outcome> _recognizeGroup(List<Stroke> group) async {
    final whole = await _recognizeOne(group);
    final text = _accepted(whole);
    final wholeScore = text == null ? 0.0 : whole!.confidence;
    final _Outcome single = (
      pieces: text == null
          ? const <_Recognized>[]
          : <_Recognized>[(strokes: group, text: text)],
      score: wholeScore,
    );
    if (wholeScore >= RecognitionPolicy.splitBelow || !_canSplit(group)) {
      return single;
    }
    final parts = _split(group);
    if (parts.length < 2) return single;

    final pieces = <_Recognized>[];
    var weighted = 0.0;
    for (final part in parts) {
      final sub = await _recognizeGroup(part);
      pieces.addAll(sub.pieces);
      weighted += sub.score * part.length;
    }
    final score = weighted / group.length;
    return score > wholeScore ? (pieces: pieces, score: score) : single;
  }

  void _queueForRetry(Iterable<Stroke> strokes) {
    final queued = _pending.toSet();
    for (final stroke in strokes) {
      if (queued.add(stroke.id)) _pending.add(stroke.id);
    }
  }

  PageText _boxFor(_Recognized g) {
    final b = StrokeSelection.pointBoundsOf(g.strokes)!;
    final inkW = b.right - b.left;
    final inkH = b.bottom - b.top;

    var font = inkH * fontScale;
    final unit = measure(g.text, 100).width / 100; // width per font unit
    if (unit > 0 && inkW > 0) font = math.min(font, inkW / unit);
    font = font.clamp(minFont, maxFont).toDouble();

    final m = measure(g.text, font);
    const inner = PageTextsController.innerPadding;
    final w = m.width + inner * 2 + 6;
    final h = m.height + inner * 2;
    final cy = (b.top + b.bottom) / 2;

    return PageText(
      id: _newId(),
      text: g.text,
      x: b.left - inner,
      y: cy - h / 2,
      width: w,
      height: h,
      colorValue: g.strokes.last.colorValue,
      fontSize: font,
      handwriting: true,
    );
  }

  /// All groups are swapped in one undo step.
  bool _convert(List<_Recognized> groups) {
    developer.log(
      'Auto Alphabet: convert ${groups.length} group(s)',
      name: 'editor.auto_alphabet',
    );
    final boxes = [for (final g in groups) _boxFor(g)];
    final ids = {
      for (final g in groups)
        for (final s in g.strokes) s.id,
    };

    final done = drawing.replaceWithSideEffect(
      ids,
      onApply: () {
        for (final box in boxes) {
          developer.log(
            'Auto Alphabet: texts.insert ${box.id}',
            name: 'editor.auto_alphabet',
          );
          texts.insert(box);
        }
      },
      onRevert: () {
        for (final box in boxes) {
          texts.removeById(box.id);
        }
      },
    );
    return done;
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (drawing.onStrokeBegan == _onBegan) drawing.onStrokeBegan = null;
    if (drawing.onStrokeCommitted == _onCommitted) {
      drawing.onStrokeCommitted = null;
    }
  }
}