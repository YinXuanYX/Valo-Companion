import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/collection/value.dart';
import 'package:valo_companion/owned/model.dart';
import 'package:valo_companion/riot/wallet.dart';
import 'package:valo_companion/shop/model.dart';

import '../catalog/parse_test.dart' show fixtureData, parse, named;

/// SYNTHETIC: no live `/store/v1/offers/` response has been captured yet. This follows the community-documented
/// shape: each offer has `OfferID`, `IsDirectPurchase`, `Cost` (currency id to amount) and `Rewards`
/// (`ItemTypeID`, `ItemID`, `Quantity`).
Map<String, Object> offers(Map<SkinLevelId, int> vp, {List<Map<String, Object>> extra = const []}) => {
      'Offers': [
        for (final e in vp.entries)
          {
            'OfferID': e.key.value,
            'IsDirectPurchase': true,
            'Cost': {vpCurrency: e.value},
            'Rewards': [
              {'ItemTypeID': ItemKind.skin.typeId, 'ItemID': e.key.value, 'Quantity': 1},
            ],
          },
        ...extra,
      ],
    };

void main() {
  final catalog = parse(fixtureData());
  final rgx = named(catalog, 'RGX 11z Pro Vandal'), blade = named(catalog, 'RGX 11z Pro Blade');
  final odin = named(catalog, 'Altitude Odin'), immortalized = named(catalog, 'Immortalized Vandal');
  SkinLevelId base(Skin s) => s.levels.first.id;
  OwnedSkin owns(Skin s) => OwnedSkin(skin: s, levelsOwned: {base(s)}, chromasOwned: const {});

  test('offers map each skin reward to its VP cost; other items and currencies are skipped', () {
    final prices = parseOffers(offers({base(rgx): 2175, base(odin): 1275}, extra: [
      {
        'OfferID': 'buddy',
        'Cost': {vpCurrency: 475},
        'Rewards': [
          {'ItemTypeID': ItemKind.buddy.typeId, 'ItemID': 'buddy-level', 'Quantity': 1},
        ],
      },
      {
        'OfferID': 'kc-only',
        'Cost': {kingdomCreditsCurrency: 4000},
        'Rewards': [
          {'ItemTypeID': ItemKind.skin.typeId, 'ItemID': 'kc-skin', 'Quantity': 1},
        ],
      },
      {
        'OfferID': 'set',
        'Cost': {vpCurrency: 7100},
        'Rewards': [
          {'ItemTypeID': ItemKind.skin.typeId, 'ItemID': 'set-skin-a', 'Quantity': 1},
          {'ItemTypeID': ItemKind.skin.typeId, 'ItemID': 'set-skin-b', 'Quantity': 1},
        ],
      },
    ]));
    expect(prices, {base(rgx): 2175, base(odin): 1275});
  });

  test('an unknown offers shape reads as no prices, not an error', () {
    expect(parseOffers(null), isEmpty);
    expect(parseOffers({'Offers': 'nope'}), isEmpty);
    expect(parseOffers([1, 2]), isEmpty);
    expect(parseOffers({'Offers': [{'Cost': 5, 'Rewards': null}, 7]}), isEmpty);
  });

  test('total, priced and unpriced counts, by tier and by weapon', () {
    final v = collectionValue(
      [owns(rgx), owns(blade), owns(odin), owns(immortalized)],
      {base(rgx): 2175, base(blade): 4350, base(odin): 1275}, // Immortalized: not sold for VP
      catalog,
    );
    expect((v.totalVp, v.pricedCount, v.unpricedCount), (7800, 3, 1));
    expect([for (final t in v.byTier) (t.tier?.name, t.count, t.vp)], [
      ('Exclusive', 2, 6525),
      ('Deluxe', 1, 1275),
    ]);
    expect([for (final w in v.byWeapon) (w.weapon.name, w.count, w.vp)], [
      ('Melee', 1, 4350),
      ('Vandal', 1, 2175),
      ('Odin', 1, 1275),
    ]);
  });

  test('no owned skins is worth nothing', () {
    final v = collectionValue(const [], const {}, catalog);
    expect((v.totalVp, v.pricedCount, v.unpricedCount, v.byTier.length, v.byWeapon.length), (0, 0, 0, 0, 0));
  });
}
