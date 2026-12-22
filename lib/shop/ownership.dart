import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../catalog/model.dart';
import '../owned/model.dart';
import '../owned/owned_controller.dart';
import 'model.dart';
import 'shop_controller.dart';

/// What the shop can mark as owned. Riot's storefront has no owned flag, so offers are checked against the
/// account's entitlements. A part that isn't loaded never reports owned: a stale price beats a wrong OWNED.
final class ShopOwnership {
  const ShopOwnership({this.owned, this.accessories});
  static const none = ShopOwnership();

  /// Skin levels and variants.
  final Owned? owned;

  /// Cards, sprays, flex, buddies and titles.
  final OwnedAccessories? accessories;

  bool owns(ItemKind kind, String id) => switch (kind) {
        ItemKind.skin => owned?.levels.contains(SkinLevelId(id)) ?? false,
        ItemKind.chroma => owned?.chromas.contains(ChromaId(id)) ?? false,
        ItemKind.other => false,
        _ => accessories?.byKind[kind]?.contains(id) ?? false,
      };

  /// A daily or Night Market offer, whose id is the skin's level-1 id.
  bool ownsOffer(SkinLevelId offerId) => owned?.levels.contains(offerId) ?? false;

  /// What the inspector marks as unlocked; null when the skin isn't owned.
  OwnedSkin? skin(Skin skin) => switch (owned) {
        final o? => ownedSkinOf(o, skin),
        null => null,
      };
}

enum BundleOwnership { none, partial, all }

/// How many of [bundle]'s items the account owns.
int ownedItemCount(FeaturedBundle bundle, ShopOwnership ownership) =>
    bundle.items.where((i) => ownership.owns(i.kind, i.itemId)).length;

/// Whether the account owns none, some, or every item in [bundle]. An empty bundle is never owned.
BundleOwnership bundleOwnership(FeaturedBundle bundle, ShopOwnership ownership) {
  if (bundle.items.isEmpty) return BundleOwnership.none;
  final n = ownedItemCount(bundle, ownership);
  if (n == 0) return BundleOwnership.none;
  return n == bundle.items.length ? BundleOwnership.all : BundleOwnership.partial;
}

/// What the unowned offers in [market] save together, and the biggest discount among them (0 when all are owned).
({int saving, int bestDiscount, bool allOwned}) nightMarketSavings(NightMarket market, ShopOwnership ownership) {
  var saving = 0, best = 0, unowned = 0;
  for (final o in market.offers) {
    if (ownership.ownsOffer(o.offerId)) continue;
    unowned++;
    saving += o.basePrice - o.price;
    if (o.discountPercent > best) best = o.discountPercent;
  }
  return (saving: saving, bestDiscount: best, allOwned: market.offers.isNotEmpty && unowned == 0);
}

/// Whether a bundle holds an item only the accessory entitlements can mark as owned. The Kingdom Credits store
/// doesn't count: it reuses accessory ownership when already loaded but never fetches it.
bool bundlesNeedAccessories(Shop shop) =>
    shop.bundles.any((b) => b.items.any((i) => accessoryItemKinds.contains(i.kind)));

/// What the Shop tab can mark as owned: always skin levels and chromas, plus accessories only when a live
/// bundle needs them or another tab (Catalog) has already loaded them — the Kingdom Credits store never starts
/// an accessory fetch on its own.
final shopOwnershipProvider = Provider<ShopOwnership>((ref) {
  final shop = ref.watch(shopProvider).value;
  final owned = ref.watch(ownedProvider).value;
  final loadAccessories = (shop != null && bundlesNeedAccessories(shop)) || ref.watch(ownedAccessoriesProvider.exists);
  final accessories = loadAccessories ? ref.watch(ownedAccessoriesProvider).value : null;
  return ShopOwnership(owned: owned, accessories: accessories);
});
