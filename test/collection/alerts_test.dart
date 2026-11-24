import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/collection/alerts.dart';
import 'package:valo_companion/common/providers.dart';

import '../catalog/parse_test.dart' show fixtureData, parse, named;
import '../support/temp_dir.dart';
import 'history_test.dart' show shopOf;

void main() {
  final catalog = parse(fixtureData());
  final odin = named(catalog, 'Altitude Odin'), rgx = named(catalog, 'RGX 11z Pro Vandal');
  final blade = named(catalog, 'RGX 11z Pro Blade');
  final end = DateTime.utc(2026, 11, 25), nmEnd = DateTime.utc(2026, 12, 3);

  test('hits are the starred skins in the daily shop and the Night Market, each with its own key', () {
    final shop = shopOf([odin, rgx], end.add(const Duration(seconds: 9)), night: [blade, odin], nightEnd: nmEnd);
    final hits = wishlistHits(shop, {odin.id, blade.id}, catalog);
    expect([for (final h in hits) (h.skin.name, h.store, h.vp)], [
      ('Altitude Odin', StoreKind.daily, 1775),
      ('RGX 11z Pro Blade', StoreKind.nightMarket, 1065),
      ('Altitude Odin', StoreKind.nightMarket, 1065),
    ]);
    expect(hits.first.key, 'daily:2026-11-25T00:00:00.000Z:${odin.levels.first.id.value}');
    expect(hits.map((h) => h.key).toSet(), hasLength(3));
    expect(wishlistHits(shop, {named(catalog, 'Immortalized Vandal').id}, catalog), isEmpty);
  });

  group('AlertsController', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('alerts_test'));
    tearDown(() => deleteTempDir(dir));

    ProviderContainer app() {
      final c = ProviderContainer(overrides: [filesDirProvider.overrideWithValue(dir.path)]);
      addTearDown(c.dispose);
      return c;
    }

    test('alerts are off until turned on', () async {
      expect((await app().read(alertsProvider.future)).enabled, isFalse);
      await app().read(alertsProvider.notifier).setEnabled(true);
      expect((await app().read(alertsProvider.future)).enabled, isTrue);
    });

    test('a check saves its time and result; announced keys are kept until their rotation ends', () async {
      final c = app();
      final at = DateTime.utc(2026, 11, 24, 0, 10);
      await c.read(alertsProvider.notifier).recordCheck(at: at, result: 'no wishlist skins', announced: [
        'daily:2026-11-24T00:00:00.000Z:old',
        'daily:2026-11-25T00:00:00.000Z:today',
        'nm:2026-12-03T00:00:00.000Z:night',
      ]);
      final saved = await app().read(alertsProvider.future);
      expect((saved.lastCheckAt, saved.lastResult), (at, 'no wishlist skins'));
      expect(saved.notified, {'daily:2026-11-25T00:00:00.000Z:today', 'nm:2026-12-03T00:00:00.000Z:night'});
      expect(saved.enabled, isFalse); // recording a check never switches alerts on
    });
  });
}
