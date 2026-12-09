import 'dart:async';
import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Keeps the native Windows title bar in step with the resolved app theme.
class WindowThemeSync extends StatefulWidget {
  const WindowThemeSync({super.key, required this.child});

  final Widget child;

  @override
  State<WindowThemeSync> createState() => _WindowThemeSyncState();
}

class _WindowThemeSyncState extends State<WindowThemeSync> {
  static const MethodChannel _channel = MethodChannel('viseth/window');
  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  Brightness? _last;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = Theme.of(context).brightness;
    if (!_supported || brightness == _last) return;
    _last = brightness;
    unawaited(_apply(brightness == Brightness.dark));
  }

  Future<void> _apply(bool dark) async {
    try {
      await _channel.invokeMethod<void>('setDarkMode', dark);
    } on MissingPluginException {
      // Older runner without the channel: keep the system title bar.
    } on PlatformException catch (error, stack) {
      developer.log(
        'Title bar theme failed',
        name: 'app',
        error: error,
        stackTrace: stack,
      );
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
