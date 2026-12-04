import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/parse.dart';

Map<String, List<dynamic>> fixtureData() => {
      for (final name in catalogEndpoints.keys)
        name: (jsonDecode(File('test/fixtures/valapi/$name.json').readAsStringSync()) as Map)['data'] as List<dynamic>,
    };

Catalog parse(Map<String, List<dynamic>> data) => parseCatalog(manifestId: 'M1', clientVersion: 'v', data: data);

Skin named(Catalog c, String name) => c.skins.values.singleWhere((s) => s.name == name);

void main() {
  final catalog = parse(fixtureData());

  test('a real daily-shop OfferID (level 1) resolves to its skin', () {
    // Altitude Odin was in the P0 storefront with this OfferID.
    final skin = catalog.skins[catalog.levelToSkin[const SkinLevelId('578e9077-4f88-260c-e54c-b988425c60e4')]]!;
    expect(skin.name, 'Altitude Odin');
    expect(catalog.weapons[skin.weapon]!.name, 'Odin');
  });

  test('every level and chroma maps back to the skin that owns it', () {
    for (final s in catalog.skins.values) {
      for (final l in s.levels) {
        expect(catalog.levelToSkin[l.id], s.id);
      }
      for (final c in s.chromas) {
        expect(catalog.chromaToSkin[c.id], s.id);
      }
    }
  });

  test('untiered skins are classed as Standard defaults or Random Favorite', () {
    expect(named(catalog, 'Standard Vandal').kind, SkinKind.standard);
    expect(catalog.skins.values.where((s) => s.kind == SkinKind.randomFavorite), hasLength(2));
    expect(named(catalog, 'RGX 11z Pro Vandal').kind, SkinKind.normal);
    expect(named(catalog, 'RGX 11z Pro Vandal').tier!.name, 'Exclusive');
  });

  test('tiers are ordered Select..Ultra with opaque colours', () {
    expect(catalog.tiers.map((t) => t.name), ['Select', 'Deluxe', 'Premium', 'Exclusive', 'Ultra']);
    expect(catalog.tiers.first.argb, 0xFF5A9FE2); // API value 5a9fe233: alpha 0x33 dropped
    expect(catalog.tiers.every((t) => t.argb >>> 24 == 0xFF), isTrue);
  });

  test('melee gets its category even though its shopData is null', () {
    final melee = named(catalog, 'RGX 11z Pro Blade');
    expect(catalog.weapons[melee.weapon]!.category, WeaponCategory.melee);
  });

  test('a skin with no displayIcon still gets an icon', () {
    expect(named(catalog, 'Aristocrat Vandal').icon, isNotNull);
  });

  test('standard skins use their base chroma fullRender rather than skin displayIcon', () {
    for (final name in ['Standard Vandal', 'Standard Odin', 'Melee']) {
      final skin = named(catalog, name);
      expect(skin.icon, skin.chromas.first.render, reason: name);
      expect(skin.icon, endsWith('fullrender.png'), reason: name);
    }
  });

  test('without chromas[0].fullRender, skin.icon falls back to levels[0].displayIcon, skin.displayIcon, then weapon.displayIcon', () {
    Map<String, List<dynamic>> mutateAltitudeOdin(void Function(Map<String, dynamic> skin) edit) {
      final data = fixtureData();
      final odin = data['weapons']!.cast<Map<String, dynamic>>().singleWhere((w) => w['displayName'] == 'Odin');
      final skin = (odin['skins'] as List).cast<Map<String, dynamic>>().singleWhere((s) => s['displayName'] == 'Altitude Odin');
      edit(skin);
      return data;
    }

    final noRender = parse(mutateAltitudeOdin((s) => ((s['chromas'] as List).first as Map)['fullRender'] = null));
    expect(
      named(noRender, 'Altitude Odin').icon,
      'https://media.valorant-api.com/weaponskinlevels/578e9077-4f88-260c-e54c-b988425c60e4/displayicon.png',
    );

    final noLevelIcon = parse(mutateAltitudeOdin((s) {
      ((s['chromas'] as List).first as Map)['fullRender'] = null;
      ((s['levels'] as List).first as Map)['displayIcon'] = null;
    }));
    expect(
      named(noLevelIcon, 'Altitude Odin').icon,
      'https://media.valorant-api.com/weaponskins/89be9866-4807-6235-2a95-499cd23828df/displayicon.png',
    );

    final weaponFallback = parse(mutateAltitudeOdin((s) {
      ((s['chromas'] as List).first as Map)
        ..['fullRender'] = null
        ..['displayIcon'] = null;
      ((s['levels'] as List).first as Map)['displayIcon'] = null;
      s['displayIcon'] = null;
    }));
    expect(
      named(weaponFallback, 'Altitude Odin').icon,
      'https://media.valorant-api.com/weapons/63e6c2b6-4a8e-869c-3d4c-e38355226584/displayicon.png',
    );
  });

  test('bundle accessories resolve: buddy by level id, card and spray by id', () {
    expect(catalog.buddies['07139eca-4bc6-7e06-e0ce-3a8d12530ffe']?.name, isNotEmpty);
    expect(catalog.cards['f35491d4-40a6-9988-1d9e-c097b445428a']?.name, isNotEmpty);
    expect(catalog.sprays['f11aebd4-46f9-25ae-4715-25b76062d7e7']?.name, isNotEmpty);
    expect(catalog.bundles['a4102640-42ce-c5e8-562a-06937ec4d844']?.banner, isNotNull);
  });

  test('an animated spray shows its single transparent frame, not the sprite sheet in fullIcon', () {
    expect(catalog.sprays['f11aebd4-46f9-25ae-4715-25b76062d7e7']!.icon, endsWith('fulltransparenticon.png'));
  });

  test('a spray cached before fullTransparentIcon was kept falls back to its square icon', () {
    final data = fixtureData();
    data['sprays'] = [
      for (final r in data['sprays']!.cast<Map<String, dynamic>>()) {...r}..remove('fullTransparentIcon'),
    ];
    expect(parse(data).sprays['f11aebd4-46f9-25ae-4715-25b76062d7e7']!.icon, endsWith('displayicon.png'));
  });

  test('flex items resolve by uuid with a name and icon', () {
    final flex = catalog.flex['af52b5a0-4a4c-03b2-c9d7-8187a08a2675']!;
    expect(flex.name, isNotEmpty);
    expect(flex.icon, endsWith('displayicon.png'));
  });

  test('player cards keep all three crops; the banner is what the shop shows', () {
    final card = catalog.cards['f35491d4-40a6-9988-1d9e-c097b445428a']!;
    expect(card.small, endsWith('smallart.png'));
    expect(card.large, endsWith('largeart.png'));
    expect(card.icon, endsWith('wideart.png'));
  });

  test('ranks come from the newest tier table, without the unused slots', () {
    expect(catalog.ranks.keys, unorderedEquals([0, 14, 21, 27]));
    expect(catalog.ranks[21]!.name, 'ASCENDANT 1');
    expect(catalog.ranks[21]!.argb, 0xFF6AE2AF);
    expect(catalog.ranks[21]!.icon, contains('03621f52-342b-cf4e-4f86-9350a49c6d04')); // the Episode 5 table
  });

  test('acts are found by date and carry the game label; episodes are not acts', () {
    expect(catalog.acts, hasLength(2));
    expect(catalog.actAt(DateTime.utc(2026, 11, 23))?.title, 'V26 // ACT VI');
    expect(catalog.actAt(DateTime.utc(2026, 9, 1))?.title, 'V26 // ACT V');
    expect(catalog.actAt(DateTime.utc(2030)), isNull);
  });

  test('level borders change every 20 levels', () {
    expect(catalog.borderFor(1)!.startingLevel, 1);
    expect(catalog.borderFor(19)!.startingLevel, 1);
    expect(catalog.borderFor(20)!.startingLevel, 20);
    expect(catalog.borderFor(250)!.startingLevel, 40); // highest border in the fixture
  });

  test('agents resolve by uuid with name, displayIcon, and abilities map', () {
    final jett = catalog.agents['add6443a-41bd-e414-f6ad-e58d267f4e95'];
    expect(jett, isNotNull);
    expect(jett!.name, 'Jett');
    expect(jett.icon, contains('displayicon.png'));
    expect(jett.abilities, {
      'Ability1': 'Updraft',
      'Ability2': 'Tailwind',
      'Grenade': 'Cloudburst',
      'Ultimate': 'Blade Storm',
      'Passive': 'Drift',
    });

    final reyna = catalog.agents['a3bfb853-43b2-7238-a4f1-ad90e9e46bcc']!;
    expect(reyna.abilities['Grenade'], 'Leer');
    expect(reyna.abilities['Ultimate'], 'Empress');
  });

  test('maps are keyed by mapUrl with name and listViewIcon', () {
    final ascent = catalog.maps['/Game/Maps/Ascent/Ascent'];
    expect(ascent, isNotNull);
    expect(ascent!.name, 'Ascent');
    expect(ascent.icon, contains('listviewicon.png'));
  });

  test('pruning drops unused fields without changing the parsed catalog', () {
    final pruned = {for (final e in fixtureData().entries) e.key: prune(e.value) as List<dynamic>};
    expect(jsonEncode(pruned), isNot(contains('assetPath')));
    final again = parse(pruned);
    expect(again.skins.length, catalog.skins.length);
    expect(named(again, 'RGX 11z Pro Vandal').chromas.map((c) => c.render),
        named(catalog, 'RGX 11z Pro Vandal').chromas.map((c) => c.render));
    expect(again.weapons.values.map((w) => w.category), catalog.weapons.values.map((w) => w.category));
  });
}
