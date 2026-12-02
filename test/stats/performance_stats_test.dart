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

DetailPlayer _stubPlayer(String id, String teamId) => DetailPlayer(
      puuid: id,
      gameName: '',
      tagLine: '',
      teamId: teamId,
      partyId: '',
      agentId: 'agent-$id',
      tier: 12,
      score: 0,
      roundsPlayed: 0,
      kills: 0,
      deaths: 0,
      assists: 0,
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
