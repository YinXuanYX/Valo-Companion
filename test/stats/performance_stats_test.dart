import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/stats/match_detail.dart';
import 'package:valo_companion/stats/performance_stats.dart';

import '../catalog/parse_test.dart' show fixtureData, parse;

Map<String, dynamic> _loadFixture(String name) =>
    jsonDecode(File('test/fixtures/riot/$name').readAsStringSync()) as Map<String, dynamic>;

({int killsOnEnemies, int deathsToEnemies, Map<String, int> killsByEnemy, Map<String, int> deathsByEnemy})
    _duelsFromRaw(Map<String, dynamic> raw, String puuid) {
  final players = (raw['players'] as List).cast<Map<String, dynamic>>();
  final teamOf = {for (final p in players) p['subject'] as String: p['teamId'] as String};
  final myTeam = teamOf[puuid]!;

  var killsOnEnemies = 0;
  var deathsToEnemies = 0;
  final killsByEnemy = <String, int>{};
  final deathsByEnemy = <String, int>{};

  for (final r in (raw['roundResults'] as List).cast<Map<String, dynamic>>()) {
    if (r['roundResultCode'] == 'Surrendered') continue;
    for (final ps in (r['playerStats'] as List).cast<Map<String, dynamic>>()) {
      for (final k in (ps['kills'] as List? ?? const []).cast<Map<String, dynamic>>()) {
        final killer = k['killer'] as String;
        final victim = k['victim'] as String;
        if (killer == puuid && teamOf[victim] != myTeam) {
          killsOnEnemies++;
          killsByEnemy[victim] = (killsByEnemy[victim] ?? 0) + 1;
        }
        if (victim == puuid && teamOf[killer] != myTeam) {
          deathsToEnemies++;
          deathsByEnemy[killer] = (deathsByEnemy[killer] ?? 0) + 1;
        }
      }
    }
  }
  return (
    killsOnEnemies: killsOnEnemies,
    deathsToEnemies: deathsToEnemies,
    killsByEnemy: killsByEnemy,
    deathsByEnemy: deathsByEnemy,
  );
}

DetailPlayer _stubPlayer(String id, String teamId, {String? agentId}) => DetailPlayer(
      puuid: id,
      gameName: '',
      tagLine: '',
      teamId: teamId,
      partyId: '',
      agentId: agentId ?? 'agent-$id',
      tier: 12,
      score: 0,
      roundsPlayed: 0,
      kills: 0,
      deaths: 0,
      assists: 0,
    );

Catalog _withAgents(Catalog base, Map<String, Agent> extra) => Catalog(
      manifestId: base.manifestId,
      clientVersion: base.clientVersion,
      weapons: base.weapons,
      skins: base.skins,
      levelToSkin: base.levelToSkin,
      chromaToSkin: base.chromaToSkin,
      tiers: base.tiers,
      bundles: base.bundles,
      buddies: base.buddies,
      cards: base.cards,
      sprays: base.sprays,
      titles: base.titles,
      flex: base.flex,
      ranks: base.ranks,
      acts: base.acts,
      levelBorders: base.levelBorders,
      agents: {...base.agents, ...extra},
      maps: base.maps,
    );

void main() {
  late Catalog catalog;

  setUpAll(() {
    catalog = parse(fixtureData());
  });

  group('duelsOf', () {
    for (final fixture in [
      'match_details_regulation.json',
      'match_details_overtime.json',
      'match_details_sudden_death.json',
      'match_details_surrender.json',
    ]) {
      test('duel kills and deaths match enemy kills/deaths from raw kills on $fixture', () {
        final raw = _loadFixture(fixture);
        final detail = parseMatchDetail(raw)!;
        final myIndex = detail.indexOf('puuid-1')!;
        final expected = _duelsFromRaw(raw, 'puuid-1');

        final duels = duelsOf(detail, myIndex);
        expect(duels, hasLength(5));

        final totalDuelKills = duels.fold<int>(0, (sum, d) => sum + d.kills);
        final totalDuelDeaths = duels.fold<int>(0, (sum, d) => sum + d.deaths);
        expect(totalDuelKills, expected.killsOnEnemies);
        expect(totalDuelDeaths, expected.deathsToEnemies);

        for (final duel in duels) {
          expect(duel.kills, expected.killsByEnemy[duel.enemy.puuid] ?? 0, reason: duel.enemy.puuid);
          expect(duel.deaths, expected.deathsByEnemy[duel.enemy.puuid] ?? 0, reason: duel.enemy.puuid);
        }
      });
    }
  });

  group('sideSplitOf', () {
    for (final fixture in [
      'match_details_regulation.json',
      'match_details_overtime.json',
      'match_details_sudden_death.json',
    ]) {
      test('rounds won and lost across ATK and DEF equal final score on $fixture', () {
        final raw = _loadFixture(fixture);
        final detail = parseMatchDetail(raw)!;
        final myIndex = detail.indexOf('puuid-1')!;
        final me = detail.players[myIndex];
        final myTeam = detail.teams.singleWhere((t) => t.teamId == me.teamId);
        final enemyTeam = detail.teams.singleWhere((t) => t.teamId != me.teamId);

        final split = sideSplitOf(detail, myIndex);
        expect(split.attack.roundsWon + split.defence.roundsWon, myTeam.roundsWon);
        expect(split.attack.roundsLost + split.defence.roundsLost, enemyTeam.roundsWon);
        expect(split.attack.rounds + split.defence.rounds, detail.rounds.length);
        expect(split.attack.kills + split.defence.kills, me.kills);
        expect(split.attack.deaths + split.defence.deaths, me.deaths);
      });
    }

    test('computes ATK and DEF ACS, ADR, HS%, Win%, FK, and FD against raw regulation fixture', () {
      final raw = _loadFixture('match_details_regulation.json');
      final detail = parseMatchDetail(raw)!;
      final myIndex = detail.indexOf('puuid-1')!;
      final myTeam = detail.players[myIndex].teamId;

      var atkR = 0, atkW = 0, atkScore = 0, atkDmg = 0, atkH = 0, atkB = 0, atkL = 0, atkFk = 0, atkFd = 0;
      var defR = 0, defW = 0, defScore = 0, defDmg = 0, defH = 0, defB = 0, defL = 0, defFk = 0, defFd = 0;

      for (final r in (raw['roundResults'] as List).cast<Map<String, dynamic>>()) {
        if (r['roundResultCode'] == 'Surrendered') continue;
        final winTeam = r['winningTeam'] as String;
        final winRole = r['winningTeamRole'] as String;
        final atkTeam = winRole == 'Attacker' ? winTeam : (winTeam == 'Red' ? 'Blue' : 'Red');
        final isAtk = atkTeam == myTeam;

        if (isAtk) {
          atkR++;
          if (winTeam == myTeam) atkW++;
        } else {
          defR++;
          if (winTeam == myTeam) defW++;
        }

        final kills = <Map<String, dynamic>>[];
        for (final ps in (r['playerStats'] as List).cast<Map<String, dynamic>>()) {
          for (final k in (ps['kills'] as List? ?? const []).cast<Map<String, dynamic>>()) {
            kills.add(k);
          }
          if (ps['subject'] == 'puuid-1') {
            final sc = (ps['score'] as num).toInt();
            var dmg = 0, h = 0, b = 0, l = 0;
            for (final d in (ps['damage'] as List? ?? const []).cast<Map<String, dynamic>>()) {
              dmg += (d['damage'] as num).toInt();
              h += (d['headshots'] as num).toInt();
              b += (d['bodyshots'] as num).toInt();
              l += (d['legshots'] as num).toInt();
            }
            if (isAtk) {
              atkScore += sc;
              atkDmg += dmg;
              atkH += h;
              atkB += b;
              atkL += l;
            } else {
              defScore += sc;
              defDmg += dmg;
              defH += h;
              defB += b;
              defL += l;
            }
          }
        }
        if (kills.isNotEmpty) {
          kills.sort((a, b) => (a['roundTime'] as num).compareTo(b['roundTime'] as num));
          final first = kills.first;
          if (first['killer'] == 'puuid-1') {
            if (isAtk) {
              atkFk++;
            } else {
              defFk++;
            }
          }
          if (first['victim'] == 'puuid-1') {
            if (isAtk) {
              atkFd++;
            } else {
              defFd++;
            }
          }
        }
      }

      final split = sideSplitOf(detail, myIndex);
      expect(split.attack.rounds, atkR);
      expect(split.attack.roundsWon, atkW);
      expect(split.attack.winPct, closeTo((atkW / atkR) * 100.0, 1e-9));
      expect(split.attack.acs, closeTo(atkScore / atkR, 1e-9));
      expect(split.attack.adr, closeTo(atkDmg / atkR, 1e-9));
      expect(split.attack.hsPct, closeTo((atkH / (atkH + atkB + atkL)) * 100.0, 1e-9));
      expect(split.attack.firstKills, atkFk);
      expect(split.attack.firstDeaths, atkFd);

      expect(split.defence.rounds, defR);
      expect(split.defence.roundsWon, defW);
      expect(split.defence.winPct, closeTo((defW / defR) * 100.0, 1e-9));
      expect(split.defence.acs, closeTo(defScore / defR, 1e-9));
      expect(split.defence.adr, closeTo(defDmg / defR, 1e-9));
      expect(split.defence.hsPct, closeTo((defH / (defH + defB + defL)) * 100.0, 1e-9));
      expect(split.defence.firstKills, defFk);
      expect(split.defence.firstDeaths, defFd);
    });

    test('returns null hsPct and winPct when a side has no hits or no rounds', () {
      final detail = parseMatchDetail(_loadFixture('match_details_surrender.json'))!;
      final myIndex = detail.indexOf('puuid-1')!;
      final split = sideSplitOf(detail, myIndex);

      // Surrender ended in the first half (6 played rounds), so the other side has 0 rounds.
      final playedRounds = detail.rounds.where((r) => r.end != RoundEnd.surrendered).length;
      expect(split.attack.rounds + split.defence.rounds, playedRounds);
      final emptySide = split.attack.rounds == 0 ? split.attack : split.defence;
      expect(emptySide.rounds, 0);
      expect(emptySide.winPct, isNull);
      expect(emptySide.hsPct, isNull);
    });
  });

  group('weaponKillsOf', () {
    for (final fixture in [
      'match_details_regulation.json',
      'match_details_overtime.json',
      'match_details_sudden_death.json',
      'match_details_surrender.json',
    ]) {
      test('weapon kills sum to all my kills and are sorted descending on $fixture', () {
        final detail = parseMatchDetail(_loadFixture(fixture))!;
        final myIndex = detail.indexOf('puuid-1')!;
        final me = detail.players[myIndex];

        final weapons = weaponKillsOf(detail, myIndex, catalog);
        final sum = weapons.fold<int>(0, (s, w) => s + w.kills);
        expect(sum, me.kills);
        for (var i = 1; i < weapons.length; i++) {
          expect(weapons[i - 1].kills, greaterThanOrEqualTo(weapons[i].kills));
        }
      });
    }

    test('resolves catalog weapons, falls back to Unknown weapon, and groups Abilities and Other', () {
      final vandal = catalog.weapons.values.singleWhere((w) => w.name == 'Vandal');
      final detail = MatchDetail(
        matchId: 'weapons',
        mapId: '/Game/Maps/Ascent/Ascent',
        queueId: 'competitive',
        start: DateTime.utc(2026, 12, 2),
        durationMs: 60000,
        completionState: 'Completed',
        players: [_stubPlayer('me', 'Red'), _stubPlayer('enemy', 'Blue')],
        teams: const [
          TeamResult(teamId: 'Red', won: true, roundsWon: 1, numPoints: 1),
          TeamResult(teamId: 'Blue', won: false, roundsWon: 0, numPoints: 0),
        ],
        items: [vandal.id.value, '00000000-0000-0000-0000-000000000000', 'Ability1', 'Ultimate'],
        rounds: const [
          Round(
            number: 0,
            winningTeam: 'Red',
            winningSide: Side.attacker,
            end: RoundEnd.elimination,
            kills: [
              Kill(ms: 100, killer: 0, victim: 1, item: 0, kind: KillKind.weapon),
              Kill(ms: 200, killer: 0, victim: 1, item: 0, kind: KillKind.weapon),
              Kill(ms: 300, killer: 0, victim: 1, item: 0, kind: KillKind.weapon),
              Kill(ms: 400, killer: 0, victim: 1, item: 2, kind: KillKind.ability),
              Kill(ms: 500, killer: 0, victim: 1, item: 3, kind: KillKind.ability),
              Kill(ms: 600, killer: 0, victim: 1, item: 1, kind: KillKind.weapon),
              Kill(ms: 700, killer: 0, victim: 1, kind: KillKind.melee),
              Kill(ms: 800, killer: 0, victim: 1, kind: KillKind.bomb),
              Kill(ms: 900, killer: 0, victim: 1, kind: KillKind.fall),
              Kill(ms: 950, killer: 0, victim: 1, kind: KillKind.other),
            ],
            stats: [],
          ),
        ],
      );

      final rows = weaponKillsOf(detail, 0, catalog);
      expect(rows.map((w) => (w.name, w.kills)).toList(), [
        ('Other', 4),
        ('Vandal', 3),
        ('Abilities', 2),
        ('Unknown weapon', 1),
      ]);
      expect(rows[1].icon, vandal.icon);
      expect(rows[0].icon, isNull);
      expect(rows[2].icon, isNull);
      expect(rows[3].icon, isNull);
    });

    test('splits named abilities into separate rows with agent icon and classifies ability weapon UUIDs', () {
      const chamberId = '22697a3d-45bf-8dd7-4fec-84a9e28c69d7';
      const neonId = 'bb2a4828-46eb-8cd1-e765-15848195d751';
      const headhunterUuid = '856d9a7e-4b06-dc37-15dc-9d809c37cb90';
      const tourDeForceUuid = '39099fb5-4293-def4-1e09-2e9080ce7456';
      const overdriveUuid = '95336ae4-45d4-1032-cfaf-6bad01910607';
      const reynaId = 'a3bfb853-43b2-7238-a4f1-ad90e9e46bcc';

      final richCatalog = _withAgents(catalog, {
        chamberId: const Agent(
          id: chamberId,
          name: 'Chamber',
          icon: 'https://example.test/chamber.png',
          abilities: {'Ability1': 'Headhunter', 'Ultimate': 'Tour De Force'},
        ),
        neonId: const Agent(
          id: neonId,
          name: 'Neon',
          icon: 'https://example.test/neon.png',
          abilities: {'Ultimate': 'Overdrive'},
        ),
      });

      final vandal = richCatalog.weapons.values.singleWhere((w) => w.name == 'Vandal');
      final chamberMatch = MatchDetail(
        matchId: 'chamber-match',
        mapId: '/Game/Maps/Ascent/Ascent',
        queueId: 'competitive',
        start: DateTime.utc(2026, 12, 2),
        durationMs: 60000,
        completionState: 'Completed',
        players: [
          _stubPlayer('me', 'Red', agentId: chamberId),
          _stubPlayer('enemy', 'Blue', agentId: reynaId),
        ],
        teams: const [
          TeamResult(teamId: 'Red', won: true, roundsWon: 1, numPoints: 1),
          TeamResult(teamId: 'Blue', won: false, roundsWon: 0, numPoints: 0),
        ],
        items: [
          vandal.id.value,
          headhunterUuid,
          tourDeForceUuid,
          'GrenadeAbility',
        ],
        rounds: const [
          Round(
            number: 0,
            winningTeam: 'Red',
            winningSide: Side.attacker,
            end: RoundEnd.elimination,
            kills: [
              Kill(ms: 100, killer: 0, victim: 1, item: 0, kind: KillKind.weapon),
              Kill(ms: 200, killer: 0, victim: 1, item: 1, kind: KillKind.weapon),
              Kill(ms: 300, killer: 0, victim: 1, item: 1, kind: KillKind.weapon),
              Kill(ms: 400, killer: 0, victim: 1, item: 2, kind: KillKind.weapon),
              Kill(ms: 500, killer: 0, victim: 1, item: 3, kind: KillKind.ability),
            ],
            stats: [],
          ),
        ],
      );

      final rows = weaponKillsOf(chamberMatch, 0, richCatalog);
      expect(
        rows.map((w) => (w.kind, w.name, w.kills, w.icon)).toList(),
        [
          (WeaponGroupKind.abilities, 'Headhunter', 2, 'https://example.test/chamber.png'),
          (WeaponGroupKind.weapon, 'Vandal', 1, vandal.icon),
          (WeaponGroupKind.abilities, 'Abilities', 1, 'https://example.test/chamber.png'),
          (WeaponGroupKind.abilities, 'Tour De Force', 1, 'https://example.test/chamber.png'),
        ],
      );

      // With null catalog, ability-weapon UUIDs still group under Abilities instead of Unknown weapon.
      final nullRows = weaponKillsOf(chamberMatch, 0, null);
      expect(
        nullRows.map((w) => (w.kind, w.name, w.kills, w.icon)).toList(),
        [
          (WeaponGroupKind.abilities, 'Abilities', 4, null),
          (WeaponGroupKind.weapon, 'Unknown weapon', 1, null),
        ],
      );

      // Jett ability slots + Neon Overdrive UUID resolve cleanly.
      const jettId = 'add6443a-41bd-e414-f6ad-e58d267f4e95';
      final jettMatch = MatchDetail(
        matchId: 'jett-neon',
        mapId: '/Game/Maps/Ascent/Ascent',
        queueId: 'competitive',
        start: DateTime.utc(2026, 12, 2),
        durationMs: 60000,
        completionState: 'Completed',
        players: [
          _stubPlayer('jett', 'Red', agentId: jettId),
          _stubPlayer('neon', 'Blue', agentId: neonId),
        ],
        teams: const [
          TeamResult(teamId: 'Red', won: true, roundsWon: 1, numPoints: 1),
          TeamResult(teamId: 'Blue', won: false, roundsWon: 0, numPoints: 0),
        ],
        items: ['Ultimate', 'GrenadeAbility', overdriveUuid],
        rounds: const [
          Round(
            number: 0,
            winningTeam: 'Red',
            winningSide: Side.attacker,
            end: RoundEnd.elimination,
            kills: [
              Kill(ms: 100, killer: 0, victim: 1, item: 0, kind: KillKind.ability),
              Kill(ms: 200, killer: 0, victim: 1, item: 0, kind: KillKind.ability),
              Kill(ms: 300, killer: 0, victim: 1, item: 1, kind: KillKind.ability),
              Kill(ms: 400, killer: 1, victim: 0, item: 2, kind: KillKind.weapon),
            ],
            stats: [],
          ),
        ],
      );

      final jettRows = weaponKillsOf(jettMatch, 0, richCatalog);
      expect(
        jettRows.map((w) => (w.kind, w.name, w.kills, w.icon)).toList(),
        [
          (WeaponGroupKind.abilities, 'Blade Storm', 2, richCatalog.agents[jettId]!.icon),
          (WeaponGroupKind.abilities, 'Cloudburst', 1, richCatalog.agents[jettId]!.icon),
        ],
      );
      final neonRows = weaponKillsOf(jettMatch, 1, richCatalog);
      expect(
        neonRows.map((w) => (w.kind, w.name, w.kills, w.icon)).toList(),
        [
          (WeaponGroupKind.abilities, 'Overdrive', 1, 'https://example.test/neon.png'),
        ],
      );
    });
  });

  group('killLabel', () {
    test('labels catalog weapons, ability slots including GrenadeAbility, the 3 ability UUIDs, fallbacks, and null catalog', () {
      const chamberId = '22697a3d-45bf-8dd7-4fec-84a9e28c69d7';
      const neonId = 'bb2a4828-46eb-8cd1-e765-15848195d751';
      const jettId = 'add6443a-41bd-e414-f6ad-e58d267f4e95';
      const reynaId = 'a3bfb853-43b2-7238-a4f1-ad90e9e46bcc';

      final richCatalog = _withAgents(catalog, {
        chamberId: const Agent(
          id: chamberId,
          name: 'Chamber',
          icon: null,
          abilities: {'Ability1': 'Headhunter', 'Ultimate': 'Tour De Force'},
        ),
        neonId: const Agent(
          id: neonId,
          name: 'Neon',
          icon: null,
          abilities: {'Ultimate': 'Overdrive'},
        ),
      });

      final vandal = richCatalog.weapons.values.singleWhere((w) => w.name == 'Vandal');
      final detail = MatchDetail(
        matchId: 'labels',
        mapId: '/Game/Maps/Ascent/Ascent',
        queueId: 'competitive',
        start: DateTime.utc(2026, 12, 2),
        durationMs: 60000,
        completionState: 'Completed',
        players: [
          _stubPlayer('jett', 'Red', agentId: jettId),
          _stubPlayer('reyna', 'Red', agentId: reynaId),
          _stubPlayer('chamber', 'Blue', agentId: chamberId),
          _stubPlayer('neon', 'Blue', agentId: neonId),
        ],
        teams: const [
          TeamResult(teamId: 'Red', won: true, roundsWon: 1, numPoints: 1),
          TeamResult(teamId: 'Blue', won: false, roundsWon: 0, numPoints: 0),
        ],
        items: [
          vandal.id.value.toUpperCase(), // 0: uppercase weapon UUID
          '00000000-0000-0000-0000-000000000000', // 1: unknown weapon UUID
          'Ability1', // 2
          'Ability2', // 3
          'GrenadeAbility', // 4
          'Ultimate', // 5
          '856D9A7E-4B06-DC37-15DC-9D809C37CB90', // 6: Headhunter (uppercase)
          '39099fb5-4293-def4-1e09-2e9080ce7456', // 7: Tour De Force
          '95336ae4-45d4-1032-cfaf-6bad01910607', // 8: Overdrive
          'UnknownSlot', // 9
        ],
        rounds: const [],
      );

      // Weapon
      expect(killLabel(const Kill(ms: 1, killer: 0, victim: 2, item: 0, kind: KillKind.weapon), detail, richCatalog), 'Vandal');
      // Ability slots including GrenadeAbility
      expect(killLabel(const Kill(ms: 2, killer: 1, victim: 2, item: 2, kind: KillKind.ability), detail, richCatalog), 'Devour');
      expect(killLabel(const Kill(ms: 3, killer: 1, victim: 2, item: 3, kind: KillKind.ability), detail, richCatalog), 'Dismiss');
      expect(killLabel(const Kill(ms: 4, killer: 1, victim: 2, item: 4, kind: KillKind.ability), detail, richCatalog), 'Leer');
      expect(killLabel(const Kill(ms: 5, killer: 0, victim: 2, item: 5, kind: KillKind.ability), detail, richCatalog), 'Blade Storm');
      // 3 ability-weapon UUIDs (case-insensitive)
      expect(killLabel(const Kill(ms: 6, killer: 2, victim: 0, item: 6, kind: KillKind.weapon), detail, richCatalog), 'Headhunter');
      expect(killLabel(const Kill(ms: 7, killer: 2, victim: 0, item: 7, kind: KillKind.weapon), detail, richCatalog), 'Tour De Force');
      expect(killLabel(const Kill(ms: 8, killer: 3, victim: 0, item: 8, kind: KillKind.weapon), detail, richCatalog), 'Overdrive');
      // Unknown fallbacks
      expect(killLabel(const Kill(ms: 9, killer: 0, victim: 2, item: 1, kind: KillKind.weapon), detail, richCatalog), 'Weapon');
      expect(killLabel(const Kill(ms: 10, killer: 0, victim: 2, item: 9, kind: KillKind.ability), detail, richCatalog), 'Ability');
      expect(killLabel(const Kill(ms: 11, killer: 0, victim: 2, kind: KillKind.ability), detail, richCatalog), 'Ability');
      expect(killLabel(const Kill(ms: 12, killer: 0, victim: 2, kind: KillKind.bomb), detail, richCatalog), 'Spike');
      expect(killLabel(const Kill(ms: 13, killer: 0, victim: 2, kind: KillKind.melee), detail, richCatalog), 'Melee');
      expect(killLabel(const Kill(ms: 14, killer: 0, victim: 2, kind: KillKind.fall), detail, richCatalog), 'Fall');
      expect(killLabel(const Kill(ms: 15, killer: 0, victim: 2, kind: KillKind.other), detail, richCatalog), 'Other');
      // Null catalog
      expect(killLabel(const Kill(ms: 16, killer: 0, victim: 2, item: 0, kind: KillKind.weapon), detail, null), 'Weapon');
      expect(killLabel(const Kill(ms: 17, killer: 0, victim: 2, item: 5, kind: KillKind.ability), detail, null), 'Ability');
      expect(killLabel(const Kill(ms: 18, killer: 2, victim: 0, item: 6, kind: KillKind.weapon), detail, null), 'Ability');
      expect(killLabel(const Kill(ms: 19, killer: 0, victim: 2, kind: KillKind.bomb), detail, null), 'Spike');
    });
  });

  group('surrendered rounds', () {
    test('ignores RoundEnd.surrendered rounds across duels, side split, and weapons', () {
      final vandal = catalog.weapons.values.singleWhere((w) => w.name == 'Vandal');
      final odin = catalog.weapons.values.singleWhere((w) => w.name == 'Odin');
      final detail = MatchDetail(
        matchId: 'surr',
        mapId: '/Game/Maps/Ascent/Ascent',
        queueId: 'unrated',
        start: DateTime.utc(2026, 12, 2),
        durationMs: 60000,
        completionState: 'Surrendered',
        players: [_stubPlayer('me', 'Red'), _stubPlayer('enemy', 'Blue')],
        teams: const [
          TeamResult(teamId: 'Red', won: true, roundsWon: 2, numPoints: 2),
          TeamResult(teamId: 'Blue', won: false, roundsWon: 0, numPoints: 0),
        ],
        items: [vandal.id.value, odin.id.value],
        rounds: const [
          Round(
            number: 0,
            winningTeam: 'Red',
            winningSide: Side.attacker,
            end: RoundEnd.elimination,
            kills: [Kill(ms: 1000, killer: 0, victim: 1, item: 0, kind: KillKind.weapon)],
            stats: [
              RoundStat(player: 0, damage: 150, headshots: 1, bodyshots: 1, legshots: 0, score: 250, loadout: 800, spent: 800),
            ],
          ),
          Round(
            number: 1,
            winningTeam: 'Red',
            winningSide: Side.defender,
            end: RoundEnd.surrendered,
            kills: [
              Kill(ms: 100, killer: 1, victim: 0, item: 1, kind: KillKind.weapon),
              Kill(ms: 200, killer: 0, victim: 1, item: 1, kind: KillKind.weapon),
            ],
            stats: [
              RoundStat(player: 0, damage: 999, headshots: 0, bodyshots: 10, legshots: 0, score: 999, loadout: 0, spent: 0),
            ],
          ),
        ],
      );

      final perf = performanceStatsOf(detail, 0, catalog);
      expect(perf.duels, hasLength(1));
      expect(perf.duels.single.kills, 1);
      expect(perf.duels.single.deaths, 0);

      expect(perf.sides.attack.rounds, 1);
      expect(perf.sides.attack.roundsWon, 1);
      expect(perf.sides.attack.kills, 1);
      expect(perf.sides.attack.deaths, 0);
      expect(perf.sides.attack.acs, 250.0);
      expect(perf.sides.attack.adr, 150.0);
      expect(perf.sides.attack.hsPct, 50.0);
      expect(perf.sides.attack.firstKills, 1);
      expect(perf.sides.attack.firstDeaths, 0);
      expect(perf.sides.defence, SidePerformance.empty);

      expect(perf.weapons.map((w) => (w.name, w.kills)).toList(), [('Vandal', 1)]);
    });
  });
}
