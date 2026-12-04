import 'dart:math' as math;

import 'match_detail.dart';

export 'match_detail.dart' show MvpKind;

/// Queues offered by the API and stats filters.
enum StatsQueue {
  competitive('competitive', 'Competitive'),
  unrated('unrated', 'Unrated'),
  swiftplay('swiftplay', 'Swiftplay'),
  spikerush('spikerush', 'Spike Rush'),
  deathmatch('deathmatch', 'Deathmatch'),
  premier('premier-seasonmatch', 'Premier');

  const StatsQueue(this.id, this.label);
  final String id;
  final String label;

  static StatsQueue fromId(String id) =>
      StatsQueue.values.where((q) => q.id == id).firstOrNull ?? StatsQueue.competitive;
}

/// The time range to compute stats over.
sealed class StatsRange {
  const StatsRange();
}

final class ActRange extends StatsRange {
  const ActRange(this.actId);
  final String actId;

  @override
  bool operator ==(Object other) => other is ActRange && other.actId == actId;

  @override
  int get hashCode => actId.hashCode;
}

final class RecentRange extends StatsRange {
  const RecentRange([this.count = 20]);
  final int count;

  @override
  bool operator ==(Object other) => other is RecentRange && other.count == count;

  @override
  int get hashCode => count.hashCode;
}

/// Every match of the queue the app has stored, plus whatever Riot still lists (about the last 30 days).
final class AllRange extends StatsRange {
  const AllRange();

  @override
  bool operator ==(Object other) => other is AllRange;

  @override
  int get hashCode => (AllRange).hashCode;
}

/// Query key for stats providers.
final class StatsQuery {
  const StatsQuery(this.queue, this.range);
  final StatsQueue queue;
  final StatsRange range;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is StatsQuery && other.queue == queue && other.range == range;

  @override
  int get hashCode => Object.hash(queue, range);
}

/// Match result for the signed-in player's team.
enum MatchOutcome { win, loss, draw }

/// Whether the pruned [MatchDetail] for a match is available on disk or gone (404).
enum DetailState { none, saved, gone }

final _mvpByName = MvpKind.values.asNameMap();
final _detailByName = DetailState.values.asNameMap();
const _unset = Object();

/// The signed-in player's numbers for ONE match.
final class MatchLine {
  const MatchLine({
    required this.matchId,
    required this.start,
    required this.queueId,
    required this.seasonId,
    required this.mapId,
    required this.agentId,
    required this.outcome,
    required this.roundsPlayed,
    required this.roundsWon,
    required this.roundsLost,
    required this.kills,
    required this.deaths,
    required this.assists,
    required this.score,
    required this.damage,
    required this.headshots,
    required this.bodyshots,
    required this.legshots,
    required this.firstKills,
    required this.firstDeaths,
    required this.kastRounds,
    required this.plants,
    required this.defuses,
    this.mvp = MvpKind.none,
    this.lobbyAvgTier,
    this.myTier,
    this.durationMs,
    this.placement,
    this.detail = DetailState.none,
  });

  final String matchId;
  final DateTime start;
  final String queueId;
  final String seasonId;
  final String mapId;
  final String agentId;
  final MatchOutcome outcome;
  final int roundsPlayed;
  final int roundsWon;
  final int roundsLost;
  final int kills;
  final int deaths;
  final int assists;
  final int score;
  final int damage;
  final int headshots;
  final int bodyshots;
  final int legshots;
  final int firstKills;
  final int firstDeaths;
  final int kastRounds;
  final int plants;
  final int defuses;
  final MvpKind mvp;
  final int? lobbyAvgTier;

  /// Your competitive tier in this match: 0 when unranked, null on lines saved before it was recorded.
  final int? myTier;
  final int? durationMs;
  final int? placement;
  final DetailState detail;

  /// Returns a copy enriched with summary fields from [d].
  MatchLine withDetail(MatchDetail d, String puuid) {
    final idx = d.indexOf(puuid);
    final mvp = idx != null ? d.mvpOf(idx) : MvpKind.none;
    int? placement;
    if (!d.isTwoTeam && idx != null) {
      final teamId = d.players[idx].teamId;
      for (final t in d.teams) {
        if (t.teamId == teamId) {
          placement = 1 + d.teams.where((other) => other.numPoints > t.numPoints).length;
          break;
        }
      }
    }
    return _copyWith(
      mvp: mvp,
      lobbyAvgTier: d.lobbyAvgTier,
      myTier: idx == null ? 0 : d.players[idx].tier,
      durationMs: d.durationMs,
      placement: placement,
      detail: DetailState.saved,
    );
  }

  /// Returns a copy with an updated [detail] state.
  MatchLine withDetailState(DetailState detail) => _copyWith(detail: detail);

  MatchLine _copyWith({
    MvpKind? mvp,
    Object? lobbyAvgTier = _unset,
    Object? myTier = _unset,
    Object? durationMs = _unset,
    Object? placement = _unset,
    DetailState? detail,
  }) =>
      MatchLine(
        matchId: matchId,
        start: start,
        queueId: queueId,
        seasonId: seasonId,
        mapId: mapId,
        agentId: agentId,
        outcome: outcome,
        roundsPlayed: roundsPlayed,
        roundsWon: roundsWon,
        roundsLost: roundsLost,
        kills: kills,
        deaths: deaths,
        assists: assists,
        score: score,
        damage: damage,
        headshots: headshots,
        bodyshots: bodyshots,
        legshots: legshots,
        firstKills: firstKills,
        firstDeaths: firstDeaths,
        kastRounds: kastRounds,
        plants: plants,
        defuses: defuses,
        mvp: mvp ?? this.mvp,
        lobbyAvgTier: identical(lobbyAvgTier, _unset) ? this.lobbyAvgTier : lobbyAvgTier as int?,
        myTier: identical(myTier, _unset) ? this.myTier : myTier as int?,
        durationMs: identical(durationMs, _unset) ? this.durationMs : durationMs as int?,
        placement: identical(placement, _unset) ? this.placement : placement as int?,
        detail: detail ?? this.detail,
      );

  Map<String, dynamic> toJson() => {
        'matchId': matchId,
        'start': start.toIso8601String(),
        'queueId': queueId,
        'seasonId': seasonId,
        'mapId': mapId,
        'agentId': agentId,
        'outcome': outcome.name,
        'roundsPlayed': roundsPlayed,
        'roundsWon': roundsWon,
        'roundsLost': roundsLost,
        'kills': kills,
        'deaths': deaths,
        'assists': assists,
        'score': score,
        'damage': damage,
        'headshots': headshots,
        'bodyshots': bodyshots,
        'legshots': legshots,
        'firstKills': firstKills,
        'firstDeaths': firstDeaths,
        'kastRounds': kastRounds,
        'plants': plants,
        'defuses': defuses,
        'mvp': mvp.name,
        if (lobbyAvgTier != null) 'lobbyAvgTier': lobbyAvgTier,
        if (myTier != null) 'myTier': myTier,
        if (durationMs != null) 'durationMs': durationMs,
        if (placement != null) 'placement': placement,
        'detail': detail.name,
      };

  factory MatchLine.fromJson(Map<String, dynamic> json) {
    final roundsWon = (json['roundsWon'] as num).toInt();
    final roundsLost = (json['roundsLost'] as num).toInt();
    final outcomeName = json['outcome'] as String?;
    final MatchOutcome outcome;
    if (outcomeName != null) {
      outcome = MatchOutcome.values.byName(outcomeName);
    } else if (json['won'] == true) {
      outcome = MatchOutcome.win;
    } else if (roundsWon == roundsLost) {
      outcome = MatchOutcome.draw;
    } else {
      outcome = MatchOutcome.loss;
    }
    final mvpName = json['mvp'] as String?;
    final mvp = mvpName == null ? MvpKind.none : (_mvpByName[mvpName] ?? MvpKind.none);
    final detailName = json['detail'] as String?;
    final detail = detailName == null ? DetailState.none : (_detailByName[detailName] ?? DetailState.none);
    return MatchLine(
      matchId: json['matchId'] as String,
      start: DateTime.parse(json['start'] as String),
      queueId: json['queueId'] as String,
      seasonId: json['seasonId'] as String,
      mapId: json['mapId'] as String,
      agentId: json['agentId'] as String,
      outcome: outcome,
      roundsPlayed: (json['roundsPlayed'] as num).toInt(),
      roundsWon: roundsWon,
      roundsLost: roundsLost,
      kills: (json['kills'] as num).toInt(),
      deaths: (json['deaths'] as num).toInt(),
      assists: (json['assists'] as num).toInt(),
      score: (json['score'] as num).toInt(),
      damage: (json['damage'] as num).toInt(),
      headshots: (json['headshots'] as num).toInt(),
      bodyshots: (json['bodyshots'] as num).toInt(),
      legshots: (json['legshots'] as num).toInt(),
      firstKills: (json['firstKills'] as num).toInt(),
      firstDeaths: (json['firstDeaths'] as num).toInt(),
      kastRounds: (json['kastRounds'] as num).toInt(),
      plants: (json['plants'] as num).toInt(),
      defuses: (json['defuses'] as num).toInt(),
      mvp: mvp,
      lobbyAvgTier: (json['lobbyAvgTier'] as num?)?.toInt(),
      myTier: (json['myTier'] as num?)?.toInt(),
      durationMs: (json['durationMs'] as num?)?.toInt(),
      placement: (json['placement'] as num?)?.toInt(),
      detail: detail,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MatchLine &&
          other.matchId == matchId &&
          other.start == start &&
          other.queueId == queueId &&
          other.seasonId == seasonId &&
          other.mapId == mapId &&
          other.agentId == agentId &&
          other.outcome == outcome &&
          other.roundsPlayed == roundsPlayed &&
          other.roundsWon == roundsWon &&
          other.roundsLost == roundsLost &&
          other.kills == kills &&
          other.deaths == deaths &&
          other.assists == assists &&
          other.score == score &&
          other.damage == damage &&
          other.headshots == headshots &&
          other.bodyshots == bodyshots &&
          other.legshots == legshots &&
          other.firstKills == firstKills &&
          other.firstDeaths == firstDeaths &&
          other.kastRounds == kastRounds &&
          other.plants == plants &&
          other.defuses == defuses &&
          other.mvp == mvp &&
          other.lobbyAvgTier == lobbyAvgTier &&
          other.myTier == myTier &&
          other.durationMs == durationMs &&
          other.placement == placement &&
          other.detail == detail;

  @override
  int get hashCode => Object.hash(
        matchId,
        agentId,
        outcome,
        roundsPlayed,
        roundsWon,
        roundsLost,
        kills,
        deaths,
        assists,
        score,
        damage,
        headshots,
        firstKills,
        kastRounds,
        Object.hash(
          mvp,
          lobbyAvgTier,
          myTier,
          durationMs,
          placement,
          detail,
        ),
      );
}

/// Parses match-details for a single player. Returns null if absent or roundsPlayed == 0.
MatchLine? parseMatch(Map<String, dynamic> details, String puuid) {
  final players = (details['players'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
  final player = players.where((p) => p['subject'] == puuid).firstOrNull;
  if (player == null) return null;

  final stats = player['stats'] as Map<String, dynamic>? ?? const {};
  final roundsPlayed = (stats['roundsPlayed'] as num?)?.toInt() ?? 0;
  if (roundsPlayed == 0) return null;

  final matchInfo = details['matchInfo'] as Map<String, dynamic>? ?? const {};
  final matchId = (matchInfo['matchId'] ?? details['matchId'] ?? '') as String;
  final gameStartMillis = (matchInfo['gameStartMillis'] as num?)?.toInt() ?? 0;
  final start = DateTime.fromMillisecondsSinceEpoch(gameStartMillis, isUtc: true);
  final queueId = (matchInfo['queueID'] ?? matchInfo['queueId'] ?? '') as String;
  final seasonId = (matchInfo['seasonId'] ?? matchInfo['seasonID'] ?? '') as String;
  final mapId = (matchInfo['mapId'] ?? '') as String;
  final agentId = (player['characterId'] ?? '') as String;
  final playerTeamId = player['teamId'] as String?;

  // Player team mapping: puuid -> teamId
  final playerTeams = <String, String?>{
    for (final p in players)
      if (p['subject'] != null) p['subject'] as String: p['teamId'] as String?,
  };

  // Team outcome & score
  final teams = (details['teams'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
  final myTeam = playerTeamId == null ? null : teams.where((t) => t['teamId'] == playerTeamId).firstOrNull;
  final MatchOutcome outcome;
  if (myTeam != null && myTeam['won'] == true) {
    outcome = MatchOutcome.win;
  } else if (teams.any((t) => t['won'] == true)) {
    outcome = MatchOutcome.loss;
  } else {
    outcome = MatchOutcome.draw;
  }
  final roundsWon = (myTeam?['roundsWon'] as num?)?.toInt() ?? 0;
  // Two-team matches take roundsLost from the opponent so disconnects do not shrink it; Deathmatch keeps roundsPlayed - roundsWon.
  final otherTeam = teams.length == 2 && myTeam != null
      ? teams.where((t) => !identical(t, myTeam)).firstOrNull
      : null;
  final roundsLost = otherTeam != null
      ? (otherTeam['roundsWon'] as num?)?.toInt() ?? 0
      : math.max(0, roundsPlayed - roundsWon);

  final kills = (stats['kills'] as num?)?.toInt() ?? 0;
  final deaths = (stats['deaths'] as num?)?.toInt() ?? 0;
  final assists = (stats['assists'] as num?)?.toInt() ?? 0;
  final score = (stats['score'] as num?)?.toInt() ?? 0;

  var damage = 0;
  var headshots = 0;
  var bodyshots = 0;
  var legshots = 0;
  var firstKills = 0;
  var firstDeaths = 0;
  var kastRounds = 0;
  var plants = 0;
  var defuses = 0;

  final roundResults = (details['roundResults'] as List?)?.cast<Map<String, dynamic>>() ?? const [];

  for (final round in roundResults) {
    if (round['bombPlanter'] == puuid) plants++;
    if (round['bombDefuser'] == puuid) defuses++;

    final roundPlayerStats = (round['playerStats'] as List?)?.cast<Map<String, dynamic>>() ?? const [];

    // Accumulate player's damage and hits
    final myRoundStats = roundPlayerStats.where((ps) => ps['subject'] == puuid).firstOrNull;
    if (myRoundStats != null) {
      final damages = (myRoundStats['damage'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
      for (final d in damages) {
        damage += (d['damage'] as num?)?.toInt() ?? 0;
        headshots += (d['headshots'] as num?)?.toInt() ?? 0;
        bodyshots += (d['bodyshots'] as num?)?.toInt() ?? 0;
        legshots += (d['legshots'] as num?)?.toInt() ?? 0;
      }
    }

    // Collect all kills in this round
    final roundKills = <Map<String, dynamic>>[];
    for (final ps in roundPlayerStats) {
      final kList = (ps['kills'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
      for (final k in kList) {
        roundKills.add(k);
      }
    }

    // First kill of the round: kill with the lowest roundTime
    if (roundKills.isNotEmpty) {
      final firstKill = roundKills.reduce(
        (a, b) => ((a['roundTime'] as num?)?.toInt() ?? 0) <= ((b['roundTime'] as num?)?.toInt() ?? 0) ? a : b,
      );
      if (firstKill['killer'] == puuid) firstKills++;
      if (firstKill['victim'] == puuid) firstDeaths++;
    }

    // KAST check:
    // K: Got a kill
    final gotKill = roundKills.any((k) => k['killer'] == puuid);

    // A: Assisted in any kill
    final gotAssist = roundKills.any((k) {
      final assistants = (k['assistants'] as List?) ?? const [];
      return assistants.any((a) => a is Map ? (a['assistant'] == puuid || a['subject'] == puuid) : a == puuid);
    });

    // S: Survived (never a victim)
    final died = roundKills.any((k) => k['victim'] == puuid);
    final survived = !died;

    // T: Traded (their killer was killed by a teammate within 5000 ms of roundTime)
    var traded = false;
    if (died && playerTeamId != null) {
      final playerDeaths = roundKills.where((k) => k['victim'] == puuid);
      for (final d in playerDeaths) {
        final killer = d['killer'] as String?;
        final deathTime = (d['roundTime'] as num?)?.toInt() ?? 0;
        if (killer != null) {
          final killerDead = roundKills.any((k) {
            if (k['victim'] != killer) return false;
            final revengeTime = (k['roundTime'] as num?)?.toInt() ?? 0;
            if (revengeTime < deathTime || revengeTime > deathTime + 5000) return false;
            final revenger = k['killer'] as String?;
            // Must be killed by a teammate (same team as puuid, and not puuid)
            return revenger != null && revenger != puuid && playerTeams[revenger] == playerTeamId;
          });
          if (killerDead) {
            traded = true;
            break;
          }
        }
      }
    }

    if (gotKill || gotAssist || survived || traded) {
      kastRounds++;
    }
  }

  return MatchLine(
    matchId: matchId,
    start: start,
    queueId: queueId,
    seasonId: seasonId,
    mapId: mapId,
    agentId: agentId,
    outcome: outcome,
    roundsPlayed: roundsPlayed,
    roundsWon: roundsWon,
    roundsLost: roundsLost,
    kills: kills,
    deaths: deaths,
    assists: assists,
    score: score,
    damage: damage,
    headshots: headshots,
    bodyshots: bodyshots,
    legshots: legshots,
    firstKills: firstKills,
    firstDeaths: firstDeaths,
    kastRounds: kastRounds,
    plants: plants,
    defuses: defuses,
  );
}

/// Aggregated stats across multiple matches.
final class StatsSummary {
  const StatsSummary({
    required this.matches,
    required this.wins,
    required this.losses,
    required this.draws,
    required this.roundsPlayed,
    required this.roundsWon,
    required this.roundsLost,
    required this.kills,
    required this.deaths,
    required this.assists,
    required this.score,
    required this.damage,
    required this.headshots,
    required this.bodyshots,
    required this.legshots,
    required this.firstKills,
    required this.firstDeaths,
    required this.kastRounds,
    required this.plants,
    required this.defuses,
  });

  final int matches;
  final int wins;
  final int losses;
  final int draws;
  final int roundsPlayed;
  final int roundsWon;
  final int roundsLost;
  final int kills;
  final int deaths;
  final int assists;
  final int score;
  final int damage;
  final int headshots;
  final int bodyshots;
  final int legshots;
  final int firstKills;
  final int firstDeaths;
  final int kastRounds;
  final int plants;
  final int defuses;

  factory StatsSummary.of(Iterable<MatchLine> lines) {
    var matches = 0, wins = 0, losses = 0, draws = 0;
    var roundsPlayed = 0, roundsWon = 0, roundsLost = 0;
    var kills = 0, deaths = 0, assists = 0, score = 0, damage = 0;
    var headshots = 0, bodyshots = 0, legshots = 0;
    var firstKills = 0, firstDeaths = 0, kastRounds = 0;
    var plants = 0, defuses = 0;

    for (final l in lines) {
      matches++;
      switch (l.outcome) {
        case MatchOutcome.win:
          wins++;
        case MatchOutcome.loss:
          losses++;
        case MatchOutcome.draw:
          draws++;
      }
      roundsPlayed += l.roundsPlayed;
      roundsWon += l.roundsWon;
      roundsLost += l.roundsLost;
      kills += l.kills;
      deaths += l.deaths;
      assists += l.assists;
      score += l.score;
      damage += l.damage;
      headshots += l.headshots;
      bodyshots += l.bodyshots;
      legshots += l.legshots;
      firstKills += l.firstKills;
      firstDeaths += l.firstDeaths;
      kastRounds += l.kastRounds;
      plants += l.plants;
      defuses += l.defuses;
    }

    return StatsSummary(
      matches: matches,
      wins: wins,
      losses: losses,
      draws: draws,
      roundsPlayed: roundsPlayed,
      roundsWon: roundsWon,
      roundsLost: roundsLost,
      kills: kills,
      deaths: deaths,
      assists: assists,
      score: score,
      damage: damage,
      headshots: headshots,
      bodyshots: bodyshots,
      legshots: legshots,
      firstKills: firstKills,
      firstDeaths: firstDeaths,
      kastRounds: kastRounds,
      plants: plants,
      defuses: defuses,
    );
  }

  int get totalHits => headshots + bodyshots + legshots;

  double get hsPct => totalHits == 0 ? 0.0 : (headshots / totalHits) * 100.0;
  double get kd => matches == 0 ? 0.0 : kills / math.max(1, deaths);
  double get kda => matches == 0 ? 0.0 : (kills + assists) / math.max(1, deaths);
  double get adr => roundsPlayed == 0 ? 0.0 : damage / roundsPlayed;
  double get acs => roundsPlayed == 0 ? 0.0 : score / roundsPlayed;
  double get winPct => matches == 0 ? 0.0 : (wins / matches) * 100.0;
  double get kastPct => roundsPlayed == 0 ? 0.0 : (kastRounds / roundsPlayed) * 100.0;
  double get fkPerRound => roundsPlayed == 0 ? 0.0 : firstKills / roundsPlayed;
  double get fdPerRound => roundsPlayed == 0 ? 0.0 : firstDeaths / roundsPlayed;
}

/// One axis in the 6-axis player radar chart.
final class RadarAxis {
  const RadarAxis({
    required this.label,
    required this.value,
    required this.lo,
    required this.hi,
    required this.display,
  });

  final String label;
  final double Function(StatsSummary) value;
  final double lo;
  final double hi;
  final String Function(StatsSummary) display;

  double normalize(StatsSummary s) {
    final v = value(s);
    if (hi == lo) return 0.0;
    return ((v - lo) / (hi - lo)).clamp(0.0, 1.0);
  }
}

/// The 6 orthogonal radar axes in order:
/// AIM hsPct 10–38, DAMAGE adr 70–175, FIGHTING kd 0.6–1.6, IMPACT acs 110–310, ENTRY fkPerRound 0.04–0.22, CONSISTENCY kastPct 55–82.
const radarAxes = [
  RadarAxis(
    label: 'AIM',
    value: _getHsPct,
    lo: 10.0,
    hi: 38.0,
    display: _displayHsPct,
  ),
  RadarAxis(
    label: 'DAMAGE',
    value: _getAdr,
    lo: 70.0,
    hi: 175.0,
    display: _displayAdr,
  ),
  RadarAxis(
    label: 'FIGHTING',
    value: _getKd,
    lo: 0.6,
    hi: 1.6,
    display: _displayKd,
  ),
  RadarAxis(
    label: 'IMPACT',
    value: _getAcs,
    lo: 110.0,
    hi: 310.0,
    display: _displayAcs,
  ),
  RadarAxis(
    label: 'ENTRY',
    value: _getFkPerRound,
    lo: 0.04,
    hi: 0.22,
    display: _displayFkPerRound,
  ),
  RadarAxis(
    label: 'CONSISTENCY',
    value: _getKastPct,
    lo: 55.0,
    hi: 82.0,
    display: _displayKastPct,
  ),
];

double _getHsPct(StatsSummary s) => s.hsPct;
String _displayHsPct(StatsSummary s) => '${s.hsPct.round()}%';

double _getAdr(StatsSummary s) => s.adr;
String _displayAdr(StatsSummary s) => '${s.adr.round()}';

double _getKd(StatsSummary s) => s.kd;
String _displayKd(StatsSummary s) => s.kd.toStringAsFixed(2);

double _getAcs(StatsSummary s) => s.acs;
String _displayAcs(StatsSummary s) => '${s.acs.round()}';

double _getFkPerRound(StatsSummary s) => s.fkPerRound;
String _displayFkPerRound(StatsSummary s) => s.fkPerRound.toStringAsFixed(2);

double _getKastPct(StatsSummary s) => s.kastPct;
String _displayKastPct(StatsSummary s) => '${s.kastPct.round()}%';

/// Groups lines by [key] and calculates a [StatsSummary] for each group.
Map<String, StatsSummary> groupBy(Iterable<MatchLine> lines, String Function(MatchLine) key) {
  final groups = <String, List<MatchLine>>{};
  for (final l in lines) {
    groups.putIfAbsent(key(l), () => []).add(l);
  }
  return {for (final e in groups.entries) e.key: StatsSummary.of(e.value)};
}

/// Aggregated placement and frag metrics for Deathmatch matches.
final class DeathmatchSummary {
  const DeathmatchSummary({
    required this.matches,
    required this.placedMatches,
    required this.avgPlacement,
    required this.bestPlacement,
    required this.top3,
    required this.kills,
    required this.deaths,
    required this.killsPerMatch,
  });

  final int matches;
  final int placedMatches;
  final double? avgPlacement;
  final int? bestPlacement;
  final int top3;
  final int kills;
  final int deaths;
  final double killsPerMatch;

  double get kd => kills / math.max(1, deaths);

  factory DeathmatchSummary.of(Iterable<MatchLine> lines) {
    var matches = 0, placedMatches = 0, placementSum = 0, top3 = 0;
    var kills = 0, deaths = 0;
    int? bestPlacement;

    for (final l in lines) {
      matches++;
      kills += l.kills;
      deaths += l.deaths;
      final p = l.placement;
      if (p != null) {
        placedMatches++;
        placementSum += p;
        if (bestPlacement == null || p < bestPlacement) bestPlacement = p;
        if (p <= 3) top3++;
      }
    }

    return DeathmatchSummary(
      matches: matches,
      placedMatches: placedMatches,
      avgPlacement: placedMatches == 0 ? null : placementSum / placedMatches,
      bestPlacement: bestPlacement,
      top3: top3,
      kills: kills,
      deaths: deaths,
      killsPerMatch: matches == 0 ? 0 : kills / matches,
    );
  }
}
