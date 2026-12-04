/// Android home-screen pinned shortcut helper for «روضة البيت».
///
/// Uses [appChannel] (`almorabbi/app`) wired in `MainActivity.kt` via
/// AndroidX `ShortcutManagerCompat.requestPinShortcut`, which needs no manifest
/// permissions on Android 8+. Returns false gracefully on non-Android targets,
/// tests without a platform handler, or launchers that disallow pinned shortcuts.
library;

import 'package:flutter/services.dart';

import 'app_closer.dart' show appChannel;

Future<bool> canPinKgHomeShortcut({
  MethodChannel channel = appChannel,
  Duration timeout = const Duration(seconds: 3),
}) async {
  try {
    final supported = await channel
        .invokeMethod<bool>('canPinKgHomeShortcut')
        .timeout(timeout);
    return supported == true;
  } catch (_) {
    return false;
  }
}

Future<bool> requestPinKgHomeShortcut({
  required String shortLabel,
  String? longLabel,
  MethodChannel channel = appChannel,
  Duration timeout = const Duration(seconds: 3),
}) async {
  try {
    final ok = await channel
        .invokeMethod<bool>('pinKgHomeShortcut', <String, String>{
          'shortLabel': shortLabel,
          'longLabel': longLabel ?? shortLabel,
        })
        .timeout(timeout);
    return ok == true;
  } catch (_) {
    return false;
  }
}
