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

  String? get image => render ?? icon;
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

/// A buddy, spray, title or flex item: enough to show a name and a picture.
/// [previewIcon], when set, is a larger crop shown only when the user opens the preview dialog.
final class Accessory {
  const Accessory({required this.id, required this.name, required this.icon, this.previewIcon});
  final String id;
  final String name;
  final String? icon, previewIcon;

  String? get preview => previewIcon ?? icon;
}

/// A player card in its three crops: [small] square (avatar), [wide] banner, [large] tall portrait.
final class PlayerCard {
  const PlayerCard({required this.id, required this.name, required this.small, required this.wide, required this.large});
  final String id;
  final String name;
  final String? small, wide, large;

  /// The banner crop, which the shop and loadout show.
  String? get icon => wide;
}

/// One competitive rank, from the current episode's tier table. [tier] is Riot's number: 0 is Unranked, 3 is
/// Iron 1, 27 is Radiant.
final class RankTier {
  const RankTier({required this.tier, required this.name, required this.argb, required this.icon});
  final int tier;
  final String name; // "GOLD 2"
  final int argb;
  final String? icon;
}

/// A competitive act. [title] is the game's own label, e.g. "V26 // ACT VI".
final class Act {
  const Act({required this.id, required this.title, required this.start, required this.end});
  final String id, title;
  final DateTime start, end;
}

/// The frame around the account level, which changes every 20 levels.
final class LevelBorder {
  const LevelBorder({required this.startingLevel, required this.badge});
  final int startingLevel;
  final String? badge; // the plate the level number sits on
}

final class BundleArt {
  const BundleArt({required this.id, required this.name, required this.banner, required this.vertical});
  final String id;
  final String name;
  final String? banner, vertical;
}

final class Agent {
  const Agent({
    required this.id,
    required this.name,
    required this.icon,
    this.abilities = const {},
  });
  final String id;
  final String name;
  final String? icon;

  /// Ability slot (`Ability1`, `Ability2`, `Grenade`, `Ultimate`, `Passive`) -> display name.
  final Map<String, String> abilities;
}

final class GameMap {
  const GameMap({required this.id, required this.mapUrl, required this.name, required this.icon});
  final String id;
  final String mapUrl;
  final String name;
  final String? icon;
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
    required this.flex,
    required this.ranks,
    required this.acts,
    required this.levelBorders,
    required this.agents,
    required this.maps,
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
  final Map<String, PlayerCard> cards;
  final Map<String, Accessory> sprays, titles, flex;

  /// Keyed by [RankTier.tier].
  final Map<int, RankTier> ranks;
  final Map<String, Act> acts;
  final List<LevelBorder> levelBorders; // ascending startingLevel
  final Map<String, Agent> agents;

  /// Keyed by [GameMap.mapUrl], which matches Riot match-details `mapId`.
  final Map<String, GameMap> maps;

  Act? actAt(DateTime t) => acts.values.where((a) => !t.isBefore(a.start) && t.isBefore(a.end)).firstOrNull;

  LevelBorder? borderFor(int level) => levelBorders.lastWhere(
        (b) => b.startingLevel <= level,
        orElse: () => levelBorders.firstOrNull ?? const LevelBorder(startingLevel: 1, badge: null),
      );
}
