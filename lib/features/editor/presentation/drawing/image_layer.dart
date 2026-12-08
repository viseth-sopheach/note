import 'dart:io';

import 'package:flutter/material.dart';

import '../../application/drawing_controller.dart';
import '../../application/page_images_controller.dart';
import '../../application/image_ink_controllers.dart';
import '../../domain/page_image.dart';
import '../../domain/stroke_tool.dart';
import 'drawing_surface.dart';
import 'ink_layers.dart';
import 'element_chrome.dart';

/// Images of one page with a selection border, four corner resize handles
/// and a delete button. Place it inside the page cell, below the ink layers.
/// [origin] is the paper corner inside the cell. [scale] returns the zoom.
///
/// An image is grabbed when it is selected, or when the select tool is
/// active. Every other touch passes through, so drawing over images works.
class ImageLayer extends StatelessWidget {
  const ImageLayer({
    super.key,
    required this.controller,
    required this.drawing,
    required this.ink,
    required this.allowTouch,
    required this.scale,
    this.origin = Offset.zero,
    this.onDragStart,
    this.onDragEnd,
  });

  final PageImagesController controller;
  final DrawingController drawing;
  final ImageInkControllers ink;
  final bool allowTouch;
  final double Function() scale;
  final Offset origin;
  final VoidCallback? onDragStart;
  final ValueChanged<String>? onDragEnd;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller, drawing.settings]),
      builder: (context, _) {
        final selectActive = drawing.tool == StrokeTool.select;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            for (final image in controller.images)
              _ImageItem(
                key: ValueKey(image.id),
                image: image,
                ink: ink.controllerFor(image),
                drawing: drawing,
                allowTouch: allowTouch,
                controller: controller,
                origin: origin,
                scale: scale,
                selected: image.id == controller.selectedId,
                selectToolActive: selectActive,
                onDragStart: onDragStart,
                onDragEnd: onDragEnd,
              ),
          ],
        );
      },
    );
  }
}

class _ImageItem extends StatelessWidget {
  const _ImageItem({
    super.key,
    required this.image,
    required this.ink,
    required this.drawing,
    required this.allowTouch,
    required this.controller,
    required this.origin,
    required this.scale,
    required this.selected,
    required this.selectToolActive,
    this.onDragStart,
    this.onDragEnd,
  });

  final PageImage image;
  final DrawingController ink;
  final DrawingController drawing;
  final bool allowTouch;
  final PageImagesController controller;
  final Offset origin;
  final double Function() scale;
  final bool selected;
  final bool selectToolActive;
  final VoidCallback? onDragStart;
  final ValueChanged<String>? onDragEnd;

  static const double _pad = PageImagesController.handleReach;
  static const double _handleBox = _pad * 2;

  @override
  Widget build(BuildContext context) {
    final grabbable = selected || selectToolActive;

    void dragStart() {
      controller
        ..select(image.id)
        ..beginInteraction()
        ..bringToFront(image.id);
      onDragStart?.call();
    }

    void dragMove(Offset d) {
      final s = scale();
      controller.moveBy(image.id, d.dx / s, d.dy / s, clamp: false);
    }

    void dragEnd() {
      onDragEnd?.call(image.id);
      controller.endInteraction();
    }

    Widget handle(ImageCorner corner) {
      final fx = (corner == ImageCorner.topLeft ||
              corner == ImageCorner.bottomLeft)
          ? -1
          : 1;
      final fy = (corner == ImageCorner.topLeft ||
              corner == ImageCorner.topRight)
          ? -1
          : 1;
      return _CornerHandle(
        corner: corner,
        onStart: controller.beginInteraction,
        onResize: (d) {
          final s = scale();
          if (image.isSticky) {
            controller.resizeFree(image.id, fx, fy, d.dx / s, d.dy / s);
          } else {
            controller.resizeBy(image.id, corner, d.dx / s, d.dy / s);
          }
        },
        onEnd: controller.endInteraction,
      );
    }

    Widget edge({
      required bool horizontal,
      required int fx,
      required int fy,
      required MouseCursor cursor,
      double? left,
      double? top,
    }) => Positioned(
      left: left,
      top: top,
      width: horizontal ? 48 : 16,
      height: horizontal ? 16 : 48,
      child: _EdgeHandle(
        horizontal: horizontal,
        cursor: cursor,
        onStart: controller.beginInteraction,
        onResize: (d) {
          final s = scale();
          controller.resizeFree(image.id, fx, fy, d.dx / s, d.dy / s);
        },
        onEnd: controller.endInteraction,
      ),
    );

    final boxW = image.width + _pad * 2;
    final boxH = image.height + _pad * 2;

    // The box is larger than the image so the corner handles stay inside it
    // and can be hit-tested.
    return Positioned(
      left: origin.dx + image.x - _pad,
      top: origin.dy + image.y - _pad,
      width: image.width + _pad * 2,
      height: image.height + _pad * 2,
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(_pad),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  IgnorePointer(
                    ignoring: !grabbable,
                    child: PointerDrag(
                      onStart: dragStart,
                      onDelta: dragMove,
                      onEnd: dragEnd,
                      child: _Picture(
                        path: image.path,
                        selected: selected,
                        isSticky: image.isSticky,
                        stickyColorValue: image.stickyColorValue,
                      ),
                    ),
                  ),
                  if (drawing.tool != StrokeTool.select)
                    Positioned.fill(
                      child: FittedBox(
                        fit: BoxFit.fill,
                        child: SizedBox(
                          width: image.inkWidth > 0
                              ? image.inkWidth
                              : image.width,
                          height: image.inkHeight > 0
                              ? image.inkHeight
                              : image.height,
                          child: DrawingSurface(
                            controller: ink,
                            allowTouch: allowTouch,
                            claimDrawingGestures: true,
                            bounds: Rect.fromLTWH(
                              0,
                              0,
                              image.inkWidth > 0 ? image.inkWidth : image.width,
                              image.inkHeight > 0
                                  ? image.inkHeight
                                  : image.height,
                            ),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                CommittedInkLayer(controller: ink),
                                LiveInkLayer(controller: ink),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (selected)
            Positioned.fill(
              child: ElementMoveFrame(
                inset: _pad,
                onStart: dragStart,
                onDelta: dragMove,
                onEnd: dragEnd,
              ),
            ),
          if (selected) ...[
            Positioned(
              left: 0,
              top: 0,
              width: _handleBox,
              height: _handleBox,
              child: handle(ImageCorner.topLeft),
            ),
            Positioned(
              right: 0,
              top: 0,
              width: _handleBox,
              height: _handleBox,
              child: handle(ImageCorner.topRight),
            ),
            Positioned(
              left: 0,
              bottom: 0,
              width: _handleBox,
              height: _handleBox,
              child: handle(ImageCorner.bottomLeft),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              width: _handleBox,
              height: _handleBox,
              child: handle(ImageCorner.bottomRight),
            ),
            if (image.isSticky) ...[
              if (image.width >= 120) ...[
                edge(
                  horizontal: true,
                  fx: 0,
                  fy: -1,
                  cursor: SystemMouseCursors.resizeUpDown,
                  left: (boxW - 48) / 2,
                  top: _pad - 8,
                ),
                edge(
                  horizontal: true,
                  fx: 0,
                  fy: 1,
                  cursor: SystemMouseCursors.resizeUpDown,
                  left: (boxW - 48) / 2,
                  top: boxH - _pad - 8,
                ),
              ],
              if (image.height >= 96) ...[
                edge(
                  horizontal: false,
                  fx: -1,
                  fy: 0,
                  cursor: SystemMouseCursors.resizeLeftRight,
                  left: _pad - 8,
                  top: (boxH - 48) / 2,
                ),
                edge(
                  horizontal: false,
                  fx: 1,
                  fy: 0,
                  cursor: SystemMouseCursors.resizeLeftRight,
                  left: boxW - _pad - 8,
                  top: (boxH - 48) / 2,
                ),
              ],
            ],
            if (image.width >= 96)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.topCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(top: _pad + 8),
                    child: ElementDeleteButton(
                      onPressed: controller.deleteSelected,
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Picture extends StatelessWidget {
  const _Picture({
    required this.path,
    required this.selected,
    required this.isSticky,
    required this.stickyColorValue,
  });

  final String path;
  final bool selected;
  final bool isSticky;
  final int stickyColorValue;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      image: true,
      label: isSticky ? 'Sticky note' : 'Image',
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: isSticky ? BorderRadius.circular(4) : null,
          border: selected
              ? Border.all(color: kElementAccent, width: 1.5)
              : null,
        ),
        child: isSticky
            ? DecoratedBox(
                decoration: BoxDecoration(
                  color: Color(stickyColorValue),
                  borderRadius: BorderRadius.circular(4),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x33000000),
                      blurRadius: 7,
                      offset: Offset(1, 3),
                    ),
                  ],
                ),
              )
            : Image.file(
                File(path),
                fit: BoxFit.fill,
                cacheWidth: 2048,
                filterQuality: FilterQuality.high,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => const ColoredBox(
                  color: Color(0x22000000),
                  child: Center(child: Icon(Icons.broken_image_outlined)),
                ),
              ),
      ),
    );
  }
}

class _CornerHandle extends StatelessWidget {
  const _CornerHandle({
    required this.corner,
    required this.onStart,
    required this.onResize,
    required this.onEnd,
  });

  final ImageCorner corner;
  final VoidCallback onStart;
  final ValueChanged<Offset> onResize;
  final VoidCallback onEnd;

  MouseCursor get _cursor =>
      corner == ImageCorner.topLeft || corner == ImageCorner.bottomRight
      ? SystemMouseCursors.resizeUpLeftDownRight
      : SystemMouseCursors.resizeUpRightDownLeft;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Resize image',
      child: PointerDrag(
        cursor: _cursor,
        onStart: onStart,
        onDelta: onResize,
        onEnd: onEnd,
        child: Center(
          child: Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: Colors.white,
              shape: BoxShape.circle,
              border: Border.all(color: kElementAccent, width: 2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EdgeHandle extends StatelessWidget {
  const _EdgeHandle({
    required this.horizontal,
    required this.cursor,
    required this.onStart,
    required this.onResize,
    required this.onEnd,
  });

  final bool horizontal;
  final MouseCursor cursor;
  final VoidCallback onStart;
  final ValueChanged<Offset> onResize;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Resize sticky note',
      child: PointerDrag(
        cursor: cursor,
        onStart: onStart,
        onDelta: onResize,
        onEnd: onEnd,
        child: Center(
          child: Container(
            width: horizontal ? 24 : 8,
            height: horizontal ? 8 : 24,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: kElementAccent, width: 1.75),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 4,
                  offset: Offset(0, 1),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
