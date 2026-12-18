import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quill_notes/features/editor/presentation/gestures/stylus_gate.dart';

void main() {
  setUp(StylusGate.attach);
  tearDown(() {
    StylusGate.detach();
    StylusGate.reset();
  });

  Future<void> pump(WidgetTester t) => t.pumpWidget(const SizedBox.expand());

  testWidgets('stylus contact sets contact and active, lifts after linger',
      (t) async {
    await pump(t);
    final g = await t.startGesture(const Offset(10, 10),
        kind: PointerDeviceKind.stylus);
    expect(StylusGate.contact.value, isTrue);
    expect(StylusGate.active.value, isTrue);

    await g.up();
    expect(StylusGate.contact.value, isFalse);
    expect(StylusGate.active.value, isTrue);

    await t.pump(const Duration(milliseconds: 800));
    expect(StylusGate.active.value, isFalse);
  });

  testWidgets('cancel releases contact', (t) async {
    await pump(t);
    final g = await t.startGesture(const Offset(10, 10),
        kind: PointerDeviceKind.stylus);
    await g.cancel();
    expect(StylusGate.contact.value, isFalse);
    await t.pump(const Duration(milliseconds: 800));
    expect(StylusGate.active.value, isFalse);
  });

  testWidgets('stylus hover activates without contact', (t) async {
    await pump(t);
    final h = await t.createGesture(kind: PointerDeviceKind.stylus);
    await h.addPointer(location: const Offset(5, 5));
    await h.moveTo(const Offset(20, 20));
    expect(StylusGate.active.value, isTrue);
    expect(StylusGate.contact.value, isFalse);
  });

  testWidgets('finger never touches the gate', (t) async {
    await pump(t);
    final g = await t.startGesture(const Offset(10, 10));
    expect(StylusGate.active.value, isFalse);
    expect(StylusGate.contact.value, isFalse);
    await g.up();
  });
}