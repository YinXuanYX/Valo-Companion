import 'package:flutter/foundation.dart';

/// DIAG builds only: a short in-memory event log shown in the account sheet, because this phone blocks logcat.
/// Never log tokens, cookies or full URLs (query/fragment) here.
const diagLogEnabled = bool.fromEnvironment('DIAG');

final diagLog = ValueNotifier<List<String>>(const []);
final _start = DateTime.now();

void diag(String event) {
  if (!diagLogEnabled) return;
  final t = DateTime.now().difference(_start).inMilliseconds;
  final lines = [...diagLog.value, '${(t / 1000).toStringAsFixed(1)}s $event'];
  diagLog.value = lines.length > 40 ? lines.sublist(lines.length - 40) : lines;
}

/// scheme://host/path only.
String safeUrl(String url) {
  final u = Uri.tryParse(url);
  return u == null ? '?' : '${u.host}${u.path}';
}
