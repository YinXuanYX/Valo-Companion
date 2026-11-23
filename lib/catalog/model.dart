/// The game catalog, parsed once from valorant-api.com. Nothing past the parser sees raw JSON.
library;

// Distinct id types: a SkinId can't be passed where a SkinLevelId is expected.
extension type const WeaponId(String value) {}
extension type const SkinId(String value) {}
extension type const SkinLevelId(String value) {} // Riot shop OfferIDs are levels[0] ids.
extension type const ChromaId(String value) {}

/// Declared in the in-game Collection order, so `.index` and `.values` sort like the game does.
enum WeaponCategory { sidearm, smg, shotgun, rifle, sniper, heavy, melee }

final class Weapon {
  const Weapon({required this.id, required this.name, required this.category, required this.icon});
  final WeaponId id;
  final String name;
  final WeaponCategory category;
  final String? icon;
}

/// Rarity tier. [rank] 0..4 is Select, Deluxe, Premium, Exclusive, Ultra.
final class Tier {
  const Tier({required this.id, required this.name, required this.rank, required this.argb, required this.icon});
  final String id;
  final String name;
  final int rank;
  final int argb; // opaque: the API's RRGGBBAA alpha (0x33) is dropped
  final String? icon;
}

/// Skins without a tier are either a weapon's default or the "Random Favorite Skin" placeholder.
enum SkinKind { normal, standard, randomFavorite }

final class SkinLevel {
  const SkinLevel({required this.id, required this.name, required this.icon, required this.video});
  final SkinLevelId id;
  final String name;
  final String? icon, video;
}

final class SkinChroma {
  const SkinChroma({
    required this.id,
    required this.name,
    required this.icon,
    required this.render,
    required this.swatch,
    required this.video,
  });
  final ChromaId id;
  final String name;
  final String? icon, render, swatch, video;
}

final class Skin {
  const Skin({
    required this.id,
    required this.weapon,
    required this.name,
    required this.tier,
    required this.kind,
    required this.icon,
    required this.levels,
    required this.chromas,
  });
  final SkinId id;
  final WeaponId weapon;
  final String name;
  final Tier? tier;
  final SkinKind kind;
  final String? icon;
  final List<SkinLevel> levels;
  final List<SkinChroma> chromas;
}

/// A buddy, player card, spray or title: enough to show a name and a picture.
final class Accessory {
  const Accessory({required this.id, required this.name, required this.icon});
  final String id;
  final String name;
  final String? icon;
}

final class BundleArt {
  const BundleArt({required this.id, required this.name, required this.banner, required this.vertical});
  final String id;
  final String name;
  final String? banner, vertical;
}

final class Catalog {
  const Catalog({
    required this.manifestId,
    required this.clientVersion,
    required this.weapons,
    required this.skins,
    required this.levelToSkin,
    required this.chromaToSkin,
    required this.tiers,
    required this.bundles,
    required this.buddies,
    required this.cards,
    required this.sprays,
    required this.titles,
  });

  final String manifestId, clientVersion;
  final Map<WeaponId, Weapon> weapons;
  final Map<SkinId, Skin> skins;
  final Map<SkinLevelId, SkinId> levelToSkin; // the API has no parent field on levels
  final Map<ChromaId, SkinId> chromaToSkin;
  final List<Tier> tiers; // ascending rank
  final Map<String, BundleArt> bundles;

  /// Keyed by buddy id AND buddy-level id: store bundles use level ids, loadouts use both.
  final Map<String, Accessory> buddies;
  final Map<String, Accessory> cards, sprays, titles;
}
