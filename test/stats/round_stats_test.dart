import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/stats/match_detail.dart';
import 'package:valo_companion/stats/round_stats.dart';

Map<String, dynamic> _loadFixture(String name) =>
    jsonDecode(File('test/fixtures/riot/$name').readAsStringSync()) as Map<String, dynamic>;

void main() {
  group('buyTypeOf', () {
    test('returns pistol whenever pistol is true regardless of loadout', () {
      expect(buyTypeOf(teamLoadout: 0, pistol: true), BuyType.pistol);
      expect(buyTypeOf(teamLoadout: 4000, pistol: true), BuyType.pistol);
      expect(buyTypeOf(teamLoadout: 25000, pistol: true), BuyType.pistol);
    });

    test('classifies eco, halfBuy, and fullBuy at exact threshold boundaries', () {
      expect(buyTypeOf(teamLoadout: 0, pistol: false), BuyType.eco);
      expect(buyTypeOf(teamLoadout: ecoLoadoutThreshold - 1, pistol: false), BuyType.eco);
      expect(buyTypeOf(teamLoadout: ecoLoadoutThreshold, pistol: false), BuyType.halfBuy);
      expect(buyTypeOf(teamLoadout: halfBuyLoadoutThreshold - 1, pistol: false), BuyType.halfBuy);
      expect(buyTypeOf(teamLoadout: halfBuyLoadoutThreshold, pistol: false), BuyType.fullBuy);
      expect(buyTypeOf(teamLoadout: halfBuyLoadoutThreshold + 5000, pistol: false), BuyType.fullBuy);
    });
  });

  group('roundSummariesOf on fixtures', () {
    for (final fixture in [
      'match_details_regulation.json',
      'match_details_overtime.json',
      'match_details_sudden_death.json',
    ]) {
      test('won/lost add up to final score, pistols on half starts, and FB/multiKill match kills on $fixture', () {
        final raw = _loadFixture(fixture);
        final detail = parseMatchDetail(raw)!;
        final myIndex = detail.indexOf('puuid-1')!;
        final myTeamId = detail.players[myIndex].teamId;
        final myTeam = detail.teams.singleWhere((t) => t.teamId == myTeamId);
        final enemyTeam = detail.teams.singleWhere((t) => t.teamId != myTeamId);

        final summaries = roundSummariesOf(detail, myIndex: myIndex);
        expect(summaries, hasLength(detail.rounds.length));

        final wonCount = summaries.where((s) => s.won).length;
        final lostCount = summaries.where((s) => !s.won).length;
        expect(wonCount, myTeam.roundsWon);
        expect(lostCount, enemyTeam.roundsWon);

        final firstSecondHalf = detail.phases.indexOf(RoundPhase.secondHalf);
        expect(firstSecondHalf, greaterThan(0));
        for (var i = 0; i < summaries.length; i++) {
          final expectedPistol = i == 0 || i == firstSecondHalf;
          expect(
            summaries[i].yourEconomy.buyType == BuyType.pistol,
            expectedPistol,
            reason: 'round ${i + 1} your team',
          );
          expect(
            summaries[i].enemyEconomy.buyType == BuyType.pistol,
            expectedPistol,
            reason: 'round ${i + 1} enemy team',
          );
        }

        var expectedFb = 0;
        var expectedMulti = 0;
        for (var i = 0; i < detail.rounds.length; i++) {
          final kills = detail.rounds[i].kills;
          final fb = kills.isNotEmpty && kills.first.killer == myIndex && kills.first.victim != myIndex;
          final myKills = kills.where((k) => k.killer == myIndex && k.victim != myIndex).length;
          if (fb) expectedFb++;
          if (myKills >= 3) expectedMulti++;

          expect(summaries[i].firstBloodByMe, fb, reason: 'round ${i + 1} FB');
          expect(summaries[i].myKills, myKills, reason: 'round ${i + 1} kills');
          expect(summaries[i].multiKill, myKills >= 3, reason: 'round ${i + 1} multiKill');
          expect(summaries[i].hasHighlight, fb || myKills >= 3, reason: 'round ${i + 1} highlight');
        }

        expect(summaries.where((s) => s.firstBloodByMe).length, expectedFb);
        expect(summaries.where((s) => s.multiKill).length, expectedMulti);
      });
    }

    test('sums team loadout and spent from raw playerEconomies on regulation fixture', () {
      final raw = _loadFixture('match_details_regulation.json');
      final detail = parseMatchDetail(raw)!;
      final myIndex = detail.indexOf('puuid-1')!;
      final myTeamId = detail.players[myIndex].teamId;
      final teamBySubject = {
        for (final p in (raw['players'] as List).cast<Map<String, dynamic>>()) p['subject'] as String: p['teamId'],
      };

      final summaries = roundSummariesOf(detail, myIndex: myIndex);
      final rawRounds = (raw['roundResults'] as List).cast<Map<String, dynamic>>();
      for (var i = 0; i < rawRounds.length; i++) {
        var yourL = 0, yourS = 0, enemyL = 0, enemyS = 0;
        for (final pe in (rawRounds[i]['playerEconomies'] as List).cast<Map<String, dynamic>>()) {
          final team = teamBySubject[pe['subject']];
          final l = (pe['loadoutValue'] as num).toInt();
          final s = (pe['spent'] as num).toInt();
          if (team == myTeamId) {
            yourL += l;
            yourS += s;
          } else {
            enemyL += l;
            enemyS += s;
          }
        }
        expect(summaries[i].yourEconomy.loadout, yourL, reason: 'r$i your loadout');
        expect(summaries[i].yourEconomy.spent, yourS, reason: 'r$i your spent');
        expect(summaries[i].enemyEconomy.loadout, enemyL, reason: 'r$i enemy loadout');
        expect(summaries[i].enemyEconomy.spent, enemyS, reason: 'r$i enemy spent');
      }
    });

    test('handles surrender fixture with firstHalf and surrendered phases', () {
      final detail = parseMatchDetail(_loadFixture('match_details_surrender.json'))!;
      final myIndex = detail.indexOf('puuid-1')!;
      final summaries = roundSummariesOf(detail, myIndex: myIndex);
      final groups = groupRoundsByPhase(summaries);

      expect(groups.map((g) => g.phase).toList(), [RoundPhase.firstHalf, RoundPhase.surrendered]);
      expect(summaries[0].yourEconomy.buyType, BuyType.pistol);
      expect(summaries.skip(1).every((s) => s.yourEconomy.buyType != BuyType.pistol), isTrue);
      expect(
        summaries.where((s) => s.phase == RoundPhase.surrendered).every((s) => !s.firstBloodByMe && !s.multiKill),
        isTrue,
      );
    });

    test('detects short-half (Swiftplay-like 4+4) pistol rounds from phases', () {
      DetailPlayer player(String id, String team) => DetailPlayer(
            puuid: id,
            gameName: '',
            tagLine: '',
            teamId: team,
            partyId: '',
            agentId: 'jett',
            tier: 0,
            score: 0,
            roundsPlayed: 8,
            kills: 0,
            deaths: 0,
            assists: 0,
          );
      Round round(int n, Side side, String winner, int loadout) => Round(
            number: n,
            winningTeam: winner,
            winningSide: side,
            end: RoundEnd.elimination,
            kills: const [],
            stats: [
              RoundStat(player: 0, damage: 0, headshots: 0, bodyshots: 0, legshots: 0, score: 0, loadout: loadout, spent: 800),
              RoundStat(player: 1, damage: 0, headshots: 0, bodyshots: 0, legshots: 0, score: 0, loadout: loadout, spent: 800),
            ],
          );

      final detail = MatchDetail(
        matchId: 'swift',
        mapId: '/Game/Maps/Ascent/Ascent',
        queueId: 'swiftplay',
        start: DateTime.utc(2026, 12, 2),
        durationMs: 600000,
        completionState: 'Completed',
        players: [player('p1', 'Red'), player('p2', 'Blue')],
        teams: const [
          TeamResult(teamId: 'Red', won: true, roundsWon: 5, numPoints: 5),
          TeamResult(teamId: 'Blue', won: false, roundsWon: 3, numPoints: 3),
        ],
        items: const [],
        rounds: [
          for (var i = 0; i < 4; i++) round(i, Side.attacker, 'Red', 10000),
          for (var i = 4; i < 8; i++) round(i, Side.attacker, 'Blue', 10000),
        ],
      );

      final summaries = roundSummariesOf(detail, myIndex: 0);
      expect(summaries[0].yourEconomy.buyType, BuyType.pistol);
      expect(summaries[4].yourEconomy.buyType, BuyType.pistol);
      for (final i in [1, 2, 3, 5, 6, 7]) {
        expect(summaries[i].yourEconomy.buyType, BuyType.halfBuy);
      }
    });
  });

  group('formatRoundTime', () {
    test('formats milliseconds as m:ss', () {
      expect(formatRoundTime(-500), '0:00');
      expect(formatRoundTime(0), '0:00');
      expect(formatRoundTime(41999), '0:41');
      expect(formatRoundTime(72000), '1:12');
      expect(formatRoundTime(100409), '1:40');
    });
  });
}
