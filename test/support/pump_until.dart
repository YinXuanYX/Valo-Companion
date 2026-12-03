import 'package:flutter_test/flutter_test.dart';

/// Pumps until [done] holds, letting real async work (file I/O, isolates) run between frames.
///
/// The budget is wall-clock time, so it is generous: on a busy machine the real I/O behind [done] can take
/// several seconds. Running out fails here, naming the wait, instead of falling through to an assertion
/// that reads like an app bug.
Future<void> pumpUntil(
  WidgetTester tester,
  bool Function() done, {
  Duration timeout = const Duration(seconds: 60),
}) async {
  final limit = DateTime.now().add(timeout);
  while (!done()) {
    if (DateTime.now().isAfter(limit)) fail('pumpUntil: condition not met within ${timeout.inSeconds} s');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await tester.pump(const Duration(milliseconds: 10));
  }
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  await tester.pump(const Duration(milliseconds: 10));
}

/// [pumpUntil] for tests without a [WidgetTester]: waits on real time until [done] holds.
Future<void> waitUntil(bool Function() done, {Duration timeout = const Duration(seconds: 60)}) async {
  final limit = DateTime.now().add(timeout);
  while (!done()) {
    if (DateTime.now().isAfter(limit)) fail('waitUntil: condition not met within ${timeout.inSeconds} s');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  await Future<void>.delayed(const Duration(milliseconds: 20));
}
