/// Pure per-round derived statistics: outcomes, buy types, first bloods, multi-kills, and team economy.
library;

import 'match_detail.dart';

/// Team loadout below this on a non-pistol round is [BuyType.eco]: about 1,700 per player (Sheriff, light shields).
const ecoLoadoutThreshold = 8500;

/// Team loadout at or above this is [BuyType.fullBuy]: about 4,000 per player (rifle, heavy shields). On the 496
/// non-pistol team rounds of 14 real matches these cut-offs gave 54% full, 40% half and 6% eco.
const halfBuyLoadoutThreshold = 20000;

enum BuyType { pistol, eco, halfBuy, fullBuy }

BuyType buyTypeOf({required int teamLoadout, required bool pistol}) {
  if (pistol) return BuyType.pistol;
  if (teamLoadout < ecoLoadoutThreshold) return BuyType.eco;
  if (teamLoadout < halfBuyLoadoutThreshold) return BuyType.halfBuy;
  return BuyType.fullBuy;
}

final class TeamEconomy {
  const TeamEconomy({
    required this.teamId,
    required this.loadout,
    required this.spent,
    required this.buyType,
  });

  final String teamId;
  final int loadout;
  final int spent;
  final BuyType buyType;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TeamEconomy &&
          other.teamId == teamId &&
          other.loadout == loadout &&
          other.spent == spent &&
          other.buyType == buyType;

  @override
  int get hashCode => Object.hash(teamId, loadout, spent, buyType);
}

final class RoundSummary {
  const RoundSummary({
    required this.index,
    required this.round,
    required this.phase,
    required this.won,
    required this.firstBloodByMe,
    required this.myKills,
    required this.yourEconomy,
    required this.enemyEconomy,
  });

  final int index;
  final Round round;
  final RoundPhase phase;
  final bool won;
  final bool firstBloodByMe;
  final int myKills;
  final TeamEconomy yourEconomy;
  final TeamEconomy enemyEconomy;

  RoundEnd get end => round.end;
  int get displayNumber => round.number + 1;
  bool get multiKill => myKills >= 3;
  bool get hasHighlight => firstBloodByMe || multiKill;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RoundSummary &&
          other.index == index &&
          other.round == round &&
          other.phase == phase &&
          other.won == won &&
          other.firstBloodByMe == firstBloodByMe &&
          other.myKills == myKills &&
          other.yourEconomy == yourEconomy &&
          other.enemyEconomy == enemyEconomy;

  @override
  int get hashCode => Object.hash(
        index,
        round,
        phase,
        won,
        firstBloodByMe,
        myKills,
        yourEconomy,
        enemyEconomy,
      );
}

final class RoundPhaseGroup {
  const RoundPhaseGroup({required this.phase, required this.rounds});

  final RoundPhase phase;
  final List<RoundSummary> rounds;
}

/// Computes per-round summaries for [detail] from the perspective of [myIndex] (or the first team if null).
List<RoundSummary> roundSummariesOf(MatchDetail detail, {int? myIndex}) {
  if (detail.rounds.isEmpty || detail.teams.isEmpty) return const [];

  final validMe = myIndex != null && myIndex >= 0 && myIndex < detail.players.length ? myIndex : null;
  final yourTeamId = validMe != null ? detail.players[validMe].teamId : detail.teams.first.teamId;
  final enemyTeamId = detail.teams.where((t) => t.teamId != yourTeamId).map((t) => t.teamId).firstOrNull ?? '';

  final phases = detail.phases;
  final firstHalfStart = phases.indexOf(RoundPhase.firstHalf);
  final secondHalfStart = phases.indexOf(RoundPhase.secondHalf);

  final summaries = <RoundSummary>[];
  for (var i = 0; i < detail.rounds.length; i++) {
    final round = detail.rounds[i];
    final phase = phases[i];
    final isPistol = (i == firstHalfStart && firstHalfStart != -1) ||
        (i == secondHalfStart && secondHalfStart != -1);

    var yourLoadout = 0;
    var yourSpent = 0;
    var enemyLoadout = 0;
    var enemySpent = 0;
    for (final s in round.stats) {
      if (s.player < 0 || s.player >= detail.players.length) continue;
      final teamId = detail.players[s.player].teamId;
      if (teamId == yourTeamId) {
        yourLoadout += s.loadout;
        yourSpent += s.spent;
      } else if (teamId == enemyTeamId) {
        enemyLoadout += s.loadout;
        enemySpent += s.spent;
      }
    }

    var firstBloodByMe = false;
    var myKills = 0;
    if (validMe != null && round.end != RoundEnd.surrendered && round.kills.isNotEmpty) {
      var earliest = round.kills.first;
      for (var j = 1; j < round.kills.length; j++) {
        if (round.kills[j].ms < earliest.ms) earliest = round.kills[j];
      }
      firstBloodByMe = earliest.killer == validMe && earliest.victim != validMe;
      for (final k in round.kills) {
        if (k.killer == validMe && k.victim != validMe) myKills++;
      }
    }

    summaries.add(RoundSummary(
      index: i,
      round: round,
      phase: phase,
      won: round.winningTeam == yourTeamId,
      firstBloodByMe: firstBloodByMe,
      myKills: myKills,
      yourEconomy: TeamEconomy(
        teamId: yourTeamId,
        loadout: yourLoadout,
        spent: yourSpent,
        buyType: buyTypeOf(teamLoadout: yourLoadout, pistol: isPistol),
      ),
      enemyEconomy: TeamEconomy(
        teamId: enemyTeamId,
        loadout: enemyLoadout,
        spent: enemySpent,
        buyType: buyTypeOf(teamLoadout: enemyLoadout, pistol: isPistol),
      ),
    ));
  }

  return List<RoundSummary>.unmodifiable(summaries);
}

/// Groups contiguous rounds sharing the same [RoundPhase] in order.
List<RoundPhaseGroup> groupRoundsByPhase(List<RoundSummary> summaries) {
  if (summaries.isEmpty) return const [];
  final groups = <RoundPhaseGroup>[];
  var currentPhase = summaries.first.phase;
  var bucket = <RoundSummary>[summaries.first];

  for (var i = 1; i < summaries.length; i++) {
    final s = summaries[i];
    if (s.phase == currentPhase) {
      bucket.add(s);
    } else {
      groups.add(RoundPhaseGroup(phase: currentPhase, rounds: List<RoundSummary>.unmodifiable(bucket)));
      currentPhase = s.phase;
      bucket = <RoundSummary>[s];
    }
  }
  groups.add(RoundPhaseGroup(phase: currentPhase, rounds: List<RoundSummary>.unmodifiable(bucket)));
  return List<RoundPhaseGroup>.unmodifiable(groups);
}

/// Formats round elapsed milliseconds as `m:ss`.
String formatRoundTime(int ms) {
  final totalSeconds = ms <= 0 ? 0 : ms ~/ 1000;
  final minutes = totalSeconds ~/ 60;
  final seconds = totalSeconds % 60;
  return '$minutes:${seconds.toString().padLeft(2, '0')}';
}
