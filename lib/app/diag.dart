import 'package:material_ui/material_ui.dart';

import '../platform.dart';

/// Build with `--dart-define=DIAG=true` to show perf probes on screen. This phone blocks logcat and release
/// builds aren't debuggable, so the screen is the only way to read them.
const diagEnabled = bool.fromEnvironment('DIAG');

/// Milliseconds from process start to the first frame that contains catalog rows.
final firstRowsMs = ValueNotifier<int?>(null);

/// Call when catalog rows are first built; records the time once, after that frame is drawn.
void recordFirstRows() {
  if (!diagEnabled || firstRowsMs.value != null) return;
  WidgetsBinding.instance.addPostFrameCallback((_) async => firstRowsMs.value ??= await msSinceProcessStart());
}
