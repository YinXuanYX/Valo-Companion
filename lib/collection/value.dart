import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../catalog/model.dart';
import '../common/account_cache.dart';
import '../common/diag_log.dart';
import '../owned/model.dart';
import '../riot/cached_resource.dart';
import '../riot/client.dart';
import '../riot/wallet.dart';
import '../shop/model.dart';

/// VP price of each skin sold in the store, keyed by the skin's level-1 id.
typedef Prices = Map<SkinLevelId, int>;

/// Reads `GET /store/v1/offers/`. Not yet checked against a live response, so it follows the community-documented
/// shape `{"Offers": [{"Cost": {<VP id>: 1775}, "Rewards": [{"ItemTypeID", "ItemID"}]}]}` loosely: anything
/// else reads as no prices rather than an error.
Prices parseOffers(Object? json) {
  final offers = json is Map ? json['Offers'] : null;
  if (offers is! List) return const {};
  return {
    for (final o in offers)
      // A multi-item offer's cost is for the whole set, so it prices no single skin.
      if (o is Map && o['Cost'] is Map && (o['Cost'] as Map)[vpCurrency] is num)
        if (o['Rewards'] case [final Map<Object?, Object?> r] when r['ItemTypeID'] == ItemKind.skin.typeId && r['ItemID'] is String)
          SkinLevelId(r['ItemID'] as String): ((o['Cost'] as Map)[vpCurrency] as num).toInt(),
  };
}

final pricesProvider = AsyncNotifierProvider<PricesController, Prices?>(PricesController.new);

/// Store prices, cached for a day: they change only with a patch.
class PricesController extends CachedResource<Prices> {
  static const maxAge = Duration(hours: 24);

  @override
  String get cacheName => AccountCache.offers.file;

  @override
  Future<Object?> fetchRaw(RiotClient client) async {
    // DIAG probe: saves owned contracts so battle pass purchases can be counted once the shape is known.
    if (diagLogEnabled) await client.get('/store/v1/entitlements/{puuid}/f85cb6f7-33e5-4dc8-b609-ec7212301948').catchError((Object _) => null);
    return client.get('/store/v1/offers/');
  }

  @override
  Prices parse(Object? raw, DateTime fetchedAt) => parseOffers(raw);

  @override
  DateTime expiresAt(Prices value, DateTime fetchedAt) => fetchedAt.add(maxAge);
}

/// What the owned skins would cost at store prices.
final class CollectionValue {
  const CollectionValue({
    required this.totalVp,
    required this.pricedCount,
    required this.unpricedCount,
    required this.byTier,
    required this.byWeapon,
  });

  final int totalVp, pricedCount;

  /// Owned skins with no VP offer: battle pass, agent contract and event rewards.
  final int unpricedCount;

  /// Highest tier first; untiered skins last. Priced skins only.
  final List<({Tier? tier, int count, int vp})> byTier;

  /// Highest VP first. Priced skins only.
  final List<({Weapon weapon, int count, int vp})> byWeapon;
}

/// A skin's price is its base level's.
CollectionValue collectionValue(List<OwnedSkin> owned, Prices prices, Catalog c) {
  var total = 0, priced = 0;
  final tiers = <int, ({Tier? tier, int count, int vp})>{};
  final weapons = <WeaponId, ({Weapon weapon, int count, int vp})>{};
  for (final o in owned) {
    final skin = o.skin;
    // Battle pass, contract and event skins have no store price, so they add nothing and aren't listed.
    final vp = prices[skin.levels.firstOrNull?.id];
    if (vp == null) continue;
    priced++;
    total += vp;
    final rank = skin.tier?.rank ?? -1;
    final t = tiers[rank];
    tiers[rank] = (tier: skin.tier, count: (t?.count ?? 0) + 1, vp: (t?.vp ?? 0) + vp);
    if (c.weapons[skin.weapon] case final weapon?) {
      final w = weapons[weapon.id];
      weapons[weapon.id] = (weapon: weapon, count: (w?.count ?? 0) + 1, vp: (w?.vp ?? 0) + vp);
    }
  }
  return CollectionValue(
    totalVp: total,
    pricedCount: priced,
    unpricedCount: owned.length - priced,
    byTier: [for (final r in tiers.keys.toList()..sort((a, b) => b.compareTo(a))) tiers[r]!],
    byWeapon: weapons.values.toList()
      ..sort((a, b) => b.vp != a.vp ? b.vp.compareTo(a.vp) : a.weapon.name.compareTo(b.weapon.name)),
  );
}
