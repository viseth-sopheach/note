import 'package:flutter/foundation.dart';

import '../domain/stroke_tool.dart';

/// Tool, color and width shared by every page of the open notebook.
/// Pen, Physical Pen and Auto Alphabet Pen share one color and width;
/// the highlighter keeps its own.
class ToolSettings extends ChangeNotifier {
  ToolSettings({
    StrokeTool tool = StrokeTool.pen,
    int penColorValue = 0xFF1B1B1F,
    int highlighterColorValue = 0xFFFFEB3B,
    double penWidth = 2,
    double highlighterWidth = 3,
    bool shapeRecognition = true,
    double eraserRadius = eraserDefault,
    double laserScale = laserDefault,
  }) : _tool = tool,
       _penColor = penColorValue,
       _highlighterColor = highlighterColorValue,
       _storedPenWidth = penWidth,
       _storedHighlighterWidth = highlighterWidth,
       _shapeRecognitionEnabled = shapeRecognition,
       _storedEraserRadius = eraserRadius,
       _storedLaserScale = laserScale {
    _colorValue = tool == StrokeTool.highlighter
        ? _highlighterColor
        : _penColor;
    _width = tool == StrokeTool.highlighter
        ? _storedHighlighterWidth
        : _storedPenWidth;
  }

  static const double eraserMin = 4;
  static const double eraserMax = 48;
  static const double eraserDefault = 10;

  static const double laserMin = 0.4;
  static const double laserMax = 3.0;
  static const double laserDefault = 1.0;

  StrokeTool _tool;
  int _penColor;
  int _highlighterColor;
  double _storedPenWidth;
  double _storedHighlighterWidth;
  bool _shapeRecognitionEnabled;
  double _storedEraserRadius;
  double _storedLaserScale;
  late int _colorValue;
  late double _width;

  StrokeTool get tool => _tool;
  int get colorValue => _colorValue;
  double get width => _width;
  double get penWidth => _storedPenWidth;
  double get highlighterWidth => _storedHighlighterWidth;
  double get eraserRadius => _storedEraserRadius;
  double get laserScale => _storedLaserScale;

  /// Hold at the end of a pen or highlighter stroke to snap it to a shape.
  bool get shapeRecognition => _shapeRecognitionEnabled;

  bool get _usesPenSlot => _tool == StrokeTool.pen || _tool.isNaturalPen;

  void selectShapeRecognition(bool enabled) {
    if (enabled == _shapeRecognitionEnabled) return;
    _shapeRecognitionEnabled = enabled;
    notifyListeners();
  }

  void selectTool(StrokeTool tool) {
    if (tool == _tool) return;

    _tool = tool;

    switch (tool) {
      case StrokeTool.pen:
      case StrokeTool.physicalPen:
      case StrokeTool.autoPen:
        _colorValue = _penColor;
        _width = _storedPenWidth;
      case StrokeTool.highlighter:
        _colorValue = _highlighterColor;
        _width = _storedHighlighterWidth;
      default:
        break;
    }

    notifyListeners();
  }

  void selectColor(int colorValue) {
    if (colorValue == _colorValue) return;

    _colorValue = colorValue;

    if (_usesPenSlot) _penColor = colorValue;
    if (_tool == StrokeTool.highlighter) _highlighterColor = colorValue;

    notifyListeners();
  }

  void selectWidth(double width) {
    if (width == _width) return;

    _width = width;

    if (_usesPenSlot) _storedPenWidth = width;
    if (_tool == StrokeTool.highlighter) _storedHighlighterWidth = width;

    notifyListeners();
  }

  void selectEraserRadius(double radius) {
    final v = radius.clamp(eraserMin, eraserMax).toDouble();
    if (v == _storedEraserRadius) return;
    _storedEraserRadius = v;
    notifyListeners();
  }

  void selectLaserScale(double v) {
    final s = v.clamp(laserMin, laserMax).toDouble();
    if (s == _storedLaserScale) return;
    _storedLaserScale = s;
    notifyListeners();
  }
}
