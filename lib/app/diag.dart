import 'package:material_ui/material_ui.dart';

import '../platform.dart';

/// Build with `--dart-define=DIAG=true` to show perf probes on screen. This phone blocks logcat and release
/// builds aren't debuggable, so the screen is the only way to read them.
const diagEnabled = bool.fromEnvironment('DIAG');

/// Probe name -> milliseconds from process start to the first frame that showed it.
final probes = ValueNotifier<Map<String, int>>(const {});

/// Call when content is first built; records the time once, after that frame is drawn.
void recordProbe(String name) {
  if (!diagEnabled || probes.value.containsKey(name)) return;
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    final ms = await msSinceProcessStart();
    if (!probes.value.containsKey(name)) probes.value = {...probes.value, name: ms};
  });
}
