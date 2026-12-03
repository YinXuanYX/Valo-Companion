/// Pure derived match statistics computed on demand from a pruned [MatchDetail].
library;

import 'dart:math' as math;

import 'match_detail.dart';
import 'model.dart';

enum ScoreboardSort { acs, kd, adr, hsPct }

final class PlayerStats {
  const PlayerStats({
    required this.index,
    required this.player,
    required this.acs,
    required this.kills,
    required this.deaths,
    required this.assists,
    required this.adr,
    required this.hsPct,
    required this.firstKills,
  });

  final int index;
  final DetailPlayer player;
  final double acs;
  final int kills;
  final int deaths;
  final int assists;
  final double adr;
  final double? hsPct;
  final int firstKills;

  double get kd => kills / math.max(1, deaths);
}

final class SideScore {
  const SideScore({
    required this.atkWon,
    required this.atkLost,
    required this.defWon,
    required this.defLost,
  });

  final int atkWon;
  final int atkLost;
  final int defWon;
  final int defLost;

  int get totalWon => atkWon + defWon;
  int get totalLost => atkLost + defLost;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SideScore &&
          other.atkWon == atkWon &&
          other.atkLost == atkLost &&
          other.defWon == defWon &&
          other.defLost == defLost;

  @override
  int get hashCode => Object.hash(atkWon, atkLost, defWon, defLost);

  @override
  String toString() => 'SideScore(ATK $atkWon–$atkLost, DEF $defWon–$defLost)';
}

final class Placement {
  const Placement({required this.rank, required this.total});

  final int rank;
  final int total;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Placement && other.rank == rank && other.total == total;

  @override
  int get hashCode => Object.hash(rank, total);

  @override
  String toString() => '#$rank of $total';
}

final class StandingRow {
  const StandingRow({required this.index, required this.player, required this.rank});

  final int index;
  final DetailPlayer player;
  final int rank;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StandingRow && other.index == index && other.player == player && other.rank == rank;

  @override
  int get hashCode => Object.hash(index, player, rank);
}

/// Computes per-player scoreboard stats aligned by index with [MatchDetail.players].
/// Surrendered rounds are skipped for damage, hits, and first kills.
List<PlayerStats> playerStatsOf(MatchDetail detail) {
  final n = detail.players.length;
  final damage = List<int>.filled(n, 0);
  final headshots = List<int>.filled(n, 0);
  final bodyshots = List<int>.filled(n, 0);
  final legshots = List<int>.filled(n, 0);
  final firstKills = List<int>.filled(n, 0);

  for (final round in detail.rounds) {
    if (round.end == RoundEnd.surrendered) continue;
    for (final s in round.stats) {
      damage[s.player] += s.damage;
      headshots[s.player] += s.headshots;
      bodyshots[s.player] += s.bodyshots;
      legshots[s.player] += s.legshots;
    }
    if (round.kills.isNotEmpty) {
      var earliest = round.kills.first;
      for (var i = 1; i < round.kills.length; i++) {
        if (round.kills[i].ms < earliest.ms) earliest = round.kills[i];
      }
      firstKills[earliest.killer]++;
    }
  }

  return List<PlayerStats>.unmodifiable([
    for (var i = 0; i < n; i++)
      () {
        final p = detail.players[i];
        final rp = p.roundsPlayed;
        final hits = headshots[i] + bodyshots[i] + legshots[i];
        return PlayerStats(
          index: i,
          player: p,
          acs: rp == 0 ? 0.0 : p.score / rp,
          kills: p.kills,
          deaths: p.deaths,
          assists: p.assists,
          adr: rp == 0 ? 0.0 : damage[i] / rp,
          hsPct: hits == 0 ? null : (headshots[i] / hits) * 100.0,
          firstKills: firstKills[i],
        );
      }(),
  ]);
}

/// Descending comparator for [PlayerStats] by [sort], placing null HS% last and breaking ties by ACS then index.
int comparePlayerStats(PlayerStats a, PlayerStats b, ScoreboardSort sort) {
  final primary = switch (sort) {
    ScoreboardSort.acs => b.acs.compareTo(a.acs),
    ScoreboardSort.kd => b.kd.compareTo(a.kd),
    ScoreboardSort.adr => b.adr.compareTo(a.adr),
    ScoreboardSort.hsPct => switch ((a.hsPct, b.hsPct)) {
        (null, null) => 0,
        (null, _) => 1,
        (_, null) => -1,
        (final ah?, final bh?) => bh.compareTo(ah),
      },
  };
  if (primary != 0) return primary;
  final acsTie = b.acs.compareTo(a.acs);
  if (acsTie != 0) return acsTie;
  return a.index.compareTo(b.index);
}

/// Computes [teamId]'s attacking and defending round record over non-surrendered rounds.
SideScore sideScoreOf(MatchDetail detail, String teamId) {
  var atkWon = 0, atkLost = 0, defWon = 0, defLost = 0;
  for (final round in detail.rounds) {
    if (round.end == RoundEnd.surrendered) continue;
    var atk = round.attackingTeam;
    if (atk == null && detail.isTwoTeam && round.winningSide == Side.defender && round.winningTeam.isNotEmpty) {
      for (final t in detail.teams) {
        if (t.teamId != round.winningTeam) {
          atk = t.teamId;
          break;
        }
      }
    }
    if (atk == null || round.winningTeam.isEmpty) continue;
    final won = round.winningTeam == teamId;
    if (atk == teamId) {
      if (won) {
        atkWon++;
      } else {
        atkLost++;
      }
    } else {
      if (won) {
        defWon++;
      } else {
        defLost++;
      }
    }
  }
  return SideScore(atkWon: atkWon, atkLost: atkLost, defWon: defWon, defLost: defLost);
}

/// Maps each party with 2+ players to a colour index in `0 .. paletteSize - 1`, wrapping past [paletteSize].
/// Solo players and empty party ids are omitted.
Map<String, int> partyColors(List<DetailPlayer> players, {int paletteSize = 4}) {
  final counts = <String, int>{};
  for (final p in players) {
    if (p.partyId.isEmpty) continue;
    counts[p.partyId] = (counts[p.partyId] ?? 0) + 1;
  }
  final result = <String, int>{};
  var next = 0;
  for (final p in players) {
    if (p.partyId.isEmpty) continue;
    if ((counts[p.partyId] ?? 0) < 2) continue;
    result.putIfAbsent(p.partyId, () => (next++) % paletteSize);
  }
  return Map<String, int>.unmodifiable(result);
}

int? _teamPlacementRank(MatchDetail detail, String teamId) {
  TeamResult? team;
  for (final t in detail.teams) {
    if (t.teamId == teamId) {
      team = t;
      break;
    }
  }
  if (team == null) return null;
  return 1 + detail.teams.where((t) => t.numPoints > team!.numPoints).length;
}

/// Computes placement for a non-two-team match (e.g. Deathmatch): `1 + count(other.numPoints > my.numPoints)`
/// out of `teams.length`. Returns null for two-team matches or unknown players.
Placement? placementOf(MatchDetail detail, String puuid) {
  if (detail.isTwoTeam || detail.teams.isEmpty) return null;
  final idx = detail.indexOf(puuid);
  if (idx == null) return null;
  final rank = _teamPlacementRank(detail, detail.players[idx].teamId);
  if (rank == null) return null;
  return Placement(rank: rank, total: detail.teams.length);
}

/// Returns all players in a non-two-team match sorted by placement (`placementOf` order),
/// breaking placement ties by score descending then player index.
List<StandingRow> standingsOf(MatchDetail detail) {
  if (detail.players.isEmpty) return const [];
  final rows = [
    for (var i = 0; i < detail.players.length; i++)
      StandingRow(
        index: i,
        player: detail.players[i],
        rank: _teamPlacementRank(detail, detail.players[i].teamId) ?? detail.players.length,
      ),
  ];
  rows.sort((a, b) {
    final byRank = a.rank.compareTo(b.rank);
    if (byRank != 0) return byRank;
    final byScore = b.player.score.compareTo(a.player.score);
    if (byScore != 0) return byScore;
    return a.index.compareTo(b.index);
  });
  return List<StandingRow>.unmodifiable(rows);
}

/// Match outcome for [teamId] derived from `teams[].won`.
MatchOutcome outcomeForTeam(MatchDetail detail, String teamId) {
  for (final t in detail.teams) {
    if (t.teamId == teamId && t.won) return MatchOutcome.win;
  }
  if (detail.teams.any((t) => t.won)) return MatchOutcome.loss;
  return MatchOutcome.draw;
}
