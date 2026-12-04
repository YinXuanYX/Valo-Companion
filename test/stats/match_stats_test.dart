import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/stats/match_detail.dart';
import 'package:valo_companion/stats/match_stats.dart';
import 'package:valo_companion/stats/model.dart';

Map<String, dynamic> _loadFixture(String name) =>
    jsonDecode(File('test/fixtures/riot/$name').readAsStringSync()) as Map<String, dynamic>;

({double acs, double adr, double? hsPct, int fk, int k, int d, int a}) _computeExpectedFromRaw(
  Map<String, dynamic> raw,
  String puuid,
) {
  final players = (raw['players'] as List).cast<Map<String, dynamic>>();
  final player = players.singleWhere((p) => p['subject'] == puuid);
  final pStats = player['stats'] as Map<String, dynamic>;
  final score = (pStats['score'] as num).toInt();
  final roundsPlayed = (pStats['roundsPlayed'] as num).toInt();
  final k = (pStats['kills'] as num).toInt();
  final d = (pStats['deaths'] as num).toInt();
  final a = (pStats['assists'] as num).toInt();

  var damage = 0, head = 0, body = 0, leg = 0, fk = 0;
  for (final r in (raw['roundResults'] as List).cast<Map<String, dynamic>>()) {
    if (r['roundResultCode'] == 'Surrendered') continue;
    final roundKills = <Map<String, dynamic>>[];
    for (final ps in (r['playerStats'] as List).cast<Map<String, dynamic>>()) {
      for (final kill in (ps['kills'] as List? ?? const []).cast<Map<String, dynamic>>()) {
        roundKills.add(kill);
      }
      if (ps['subject'] == puuid) {
        for (final dmg in (ps['damage'] as List? ?? const []).cast<Map<String, dynamic>>()) {
          damage += (dmg['damage'] as num).toInt();
          head += (dmg['headshots'] as num).toInt();
          body += (dmg['bodyshots'] as num).toInt();
          leg += (dmg['legshots'] as num).toInt();
        }
      }
    }
    if (roundKills.isNotEmpty) {
      roundKills.sort((x, y) => (x['roundTime'] as num).compareTo(y['roundTime'] as num));
      if (roundKills.first['killer'] == puuid) fk++;
    }
  }

  final hits = head + body + leg;
  return (
    acs: roundsPlayed == 0 ? 0.0 : score / roundsPlayed,
    adr: roundsPlayed == 0 ? 0.0 : damage / roundsPlayed,
    hsPct: hits == 0 ? null : (head / hits) * 100.0,
    fk: fk,
    k: k,
    d: d,
    a: a,
  );
}

DetailPlayer _stubPlayer(String id, String partyId) => DetailPlayer(
      puuid: id,
      gameName: '',
      tagLine: '',
      teamId: 'Red',
      partyId: partyId,
      agentId: 'jett',
      tier: 12,
      score: 100,
      roundsPlayed: 1,
      kills: 1,
      deaths: 0,
      assists: 0,
    );

void main() {
  group('playerStatsOf', () {
    test('matches raw regulation fixture for puuid-1 and another player', () {
      final raw = _loadFixture('match_details_regulation.json');
      final detail = parseMatchDetail(raw)!;
      final stats = playerStatsOf(detail);
      expect(stats, hasLength(detail.players.length));

      final otherPuuid = detail.players.firstWhere((p) => p.puuid != 'puuid-1').puuid;
      for (final puuid in ['puuid-1', otherPuuid]) {
        final expected = _computeExpectedFromRaw(raw, puuid);
        final actual = stats[detail.indexOf(puuid)!];
        expect(actual.kills, expected.k, reason: puuid);
        expect(actual.deaths, expected.d, reason: puuid);
        expect(actual.assists, expected.a, reason: puuid);
        expect(actual.acs, closeTo(expected.acs, 1e-9), reason: puuid);
        expect(actual.adr, closeTo(expected.adr, 1e-9), reason: puuid);
        if (expected.hsPct == null) {
          expect(actual.hsPct, isNull, reason: puuid);
        } else {
          expect(actual.hsPct, closeTo(expected.hsPct!, 1e-9), reason: puuid);
        }
        expect(actual.firstKills, expected.fk, reason: puuid);
      }
    });

    test('skips RoundEnd.surrendered rounds for ADR, HS%, and FK', () {
      final detail = MatchDetail(
        matchId: 'surr',
        mapId: '/Game/Maps/Ascent/Ascent',
        queueId: 'unrated',
        start: DateTime.utc(2026, 12, 2),
        durationMs: 60000,
        completionState: 'Surrendered',
        players: [_stubPlayer('p1', ''), _stubPlayer('p2', '')],
        teams: const [
          TeamResult(teamId: 'Red', won: true, roundsWon: 2, numPoints: 1),
          TeamResult(teamId: 'Blue', won: false, roundsWon: 0, numPoints: 0),
        ],
        items: const [],
        rounds: const [
          Round(
            number: 0,
            winningTeam: 'Red',
            winningSide: Side.attacker,
            end: RoundEnd.elimination,
            kills: [Kill(ms: 1000, killer: 0, victim: 1, kind: KillKind.weapon)],
            stats: [
              RoundStat(player: 0, damage: 150, headshots: 1, bodyshots: 1, legshots: 0, score: 200, loadout: 800, spent: 800),
            ],
          ),
          Round(
            number: 1,
            winningTeam: 'Red',
            winningSide: Side.attacker,
            end: RoundEnd.surrendered,
            kills: [Kill(ms: 500, killer: 1, victim: 0, kind: KillKind.weapon)],
            stats: [
              RoundStat(player: 0, damage: 999, headshots: 0, bodyshots: 10, legshots: 0, score: 0, loadout: 0, spent: 0),
            ],
          ),
        ],
      );

      final stats = playerStatsOf(detail);
      expect(stats[0].adr, 150.0);
      expect(stats[0].hsPct, 50.0);
      expect(stats[0].firstKills, 1);
      expect(stats[1].firstKills, 0);
      expect(stats[1].hsPct, isNull);
    });

    test('returns null hsPct when a player has no hits (Deathmatch)', () {
      final detail = parseMatchDetail(_loadFixture('match_details_deathmatch.json'))!;
      final stats = playerStatsOf(detail);
      expect(stats.map((s) => s.hsPct), everyElement(isNull));
      expect(stats.map((s) => s.adr), everyElement(0.0));
    });
  });

  group('sideScoreOf', () {
    for (final fixture in [
      'match_details_regulation.json',
      'match_details_overtime.json',
      'match_details_sudden_death.json',
    ]) {
      test('adds up to the final score on $fixture', () {
        final raw = _loadFixture(fixture);
        final detail = parseMatchDetail(raw)!;
        final me = detail.players[detail.indexOf('puuid-1')!];
        final myTeam = detail.teams.singleWhere((t) => t.teamId == me.teamId);
        final enemyTeam = detail.teams.singleWhere((t) => t.teamId != me.teamId);

        final sides = sideScoreOf(detail, myTeam.teamId);
        expect(sides.totalWon, myTeam.roundsWon);
        expect(sides.totalLost, enemyTeam.roundsWon);
        expect(sides.atkWon + sides.atkLost + sides.defWon + sides.defLost, detail.rounds.length);
      });
    }

    test('skips surrendered rounds on surrender fixture', () {
      final detail = parseMatchDetail(_loadFixture('match_details_surrender.json'))!;
      final me = detail.players[detail.indexOf('puuid-1')!];
      final sides = sideScoreOf(detail, me.teamId);
      final playedRounds = detail.rounds.where((r) => r.end != RoundEnd.surrendered).length;
      expect(sides.atkWon + sides.atkLost + sides.defWon + sides.defLost, playedRounds);
      expect(sides.totalWon, 5);
      expect(sides.totalLost, 1);
    });
  });

  group('partyColors', () {
    test('groups party members in regulation fixture', () {
      final detail = parseMatchDetail(_loadFixture('match_details_regulation.json'))!;
      final colors = partyColors(detail.players);
      expect(colors.keys.toSet(), {'party-a', 'party-b'});
      expect(colors['party-a'], isNot(colors['party-b']));
    });

    test('omits solo players and reuses colours after 4 parties', () {
      final players = [
        _stubPlayer('p1', 'g1'),
        _stubPlayer('p2', 'g1'),
        _stubPlayer('p3', 'solo-1'),
        _stubPlayer('p4', 'g2'),
        _stubPlayer('p5', 'g2'),
        _stubPlayer('p6', 'g3'),
        _stubPlayer('p7', 'g3'),
        _stubPlayer('p8', 'g4'),
        _stubPlayer('p9', 'g4'),
        _stubPlayer('p10', 'g5'),
        _stubPlayer('p11', 'g5'),
        _stubPlayer('p12', ''),
      ];
      final colors = partyColors(players);
      expect(colors, {'g1': 0, 'g2': 1, 'g3': 2, 'g4': 3, 'g5': 0});
      expect(colors.containsKey('solo-1'), isFalse);
      expect(colors.containsKey(''), isFalse);
    });
  });

  group('placementOf', () {
    test('computes placement from numPoints in Deathmatch fixture', () {
      final raw = _loadFixture('match_details_deathmatch.json');
      final detail = parseMatchDetail(raw)!;
      final teams = (raw['teams'] as List).cast<Map<String, dynamic>>();
      final p1TeamId = (raw['players'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((p) => p['subject'] == 'puuid-1')['teamId'];
      final p1Points = (teams.singleWhere((t) => t['teamId'] == p1TeamId)['numPoints'] as num).toInt();
      final expectedRank = 1 + teams.where((t) => (t['numPoints'] as num).toInt() > p1Points).length;

      final placement = placementOf(detail, 'puuid-1');
      expect(placement, Placement(rank: expectedRank, total: teams.length));
    });

    test('returns null for two-team matches', () {
      final detail = parseMatchDetail(_loadFixture('match_details_regulation.json'))!;
      expect(placementOf(detail, 'puuid-1'), isNull);
    });
  });

  group('standingsOf', () {
    test('sorts Deathmatch players in placementOf order and breaks ties by score', () {
      final dm = parseMatchDetail(_loadFixture('match_details_deathmatch.json'))!;
      final standings = standingsOf(dm);
      expect(standings, hasLength(dm.players.length));
      for (var i = 0; i < standings.length; i++) {
        expect(standings[i].rank, placementOf(dm, standings[i].player.puuid)!.rank);
        if (i > 0) {
          expect(standings[i].rank, greaterThanOrEqualTo(standings[i - 1].rank));
        }
      }
      // p3 (37 pts, score 11268) outranks p7 (36 pts, score 11507) because placement uses numPoints.
      expect(standings[0].player.puuid, 'p6');
      expect(standings[1].player.puuid, 'p3');
      expect(standings[2].player.puuid, 'p7');
    });
  });

  group('outcomeForTeam', () {
    test('identifies win, loss, and draw', () {
      final reg = parseMatchDetail(_loadFixture('match_details_regulation.json'))!;
      expect(outcomeForTeam(reg, 'Red'), MatchOutcome.win);
      expect(outcomeForTeam(reg, 'Blue'), MatchOutcome.loss);

      final draw = parseMatchDetail(_loadFixture('match_details_draw_synthetic.json'))!;
      expect(outcomeForTeam(draw, 'Red'), MatchOutcome.draw);
      expect(outcomeForTeam(draw, 'Blue'), MatchOutcome.draw);
    });
  });
}
