import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/stats/match_detail.dart';
import 'package:valo_companion/stats/model.dart';

void main() {
  final fixtureJson = jsonDecode(File('test/fixtures/riot/match_details.json').readAsStringSync()) as Map<String, dynamic>;

  group('parseMatch', () {
    test('asserts all MatchLine fields for the signed-in player', () {
      final line = parseMatch(fixtureJson, 'p1');
      expect(line, isNotNull);
      expect(line!.matchId, 'match-1');
      expect(line.queueId, 'competitive');
      expect(line.seasonId, 'd816f426-48ea-f052-117f-9697a155b319');
      expect(line.mapId, '/Game/Maps/Ascent/Ascent');
      expect(line.agentId, 'add6443a-41bd-e414-f6ad-e58d267f4e95');
      expect(line.outcome, MatchOutcome.win);
      expect(line.roundsPlayed, 3);
      expect(line.roundsWon, 2);
      expect(line.roundsLost, 1);
      expect(line.kills, 3);
      expect(line.deaths, 2);
      expect(line.assists, 1);
      expect(line.score, 750);
      expect(line.damage, 390);
      expect(line.headshots, 3);
      expect(line.bodyshots, 8);
      expect(line.legshots, 2);
      expect(line.firstKills, 1); // Round 2: kill at roundTime 8000
      expect(line.firstDeaths, 1); // Round 3: victim at roundTime 9000
      expect(line.kastRounds, 3); // R1: kills/survived, R2: traded death, R3: assisted
      expect(line.plants, 1);
      expect(line.defuses, 1);
    });

    test('returns null when player is absent or roundsPlayed is 0', () {
      expect(parseMatch(fixtureJson, 'non-existent-player'), isNull);

      final zeroRoundsJson = {
        'matchInfo': {'matchId': 'm-0'},
        'players': [
          {
            'subject': 'p1',
            'characterId': 'jett',
            'stats': {'roundsPlayed': 0},
          }
        ],
      };
      expect(parseMatch(zeroRoundsJson, 'p1'), isNull);
    });

    test('serializes and deserializes cleanly through toJson/fromJson', () {
      final line = parseMatch(fixtureJson, 'p1')!;
      final json = line.toJson();
      expect(json['outcome'], 'win');
      expect(json.containsKey('won'), isFalse);
      final restored = MatchLine.fromJson(json);
      expect(restored, equals(line));
      expect(restored.hashCode, equals(line.hashCode));
    });

    Map<String, dynamic> buildMatchDetails({
      required String matchId,
      required int playerRoundsPlayed,
      required List<Map<String, dynamic>> teams,
      String playerTeamId = 'Blue',
    }) =>
        {
          'matchInfo': {
            'matchId': matchId,
            'mapId': '/Game/Maps/Ascent/Ascent',
            'gameStartMillis': 1732410000000,
            'queueID': 'competitive',
            'seasonId': 'd816f426-48ea-f052-117f-9697a155b319',
          },
          'players': [
            {
              'subject': 'p1',
              'teamId': playerTeamId,
              'characterId': 'add6443a-41bd-e414-f6ad-e58d267f4e95',
              'stats': {
                'score': 4200,
                'roundsPlayed': playerRoundsPlayed,
                'kills': 18,
                'deaths': 16,
                'assists': 4,
              },
            },
          ],
          'teams': teams,
          'roundResults': <Map<String, dynamic>>[],
        };

    test('(a) 13-13 draw where both teams have won:false is recorded as draw 13-13', () {
      final details = buildMatchDetails(
        matchId: 'draw-13-13',
        playerRoundsPlayed: 26,
        teams: [
          {'teamId': 'Blue', 'won': false, 'roundsWon': 13, 'roundsPlayed': 26},
          {'teamId': 'Red', 'won': false, 'roundsWon': 13, 'roundsPlayed': 26},
        ],
      );

      final line = parseMatch(details, 'p1')!;
      expect(line.outcome, MatchOutcome.draw);
      expect(line.roundsWon, 13);
      expect(line.roundsLost, 13);
      expect(line.toJson()['outcome'], 'draw');
    });

    test('(b) 14-14 overtime draw where both teams have won:false is recorded as draw 14-14', () {
      final details = buildMatchDetails(
        matchId: 'draw-14-14',
        playerRoundsPlayed: 28,
        teams: [
          {'teamId': 'Blue', 'won': false, 'roundsWon': 14, 'roundsPlayed': 28},
          {'teamId': 'Red', 'won': false, 'roundsWon': 14, 'roundsPlayed': 28},
        ],
      );

      final line = parseMatch(details, 'p1')!;
      expect(line.outcome, MatchOutcome.draw);
      expect(line.roundsWon, 14);
      expect(line.roundsLost, 14);
      expect(line.toJson()['outcome'], 'draw');
    });

    test('(c) 15-13 overtime win is recorded as win 15-13', () {
      final details = buildMatchDetails(
        matchId: 'win-15-13',
        playerRoundsPlayed: 28,
        teams: [
          {'teamId': 'Blue', 'won': true, 'roundsWon': 15, 'roundsPlayed': 28},
          {'teamId': 'Red', 'won': false, 'roundsWon': 13, 'roundsPlayed': 28},
        ],
      );

      final line = parseMatch(details, 'p1')!;
      expect(line.outcome, MatchOutcome.win);
      expect(line.roundsWon, 15);
      expect(line.roundsLost, 13);
      expect(line.toJson()['outcome'], 'win');
    });

    test('(d) player who missed rounds (22 of 24) in an 11-13 loss gets roundsLost 13', () {
      final details = buildMatchDetails(
        matchId: 'missed-rounds-11-13',
        playerRoundsPlayed: 22,
        teams: [
          {'teamId': 'Blue', 'won': false, 'roundsWon': 11, 'roundsPlayed': 24},
          {'teamId': 'Red', 'won': true, 'roundsWon': 13, 'roundsPlayed': 24},
        ],
      );

      final line = parseMatch(details, 'p1')!;
      expect(line.outcome, MatchOutcome.loss);
      expect(line.roundsWon, 11);
      expect(line.roundsLost, 13);
      expect(line.toJson()['outcome'], 'loss');
    });

    test('(e) v0.3.2 JSON lines without outcome infer draw from equal rounds and win from won:true', () {
      final base = parseMatch(fixtureJson, 'p1')!.toJson()..remove('outcome');
      final drawJson = {...base, 'matchId': 'legacy-draw', 'won': false, 'roundsWon': 13, 'roundsLost': 13};
      final winJson = {...base, 'matchId': 'legacy-win', 'won': true, 'roundsWon': 13, 'roundsLost': 7};
      final lossJson = {...base, 'matchId': 'legacy-loss', 'won': false, 'roundsWon': 11, 'roundsLost': 13};

      final drawLine = MatchLine.fromJson(drawJson);
      expect(drawLine.outcome, MatchOutcome.draw);
      expect(drawLine.roundsWon, 13);
      expect(drawLine.roundsLost, 13);
      expect(drawLine.toJson()['outcome'], 'draw');

      final winLine = MatchLine.fromJson(winJson);
      expect(winLine.outcome, MatchOutcome.win);
      expect(winLine.toJson()['outcome'], 'win');

      final lossLine = MatchLine.fromJson(lossJson);
      expect(lossLine.outcome, MatchOutcome.loss);
      expect(lossLine.toJson()['outcome'], 'loss');
    });

    test('non-two-team match (Deathmatch) keeps roundsPlayed - roundsWon formula for roundsLost', () {
      final details = buildMatchDetails(
        matchId: 'dm-1',
        playerRoundsPlayed: 1,
        playerTeamId: 'p1',
        teams: [
          {'teamId': 'p1', 'won': false, 'roundsWon': 0, 'roundsPlayed': 1},
          {'teamId': 'p2', 'won': true, 'roundsWon': 1, 'roundsPlayed': 1},
          {'teamId': 'p3', 'won': false, 'roundsWon': 0, 'roundsPlayed': 1},
        ],
      );

      final line = parseMatch(details, 'p1')!;
      expect(line.outcome, MatchOutcome.loss);
      expect(line.roundsWon, 0);
      expect(line.roundsLost, 1);
    });

    test('equality and hashCode distinguish outcome', () {
      final win = parseMatch(fixtureJson, 'p1')!;
      final draw = MatchLine.fromJson({...win.toJson(), 'outcome': 'draw'});
      expect(draw, isNot(equals(win)));
      expect(draw.hashCode, isNot(equals(win.hashCode)));
    });

    test('older JSON lines without detail fields load with defaults', () {
      final legacy = parseMatch(fixtureJson, 'p1')!.toJson()
        ..remove('mvp')
        ..remove('lobbyAvgTier')
        ..remove('durationMs')
        ..remove('placement')
        ..remove('detail');
      final line = MatchLine.fromJson(legacy);
      expect(line.mvp, MvpKind.none);
      expect(line.lobbyAvgTier, isNull);
      expect(line.durationMs, isNull);
      expect(line.placement, isNull);
      expect(line.detail, DetailState.none);
    });

    test('withDetail enriches MatchLine from real-shaped fixtures and round-trips through JSON', () {
      Map<String, dynamic> load(String name) =>
          jsonDecode(File('test/fixtures/riot/$name').readAsStringSync()) as Map<String, dynamic>;

      final regRaw = load('match_details_regulation.json');
      final regDetail = parseMatchDetail(regRaw)!;
      final regLine = parseMatch(regRaw, 'puuid-1')!.withDetail(regDetail, 'puuid-1');
      expect(regLine.mvp, MvpKind.none);
      expect(regLine.lobbyAvgTier, 12);
      // The card shows your own tier, not the lobby average.
      expect(regLine.myTier, regDetail.players[regDetail.indexOf('puuid-1')!].tier);
      expect(regLine.myTier, isNot(regLine.lobbyAvgTier));
      expect(MatchLine.fromJson(regLine.toJson()).myTier, regLine.myTier);
      expect(regLine.durationMs, 2419270);
      expect(regLine.placement, isNull);
      expect(regLine.detail, DetailState.saved);
      final regRestored = MatchLine.fromJson(regLine.toJson());
      expect(regRestored, equals(regLine));
      expect(regRestored.hashCode, equals(regLine.hashCode));

      final otRaw = load('match_details_overtime.json');
      final otLine = parseMatch(otRaw, 'puuid-1')!.withDetail(parseMatchDetail(otRaw)!, 'puuid-1');
      expect(otLine.mvp, MvpKind.match);
      expect(otLine.lobbyAvgTier, 15);
      expect(otLine.placement, isNull);

      final dmRaw = load('match_details_deathmatch.json');
      final dmDetail = parseMatchDetail(dmRaw)!;
      final dmLine = parseMatch(dmRaw, 'puuid-1')!.withDetail(dmDetail, 'puuid-1');
      expect(dmLine.placement, 8);
      expect(dmLine.mvp, MvpKind.none);
      expect(dmLine.lobbyAvgTier, isNull);
      expect(dmLine.detail, DetailState.saved);

      final dmWinner = parseMatch(dmRaw, 'p6')!.withDetail(dmDetail, 'p6');
      expect(dmWinner.placement, 1);
      expect(dmWinner.mvp, MvpKind.match);

      expect(regLine.withDetailState(DetailState.gone).detail, DetailState.gone);
    });
  });

  group('StatsSummary', () {
    test('computes derived stats correctly', () {
      final line = parseMatch(fixtureJson, 'p1')!;
      final summary = StatsSummary.of([line]);

      expect(summary.matches, 1);
      expect(summary.wins, 1);
      expect(summary.losses, 0);
      expect(summary.draws, 0);
      expect(summary.roundsPlayed, 3);
      expect(summary.roundsWon, 2);
      expect(summary.roundsLost, 1);
      expect(summary.totalHits, 13);
      expect(summary.hsPct, closeTo((3 / 13) * 100, 0.001));
      expect(summary.kd, closeTo(3 / 2, 0.001));
      expect(summary.kda, closeTo((3 + 1) / 2, 0.001));
      expect(summary.adr, closeTo(390 / 3, 0.001));
      expect(summary.acs, closeTo(750 / 3, 0.001));
      expect(summary.winPct, 100.0);
      expect(summary.kastPct, 100.0);
      expect(summary.fkPerRound, closeTo(1 / 3, 0.001));
      expect(summary.fdPerRound, closeTo(1 / 3, 0.001));
    });

    test('counts wins, losses, and draws and keeps winPct as wins / matches * 100', () {
      final win = parseMatch(fixtureJson, 'p1')!;
      final loss = MatchLine.fromJson({...win.toJson(), 'matchId': 'm-loss', 'outcome': 'loss'});
      final draw = MatchLine.fromJson({...win.toJson(), 'matchId': 'm-draw', 'outcome': 'draw'});
      final summary = StatsSummary.of([win, loss, draw]);

      expect(summary.matches, 3);
      expect(summary.wins, 1);
      expect(summary.losses, 1);
      expect(summary.draws, 1);
      expect(summary.winPct, closeTo(100 / 3, 0.001));
    });

    test('is zero-safe on empty input and never produces NaN', () {
      final empty = StatsSummary.of(const []);
      expect(empty.matches, 0);
      expect(empty.wins, 0);
      expect(empty.losses, 0);
      expect(empty.draws, 0);
      expect(empty.hsPct, 0.0);
      expect(empty.kd, 0.0);
      expect(empty.kda, 0.0);
      expect(empty.adr, 0.0);
      expect(empty.acs, 0.0);
      expect(empty.winPct, 0.0);
      expect(empty.kastPct, 0.0);
      expect(empty.fkPerRound, 0.0);
      expect(empty.fdPerRound, 0.0);
      expect(empty.hsPct.isNaN, isFalse);
      expect(empty.kd.isNaN, isFalse);
    });
  });

  group('radarAxes', () {
    test('defines 6 axes in exact order with clamping', () {
      expect(radarAxes.map((a) => a.label), ['AIM', 'DAMAGE', 'FIGHTING', 'IMPACT', 'ENTRY', 'CONSISTENCY']);

      // Low clamp check
      final lowSummary = StatsSummary.of(const []);
      for (final axis in radarAxes) {
        expect(axis.normalize(lowSummary), 0.0, reason: '${axis.label} should clamp to 0.0');
      }

      // High clamp check
      final lineHigh = MatchLine(
        matchId: 'high',
        start: DateTime.utc(2026, 11, 24),
        queueId: 'competitive',
        seasonId: 'act',
        mapId: 'map',
        agentId: 'jett',
        outcome: MatchOutcome.win,
        roundsPlayed: 10,
        roundsWon: 10,
        roundsLost: 0,
        kills: 50,
        deaths: 2,
        assists: 10,
        score: 5000,
        damage: 3000,
        headshots: 50,
        bodyshots: 0,
        legshots: 0,
        firstKills: 8,
        firstDeaths: 0,
        kastRounds: 10,
        plants: 2,
        defuses: 2,
      );
      final highSummary = StatsSummary.of([lineHigh]);
      for (final axis in radarAxes) {
        expect(axis.normalize(highSummary), 1.0, reason: '${axis.label} should clamp to 1.0');
      }
    });
  });

  group('groupBy', () {
    test('groups lines by agentId and mapId', () {
      final line1 = parseMatch(fixtureJson, 'p1')!;
      final line2 = MatchLine.fromJson({...line1.toJson(), 'matchId': 'm2', 'agentId': 'omen', 'outcome': 'loss'});

      final byAgent = groupBy([line1, line2], (l) => l.agentId);
      expect(byAgent.keys, unorderedEquals(['add6443a-41bd-e414-f6ad-e58d267f4e95', 'omen']));
      expect(byAgent['add6443a-41bd-e414-f6ad-e58d267f4e95']!.matches, 1);
      expect(byAgent['omen']!.wins, 0);

      final byMap = groupBy([line1, line2], (l) => l.mapId);
      expect(byMap.keys, ['/Game/Maps/Ascent/Ascent']);
      expect(byMap['/Game/Maps/Ascent/Ascent']!.matches, 2);
      expect(byMap['/Game/Maps/Ascent/Ascent']!.wins, 1);
    });
  });

  group('DeathmatchSummary', () {
    test('aggregates placements from non-null lines alongside K/D and kills per match', () {
      final base = parseMatch(fixtureJson, 'p1')!.toJson();
      MatchLine dmLine(String id, {required int? placement, required int kills, required int deaths}) =>
          MatchLine.fromJson({
            ...base,
            'matchId': id,
            'queueId': 'deathmatch',
            'placement': placement,
            'kills': kills,
            'deaths': deaths,
            'assists': 1,
            'damage': 0,
            'headshots': 0,
            'bodyshots': 0,
            'legshots': 0,
          });

      final summary = DeathmatchSummary.of([
        dmLine('dm1', placement: 2, kills: 28, deaths: 20),
        dmLine('dm2', placement: 5, kills: 32, deaths: 20),
        dmLine('dm3', placement: 1, kills: 40, deaths: 10),
        dmLine('dm4', placement: null, kills: 20, deaths: 10),
      ]);

      expect(summary.matches, 4);
      expect(summary.placedMatches, 3);
      expect(summary.avgPlacement, closeTo((2 + 5 + 1) / 3, 1e-6));
      expect(summary.bestPlacement, 1);
      expect(summary.top3, 2);
      expect(summary.kd, closeTo(120 / 60, 1e-6));
      expect(summary.killsPerMatch, closeTo(120 / 4, 1e-6));
    });

    test('handles empty input and lines without placements', () {
      final empty = DeathmatchSummary.of(const []);
      expect(empty.matches, 0);
      expect(empty.placedMatches, 0);
      expect(empty.avgPlacement, isNull);
      expect(empty.bestPlacement, isNull);
      expect(empty.top3, 0);
      expect(empty.kd, 0);
      expect(empty.killsPerMatch, 0);

      final unplaced = MatchLine.fromJson({
        ...parseMatch(fixtureJson, 'p1')!.toJson(),
        'queueId': 'deathmatch',
        'placement': null,
        'kills': 18,
        'deaths': 12,
      });
      final summary = DeathmatchSummary.of([unplaced]);
      expect(summary.matches, 1);
      expect(summary.placedMatches, 0);
      expect(summary.avgPlacement, isNull);
      expect(summary.bestPlacement, isNull);
      expect(summary.top3, 0);
      expect(summary.kd, closeTo(1.5, 1e-6));
      expect(summary.killsPerMatch, 18.0);
    });
  });
}
