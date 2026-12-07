import '../../editor/domain/handwriting_language.dart';
import '../../editor/domain/page_layout.dart';
import '../../editor/domain/stroke_tool.dart';
import '../../editor/domain/tip_size.dart';
import '../../library/domain/paper_template.dart';
import 'app_theme_mode.dart';
import 'layout_density.dart';

/// Every user preference. Immutable. Use [normalized] after loading.
final class AppSettings {
  const AppSettings({
    this.themeMode = AppThemeMode.system,
    this.accentColorValue = 0xFF607D8B,
    this.density = LayoutDensity.comfortable,
    this.showCovers = true,
    this.defaultTemplate = PaperTemplate.blank,
    this.defaultTool = StrokeTool.pen,
    this.penColorValue = 0xFF1B1B1F,
    this.penWidth = 2,
    this.highlighterColorValue = 0xFFFFEB3B,
    this.highlighterWidth = 3,
    this.defaultZoom = 1.0,
    this.wheelZoom = true,
    this.toolbarOrder = StrokeTool.values,
    this.hiddenTools = const {},
    this.undoLimit = 200,
    this.confirmDeletePage = true,
    this.rememberPosition = true,
    this.shapeRecognition = true, // hold ~1 s before lifting to snap to a shape
    this.handwritingLanguage = HandwritingLanguage.auto,
    this.pageLayout = PageLayout.single,
    this.darkPaperInDarkMode = true,
  });

  static const List<double> zoomLevels = [0.5, 0.75, 1.0, 1.25, 1.5];
  static const List<int> undoLimits = [50, 100, 200, 500];

  final AppThemeMode themeMode;
  final int accentColorValue;
  final LayoutDensity density;
  final bool showCovers;

  final PaperTemplate defaultTemplate;

  /// Only [StrokeTool.pen] or [StrokeTool.highlighter].
  final StrokeTool defaultTool;
  final int penColorValue;
  final double penWidth;
  final int highlighterColorValue;
  final double highlighterWidth;

  /// Upper limit for the zoom used when a notebook opens. Narrow screens
  /// still fit the page width.
  final double defaultZoom;
  final bool wheelZoom;
  final List<StrokeTool> toolbarOrder;
  final Set<StrokeTool> hiddenTools;
  final int undoLimit;
  final bool confirmDeletePage;
  final bool rememberPosition;

  /// Hold-to-snap shape recognition. On by default; hold the pointer still
  /// before lifting to snap a stroke to a clean shape. Stored under a new
  /// prefs key, so an old saved `false` value is ignored.
  final bool shapeRecognition;

  /// Language used by the Auto Alphabet Pen when converting handwriting.
  final HandwritingLanguage handwritingLanguage;

  /// Page arrangement used when a notebook opens.
  final PageLayout pageLayout;

  /// Use dark notebook paper when the app theme is dark.
  final bool darkPaperInDarkMode;

  AppSettings copyWith({
    AppThemeMode? themeMode,
    int? accentColorValue,
    LayoutDensity? density,
    bool? showCovers,
    PaperTemplate? defaultTemplate,
    StrokeTool? defaultTool,
    int? penColorValue,
    double? penWidth,
    int? highlighterColorValue,
    double? highlighterWidth,
    double? defaultZoom,
    bool? wheelZoom,
    List<StrokeTool>? toolbarOrder,
    Set<StrokeTool>? hiddenTools,
    int? undoLimit,
    bool? confirmDeletePage,
    bool? rememberPosition,
    bool? shapeRecognition,
    HandwritingLanguage? handwritingLanguage,
    PageLayout? pageLayout,
    bool? darkPaperInDarkMode,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    accentColorValue: accentColorValue ?? this.accentColorValue,
    density: density ?? this.density,
    showCovers: showCovers ?? this.showCovers,
    defaultTemplate: defaultTemplate ?? this.defaultTemplate,
    defaultTool: defaultTool ?? this.defaultTool,
    penColorValue: penColorValue ?? this.penColorValue,
    penWidth: penWidth ?? this.penWidth,
    highlighterColorValue: highlighterColorValue ?? this.highlighterColorValue,
    highlighterWidth: highlighterWidth ?? this.highlighterWidth,
    defaultZoom: defaultZoom ?? this.defaultZoom,
    wheelZoom: wheelZoom ?? this.wheelZoom,
    toolbarOrder: toolbarOrder ?? this.toolbarOrder,
    hiddenTools: hiddenTools ?? this.hiddenTools,
    undoLimit: undoLimit ?? this.undoLimit,
    confirmDeletePage: confirmDeletePage ?? this.confirmDeletePage,
    rememberPosition: rememberPosition ?? this.rememberPosition,
    shapeRecognition: shapeRecognition ?? this.shapeRecognition,
    handwritingLanguage: handwritingLanguage ?? this.handwritingLanguage,
    pageLayout: pageLayout ?? this.pageLayout,
    darkPaperInDarkMode: darkPaperInDarkMode ?? this.darkPaperInDarkMode,
  );

  /// Returns a copy with every value forced into its supported range:
  /// discrete lists, a full duplicate-free toolbar order, and at least one
  /// visible tool.
  AppSettings normalized() {
    final order = <StrokeTool>[];
    for (final tool in [...toolbarOrder, ...StrokeTool.values]) {
      if (!order.contains(tool)) order.add(tool);
    }
    var hidden = hiddenTools.where(order.contains).toSet();
    if (hidden.length >= order.length) hidden = <StrokeTool>{};

    return copyWith(
      defaultTool: defaultTool == StrokeTool.highlighter
          ? StrokeTool.highlighter
          : StrokeTool.pen,
      penWidth: _clampWidth(penWidth, TipSize.penMin, TipSize.penMax, 2),
      highlighterWidth: _clampWidth(
        highlighterWidth,
        TipSize.highlighterMin,
        TipSize.highlighterMax,
        3,
      ),
      defaultZoom: zoomLevels.contains(defaultZoom) ? defaultZoom : 1.0,
      undoLimit: undoLimits.contains(undoLimit) ? undoLimit : 200,
      toolbarOrder: List<StrokeTool>.unmodifiable(order),
      hiddenTools: Set<StrokeTool>.unmodifiable(hidden),
    );
  }

  static double _clampWidth(double v, double lo, double hi, double fallback) =>
      v.isFinite ? v.clamp(lo, hi).toDouble() : fallback;
}
