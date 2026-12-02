import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('valo/platform');

/// Tab name pushed from Android (e.g. tapping the home screen widget). Listeners reset it to null once handled.
final openTabRequest = ValueNotifier<String?>(null);

/// Installs the incoming `valo/platform` call handler once at app startup.
void initPlatformHandlers() {
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'openTab' && call.arguments is String) {
      openTabRequest.value = call.arguments as String;
    }
  });
}

/// The app's private files dir (survives restarts; wiped on uninstall or "Clear data").
Future<String> filesDir() async => (await _channel.invokeMethod<String>('filesDir'))!;

/// App-specific external storage (`/sdcard/Android/data/<pkg>/files`), or null if unavailable.
Future<String?> externalFilesDir() => _channel.invokeMethod<String>('externalFilesDir');

/// Books the background shop check (ShopCheckJob.kt) for [at], replacing any booked one. [force] (DIAG test runs)
/// makes that run fetch the shop even when the app already loaded it.
Future<void> scheduleShopCheck(DateTime at, {bool force = false}) =>
    _channel.invokeMethod('scheduleShopCheck', {'at': at.millisecondsSinceEpoch, 'force': force});

Future<void> cancelShopCheck() => _channel.invokeMethod('cancelShopCheck');

/// Whether the app may show notifications right now (the user can turn them off in Android settings).
Future<bool> notificationsAllowed() async => (await _channel.invokeMethod<bool>('notificationsAllowed'))!;

/// Asks for the notification permission on Android 13+. True when notifications can be shown.
Future<bool> requestNotifications() async => (await _channel.invokeMethod<bool>('requestNotifications'))!;

/// This app's page in Android settings (notifications, battery use).
Future<void> openAppSettings() => _channel.invokeMethod('openAppSettings');

/// Asks Android to redraw the home screen shop widget from `widget_shop.json`.
Future<void> updateShopWidget() => _channel.invokeMethod('updateShopWidget');

Future<bool> _invokeBool(String method) async {
  try {
    return (await _channel.invokeMethod<bool>(method)) ?? false;
  } on MissingPluginException {
    return false;
  }
}

/// Whether at least one shop widget is currently placed on the home screen.
Future<bool> hasShopWidget() => _invokeBool('hasShopWidget');

/// Whether the current launcher supports pinning the shop widget from inside the app.
Future<bool> canPinShopWidget() => _invokeBool('canPinShopWidget');

/// Asks Android to pin the shop widget to the home screen.
Future<bool> requestPinShopWidget() => _invokeBool('requestPinShopWidget');

/// Device manufacturer from Android's `Build.MANUFACTURER`, or empty if unavailable.
Future<String> deviceManufacturer() async {
  try {
    return (await _channel.invokeMethod<String>('manufacturer')) ?? '';
  } on MissingPluginException {
    return '';
  }
}
