import '../catalog/model.dart';

/// One competitive act from `GET /mmr/v1/players/{puuid}`.
final class ActRecord {
  const ActRecord({
    required this.actId,
    required this.tier,
    required this.rr,
    required this.wins,
    required this.games,
    required this.peakTier,
  });
  final String actId;

  /// Where the player is (current act) or finished (past acts). 0 is Unranked.
  final int tier, rr;
  final int wins, games;

  /// The highest tier the player won a game at this act.
  final int peakTier;
}

/// Account progress and competitive history. Card and title come from the loadout, which already has them.
final class PlayerProfile {
  const PlayerProfile({required this.level, required this.xp, required this.acts});
  final int level;

  /// XP earned toward the next level.
  final int xp;
  final Map<String, ActRecord> acts;

  static const xpPerLevel = 5000;
}

int _int(Object? n) => (n as num?)?.toInt() ?? 0;

/// [raw] is `{"xp": <account-xp v1>, "mmr": <mmr v1>}`, as [ProfileController] caches it.
PlayerProfile parseProfile(Object? raw) {
  final j = raw! as Map<String, dynamic>;
  final progress = (j['xp'] as Map?)?['Progress'] as Map? ?? const {};
  final seasons = (((j['mmr'] as Map?)?['QueueSkills'] as Map?)?['competitive'] as Map?)?['SeasonalInfoBySeasonID'] as Map?;
  return PlayerProfile(
    level: _int(progress['Level']),
    xp: _int(progress['XP']),
    acts: {
      for (final MapEntry(key: id as String, value: s as Map) in (seasons ?? const {}).entries)
        id: ActRecord(
          actId: id,
          tier: _int(s['CompetitiveTier']),
          rr: _int(s['RankedRating']),
          wins: _int(s['NumberOfWins']),
          games: _int(s['NumberOfGames']),
          peakTier: [
            for (final MapEntry(:key, :value) in ((s['WinsByTier'] as Map?) ?? const {}).entries)
              if (_int(value) > 0) int.tryParse('$key') ?? 0,
            _int(s['CompetitiveTier']),
          ].reduce((a, b) => a > b ? a : b),
        ),
    },
  );
}

/// What the profile shows for rank, resolved through the catalog.
final class RankSummary {
  const RankSummary({required this.rank, required this.rr, required this.act, required this.isCurrentAct, required this.record});
  final RankTier rank;
  final int rr;
  final Act? act;

  /// False when the player hasn't played ranked this act and [act] is the last one they did.
  final bool isCurrentAct;
  final ActRecord? record;
}

/// This act's rank, or the latest act the player played ranked in, or Unranked.
RankSummary currentRank(PlayerProfile p, Catalog c, DateTime now) {
  final unranked = c.ranks[0] ?? const RankTier(tier: 0, name: 'UNRANKED', argb: 0xFFECE8E1, icon: null);
  final current = c.actAt(now);
  final played = [
    for (final r in p.acts.values)
      if (r.games > 0 && c.acts[r.actId] != null) r,
  ]..sort((a, b) => c.acts[b.actId]!.start.compareTo(c.acts[a.actId]!.start));
  final record = played.firstOrNull;
  if (record == null) return RankSummary(rank: unranked, rr: 0, act: current, isCurrentAct: true, record: null);
  return RankSummary(
    rank: c.ranks[record.tier] ?? unranked,
    rr: record.rr,
    act: c.acts[record.actId],
    isCurrentAct: record.actId == current?.id,
    record: record,
  );
}

/// The best rank won at in any act the catalog knows, with that act (the most recent one on a tie).
({RankTier rank, Act act})? peakRank(PlayerProfile p, Catalog c) {
  ({RankTier rank, Act act})? best;
  for (final r in p.acts.values) {
    final rank = c.ranks[r.peakTier], act = c.acts[r.actId];
    if (rank == null || act == null || rank.tier == 0) continue;
    if (best == null || rank.tier > best.rank.tier || (rank.tier == best.rank.tier && act.start.isAfter(best.act.start))) {
      best = (rank: rank, act: act);
    }
  }
  return best;
}
