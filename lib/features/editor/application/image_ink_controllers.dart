import 'drawing_controller.dart';
import 'page_images_controller.dart';
import '../domain/page_image.dart';
import 'tool_settings.dart';

/// Maintains one local ink history per placed image.
class ImageInkControllers {
  ImageInkControllers({
    required this.images,
    required this.settings,
    required this.undoLimit,
  }) {
    images.addListener(_prune);
  }

  final PageImagesController images;
  final ToolSettings settings;
  final int undoLimit;
  final Map<String, DrawingController> _items = {};
  final Map<String, void Function()> _listeners = {};
  final Map<String, int> _revisions = {};

  DrawingController controllerFor(PageImage image) {
    final id = image.id;
    return _items.putIfAbsent(id, () {
      final controller = DrawingController(
        settings: settings,
        undoLimit: undoLimit,
      )..replaceStrokes(image.strokes);
      _revisions[id] = controller.revision;
      controller.onStrokeBegan = () => images.select(id);
      void persist() {
        if (_revisions[id] == controller.revision) return;
        _revisions[id] = controller.revision;
        images.setStrokes(id, controller.strokes);
      }

      _listeners[id] = persist;
      controller.addListener(persist);
      return controller;
    });
  }

  void _prune() {
    final ids = {for (final image in images.images) image.id};
    for (final id in _items.keys.where((id) => !ids.contains(id)).toList()) {
      final c = _items.remove(id)!;
      c.removeListener(_listeners.remove(id)!);
      _revisions.remove(id);
      c.dispose();
    }
  }

  void dispose() {
    images.removeListener(_prune);
    for (final entry in _items.entries) {
      entry.value.removeListener(_listeners[entry.key]!);
      entry.value.dispose();
    }
    _items.clear();
    _listeners.clear();
    _revisions.clear();
  }
}
