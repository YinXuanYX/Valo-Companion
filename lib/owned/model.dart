import '../catalog/model.dart';
import '../catalog/query.dart';
import '../shop/model.dart';

const skinLevelType = 'e7c63390-eda7-46e0-bb7a-a6abdacd2433';
const chromaType = '3ad1b2b2-acdb-4524-852f-954a76ddae0a';

/// What the account owns, straight from Riot's entitlements.
final class Owned {
  const Owned({required this.levels, required this.chromas});
  final Set<SkinLevelId> levels;
  final Set<ChromaId> chromas;
}

/// Item ids from one `GET /store/v1/entitlements/{puuid}/{ItemTypeID}` response. Accepts both shapes seen in
/// the wild: `{ItemTypeID, Entitlements: [...]}` and the `{EntitlementsByTypes: [{ItemTypeID, Entitlements}]}`
/// wrapper.
Set<String> entitlementIds(Object? json, String typeId) {
  final j = json as Map? ?? const {};
  final groups = (j['EntitlementsByTypes'] as List?)?.cast<Map<dynamic, dynamic>>() ?? [j];
  return {
    for (final g in groups)
      if (g['ItemTypeID'] == null || g['ItemTypeID'] == typeId)
        for (final e in (g['Entitlements'] as List? ?? const []).cast<Map<dynamic, dynamic>>()) e['ItemID'] as String,
  };
}

Owned parseOwned(Object? raw) {
  final j = raw! as Map<String, dynamic>;
  return Owned(
    levels: entitlementIds(j['levels'], skinLevelType).map(SkinLevelId.new).toSet(),
    chromas: entitlementIds(j['chromas'], chromaType).map(ChromaId.new).toSet(),
  );
}

/// The Riot ItemTypeID of each catalog accessory kind.
const accessoryTypes = {
  AccessoryKind.cards: ItemKind.card,
  AccessoryKind.sprays: ItemKind.spray,
  AccessoryKind.flex: ItemKind.flex,
};

/// Owned player card, spray and flex ids. Riot's entitlements use the same ids as the catalog.
final class OwnedAccessories {
  const OwnedAccessories(this.byKind);
  final Map<AccessoryKind, Set<String>> byKind;
}

/// [raw] holds one entitlements response per kind, keyed by [AccessoryKind.name].
OwnedAccessories parseOwnedAccessories(Object? raw) {
  final j = raw! as Map<String, dynamic>;
  return OwnedAccessories({
    for (final MapEntry(key: kind, value: type) in accessoryTypes.entries) kind: entitlementIds(j[kind.name], type.typeId),
  });
}

/// One owned skin with which upgrades and variants are unlocked.
final class OwnedSkin {
  const OwnedSkin({required this.skin, required this.levelsOwned, required this.chromasOwned});
  final Skin skin;
  final Set<SkinLevelId> levelsOwned;
  final Set<ChromaId> chromasOwned;

  bool ownsLevel(SkinLevel l) => levelsOwned.contains(l.id);
  bool ownsChroma(SkinChroma c) => chromasOwned.contains(c.id);
}

/// Folds owned skin levels into one entry per skin (a 4-level Vandal appears once). The base variant comes with
/// the skin, so it counts as owned whenever any level is.
List<OwnedSkin> ownedSkins(Owned owned, Catalog catalog) {
  final bySkin = <SkinId, Set<SkinLevelId>>{};
  for (final level in owned.levels) {
    final skin = catalog.levelToSkin[level];
    if (skin != null) (bySkin[skin] ??= {}).add(level);
  }
  return [
    for (final MapEntry(key: id, value: levels) in bySkin.entries)
      if (catalog.skins[id] case final skin?)
        OwnedSkin(
          skin: skin,
          levelsOwned: levels,
          chromasOwned: {
            if (skin.chromas.isNotEmpty) skin.chromas.first.id,
            for (final c in skin.chromas) if (owned.chromas.contains(c.id)) c.id,
          },
        ),
  ];
}
