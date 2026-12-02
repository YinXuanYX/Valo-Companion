import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/catalog/store.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/riot/wallet.dart';
import 'package:valo_companion/shop/model.dart';
import 'package:valo_companion/shop/shop_controller.dart';

import '../catalog/parse_test.dart' show fixtureData, parse;
import '../support/fake_http.dart';
import '../support/temp_dir.dart';

const _storefront = '/store/v3/storefront/puuid-1';
final _fixture = File('test/fixtures/riot/storefront.json').readAsStringSync();

void main() {
  test('parses the four daily offers, VP prices and Riot\'s own reset countdown', () {
    final fetched = DateTime(2026, 11, 23, 16, 29);
    final shop = parseShop(jsonDecode(_fixture), fetchedAt: fetched);
    expect(shop.daily.map((o) => o.vp), [1275, 875, 2475, 1275]);
    expect(shop.daily.first.offerId, const SkinLevelId('578e9077-4f88-260c-e54c-b988425c60e4'));
    expect(shop.dailyExpiresAt, fetched.add(const Duration(seconds: 55838)));
  });

  test('items missing from the catalog are reported: 3 daily offers and the 5 Snowfall bundle skins', () {
    final shop = parseShop(jsonDecode(_fixture), fetchedAt: DateTime(2026));
    final missing = unresolvedShopIds(shop, parse(fixtureData())).toList();
    expect(missing, hasLength(8)); // the fixture catalog only has Altitude Odin among them
    expect(missing, isNot(contains('578e9077-4f88-260c-e54c-b988425c60e4')));
  });

  test('unresolvedShopIds detects missing bundle assetId, null banner, non-skin items, and accessories, ignoring other', () {
    const bundleWithoutBannerId = 'a4102640-42ce-c5e8-562a-06937ec4d844';
    const removedBundleId = 'afdba6be-446d-81c3-bf8d-20a6a1cc5af0';
    final base = fixtureData();
    final bundles = base['bundles']!.cast<Map<String, dynamic>>();
    base['bundles'] = [
      for (final b in bundles)
        if (b['uuid'] == bundleWithoutBannerId) {...b, 'displayIcon': null},
    ];
    final catalog = parse(base);
    final fetched = DateTime(2026, 11, 23);
    final knownSkin = const SkinLevelId('578e9077-4f88-260c-e54c-b988425c60e4');
    final shop = Shop(
      daily: [DailyOffer(offerId: knownSkin, vp: 1275)],
      dailyExpiresAt: fetched.add(const Duration(hours: 12)),
      bundles: [
        FeaturedBundle(
          assetId: bundleWithoutBannerId,
          items: const [
            BundleItem(kind: ItemKind.card, itemId: 'missing-card', amount: 1, basePrice: 375, discountedPrice: 375),
            BundleItem(kind: ItemKind.spray, itemId: 'missing-spray', amount: 1, basePrice: 325, discountedPrice: 325),
            BundleItem(kind: ItemKind.buddy, itemId: 'missing-buddy', amount: 1, basePrice: 475, discountedPrice: 475),
            BundleItem(kind: ItemKind.chroma, itemId: 'missing-chroma', amount: 1, basePrice: 15, discountedPrice: 15),
            BundleItem(kind: ItemKind.other, itemId: 'ignored-bundle-other', amount: 1, basePrice: 0, discountedPrice: 0),
          ],
          totalBase: 1190,
          totalDiscounted: 1190,
          expiresAt: fetched.add(const Duration(days: 5)),
          wholesaleOnly: false,
        ),
        FeaturedBundle(
          assetId: removedBundleId,
          items: const [
            BundleItem(kind: ItemKind.card, itemId: 'f35491d4-40a6-9988-1d9e-c097b445428a', amount: 1, basePrice: 575, discountedPrice: 518),
          ],
          totalBase: 575,
          totalDiscounted: 518,
          expiresAt: fetched.add(const Duration(days: 2)),
          wholesaleOnly: true,
        ),
      ],
      nightMarket: null,
      accessories: AccessoryStore(
        offers: const [
          AccessoryOffer(kind: ItemKind.card, itemId: 'f35491d4-40a6-9988-1d9e-c097b445428a', kc: 4000),
          AccessoryOffer(kind: ItemKind.flex, itemId: 'missing-accessory-flex', kc: 6000),
          AccessoryOffer(kind: ItemKind.other, itemId: 'ignored-accessory-other', kc: 1000),
        ],
        expiresAt: fetched.add(const Duration(days: 4)),
      ),
      fetchedAt: fetched,
    );

    expect(
      unresolvedShopIds(shop, catalog),
      unorderedEquals([
        bundleWithoutBannerId,
        removedBundleId,
        'missing-card',
        'missing-spray',
        'missing-buddy',
        'missing-chroma',
        'missing-accessory-flex',
      ]),
    );
  });

  group('ShopController', () {
    late Directory dir;
    late DateTime now;
    late FakeHttp http;
    var puuid = 'puuid-1';

    setUp(() {
      dir = Directory.systemTemp.createTempSync('shop_test');
      now = DateTime(2026, 11, 23, 16, 29);
      puuid = 'puuid-1';
      http = FakeHttp({
        ...valapiRoutes(),
        '/api/token/v1': (200, jsonEncode({'entitlements_token': 'ENT'})),
        _storefront: (200, _fixture),
      });
    });
    tearDown(() {
      FakeHttp.closeAll();
      deleteTempDir(dir);
    });

    ProviderContainer app() {
      final account = File('${dir.path}/account.json')
        ..writeAsStringSync(jsonEncode(
            Account(puuid: Puuid(puuid), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));
      final c = ProviderContainer(overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        dioProvider.overrideWithValue(http.dio()),
        catalogStoreProvider.overrideWithValue(CatalogStore(Directory('${dir.path}/catalog'), http.dio())),
        accountFileProvider.overrideWithValue(account),
        reauthProvider.overrideWithValue(() async => const Reauthed(
            RiotTokens(accessToken: 'A', idToken: 'I', expiresIn: Duration(hours: 1)))),
        clearCookiesProvider.overrideWithValue(() async {}),
        clockProvider.overrideWithValue(() => now),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    int storefrontCalls() => http.requests.where((p) => p.startsWith('/store/v3/storefront/')).length;

    test('reopening before the reset makes zero storefront requests', () async {
      expect((await app().read(shopProvider.future))!.daily, hasLength(4));
      expect(storefrontCalls(), 1);

      now = now.add(const Duration(hours: 10)); // still before the 15.5 h countdown ends
      expect((await app().read(shopProvider.future))!.daily, hasLength(4));
      expect(storefrontCalls(), 1);
    });

    test('a keep-until-refresh resource (the wallet) is never refetched on its own, only by a refresh', () async {
      http.routes['/store/v1/wallet/puuid-1'] = (200, jsonEncode({'Balances': {vpCurrency: 100}}));
      int walletCalls() => http.requests.where((p) => p.startsWith('/store/v1/wallet/')).length;
      expect((await app().read(walletProvider.future))!.vp, 100);

      now = now.add(const Duration(days: 30));
      http.routes['/store/v1/wallet/puuid-1'] = (200, jsonEncode({'Balances': {vpCurrency: 250}}));
      final c = app();
      expect((await c.read(walletProvider.future))!.vp, 100);
      expect(walletCalls(), 1);

      await c.read(walletProvider.notifier).refresh();
      expect(c.read(walletProvider).value!.vp, 250);
      expect(walletCalls(), 2);
    });

    test('after the reset the shop is fetched again', () async {
      await app().read(shopProvider.future);
      now = now.add(const Duration(hours: 16));
      await app().read(shopProvider.future);
      expect(storefrontCalls(), 2);
    });

    test("another account's cached shop is never shown", () async {
      await app().read(shopProvider.future);
      puuid = 'puuid-2';
      http.routes['/store/v3/storefront/puuid-2'] = (200, _fixture);
      await app().read(shopProvider.future);
      // Not `.last`: the catalog's background patch check can land after it.
      expect(http.requests, contains('/store/v3/storefront/puuid-2'));
    });

    test('pull-to-refresh within 30 s is a no-op; after 30 s it fetches', () async {
      final c = app();
      await c.read(shopProvider.future);
      now = now.add(const Duration(seconds: 10));
      expect(await c.read(shopProvider.notifier).refresh(), const Duration(seconds: 20));
      expect(storefrontCalls(), 1);

      now = now.add(const Duration(seconds: 25));
      expect(await c.read(shopProvider.notifier).refresh(), isNull);
      expect(storefrontCalls(), 2);
    });

    test('a failed refresh throws and keeps the current shop on screen', () async {
      final c = app();
      await c.read(shopProvider.future);
      now = now.add(const Duration(minutes: 1));
      http.sequences[_storefront] = [(500, 'down')];
      await expectLater(c.read(shopProvider.notifier).refresh(), throwsA(anything));
      expect(c.read(shopProvider).value!.daily, hasLength(4));
    });

    test('a featured bundle expiring before daily reset triggers a fresh storefront; a 0 s bundle does not', () async {
      String withBundleDuration(int seconds) {
        final raw = jsonDecode(_fixture) as Map<String, dynamic>;
        final bundles = ((raw['FeaturedBundle'] as Map<String, dynamic>)['Bundles'] as List).cast<Map<String, dynamic>>();
        bundles.last['DurationRemainingInSeconds'] = seconds;
        return jsonEncode(raw);
      }

      http.routes[_storefront] = (200, withBundleDuration(7200));
      await app().read(shopProvider.future);
      expect(storefrontCalls(), 1);

      now = now.add(const Duration(hours: 3));
      http.routes[_storefront] = (200, withBundleDuration(0));
      await app().read(shopProvider.future);
      expect(storefrontCalls(), 2);

      now = now.add(const Duration(hours: 1));
      await app().read(shopProvider.future);
      expect(storefrontCalls(), 2);
    });
  });
}
