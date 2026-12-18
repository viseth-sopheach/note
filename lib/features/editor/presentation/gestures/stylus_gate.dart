import 'dart:async';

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

  /// Devices whose stylus is currently in range without touching the screen.
  static final Set<int> _hovering = <int>{};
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
    _hovering.clear();
    contact.value = false;
    active.value = false;
  }

  static void _route(PointerEvent e) {
    if (!isStylus(e)) return;
    if (e is PointerDownEvent) {
      _down[e.pointer] = e.device;
      _hovering.remove(e.device);
    } else if (e is PointerUpEvent || e is PointerCancelEvent) {
      _down.remove(e.pointer);
      if (e is PointerCancelEvent) _hovering.remove(e.device);
    } else if (e is PointerHoverEvent ||
        (e is PointerMoveEvent &&
            !_down.containsKey(e.pointer) &&
            e.buttons == 0)) {
      _hovering.add(e.device);
    } else if (e is PointerRemovedEvent) {
      _down.removeWhere((_, device) => device == e.device);
      _hovering.remove(e.device);
    } else {
      return;
    }
    _sync();
  }

  static void _sync() {
    contact.value = _down.isNotEmpty;
    if (_down.isNotEmpty) {
      _timer?.cancel();
      _timer = null;
      active.value = true;
      return;
    }
    if (_hovering.isNotEmpty) {
      _timer?.cancel();
      _timer = null;
      active.value = true;
      return;
    }
    if (!active.value) return;
    active.value = true;
    _timer?.cancel();
    _timer = Timer(_linger, () {
      _timer = null;
      if (_down.isEmpty) active.value = false;
    });
  }
}
