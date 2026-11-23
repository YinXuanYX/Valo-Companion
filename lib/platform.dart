import 'package:flutter/services.dart';

const _channel = MethodChannel('valo/platform');

/// The app's private files dir (survives restarts; wiped on uninstall or "Clear data").
Future<String> filesDir() async => (await _channel.invokeMethod<String>('filesDir'))!;

/// App-specific external storage (`/sdcard/Android/data/<pkg>/files`), or null if unavailable.
Future<String?> externalFilesDir() => _channel.invokeMethod<String>('externalFilesDir');

/// Milliseconds since Android started this app's process. Used by the startup probe.
Future<int> msSinceProcessStart() async => (await _channel.invokeMethod<int>('msSinceProcessStart'))!;
