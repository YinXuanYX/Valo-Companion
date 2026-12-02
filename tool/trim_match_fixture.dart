// Builds anonymized Riot-shaped match-details fixtures from real match-details payloads.
//
//   dart run tool/trim_match_fixture.dart <in.json> <out.json> --me <puuid> [--synthetic-draw]
//
// Strips unused top-level/matchInfo/player/location fields and replaces every PUUID, Riot ID, partyId, and matchId
// so committed fixtures contain no real player identifiers while remaining valid for parseMatch and parseMatchDetail.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

const _matchInfoKeys = {
  'matchId',
  'mapId',
  'queueID',
  'gameStartMillis',
  'gameLengthMillis',
  'seasonId',
  'completionState',
};

const _playerStatsKeys = {'score', 'roundsPlayed', 'kills', 'deaths', 'assists'};

void main(List<String> args) {
  String? inPath;
  String? outPath;
  String? me;
  var syntheticDraw = false;

  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--synthetic-draw') {
      syntheticDraw = true;
    } else if (arg == '--me') {
      if (i + 1 >= args.length) _usageError();
      me = args[++i];
    } else if (arg.startsWith('--me=')) {
      me = arg.substring('--me='.length);
    } else if (arg.startsWith('-')) {
      _usageError();
    } else if (inPath == null) {
      inPath = arg;
    } else if (outPath == null) {
      outPath = arg;
    } else {
      _usageError();
    }
  }

  if (inPath == null || outPath == null || me == null || me.isEmpty) {
    _usageError();
  }

  final raw = jsonDecode(File(inPath).readAsStringSync()) as Map<String, dynamic>;
  final rawPlayers = (raw['players'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
  if (!rawPlayers.any((p) => p['subject'] == me)) {
    stderr.writeln('--me PUUID not found in players[]');
    exit(1);
  }

  final puuidMap = <String, String>{};
  final nameMap = <String, ({String gameName, String tagLine})>{};
  final partyMap = <String, String>{};
  var otherNum = 2;

  for (final p in rawPlayers) {
    final subject = p['subject'] as String;
    if (subject == me) {
      puuidMap[subject] = 'puuid-1';
      nameMap[subject] = (gameName: 'Me', tagLine: 'ME1');
    } else {
      final n = otherNum++;
      puuidMap[subject] = 'p$n';
      nameMap[subject] = (gameName: 'Player$n', tagLine: 'T$n');
    }
    final party = p['partyId'] as String?;
    if (party != null && party.isNotEmpty) {
      partyMap.putIfAbsent(party, () => _partyName(partyMap.length));
    }
  }

  final outFile = File(outPath)..parent.createSync(recursive: true);
  final matchId = _baseName(outPath);

  final rawMatchInfo = raw['matchInfo'] as Map<String, dynamic>? ?? const {};
  final matchInfo = <String, Object?>{
    for (final e in rawMatchInfo.entries)
      if (_matchInfoKeys.contains(e.key)) e.key: e.key == 'matchId' ? matchId : e.value,
  };
  matchInfo['matchId'] = matchId;

  final players = <Map<String, Object?>>[
    for (final p in rawPlayers) _trimPlayer(p, puuidMap, nameMap, partyMap),
  ];

  final teams = <Map<String, Object?>>[
    for (final t in (raw['teams'] as List?)?.whereType<Map<String, dynamic>>() ?? const <Map<String, dynamic>>[])
      <String, Object?>{
        for (final e in t.entries)
          if (e.key != 'tempR') e.key: _replacePuuids(e.value, puuidMap),
      },
  ];

  var rounds = <Map<String, Object?>>[
    for (final r in (raw['roundResults'] as List?)?.whereType<Map<String, dynamic>>() ?? const <Map<String, dynamic>>[])
      _stripLocations(_replacePuuids(r, puuidMap)) as Map<String, Object?>,
  ];

  if (syntheticDraw) {
    if (teams.length != 2) {
      stderr.writeln('--synthetic-draw requires a two-team match');
      exit(1);
    }
    final teamIds = [for (final t in teams) t['teamId'] as String];
    final wins = {for (final id in teamIds) id: 0};
    int? cutCount;
    var tiedScore = 0;

    for (var i = 0; i < rounds.length; i++) {
      final winner = rounds[i]['winningTeam'] as String?;
      if (winner != null && wins.containsKey(winner)) {
        wins[winner] = wins[winner]! + 1;
      }
      final a = wins[teamIds[0]]!;
      final b = wins[teamIds[1]]!;
      if (a == b && a >= 13) {
        cutCount = i + 1;
        tiedScore = a;
      }
    }

    if (cutCount == null) {
      stderr.writeln('--synthetic-draw found no point where both teams had equal roundsWon >= 13');
      exit(1);
    }

    rounds = rounds.sublist(0, cutCount);
    for (final t in teams) {
      t['won'] = false;
      t['roundsWon'] = tiedScore;
      t['roundsPlayed'] = cutCount;
      if (t.containsKey('numPoints')) t['numPoints'] = tiedScore;
    }
    for (final p in players) {
      final stats = p['stats'] as Map<String, Object?>;
      final rp = (stats['roundsPlayed'] as num?)?.toInt() ?? 0;
      stats['roundsPlayed'] = math.min(rp, cutCount);
    }
  }

  final out = <String, Object?>{
    'matchInfo': matchInfo,
    'players': players,
    'teams': teams,
    'roundResults': rounds,
    if (raw['matchMvp'] != null) 'matchMvp': _replacePuuids(raw['matchMvp'], puuidMap),
  };

  outFile.writeAsStringSync(jsonEncode(out));
  stdout.writeln('wrote $outPath (${outFile.lengthSync()} bytes)');
}

Never _usageError() {
  stderr.writeln(
    'usage: dart run tool/trim_match_fixture.dart <in.json> <out.json> --me <puuid> [--synthetic-draw]',
  );
  exit(64);
}

String _baseName(String path) {
  final file = path.split(RegExp(r'[/\\]')).last;
  return file.endsWith('.json') ? file.substring(0, file.length - 5) : file;
}

String _partyName(int index) {
  if (index < 26) return 'party-${String.fromCharCode(97 + index)}';
  return 'party-${String.fromCharCode(97 + (index ~/ 26) - 1)}${String.fromCharCode(97 + (index % 26))}';
}

Map<String, Object?> _trimPlayer(
  Map<String, dynamic> p,
  Map<String, String> puuidMap,
  Map<String, ({String gameName, String tagLine})> nameMap,
  Map<String, String> partyMap,
) {
  final origSubject = p['subject'] as String;
  final names = nameMap[origSubject]!;
  final rawStats = p['stats'] as Map<String, dynamic>? ?? const {};
  final rawParty = p['partyId'] as String? ?? '';
  final rawTeam = p['teamId'] as String? ?? '';

  return {
    'subject': puuidMap[origSubject]!,
    'gameName': names.gameName,
    'tagLine': names.tagLine,
    'teamId': puuidMap[rawTeam] ?? rawTeam,
    'partyId': partyMap[rawParty] ?? rawParty,
    'characterId': p['characterId'] ?? '',
    'competitiveTier': p['competitiveTier'] ?? 0,
    'stats': {
      for (final e in rawStats.entries)
        if (_playerStatsKeys.contains(e.key)) e.key: e.value,
    },
  };
}

Object? _replacePuuids(Object? value, Map<String, String> puuidMap) => switch (value) {
      String s => puuidMap[s] ?? s,
      List<dynamic> l => [for (final item in l) _replacePuuids(item, puuidMap)],
      Map<String, dynamic> m => {
          for (final e in m.entries) e.key: _replacePuuids(e.value, puuidMap),
        },
      _ => value,
    };

Object? _stripLocations(Object? value) => switch (value) {
      List<dynamic> l => [for (final item in l) _stripLocations(item)],
      Map<String, dynamic> m => {
          for (final e in m.entries)
            if (!e.key.endsWith('Location') && !e.key.endsWith('Locations')) e.key: _stripLocations(e.value),
        },
      _ => value,
    };
