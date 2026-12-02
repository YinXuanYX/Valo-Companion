import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/stats/match_detail.dart';
import 'package:valo_companion/stats/model.dart';

Map<String, dynamic> _loadFixture(String name) =>
    jsonDecode(File('test/fixtures/riot/$name').readAsStringSync()) as Map<String, dynamic>;

void main() {
  group('parseMatchDetail on fixtures', () {
    test('regulation: players, tiers, parties, MVPs, lobbyAvgTier, rounds, and economy', () {
      final raw = _loadFixture('match_details_regulation.json');
      final detail = parseMatchDetail(raw);
      expect(detail, isNotNull);
      detail!;

      expect(detail.matchId, 'match_details_regulation');
      expect(detail.queueId, 'competitive');
      expect(detail.completionState, 'Completed');
      expect(detail.isTwoTeam, isTrue);
      expect(detail.players, hasLength(10));
      expect(detail.indexOf('puuid-1'), 2);
      expect(detail.indexOf('missing'), isNull);

      expect(detail.players.map((p) => p.tier).toList(), [7, 13, 17, 12, 10, 14, 13, 10, 14, 11]);
      expect(detail.lobbyAvgTier, 12);
      expect(detail.players.map((p) => p.partyId).toList(), [
        'party-a',
        'party-a',
        'party-a',
        'party-b',
        'party-b',
        'party-b',
        'party-b',
        'party-b',
        'party-a',
        'party-a',
      ]);
      // Riot sends empty Riot IDs in match-details, so no player has one.
      expect(detail.players.map((p) => p.riotId), everyElement(isNull));

      // Player 8 is both Blue's team MVP and match MVP; match MVP wins.
      expect(detail.mvpOf(8), MvpKind.match);
      expect(detail.mvpOf(5), MvpKind.team);
      expect(detail.mvpOf(0), MvpKind.none);

      expect(detail.rounds, hasLength(24));
      expect(detail.phases, [
        ...List.filled(12, RoundPhase.firstHalf),
        ...List.filled(12, RoundPhase.secondHalf),
      ]);

      // Round ends, plants, defuses, and attacking team derivation.
      final r3 = detail.rounds[3];
      expect(r3.end, RoundEnd.elimination);
      expect(r3.winningSide, Side.attacker);
      expect(r3.attackingTeam, 'Red');
      expect(r3.plant, const Plant(ms: 25916, site: 'A', player: 3));
      expect(r3.defuse, isNull);

      final r4 = detail.rounds[4];
      expect(r4.end, RoundEnd.defuse);
      expect(r4.winningSide, Side.defender);
      expect(r4.attackingTeam, 'Red');
      expect(r4.plant, const Plant(ms: 92958, site: 'B', player: 5));
      expect(r4.defuse, const Defuse(ms: 106408, player: 9));

      final r8 = detail.rounds[8];
      expect(r8.end, RoundEnd.detonate);
      expect(r8.plant, const Plant(ms: 60563, site: 'A', player: 3));

      final r15 = detail.rounds[15];
      expect(r15.end, RoundEnd.timer);
      expect(r15.attackingTeam, 'Blue');

      // Sorted kills with pooled lower-cased weapon UUIDs, ability names as-is, and null item for bomb.
      for (final round in detail.rounds) {
        for (var i = 1; i < round.kills.length; i++) {
          expect(round.kills[i].ms, greaterThanOrEqualTo(round.kills[i - 1].ms));
        }
      }
      expect(detail.items, contains('Ultimate'));
      expect(detail.items.every((item) => item == 'Ultimate' || item == item.toLowerCase()), isTrue);
      expect(r8.kills.last.kind, KillKind.bomb);
      expect(r8.kills.last.item, isNull);
      expect(
        detail.rounds.expand((r) => r.kills).where((k) => k.kind == KillKind.ability).map((k) => detail.items[k.item!]),
        contains('Ultimate'),
      );

      // Per-round economy on round 0.
      final p0Stat = detail.rounds[0].stats.firstWhere((s) => s.player == 0);
      expect(p0Stat.loadout, 800);
      expect(p0Stat.spent, 800);
      expect(detail.items[p0Stat.weapon!], '1baa85b4-4c70-1284-64bb-6481dfc3bb4e');

      final p1Stat = detail.rounds[0].stats.firstWhere((s) => s.player == 1);
      expect(p1Stat.damage, 175);
      expect(p1Stat.headshots, 2);
      expect(p1Stat.bodyshots, 0);
      expect(p1Stat.legshots, 1);
      expect(p1Stat.score, 351);
      expect(p1Stat.loadout, 900);
      expect(p1Stat.spent, 800);
      expect(detail.items[p1Stat.weapon!], '29a0cfab-485b-f5d5-779a-b59f85e204a8');
    });

    test('overtime: 28 rounds with 12/12/4 phases and alternating attackers in OT', () {
      final detail = parseMatchDetail(_loadFixture('match_details_overtime.json'))!;
      expect(detail.rounds, hasLength(28));
      expect(detail.phases, [
        ...List.filled(12, RoundPhase.firstHalf),
        ...List.filled(12, RoundPhase.secondHalf),
        ...List.filled(4, RoundPhase.overtime),
      ]);
      expect(
        [for (var i = 24; i < 28; i++) detail.rounds[i].attackingTeam],
        ['Red', 'Blue', 'Red', 'Blue'],
      );
      expect(detail.lobbyAvgTier, 15);
      expect(detail.mvpOf(1), MvpKind.match);
      expect(detail.mvpOf(3), MvpKind.team);
    });

    test('sudden death: 25 unrated rounds with 12/12/1 phases and null lobbyAvgTier', () {
      final detail = parseMatchDetail(_loadFixture('match_details_sudden_death.json'))!;
      expect(detail.queueId, 'unrated');
      expect(detail.lobbyAvgTier, isNull);
      expect(detail.rounds, hasLength(25));
      expect(detail.phases, [
        ...List.filled(12, RoundPhase.firstHalf),
        ...List.filled(12, RoundPhase.secondHalf),
        RoundPhase.overtime,
      ]);
      expect(detail.rounds[24].attackingTeam, 'Blue');
    });

    test('surrender: tags surrendered rounds and keeps played half', () {
      final detail = parseMatchDetail(_loadFixture('match_details_surrender.json'))!;
      expect(detail.completionState, 'Surrendered');
      expect(detail.rounds, hasLength(14));
      expect(detail.phases, [
        ...List.filled(6, RoundPhase.firstHalf),
        ...List.filled(8, RoundPhase.surrendered),
      ]);
      expect(detail.rounds[6].end, RoundEnd.surrendered);
    });

    test('deathmatch: isTwoTeam is false, 12 players, winner team won, all rounds firstHalf', () {
      final detail = parseMatchDetail(_loadFixture('match_details_deathmatch.json'))!;
      expect(detail.isTwoTeam, isFalse);
      expect(detail.players, hasLength(12));
      expect(detail.teams, hasLength(12));
      expect(detail.teams.where((t) => t.won), hasLength(1));
      expect(detail.teams.singleWhere((t) => t.won).numPoints, 40);
      expect(detail.rounds, hasLength(1));
      expect(detail.rounds[0].winningSide, isNull);
      expect(detail.rounds[0].attackingTeam, isNull);
      expect(detail.phases, [RoundPhase.firstHalf]);
      // Each solo team names its own player as MVP; only the match MVP counts.
      final kinds = [for (var i = 0; i < detail.players.length; i++) detail.mvpOf(i)];
      expect(kinds.where((k) => k == MvpKind.team), isEmpty);
      expect(kinds.where((k) => k == MvpKind.match), hasLength(1));
    });

    test('synthetic draw: both teams won=false with equal roundsWon and parseMatch returns draw', () {
      final raw = _loadFixture('match_details_draw_synthetic.json');
      final detail = parseMatchDetail(raw)!;
      expect(detail.teams, hasLength(2));
      expect(detail.teams.every((t) => !t.won), isTrue);
      expect(detail.teams[0].roundsWon, 13);
      expect(detail.teams[1].roundsWon, 13);
      expect(detail.rounds, hasLength(26));

      final line = parseMatch(raw, 'puuid-1')!;
      expect(line.outcome, MatchOutcome.draw);
      expect(line.roundsWon, 13);
      expect(line.roundsLost, 13);
      expect(line.roundsPlayed, 26);
    });

    test('all fixtures serialize round-trip cleanly and stay at most 20 KB', () {
      const fixtures = [
        'match_details_regulation.json',
        'match_details_overtime.json',
        'match_details_sudden_death.json',
        'match_details_surrender.json',
        'match_details_deathmatch.json',
        'match_details_draw_synthetic.json',
      ];

      for (final name in fixtures) {
        final raw = _loadFixture(name);
        final detail = parseMatchDetail(raw)!;
        expect(detail.indexOf('puuid-1'), isNotNull, reason: name);
        expect(parseMatch(raw, 'puuid-1'), isNotNull, reason: name);

        final json = detail.toJson();
        expect(json['v'], 1, reason: name);
        final encoded = jsonEncode(json);
        final bytes = utf8.encode(encoded).length;
        expect(bytes, lessThanOrEqualTo(20 * 1024), reason: '$name was $bytes bytes');

        final decoded = MatchDetail.fromJson(jsonDecode(encoded));
        expect(decoded, equals(detail), reason: name);
        expect(decoded.hashCode, equals(detail.hashCode), reason: name);
      }
    });
  });

  group('MatchDetail edge cases and versioning', () {
    test('parseMatchDetail returns null when players is empty or absent', () {
      expect(parseMatchDetail(<String, dynamic>{}), isNull);
      expect(parseMatchDetail({'players': <Map<String, dynamic>>[]}), isNull);
    });

    test('fromJson returns null on missing/unknown version or malformed payloads', () {
      expect(MatchDetail.fromJson(null), isNull);
      expect(MatchDetail.fromJson(<Object?>[]), isNull);
      expect(MatchDetail.fromJson({'v': 2}), isNull);
      expect(MatchDetail.fromJson({'v': '1'}), isNull);
      expect(MatchDetail.fromJson({'v': 1}), isNull);
      expect(
        MatchDetail.fromJson({
          'v': 1,
          'id': 'm',
          'map': 'map',
          'q': 'competitive',
          's': 'not-a-date',
          'd': 1000,
          'cs': 'Completed',
          'p': <Object?>[],
          't': <Object?>[],
          'i': <Object?>[],
          'r': <Object?>[],
        }),
        isNull,
      );

      final valid = parseMatchDetail(_loadFixture('match_details_surrender.json'))!.toJson();
      expect(MatchDetail.fromJson({...valid, 'v': 2}), isNull);
      expect(MatchDetail.fromJson({...valid}..remove('v')), isNull);
      expect(MatchDetail.fromJson({...valid, 'm': 999}), isNull);
    });

    test('prefers playerEconomies over playerStats.economy and skips unknown players', () {
      final detail = parseMatchDetail({
        'matchInfo': {
          'matchId': 'edge',
          'mapId': '/Game/Maps/Ascent/Ascent',
          'queueID': 'competitive',
          'gameStartMillis': 1732410000000,
          'gameLengthMillis': 60000,
          'completionState': 'Completed',
        },
        'players': [
          {
            'subject': 'p1',
            'gameName': 'One',
            'tagLine': '1',
            'teamId': 'Red',
            'partyId': 'a',
            'characterId': 'jett',
            'competitiveTier': 0,
            'stats': {'score': 100, 'roundsPlayed': 1, 'kills': 1, 'deaths': 0, 'assists': 0},
          },
          {
            'subject': 'p2',
            'gameName': 'Two',
            'tagLine': '2',
            'teamId': 'Blue',
            'partyId': 'b',
            'characterId': 'omen',
            'competitiveTier': 0,
            'stats': {'score': 50, 'roundsPlayed': 1, 'kills': 0, 'deaths': 1, 'assists': 0},
          },
        ],
        'teams': [
          {'teamId': 'Red', 'won': true, 'roundsWon': 1, 'numPoints': 1, 'mvp': 'ghost'},
          {'teamId': 'Blue', 'won': false, 'roundsWon': 0, 'numPoints': 0},
        ],
        'matchMvp': 'ghost',
        'roundResults': [
          {
            'roundNum': 0,
            'winningTeam': 'Red',
            'winningTeamRole': 'Attacker',
            'roundResultCode': 'UnknownCode',
            'bombPlanter': 'ghost',
            'playerEconomies': [
              {
                'subject': 'p1',
                'loadoutValue': 3900,
                'spent': 2900,
                'weapon': '9C82E19D-4575-0200-1A81-3EACF00CF872',
              },
              {
                'subject': 'ghost',
                'loadoutValue': 999,
                'spent': 999,
                'weapon': '',
              },
            ],
            'playerStats': [
              {
                'subject': 'p1',
                'score': 200,
                'economy': {'loadoutValue': 100, 'spent': 100, 'weapon': 'OLD'},
                'damage': [
                  {'receiver': 'p2', 'damage': 150, 'headshots': 1, 'bodyshots': 0, 'legshots': 0},
                ],
                'kills': [
                  {
                    'roundTime': 2000,
                    'killer': 'p1',
                    'victim': 'ghost',
                    'assistants': ['p2'],
                    'finishingDamage': {'damageType': 'Weapon', 'damageItem': ''},
                  },
                  {
                    'roundTime': 3000,
                    'killer': 'p1',
                    'victim': 'p2',
                    'assistants': ['ghost'],
                    'finishingDamage': {'damageType': 'Melee', 'damageItem': '2F59173C-4BED-B6C3-2191-DEA9B58BE9C7'},
                  },
                  {
                    'roundTime': 1000,
                    'killer': 'p2',
                    'victim': 'p1',
                    'assistants': <String>[],
                    'finishingDamage': {'damageType': 'Fall', 'damageItem': ''},
                  },
                ],
              },
              {
                'subject': 'ghost',
                'score': 999,
                'damage': <Map<String, dynamic>>[],
                'kills': <Map<String, dynamic>>[],
              },
            ],
          },
        ],
      })!;

      expect(detail.matchMvp, isNull);
      expect(detail.teams[0].mvp, isNull);
      expect(detail.lobbyAvgTier, isNull);

      final round = detail.rounds[0];
      expect(round.end, RoundEnd.other);
      expect(round.plant, isNull);
      expect(round.stats, hasLength(1));
      expect(round.stats[0].player, 0);
      expect(round.stats[0].loadout, 3900);
      expect(round.stats[0].spent, 2900);
      expect(detail.items[round.stats[0].weapon!], '9c82e19d-4575-0200-1a81-3eacf00cf872');

      expect(round.kills, hasLength(2));
      expect(round.kills[0].ms, 1000);
      expect(round.kills[0].kind, KillKind.fall);
      expect(round.kills[0].item, isNull);
      expect(round.kills[1].ms, 3000);
      expect(round.kills[1].kind, KillKind.melee);
      expect(round.kills[1].assists, isEmpty);
      expect(detail.items[round.kills[1].item!], '2f59173c-4bed-b6c3-2191-dea9b58be9c7');
    });
  });
}
