import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/collection/alerts.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/shop/model.dart';
import 'package:valo_companion/shop/shop_controller.dart';

import '../catalog/parse_test.dart' show fixtureData, parse, named;
import '../support/temp_dir.dart';
import 'history_test.dart' show shopOf;

class _TestShop extends ShopController {
  _TestShop(this.shop);
  final Shop? shop;
  @override
  Future<Shop?> build() async => shop;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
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

    test('alerts are off until turned on, and notify defaults to true', () async {
      final initial = await app().read(alertsProvider.future);
      expect(initial.enabled, isFalse);
      expect(initial.notify, isTrue);
      await app().read(alertsProvider.notifier).setEnabled(true);
      expect((await app().read(alertsProvider.future)).enabled, isTrue);
    });

    test('alerts.json {"enabled": true} without notify loads as enabled + notify; setNotify persists', () async {
      File('${dir.path}/alerts.json').writeAsStringSync(jsonEncode({'enabled': true}));
      final loaded = await app().read(alertsProvider.future);
      expect(loaded.enabled, isTrue);
      expect(loaded.notify, isTrue);

      await app().read(alertsProvider.notifier).setNotify(false);
      final afterOff = await app().read(alertsProvider.future);
      expect(afterOff.enabled, isTrue);
      expect(afterOff.notify, isFalse);
      final raw = jsonDecode(File('${dir.path}/alerts.json').readAsStringSync()) as Map<String, dynamic>;
      expect(raw['enabled'], isTrue);
      expect(raw['notify'], isFalse);

      await app().read(alertsProvider.notifier).setNotify(true);
      expect((await app().read(alertsProvider.future)).notify, isTrue);
    });

    test('setEnabled(false) cancels the booked job and preserves notify', () async {
      final calls = <(String, Object?)>[];
      const channel = MethodChannel('valo/platform');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add((call.method, call.arguments));
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));

      final c = app();
      await c.read(alertsProvider.notifier).setEnabled(true);
      await c.read(alertsProvider.notifier).setNotify(false);
      expect(calls, isEmpty);

      await c.read(alertsProvider.notifier).setEnabled(false);
      expect(calls, [('cancelShopCheck', null)]);
      final saved = await app().read(alertsProvider.future);
      expect(saved.enabled, isFalse);
      expect(saved.notify, isFalse);
    });

    test('alertScheduleProvider books only while enabled and a shop is loaded', () async {
      final calls = <(String, Object?)>[];
      const channel = MethodChannel('valo/platform');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add((call.method, call.arguments));
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));

      final shop = shopOf([odin, rgx], end);

      // Disabled + shop loaded: nothing booked.
      final disabledWithShop = ProviderContainer(overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        shopProvider.overrideWith(() => _TestShop(shop)),
      ]);
      addTearDown(disabledWithShop.dispose);
      disabledWithShop.listen(alertScheduleProvider, (_, _) {});
      await disabledWithShop.read(alertsProvider.future);
      await disabledWithShop.read(shopProvider.future);
      expect(calls, isEmpty);

      // Enabled + no shop: nothing booked.
      File('${dir.path}/alerts.json').writeAsStringSync(jsonEncode({'enabled': true}));
      final enabledNoShop = ProviderContainer(overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        shopProvider.overrideWith(() => _TestShop(null)),
      ]);
      addTearDown(enabledNoShop.dispose);
      enabledNoShop.listen(alertScheduleProvider, (_, _) {});
      await enabledNoShop.read(alertsProvider.future);
      await enabledNoShop.read(shopProvider.future);
      await Future<void>.delayed(Duration.zero);
      expect(calls, isEmpty);

      // Enabled + shop loaded: books once for nextCheckAfter(reset), and changing notify doesn't cancel.
      final enabledWithShop = ProviderContainer(overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        shopProvider.overrideWith(() => _TestShop(shop)),
      ]);
      addTearDown(enabledWithShop.dispose);
      enabledWithShop.listen(alertScheduleProvider, (_, _) {});
      await enabledWithShop.read(alertsProvider.future);
      await enabledWithShop.read(shopProvider.future);
      await Future<void>.delayed(Duration.zero);
      expect(calls, hasLength(1));
      expect(calls.single.$1, 'scheduleShopCheck');
      expect(calls.single.$2, {'at': nextCheckAfter(end).millisecondsSinceEpoch, 'force': false});

      await enabledWithShop.read(alertsProvider.notifier).setNotify(false);
      expect(calls.where((c) => c.$1 == 'cancelShopCheck'), isEmpty);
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
