/// Pruned per-match detail model, parser, and compact versioned JSON serialization.
library;

enum MvpKind { none, team, match }

enum Side { attacker, defender }

enum RoundEnd { elimination, detonate, defuse, timer, surrendered, other }

enum KillKind { weapon, ability, bomb, melee, fall, other }

enum RoundPhase { firstHalf, secondHalf, overtime, surrendered }

final _uuidPattern = RegExp(r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$');

int _int(Object? v) => (v as num?)?.toInt() ?? 0;

Iterable<Map<String, dynamic>> _maps(Object? v) =>
    v is List ? v.whereType<Map<String, dynamic>>() : const [];

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

bool _inRange(int i, int length) => i >= 0 && i < length;

final class DetailPlayer {
  const DetailPlayer({
    required this.puuid,
    required this.gameName,
    required this.tagLine,
    required this.teamId,
    required this.partyId,
    required this.agentId,
    required this.tier,
    required this.score,
    required this.roundsPlayed,
    required this.kills,
    required this.deaths,
    required this.assists,
  });

  final String puuid;
  final String gameName;
  final String tagLine;
  final String teamId;
  final String partyId;
  final String agentId;
  final int tier;
  final int score;
  final int roundsPlayed;
  final int kills;
  final int deaths;
  final int assists;

  /// Null when Riot sends no name, which match-details does for every player as of 2026-12.
  String? get riotId => gameName.isEmpty ? null : '$gameName#$tagLine';

  Map<String, Object?> _toJson() => {
        'id': puuid,
        'n': gameName,
        't': tagLine,
        'tm': teamId,
        'pt': partyId,
        'a': agentId,
        'r': tier,
        's': score,
        'rp': roundsPlayed,
        'k': kills,
        'd': deaths,
        'as': assists,
      };

  static DetailPlayer? _fromJson(Object? json) {
    if (json is! Map<Object?, Object?>) return null;
    if (json case {
      'id': final String puuid,
      'n': final String gameName,
      't': final String tagLine,
      'tm': final String teamId,
      'pt': final String partyId,
      'a': final String agentId,
      'r': final int tier,
      's': final int score,
      'rp': final int roundsPlayed,
      'k': final int kills,
      'd': final int deaths,
      'as': final int assists,
    }) {
      return DetailPlayer(
        puuid: puuid,
        gameName: gameName,
        tagLine: tagLine,
        teamId: teamId,
        partyId: partyId,
        agentId: agentId,
        tier: tier,
        score: score,
        roundsPlayed: roundsPlayed,
        kills: kills,
        deaths: deaths,
        assists: assists,
      );
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DetailPlayer &&
          other.puuid == puuid &&
          other.gameName == gameName &&
          other.tagLine == tagLine &&
          other.teamId == teamId &&
          other.partyId == partyId &&
          other.agentId == agentId &&
          other.tier == tier &&
          other.score == score &&
          other.roundsPlayed == roundsPlayed &&
          other.kills == kills &&
          other.deaths == deaths &&
          other.assists == assists;

  @override
  int get hashCode => Object.hash(
        puuid,
        gameName,
        tagLine,
        teamId,
        partyId,
        agentId,
        tier,
        score,
        roundsPlayed,
        kills,
        deaths,
        assists,
      );
}

final class TeamResult {
  const TeamResult({
    required this.teamId,
    required this.won,
    required this.roundsWon,
    required this.numPoints,
    this.mvp,
  });

  final String teamId;
  final bool won;
  final int roundsWon;
  final int numPoints;
  final int? mvp;

  Map<String, Object?> _toJson() => {
        'id': teamId,
        'w': won,
        'rw': roundsWon,
        'np': numPoints,
        if (mvp != null) 'm': mvp,
      };

  static TeamResult? _fromJson(Object? json, int playerCount) {
    if (json is! Map<Object?, Object?>) return null;
    if (json case {
      'id': final String teamId,
      'w': final bool won,
      'rw': final int roundsWon,
      'np': final int numPoints,
    }) {
      final rawMvp = json['m'];
      if (rawMvp != null && (rawMvp is! int || !_inRange(rawMvp, playerCount))) return null;
      return TeamResult(
        teamId: teamId,
        won: won,
        roundsWon: roundsWon,
        numPoints: numPoints,
        mvp: rawMvp as int?,
      );
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TeamResult &&
          other.teamId == teamId &&
          other.won == won &&
          other.roundsWon == roundsWon &&
          other.numPoints == numPoints &&
          other.mvp == mvp;

  @override
  int get hashCode => Object.hash(teamId, won, roundsWon, numPoints, mvp);
}

final class Kill {
  const Kill({
    required this.ms,
    required this.killer,
    required this.victim,
    this.assists = const [],
    this.item,
    required this.kind,
  });

  final int ms;
  final int killer;
  final int victim;
  final List<int> assists;
  final int? item;
  final KillKind kind;

  List<Object?> _toJson() => [ms, killer, victim, assists, item, kind.index];

  static Kill? _fromJson(Object? json, int playerCount, int itemCount) {
    if (json is! List<Object?> || json.length != 6) return null;
    final ms = json[0];
    final killer = json[1];
    final victim = json[2];
    final rawAssists = json[3];
    final item = json[4];
    final kindIdx = json[5];
    if (ms is! int || killer is! int || victim is! int || rawAssists is! List<Object?> || kindIdx is! int) {
      return null;
    }
    if (!_inRange(killer, playerCount) || !_inRange(victim, playerCount) || !_inRange(kindIdx, KillKind.values.length)) {
      return null;
    }
    if (item != null && (item is! int || !_inRange(item, itemCount))) return null;

    final assists = <int>[];
    for (final a in rawAssists) {
      if (a is! int || !_inRange(a, playerCount)) return null;
      assists.add(a);
    }
    return Kill(
      ms: ms,
      killer: killer,
      victim: victim,
      assists: assists.isEmpty ? const [] : List<int>.unmodifiable(assists),
      item: item as int?,
      kind: KillKind.values[kindIdx],
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Kill &&
          other.ms == ms &&
          other.killer == killer &&
          other.victim == victim &&
          _listEquals(other.assists, assists) &&
          other.item == item &&
          other.kind == kind;

  @override
  int get hashCode => Object.hash(ms, killer, victim, Object.hashAll(assists), item, kind);
}

final class RoundStat {
  const RoundStat({
    required this.player,
    required this.damage,
    required this.headshots,
    required this.bodyshots,
    required this.legshots,
    required this.score,
    required this.loadout,
    required this.spent,
    this.weapon,
  });

  final int player;
  final int damage;
  final int headshots;
  final int bodyshots;
  final int legshots;
  final int score;
  final int loadout;
  final int spent;
  final int? weapon;

  List<Object?> _toJson() => [player, damage, headshots, bodyshots, legshots, score, loadout, spent, weapon];

  static RoundStat? _fromJson(Object? json, int playerCount, int itemCount) {
    if (json is! List<Object?> || json.length != 9) return null;
    final player = json[0];
    final damage = json[1];
    final headshots = json[2];
    final bodyshots = json[3];
    final legshots = json[4];
    final score = json[5];
    final loadout = json[6];
    final spent = json[7];
    final weapon = json[8];
    if (player is! int ||
        damage is! int ||
        headshots is! int ||
        bodyshots is! int ||
        legshots is! int ||
        score is! int ||
        loadout is! int ||
        spent is! int) {
      return null;
    }
    if (!_inRange(player, playerCount)) return null;
    if (weapon != null && (weapon is! int || !_inRange(weapon, itemCount))) return null;
    return RoundStat(
      player: player,
      damage: damage,
      headshots: headshots,
      bodyshots: bodyshots,
      legshots: legshots,
      score: score,
      loadout: loadout,
      spent: spent,
      weapon: weapon as int?,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is RoundStat &&
          other.player == player &&
          other.damage == damage &&
          other.headshots == headshots &&
          other.bodyshots == bodyshots &&
          other.legshots == legshots &&
          other.score == score &&
          other.loadout == loadout &&
          other.spent == spent &&
          other.weapon == weapon;

  @override
  int get hashCode => Object.hash(player, damage, headshots, bodyshots, legshots, score, loadout, spent, weapon);
}

final class Plant {
  const Plant({required this.ms, required this.site, required this.player});

  final int ms;
  final String site;
  final int player;

  Map<String, Object?> _toJson() => {'t': ms, 's': site, 'p': player};

  static Plant? _fromJson(Object? json, int playerCount) {
    if (json is! Map<Object?, Object?>) return null;
    if (json case {'t': final int ms, 's': final String site, 'p': final int player}) {
      if (!_inRange(player, playerCount)) return null;
      return Plant(ms: ms, site: site, player: player);
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Plant && other.ms == ms && other.site == site && other.player == player;

  @override
  int get hashCode => Object.hash(ms, site, player);
}

final class Defuse {
  const Defuse({required this.ms, required this.player});

  final int ms;
  final int player;

  Map<String, Object?> _toJson() => {'t': ms, 'p': player};

  static Defuse? _fromJson(Object? json, int playerCount) {
    if (json is! Map<Object?, Object?>) return null;
    if (json case {'t': final int ms, 'p': final int player}) {
      if (!_inRange(player, playerCount)) return null;
      return Defuse(ms: ms, player: player);
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is Defuse && other.ms == ms && other.player == player;

  @override
  int get hashCode => Object.hash(ms, player);
}

final class Round {
  const Round({
    required this.number,
    required this.winningTeam,
    this.winningSide,
    required this.end,
    this.plant,
    this.defuse,
    required this.kills,
    required this.stats,
  });

  final int number;
  final String winningTeam;
  final Side? winningSide;
  final RoundEnd end;
  final Plant? plant;
  final Defuse? defuse;
  final List<Kill> kills;
  final List<RoundStat> stats;

  /// Attacking team id for two-team matches (`Red`/`Blue`), derived from [winningTeam] and [winningSide].
  String? get attackingTeam => switch (winningSide) {
        Side.attacker => winningTeam.isEmpty ? null : winningTeam,
        Side.defender => switch (winningTeam) {
            'Red' => 'Blue',
            'Blue' => 'Red',
            _ => null,
          },
        null => null,
      };

  Map<String, Object?> _toJson() => {
        'n': number,
        'w': winningTeam,
        if (winningSide != null) 'ws': winningSide!.index,
        'e': end.index,
        if (plant != null) 'pl': plant!._toJson(),
        if (defuse != null) 'df': defuse!._toJson(),
        'k': [for (final k in kills) k._toJson()],
        'st': [for (final s in stats) s._toJson()],
      };

  static Round? _fromJson(Object? json, int playerCount, int itemCount) {
    if (json is! Map<Object?, Object?>) return null;
    if (json case {
      'n': final int number,
      'w': final String winningTeam,
      'e': final int endIdx,
      'k': final List<Object?> rawKills,
      'st': final List<Object?> rawStats,
    }) {
      if (!_inRange(endIdx, RoundEnd.values.length)) return null;

      final rawSide = json['ws'];
      if (rawSide != null && (rawSide is! int || !_inRange(rawSide, Side.values.length))) return null;
      final winningSide = rawSide == null ? null : Side.values[rawSide as int];

      Plant? plant;
      if (json['pl'] case final rawPlant?) {
        plant = Plant._fromJson(rawPlant, playerCount);
        if (plant == null) return null;
      }

      Defuse? defuse;
      if (json['df'] case final rawDefuse?) {
        defuse = Defuse._fromJson(rawDefuse, playerCount);
        if (defuse == null) return null;
      }

      final kills = <Kill>[];
      for (final rk in rawKills) {
        final k = Kill._fromJson(rk, playerCount, itemCount);
        if (k == null) return null;
        kills.add(k);
      }

      final stats = <RoundStat>[];
      for (final rs in rawStats) {
        final s = RoundStat._fromJson(rs, playerCount, itemCount);
        if (s == null) return null;
        stats.add(s);
      }

      return Round(
        number: number,
        winningTeam: winningTeam,
        winningSide: winningSide,
        end: RoundEnd.values[endIdx],
        plant: plant,
        defuse: defuse,
        kills: kills.isEmpty ? const [] : List<Kill>.unmodifiable(kills),
        stats: stats.isEmpty ? const [] : List<RoundStat>.unmodifiable(stats),
      );
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Round &&
          other.number == number &&
          other.winningTeam == winningTeam &&
          other.winningSide == winningSide &&
          other.end == end &&
          other.plant == plant &&
          other.defuse == defuse &&
          _listEquals(other.kills, kills) &&
          _listEquals(other.stats, stats);

  @override
  int get hashCode => Object.hash(
        number,
        winningTeam,
        winningSide,
        end,
        plant,
        defuse,
        Object.hashAll(kills),
        Object.hashAll(stats),
      );
}

final class MatchDetail {
  const MatchDetail({
    required this.matchId,
    required this.mapId,
    required this.queueId,
    required this.start,
    required this.durationMs,
    required this.completionState,
    required this.players,
    required this.teams,
    this.matchMvp,
    required this.items,
    required this.rounds,
  });

  final String matchId;
  final String mapId;
  final String queueId;
  final DateTime start;
  final int durationMs;
  final String completionState;
  final List<DetailPlayer> players;
  final List<TeamResult> teams;
  final int? matchMvp;
  final List<String> items;
  final List<Round> rounds;

  int? indexOf(String puuid) {
    for (var i = 0; i < players.length; i++) {
      if (players[i].puuid == puuid) return i;
    }
    return null;
  }

  bool get isTwoTeam => teams.length == 2;

  MvpKind mvpOf(int player) {
    if (matchMvp == player) return MvpKind.match;
    if (isTwoTeam && teams.any((t) => t.mvp == player)) return MvpKind.team;
    return MvpKind.none;
  }

  int? get lobbyAvgTier {
    var sum = 0;
    var count = 0;
    for (final p in players) {
      if (p.tier > 0) {
        sum += p.tier;
        count++;
      }
    }
    return count == 0 ? null : (sum / count).round();
  }

  List<RoundPhase> get phases {
    if (!isTwoTeam) {
      return List<RoundPhase>.unmodifiable(List<RoundPhase>.filled(rounds.length, RoundPhase.firstHalf));
    }

    String? attackerOf(Round r) {
      final atk = r.attackingTeam;
      if (atk != null) return atk;
      // Fallback for non-Red/Blue two-team synthetic matches.
      if (r.winningSide == Side.defender && r.winningTeam.isNotEmpty) {
        for (final t in teams) {
          if (t.teamId != r.winningTeam) return t.teamId;
        }
      }
      return null;
    }

    final result = List<RoundPhase>.filled(rounds.length, RoundPhase.firstHalf);
    final played = <int>[];
    for (var i = 0; i < rounds.length; i++) {
      if (rounds[i].end == RoundEnd.surrendered) {
        result[i] = RoundPhase.surrendered;
      } else {
        played.add(i);
      }
    }
    if (played.isEmpty) return List<RoundPhase>.unmodifiable(result);

    final firstAtk = attackerOf(rounds[played.first]);
    int? switchAt;
    if (firstAtk != null) {
      for (var k = 1; k < played.length; k++) {
        final atk = attackerOf(rounds[played[k]]);
        if (atk != null && atk != firstAtk) {
          switchAt = k;
          break;
        }
      }
    }
    if (switchAt != null) {
      final halfLen = switchAt;
      for (var k = halfLen; k < played.length; k++) {
        result[played[k]] = k < halfLen * 2 ? RoundPhase.secondHalf : RoundPhase.overtime;
      }
    }
    return List<RoundPhase>.unmodifiable(result);
  }

  Map<String, Object?> toJson() => {
        'v': 1,
        'id': matchId,
        'map': mapId,
        'q': queueId,
        's': start.toIso8601String(),
        'd': durationMs,
        'cs': completionState,
        'p': [for (final p in players) p._toJson()],
        't': [for (final t in teams) t._toJson()],
        if (matchMvp != null) 'm': matchMvp,
        'i': items,
        'r': [for (final r in rounds) r._toJson()],
      };

  static MatchDetail? fromJson(Object? json) {
    if (json is! Map<Object?, Object?>) return null;
    final version = json['v'];
    if (version is! int || version != 1) return null;
    if (json case {
      'id': final String matchId,
      'map': final String mapId,
      'q': final String queueId,
      's': final String startRaw,
      'd': final int durationMs,
      'cs': final String completionState,
      'p': final List<Object?> rawPlayers,
      't': final List<Object?> rawTeams,
      'i': final List<Object?> rawItems,
      'r': final List<Object?> rawRounds,
    }) {
      final start = DateTime.tryParse(startRaw);
      if (start == null) return null;

      final players = <DetailPlayer>[];
      for (final rp in rawPlayers) {
        final p = DetailPlayer._fromJson(rp);
        if (p == null) return null;
        players.add(p);
      }

      final rawMatchMvp = json['m'];
      if (rawMatchMvp != null && (rawMatchMvp is! int || !_inRange(rawMatchMvp, players.length))) {
        return null;
      }

      final teams = <TeamResult>[];
      for (final rt in rawTeams) {
        final t = TeamResult._fromJson(rt, players.length);
        if (t == null) return null;
        teams.add(t);
      }

      final items = <String>[];
      for (final ri in rawItems) {
        if (ri is! String) return null;
        items.add(ri);
      }

      final rounds = <Round>[];
      for (final rr in rawRounds) {
        final r = Round._fromJson(rr, players.length, items.length);
        if (r == null) return null;
        rounds.add(r);
      }

      return MatchDetail(
        matchId: matchId,
        mapId: mapId,
        queueId: queueId,
        start: start,
        durationMs: durationMs,
        completionState: completionState,
        players: players.isEmpty ? const [] : List<DetailPlayer>.unmodifiable(players),
        teams: teams.isEmpty ? const [] : List<TeamResult>.unmodifiable(teams),
        matchMvp: rawMatchMvp as int?,
        items: items.isEmpty ? const [] : List<String>.unmodifiable(items),
        rounds: rounds.isEmpty ? const [] : List<Round>.unmodifiable(rounds),
      );
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MatchDetail &&
          other.matchId == matchId &&
          other.mapId == mapId &&
          other.queueId == queueId &&
          other.start == start &&
          other.durationMs == durationMs &&
          other.completionState == completionState &&
          _listEquals(other.players, players) &&
          _listEquals(other.teams, teams) &&
          other.matchMvp == matchMvp &&
          _listEquals(other.items, items) &&
          _listEquals(other.rounds, rounds);

  @override
  int get hashCode => Object.hash(
        matchId,
        mapId,
        queueId,
        start,
        durationMs,
        completionState,
        Object.hashAll(players),
        Object.hashAll(teams),
        matchMvp,
        Object.hashAll(items),
        Object.hashAll(rounds),
      );
}

/// Parses a Riot `match-details` payload into a pruned [MatchDetail]. Returns null if [raw] has no players.
MatchDetail? parseMatchDetail(Map<String, dynamic> raw) {
  final players = <DetailPlayer>[];
  final playerIndex = <String, int>{};

  for (final p in _maps(raw['players'])) {
    final puuid = p['subject'];
    if (puuid is! String || puuid.isEmpty || playerIndex.containsKey(puuid)) continue;
    final stats = p['stats'] as Map<String, dynamic>? ?? const {};
    playerIndex[puuid] = players.length;
    players.add(DetailPlayer(
      puuid: puuid,
      gameName: (p['gameName'] as String?) ?? '',
      tagLine: (p['tagLine'] as String?) ?? '',
      teamId: (p['teamId'] as String?) ?? '',
      partyId: (p['partyId'] as String?) ?? '',
      agentId: (p['characterId'] as String?) ?? '',
      tier: _int(p['competitiveTier']),
      score: _int(stats['score']),
      roundsPlayed: _int(stats['roundsPlayed']),
      kills: _int(stats['kills']),
      deaths: _int(stats['deaths']),
      assists: _int(stats['assists']),
    ));
  }
  if (players.isEmpty) return null;

  final matchInfo = raw['matchInfo'] as Map<String, dynamic>? ?? const {};
  final matchId = (matchInfo['matchId'] ?? raw['matchId'] ?? '') as String;
  final mapId = (matchInfo['mapId'] as String?) ?? '';
  final queueId = (matchInfo['queueID'] ?? matchInfo['queueId'] ?? '') as String;
  final start = DateTime.fromMillisecondsSinceEpoch(_int(matchInfo['gameStartMillis']), isUtc: true);
  final durationMs = _int(matchInfo['gameLengthMillis']);
  final completionState = (matchInfo['completionState'] as String?) ?? '';

  final teams = <TeamResult>[
    for (final t in _maps(raw['teams']))
      TeamResult(
        teamId: (t['teamId'] as String?) ?? '',
        won: t['won'] == true,
        roundsWon: _int(t['roundsWon']),
        numPoints: _int(t['numPoints']),
        mvp: t['mvp'] is String ? playerIndex[t['mvp'] as String] : null,
      ),
  ];

  final matchMvp = raw['matchMvp'] is String ? playerIndex[raw['matchMvp'] as String] : null;

  final items = <String>[];
  final itemIndex = <String, int>{};
  int? poolItem(Object? value) {
    if (value is! String || value.isEmpty) return null;
    final normalized = _uuidPattern.hasMatch(value) ? value.toLowerCase() : value;
    return itemIndex.putIfAbsent(normalized, () {
      items.add(normalized);
      return items.length - 1;
    });
  }

  final rounds = <Round>[];

  for (final r in _maps(raw['roundResults'])) {
    final winningSide = switch (r['winningTeamRole']) {
      'Attacker' => Side.attacker,
      'Defender' => Side.defender,
      _ => null,
    };
    final end = switch (r['roundResultCode']) {
      'Elimination' => RoundEnd.elimination,
      'Detonate' => RoundEnd.detonate,
      'Defuse' => RoundEnd.defuse,
      '' => RoundEnd.timer,
      'Surrendered' => RoundEnd.surrendered,
      _ => RoundEnd.other,
    };

    final planterId = r['bombPlanter'];
    final planter = planterId is String && planterId.isNotEmpty ? playerIndex[planterId] : null;
    final plant = planter == null
        ? null
        : Plant(
            ms: _int(r['plantRoundTime']),
            site: (r['plantSite'] as String?) ?? '',
            player: planter,
          );

    final defuserId = r['bombDefuser'];
    final defuser = defuserId is String && defuserId.isNotEmpty ? playerIndex[defuserId] : null;
    final defuse = defuser == null
        ? null
        : Defuse(
            ms: _int(r['defuseRoundTime']),
            player: defuser,
          );

    final economies = <String, Map<String, dynamic>>{};
    for (final pe in _maps(r['playerEconomies'])) {
      final subject = pe['subject'];
      if (subject is String && subject.isNotEmpty) {
        economies[subject] = pe;
      }
    }

    final kills = <Kill>[];
    final stats = <RoundStat>[];
    final seenStatPlayers = <int>{};

    for (final ps in _maps(r['playerStats'])) {
      for (final k in _maps(ps['kills'])) {
        final killer = k['killer'] is String ? playerIndex[k['killer'] as String] : null;
        final victim = k['victim'] is String ? playerIndex[k['victim'] as String] : null;
        if (killer == null || victim == null) continue;

        final assists = <int>[];
        for (final a in (k['assistants'] as List?) ?? const <Object?>[]) {
          final puuid = a is Map ? (a['assistant'] ?? a['subject']) : a;
          if (puuid is String) {
            final idx = playerIndex[puuid];
            if (idx != null) assists.add(idx);
          }
        }

        final fd = k['finishingDamage'] as Map<String, dynamic>?;
        final kind = switch (fd?['damageType']) {
          'Weapon' => KillKind.weapon,
          'Ability' => KillKind.ability,
          'Bomb' => KillKind.bomb,
          'Melee' => KillKind.melee,
          'Fall' => KillKind.fall,
          _ => KillKind.other,
        };

        kills.add(Kill(
          ms: _int(k['roundTime']),
          killer: killer,
          victim: victim,
          assists: assists.isEmpty ? const [] : List<int>.unmodifiable(assists),
          item: poolItem(fd?['damageItem']),
          kind: kind,
        ));
      }

      final subject = ps['subject'];
      final player = subject is String ? playerIndex[subject] : null;
      if (player == null) continue;
      seenStatPlayers.add(player);

      var damage = 0, headshots = 0, bodyshots = 0, legshots = 0;
      for (final d in _maps(ps['damage'])) {
        damage += _int(d['damage']);
        headshots += _int(d['headshots']);
        bodyshots += _int(d['bodyshots']);
        legshots += _int(d['legshots']);
      }

      final econ = economies[subject] ?? (ps['economy'] as Map<String, dynamic>?);
      stats.add(RoundStat(
        player: player,
        damage: damage,
        headshots: headshots,
        bodyshots: bodyshots,
        legshots: legshots,
        score: _int(ps['score']),
        loadout: _int(econ?['loadoutValue']),
        spent: _int(econ?['spent']),
        weapon: poolItem(econ?['weapon']),
      ));
    }

    for (final entry in economies.entries) {
      final player = playerIndex[entry.key];
      if (player == null || seenStatPlayers.contains(player)) continue;
      final econ = entry.value;
      stats.add(RoundStat(
        player: player,
        damage: 0,
        headshots: 0,
        bodyshots: 0,
        legshots: 0,
        score: 0,
        loadout: _int(econ['loadoutValue']),
        spent: _int(econ['spent']),
        weapon: poolItem(econ['weapon']),
      ));
    }

    kills.sort((a, b) {
      final c = a.ms.compareTo(b.ms);
      if (c != 0) return c;
      final k = a.killer.compareTo(b.killer);
      return k != 0 ? k : a.victim.compareTo(b.victim);
    });

    rounds.add(Round(
      number: _int(r['roundNum']),
      winningTeam: (r['winningTeam'] as String?) ?? '',
      winningSide: winningSide,
      end: end,
      plant: plant,
      defuse: defuse,
      kills: kills.isEmpty ? const [] : List<Kill>.unmodifiable(kills),
      stats: stats.isEmpty ? const [] : List<RoundStat>.unmodifiable(stats),
    ));
  }

  return MatchDetail(
    matchId: matchId,
    mapId: mapId,
    queueId: queueId,
    start: start,
    durationMs: durationMs,
    completionState: completionState,
    players: List<DetailPlayer>.unmodifiable(players),
    teams: teams.isEmpty ? const [] : List<TeamResult>.unmodifiable(teams),
    matchMvp: matchMvp,
    items: items.isEmpty ? const [] : List<String>.unmodifiable(items),
    rounds: rounds.isEmpty ? const [] : List<Round>.unmodifiable(rounds),
  );
}
