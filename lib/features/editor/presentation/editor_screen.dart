import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:uuid/uuid.dart';

import '../../../app/glass/glass_button.dart';
import '../../../app/glass/glass_dialog.dart';
import '../../../app/glass/glass_list_tile.dart';
import '../../../app/glass/glass_menu.dart';
import '../../../app/glass/glass_theme.dart';
import '../../../app/routes.dart';
import '../../library/application/favorites.dart';
import '../../library/application/library_providers.dart';
import '../../library/domain/paper_template.dart';
import '../../library/presentation/dialogs/confirm_delete_dialog.dart';
import '../../settings/application/settings_providers.dart';
import '../../settings/domain/editor_position.dart';
import '../../settings/domain/settings_repository.dart';
import '../../sharing/application/sharing_providers.dart';
import '../../sharing/presentation/export_options_dialog.dart';
import '../application/auto_alphabet_controller.dart';
import '../application/autosave_controller.dart';
import '../application/canvas_motion.dart';
import '../application/drawing_controller.dart';
import '../application/editor_providers.dart';
import '../application/measure_controller.dart';
import '../application/page_images_controller.dart';
import '../application/image_ink_controllers.dart';
import '../application/page_objects_adapter.dart';
import '../application/page_texts_controller.dart';
import '../application/sticky_ink_controllers.dart';
import '../application/tool_settings.dart';
import '../domain/page_image.dart';
import '../domain/page_layout.dart';
import '../domain/page_repository.dart';
import '../domain/page_text.dart';
import '../domain/shape_choice.dart';
import '../domain/stroke.dart';
import '../domain/stroke_tool.dart';
import 'dialogs/page_layout_sheet.dart';
import 'dialogs/paper_template_dialog.dart';
import 'drawing/drawing_surface.dart';
import 'drawing/eraser_cursor_layer.dart';
import 'drawing/image_layer.dart';
import 'drawing/ink_layers.dart';
import 'drawing/laser_layer.dart';
import 'drawing/page_text_style.dart';
import 'drawing/selection_layer.dart';
import 'drawing/sticky_ink_painter.dart';
import 'drawing/text_layer.dart';
import 'dual_document_screen.dart';
import 'editor_stack.dart';
import 'gestures/one_finger_double_tap.dart';
import 'gestures/stylus_gate.dart';
import 'gestures/two_finger_double_tap.dart';
import 'gestures/two_finger_scroll_guard.dart';
import 'measure/measure_overlay.dart';
import 'panels/pages_panel.dart';
import 'paper/page_metrics.dart';
import 'paper/paper_colors.dart';
import 'paper/paper_painter.dart';
import 'paper/paper_view.dart';
import 'paper/pdf_page_layer.dart';
import 'toolbar/floating_toolbar.dart';
import 'toolbar/ink_palette.dart';
import 'toolbar/selection_action_bar.dart';
import 'toolbar/tool_icons.dart';
import 'widgets/web_scrollbar.dart';
import 'widgets/zoom_badge.dart';

class EditorScreen extends ConsumerStatefulWidget {
  const EditorScreen({super.key, required this.notebookId});

  final String notebookId;

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  final GlobalKey<_EditorCanvasState> _canvasKey =
      GlobalKey<_EditorCanvasState>();

  @override
  Widget build(BuildContext context) {
    final notebook = ref.watch(notebookProvider(widget.notebookId));

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: notebook.when(
          data: (value) {
            if (value == null) {
              return const Center(child: Text('Notebook not found'));
            }

            return _EditorCanvas(
              key: _canvasKey,
              notebookId: widget.notebookId,
              template: value.template,
              title: value.title,
              folderId: value.folderId,
              pdfPath: value.pdfPath,
            );
          },
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, stack) =>
              const Center(child: Text('Could not open this notebook.')),
        ),
      ),
    );
  }
}

class _PageClip {
  const _PageClip({
    required this.template,
    required this.imagePath,
    required this.strokes,
    required this.images,
    required this.texts,
  });

  final PaperTemplate template;
  final String? imagePath;
  final List<Stroke> strokes;
  final List<PageImage> images;
  final List<PageText> texts;
}

/// One cross-page move. Per-page history cannot undo it, so it has its own
/// entry. Valid until the next edit on any page.
class _Transfer {
  const _Transfer({required this.undo, required this.redo});
  final VoidCallback undo;
  final VoidCallback redo;
}

class _PageSession {
  _PageSession({
    required this.index,
    required this.controller,
    required this.template,
    required this.imagePath,
    required this.images,
    required this.imageInk,
    required this.texts,
    required this.stickyInk,
    required this.autoAlphabet,
    required this.autosave,
  });

  int index;

  final DrawingController controller;
  final PaperTemplate template;
  final String? imagePath;
  final PageImagesController images;
  final ImageInkControllers imageInk;
  final PageTextsController texts;
  final StickyInkControllers stickyInk;
  final AutoAlphabetController autoAlphabet;

  AutosaveController autosave;

  void close() {
    autoAlphabet.dispose();
    stickyInk.dispose();
    imageInk.dispose();
    unawaited(autosave.dispose());
    unawaited(images.close());
    unawaited(texts.close());
    controller.dispose();
  }
}

class _EditorCanvas extends ConsumerStatefulWidget {
  const _EditorCanvas({
    super.key,
    required this.notebookId,
    required this.template,
    required this.title,
    this.folderId,
    this.pdfPath,
  });

  final String notebookId;
  final PaperTemplate template;
  final String title;
  final String? folderId;
  final String? pdfPath;

  @override
  ConsumerState<_EditorCanvas> createState() => _EditorCanvasState();
}

class _EditorCanvasState extends ConsumerState<_EditorCanvas>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  static const double _pad = 24;
  static const double _margin = 88;

  /// Paper width never drops below this fraction of the viewport width.
  static const double _minPaperWidthFraction = 0.15;

  /// Maximum zoom, relative to fit-to-width (100%): 500%.
  static const double _maxZoomMultiplier = 5.0;

  static const double _doubleTapZoomFraction = 0.98;

  static _PageClip? _pageClip;

  /// Space kept below the last page so the New Page card never covers it.
  static double get _bottomInset => NewPageCard.height + 32;

  static double get _cellH => kCellSize.height;

  static const String _highlightAction = 'highlight';
  static const String _colorAction = 'color';
  static const int _removeFill = 0;

  late final ToolSettings _settings;
  late final SettingsRepository _settingsRepository;
  late final bool _rememberPosition;

  late final CanvasMotion _view;

  final MeasureController _measure = MeasureController();

  final TransformationController _transform = TransformationController();

  final ValueNotifier<bool> _scrolling = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _atBottom = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _zoomAllowed = ValueNotifier<bool>(true);
  final ValueNotifier<bool> _twoFingerScroll = ValueNotifier<bool>(false);

  final ValueNotifier<double> _zoomRatio = ValueNotifier<double>(1);
  final ValueNotifier<bool> _zoomVisible = ValueNotifier<bool>(false);

  Timer? _idleTimer;
  Timer? _snapTimer;
  Timer? _hudTimer;

  bool _pinched = false;

  double _lastTy = 0;
  double _lastScale = 1;

  final List<_PageSession> _sessions = [];

  late final PageRepository _repository;

  PdfDocument? _pdf;

  bool _loading = true;
  bool _failed = false;
  bool _busy = false;
  bool _fitted = false;
  bool _textMode = false;
  bool _stickyMode = false;
  int _stickyColorValue = 0xFFFFF3A6;

  int _activeIndex = 0;
  int _firstVisible = 0;
  int _lastVisible = 0;

  double _viewportW = 600;
  double _viewportH = 600;

  bool _fingerDraws =
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  late PageLayout _layout;
  final ValueNotifier<int> _currentPage = ValueNotifier<int>(0);
  bool _pagesOpen = false;

  _PageSession? _raised; // page whose element is being dragged
  _Transfer? _undoTransfer; // last cross-page move, undoable once
  _Transfer? _redoTransfer;
  bool _transferring = false; // true while a transfer mutates controllers

  Matrix4? _frozen; // transform captured when the stylus touches down

  int get _cols => _layout.columns;
  int get _lead => _layout.leading;
  int get _rows => ((_sessions.length + _lead) / _cols).ceil();
  double get _contentWidth => kCellSize.width * _cols + _pad * 2;
  double get _contentHeight => _pad * 2 + _rows * _cellH;
  double get _fitSpan => kCellSize.width * _cols - kBleedX * 2;
  double get _baseScale => _viewportW / _fitSpan; // 100% = fit all columns

  DrawingController get _active => _sessions[_activeIndex].controller;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    _transform.addListener(_keepCentered);
    _transform.addListener(_onTransform);

    StylusGate.attach();
    StylusGate.active.addListener(_onStylusActive);
    StylusGate.contact.addListener(_onStylusContact);

    _view = CanvasMotion(
      vsync: this,
      transform: _transform,
      clamp: _clampTranslation,
      reduceMotion: () => MediaQuery.maybeDisableAnimationsOf(context) ?? false,
    );

    _repository = ref.read(pageRepositoryProvider);

    _settingsRepository = ref.read(settingsRepositoryProvider);

    final saved = ref.read(appSettingsProvider);

    _layout = saved.pageLayout;

    _rememberPosition = saved.rememberPosition;

    _settings = ToolSettings(
      tool: saved.defaultTool,
      penColorValue: saved.penColorValue,
      penWidth: saved.penWidth,
      highlighterColorValue: saved.highlighterColorValue,
      highlighterWidth: saved.highlighterWidth,
      shapeRecognition: saved.shapeRecognition,
    );

    unawaited(_load());
  }

  // ------------------------------------------------------------
  // Canvas transformation
  // ------------------------------------------------------------

  void _updateVisibleRange() {
    if (!mounted || _sessions.isEmpty) return;
    final m = _transform.value;
    final scale = m.storage[0];
    final top = -m.storage[13] / scale;
    final bottom = (_viewportH - m.storage[13]) / scale;
    final loRow = (((top - _pad) / _cellH).floor() - 1).clamp(0, _rows - 1);
    final hiRow = (((bottom - _pad) / _cellH).floor() + 1).clamp(0, _rows - 1);
    final lo = (loRow * _cols - _lead).clamp(0, _sessions.length - 1);
    final hi = (hiRow * _cols + _cols - 1 - _lead).clamp(
      0,
      _sessions.length - 1,
    );
    if (lo == _firstVisible && hi == _lastVisible) return;
    setState(() {
      _firstVisible = lo;
      _lastVisible = hi;
    });
  }

  void _onTransform() {
    if (!_fitted || _sessions.isEmpty) return;

    _updateVisibleRange();
    _currentPage.value = _visiblePage;

    final m = _transform.value;

    final scale = m.storage[0];
    final ty = m.storage[13];

    final scaleChanged = (scale - _lastScale).abs() > 0.001;
    if (scaleChanged) _showZoomHud(scale / _baseScale);

    final moved = (ty - _lastTy).abs() > 0.5 || scaleChanged;

    _lastTy = ty;
    _lastScale = scale;

    if (scaleChanged && _active.hasSelection) {
      _active.refreshView();
    }

    final scaledH = _contentHeight * scale;

    final fits = scaledH + 2 * _margin <= _viewportH;

    final lowest = math.min(
      _margin,
      _viewportH - scaledH - _margin - _bottomInset,
    );

    _atBottom.value = fits || ty <= lowest + 8;

    if (!moved) return;

    _snapTimer?.cancel();
    _snapTimer = Timer(const Duration(milliseconds: 180), _snapToBottom);

    _scrolling.value = true;

    _idleTimer?.cancel();

    _idleTimer = Timer(
      const Duration(milliseconds: 1400),
      () => _scrolling.value = false,
    );
  }

  Offset _clampTranslation(Offset t, double scale) {
    final scaledW = _contentWidth * scale;
    final scaledH = _contentHeight * scale;

    final double x;
    if (scale <= _baseScale * 1.0001) {
      x = (_viewportW - scaledW) / 2;
    } else {
      final left = (_pad + kBleedX) * scale;
      final right = (_contentWidth - _pad - kBleedX) * scale;
      x = t.dx.clamp(_viewportW - right, -left).toDouble();
    }

    final y = scaledH + 2 * _margin <= _viewportH
        ? (_viewportH - scaledH) / 2
        : _clampTy(t.dy, scale);

    return Offset(x, y);
  }

  void _keepCentered() {
    if (_sessions.isEmpty) return;

    // While the stylus touches, the paper cannot move, even if the
    // InteractiveViewer already accepted a pan before the rebuild landed.
    final frozen = _frozen;
    if (frozen != null) {
      if (_transform.value != frozen) _transform.value = frozen;
      return;
    }

    final m = _transform.value;
    final raw = m.storage[0];
    final scale = raw.clamp(_minScale, _maxScale).toDouble();

    final target = _clampTranslation(
      Offset(m.storage[12], m.storage[13]),
      scale,
    );

    if ((scale - raw).abs() < 1e-6 &&
        (target.dx - m.storage[12]).abs() < 0.5 &&
        (target.dy - m.storage[13]).abs() < 0.5) {
      return;
    }

    _setTransform(scale, target.dx, target.dy);
  }

  double _scale() => _transform.value.storage[0];

  // ------------------------------------------------------------
  // Canvas motion and scrolling
  // ------------------------------------------------------------

  double get _minScale => _viewportW * _minPaperWidthFraction / _fitSpan;
  double get _maxScale => _baseScale * _maxZoomMultiplier;
  double get _fitScale => _baseScale;
  double get _paperFitScale => _baseScale * _doubleTapZoomFraction;

  void _showZoomHud(double ratio) {
    _zoomRatio.value = ratio;
    _zoomVisible.value = true;
    _hudTimer?.cancel();
    _hudTimer = Timer(
      const Duration(milliseconds: 900),
      () => _zoomVisible.value = false,
    );
  }

  void _zoomAt(Offset focal, double factor) {
    _view.zoomAt(focal, factor, minScale: _minScale, maxScale: _maxScale);
  }

  void _animateZoom(double target) {
    final m = _transform.value;
    final s = m.storage[0];
    final f = Offset(_viewportW / 2, _viewportH / 2);
    final sx = (f.dx - m.storage[12]) / s;
    final sy = (f.dy - m.storage[13]) / s;
    _view.animateTo(
      scale: target,
      translation: _clampTranslation(
        Offset(f.dx - sx * target, f.dy - sy * target),
        target,
      ),
    );
  }

  /// Two-finger double tap: fit to width, or 2x when already fitted.
  void _fitToWidth() {
    if (!_fitted || _sessions.isEmpty) return;
    final fit = _paperFitScale;
    final atFit = (_scale() - fit).abs() / fit < 0.04;
    _animateZoom(atFit ? math.min(fit * 2, _maxScale) : fit);
    unawaited(HapticFeedback.selectionClick());
  }

  /// After a pinch that ends close to 100%, glide to exactly 100%.
  void _onPinchEnd() {
    if (!_pinched) return;
    _pinched = false;
    final s = _scale();
    final base = _baseScale;
    if ((s - base).abs() < 0.002 || (s - base).abs() / base > 0.05) return;
    _animateZoom(base);
  }

  /// When scrolling stops past the end of the last page, glide to the spot
  /// where the New Page card and bottom actions are fully visible.
  void _snapToBottom() {
    if (!mounted || !_fitted || _sessions.isEmpty || _busy) return;
    final m = _transform.value;
    final scale = m.storage[0];
    final ty = m.storage[13];
    if (_contentHeight * scale + 2 * _margin <= _viewportH) return;

    final pageEnd = _viewportH - _contentHeight * scale - _margin;
    final target = pageEnd - _bottomInset;
    if (ty >= pageEnd - 4 || ty <= target + 8) return;

    _view.animateTo(scale: scale, translation: Offset(m.storage[12], target));
  }

  void _scrollByFingers(Offset delta) {
    if (StylusGate.active.value) return;
    _view.stop();
    final m = _transform.value;
    final s = m.storage[0];
    final t = _clampTranslation(
      Offset(m.storage[12] + delta.dx, m.storage[13] + delta.dy),
      s,
    );
    _setTransform(s, t.dx, t.dy);
  }

  void _flingByFingers(Offset velocity) {
    if (StylusGate.active.value || velocity.distance < 200) return;
    _view.scrollBy(velocity * 0.25);
  }

  void _scrollTo({double? x, double? y}) {
    final m = _transform.value;

    _setTransform(
      m.storage[0],
      x == null ? m.storage[12] : _margin - x,
      y == null ? m.storage[13] : _margin - y,
    );
  }

  bool get _isDesktop =>
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS;

  Widget _wheel(Widget child) {
    return Listener(onPointerSignal: _onSignal, child: child);
  }

  Widget _scrollbars() {
    final m = _transform.value;

    final scale = m.storage[0];

    final showH = false;

    const bar = 16.0;

    return Stack(
      children: [
        Positioned(
          top: 64,
          right: 0,
          bottom: showH ? bar : 0,
          width: bar,
          child: _wheel(
            WebScrollbar(
              axis: Axis.vertical,
              viewport: _viewportH,
              content: _contentHeight * scale + 2 * _margin + _bottomInset,
              position: _margin - m.storage[13],
              alwaysVisible: _isDesktop,
              revealed: _scrolling.value,
              onDragStart: _view.stop,
              onScrollTo: (p) => _scrollTo(y: p),
              onPage: (d) => _view.scrollBy(Offset(0, -d * _viewportH * 0.9)),
            ),
          ),
        ),
        if (showH)
          Positioned(
            left: 0,
            right: bar,
            bottom: 0,
            height: bar,
            child: _wheel(
              WebScrollbar(
                axis: Axis.horizontal,
                viewport: _viewportW,
                content: _contentWidth * scale + 2 * _margin,
                position: _margin - m.storage[12],
                alwaysVisible: _isDesktop,
                revealed: _scrolling.value,
                onDragStart: _view.stop,
                onScrollTo: (p) => _scrollTo(x: p),
                onPage: (d) => _view.scrollBy(Offset(-d * _viewportW * 0.9, 0)),
              ),
            ),
          ),
      ],
    );
  }

  /// Mouse wheel scrolls the canvas. Ctrl + wheel zooms.
  void _onSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;

    GestureBinding.instance.pointerSignalResolver.register(event, (e) {
      final scroll = e as PointerScrollEvent;
      if (HardwareKeyboard.instance.isControlPressed &&
          ref.read(appSettingsProvider).wheelZoom) {
        final box = context.findRenderObject() as RenderBox?;
        if (box != null) {
          _zoomAt(
            box.globalToLocal(scroll.position),
            math.exp(-scroll.scrollDelta.dy / 400),
          );
        }
        return;
      }
      _view.scrollBy(Offset(0, -scroll.scrollDelta.dy));
    });
  }

  // ------------------------------------------------------------
  // Page sessions
  // ------------------------------------------------------------

  AutosaveController _newAutosave(DrawingController controller, int index) {
    return AutosaveController(
      controller: controller,
      repository: _repository,
      notebookId: widget.notebookId,
      pageIndex: index,
    );
  }

  Offset _paperOrigin(int index) {
    final slot = index + _lead;
    return Offset(
      _pad + (slot % _cols) * kCellSize.width + kBleedX,
      _pad + (slot ~/ _cols) * _cellH + kBleedY,
    );
  }

  Future<_PageSession> _openPage(int index) async {
    final strokes = await _repository.loadStrokes(
      widget.notebookId,
      pageIndex: index,
    );

    final template =
        await _repository.loadTemplate(widget.notebookId, pageIndex: index) ??
        widget.template;

    final imagePath = await _repository.loadImagePath(
      widget.notebookId,
      pageIndex: index,
    );

    final pageImages = await _repository.loadImages(
      widget.notebookId,
      pageIndex: index,
    );

    final pageTexts = await _repository.loadTexts(
      widget.notebookId,
      pageIndex: index,
    );

    final controller = DrawingController(
      settings: _settings,
      undoLimit: ref.read(appSettingsProvider).undoLimit,
    );

    controller.replaceStrokes(strokes);

    controller.onShapeRecognized = () {
      unawaited(HapticFeedback.selectionClick());
    };

    final images = PageImagesController(
      repository: _repository,
      notebookId: widget.notebookId,
      pageIndex: index,
      pageSize: kPageSize,
      initial: pageImages,
    );
    final texts = PageTextsController(
      repository: _repository,
      notebookId: widget.notebookId,
      pageIndex: index,
      pageSize: kPageSize,
      initial: pageTexts,
    );
    final stickyInk = StickyInkControllers(
      texts: texts,
      settings: _settings,
      undoLimit: ref.read(appSettingsProvider).undoLimit,
    );
    final imageInk = ImageInkControllers(
      images: images,
      settings: _settings,
      undoLimit: ref.read(appSettingsProvider).undoLimit,
    );

    final session = _PageSession(
      index: index,
      controller: controller,
      template: template,
      imagePath: imagePath,
      images: images,
      imageInk: imageInk,
      texts: texts,
      stickyInk: stickyInk,
      autoAlphabet: AutoAlphabetController(
        drawing: controller,
        texts: texts,
        recognizer: ref.read(handwritingRecognizerProvider),
        language: () => ref.read(appSettingsProvider).handwritingLanguage,
        measure: _measureHandwriting,
        baselineOf: _baselineHandwriting,
        onMessage: _message,
      ),
      autosave: _newAutosave(controller, index),
    );

    controller.pageObjects = PageObjectsAdapter(images: images, texts: texts);

    controller.snapSegments = () {
      return _measure.edgesRelativeTo(_paperOrigin(session.index));
    };

    controller.viewScale = _scale;

    // Any normal edit after a transfer makes per-page history authoritative.
    void invalidateTransfer() {
      if (_transferring) return;
      _undoTransfer = null;
      _redoTransfer = null;
    }

    controller.addListener(invalidateTransfer);
    images.addListener(invalidateTransfer);
    texts.addListener(invalidateTransfer);

    return session;
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  ({double width, double height}) _measureHandwriting(
    String text,
    double fontSize,
  ) {
    final p = TextPainter(
      text: TextSpan(text: text, style: PageTextStyle.handwriting(fontSize)),
      textDirection: TextDirection.ltr,
    )..layout();
    final size = (width: p.width, height: p.height);
    p.dispose();
    return size;
  }

  double _baselineHandwriting(String text, double fontSize) {
    final p = TextPainter(
      text: TextSpan(
        text: text.isEmpty ? ' ' : text,
        style: PageTextStyle.handwriting(fontSize),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final b = p.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    p.dispose();
    return b;
  }

  Future<void> _load() async {
    final opened = <_PageSession>[];

    try {
      if (widget.pdfPath != null) {
        _pdf = await PdfDocument.openFile(widget.pdfPath!);
      }

      final saved = await _repository.pageCount(widget.notebookId);
      final count = _pdf != null
          ? math.max(_pdf!.pages.length, saved)
          : math.max(1, saved);

      for (var i = 0; i < count; i++) {
        opened.add(await _openPage(i));
      }

      if (!mounted) {
        for (final s in opened) {
          s.close();
        }
        return;
      }

      setState(() {
        _sessions
          ..clear()
          ..addAll(opened);

        _activeIndex = 0;
        _loading = false;
        _fitted = false;
        _firstVisible = 0;
        _lastVisible = math.min(opened.length - 1, 2);
      });
    } catch (error, stack) {
      developer.log(
        'Failed to load pages',
        name: 'editor',
        error: error,
        stackTrace: stack,
      );

      for (final s in opened) {
        s.close();
      }

      if (!mounted) return;

      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  void _retry() {
    setState(() {
      _loading = true;
      _failed = false;
    });

    unawaited(_load());
  }

  // ------------------------------------------------------------
  // Export
  // ------------------------------------------------------------

  Future<void> exportPdf(String title) async {
    final options = await ExportOptionsDialog.show(context);
    if (options == null || !mounted) return;

    return _runExclusive('Could not export the PDF.', () async {
      if (!await _flushAll()) {
        throw StateError('Unsaved changes could not be saved.');
      }
      final file = await ref
          .read(exportServiceProvider)
          .exportNotebookPdf(
            notebookId: widget.notebookId,
            title: title,
            template: widget.template,
            pdfPath: widget.pdfPath,
            options: options,
          );
      await ref.read(shareServiceProvider).shareFile(file, title);
    });
  }

  // ------------------------------------------------------------
  // Ruler and protractor
  // ------------------------------------------------------------

  void _toggleMeasure(MeasureKind kind) {
    final m = _transform.value;

    final s = m.storage[0];

    _measure.toggle(
      kind,
      x: (_viewportW / 2 - m.storage[12]) / s,
      y: (_viewportH / 2 - m.storage[13]) / s,
    );
  }

  // ------------------------------------------------------------
  // Text tool
  // ------------------------------------------------------------

  void _setTextMode(bool on) {
    if (_textMode == on) return;

    if (on) {
      _active.clearSelection();
    } else {
      for (final s in _sessions) {
        s.texts.select(null);
      }
    }

    setState(() => _textMode = on);
  }

  void _toggleTextTool() {
    if (_stickyMode) setState(() => _stickyMode = false);
    _setTextMode(!_textMode);
  }

  void _onToolPicked() {
    _setTextMode(false);
    for (final session in _sessions) {
      session.texts.select(null);
    }
    if (_stickyMode) setState(() => _stickyMode = false);
  }

  void _createText(_PageSession session, Offset paperPoint) {
    if (_busy || !(Offset.zero & kPageSize).contains(paperPoint)) {
      return;
    }

    final saved = ref.read(appSettingsProvider);

    final color = _settings.tool == StrokeTool.pen
        ? _settings.colorValue
        : saved.penColorValue;

    _setActive(session.index);

    session.texts.add(at: paperPoint, colorValue: color);
  }

  void _toggleStickyMode() {
    if (_busy) return;
    if (!_stickyMode) _setTextMode(false);
    for (final session in _sessions) {
      session.texts.select(null);
    }
    setState(() => _stickyMode = !_stickyMode);
  }

  void _createStickyNote(_PageSession session, Offset paperPoint) {
    if (_busy || !(Offset.zero & kPageSize).contains(paperPoint)) return;
    session.texts.select(null);
    _setActive(session.index);
    session.images.addSticky(center: paperPoint, colorValue: _stickyColorValue);
    // Leave placement mode so the next touch draws on / moves the note.
    setState(() => _stickyMode = false);
  }

  DrawingController? _selectedStickyInk(_PageSession session) {
    final id = session.texts.selectedId;
    if (id == null) return null;
    for (final note in session.texts.texts) {
      if (note.id == id && note.sticky) {
        return session.stickyInk.controllerFor(note);
      }
    }
    return null;
  }

  DrawingController? _selectedImageInk(_PageSession session) {
    final image = session.images.selected;
    return image == null ? null : session.imageInk.controllerFor(image);
  }

  bool _canUndoActive() {
    if (_undoTransfer != null) return true;
    final session = _sessions[_activeIndex];
    return (_selectedStickyInk(session)?.canUndo ?? false) ||
        (_selectedImageInk(session)?.canUndo ?? false) ||
        session.texts.canUndo ||
        session.images.canUndo ||
        _active.canUndo;
  }

  bool _canRedoActive() {
    if (_redoTransfer != null) return true;
    final session = _sessions[_activeIndex];
    return (_selectedStickyInk(session)?.canRedo ?? false) ||
        (_selectedImageInk(session)?.canRedo ?? false) ||
        session.texts.canRedo ||
        session.images.canRedo ||
        _active.canRedo;
  }

  void _undoActive() {
    final t = _undoTransfer;
    if (t != null) {
      _runTransfer(t.undo);
      _undoTransfer = null;
      _redoTransfer = t;
      return;
    }
    final session = _sessions[_activeIndex];
    final local =
        _selectedStickyInk(_sessions[_activeIndex]) ??
        _selectedImageInk(_sessions[_activeIndex]);
    if (local?.canUndo ?? false) {
      local!.undo();
    } else if (session.texts.canUndo) {
      session.texts.undo();
    } else if (session.images.canUndo) {
      session.images.undo();
    } else {
      _active.undo();
    }
  }

  void _redoActive() {
    final t = _redoTransfer;
    if (t != null) {
      _runTransfer(t.redo);
      _redoTransfer = null;
      _undoTransfer = t;
      return;
    }
    final session = _sessions[_activeIndex];
    final local =
        _selectedStickyInk(_sessions[_activeIndex]) ??
        _selectedImageInk(_sessions[_activeIndex]);
    if (local?.canRedo ?? false) {
      local!.redo();
    } else if (session.texts.canRedo) {
      session.texts.redo();
    } else if (session.images.canRedo) {
      session.images.redo();
    } else {
      _active.redo();
    }
  }

  void _runTransfer(VoidCallback step) {
    _transferring = true;
    try {
      step();
    } finally {
      _transferring = false;
    }
    setState(() {});
    for (final s in _sessions) {
      unawaited(s.texts.flush());
      unawaited(s.images.flush());
    }
  }

  // ------------------------------------------------------------
  // Cross-page drop
  // ------------------------------------------------------------

  /// Called when a drag of a sticky note or image ends. If its centre is over
  /// another page, the element moves there; otherwise it stays (and the
  /// controller pulls it back onto the paper).
  void _dropElement(_PageSession from, String id, {required bool image}) {
    final rect = image ? from.images.rectOf(id) : from.texts.rectOf(id);
    if (rect != null) {
      final src = _paperOrigin(from.index);
      final centre = src + rect.center;

      _PageSession? to;
      for (final s in _sessions) {
        if ((_paperOrigin(s.index) & kPageSize).contains(centre)) {
          to = s;
          break;
        }
      }

      if (to != null && !identical(to, from)) {
        final target = to;
        final dst = _paperOrigin(target.index);
        final left = src.dx + rect.left - dst.dx;
        final top = src.dy + rect.top - dst.dy;
        final VoidCallback undo, redo;
        _transferring = true;
        try {
          if (image) {
            final original = from.images.detach(id)!;
            final placed = original.copyWith(x: left, y: top);
            target.images.attach(placed);
            undo = () {
              target.images.detach(placed.id);
              from.images.attach(original);
            };
            redo = () {
              from.images.detach(original.id);
              target.images.attach(placed);
            };
          } else {
            final original = from.texts.detach(id)!;
            final placed = original.copyWith(x: left, y: top);
            target.texts.attach(placed);
            undo = () {
              target.texts.detach(placed.id);
              from.texts.attach(original);
            };
            redo = () {
              from.texts.detach(original.id);
              target.texts.attach(placed);
            };
          }
          _setActive(target.index);
        } finally {
          _transferring = false;
        }
        _undoTransfer = _Transfer(undo: undo, redo: redo);
        _redoTransfer = null;
        unawaited(_persistTransfer(target, from));
      }
    }
    if (mounted) setState(() => _raised = null);
  }

  /// Destination first, then source: the element is never stored nowhere.
  Future<void> _persistTransfer(_PageSession to, _PageSession from) async {
    await Future.wait([to.texts.flush(), to.images.flush()]);
    await Future.wait([from.texts.flush(), from.images.flush()]);
  }

  // ------------------------------------------------------------
  // Exclusive operations and saving
  // ------------------------------------------------------------

  Future<void> _runExclusive(
    String failureMessage,
    Future<void> Function() body,
  ) async {
    if (_busy) return;

    setState(() => _busy = true);

    try {
      await body();
    } catch (error, stack) {
      developer.log(
        failureMessage,
        name: 'editor',
        error: error,
        stackTrace: stack,
      );

      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(failureMessage)));
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<bool> _flushAll() async {
    await Future.wait([
      for (final s in _sessions) ...[
        s.autosave.flush(),
        s.images.flush(),
        s.texts.flush(),
      ],
    ]);

    return _sessions.every(
      (s) =>
          !s.autosave.hasUnsavedChanges &&
          !s.images.hasUnsavedChanges &&
          !s.texts.hasUnsavedChanges,
    );
  }

  Future<void> _rebind(_PageSession session, int index) async {
    if (session.index == index) return;

    await session.autosave.dispose();

    await session.images.rebind(index);

    await session.texts.rebind(index);

    session.index = index;

    session.autosave = _newAutosave(session.controller, index);
  }

  // ------------------------------------------------------------
  // Page actions
  // ------------------------------------------------------------

  void _scheduleScroll(int index) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _scrollToPage(index);
        _updateVisibleRange();
      }
    });
  }

  Future<void> _addPage() async {
    if (_busy || _sessions.isEmpty) return;

    final template = await PaperTemplateDialog.show(
      context,
      title: 'Add page',
      confirmLabel: 'Add',
      initial: _sessions[_visiblePage].template,
    );

    if (template == null || !mounted) return;

    await _appendPage(template);
  }

  Future<void> _addPageSameTemplate() async {
    if (_busy || _sessions.isEmpty) return;

    await _appendPage(_sessions[_visiblePage].template);
  }

  Future<void> _appendPage(PaperTemplate template) {
    return _runExclusive('Could not add a page.', () async {
      final index = _sessions.length;

      await _repository.insertPage(
        widget.notebookId,
        pageIndex: index,
        template: template,
      );

      final session = await _openPage(index);

      if (!mounted) {
        session.close();
        return;
      }

      setState(() {
        _sessions.add(session);
        _activeIndex = index;
      });

      _scheduleScroll(index);
    });
  }

  Future<String?> _pickImagePath() async {
    try {
      final mobile =
          defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS;

      var camera = false;

      if (mobile) {
        final choice = await showGlassSheet<String>(
          context: context,
          builder: (sheet) => Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  GlassListTile(
                    leading: Icons.photo_library_outlined,
                    title: 'Photo library / Files',
                    onTap: () {
                      Navigator.of(sheet).pop('files');
                    },
                  ),
                  GlassListTile(
                    leading: Icons.photo_camera_outlined,
                    title: 'Take photo',
                    onTap: () {
                      Navigator.of(sheet).pop('camera');
                    },
                  ),
                ],
              ),
            ),
          ),
        );

        if (choice == null || !mounted) return null;

        camera = choice == 'camera';
      }

      if (camera) {
        final shot = await ImagePicker().pickImage(source: ImageSource.camera);

        return shot?.path;
      }

      final files = await FilePicker.pickFiles(type: FileType.image);

      return files.isEmpty ? null : files.first.path;
    } catch (error, stack) {
      developer.log(
        'Image picker failed',
        name: 'editor',
        error: error,
        stackTrace: stack,
      );

      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(content: Text('Could not open the image picker.')),
          );
      }

      return null;
    }
  }

  Future<void> _insertImage() async {
    if (_busy || _sessions.isEmpty) return;

    final path = await _pickImagePath();

    if (path == null || !mounted) return;

    await _runExclusive('Could not insert the image.', () async {
      final docs = await getApplicationDocumentsDirectory();

      final dir = Directory(p.join(docs.path, 'images'));

      await dir.create(recursive: true);

      final ext = p.extension(path).toLowerCase();

      final target = File(
        p.join(dir.path, '${const Uuid().v4()}${ext.isEmpty ? '.jpg' : ext}'),
      );

      await File(path).copy(target.path);

      try {
        final natural = await _imageSize(target);

        final index = _visiblePage;

        final m = _transform.value;

        final sceneY = (_viewportH / 2 - m.storage[13]) / m.storage[0];

        final center = Offset(
          kPageSize.width / 2,
          (sceneY - _paperOrigin(index).dy)
              .clamp(0.0, kPageSize.height)
              .toDouble(),
        );

        _sessions[index].images.add(
          path: target.path,
          natural: natural,
          center: center,
        );

        _setActive(index);
      } catch (_) {
        if (await target.exists()) {
          await target.delete();
        }

        rethrow;
      }
    });
  }

  Future<void> _addImagePages() async {
    if (_busy || _sessions.isEmpty) return;

    final files = await ImagePicker().pickMultiImage();
    final paths = [for (final f in files) f.path];
    if (paths.isEmpty || !mounted) return;

    await _runExclusive('Could not add the images.', () async {
      final service = ref.read(importServiceProvider);
      for (final path in paths) {
        final stored = await service.storeImage(path);
        if (stored == null) continue;

        final index = _sessions.length;
        await _repository.insertPage(
          widget.notebookId,
          pageIndex: index,
          template: _sessions.last.template,
          imagePath: stored,
        );
        final session = await _openPage(index);
        if (!mounted) {
          session.close();
          return;
        }
        setState(() {
          _sessions.add(session);
          _activeIndex = index;
        });
      }
      _scheduleScroll(_sessions.length - 1);
    });
  }

  Future<Size> _imageSize(File file) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(
      await file.readAsBytes(),
    );

    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);

      try {
        return Size(descriptor.width.toDouble(), descriptor.height.toDouble());
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  Future<void> _duplicatePage() async {
    if (_busy || _sessions.isEmpty) return;

    final index = _visiblePage;

    final source = _sessions[index];

    await _runExclusive('Could not duplicate the page.', () async {
      if (!await _flushAll()) {
        throw StateError('Unsaved changes could not be saved.');
      }

      final target = index + 1;

      await _repository.insertPage(
        widget.notebookId,
        pageIndex: target,
        template: source.template,
        strokes: source.controller.strokes,
        imagePath: source.imagePath,
        images: source.images.images,
        texts: source.texts.texts,
      );

      final copy = await _openPage(target);

      final updated = [..._sessions]..insert(target, copy);

      for (var i = target + 1; i < updated.length; i++) {
        await _rebind(updated[i], i);
      }

      if (!mounted) {
        copy.close();
        return;
      }

      setState(() {
        _sessions
          ..clear()
          ..addAll(updated);

        _activeIndex = target;
      });

      _scheduleScroll(target);
    });
  }

  void _copyPage() {
    if (_busy || _sessions.isEmpty) return;
    final index = _visiblePage;
    final s = _sessions[index];
    setState(() {
      _pageClip = _PageClip(
        template: s.template,
        imagePath: s.imagePath,
        strokes: List<Stroke>.of(s.controller.strokes),
        images: List<PageImage>.of(s.images.images),
        texts: List<PageText>.of(s.texts.texts),
      );
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('Page ${index + 1} copied')));
  }

  Future<void> _pastePage() async {
    final clip = _pageClip;
    if (clip == null || _busy || _sessions.isEmpty) return;
    final current = _visiblePage;
    final count = _sessions.length;

    final target = await showGlassDialog<int>(
      context: context,
      builder: (_) => _PasteDestinationDialog(count: count, current: current),
    );
    if (target == null || !mounted) return;

    await _runExclusive('Could not paste the page.', () async {
      if (!await _flushAll()) {
        throw StateError('Unsaved changes could not be saved.');
      }

      await _repository.insertPage(
        widget.notebookId,
        pageIndex: target,
        template: clip.template,
        strokes: clip.strokes,
        imagePath: clip.imagePath,
        images: clip.images,
        texts: clip.texts,
      );

      final pasted = await _openPage(target);
      final updated = [..._sessions]..insert(target, pasted);
      for (var i = target + 1; i < updated.length; i++) {
        await _rebind(updated[i], i);
      }

      if (!mounted) {
        pasted.close();
        return;
      }

      setState(() {
        _sessions
          ..clear()
          ..addAll(updated);
        _activeIndex = target;
      });
      _scheduleScroll(target);
    });
  }

  Future<void> _deletePage() async {
    if (_busy || _sessions.length < 2) return;

    final index = _visiblePage;

    if (ref.read(appSettingsProvider).confirmDeletePage) {
      final confirmed = await ConfirmDeleteDialog.show(
        context,
        title: 'Delete page?',
        message:
            'Page ${index + 1} of ${_sessions.length} will be deleted. This cannot be undone.',
      );

      if (!confirmed || !mounted) return;
    }

    await _runExclusive('Could not delete the page.', () async {
      if (!await _flushAll()) {
        throw StateError('Unsaved changes could not be saved.');
      }

      await _repository.deletePage(widget.notebookId, index);

      final removed = _sessions[index];

      final remaining = [..._sessions]..removeAt(index);

      for (var i = index; i < remaining.length; i++) {
        await _rebind(remaining[i], i);
      }

      if (!mounted) return;

      final next = math.min(index, remaining.length - 1);

      setState(() {
        _sessions
          ..clear()
          ..addAll(remaining);

        _activeIndex = next;
      });

      WidgetsBinding.instance.addPostFrameCallback((_) {
        removed.close();
      });

      _scheduleScroll(next);
    });
  }

  // ------------------------------------------------------------
  // Scrolling and zooming
  // ------------------------------------------------------------

  double _pageTop(int index) => _pad + ((index + _lead) ~/ _cols) * _cellH;

  double _clampTy(double ty, double scale) {
    final lowest = math.min(
      _margin,
      _viewportH - _contentHeight * scale - _margin - _bottomInset,
    );

    return ty.clamp(lowest, _margin).toDouble();
  }

  void _setTransform(double scale, double tx, double ty) {
    _transform.value = Matrix4(
      scale,
      0,
      0,
      0,
      0,
      scale,
      0,
      0,
      0,
      0,
      1,
      0,
      tx,
      ty,
      0,
      1,
    );
  }

  void _fitWidth() {
    final scale = _baseScale;

    _fitted = true;

    _setTransform(scale, (_viewportW - _contentWidth * scale) / 2, _margin);

    _restorePosition(scale);

    _idleTimer?.cancel();

    _scrolling.value = false;

    _lastTy = _transform.value.storage[13];

    _lastScale = _transform.value.storage[0];

    _hudTimer?.cancel();
    _zoomVisible.value = false;
  }

  void _restorePosition(double scale) {
    if (!_rememberPosition || _sessions.isEmpty) return;

    final saved = _settingsRepository.loadEditorPosition(widget.notebookId);

    if (saved == null) return;

    final index = saved.pageIndex.clamp(0, _sessions.length - 1);

    final offset = saved.offset.clamp(-_pad, kPageSize.height).toDouble();

    final ty = _clampTy(-(_pageTop(index) + offset) * scale, scale);

    _setTransform(scale, (_viewportW - _contentWidth * scale) / 2, ty);

    if (index != _activeIndex) {
      setState(() => _activeIndex = index);
    }
  }

  void _savePosition() {
    if (!_rememberPosition || !_fitted || _sessions.isEmpty) {
      return;
    }

    final m = _transform.value;

    final top = -m.storage[13] / m.storage[0];

    var index = 0;

    for (var i = 0; i < _sessions.length; i++) {
      if (_pageTop(i) <= top + 1) {
        index = i;
      }
    }

    unawaited(
      _settingsRepository.saveEditorPosition(
        widget.notebookId,
        EditorPosition(pageIndex: index, offset: top - _pageTop(index)),
      ),
    );
  }

  int get _visiblePage {
    final m = _transform.value;
    final scale = m.storage[0];
    final sceneY = (_viewportH / 2 - m.storage[13]) / scale;
    final sceneX = (_viewportW / 2 - m.storage[12]) / scale;
    final row = ((sceneY - _pad) / _cellH).floor().clamp(0, _rows - 1);
    final col = ((sceneX - _pad) / kCellSize.width).floor().clamp(0, _cols - 1);
    return (row * _cols + col - _lead).clamp(0, _sessions.length - 1);
  }

  void _scrollToPage(int index) {
    if (index < 0 || index >= _sessions.length) return;

    final m = _transform.value;

    final scale = m.storage[0];

    final ty = _clampTy(-(_pageTop(index) + kBleedY) * scale + _margin, scale);

    _setTransform(scale, m.storage[12], ty);

    _setActive(index);
  }

  void _setActive(int index) {
    if (index == _activeIndex || index < 0 || index >= _sessions.length) {
      return;
    }

    _active.clearSelection();

    _sessions[_activeIndex].texts.select(null);

    setState(() => _activeIndex = index);
  }

  // ------------------------------------------------------------
  // Lifecycle
  // ------------------------------------------------------------

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) return;

    _savePosition();

    for (final s in _sessions) {
      unawaited(s.autosave.flush());
      unawaited(s.images.flush());
      unawaited(s.texts.flush());
    }
  }

  @override
  void dispose() {
    StylusGate.contact.removeListener(_onStylusContact);
    StylusGate.active.removeListener(_onStylusActive);
    StylusGate.detach();

    _savePosition();

    WidgetsBinding.instance.removeObserver(this);

    _transform.removeListener(_keepCentered);
    _transform.removeListener(_onTransform);

    _idleTimer?.cancel();
    _snapTimer?.cancel();
    _hudTimer?.cancel();

    _scrolling.dispose();
    _atBottom.dispose();
    _zoomAllowed.dispose();
    _twoFingerScroll.dispose();
    _zoomRatio.dispose();
    _zoomVisible.dispose();
    _currentPage.dispose();

    for (final s in _sessions) {
      s.close();
    }

    final pdf = _pdf;
    if (pdf != null) unawaited(pdf.dispose());

    _settings.dispose();

    _measure.dispose();

    _view.dispose();

    _transform.dispose();

    super.dispose();
  }

  // ------------------------------------------------------------
  // Stylus gate
  // ------------------------------------------------------------

  void _onStylusActive() {
    if (!StylusGate.active.value) return;
    _view.stop(); // cancel fling / eased scroll
    _twoFingerScroll.value = false;
  }

  void _onStylusContact() {
    if (StylusGate.contact.value) {
      _view.stop();
      _frozen = _transform.value.clone();
    } else {
      _frozen = null;
      if (_fitted) _keepCentered(); // re-clamp after a frozen stroke
    }
  }

  // ------------------------------------------------------------
  // PDF import
  // ------------------------------------------------------------

  Future<void> _importPdf() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );

    final path = files.isEmpty ? null : files.first.path;

    if (path == null || !mounted) return;

    await _runExclusive('Could not import the PDF.', () async {
      if (!await _flushAll()) {
        throw StateError('Unsaved changes could not be saved.');
      }

      final notebook = await ref
          .read(importServiceProvider)
          .importPdf(path, folderId: widget.folderId);

      if (notebook == null) {
        throw StateError('PDF not found.');
      }

      if (mounted) {
        unawaited(context.push(AppRoutes.notebook(notebook.id)));
      }
    });
  }

  // ------------------------------------------------------------
  // Page list
  // ------------------------------------------------------------

  void _togglePages() => setState(() => _pagesOpen = !_pagesOpen);

  void _selectFromPanel(int i) {
    _scrollToPage(i);
    if (MediaQuery.sizeOf(context).width < 600) {
      setState(() => _pagesOpen = false);
    }
  }

  Widget _panelThumb(int i, double width) => ClipRRect(
    borderRadius: BorderRadius.circular(5),
    child: _pageThumb(_sessions[i], width),
  );

  /// Read-only miniature of a page: paper, images, text and ink.
  Widget _pageThumb(_PageSession s, double width) {
    final dark = _darkPaper(s);
    final height = width * kPageSize.height / kPageSize.width;

    return SizedBox(
      width: width,
      height: height,
      child: FittedBox(
        fit: BoxFit.fill,
        child: SizedBox(
          width: kPageSize.width,
          height: kPageSize.height,
          child: IgnorePointer(
            child: ClipRect(
              child: Stack(
                children: [
                  Positioned.fill(child: _paper(s)),
                  for (final img in s.images.images)
                    Positioned(
                      left: img.x,
                      top: img.y,
                      width: img.width,
                      height: img.height,
                      child: img.isSticky
                          ? DecoratedBox(
                              decoration: BoxDecoration(
                                color: Color(img.stickyColorValue),
                                borderRadius: BorderRadius.circular(4),
                              ),
                            )
                          : Image.file(
                              File(img.path),
                              fit: BoxFit.fill,
                              cacheWidth: 256,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.shrink(),
                            ),
                    ),
                  for (final t in s.texts.texts)
                    if (t.sticky)
                      Positioned(
                        left: t.x,
                        top: t.y,
                        width: t.width,
                        height: t.height,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: Color(t.stickyColorValue),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                  for (final t in s.texts.texts)
                    Positioned(
                      left: t.x + PageTextsController.innerPadding,
                      top: t.y + PageTextsController.innerPadding,
                      width: t.width - PageTextsController.innerPadding * 2,
                      child: Text(
                        t.text,
                        style: PageTextStyle.of(
                          t,
                          color: Color(
                            PaperColors.inkFor(
                              t.colorValue,
                              darkPaper: dark && !t.sticky,
                            ),
                          ),
                        ),
                      ),
                    ),
                  for (final t in s.texts.texts)
                    if (t.sticky && t.stickyStrokes.isNotEmpty)
                      Positioned(
                        left: t.x,
                        top: t.y,
                        width: t.width,
                        height: t.height,
                        child: CustomPaint(
                          size: Size(t.width, t.height),
                          painter: StickyInkPainter(t),
                        ),
                      ),
                  Positioned.fill(
                    child: CommittedInkLayer(
                      controller: s.controller,
                      darkPaper: dark,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------
  // More actions
  // ------------------------------------------------------------

  Future<void> _showMoreSheet() async {
    final isFav = ref.read(favoritesProvider).contains(widget.notebookId);

    final items = <({String value, IconData icon, String label})>[
      (value: 'ruler', icon: Icons.straighten, label: 'Ruler'),
      (value: 'protractor', icon: Icons.architecture, label: 'Protractor'),
      (
        value: 'favorite',
        icon: isFav ? Icons.star_rounded : Icons.star_border_rounded,
        label: isFav ? 'Remove from favorites' : 'Add to favorites',
      ),
      if (!_busy)
        (
          value: 'duplicate',
          icon: Icons.file_copy_outlined,
          label: 'Duplicate page',
        ),
      if (!_busy)
        (value: 'copy', icon: Icons.copy_outlined, label: 'Copy page'),
      if (!_busy && _pageClip != null)
        (
          value: 'paste',
          icon: Icons.content_paste_outlined,
          label: 'Paste page',
        ),
      if (!_busy)
        (
          value: 'imagepages',
          icon: Icons.add_photo_alternate_outlined,
          label: 'Add images as pages',
        ),
      if (!_busy && _sessions.length > 1)
        (value: 'delete', icon: Icons.delete_outline, label: 'Delete page'),
      if (!_busy)
        (
          value: 'export',
          icon: Icons.picture_as_pdf_outlined,
          label: 'Export PDF',
        ),
      (
        value: 'layout',
        icon: Icons.view_column_outlined,
        label: 'Page layout…',
      ),
      (value: 'settings', icon: Icons.settings_outlined, label: 'Settings'),
    ];

    final action = await showGlassSheet<String>(
      context: context,
      builder: (sheet) => Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final item in items)
                GlassListTile(
                  leading: item.icon,
                  title: item.label,
                  onTap: () {
                    Navigator.of(sheet).pop(item.value);
                  },
                ),
            ],
          ),
        ),
      ),
    );

    if (action == null || !mounted) return;

    switch (action) {
      case 'ruler':
        _toggleMeasure(MeasureKind.ruler);

      case 'protractor':
        _toggleMeasure(MeasureKind.protractor);

      case 'favorite':
        unawaited(
          ref.read(favoritesProvider.notifier).toggle(widget.notebookId),
        );

      case 'duplicate':
        unawaited(_duplicatePage());

      case 'copy':
        _copyPage();

      case 'paste':
        unawaited(_pastePage());

      case 'imagepages':
        unawaited(_addImagePages());

      case 'delete':
        unawaited(_deletePage());

      case 'export':
        unawaited(exportPdf(widget.title));

      case 'layout':
        unawaited(_pickLayout());

      case 'settings':
        unawaited(context.push(AppRoutes.settings));
    }
  }

  // ------------------------------------------------------------
  // Paper
  // ------------------------------------------------------------

  /// Dark paper follows the theme only on generated notebook pages.
  bool _darkPaper(_PageSession s) {
    if (s.imagePath != null || (_pdf != null && s.index < _pdf!.pages.length)) {
      return false;
    }
    return ref.read(appSettingsProvider).darkPaperInDarkMode &&
        Theme.of(context).brightness == Brightness.dark;
  }

  Widget _paper(_PageSession session) {
    final image = session.imagePath;

    if (image != null) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.18),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: SizedBox(
          width: kPageSize.width,
          height: kPageSize.height,
          child: Image.file(
            File(image),
            fit: BoxFit.contain,
            cacheWidth: 2048,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) =>
                const Center(child: Icon(Icons.broken_image_outlined)),
          ),
        ),
      );
    }

    final pdf = _pdf;

    if (pdf == null || session.index >= pdf.pages.length) {
      return PaperView(template: session.template, dark: _darkPaper(session));
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: SizedBox(
        width: kPageSize.width,
        height: kPageSize.height,
        child: PdfPageLayer(
          key: ValueKey('pdf-${session.index}'),
          document: pdf,
          pageNumber: session.index + 1,
          transform: _transform,
          scale: _scale,
        ),
      ),
    );
  }

  // ------------------------------------------------------------
  // Page canvas
  // ------------------------------------------------------------

  Widget _buildPage(_PageSession session) {
    final dark = _darkPaper(session);

    return SizedBox(
      width: kCellSize.width,
      height: kCellSize.height,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          _setActive(session.index);
        },
        child: DrawingSurface(
          controller: session.controller,
          allowTouch: _fingerDraws,
          origin: kPaperOrigin,
          isClaimed: (point) {
            if (_stickyMode) return true;
            if (_textMode) return true;

            if (session.controller.hasObjectSelection &&
                session.controller.hitsSelectionChrome(point.dx, point.dy)) {
              return false;
            }

            final selectTool = session.controller.tool == StrokeTool.select;

            final textHit = session.texts.claims(
              point,
              selectToolActive: selectTool,
            );

            final currentTool = session.controller.tool;
            final imageHit =
                !textHit &&
                session.images.claims(
                  point,
                  selectToolActive: selectTool,
                  claimInk:
                      currentTool == StrokeTool.pen ||
                      currentTool == StrokeTool.highlighter ||
                      currentTool.isNaturalPen,
                );

            if (!textHit) {
              session.texts.select(null);
            }

            if (!imageHit) {
              session.images.select(null);
            }

            return textHit || imageHit;
          },
          onTap: (point) {
            final t = session.controller.tool;
            if (t != StrokeTool.pen &&
                t != StrokeTool.highlighter &&
                !t.isNaturalPen) {
              return false;
            }
            if (session.controller.selectAt(
              point.dx,
              point.dy,
              shapesOnly: true,
              duringStroke: true,
            )) {
              session.images.select(null);
              session.texts.select(null);
              _setActive(session.index);
              return true;
            }
            final img = session.images.imageAt(point);
            if (img == null) return false;
            session.images.select(img.id);
            return true;
          },
          onLongPress: (paper, global) =>
              _showPasteMenu(session, paper, global),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(left: kBleedX, top: kBleedY, child: _paper(session)),
              Positioned.fill(
                child: ImageLayer(
                  controller: session.images,
                  ink: session.imageInk,
                  drawing: session.controller,
                  allowTouch: _fingerDraws,
                  scale: _scale,
                  origin: kPaperOrigin,
                  onDragStart: () => setState(() => _raised = session),
                  onDragEnd: (id) => _dropElement(session, id, image: true),
                ),
              ),
              if (_stickyMode)
                Positioned.fill(
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTapUp: (details) => _createStickyNote(
                      session,
                      details.localPosition - kPaperOrigin,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              Positioned.fill(
                child: ClipRect(
                  clipper: const _PaperClipper(),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CommittedInkLayer(
                        controller: session.controller,
                        origin: kPaperOrigin,
                        darkPaper: dark,
                      ),
                      LiveInkLayer(
                        controller: session.controller,
                        origin: kPaperOrigin,
                        darkPaper: dark,
                      ),
                    ],
                  ),
                ),
              ),
              // Text boxes and sticky notes are page objects. Render them
              // above page ink so strokes started elsewhere cannot paint
              // over the note surface; sticky-local ink is rendered inside
              // each note by TextLayer itself.
              Positioned.fill(
                child: TextLayer(
                  controller: session.texts,
                  stickyInk: session.stickyInk,
                  drawing: session.controller,
                  scale: _scale,
                  allowTouch: _fingerDraws,
                  origin: kPaperOrigin,
                  textMode: _textMode,
                  darkPaper: dark,
                  onStickyColorChanged: (value) =>
                      setState(() => _stickyColorValue = value),
                  onCreate: (p) {
                    _createText(session, p);
                  },
                  onDragStart: () => setState(() => _raised = session),
                  onDragEnd: (id) => _dropElement(session, id, image: false),
                ),
              ),
              Positioned.fill(
                child: SelectionLayer(
                  controller: session.controller,
                  origin: kPaperOrigin,
                  darkPaper: dark,
                ),
              ),
              Positioned.fill(
                child: EraserCursorLayer(
                  controller: session.controller,
                  origin: kPaperOrigin,
                ),
              ),
              Positioned.fill(
                child: LaserLayer(
                  controller: session.controller,
                  origin: kPaperOrigin,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------
  // Paste menu (long press)
  // ------------------------------------------------------------

  Future<void> _showPasteMenu(
    _PageSession session,
    Offset paper,
    Offset global,
  ) async {
    if (_busy || !DrawingController.hasClipboard) return;
    unawaited(HapticFeedback.mediumImpact());
    final v = await showGlassMenu<String>(
      context: context,
      position: global,
      items: const [
        GlassMenuItem(
          value: 'paste',
          icon: Icons.content_paste_outlined,
          label: 'Paste',
        ),
      ],
    );
    if (v == 'paste' && mounted) {
      _setActive(session.index);
      session.controller.pasteAt(paper.dx, paper.dy);
    }
  }

  // ------------------------------------------------------------
  // Shape conversion
  // ------------------------------------------------------------

  static IconData _shapeIcon(ShapeChoice s) => switch (s) {
    ShapeChoice.circle => Icons.circle_outlined,
    ShapeChoice.square => Icons.crop_square,
    ShapeChoice.rectangle => Icons.rectangle_outlined,
    ShapeChoice.ellipse => Icons.egg_outlined,
    ShapeChoice.triangle => Icons.change_history_outlined,
  };

  Future<void> _showShapeMenu(DrawingController c, Offset anchor) async {
    final choice = await showGlassMenu<Object>(
      context: context,
      position: anchor,
      items: [
        if (c.canHighlightSelection)
          GlassMenuItem<Object>(
            value: _highlightAction,
            iconAsset: ToolIcons.highlighter,
            label: 'Highlight',
          ),
        if (c.canRecolorSelection)
          const GlassMenuItem<Object>(
            value: _colorAction,
            icon: Icons.palette_outlined,
            label: 'Change color',
          ),
        if (c.canConvertSelection)
          for (final s in ShapeChoice.values)
            GlassMenuItem<Object>(
              value: s,
              icon: _shapeIcon(s),
              label: s.label,
            ),
      ],
    );
    if (!mounted) return;
    if (choice == _highlightAction) {
      final color = await showGlassDialog<int>(
        context: context,
        builder: (_) => _ShapeColorDialog(
          title: 'Highlight color',
          current: c.selectionFillColorValue,
          allowRemove: c.selectionHighlighted,
        ),
      );
      if (color == null || !mounted) return;
      if (color == _removeFill) {
        c.removeSelectionHighlight();
      } else {
        c.highlightSelection(color);
      }
    } else if (choice == _colorAction) {
      final color = await showGlassDialog<int>(
        context: context,
        builder: (_) => _ShapeColorDialog(
          title: 'Change color',
          current: c.selectionColorValue,
        ),
      );
      if (color != null && mounted) c.changeSelectionColor(color);
    } else if (choice is ShapeChoice) {
      c.convertSelectionTo(choice);
    }
  }

  // ------------------------------------------------------------
  // Selection action bar
  // ------------------------------------------------------------

  Widget _selectionBar() {
    return ListenableBuilder(
      listenable: Listenable.merge([
        _transform,
        for (final s in _sessions) s.controller,
      ]),
      builder: (context, _) {
        _PageSession? owner;
        for (final s in _sessions) {
          if (s.controller.hasSelection) {
            owner = s;
            break;
          }
        }
        if (owner == null || _busy) return const SizedBox.shrink();

        final c = owner.controller;
        final f = c.selectionFrame;
        if (f == null || c.isDrawing || c.isTransformingSelection) {
          return const SizedBox.shrink();
        }

        final m = _transform.value;
        final k = m.storage[0];
        final o = _paperOrigin(owner.index);
        final pad = c.framePadDoc;

        final left = (o.dx + f.left - pad) * k + m.storage[12];
        final right = (o.dx + f.right + pad) * k + m.storage[12];
        final top = (o.dy + f.top - pad) * k + m.storage[13];
        final bottom = (o.dy + f.bottom + pad) * k + m.storage[13];

        final paste = DrawingController.hasClipboard;
        final canMore =
            c.canConvertSelection ||
            c.canHighlightSelection ||
            c.canRecolorSelection;
        final w = SelectionActionBar.widthFor(paste: paste, more: canMore);
        const h = SelectionActionBar.height;
        const gap = 18.0;
        const minY = 72.0;

        final x = ((left + right) / 2 - w / 2)
            .clamp(8.0, math.max(8.0, _viewportW - w - 24))
            .toDouble();
        var y = top - h - gap;
        if (y < minY) y = bottom + gap;
        y = y.clamp(minY, math.max(minY, _viewportH - h - 8)).toDouble();

        return Stack(
          children: [
            Positioned(
              left: x,
              top: y,
              child: SelectionActionBar(
                onCopy: c.copySelection,
                onDuplicate: c.duplicateSelection,
                onDelete: c.deleteSelection,
                onPaste: paste ? c.pasteClipboard : null,
                onMore: canMore
                    ? (anchor) => unawaited(_showShapeMenu(c, anchor))
                    : null,
              ),
            ),
          ],
        );
      },
    );
  }

  // ------------------------------------------------------------
  // Page layout
  // ------------------------------------------------------------

  Widget _slot(int i) {
    if (i < 0 || i >= _sessions.length) {
      return SizedBox.fromSize(size: kCellSize);
    }
    return KeyedSubtree(
      key: ObjectKey(_sessions[i]),
      child: (i >= _firstVisible && i <= _lastVisible)
          ? _buildPage(_sessions[i])
          : SizedBox.fromSize(size: kCellSize),
    );
  }

  void _setLayout(PageLayout next) {
    if (next == _layout || _sessions.isEmpty) return;
    final page = _visiblePage;
    setState(() {
      _layout = next;
      _fitted = false;
    });
    unawaited(
      ref
          .read(appSettingsProvider.notifier)
          .update((s) => s.copyWith(pageLayout: next)),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _fitWidth();
      _scrollToPage(page);
      _updateVisibleRange();
    });
  }

  Future<void> _pickLayout() async {
    final r = await showPageLayoutSheet(context, current: _layout);
    if (r == null || !mounted) return;
    if (r.dualDocument) {
      await _openDualDocument();
    } else if (r.layout != null) {
      _setLayout(r.layout!);
    }
  }

  Future<void> _openDualDocument() async {
    if (_busy) return;
    final other = await DualDocumentPicker.show(
      context,
      excludeId: widget.notebookId,
    );
    if (other == null || !mounted) return;
    await _runExclusive('Could not open the second notebook.', () async {
      if (!await _flushAll()) {
        throw StateError('Unsaved changes could not be saved.');
      }
      if (mounted) {
        context.pushReplacement(AppRoutes.dual(widget.notebookId, other));
      }
    });
  }

  // ------------------------------------------------------------
  // Main UI
  // ------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    ref.watch(appSettingsProvider);
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_failed) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Could not load this notebook\'s pages.'),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: _retry, child: const Text('Retry')),
          ],
        ),
      );
    }

    final order = [
      for (var i = 0; i < _sessions.length; i++)
        if (!identical(_sessions[i], _raised)) i,
      if (_raised != null) _sessions.indexOf(_raised!), // painted last
    ];

    final pages = SizedBox(
      width: _contentWidth,
      height: _contentHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final i in order)
            Positioned(
              key: ObjectKey(_sessions[i]),
              left: _pad + ((i + _lead) % _cols) * kCellSize.width,
              top: _pad + ((i + _lead) ~/ _cols) * _cellH,
              width: kCellSize.width,
              height: kCellSize.height,
              child: _slot(i),
            ),
          Positioned.fill(
            child: MeasureOverlay(controller: _measure, scale: _scale),
          ),
        ],
      ),
    );

    final anyDrawing = Listenable.merge([
      for (final s in _sessions) s.controller,
      for (final s in _sessions) s.images,
      for (final s in _sessions) s.texts,
      _measure,
    ]);

    // ----------------------------------------------------------
    // Updated canvas with double-tap gestures and scrollbars
    // ----------------------------------------------------------

    final fitCanvas = TwoFingerDoubleTap(
      onDoubleTap: _fitToWidth,
      child: Stack(
        children: [
          Positioned.fill(
            child: AbsorbPointer(
              absorbing: _busy,
              child: ColoredBox(
                color: context.glass.canvas,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    _viewportH = constraints.maxHeight;

                    final widthChanged = constraints.maxWidth != _viewportW;

                    _viewportW = constraints.maxWidth;

                    if (widthChanged || !_fitted) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;

                        _fitted ? _keepCentered() : _fitWidth();
                      });
                    }

                    return Stack(
                      children: [
                        TwoFingerScrollGuard(
                          zoomEnabled: _zoomAllowed,
                          scrolling: _twoFingerScroll,
                          onScroll: _scrollByFingers,
                          onScrollEnd: _flingByFingers,
                          child: ListenableBuilder(
                            listenable: anyDrawing,
                            child: pages,
                            builder: (context, child) {
                              final busyInput =
                                  _sessions.any(
                                    (s) =>
                                        s.controller.isDrawing ||
                                        s.images.interacting ||
                                        s.texts.interacting,
                                  ) ||
                                  _measure.interacting;

                              return ListenableBuilder(
                                listenable: Listenable.merge([
                                  _zoomAllowed,
                                  _twoFingerScroll,
                                  StylusGate.active,
                                ]),
                                child: child,
                                builder: (context, pagesChild) =>
                                    InteractiveViewer(
                                      transformationController: _transform,
                                      constrained: false,
                                      alignment: Alignment.topLeft,
                                      minScale: _minScale,
                                      maxScale: _maxScale,
                                      scaleFactor: 1000,
                                      boundaryMargin: const EdgeInsets.all(
                                        double.infinity,
                                      ),
                                      panEnabled:
                                          !busyInput &&
                                          !_twoFingerScroll.value &&
                                          !StylusGate.active.value,
                                      scaleEnabled:
                                          _zoomAllowed.value &&
                                          !StylusGate.active.value,
                                      onInteractionStart: (_) {
                                        _view.stop();
                                      },
                                      onInteractionUpdate: (d) {
                                        if ((d.scale - 1).abs() > 0.01) {
                                          _pinched = true;
                                        }
                                      },
                                      onInteractionEnd: (_) => _onPinchEnd(),
                                      child: pagesChild!,
                                    ),
                              );
                            },
                          ),
                        ),
                        Positioned.fill(
                          child: Listener(
                            behavior: HitTestBehavior.translucent,
                            onPointerSignal: _onSignal,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: ListenableBuilder(
              listenable: Listenable.merge([_transform, _scrolling]),
              builder: (context, _) {
                return _scrollbars();
              },
            ),
          ),
          Positioned.fill(child: _selectionBar()),
          Positioned(
            top: 84,
            left: 0,
            right: 0,
            child: ZoomBadge(ratio: _zoomRatio, visible: _zoomVisible),
          ),
        ],
      ),
    );

    final canvas = OneFingerDoubleTap(
      onDoubleTap: () {
        _undoActive();
        unawaited(HapticFeedback.selectionClick());
      },
      child: fitCanvas,
    );

    // ----------------------------------------------------------
    // Floating toolbar
    // ----------------------------------------------------------

    final isFavorite = ref.watch(
      favoritesProvider.select((s) => s.contains(widget.notebookId)),
    );

    final toolbar = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FloatingToolbar(
          controller: _active,
          historyListenable: _sessions[_activeIndex].texts,
          canUndo: _canUndoActive,
          onUndo: _undoActive,
          canRedo: _canRedoActive,
          onRedo: _redoActive,
          fingerDraws: _fingerDraws,
          onFingerDrawsChanged: (v) {
            setState(() => _fingerDraws = v);
          },
          busy: _busy,
          onBack: () {
            context.canPop() ? context.pop() : context.go(AppRoutes.library);
          },
          onPages: _togglePages,
          onExport: () {
            unawaited(exportPdf(widget.title));
          },
          onImportPdf: () {
            unawaited(_importPdf());
          },
          onInsertImage: () {
            unawaited(_insertImage());
          },
          onAddPage: () {
            unawaited(_addPageSameTemplate());
          },
          onAddTemplate: () {
            unawaited(_addPage());
          },
          onToggleMeasure: _toggleMeasure,
          onSettings: () {
            context.push(AppRoutes.settings);
          },
          onLayout: () => unawaited(_pickLayout()),
          onDuplicatePage: () {
            unawaited(_duplicatePage());
          },
          onDeletePage: _sessions.length > 1
              ? () {
                  unawaited(_deletePage());
                }
              : null,
          onCopyPage: _copyPage,
          onPastePage: _pageClip == null
              ? null
              : () {
                  unawaited(_pastePage());
                },
          textActive: _textMode,
          onTextTool: _toggleTextTool,
          onStickyNote: _toggleStickyMode,
          stickyMode: _stickyMode,
          stickyColorValue: _stickyColorValue,
          onStickyColorChanged: (value) =>
              setState(() => _stickyColorValue = value),
          onToolPicked: () {
            _onToolPicked();
          },
          isFavorite: isFavorite,
          onToggleFavorite: () =>
              ref.read(favoritesProvider.notifier).toggle(widget.notebookId),
        ),
        SizedBox(
          height: 2,
          child: _busy ? const LinearProgressIndicator() : null,
        ),
      ],
    );

    final stack = EditorStack(
      canvas: canvas,
      toolbar: toolbar,
      transform: _transform,
      scrolling: _scrolling,
      atBottom: _atBottom,
      pageIndex: () => _visiblePage,
      pageCount: _sessions.length,
      busy: _busy,
      onPrevious: () {
        _scrollToPage(_visiblePage - 1);
      },
      onNext: () {
        _scrollToPage(_visiblePage + 1);
      },
      onAdd: () {
        unawaited(_addPageSameTemplate());
      },
      onAddTemplate: () {
        unawaited(_addPage());
      },
      onAddImage: () {
        unawaited(_insertImage());
      },
      onImport: () {
        unawaited(_importPdf());
      },
      onMore: () {
        unawaited(_showMoreSheet());
      },
    );

    return Stack(
      children: [
        Positioned.fill(child: stack),
        if (_pagesOpen)
          Positioned(
            left: 8,
            top: 64,
            bottom: 8,
            width: 148,
            child: PagesPanel(
              count: _sessions.length,
              current: _currentPage,
              thumbBuilder: _panelThumb,
              onSelect: _selectFromPanel,
              onClose: _togglePages,
            ),
          ),
      ],
    );
  }
}

class _PasteDestinationDialog extends StatefulWidget {
  const _PasteDestinationDialog({required this.count, required this.current});

  final int count;
  final int current;

  @override
  State<_PasteDestinationDialog> createState() =>
      _PasteDestinationDialogState();
}

class _PasteDestinationDialogState extends State<_PasteDestinationDialog> {
  late int _target = widget.current + 1;

  void _set(int v) => setState(() => _target = v.clamp(0, widget.count));

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;

    Widget chip(String label, int value) => ChoiceChip(
      label: Text(label),
      selected: _target == value,
      onSelected: (_) => _set(value),
    );

    return GlassDialog(
      title: const Text('Paste page'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Position', style: text.titleSmall),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                tooltip: 'Earlier',
                icon: const Icon(Icons.remove_circle_outline),
                onPressed: _target > 0 ? () => _set(_target - 1) : null,
              ),
              SizedBox(
                width: 160,
                child: Text(
                  'Page ${_target + 1} of ${widget.count + 1}',
                  textAlign: TextAlign.center,
                  style: text.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Later',
                icon: const Icon(Icons.add_circle_outline),
                onPressed: _target < widget.count
                    ? () => _set(_target + 1)
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              chip('First', 0),
              chip('Before current', widget.current),
              chip('After current', widget.current + 1),
              chip('Last', widget.count),
            ],
          ),
        ],
      ),
      actions: [
        GlassButton(
          label: 'Cancel',
          kind: GlassButtonKind.plain,
          onPressed: () => Navigator.of(context).pop(),
        ),
        GlassButton(
          autofocus: true,
          label: 'Paste',
          onPressed: () => Navigator.of(context).pop(_target),
        ),
      ],
    );
  }
}

class _PaperClipper extends CustomClipper<Rect> {
  const _PaperClipper();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(kBleedX, kBleedY, kPageSize.width, kPageSize.height);

  @override
  bool shouldReclip(covariant CustomClipper<Rect> oldClipper) => false;
}

class _ShapeColorDialog extends StatelessWidget {
  const _ShapeColorDialog({
    required this.title,
    this.current,
    this.allowRemove = false,
  });

  final String title;
  final int? current;
  final bool allowRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return GlassDialog(
      title: Text(title),
      content: Wrap(
        spacing: 14,
        runSpacing: 14,
        children: [
          for (final ink in kInkColors)
            Semantics(
              button: true,
              selected: ink.value == current,
              label: ink.name,
              child: Tooltip(
                message: ink.name,
                child: InkResponse(
                  radius: 28,
                  onTap: () => Navigator.of(context).pop(ink.value),
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Color(ink.value),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: ink.value == current
                            ? scheme.primary
                            : scheme.outlineVariant,
                        width: ink.value == current ? 3 : 1,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      actions: [
        if (allowRemove)
          GlassButton(
            label: 'Remove',
            kind: GlassButtonKind.destructive,
            onPressed: () => Navigator.of(context).pop(0),
          ),
        GlassButton(
          label: 'Cancel',
          kind: GlassButtonKind.plain,
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}