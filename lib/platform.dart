import 'package:flutter/services.dart';

const _channel = MethodChannel('valo/platform');

/// The app's private files dir (survives restarts; wiped on uninstall or "Clear data").
Future<String> filesDir() async => (await _channel.invokeMethod<String>('filesDir'))!;

/// App-specific external storage (`/sdcard/Android/data/<pkg>/files`), or null if unavailable.
Future<String?> externalFilesDir() => _channel.invokeMethod<String>('externalFilesDir');

/// Milliseconds since Android started this app's process. Used by the startup probe.
Future<int> msSinceProcessStart() async => (await _channel.invokeMethod<int>('msSinceProcessStart'))!;

/// Books the background shop check (ShopCheckJob.kt) for [at], replacing any booked one.
Future<void> scheduleShopCheck(DateTime at) => _channel.invokeMethod('scheduleShopCheck', at.millisecondsSinceEpoch);

Future<void> cancelShopCheck() => _channel.invokeMethod('cancelShopCheck');

/// Whether the app may show notifications right now (the user can turn them off in Android settings).
Future<bool> notificationsAllowed() async => (await _channel.invokeMethod<bool>('notificationsAllowed'))!;

/// Asks for the notification permission on Android 13+. True when notifications can be shown.
Future<bool> requestNotifications() async => (await _channel.invokeMethod<bool>('requestNotifications'))!;

/// This app's page in Android settings (notifications, battery use).
Future<void> openAppSettings() => _channel.invokeMethod('openAppSettings');
