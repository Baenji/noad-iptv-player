import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Handy oder Computer? (In Tests über debugDefaultTargetPlatformOverride umschaltbar.)
bool get isAndroid => defaultTargetPlatform == TargetPlatform.android;

bool get isMobile =>
    defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS;

/// Android-Funktionen, die Flutter nicht mitbringt (siehe MainActivity.kt).
class Device {
  static const _ch = MethodChannel('noad/device');

  static void listen({required ValueChanged<bool> onPip, required VoidCallback onTogglePlay}) {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'pipChanged') onPip(call.arguments == true);
      if (call.method == 'togglePlay') onTogglePlay();
    });
  }

  static Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _ch.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<bool> pipSupported() async => await _call<bool>('pipSupported') ?? false;
  static Future<bool> enterPip() async => await _call<bool>('enterPip') ?? false;

  static Future<void> updatePip({
    required bool wanted,
    required bool playing,
    required int width,
    required int height,
  }) =>
      _call<void>('updatePip', {'wanted': wanted, 'playing': playing, 'width': width, 'height': height});

  static Future<double> volume() async => await _call<double>('getVolume') ?? 0.5;
  static Future<void> setVolume(double v) => _call<void>('setVolume', {'value': v});
  static Future<double> brightness() async => await _call<double>('getBrightness') ?? 0.5;

  /// -1 stellt die Systemhelligkeit wieder her.
  static Future<void> setBrightness(double v) => _call<void>('setBrightness', {'value': v});
}
