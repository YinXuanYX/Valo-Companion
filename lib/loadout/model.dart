import '../catalog/model.dart';

final class EquippedGun {
  const EquippedGun({
    required this.weapon,
    required this.skin,
    required this.level,
    required this.chroma,
    required this.buddyLevelId,
  });
  final WeaponId weapon;
  final SkinId skin;
  final SkinLevelId level;
  final ChromaId chroma;

  /// Riot's CharmLevelID; null when no buddy is attached. Resolved through `Catalog.buddies`.
  final String? buddyLevelId;
}

final class Loadout {
  const Loadout({required this.guns, required this.cardId, required this.titleId, required this.accountLevel});
  final List<EquippedGun> guns;
  final String? cardId, titleId;
  final int? accountLevel;
}

/// `GET /personalization/v3/players/{puuid}/playerloadout` (v2 was retired by Riot in Sept 2026 and 404s).
/// Read-only; the app never sends a loadout back.
Loadout parseLoadout(Object? json) {
  final j = json! as Map<String, dynamic>;
  final identity = j['Identity'] as Map<String, dynamic>? ?? const {};
  String? opt(Object? v) => (v is String && v.isNotEmpty) ? v : null;
  return Loadout(
    guns: [
      for (final g in ((j['Guns'] as List?) ?? const []).cast<Map<String, dynamic>>())
        EquippedGun(
          weapon: WeaponId(g['ID'] as String),
          skin: SkinId(g['SkinID'] as String),
          level: SkinLevelId(g['SkinLevelID'] as String),
          chroma: ChromaId(g['ChromaID'] as String),
          buddyLevelId: opt(g['CharmLevelID']) ?? opt(g['CharmID']),
        ),
    ],
    cardId: opt(identity['PlayerCardID']),
    titleId: opt(identity['PlayerTitleID']),
    // v3 always reports 0 (measured 2026-11-23); treat 0 as "not provided" rather than showing "Level 0".
    accountLevel: switch ((identity['AccountLevel'] as num?)?.toInt()) { null || 0 => null, final n => n },
  );
}

/// One weapon tile, resolved through the catalog. [skin]/[chroma]/[weapon] are null when the catalog is behind.
final class LoadoutRow {
  const LoadoutRow({required this.gun, required this.weapon, required this.skin, required this.chroma, required this.buddy});
  final EquippedGun gun;
  final Weapon? weapon;
  final Skin? skin;
  final SkinChroma? chroma;
  final Accessory? buddy;

  /// The equipped variant's art, falling back to the skin and then the weapon.
  String? get image => chroma?.image ?? skin?.icon ?? weapon?.icon;

  /// "Reaver Vandal" for the base variant, the variant's own name ("Reaver Vandal Level 4 (Variant 2 Red)")
  /// otherwise.
  String get label {
    final s = skin, c = chroma;
    if (s == null) return 'Unknown skin';
    if (c == null || s.chromas.firstOrNull?.id == c.id) return s.name;
    return c.name.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}

/// The in-game Collection order: by category (`WeaponCategory` is declared in that order), then the game's own
/// order within it.
const _nameOrder = [
  'Classic', 'Shorty', 'Frenzy', 'Ghost', 'Bandit', 'Sheriff', 'Stinger', 'Spectre', 'Bucky', 'Judge', //
  'Bulldog', 'Guardian', 'Phantom', 'Vandal', 'Marshal', 'Outlaw', 'Operator', 'Ares', 'Odin', 'Melee',
];

List<LoadoutRow> loadoutRows(Loadout loadout, Catalog catalog) {
  final rows = [
    for (final g in loadout.guns)
      LoadoutRow(
        gun: g,
        weapon: catalog.weapons[g.weapon],
        skin: catalog.skins[g.skin],
        chroma: catalog.skins[g.skin]?.chromas.where((c) => c.id == g.chroma).firstOrNull,
        buddy: g.buddyLevelId == null ? null : catalog.buddies[g.buddyLevelId],
      ),
  ];
  int cat(LoadoutRow r) => r.weapon?.category.index ?? 99;
  int pos(LoadoutRow r) {
    final i = _nameOrder.indexOf(r.weapon?.name ?? '');
    return i < 0 ? 999 : i; // a weapon added after this list sorts last in its category
  }

  rows.sort((a, b) {
    final c = cat(a).compareTo(cat(b));
    if (c != 0) return c;
    final p = pos(a).compareTo(pos(b));
    return p != 0 ? p : (a.weapon?.name ?? '').compareTo(b.weapon?.name ?? '');
  });
  return rows;
}

/// True when any equipped weapon, skin, chroma, buddy, card or title is missing from [catalog].
bool hasUnresolvedLoadout(Loadout loadout, Catalog catalog) {
  if (loadout.cardId != null && !catalog.cards.containsKey(loadout.cardId)) return true;
  if (loadout.titleId != null && !catalog.titles.containsKey(loadout.titleId)) return true;
  for (final g in loadout.guns) {
    if (!catalog.weapons.containsKey(g.weapon)) return true;
    final skin = catalog.skins[g.skin];
    if (skin == null) return true;
    if (!skin.chromas.any((c) => c.id == g.chroma)) return true;
    if (g.buddyLevelId != null && !catalog.buddies.containsKey(g.buddyLevelId)) return true;
  }
  return false;
}
