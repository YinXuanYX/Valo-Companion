import 'model.dart';

/// valorant-api.com endpoints the catalog needs, keyed by the file name they are cached under.
const catalogEndpoints = {
  'weapons': '/v1/weapons', // embeds every skin with its levels and chromas
  'contenttiers': '/v1/contenttiers',
  'bundles': '/v1/bundles',
  'buddies': '/v1/buddies',
  'playercards': '/v1/playercards',
  'sprays': '/v1/sprays',
  'playertitles': '/v1/playertitles',
  'competitivetiers': '/v1/competitivetiers',
  'seasons': '/v1/seasons',
  'levelborders': '/v1/levelborders',
  'agents': '/v1/agents?isPlayableCharacter=true',
  'maps': '/v1/maps',
  'flex': '/v1/flex',
};

/// Fields the app never reads. Dropping them before caching keeps the on-disk catalog small and fast to decode.
const _unused = {
  'assetPath', 'weaponStats', 'shopData', 'killStreamIcon', 'wallpaper', 'levelItem', 'contentEditionUuid',
  'themeUuid', 'juiceValue', 'juiceCost', 'animationPng', 'animationGif', 'smallPlayerCardAppearance',
  'isHiddenIfNotOwned', 'hideIfNotOwned', 'useAdditiveColor', 'extraDescription',
  'promoDescription', 'description', 'logoIcon', 'isNullSpray', 'charmLevel', 'rankTriangleDownIcon',
  'rankTriangleUpIcon', 'backgroundColor', 'smallIcon', 'assetObjectName',
};

/// Recursively removes [_unused] keys.
Object? prune(Object? json) => switch (json) {
      Map<String, dynamic> m => {
          for (final e in m.entries)
            if (!_unused.contains(e.key)) e.key: prune(e.value),
        },
      List<dynamic> l => [for (final x in l) prune(x)],
      _ => json,
    };

/// valorant-api.com colours are RRGGBBAA; the alpha is dropped so the colour is always opaque.
int _rgba(String? hex) => 0xFF000000 | int.parse((hex ?? 'ffffffff').substring(0, 6), radix: 16);

/// Builds the [Catalog] from each endpoint's `data` array (live or cached; same shape).
Catalog parseCatalog({
  required String manifestId,
  required String clientVersion,
  required Map<String, List<dynamic>> data,
}) {
  List<Map<String, dynamic>> rows(String name) => data[name]!.cast<Map<String, dynamic>>();

  final tiers = [
    for (final t in rows('contenttiers'))
      Tier(
        id: t['uuid'] as String,
        name: t['devName'] as String,
        rank: (t['rank'] as num).toInt(),
        argb: _rgba(t['highlightColor'] as String),
        icon: t['displayIcon'] as String?,
      ),
  ]..sort((a, b) => a.rank.compareTo(b.rank));
  final tierById = {for (final t in tiers) t.id: t};

  final weapons = <WeaponId, Weapon>{};
  final skins = <SkinId, Skin>{};
  final levelToSkin = <SkinLevelId, SkinId>{};
  final chromaToSkin = <ChromaId, SkinId>{};

  for (final w in rows('weapons')) {
    final weapon = Weapon(
      id: WeaponId(w['uuid'] as String),
      name: w['displayName'] as String,
      // "EEquippableCategory::SMG" -> smg. Melee has no shopData, so category is the only reliable source.
      category: WeaponCategory.values.byName((w['category'] as String).split('::').last.toLowerCase()),
      icon: w['displayIcon'] as String?,
    );
    weapons[weapon.id] = weapon;

    for (final s in (w['skins'] as List).cast<Map<String, dynamic>>()) {
      final id = SkinId(s['uuid'] as String);
      final tier = tierById[s['contentTierUuid']];
      final name = s['displayName'] as String;
      final levels = [
        for (final l in (s['levels'] as List).cast<Map<String, dynamic>>())
          SkinLevel(
            id: SkinLevelId(l['uuid'] as String),
            name: l['displayName'] as String,
            icon: l['displayIcon'] as String?,
            video: l['streamedVideo'] as String?,
          ),
      ];
      final chromas = [
        for (final c in (s['chromas'] as List).cast<Map<String, dynamic>>())
          SkinChroma(
            id: ChromaId(c['uuid'] as String),
            name: c['displayName'] as String,
            icon: c['displayIcon'] as String?,
            render: c['fullRender'] as String?,
            swatch: c['swatch'] as String?,
            video: c['streamedVideo'] as String?,
          ),
      ];
      skins[id] = Skin(
        id: id,
        weapon: weapon.id,
        name: name,
        tier: tier,
        kind: s['uuid'] == w['defaultSkinUuid']
            ? SkinKind.standard
            : (tier == null && name.startsWith('Random Favorite'))
                ? SkinKind.randomFavorite
                : SkinKind.normal,
        // Prefer base chroma fullRender; skin.displayIcon is null or a broken placeholder on some skins.
        icon: chromas.firstOrNull?.render ?? levels.firstOrNull?.icon ?? s['displayIcon'] as String? ?? weapon.icon,
        levels: levels,
        chromas: chromas,
      );
      for (final l in levels) {
        levelToSkin[l.id] = id;
      }
      for (final c in chromas) {
        chromaToSkin[c.id] = id;
      }
    }
  }

  /// The first of [iconKeys] that the row has is its picture.
  Map<String, Accessory> index(String name, {List<String> iconKeys = const ['displayIcon'], String nameKey = 'displayName'}) => {
        for (final r in rows(name))
          r['uuid'] as String: Accessory(
            id: r['uuid'] as String,
            name: (r[nameKey] ?? r['displayName']) as String? ?? '',
            icon: iconKeys.map((k) => r[k] as String?).nonNulls.firstOrNull,
          ),
      };

  final buddies = <String, Accessory>{};
  for (final b in rows('buddies')) {
    final buddy = Accessory(id: b['uuid'] as String, name: b['displayName'] as String, icon: b['displayIcon'] as String?);
    buddies[buddy.id] = buddy;
    for (final l in (b['levels'] as List).cast<Map<String, dynamic>>()) {
      buddies[l['uuid'] as String] = buddy;
    }
  }

  return Catalog(
    manifestId: manifestId,
    clientVersion: clientVersion,
    weapons: weapons,
    skins: skins,
    levelToSkin: levelToSkin,
    chromaToSkin: chromaToSkin,
    tiers: tiers,
    bundles: {
      for (final b in rows('bundles'))
        b['uuid'] as String: BundleArt(
          id: b['uuid'] as String,
          name: b['displayName'] as String,
          banner: b['displayIcon'] as String?,
          vertical: b['verticalPromoImage'] as String?,
        ),
    },
    buddies: buddies,
    cards: {
      for (final c in rows('playercards'))
        c['uuid'] as String: PlayerCard(
          id: c['uuid'] as String,
          name: c['displayName'] as String? ?? '',
          small: c['smallArt'] as String?,
          wide: c['wideArt'] as String?,
          large: c['largeArt'] as String?,
        ),
    },
    // An animated spray's fullIcon is its sprite sheet (ten frames in a 1024x2048 grid), so take the single
    // transparent frame. Catalogs cached before this key was kept fall back to the small square icon.
    sprays: index('sprays', iconKeys: const ['fullTransparentIcon', 'displayIcon']),
    titles: index('playertitles', nameKey: 'titleText', iconKeys: const []),
    flex: index('flex'),
    ranks: {
      // One table per tier-system revision; the last is the one in use.
      for (final t in ((rows('competitivetiers').lastOrNull?['tiers'] as List?) ?? const []).cast<Map<String, dynamic>>())
        if (t['largeIcon'] != null || t['tier'] == 0)
          (t['tier'] as num).toInt(): RankTier(
            tier: (t['tier'] as num).toInt(),
            name: t['tierName'] as String,
            argb: _rgba(t['color'] as String?),
            icon: t['largeIcon'] as String?,
          ),
    },
    acts: {
      for (final s in rows('seasons'))
        if (s['type'] == 'EAresSeasonType::Act')
          s['uuid'] as String: Act(
            id: s['uuid'] as String,
            title: s['title'] as String? ?? s['displayName'] as String,
            start: DateTime.parse(s['startTime'] as String),
            end: DateTime.parse(s['endTime'] as String),
          ),
    },
    levelBorders: [
      for (final l in rows('levelborders'))
        LevelBorder(startingLevel: (l['startingLevel'] as num).toInt(), badge: l['levelNumberAppearance'] as String?),
    ]..sort((a, b) => a.startingLevel.compareTo(b.startingLevel)),
    agents: {
      for (final a in rows('agents'))
        a['uuid'] as String: Agent(
          id: a['uuid'] as String,
          name: a['displayName'] as String,
          icon: a['displayIcon'] as String?,
          abilities: Map<String, String>.unmodifiable({
            for (final ab in (a['abilities'] as List?)?.whereType<Map<String, dynamic>>() ?? const [])
              if (ab case {'slot': final String slot, 'displayName': final String name})
                if (slot.isNotEmpty && name.isNotEmpty) slot: name,
          }),
        ),
    },
    maps: {
      for (final m in rows('maps'))
        if (m['mapUrl'] != null)
          m['mapUrl'] as String: GameMap(
            id: m['uuid'] as String,
            mapUrl: m['mapUrl'] as String,
            name: m['displayName'] as String,
            icon: m['listViewIcon'] as String? ?? m['displayIcon'] as String?,
          ),
    },
  );
}
