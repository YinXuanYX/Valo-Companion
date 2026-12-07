import 'dart:convert';
import 'dart:io';

import '../common/json_cache.dart';
import 'match_detail.dart';
import 'model.dart';

/// Cached match-history query state for one queue.
final class QueueHistory {
  const QueueHistory({required this.fetchedAt, required this.ids, required this.starts});
  final DateTime fetchedAt;
  final List<String> ids;
  final List<int> starts; // ms
}

/// Per-account match archive under `<filesDir>/match_archive/<puuid>/`, kept across sign-out.
class MatchArchive {
  MatchArchive(this.filesDir, this.puuid);

  final String filesDir;
  final String puuid;

  Directory get dir => Directory('$filesDir/match_archive/$puuid');
  File get indexFile => File('${dir.path}/index.json');
  File detailFile(String matchId) => File('${dir.path}/details/$matchId.json');

  static bool _isSafeSegment(String s) =>
      s.isNotEmpty && s != '.' && s != '..' && !s.contains('/') && !s.contains('\\') && !s.contains(':');

  static Future<void> _writes = Future.value();
  static Future<void> _migrations = Future.value();

  /// Returns whether `<folder>/details/<matchId>.json` exists on disk.
  Future<bool> hasDetail(String matchId) =>
      (_isSafeSegment(puuid) && _isSafeSegment(matchId)) ? detailFile(matchId).exists() : Future.value(false);

  /// Loads a pruned [MatchDetail] from `<folder>/details/<matchId>.json`.
  /// Returns null when missing, corrupt, or from a different schema version.
  Future<MatchDetail?> loadDetail(String matchId) async {
    if (!_isSafeSegment(puuid) || !_isSafeSegment(matchId)) return null;
    try {
      return MatchDetail.fromJson(jsonDecode(await detailFile(matchId).readAsString()));
    } on Object {
      return null;
    }
  }

  /// Writes [detail] atomically to `<folder>/details/<matchId>.json`.
  Future<void> saveDetail(MatchDetail detail) {
    if (!_isSafeSegment(puuid) || !_isSafeSegment(detail.matchId)) {
      throw ArgumentError('Invalid archive path segment');
    }
    return _enqueueWrite(() => writeJsonAtomically(detailFile(detail.matchId), detail.toJson()));
  }

  /// Loads saved match lines and queue history from `<folder>/index.json`.
  /// Returns empty maps when the file is missing or corrupt.
  Future<(Map<String, MatchLine>, Map<String, QueueHistory>)> load() async {
    if (!_isSafeSegment(puuid)) return (<String, MatchLine>{}, <String, QueueHistory>{});
    try {
      return _decodeIndex(jsonDecode(await indexFile.readAsString()));
    } on Object {
      return (<String, MatchLine>{}, <String, QueueHistory>{});
    }
  }

  /// Merges [lines] and [history] with what is already on disk and writes `<folder>/index.json` atomically.
  Future<void> save(Map<String, MatchLine> lines, Map<String, QueueHistory> history) {
    if (!_isSafeSegment(puuid)) {
      throw ArgumentError.value(puuid, 'puuid', 'Invalid archive path segment');
    }
    return _enqueueWrite(() => _mergeAndWrite(lines, history, incomingWins: true));
  }

  /// Deletes the entire account folder `<filesDir>/match_archive/<puuid>/`.
  Future<void> clear() => _enqueueWrite(() async {
        if (!_isSafeSegment(puuid)) return;
        final d = dir;
        if (await d.exists()) await d.delete(recursive: true);
      });

  /// Migrates legacy `<filesDir>/matches.json` into its owner's archive folder and deletes the legacy file.
  /// Idempotent; deletes unreadable legacy files.
  static Future<void> migrateLegacy(String filesDir) async {
    final file = File('$filesDir/matches.json');
    if (!await file.exists()) return;
    final run = _migrations.then((_) => _runMigration(file, filesDir));
    _migrations = run.catchError((Object _) {});
    return run;
  }

  static Future<void> _enqueueWrite(Future<void> Function() action) {
    final write = _writes.then((_) => action());
    _writes = write.catchError((Object _) {});
    return write;
  }

  static Future<void> _runMigration(File file, String filesDir) async {
    if (!await file.exists()) return;
    final cached = await JsonCache(file).read();
    if (cached != null && _isSafeSegment(cached.owner) && cached.data is Map) {
      try {
        final (lines, history) = _decodeIndex(cached.data);
        if (lines.isNotEmpty || history.isNotEmpty) {
          final archive = MatchArchive(filesDir, cached.owner);
          await _enqueueWrite(() => archive._mergeAndWrite(lines, history, incomingWins: false));
        }
      } on Object {
        // Unreadable legacy entries: fall through to delete matches.json.
      }
    }
    if (await file.exists()) await file.delete();
  }

  Future<void> _mergeAndWrite(
    Map<String, MatchLine> lines,
    Map<String, QueueHistory> history, {
    required bool incomingWins,
  }) async {
    final (diskLines, diskHistory) = await load();
    final primaryLines = incomingWins ? lines : diskLines;
    final fallbackLines = incomingWins ? diskLines : lines;
    final mergedLines = Map<String, MatchLine>.of(primaryLines);
    for (final e in fallbackLines.entries) {
      final existing = mergedLines[e.key];
      if (existing == null || (incomingWins && existing.detail == DetailState.none && e.value.detail != DetailState.none)) {
        mergedLines[e.key] = e.value;
      }
    }

    final primaryHistory = incomingWins ? history : diskHistory;
    final fallbackHistory = incomingWins ? diskHistory : history;
    final mergedHistory = Map<String, QueueHistory>.of(primaryHistory);
    for (final e in fallbackHistory.entries) {
      final cur = mergedHistory[e.key];
      if (cur == null || e.value.fetchedAt.isAfter(cur.fetchedAt)) {
        mergedHistory[e.key] = e.value;
      }
    }

    await writeJsonAtomically(indexFile, {
      'lines': {for (final e in mergedLines.entries) e.key: e.value.toJson()},
      'history': {
        for (final e in mergedHistory.entries)
          e.key: {
            'fetchedAt': e.value.fetchedAt.toIso8601String(),
            'ids': e.value.ids,
            'starts': e.value.starts,
          },
      },
    });
  }

  static (Map<String, MatchLine>, Map<String, QueueHistory>) _decodeIndex(Object? raw) {
    if (raw is! Map) return (<String, MatchLine>{}, <String, QueueHistory>{});
    final data = raw is Map<String, dynamic> ? raw : raw.cast<String, dynamic>();

    final linesRaw = data['lines'];
    final lines = <String, MatchLine>{};
    if (linesRaw is Map) {
      for (final entry in linesRaw.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && value is Map) {
          try {
            lines[key] = MatchLine.fromJson(value is Map<String, dynamic> ? value : value.cast<String, dynamic>());
          } on Object {
            // Skip unreadable entry rather than discarding the rest of the archive.
          }
        }
      }
    }

    final historyRaw = data['history'];
    final history = <String, QueueHistory>{};
    if (historyRaw is Map) {
      for (final entry in historyRaw.entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && value is Map) {
          final fetchedAtRaw = value['fetchedAt'];
          final fetchedAt = fetchedAtRaw is String
              ? (DateTime.tryParse(fetchedAtRaw) ?? DateTime.fromMillisecondsSinceEpoch(0))
              : DateTime.fromMillisecondsSinceEpoch(0);
          final idsRaw = value['ids'];
          final startsRaw = value['starts'];
          history[key] = QueueHistory(
            fetchedAt: fetchedAt,
            ids: idsRaw is List ? [for (final id in idsRaw) if (id is String) id] : const [],
            starts: startsRaw is List ? [for (final n in startsRaw) if (n is num) n.toInt()] : const [],
          );
        }
      }
    }

    return (lines, history);
  }
}
