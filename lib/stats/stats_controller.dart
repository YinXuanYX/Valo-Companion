import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../common/providers.dart';
import '../riot/client.dart';
import '../riot/errors.dart';
import '../riot/providers.dart';
import 'archive.dart';
import 'match_detail.dart';
import 'model.dart';

final class StatsView {
  const StatsView({
    required this.lines,
    required this.loaded,
    required this.total,
    this.error,
    this.filling = false,
  });

  /// Newest first.
  final List<MatchLine> lines;
  final int loaded;
  final int total;
  final Object? error;
  final bool filling;
}

/// Match-details requests in flight, so overlapping queries and lazy detail loads send each one once.
final matchRequestsProvider = Provider<Map<String, Future<Object?>>>((_) => {});

/// Injectable delay for [StatsController.requestGap] spacing.
final delayProvider = Provider<Future<void> Function(Duration)>((_) => Future<void>.delayed);

Future<Object?> _fetchMatchDetailsRaw(
  RiotClient client,
  Map<String, Future<Object?>> inFlight,
  String matchId,
) =>
    inFlight[matchId] ??= client.get('/match-details/v1/matches/$matchId').whenComplete(() {
      inFlight.remove(matchId);
    });

Future<({MatchDetail? detail, MatchLine? line})> _parseAndSaveMatch(
  MatchArchive archive,
  String puuid,
  Map<String, dynamic> raw,
) async {
  final detail = parseMatchDetail(raw);
  if (detail != null) await archive.saveDetail(detail);
  final parsed = parseMatch(raw, puuid);
  final line = parsed != null && detail != null ? parsed.withDetail(detail, puuid) : parsed;
  return (detail: detail, line: line);
}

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

  MatchArchive _archive(String puuid) => MatchArchive(ref.read(filesDirProvider), puuid);
  DateTime _now() => ref.read(clockProvider)();

  @override
  Future<StatsView?> build() async {
    final session = ref.watch(authProvider);
    if (session is! SignedIn) return null;
    final puuid = session.account.puuid.value;

    await MatchArchive.migrateLegacy(ref.read(filesDirProvider));
    final archive = _archive(puuid);
    final (cachedLines, cachedHistory) = await archive.load();

    final client = ref.read(riotClientProvider);
    final inFlight = ref.read(matchRequestsProvider);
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
        cachedHistory[query.queue.id] = QueueHistory(fetchedAt: _now(), ids: ids, starts: starts);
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
      for (var i = 0; i < ids.length && i < starts.length; i++) {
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

    final waitGap = ref.read(delayProvider);
    final missingIds = [for (final id in targetIds) if (!cachedLines.containsKey(id)) id];
    var loaded = targetIds.length - missingIds.length;
    final total = targetIds.length;

    var sentRequest = false;
    var saved = false;
    Object? fetchError;
    for (var i = 0; i < missingIds.length; i++) {
      if (sentRequest && requestGap > Duration.zero) {
        await waitGap(requestGap);
        if (!ref.mounted) return null;
      }
      sentRequest = true;
      final id = missingIds[i];
      try {
        final raw = await _fetchMatchDetailsRaw(client, inFlight, id);
        if (!ref.mounted) return null;
        if (raw is Map<String, dynamic>) {
          final (:detail, :line) = await _parseAndSaveMatch(archive, puuid, raw);
          if (!ref.mounted) return null;
          if (line != null) cachedLines[id] = line;
        }
        loaded++;
        await _saveCache(puuid, cachedLines, cachedHistory);
        saved = true;
        if (!ref.mounted) return null;
        if (i < missingIds.length - 1) {
          state = AsyncData(StatsView(lines: currentViewLines(), loaded: loaded, total: total));
        }
      } catch (e) {
        fetchError = e;
        if (ref.mounted) {
          await _saveCache(puuid, cachedLines, cachedHistory);
          saved = true;
        }
        break;
      }
    }

    if (fetchError == null && historyError == null) {
      final queueLines = [
        for (final l in cachedLines.values)
          if (l.queueId == query.queue.id) l,
      ]..sort((a, b) => b.start.compareTo(a.start));
      final fillTargets = [
        for (final l in queueLines.take(20))
          // A saved line without myTier predates it; its detail file fills it in with no request.
          if (l.detail == DetailState.none || (l.detail == DetailState.saved && l.myTier == null)) l,
      ];

      if (fillTargets.isNotEmpty) {
        state = AsyncData(StatsView(lines: currentViewLines(), loaded: loaded, total: total, filling: true));
      }

      Future<bool> saveAndEmitFilling() async {
        await _saveCache(puuid, cachedLines, cachedHistory);
        saved = true;
        if (!ref.mounted) return false;
        state = AsyncData(StatsView(lines: currentViewLines(), loaded: loaded, total: total, filling: true));
        return true;
      }

      for (final l in fillTargets) {
        final id = l.matchId;
        if (await archive.hasDetail(id)) {
          if (!ref.mounted) return null;
          final onDisk = await archive.loadDetail(id);
          if (!ref.mounted) return null;
          if (onDisk != null) {
            cachedLines[id] = l.withDetail(onDisk, puuid);
            if (!await saveAndEmitFilling()) return null;
            continue;
          }
        }

        if (sentRequest && requestGap > Duration.zero) {
          await waitGap(requestGap);
          if (!ref.mounted) return null;
        }
        sentRequest = true;

        try {
          final raw = await _fetchMatchDetailsRaw(client, inFlight, id);
          if (!ref.mounted) return null;
          if (raw is Map<String, dynamic>) {
            final (:detail, :line) = await _parseAndSaveMatch(archive, puuid, raw);
            if (!ref.mounted) return null;
            if (line != null) {
              cachedLines[id] = line;
            } else if (detail != null) {
              cachedLines[id] = l.withDetail(detail, puuid);
            }
          }
          if (!await saveAndEmitFilling()) return null;
        } on Object catch (e) {
          if (e is RiotHttpError && e.status == 404) {
            if (!ref.mounted) return null;
            cachedLines[id] = l.withDetailState(DetailState.gone);
            if (!await saveAndEmitFilling()) return null;
            continue;
          }
          fetchError = e;
          if (ref.mounted) {
            await _saveCache(puuid, cachedLines, cachedHistory);
            saved = true;
          }
          break;
        }
      }
    }

    if (!saved) {
      await _saveCache(puuid, cachedLines, cachedHistory);
      if (!ref.mounted) return null;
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
    final next = await AsyncValue.guard(build);
    if (ref.mounted) state = next;
    return null;
  }

  /// Every query's controller shares one archive per account; [MatchArchive.save] queues and merges writes.
  Future<void> _saveCache(String puuid, Map<String, MatchLine> lines, Map<String, QueueHistory> history) =>
      _archive(puuid).save(lines, history);
}

/// Result of loading a match's pruned detail on demand.
sealed class MatchDetailResult {
  const MatchDetailResult();
}

final class DetailLoaded extends MatchDetailResult {
  const DetailLoaded(this.detail);
  final MatchDetail detail;

  @override
  bool operator ==(Object other) => identical(this, other) || other is DetailLoaded && other.detail == detail;

  @override
  int get hashCode => detail.hashCode;
}

final class DetailGone extends MatchDetailResult {
  const DetailGone(this.line);
  final MatchLine? line;

  @override
  bool operator ==(Object other) => identical(this, other) || other is DetailGone && other.line == line;

  @override
  int get hashCode => line.hashCode;
}

/// Loads one match's pruned detail from [MatchArchive], or fetches it once from Riot if not yet archived.
final matchDetailProvider = FutureProvider.autoDispose.family<MatchDetailResult, String>((ref, matchId) async {
  final session = ref.watch(authProvider);
  if (session is! SignedIn) throw StateError('Not signed in');
  final puuid = session.account.puuid.value;

  final filesDir = ref.read(filesDirProvider);
  final client = ref.read(riotClientProvider);
  final inFlight = ref.read(matchRequestsProvider);

  final archive = MatchArchive(filesDir, puuid);
  final cached = await archive.loadDetail(matchId);
  if (cached != null) return DetailLoaded(cached);

  final (lines, _) = await archive.load();
  final line = lines[matchId];
  if (line != null && line.detail == DetailState.gone) {
    return DetailGone(line);
  }

  try {
    final raw = await _fetchMatchDetailsRaw(client, inFlight, matchId);
    if (raw is! Map<String, dynamic>) throw const FormatException('Invalid match detail payload');
    final (:detail, line: parsedLine) = await _parseAndSaveMatch(archive, puuid, raw);
    if (detail == null) throw const FormatException('Empty match detail payload');
    final updated = parsedLine ?? line?.withDetail(detail, puuid);
    if (updated != null) {
      await archive.save({matchId: updated}, const {});
    }
    return DetailLoaded(detail);
  } on RiotHttpError catch (e) {
    if (e.status == 404) {
      final goneLine = line?.withDetailState(DetailState.gone);
      if (goneLine != null) {
        await archive.save({matchId: goneLine}, const {});
      }
      return DetailGone(goneLine);
    }
    rethrow;
  }
});
