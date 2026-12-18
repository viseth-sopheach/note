import 'dart:async';
import 'dart:collection';
import 'dart:developer' as developer;
import 'dart:math' as math;
import 'dart:ui' show Offset, Rect, Size;

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../domain/page_image.dart';
import '../domain/page_repository.dart';
import '../domain/stroke.dart';

enum ImageCorner { topLeft, topRight, bottomLeft, bottomRight }

/// Images of one page: selection, move, resize, delete and debounced saving.
/// Images always stay fully inside the paper.
class PageImagesController extends ChangeNotifier {
  factory PageImagesController({
    required PageRepository repository,
    required String notebookId,
    required int pageIndex,
    required Size pageSize,
    List<PageImage> initial = const [],
    Duration delay = const Duration(milliseconds: 600),
    Duration retryDelay = const Duration(seconds: 5),
    String Function()? idGenerator,
  }) => PageImagesController._(
    repository: repository,
    notebookId: notebookId,
    pageIndex: pageIndex,
    pageSize: pageSize,
    initial: initial,
    delay: delay,
    retryDelay: retryDelay,
    idGenerator: idGenerator,
  );

  PageImagesController._({
    required this._repository,
    required this.notebookId,
    required this.pageIndex,
    required this.pageSize,
    List<PageImage> initial = const [],
    this.delay = const Duration(milliseconds: 600),
    this.retryDelay = const Duration(seconds: 5),
    String Function()? idGenerator,
  }) : _newId = idGenerator ?? (() => const Uuid().v4()) {
    _images = [for (final i in initial) _normalized(i)];
  }

  static const double minSide = 48;

  /// Handle radius; also the extra area around the selection that is grabbed.
  static const double handleReach = 16;
  static const double _initialFraction = 0.6;

  static const double stickyWidth = 230;
  static const double stickyHeight = 180;

  final PageRepository _repository;
  final String notebookId;
  final Size pageSize;
  final Duration delay;
  final Duration retryDelay;
  final String Function() _newId;

  /// Changes when pages before this one are added or deleted.
  int pageIndex;

  late List<PageImage> _images;
  String? _selectedId;
  bool _interacting = false;
  List<PageImage>? _interactionBefore;
  final List<List<PageImage>> _undo = [];
  final List<List<PageImage>> _redo = [];
  bool _dirty = false;
  bool _closed = false;
  Timer? _timer;
  Future<void> _tail = Future<void>.value();

  List<PageImage> get images => UnmodifiableListView(_images);
  String? get selectedId => _selectedId;
  bool get interacting => _interacting;
  bool get hasUnsavedChanges => _dirty;
  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  PageImage? get selected {
    final i = _indexOf(_selectedId);
    return i < 0 ? null : _images[i];
  }

  // ---- Editing ----

  /// Adds an image centered on [center] (paper units) and selects it.
  PageImage add({
    required String path,
    required Size natural,
    required Offset center,
  }) {
    if (natural.width <= 0 || natural.height <= 0) {
      throw ArgumentError.value(natural, 'natural', 'Must be positive');
    }
    final fit = math.min(
      1.0,
      math.min(
        pageSize.width * _initialFraction / natural.width,
        pageSize.height * _initialFraction / natural.height,
      ),
    );
    var w = natural.width * fit;
    var h = natural.height * fit;
    final shortest = math.min(w, h);
    if (shortest < minSide) {
      w *= minSide / shortest;
      h *= minSide / shortest;
    }
    w = _bound(w, minSide, pageSize.width);
    h = _bound(h, minSide, pageSize.height);

    final before = List<PageImage>.of(_images);
    final image = PageImage(
      id: _newId(),
      path: path,
      x: _bound(center.dx - w / 2, 0, pageSize.width - w),
      y: _bound(center.dy - h / 2, 0, pageSize.height - h),
      width: w,
      height: h,
      inkWidth: w,
      inkHeight: h,
    );
    _images.add(image);
    _selectedId = image.id;
    _record(before);
    _markChanged();
    return image;
  }

  /// Adds a blank sticky note centered on [center] and selects it.
  PageImage addSticky({required Offset center, required int colorValue}) {
    final w = math.min(stickyWidth, pageSize.width);
    final h = math.min(stickyHeight, pageSize.height);
    final before = List<PageImage>.of(_images);
    final note = PageImage(
      id: _newId(),
      path: '',
      x: _bound(center.dx - w / 2, 0, pageSize.width - w),
      y: _bound(center.dy - h / 2, 0, pageSize.height - h),
      width: w,
      height: h,
      inkWidth: w,
      inkHeight: h,
      stickyColorValue: colorValue,
    );
    _images.add(note);
    _selectedId = note.id;
    _record(before);
    _markChanged();
    return note;
  }

  void select(String? id) {
    if (_selectedId == id) return;
    if (id != null && _indexOf(id) < 0) return;
    _selectedId = id;
    notifyListeners();
  }

  void beginInteraction() {
    if (_interacting) return;
    _interacting = true;
    _interactionBefore = List<PageImage>.of(_images);
    notifyListeners();
  }

  void endInteraction() {
    if (!_interacting) return;
    _interacting = false;
    _images = [for (final i in _images) _normalized(i)];
    final before = _interactionBefore;
    _interactionBefore = null;
    if (before != null && !_sameImages(before, _images)) _record(before);
    notifyListeners();
  }

  // ---- Position, z-order, cross-page ----

  void updatePosition(String id, Offset newPosition, {bool clamp = true}) {
    final i = _indexOf(id);
    if (i < 0) return;
    final img = _images[i];
    final x = clamp
        ? _bound(newPosition.dx, 0, pageSize.width - img.width)
        : newPosition.dx;
    final y = clamp
        ? _bound(newPosition.dy, 0, pageSize.height - img.height)
        : newPosition.dy;
    if (x == img.x && y == img.y) return;
    _images[i] = img.copyWith(x: x, y: y);
    _markChanged();
  }

  void moveBy(String id, double dx, double dy, {bool clamp = true}) {
    final i = _indexOf(id);
    if (i < 0) return;
    updatePosition(
      id,
      Offset(_images[i].x + dx, _images[i].y + dy),
      clamp: clamp,
    );
  }

  void bringToFront(String id) {
    final i = _indexOf(id);
    if (i < 0 || i == _images.length - 1) return;
    final before = List<PageImage>.of(_images);
    _images.add(_images.removeAt(i));
    _record(before);
    _markChanged();
  }

  Rect? rectOf(String id) {
    final i = _indexOf(id);
    return i < 0 ? null : _rect(_images[i]);
  }

  PageImage? detach(String id) {
    final i = _indexOf(id);
    if (i < 0) return null;
    final img = _images.removeAt(i);
    if (_selectedId == id) _selectedId = null;
    _interacting = false;
    _interactionBefore = null;
    for (final s in [..._undo, ..._redo]) {
      s.removeWhere((e) => e.id == id);
    }
    _markChanged();
    return img;
  }

  void attach(PageImage img) {
    _images
      ..removeWhere((e) => e.id == img.id)
      ..add(_normalized(img));
    _selectedId = img.id;
    _markChanged();
  }

  /// Resizes from [corner] keeping the opposite corner fixed and the aspect
  /// ratio unchanged. [dx] and [dy] are drag deltas in paper units.
  void resizeBy(String id, ImageCorner corner, double dx, double dy) {
    final i = _indexOf(id);
    if (i < 0) return;
    final img = _images[i];
    final left =
        corner == ImageCorner.topLeft || corner == ImageCorner.bottomLeft;
    final top = corner == ImageCorner.topLeft || corner == ImageCorner.topRight;

    final fromX = left ? -dx : dx;
    final fromY = (top ? -dy : dy) * img.aspect;
    final availW = left ? img.x + img.width : pageSize.width - img.x;
    final availH = top ? img.y + img.height : pageSize.height - img.y;
    final maxW = math.min(availW, availH * img.aspect);
    final minW = math.min(minSide * math.max(1, img.aspect), maxW);

    final w = _bound(img.width + (fromX + fromY) / 2, minW, maxW);
    final h = w / img.aspect;
    if (w == img.width) return;

    _images[i] = img.copyWith(
      x: left ? img.x + img.width - w : img.x,
      y: top ? img.y + img.height - h : img.y,
      width: w,
      height: h,
    );
    _markChanged();
  }

  /// Free resize (width and height independently) from an edge or corner.
  /// [fx], [fy] are -1 (left/top), 1 (right/bottom) or 0. Used by sticky notes.
  void resizeFree(String id, int fx, int fy, double dx, double dy) {
    final i = _indexOf(id);
    if (i < 0) return;
    final img = _images[i];
    var x = img.x, y = img.y, w = img.width, h = img.height;

    if (fx != 0) {
      final avail = fx < 0 ? img.x + img.width : pageSize.width - img.x;
      w = _bound(img.width + fx * dx, math.min(minSide, avail), avail);
      if (fx < 0) x = img.x + img.width - w;
    }
    if (fy != 0) {
      final avail = fy < 0 ? img.y + img.height : pageSize.height - img.y;
      h = _bound(img.height + fy * dy, math.min(minSide, avail), avail);
      if (fy < 0) y = img.y + img.height - h;
    }
    if (w == img.width && h == img.height) return;

    _images[i] = img.copyWith(x: x, y: y, width: w, height: h);
    _markChanged();
  }

  void deleteSelected() {
    final i = _indexOf(_selectedId);
    if (i < 0) return;
    final before = List<PageImage>.of(_images);
    _images.removeAt(i);
    _selectedId = null;
    _interacting = false;
    _record(before);
    _markChanged();
  }

  void removeById(String id) {
    final i = _indexOf(id);
    if (i < 0) return;
    final before = List<PageImage>.of(_images);
    _images.removeAt(i);
    if (_selectedId == id) _selectedId = null;
    _record(before);
    _markChanged();
  }

  void setStrokes(String id, List<Stroke> strokes) {
    final i = _indexOf(id);
    if (i < 0) return;
    _images[i] = _images[i].copyWith(strokes: List.unmodifiable(strokes));
    _markChanged();
  }

  // ---- Hit testing (paper units) ----

  PageImage? imageAt(Offset p) {
    for (var i = _images.length - 1; i >= 0; i--) {
      if (_rect(_images[i]).contains(p)) return _images[i];
    }
    return null;
  }

  bool hitsSelectedChrome(Offset p) {
    final s = selected;
    return s != null && _rect(s).inflate(handleReach).contains(p);
  }

  /// True when a pointer-down at [p] belongs to an image, not to drawing.
  bool claims(
    Offset p, {
    required bool selectToolActive,
    bool claimInk = false,
  }) =>
      hitsSelectedChrome(p) ||
      ((selectToolActive || claimInk) && imageAt(p) != null);

  bool undo() {
    if (_undo.isEmpty) return false;
    _redo.add(List<PageImage>.of(_images));
    _images = _undo.removeLast();
    _restoreSelection();
    _markChanged();
    return true;
  }

  bool redo() {
    if (_redo.isEmpty) return false;
    _undo.add(List<PageImage>.of(_images));
    _images = _redo.removeLast();
    _restoreSelection();
    _markChanged();
    return true;
  }

  void _restoreSelection() {
    if (_indexOf(_selectedId) < 0) _selectedId = null;
  }

  void _record(List<PageImage> before) {
    if (_interacting) {
      _interactionBefore ??= before;
      return;
    }
    _undo.add(before);
    if (_undo.length > 100) _undo.removeAt(0);
    _redo.clear();
  }

  static bool _sameImages(List<PageImage> a, List<PageImage> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  // ---- Saving ----

  void _markChanged() {
    _dirty = true;
    notifyListeners();
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(flush()));
  }

  /// Saves now when there are unsaved changes. Saves never overlap.
  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    if (!_dirty) return _tail;

    _dirty = false;
    final snapshot = List<PageImage>.of(_images);
    final index = pageIndex;
    return _tail = _tail.then((_) => _write(snapshot, index));
  }

  Future<void> _write(List<PageImage> snapshot, int index) async {
    try {
      await _repository.saveImages(notebookId, snapshot, pageIndex: index);
    } catch (error, stack) {
      developer.log(
        'Saving page images failed',
        name: 'editor',
        error: error,
        stackTrace: stack,
      );
      _dirty = true;
      if (!_closed) {
        _timer?.cancel();
        _timer = Timer(retryDelay, () => unawaited(flush()));
      }
    }
  }

  /// Saves pending changes, then points the controller at a new page index.
  Future<void> rebind(int index) async {
    if (pageIndex == index) return;
    await flush();
    pageIndex = index;
  }

  /// Saves pending changes and releases the controller.
  Future<void> close() async {
    _closed = true;
    _timer?.cancel();
    await flush();
    dispose();
  }

  // ---- Helpers ----

  int _indexOf(String? id) =>
      id == null ? -1 : _images.indexWhere((i) => i.id == id);

  Rect _rect(PageImage i) => Rect.fromLTWH(i.x, i.y, i.width, i.height);

  static double _bound(double v, double lo, double hi) =>
      hi < lo ? lo : v.clamp(lo, hi).toDouble();

  /// Forces loaded data to fit on the paper.
  PageImage _normalized(PageImage i) {
    final scale = math.min(
      1.0,
      math.min(pageSize.width / i.width, pageSize.height / i.height),
    );
    final w = i.width * scale;
    final h = i.height * scale;
    return PageImage(
      id: i.id,
      path: i.path,
      x: _bound(i.x, 0, pageSize.width - w),
      y: _bound(i.y, 0, pageSize.height - h),
      width: w,
      height: h,
      inkWidth: i.inkWidth > 0 ? i.inkWidth : w,
      inkHeight: i.inkHeight > 0 ? i.inkHeight : h,
      strokes: List.unmodifiable(i.strokes),
      stickyColorValue: i.stickyColorValue,
    );
  }
}
