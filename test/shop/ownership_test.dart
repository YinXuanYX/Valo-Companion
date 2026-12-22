import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/collection/alerts.dart';
import 'package:valo_companion/owned/model.dart';
import 'package:valo_companion/owned/owned_controller.dart';
import 'package:valo_companion/shop/model.dart';
import 'package:valo_companion/shop/ownership.dart';
import 'package:valo_companion/shop/shop_controller.dart';

import '../catalog/parse_test.dart' show fixtureData, named, parse;
import '../collection/history_test.dart' show shopOf;

class _StaticShop extends ShopController {
  _StaticShop(this.shop);
  final Shop? shop;
  @override
  Future<Shop?> build() async => shop;
}

class _StaticOwned extends OwnedController {
  _StaticOwned(this.owned);
  final Owned? owned;
  @override
  Future<Owned?> build() async => owned;
}

class _CountingAccessories extends OwnedAccessoriesController {
  _CountingAccessories(this.accessories, this.onBuild);
  final OwnedAccessories? accessories;
  final void Function() onBuild;
  @override
  Future<OwnedAccessories?> build() async {
    onBuild();
    return accessories;
  }
}

void main() {
  final catalog = parse(fixtureData());
  final odin = named(catalog, 'Altitude Odin');
  final rgx = named(catalog, 'RGX 11z Pro Vandal');
  final blade = named(catalog, 'RGX 11z Pro Blade');
  final end = DateTime.utc(2026, 11, 25);

  final fullOwned = Owned(
    levels: {odin.levels.first.id, rgx.levels.first.id},
    chromas: {rgx.chromas[2].id},
  );
  const fullAccessories = OwnedAccessories({
    ItemKind.card: {'card-1'},
    ItemKind.spray: {'spray-1'},
    ItemKind.flex: {'flex-1'},
    ItemKind.buddy: {'buddy-lvl-1'},
    ItemKind.title: {'title-1'},
  });

  test('owns checks every ItemKind and never reports owned when that part is not loaded', () {
    final full = ShopOwnership(owned: fullOwned, accessories: fullAccessories);
    expect(full.owns(ItemKind.skin, odin.levels.first.id.value), isTrue);
    expect(full.owns(ItemKind.skin, blade.levels.first.id.value), isFalse);
    expect(full.owns(ItemKind.chroma, rgx.chromas[2].id.value), isTrue);
    expect(full.owns(ItemKind.chroma, rgx.chromas[1].id.value), isFalse);
    expect(full.owns(ItemKind.card, 'card-1'), isTrue);
    expect(full.owns(ItemKind.spray, 'spray-1'), isTrue);
    expect(full.owns(ItemKind.flex, 'flex-1'), isTrue);
    expect(full.owns(ItemKind.buddy, 'buddy-lvl-1'), isTrue);
    expect(full.owns(ItemKind.title, 'title-1'), isTrue);
    expect(full.owns(ItemKind.other, 'anything'), isFalse);

    expect(full.ownsOffer(odin.levels.first.id), isTrue);
    expect(full.ownsOffer(blade.levels.first.id), isFalse);
    expect(full.skin(rgx)?.ownsChroma(rgx.chromas[2]), isTrue);
    expect(full.skin(blade), isNull);

    // Unloaded ownership or unloaded accessories never report owned.
    for (final kind in ItemKind.values) {
      expect(ShopOwnership.none.owns(kind, odin.levels.first.id.value), isFalse);
    }
    final skinsOnly = ShopOwnership(owned: fullOwned);
    expect(skinsOnly.owns(ItemKind.skin, odin.levels.first.id.value), isTrue);
    expect(skinsOnly.owns(ItemKind.card, 'card-1'), isFalse);
    expect(skinsOnly.owns(ItemKind.buddy, 'buddy-lvl-1'), isFalse);
    expect(skinsOnly.owns(ItemKind.title, 'title-1'), isFalse);

    const accessoriesOnly = ShopOwnership(accessories: fullAccessories);
    expect(accessoriesOnly.owns(ItemKind.skin, odin.levels.first.id.value), isFalse);
    expect(accessoriesOnly.owns(ItemKind.card, 'card-1'), isTrue);
    expect(accessoriesOnly.skin(odin), isNull);
  });

  test('bundleOwnership reports none, partial and all across skins and accessories', () {
    FeaturedBundle bundle(List<(ItemKind, String)> items) => FeaturedBundle(
          assetId: 'b',
          items: [
            for (final (kind, id) in items)
              BundleItem(kind: kind, itemId: id, amount: 1, basePrice: 1000, discountedPrice: 500),
          ],
          totalBase: 3000,
          totalDiscounted: 1500,
          expiresAt: end,
          wholesaleOnly: false,
        );

    final empty = bundle(const []);
    final mixed = bundle([
      (ItemKind.skin, odin.levels.first.id.value),
      (ItemKind.buddy, 'buddy-lvl-1'),
      (ItemKind.title, 'title-1'),
    ]);

    expect(bundleOwnership(empty, ShopOwnership(owned: fullOwned, accessories: fullAccessories)), BundleOwnership.none);
    expect(bundleOwnership(mixed, ShopOwnership.none), BundleOwnership.none);
    expect(ownedItemCount(mixed, ShopOwnership.none), 0);

    final partial = ShopOwnership(owned: fullOwned);
    expect(ownedItemCount(mixed, partial), 1);
    expect(bundleOwnership(mixed, partial), BundleOwnership.partial);

    final all = ShopOwnership(owned: fullOwned, accessories: fullAccessories);
    expect(ownedItemCount(mixed, all), 3);
    expect(bundleOwnership(mixed, all), BundleOwnership.all);
  });

  test('nightMarketSavings leaves owned slots out of both saving and best discount', () {
    final market = NightMarket(
      offers: [
        NightMarketOffer(offerId: odin.levels.first.id, basePrice: 2000, price: 1000, seen: true), // -50%, saves 1000
        NightMarketOffer(offerId: rgx.levels.first.id, basePrice: 2175, price: 1522, seen: true), // -30%, saves 653
        NightMarketOffer(offerId: blade.levels.first.id, basePrice: 4350, price: 3480, seen: true), // -20%, saves 870
      ],
      expiresAt: end,
    );

    expect(nightMarketSavings(market, ShopOwnership.none), (saving: 2523, bestDiscount: 50, allOwned: false));

    // Owning the best-discount slot drops both its savings and its -50% from BEST.
    final ownBest = ShopOwnership(owned: Owned(levels: {odin.levels.first.id}, chromas: const {}));
    expect(nightMarketSavings(market, ownBest), (saving: 1523, bestDiscount: 30, allOwned: false));

    // Owning every slot yields 0 saving, 0 best and allOwned = true.
    final ownAll = ShopOwnership(
      owned: Owned(levels: {odin.levels.first.id, rgx.levels.first.id, blade.levels.first.id}, chromas: const {}),
    );
    expect(nightMarketSavings(market, ownAll), (saving: 0, bestDiscount: 0, allOwned: true));
  });

  test('wishlistHits ignores skins already owned in both daily shop and Night Market', () {
    final shop = shopOf([odin, rgx], end, night: [odin, blade], nightEnd: end.add(const Duration(days: 5)));
    final ownership = ShopOwnership(owned: Owned(levels: {odin.levels.first.id}, chromas: const {}));
    final hits = wishlistHits(shop, {odin.id, rgx.id, blade.id}, catalog, ownership: ownership);
    expect(
      [for (final h in hits) (h.skin.name, h.store)],
      [('RGX 11z Pro Vandal', StoreKind.daily), ('RGX 11z Pro Blade', StoreKind.nightMarket)],
    );
  });

  test('bundlesNeedAccessories is true only when a bundle includes a non-skin accessory', () {
    Shop makeShop({List<FeaturedBundle> bundles = const [], AccessoryStore? accessories}) => Shop(
          daily: const [],
          dailyExpiresAt: end,
          bundles: bundles,
          nightMarket: null,
          accessories: accessories,
          fetchedAt: end.subtract(const Duration(hours: 1)),
        );
    FeaturedBundle withKinds(List<ItemKind> kinds) => FeaturedBundle(
          assetId: 'b',
          items: [for (final k in kinds) BundleItem(kind: k, itemId: 'x', amount: 1, basePrice: 100, discountedPrice: 50)],
          totalBase: 100,
          totalDiscounted: 50,
          expiresAt: end,
          wholesaleOnly: false,
        );

    final kcOnly = makeShop(
      accessories: AccessoryStore(
        offers: const [AccessoryOffer(kind: ItemKind.card, itemId: 'card-1', kc: 4000)],
        expiresAt: end,
      ),
    );
    expect(bundlesNeedAccessories(kcOnly), isFalse);
    expect(bundlesNeedAccessories(makeShop(bundles: [withKinds([ItemKind.skin, ItemKind.chroma])])), isFalse);
    for (final kind in accessoryItemKinds) {
      expect(bundlesNeedAccessories(makeShop(bundles: [withKinds([ItemKind.skin, kind])])), isTrue, reason: '$kind');
    }
  });

  group('shopOwnershipProvider', () {
    Shop kcOnlyShop() => Shop(
          daily: [DailyOffer(offerId: odin.levels.first.id, vp: 1275)],
          dailyExpiresAt: end,
          bundles: const [],
          nightMarket: null,
          accessories: AccessoryStore(
            offers: const [AccessoryOffer(kind: ItemKind.card, itemId: 'card-1', kc: 4000)],
            expiresAt: end,
          ),
          fetchedAt: end.subtract(const Duration(hours: 1)),
        );

    Shop bundleWithBuddyShop() => Shop(
          daily: [DailyOffer(offerId: odin.levels.first.id, vp: 1275)],
          dailyExpiresAt: end,
          bundles: [
            FeaturedBundle(
              assetId: 'b',
              items: const [BundleItem(kind: ItemKind.buddy, itemId: 'buddy-lvl-1', amount: 1, basePrice: 475, discountedPrice: 0)],
              totalBase: 475,
              totalDiscounted: 0,
              expiresAt: end,
              wholesaleOnly: false,
            ),
          ],
          nightMarket: null,
          accessories: null,
          fetchedAt: end.subtract(const Duration(hours: 1)),
        );

    test('KC-only shop never initializes ownedAccessoriesProvider, but reuses it when already alive', () async {
      var accessoryBuilds = 0;
      final c = ProviderContainer(overrides: [
        shopProvider.overrideWith(() => _StaticShop(kcOnlyShop())),
        ownedProvider.overrideWith(() => _StaticOwned(fullOwned)),
        ownedAccessoriesProvider.overrideWith(() => _CountingAccessories(fullAccessories, () => accessoryBuilds++)),
      ]);
      addTearDown(c.dispose);
      await c.read(shopProvider.future);
      await c.read(ownedProvider.future);

      final before = c.read(shopOwnershipProvider);
      expect(before.ownsOffer(odin.levels.first.id), isTrue);
      expect(before.owns(ItemKind.card, 'card-1'), isFalse);
      expect(accessoryBuilds, 0);
      expect(c.read(ownedAccessoriesProvider.exists), isFalse);

      // Simulate Catalog loading accessories; shopOwnershipProvider reacts automatically via .exists.
      await c.read(ownedAccessoriesProvider.future);
      expect(accessoryBuilds, 1);
      final after = c.read(shopOwnershipProvider);
      expect(after.owns(ItemKind.card, 'card-1'), isTrue);
      expect(accessoryBuilds, 1);
    });

    test('bundle with accessories watches ownedAccessoriesProvider', () async {
      var accessoryBuilds = 0;
      final c = ProviderContainer(overrides: [
        shopProvider.overrideWith(() => _StaticShop(bundleWithBuddyShop())),
        ownedProvider.overrideWith(() => _StaticOwned(fullOwned)),
        ownedAccessoriesProvider.overrideWith(() => _CountingAccessories(fullAccessories, () => accessoryBuilds++)),
      ]);
      addTearDown(c.dispose);
      await c.read(shopProvider.future);
      await c.read(ownedProvider.future);

      c.listen(shopOwnershipProvider, (_, _) {});
      await c.read(ownedAccessoriesProvider.future);
      expect(accessoryBuilds, 1);
      expect(c.read(shopOwnershipProvider).owns(ItemKind.buddy, 'buddy-lvl-1'), isTrue);
    });
  });
}
