import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/query.dart';

import 'parse_test.dart' show fixtureData, parse, named;

void main() {
  final c = parse(fixtureData());
  List<String> names(CatalogFilter f, {Set<SkinId>? owned}) => queryCatalog(c, f, ownedSkins: owned).map((s) => s.name).toList();

  test('default view: no Random Favorite, no Standard; rarity highest first, then name', () {
    expect(names(const CatalogFilter()), [
      'RGX 11z Pro Blade', 'RGX 11z Pro Vandal', // Exclusive
      'Altitude Odin', 'Aristocrat Vandal', // Deluxe
      'Immortalized Vandal', // Select
    ]);
  });

  test('accessories: name search ignoring case, A-Z; cards use small art in grid and tall art for preview', () {
    final flex = queryAccessories(c, AccessoryKind.flex, '');
    expect(flex.map((a) => a.name), [...flex.map((a) => a.name)]..sort());
    expect(flex, hasLength(c.flex.length));
    expect(queryAccessories(c, AccessoryKind.sprays, 'SHRIEK').map((a) => a.name), ['Shriek Spray']);
    expect(queryAccessories(c, AccessoryKind.sprays, 'no such spray'), isEmpty);
    final card = queryAccessories(c, AccessoryKind.cards, '').first;
    expect(card.icon, endsWith('smallart.png'));
    expect(card.preview, endsWith('largeart.png'));
  });

  test('accessories: the owned filter applies only when signed in', () {
    final all = queryAccessories(c, AccessoryKind.flex, '');
    final mine = {all.first.id};
    expect(queryAccessories(c, AccessoryKind.flex, '', owned: mine, filter: OwnedFilter.owned), [all.first]);
    expect(queryAccessories(c, AccessoryKind.flex, '', owned: mine, filter: OwnedFilter.unowned), all.skip(1));
    expect(queryAccessories(c, AccessoryKind.flex, '', filter: OwnedFilter.owned), all); // signed out
  });

  test('rarity lowest first, and A-Z', () {
    expect(names(const CatalogFilter(sort: CatalogSort.rarityLowFirst)).first, 'Immortalized Vandal');
    expect(names(const CatalogFilter(sort: CatalogSort.name)),
        ['Altitude Odin', 'Aristocrat Vandal', 'Immortalized Vandal', 'RGX 11z Pro Blade', 'RGX 11z Pro Vandal']);
  });

  test('the Standard toggle adds the weapon defaults, ranked below every tier', () {
    final all = names(const CatalogFilter(includeStandard: true));
    expect(all, containsAll(['Standard Vandal', 'Melee', 'Standard Odin']));
    expect(all.indexOf('Standard Vandal'), greaterThan(all.indexOf('Immortalized Vandal')));
    expect(all, isNot(contains('Random Favorite Skin')));
  });

  test('case-insensitive search over skin and weapon names', () {
    expect(names(const CatalogFilter(search: 'rgx')), ['RGX 11z Pro Blade', 'RGX 11z Pro Vandal']);
    expect(names(const CatalogFilter(search: 'odin')), ['Altitude Odin']);
    expect(names(const CatalogFilter(search: '  VANDAL ')), hasLength(3));
  });

  test('weapon category and multi-select tier filters combine', () {
    expect(names(const CatalogFilter(category: WeaponCategory.melee)), ['RGX 11z Pro Blade']);
    final deluxe = c.tiers.firstWhere((t) => t.name == 'Deluxe').rank;
    final select = c.tiers.firstWhere((t) => t.name == 'Select').rank;
    expect(names(CatalogFilter(tierRanks: {deluxe, select})), ['Altitude Odin', 'Aristocrat Vandal', 'Immortalized Vandal']);
    expect(names(CatalogFilter(tierRanks: {deluxe}, category: WeaponCategory.heavy)), ['Altitude Odin']);
  });

  test('the wishlist filter keeps only starred skins, signed in or not', () {
    final starred = {named(c, 'Altitude Odin').id, named(c, 'RGX 11z Pro Blade').id};
    expect(queryCatalog(c, const CatalogFilter(wishlistOnly: true), wishlist: starred).map((s) => s.name),
        ['RGX 11z Pro Blade', 'Altitude Odin']);
    expect(queryCatalog(c, const CatalogFilter(wishlistOnly: true)), isEmpty);
    expect(queryCatalog(c, const CatalogFilter(), wishlist: starred), hasLength(5));
  });

  test('owned / unowned filters apply only when signed in', () {
    final owned = {named(c, 'Altitude Odin').id, named(c, 'RGX 11z Pro Vandal').id};
    expect(names(const CatalogFilter(owned: OwnedFilter.owned), owned: owned), ['RGX 11z Pro Vandal', 'Altitude Odin']);
    expect(names(const CatalogFilter(owned: OwnedFilter.unowned), owned: owned), hasLength(3));
    expect(names(const CatalogFilter(owned: OwnedFilter.owned)), hasLength(5)); // signed out: ignored
  });
}
