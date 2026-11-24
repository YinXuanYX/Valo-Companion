import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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
      expect(line.won, isTrue);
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
      final restored = MatchLine.fromJson(json);
      expect(restored, equals(line));
    });
  });

  group('StatsSummary', () {
    test('computes derived stats correctly', () {
      final line = parseMatch(fixtureJson, 'p1')!;
      final summary = StatsSummary.of([line]);

      expect(summary.matches, 1);
      expect(summary.wins, 1);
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

    test('is zero-safe on empty input and never produces NaN', () {
      final empty = StatsSummary.of(const []);
      expect(empty.matches, 0);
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
        won: true,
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
      final line2 = MatchLine.fromJson({...line1.toJson(), 'matchId': 'm2', 'agentId': 'omen', 'won': false});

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
}
