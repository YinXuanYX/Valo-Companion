import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/loadout/model.dart';

import '../catalog/parse_test.dart' show fixtureData, parse, named;

/// SYNTHETIC, shaped like the real v3 response captured on the device (same keys, including the v3-only
/// ActiveExpressions/DynamicOptions/aura ids), with ids from the catalog fixture instead of the real inventory.
Map<String, Object?> v3Loadout(Catalog c) {
  Map<String, Object?> gun(String skinName, {int chroma = 0, String buddy = ''}) {
    final s = named(c, skinName);
    return {
      'ID': s.weapon.value,
      'SkinID': s.id.value,
      'SkinLevelID': s.levels.last.id.value,
      'ChromaID': s.chromas[chroma].id.value,
      'CharmInstanceID': buddy.isEmpty ? '' : 'instance-1',
      'CharmID': buddy.isEmpty ? '' : 'buddy-root',
      'CharmLevelID': buddy,
      'Attachments': <Object>[],
    };
  }

  return {
    'Subject': 'puuid-1',
    'Version': 42,
    'Guns': [
      gun('RGX 11z Pro Blade'),
      gun('Altitude Odin', buddy: '07139eca-4bc6-7e06-e0ce-3a8d12530ffe'),
      gun('RGX 11z Pro Vandal', chroma: 2),
    ],
    'ActiveExpressions': <Object>[],
    'DynamicOptions': <String, Object>{},
    'Identity': {
      'PCPlayerCardAuraTypeID': 'aura',
      'ConsolePlayerCardAuraTypeID': 'aura',
      'PlayerCardID': 'f35491d4-40a6-9988-1d9e-c097b445428a',
      'PlayerTitleID': 'f8c974b0-4e0c-c0e6-174d-c1b6d990b2a6',
      'AccountLevel': 0,
      'PreferredLevelBorderID': 'border',
      'HideAccountLevel': false,
    },
    'Incognito': false,
  };
}

void main() {
  final catalog = parse(fixtureData());

  test('parses guns, buddy level id, card and title; v3\'s AccountLevel 0 means not provided', () {
    final l = parseLoadout(v3Loadout(catalog));
    expect(l.guns, hasLength(3));
    expect(l.guns[1].buddyLevelId, '07139eca-4bc6-7e06-e0ce-3a8d12530ffe');
    expect(l.guns[0].buddyLevelId, isNull); // empty strings mean no buddy
    expect(l.cardId, 'f35491d4-40a6-9988-1d9e-c097b445428a');
    expect(l.titleId, 'f8c974b0-4e0c-c0e6-174d-c1b6d990b2a6');
    expect(l.accountLevel, isNull);
  });

  test('rows follow the in-game Collection order: rifles, then heavies, then melee', () {
    final rows = loadoutRows(parseLoadout(v3Loadout(catalog)), catalog);
    expect(rows.map((r) => r.weapon!.name), ['Vandal', 'Odin', 'Melee']);
  });

  test('rows resolve skin, equipped variant, buddy and a readable label', () {
    final rows = loadoutRows(parseLoadout(v3Loadout(catalog)), catalog);
    final vandal = rows.first, odin = rows[1];
    expect(vandal.skin!.name, 'RGX 11z Pro Vandal');
    expect(vandal.chroma, named(catalog, 'RGX 11z Pro Vandal').chromas[2]);
    expect(vandal.label, isNot('RGX 11z Pro Vandal')); // a non-base variant shows the variant's name
    expect(odin.label, 'Altitude Odin'); // the base variant shows the skin name
    expect(odin.buddy?.name, isNotEmpty);
    expect(vandal.image, isNotNull);
  });

  test('a skin the catalog does not know yet still renders a row', () {
    final raw = v3Loadout(catalog);
    ((raw['Guns']! as List).first as Map)['SkinID'] = 'brand-new-skin';
    final row = loadoutRows(parseLoadout(raw), catalog).firstWhere((r) => r.weapon!.name == 'Melee');
    expect(row.skin, isNull);
    expect(row.label, 'Unknown skin');
    expect(row.image, isNotNull); // falls back to the weapon's own icon
  });

  test('equipped Standard skin uses chroma fullRender instead of broken displayIcon', () {
    final standard = named(catalog, 'Standard Vandal');
    final raw = v3Loadout(catalog);
    raw['Guns'] = [
      {
        'ID': standard.weapon.value,
        'SkinID': standard.id.value,
        'SkinLevelID': standard.levels.first.id.value,
        'ChromaID': standard.chromas.first.id.value,
        'CharmInstanceID': '',
        'CharmID': '',
        'CharmLevelID': '',
        'Attachments': <Object>[],
      },
    ];
    final row = loadoutRows(parseLoadout(raw), catalog).single;
    expect(row.chroma!.icon, endsWith('displayicon.png'));
    expect(row.image, standard.chromas.first.render);
    expect(row.image, endsWith('fullrender.png'));
  });

  test('equipped multi-chroma variants resolve to their chroma fullRender', () {
    final rows = loadoutRows(parseLoadout(v3Loadout(catalog)), catalog);
    final rgxVandal = rows.first;
    expect(rgxVandal.image, named(catalog, 'RGX 11z Pro Vandal').chromas[2].render);
    expect(rgxVandal.image, endsWith('fullrender.png'));

    final immortalized = named(catalog, 'Immortalized Vandal');
    final raw = v3Loadout(catalog);
    raw['Guns'] = [
      {
        'ID': immortalized.weapon.value,
        'SkinID': immortalized.id.value,
        'SkinLevelID': immortalized.levels.last.id.value,
        'ChromaID': immortalized.chromas[2].id.value,
        'CharmInstanceID': '',
        'CharmID': '',
        'CharmLevelID': '',
        'Attachments': <Object>[],
      },
    ];
    final row = loadoutRows(parseLoadout(raw), catalog).single;
    expect(row.chroma!.icon, endsWith('displayicon.png'));
    expect(row.image, immortalized.chromas[2].render);
    expect(row.image, endsWith('fullrender.png'));
  });

  test('hasUnresolvedLoadout detects missing weapon, skin, chroma, buddy, card, or title', () {
    expect(hasUnresolvedLoadout(parseLoadout(v3Loadout(catalog)), catalog), isFalse);

    Map<String, Object?> copy() {
      final raw = v3Loadout(catalog);
      raw['Guns'] = [for (final g in raw['Guns']! as List) {...g as Map<String, Object?>}];
      raw['Identity'] = {...raw['Identity']! as Map<String, Object?>};
      return raw;
    }

    final noCardOrTitle = copy();
    (noCardOrTitle['Identity']! as Map)['PlayerCardID'] = '';
    (noCardOrTitle['Identity']! as Map)['PlayerTitleID'] = '';
    expect(hasUnresolvedLoadout(parseLoadout(noCardOrTitle), catalog), isFalse);

    final missingWeapon = copy();
    ((missingWeapon['Guns']! as List).first as Map)['ID'] = 'unknown-weapon';
    expect(hasUnresolvedLoadout(parseLoadout(missingWeapon), catalog), isTrue);

    final missingSkin = copy();
    ((missingSkin['Guns']! as List).first as Map)['SkinID'] = 'unknown-skin';
    expect(hasUnresolvedLoadout(parseLoadout(missingSkin), catalog), isTrue);

    final missingChroma = copy();
    ((missingChroma['Guns']! as List).first as Map)['ChromaID'] = 'unknown-chroma';
    expect(hasUnresolvedLoadout(parseLoadout(missingChroma), catalog), isTrue);

    final missingBuddy = copy();
    ((missingBuddy['Guns']! as List)[1] as Map)['CharmLevelID'] = 'unknown-buddy';
    expect(hasUnresolvedLoadout(parseLoadout(missingBuddy), catalog), isTrue);

    final missingCard = copy();
    (missingCard['Identity']! as Map)['PlayerCardID'] = 'unknown-card';
    expect(hasUnresolvedLoadout(parseLoadout(missingCard), catalog), isTrue);

    final missingTitle = copy();
    (missingTitle['Identity']! as Map)['PlayerTitleID'] = 'unknown-title';
    expect(hasUnresolvedLoadout(parseLoadout(missingTitle), catalog), isTrue);
  });
}
