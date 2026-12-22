import 'package:flutter/services.dart';

const _channel = MethodChannel('valo/platform');

/// The app's private files dir (survives restarts; wiped on uninstall or "Clear data").
Future<String> filesDir() async => (await _channel.invokeMethod<String>('filesDir'))!;

/// The app's private cache dir (where `flutter_cache_manager` stores cached images).
Future<String?> cacheDir() async {
  try {
    return await _channel.invokeMethod<String>('cacheDir');
  } on MissingPluginException {
    return null;
  }
}

/// App-specific external storage (`/sdcard/Android/data/<pkg>/files`), or null if unavailable.
Future<String?> externalFilesDir() => _channel.invokeMethod<String>('externalFilesDir');

/// True on mobile data, metered hotspots, or when offline; false on unmetered Wi-Fi.
Future<bool> isNetworkMetered() async {
  try {
    return await _channel.invokeMethod<bool>('isNetworkMetered') ?? false;
  } on MissingPluginException {
    return false;
  }
}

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
