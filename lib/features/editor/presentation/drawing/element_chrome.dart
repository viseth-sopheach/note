import 'package:flutter/material.dart';

/// Blue used for selection borders and handles on page elements.
const Color kElementAccent = Color(0xFF0A84FF);

/// Follows one pointer and reports its movement in screen pixels.
/// Uses a raw [Listener], so it keeps receiving moves after the pointer
/// leaves the widget (needed when dragging towards another page).
class PointerDrag extends StatefulWidget {
  const PointerDrag({
    super.key,
    required this.onStart,
    required this.onDelta,
    required this.onEnd,
    required this.child,
    this.cursor = SystemMouseCursors.move,
  });

  final VoidCallback onStart;
  final ValueChanged<Offset> onDelta;
  final VoidCallback onEnd;
  final Widget child;
  final MouseCursor cursor;

  @override
  State<PointerDrag> createState() => _PointerDragState();
}

class _PointerDragState extends State<PointerDrag> {
  int? _pointer;

  void _release(int pointer) {
    if (pointer != _pointer) return;
    _pointer = null;
    widget.onEnd();
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: widget.cursor,
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (_pointer != null) return;
        _pointer = e.pointer;
        widget.onStart();
      },
      onPointerMove: (e) {
        if (e.pointer == _pointer) widget.onDelta(e.delta);
      },
      onPointerUp: (e) => _release(e.pointer),
      onPointerCancel: (e) => _release(e.pointer),
      child: widget.child,
    ),
  );
}

/// Four invisible strips along the border of an element. Dragging them
/// always moves the element, whatever tool is active, so ink and typing
/// inside the element never conflict with moving it.
/// Place it with [Positioned.fill] over an element box that has [inset]
/// pixels of padding around the visible element.
class ElementMoveFrame extends StatelessWidget {
  const ElementMoveFrame({
    super.key,
    required this.inset,
    required this.onStart,
    required this.onDelta,
    required this.onEnd,
    this.band = 16,
  });

  final double inset;
  final double band;
  final VoidCallback onStart;
  final ValueChanged<Offset> onDelta;
  final VoidCallback onEnd;

  @override
  Widget build(BuildContext context) {
    Widget strip({
      double? left,
      double? top,
      double? right,
      double? bottom,
      double? width,
      double? height,
    }) => Positioned(
      left: left,
      top: top,
      right: right,
      bottom: bottom,
      width: width,
      height: height,
      child: PointerDrag(
        onStart: onStart,
        onDelta: onDelta,
        onEnd: onEnd,
        child: const SizedBox.expand(),
      ),
    );

    final edge = inset - band / 2; // band straddles the visible border
    return Stack(
      children: [
        strip(left: 0, right: 0, top: edge, height: band),
        strip(left: 0, right: 0, bottom: edge, height: band),
        strip(top: 0, bottom: 0, left: edge, width: band),
        strip(top: 0, bottom: 0, right: edge, width: band),
      ],
    );
  }
}

/// Small dark circle with a trash icon.
class ElementDeleteButton extends StatelessWidget {
  const ElementDeleteButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Delete',
    child: Material(
      color: const Color(0xCC000000),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: const SizedBox(
          width: 32,
          height: 32,
          child: Icon(Icons.delete_outline, size: 18, color: Colors.white),
        ),
      ),
    ),
  );
}
