// Builds small, real test fixtures from full valorant-api.com payloads.
//
//   dart run tool/trim_catalog_fixtures.dart <dir with weapons.raw.json etc.>
//
// Writes test/fixtures/valapi/<endpoint>.json, each shaped like the live API ({"status":200,"data":...}).
import 'dart:convert';
import 'dart:io';

const _skins = {
  // Vandal: standard default, Random Favorite, null skin.displayIcon, Select tier, Exclusive with 5 levels + 4 chromas.
  '27f21d97-4c4b-bd1c-1f08-31830ab0be84', '9c808029-48f5-ce89-21c5-88bf4228d2ed', '6191bb0b-456f-1a3e-df13-cdb0c1b8b1e4',
  'd980c0c8-492b-b8df-2d91-af99a7707170', 'e5490f71-455b-74ad-f762-f5a876d4dff9',
  // Melee (shopData is null): default, Random Favorite, Exclusive.
  '12cc9ed2-4430-d2fe-3064-f7a19b1ba7c7', 'b5f42a00-425a-6fdf-61af-bb9a564c3d79', '9fb366b6-46df-a722-0cf2-9c9b85936f17',
  // Odin: default and Altitude Odin (a real daily-shop offer from P0).
  'f454efd1-49cb-372f-7096-d394df615308', '89be9866-4807-6235-2a95-499cd23828df',
};
const _bundles = {'a4102640-42ce-c5e8-562a-06937ec4d844', 'afdba6be-446d-81c3-bf8d-20a6a1cc5af0'};
const _buddyLevels = {'07139eca-4bc6-7e06-e0ce-3a8d12530ffe'};
const _cards = {'f35491d4-40a6-9988-1d9e-c097b445428a'};
const _sprays = {'f11aebd4-46f9-25ae-4715-25b76062d7e7'};
const _tiers = {0, 1, 14, 21, 27}; // Unranked, an unused slot (dropped by the parser), Gold, Ascendant, Radiant
const _acts = {'8102cd81-43a0-d0d7-bd59-47b8fe9bed1b', 'd816f426-48ea-f052-117f-9697a155b319', '3737c391-497a-6e82-aeb5-cc9f701f72e2'};
const _borders = {1, 20, 40};
const _titles = {'f8c974b0-4e0c-c0e6-174d-c1b6d990b2a6', 'a5d0a0db-47cf-d1c4-c441-2db1688457c8'};
const _agents = {
  'add6443a-41bd-e414-f6ad-e58d267f4e95', // Jett
  '8e253930-4c05-31dd-1b6c-968525494517', // Omen
  'a3bfb853-43b2-7238-a4f1-ad90e9e46bcc', // Reyna
};
const _maps = {
  '7eaecc1b-4337-bbf6-6ab9-04b8f06b3319', // Ascent
  'd960549e-485c-e861-8d71-aa9d1aed12a2', // Split
  '2c9d57ec-4431-9c5e-2939-8f9ef6dd5cba', // Bind
  '2bee0dc9-4ffe-519b-1cbd-7fbe763a6047', // Haven
};

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/trim_catalog_fixtures.dart <raw dir>');
    exit(64);
  }
  List<Map<String, dynamic>> read(String name) =>
      ((jsonDecode(File('${args[0]}/$name.raw.json').readAsStringSync()) as Map)['data'] as List)
          .cast<Map<String, dynamic>>();

  final weapons = [
    for (final w in read('weapons'))
      if ((w['skins'] as List).any((s) => _skins.contains((s as Map)['uuid'])))
        {
          ...w,
          'weaponStats': null,
          'skins': [for (final s in w['skins'] as List) if (_skins.contains((s as Map)['uuid'])) s],
        },
  ];

  final out = Directory('test/fixtures/valapi')..createSync(recursive: true);
  void write(String name, List<Object?> data) {
    File('${out.path}/$name.json').writeAsStringSync(jsonEncode({'status': 200, 'data': data}));
    stdout.writeln('$name: ${data.length} items');
  }

  write('weapons', weapons);
  write('contenttiers', read('contenttiers'));
  write('bundles', [for (final b in read('bundles')) if (_bundles.contains(b['uuid'])) b]);
  write('buddies', [
    for (final b in read('buddies'))
      if ((b['levels'] as List).any((l) => _buddyLevels.contains((l as Map)['uuid']))) b,
  ]);
  write('playercards', [for (final c in read('playercards')) if (_cards.contains(c['uuid'])) c]);
  write('sprays', [for (final s in read('sprays')) if (_sprays.contains(s['uuid'])) s]);
  write('playertitles', [for (final t in read('playertitles')) if (_titles.contains(t['uuid'])) t]);
  // First and last tier tables: the parser must pick the last one.
  final tables = read('competitivetiers');
  write('competitivetiers', [
    for (final (i, table) in [tables.first, tables.last].indexed)
      {
        ...table,
        'tiers': [for (final t in table['tiers'] as List) if ((i == 0 ? {0, 14} : _tiers).contains((t as Map)['tier'])) t],
      },
  ]);
  write('seasons', [for (final s in read('seasons')) if (_acts.contains(s['uuid'])) s]);
  write('levelborders', [for (final b in read('levelborders')) if (_borders.contains(b['startingLevel'])) b]);
  write('agents', [for (final a in read('agents')) if (_agents.contains(a['uuid'])) a]);
  write('maps', [for (final m in read('maps')) if (_maps.contains(m['uuid'])) m]);
}
