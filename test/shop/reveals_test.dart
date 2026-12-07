import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/shop/reveals.dart';

import '../support/temp_dir.dart';

void main() {
  late Directory dir;
  late DateTime now;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('reveals_test');
    now = DateTime(2026, 11, 24, 12);
  });
  tearDown(() => deleteTempDir(dir));

  void signInAs(String puuid) => File('${dir.path}/account.json').writeAsStringSync(jsonEncode(
      Account(puuid: Puuid(puuid), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));

  /// A fresh container is a fresh app launch: it only knows what was written to disk.
  ProviderContainer launch() {
    final c = ProviderContainer(overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      accountFileProvider.overrideWithValue(File('${dir.path}/account.json')),
      clockProvider.overrideWithValue(() => now),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('a flipped card stays face up after a restart, until its rotation ends', () async {
    signInAs('p1');
    final first = launch();
    await first.read(revealsProvider.future);
    await first.read(revealsProvider.notifier).reveal([dailyRevealKey('a'), nightRevealKey('b')], DateTime(2026, 11, 25));

    expect((await launch().read(revealsProvider.future)).keys, unorderedEquals(['a', 'nm:b']));

    now = DateTime(2026, 11, 25, 0, 1); // the daily reset passed
    expect(await launch().read(revealsProvider.future), isEmpty);
  });

  test("another account never sees this account's flips", () async {
    signInAs('p1');
    final first = launch();
    await first.read(revealsProvider.future);
    await first.read(revealsProvider.notifier).reveal(['a'], DateTime(2026, 11, 25));

    signInAs('p2');
    expect(await launch().read(revealsProvider.future), isEmpty);
  });

  test('the same skin in the daily shop and the Night Market is flipped separately', () {
    expect(dailyRevealKey('x'), isNot(nightRevealKey('x')));
  });

  test('reveal with no keys while empty is a no-op', () async {
    signInAs('p1');
    final c = launch();
    await c.read(revealsProvider.future);
    await c.read(revealsProvider.notifier).reveal(const [], DateTime(2026, 11, 25));
    expect(c.read(revealsProvider).value, isEmpty);
  });
}
