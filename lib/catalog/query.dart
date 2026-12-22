import 'model.dart';

enum OwnedFilter { all, owned, unowned }

enum CatalogSort { rarityHighFirst, rarityLowFirst, name }

/// Everything the Catalog tab can filter or sort by. Immutable; the tab swaps in a new one per change.
final class CatalogFilter {
  const CatalogFilter({
    this.search = '',
    this.category,
    this.tierRanks = const {},
    this.includeStandard = false,
    this.owned = OwnedFilter.all,
    this.wishlistOnly = false,
    this.sort = CatalogSort.rarityHighFirst,
  });

  final String search;
  final WeaponCategory? category;

  /// Empty means every tier.
  final Set<int> tierRanks;

  /// The 21 untiered weapon defaults ("Standard Vandal"); hidden unless asked for.
  final bool includeStandard;
  final OwnedFilter owned;
  final bool wishlistOnly;
  final CatalogSort sort;

  CatalogFilter copyWith({
    String? search,
    WeaponCategory? Function()? category,
    Set<int>? tierRanks,
    bool? includeStandard,
    OwnedFilter? owned,
    bool? wishlistOnly,
    CatalogSort? sort,
  }) =>
      CatalogFilter(
        search: search ?? this.search,
        category: category == null ? this.category : category(),
        tierRanks: tierRanks ?? this.tierRanks,
        includeStandard: includeStandard ?? this.includeStandard,
        owned: owned ?? this.owned,
        wishlistOnly: wishlistOnly ?? this.wishlistOnly,
        sort: sort ?? this.sort,
      );
}

/// The skins to show. "Random Favorite Skin" placeholders never appear. [ownedSkins] is null when signed out,
/// in which case the owned filter is ignored. [wishlist] is the starred skins. Search matches skin or weapon name, ignoring case; skin names carry
/// their bundle/theme ("RGX", "Kuronami", "Prime").
List<Skin> queryCatalog(Catalog catalog, CatalogFilter f, {Set<SkinId>? ownedSkins, Set<SkinId> wishlist = const {}}) {
  final needle = f.search.trim().toLowerCase();
  final rows = <Skin>[];
  for (final s in catalog.skins.values) {
    if (s.kind == SkinKind.randomFavorite) continue;
    if (s.kind == SkinKind.standard && !f.includeStandard) continue;
    final weapon = catalog.weapons[s.weapon];
    if (f.category != null && weapon?.category != f.category) continue;
    if (f.tierRanks.isNotEmpty && (s.tier == null || !f.tierRanks.contains(s.tier!.rank))) {
      if (!(s.kind == SkinKind.standard && f.includeStandard)) continue;
    }
    if (f.wishlistOnly && !wishlist.contains(s.id)) continue;
    if (ownedSkins != null) {
      final isOwned = ownedSkins.contains(s.id);
      if (f.owned == OwnedFilter.owned && !isOwned) continue;
      if (f.owned == OwnedFilter.unowned && isOwned) continue;
    }
    if (needle.isNotEmpty &&
        !s.name.toLowerCase().contains(needle) &&
        !(weapon?.name.toLowerCase().contains(needle) ?? false)) {
      continue;
    }
    rows.add(s);
  }

  int byName(Skin a, Skin b) => a.name.compareTo(b.name);
  int rank(Skin s) => s.tier?.rank ?? -1; // Standard sorts below Select
  rows.sort(switch (f.sort) {
    CatalogSort.name => byName,
    CatalogSort.rarityHighFirst => (a, b) {
        final r = rank(b).compareTo(rank(a));
        return r != 0 ? r : byName(a, b);
      },
    CatalogSort.rarityLowFirst => (a, b) {
        final r = rank(a).compareTo(rank(b));
        return r != 0 ? r : byName(a, b);
      },
  });
  return rows;
}

/// The collections the Catalog tab can browse besides skins.
enum AccessoryKind { cards, sprays, flex }

/// [kind]'s items whose name contains [search] (ignoring case), A–Z. A card uses its small square icon in the
/// grid (~22 KB) and its tall portrait crop (~154 KB) in [Accessory.previewIcon] when tapped. [owned] is null
/// when signed out, in which case [filter] is ignored.
List<Accessory> queryAccessories(Catalog catalog, AccessoryKind kind, String search,
    {Set<String>? owned, OwnedFilter filter = OwnedFilter.all}) {
  final needle = search.trim().toLowerCase();
  final Iterable<Accessory> all = switch (kind) {
    AccessoryKind.cards => [
        for (final c in catalog.cards.values)
          Accessory(id: c.id, name: c.name, icon: c.small ?? c.wide ?? c.large, previewIcon: c.large ?? c.wide),
      ],
    AccessoryKind.sprays => catalog.sprays.values,
    AccessoryKind.flex => catalog.flex.values,
  };
  bool keep(Accessory a) => switch (filter) {
        _ when owned == null => true,
        OwnedFilter.all => true,
        OwnedFilter.owned => owned.contains(a.id),
        OwnedFilter.unowned => !owned.contains(a.id),
      };
  return [for (final a in all) if (keep(a) && a.name.toLowerCase().contains(needle)) a]
    ..sort((a, b) => a.name.compareTo(b.name));
}
