import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../common/account_cache.dart';
import '../common/json_cache.dart';
import '../common/providers.dart';
import '../riot/providers.dart';
import 'model.dart';

final class StatsView {
  const StatsView({
    required this.lines,
    required this.loaded,
    required this.total,
    this.error,
  });

  /// Newest first.
  final List<MatchLine> lines;
  final int loaded;
  final int total;
  final Object? error;
}

final class _QueueHistory {
  _QueueHistory({required this.fetchedAt, required this.ids, required this.starts});
  final DateTime fetchedAt;
  final List<String> ids;
  final List<int> starts; // ms
}

/// Match-details requests in flight, so overlapping queries (this act and all matches) send each one once.
final _matchRequestsProvider = Provider<Map<String, Future<Object?>>>((_) => {});

final statsProvider = AsyncNotifierProvider.family<StatsController, StatsView?, StatsQuery>(StatsController.new);

/// Default query: competitive in the current act, or last 20 matches if no act is known.
StatsQuery defaultStatsQuery(Catalog? catalog, DateTime now) {
  final act = catalog?.actAt(now);
  return StatsQuery(
    StatsQueue.competitive,
    act != null ? ActRange(act.id) : const RecentRange(20),
  );
}

class StatsController extends AsyncNotifier<StatsView?> {
  StatsController(this.query);
  final StatsQuery query;

  static const cooldown = Duration(seconds: 30);
  /// Unlike the other Riot data, history changes every time you play, so it refetches on its own after this.
  /// Pull to refresh on Profile or Stats refetches at once.
  static const historyMaxAge = Duration(hours: 6);
  static const maxMatchesHardCap = 200;
  /// One match-details request per gap. 3 every 150 ms hit a 429 after about 60 requests on a real account.
  static Duration requestGap = const Duration(seconds: 1);

  DateTime? _lastFetchedHistory;
  bool _forceHistoryRefetch = false;

  JsonCache get _cache => JsonCache(File('${ref.read(filesDirProvider)}/${AccountCache.matches.file}'));
  DateTime _now() => ref.read(clockProvider)();

  @override
  Future<StatsView?> build() async {
    final session = ref.watch(authProvider);
    if (session is! SignedIn) return null;
    final puuid = session.account.puuid.value;

    final (cachedLines, cachedHistory) = await _loadCache(puuid);

    final client = ref.read(riotClientProvider);
    final inFlight = ref.read(_matchRequestsProvider);
    final catalog = await ref.watch(catalogProvider.future);
    final act = query.range is ActRange ? catalog.acts[(query.range as ActRange).actId] : null;

    final hist = cachedHistory[query.queue.id];
    final reuseHistory = !_forceHistoryRefetch &&
        hist != null &&
        _now().difference(hist.fetchedAt) < historyMaxAge;
    _forceHistoryRefetch = false;

    Object? historyError;
    final List<String> ids;
    final List<int> starts;

    if (reuseHistory) {
      ids = List<String>.from(hist.ids);
      starts = List<int>.from(hist.starts);
    } else {
      ids = <String>[];
      starts = <int>[];
      var startIndex = 0;
      var totalAvailable = 0;

      while (startIndex < maxMatchesHardCap) {
        final endIndex = math.min(startIndex + 20, maxMatchesHardCap);
        final path =
            '/match-history/v1/history/{puuid}?startIndex=$startIndex&endIndex=$endIndex&queue=${query.queue.id}';
        final Object? raw;
        try {
          raw = await client.get(path);
        } catch (e) {
          if (hist == null) return StatsView(lines: const [], loaded: 0, total: 0, error: e);
          historyError = e;
          ids..clear()..addAll(hist.ids);
          starts..clear()..addAll(hist.starts);
          break;
        }
        if (raw is! Map<String, dynamic>) break;

        totalAvailable = (raw['Total'] as num?)?.toInt() ?? 0;
        final historyList = (raw['History'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
        if (historyList.isEmpty) break;

        var stopForAct = false;
        for (final item in historyList) {
          final matchId = item['MatchID'] as String?;
          final startTime = (item['GameStartTime'] as num?)?.toInt() ?? 0;
          if (matchId == null) continue;
          ids.add(matchId);
          starts.add(startTime);

          if (act != null) {
            final startDt = DateTime.fromMillisecondsSinceEpoch(startTime, isUtc: true);
            if (startDt.isBefore(act.start)) {
              stopForAct = true;
              break;
            }
          }
          if (query.range is RecentRange && ids.length >= (query.range as RecentRange).count) {
            break;
          }
        }

        if (stopForAct) break;
        if (query.range is RecentRange && ids.length >= (query.range as RecentRange).count) break;
        if (historyList.length < 20 || ids.length >= totalAvailable) break;

        startIndex += 20;
      }

      if (historyError == null) {
        cachedHistory[query.queue.id] = _QueueHistory(fetchedAt: _now(), ids: ids, starts: starts);
        _lastFetchedHistory = _now();
      }
    }

    // Determine target match IDs for this query
    final List<String> targetIds;
    if (query.range is RecentRange) {
      final targetCount = (query.range as RecentRange).count;
      targetIds = ids.take(targetCount).toList();
    } else if (act != null) {
      targetIds = <String>[];
      for (var i = 0; i < ids.length; i++) {
        final startDt = DateTime.fromMillisecondsSinceEpoch(starts[i], isUtc: true);
        if (!startDt.isBefore(act.start) && startDt.isBefore(act.end)) {
          targetIds.add(ids[i]);
        }
      }
    } else {
      targetIds = ids;
    }

    // Riot lists only about 30 days of matches, so act and all-time views read every stored line of the queue,
    // including ones Riot no longer lists.
    List<MatchLine> currentViewLines() {
      final result = switch (query.range) {
        RecentRange() => [for (final id in targetIds) ?cachedLines[id]],
        _ => [
            for (final l in cachedLines.values)
              if (l.queueId == query.queue.id &&
                  (act == null || (!l.start.isBefore(act.start) && l.start.isBefore(act.end))))
                l,
          ],
      };
      result.sort((a, b) => b.start.compareTo(a.start));
      return result;
    }

    final missingIds = [for (final id in targetIds) if (!cachedLines.containsKey(id)) id];
    var loaded = targetIds.length - missingIds.length;
    final total = targetIds.length;

    if (missingIds.isEmpty) {
      await _saveCache(puuid, cachedLines, cachedHistory);
      return StatsView(lines: currentViewLines(), loaded: loaded, total: total, error: historyError);
    }

    Object? fetchError;
    for (var i = 0; i < missingIds.length; i++) {
      if (i > 0 && requestGap > Duration.zero) await Future<void>.delayed(requestGap);
      final id = missingIds[i];
      try {
        final raw = await (inFlight[id] ??= client.get('/match-details/v1/matches/$id').whenComplete(() {
          inFlight.remove(id);
        }));
        if (raw is Map<String, dynamic>) {
          final line = parseMatch(raw, puuid);
          if (line != null) cachedLines[id] = line;
        }
        loaded++;
        await _saveCache(puuid, cachedLines, cachedHistory);
        state = AsyncData(StatsView(lines: currentViewLines(), loaded: loaded, total: total));
      } catch (e) {
        fetchError = e;
        await _saveCache(puuid, cachedLines, cachedHistory);
        break;
      }
    }

    return StatsView(lines: currentViewLines(), loaded: loaded, total: total, error: fetchError ?? historyError);
  }

  /// Forces a history refetch respecting the 30 s cooldown.
  Future<Duration?> refresh() async {
    final last = _lastFetchedHistory;
    if (state.value != null && last != null) {
      final since = _now().difference(last);
      if (since < cooldown) return cooldown - since;
    }
    _forceHistoryRefetch = true;
    state = const AsyncLoading<StatsView?>();
    state = await AsyncValue.guard(build);
    return null;
  }

  Future<(Map<String, MatchLine>, Map<String, _QueueHistory>)> _loadCache(String currentPuuid) async {
    final cached = await _cache.read();
    if (cached == null || cached.owner != currentPuuid || cached.data is! Map) {
      return (<String, MatchLine>{}, <String, _QueueHistory>{});
    }

    final data = cached.data as Map<String, dynamic>;
    final linesData = (data['lines'] as Map?)?.cast<String, dynamic>() ?? const {};
    final lines = <String, MatchLine>{
      for (final MapEntry(:key, :value) in linesData.entries)
        if (value is Map) key: MatchLine.fromJson(value.cast<String, dynamic>()),
    };

    final historyData = (data['history'] as Map?)?.cast<String, dynamic>() ?? const {};
    final history = <String, _QueueHistory>{
      for (final MapEntry(:key, :value) in historyData.entries)
        if (value is Map)
          key: _QueueHistory(
            fetchedAt: DateTime.tryParse(value['fetchedAt'] as String? ?? '') ?? DateTime.fromMillisecondsSinceEpoch(0),
            ids: (value['ids'] as List?)?.cast<String>() ?? const [],
            starts: (value['starts'] as List?)?.map((n) => (n as num).toInt()).toList() ?? const [],
          ),
    };

    return (lines, history);
  }

  static Future<void> _writes = Future.value();

  /// Every query's controller shares matches.json, so writes queue up and merge with what is on disk first.
  Future<void> _saveCache(String puuid, Map<String, MatchLine> lines, Map<String, _QueueHistory> history) {
    final write = _writes.then((_) => _mergeAndWrite(puuid, lines, history));
    _writes = write.catchError((Object _) {});
    return write;
  }

  Future<void> _mergeAndWrite(String puuid, Map<String, MatchLine> lines, Map<String, _QueueHistory> history) async {
    final (diskLines, diskHistory) = await _loadCache(puuid);
    for (final e in diskLines.entries) {
      lines.putIfAbsent(e.key, () => e.value);
    }
    for (final e in diskHistory.entries) {
      final mine = history[e.key];
      if (mine == null || e.value.fetchedAt.isAfter(mine.fetchedAt)) history[e.key] = e.value;
    }
    final now = _now();
    await _cache.write(CacheEntry(
      owner: puuid,
      fetchedAt: now,
      expiresAt: null, // MatchLines are immutable
      data: {
        'lines': {for (final e in lines.entries) e.key: e.value.toJson()},
        'history': {
          for (final e in history.entries)
            e.key: {
              'fetchedAt': e.value.fetchedAt.toIso8601String(),
              'ids': e.value.ids,
              'starts': e.value.starts,
            },
        },
      },
    ));
  }
}
