import '../domain/page_text.dart';
import 'drawing_controller.dart';
import 'page_texts_controller.dart';
import 'tool_settings.dart';

/// Keeps an independent, page-local drawing history for each sticky note.
/// Stroke coordinates are stored in the note's own unscaled coordinate space.
class StickyInkControllers {
  StickyInkControllers({
    required this.texts,
    required this.settings,
    required this.undoLimit,
  }) {
    texts.addListener(_removeDeletedNotes);
  }

  final PageTextsController texts;
  final ToolSettings settings;
  final int undoLimit;
  final Map<String, DrawingController> _controllers = {};
  final Map<String, void Function()> _listeners = {};
  final Map<String, int> _revisions = {};
  DrawingController controllerFor(PageText note) {
    assert(note.sticky);
    final existing = _controllers[note.id];
    if (existing != null) return existing;

    final controller = DrawingController(
      settings: settings,
      undoLimit: undoLimit,
    )..replaceStrokes(note.stickyStrokes);
    _revisions[note.id] = controller.revision;
    controller.onStrokeBegan = () => texts.select(note.id);
    void saveWhenChanged() {
      final revision = controller.revision;
      if (revision == _revisions[note.id]) return;
      _revisions[note.id] = revision;
      texts.setStickyStrokes(note.id, controller.strokes);
    }

    _controllers[note.id] = controller;
    _listeners[note.id] = saveWhenChanged;
    controller.addListener(saveWhenChanged);
    return controller;
  }

  void _removeDeletedNotes() {
    final existing = {for (final text in texts.texts) text.id};
    final removed = _controllers.keys
        .where((id) => !existing.contains(id))
        .toList();
    for (final id in removed) {
      final controller = _controllers.remove(id)!;
      controller.removeListener(_listeners.remove(id)!);
      _revisions.remove(id);
      controller.dispose();
    }
  }

  void dispose() {
    texts.removeListener(_removeDeletedNotes);
    for (final entry in _controllers.entries) {
      entry.value.removeListener(_listeners[entry.key]!);
      entry.value.dispose();
    }
    _controllers.clear();
    _listeners.clear();
    _revisions.clear();
  }
}
