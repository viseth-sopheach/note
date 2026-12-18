import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// Tracks a physical stylus (Apple Pencil) at framework level.
///
/// [active]: stylus touching, hovering, or just lifted (palm rejection).
/// [contact]: stylus touching the screen right now.
///
/// Uses a global pointer route, so up/cancel/removed are never missed even
/// if the widget that saw the pointer-down is disposed.
abstract final class StylusGate {
  static const Duration _linger = Duration(milliseconds: 700);

  static final ValueNotifier<bool> active = ValueNotifier<bool>(false);
  static final ValueNotifier<bool> contact = ValueNotifier<bool>(false);

  /// pointer id -> device id, for stylus pointers that are down.
  static final Map<int, int> _down = <int, int>{};
  static Timer? _timer;
  static int _refs = 0;

  static bool isStylus(PointerEvent e) =>
      e.kind == PointerDeviceKind.stylus ||
      e.kind == PointerDeviceKind.invertedStylus;

  static void attach() {
    if (_refs++ == 0) {
      GestureBinding.instance.pointerRouter.addGlobalRoute(_route);
    }
  }

  static void detach() {
    if (_refs == 0) return;
    if (--_refs == 0) {
      GestureBinding.instance.pointerRouter.removeGlobalRoute(_route);
      reset();
    }
  }

  /// Forgets everything. Never leaves scrolling disabled.
  static void reset() {
    _timer?.cancel();
    _timer = null;
    _down.clear();
    contact.value = false;
    active.value = false;
  }

  static void _route(PointerEvent e) {
    if (!isStylus(e)) return;
    var engage = true;
    if (e is PointerDownEvent) {
      _down[e.pointer] = e.device;
    } else if (e is PointerUpEvent || e is PointerCancelEvent) {
      _down.remove(e.pointer);
    } else if (e is PointerHoverEvent || e is PointerAddedEvent ||
        (e is PointerMoveEvent &&
            !_down.containsKey(e.pointer) &&
            e.buttons == 0)) {
      // A hover from a device proves none of its pointers is still down.
      _down.removeWhere((_, device) => device == e.device);
    } else if (e is PointerRemovedEvent) {
      _down.removeWhere((_, device) => device == e.device);
      engage = false;
    } else {
      return;
    }
    _sync(engage: engage);
  }

  static void _sync({required bool engage}) {
    contact.value = _down.isNotEmpty;
    if (_down.isNotEmpty) {
      _timer?.cancel();
      _timer = null;
      active.value = true;
      return;
    }
    if (!engage && !active.value) return;
    active.value = true;
    _timer?.cancel();
    _timer = Timer(_linger, () {
      _timer = null;
      if (_down.isEmpty) active.value = false;
    });
  }
}
