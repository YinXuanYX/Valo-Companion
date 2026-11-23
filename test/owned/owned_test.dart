import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/app/owned_tab.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/owned/model.dart';

import '../catalog/parse_test.dart' show fixtureData, parse, named;

/// SYNTHETIC, in the real unwrapped shape captured on the device: `{ItemTypeID, Entitlements: [{TypeID, ItemID}]}`.
Map<String, Object> entitlements(String type, Iterable<String> ids) => {
      'ItemTypeID': type,
      'Entitlements': [for (final id in ids) {'TypeID': type, 'ItemID': id}],
    };

void main() {
  final catalog = parse(fixtureData());
  final rgx = named(catalog, 'RGX 11z Pro Vandal'); // 5 levels, 4 variants
  final odin = named(catalog, 'Altitude Odin');
  final blade = named(catalog, 'RGX 11z Pro Blade');

  Owned owned() => parseOwned({
        'levels': entitlements(skinLevelType, [
          ...rgx.levels.take(3).map((l) => l.id.value),
          odin.levels.first.id.value,
          blade.levels.first.id.value,
          'level-of-a-skin-the-catalog-lacks',
        ]),
        'chromas': entitlements(chromaType, [rgx.chromas[2].id.value]),
      });

  test('reads item ids from the real unwrapped shape and the EntitlementsByTypes wrapper', () {
    expect(entitlementIds(entitlements(skinLevelType, ['a', 'b']), skinLevelType), {'a', 'b'});
    final wrapped = {
      'EntitlementsByTypes': [entitlements(chromaType, ['c']), entitlements(skinLevelType, ['d'])],
    };
    expect(entitlementIds(wrapped, skinLevelType), {'d'});
    expect(entitlementIds(null, skinLevelType), isEmpty);
  });

  test('levels fold into one entry per skin; unknown skins are skipped', () {
    final skins = ownedSkins(owned(), catalog);
    expect(skins.map((o) => o.skin.name).toSet(), {'RGX 11z Pro Vandal', 'Altitude Odin', 'RGX 11z Pro Blade'});
    final vandal = skins.singleWhere((o) => o.skin.id == rgx.id);
    expect(vandal.levelsOwned, hasLength(3)); // a 5-level skin with 3 upgrades bought appears once
    expect(vandal.ownsLevel(rgx.levels[3]), isFalse);
  });

  test('the base variant comes with the skin; other variants only when owned', () {
    final vandal = ownedSkins(owned(), catalog).singleWhere((o) => o.skin.id == rgx.id);
    expect(vandal.ownsChroma(rgx.chromas[0]), isTrue);
    expect(vandal.ownsChroma(rgx.chromas[1]), isFalse);
    expect(vandal.ownsChroma(rgx.chromas[2]), isTrue);
    expect(vandal.chromasOwned, hasLength(2));
  });

  test('weapon filter, rarity sort (highest first, then name) and A-Z sort', () {
    final all = ownedSkins(owned(), catalog);
    expect(filterOwned(all, catalog, category: WeaponCategory.melee, sort: OwnedSort.name).map((o) => o.skin.name),
        ['RGX 11z Pro Blade']);
    expect(filterOwned(all, catalog, sort: OwnedSort.rarity).map((o) => o.skin.name),
        ['RGX 11z Pro Blade', 'RGX 11z Pro Vandal', 'Altitude Odin']); // Exclusive, Exclusive, Deluxe
    expect(filterOwned(all, catalog, sort: OwnedSort.name).map((o) => o.skin.name),
        ['Altitude Odin', 'RGX 11z Pro Blade', 'RGX 11z Pro Vandal']);
  });

  test('weapon categories are declared in the in-game Collection order', () {
    expect(WeaponCategory.values.first, WeaponCategory.sidearm);
    expect(WeaponCategory.values.last, WeaponCategory.melee);
  });
}
