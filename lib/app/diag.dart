import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../common/diag_log.dart';
import '../platform.dart';

/// Build with `--dart-define=DIAG=true` to show perf probes on screen. This phone blocks logcat and release
/// builds aren't debuggable, so the screen is the only way to read them.
const diagEnabled = bool.fromEnvironment('DIAG');

/// Probe name -> milliseconds from process start to the first frame that showed it.
final probes = ValueNotifier<Map<String, int>>(const {});

final _frames = <FrameTiming>[];
bool _collecting = false, _registered = false;

/// Starts collecting frame timings (e.g. at a scroll's start).
void frameStatsStart() {
  if (!diagEnabled) return;
  if (!_registered) {
    SchedulerBinding.instance.addTimingsCallback((t) {
      if (_collecting) _frames.addAll(t);
    });
    _registered = true;
  }
  _frames.clear();
  _collecting = true;
}

/// Logs how many frames since [frameStatsStart] missed the 120 Hz (8.3 ms) and 60 Hz (16.7 ms) budgets.
/// Timings arrive in batches (about once a second in release), so it waits before summarising.
void frameStatsReport(String label) {
  if (!diagEnabled || !_collecting) return;
  Future<void>.delayed(const Duration(milliseconds: 1500), () {
    _collecting = false;
    final n = _frames.length;
    if (n == 0) return;
    int over(double ms) => _frames
        .where((f) => f.buildDuration.inMicroseconds > ms * 1000 || f.rasterDuration.inMicroseconds > ms * 1000)
        .length;
    final raster = _frames.map((f) => f.rasterDuration.inMicroseconds).toList()..sort();
    final build = _frames.map((f) => f.buildDuration.inMicroseconds).toList()..sort();
    String p90(List<int> us) => (us[(us.length * 0.9).floor().clamp(0, us.length - 1)] / 1000).toStringAsFixed(1);
    final o16 = over(16.7), o8 = over(8.3);
    diag('$label: $n frames, >16.7ms $o16 (${(100 * o16 / n).toStringAsFixed(1)}%), '
        '>8.3ms $o8 (${(100 * o8 / n).toStringAsFixed(1)}%), p90 build ${p90(build)} raster ${p90(raster)} ms');
  });
}

/// Call when content is first built; records the time once, after that frame is drawn.
void recordProbe(String name) {
  if (!diagEnabled || probes.value.containsKey(name)) return;
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    final ms = await msSinceProcessStart();
    if (!probes.value.containsKey(name)) probes.value = {...probes.value, name: ms};
  });
}
