import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/catalog/store.dart';
import 'package:valo_companion/common/json_cache.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/riot/errors.dart';
import 'package:valo_companion/stats/archive.dart';
import 'package:valo_companion/stats/match_detail.dart';
import 'package:valo_companion/stats/model.dart';
import 'package:valo_companion/stats/stats_controller.dart';

import '../catalog/parse_test.dart' show fixtureData, parse;
import '../support/fake_http.dart';
import '../support/temp_dir.dart';

const actVI = 'd816f426-48ea-f052-117f-9697a155b319'; // 2026-10-14 .. 2027-01-06

class _FakeCatalogNotifier extends CatalogNotifier {
  _FakeCatalogNotifier(this._catalog);
  final Catalog _catalog;

  @override
  Future<Catalog> build() async => _catalog;
}

Map<String, dynamic> fixtureMatchDetails(
  String fileName, {
  String? matchId,
  int? startMillis,
  String? queueId,
}) {
  final raw = jsonDecode(File('test/fixtures/riot/$fileName').readAsStringSync()) as Map<String, dynamic>;
  final info = Map<String, dynamic>.from(raw['matchInfo'] as Map<String, dynamic>);
  if (matchId != null) info['matchId'] = matchId;
  if (startMillis != null) info['gameStartMillis'] = startMillis;
  if (queueId != null) info['queueID'] = queueId;
  raw['matchInfo'] = info;
  return raw;
}

Map<String, dynamic> makeMatchDetails(String matchId, {int startMillis = 1732410000000}) => {
      'matchInfo': {
        'matchId': matchId,
        'mapId': '/Game/Maps/Ascent/Ascent',
        'gameStartMillis': startMillis,
        'queueID': 'competitive',
        'seasonId': actVI,
      },
      'players': [
        {
          'subject': 'puuid-1',
          'teamId': 'Blue',
          'characterId': 'add6443a-41bd-e414-f6ad-e58d267f4e95',
          'stats': {'score': 200, 'roundsPlayed': 2, 'kills': 2, 'deaths': 1, 'assists': 0},
        }
      ],
      'teams': [
        {'teamId': 'Blue', 'won': true, 'roundsWon': 2},
      ],
      'roundResults': <Map<String, dynamic>>[],
    };

Future<StatsView?> fetchStats(ProviderContainer c, StatsQuery query) async {
  final completer = Completer<StatsView?>();
  final sub = c.listen<AsyncValue<StatsView?>>(statsProvider(query), (prev, next) {
    if (next case AsyncData(value: final view?)) {
      if (!view.filling && (view.loaded == view.total || view.error != null)) {
        if (!completer.isCompleted) completer.complete(view);
      }
    } else if (next is AsyncError) {
      if (!completer.isCompleted) completer.completeError(next.error!, next.stackTrace);
    }
  }, fireImmediately: true);
  try {
    return await completer.future;
  } finally {
    sub.close();
  }
}

class _DelayedHttp implements HttpClientAdapter {
  _DelayedHttp(this._inner, this.delay);
  final FakeHttp _inner;
  final Duration delay;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancel) async {
    await Future<void>.delayed(delay);
    return _inner.fetch(options, requestStream, cancel);
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

void main() {
  late Directory dir;
  late DateTime now;
  late FakeHttp http;
  var puuid = 'puuid-1';

  setUp(() {
    dir = Directory.systemTemp.createTempSync('stats_controller_test');
    now = DateTime.utc(2026, 11, 24);
    puuid = 'puuid-1';
    StatsController.requestGap = Duration.zero;
    http = FakeHttp({
      ...valapiRoutes(),
      '/api/token/v1': (200, jsonEncode({'entitlements_token': 'ENT'})),
    });
  });

  tearDown(() {
    StatsController.requestGap = const Duration(seconds: 1);
    FakeHttp.closeAll();
    deleteTempDir(dir);
  });

  ProviderContainer app({Dio? dio, List<Override> extra = const []}) {
    final account = File('${dir.path}/account.json')
      ..writeAsStringSync(jsonEncode(Account(puuid: Puuid(puuid), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));
    final catalog = parse(fixtureData());
    final effectiveDio = dio ?? http.dio();
    final c = ProviderContainer(overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      dioProvider.overrideWithValue(effectiveDio),
      catalogStoreProvider.overrideWithValue(CatalogStore(Directory('${dir.path}/catalog'), effectiveDio)),
      catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
      accountFileProvider.overrideWithValue(account),
      reauthProvider.overrideWithValue(() async => const Reauthed(RiotTokens(accessToken: 'A', idToken: 'I', expiresIn: Duration(hours: 1)))),
      clearCookiesProvider.overrideWithValue(() async {}),
      clockProvider.overrideWithValue(() => now),
      ...extra,
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('act-boundary paging stops when a match falls before the act start', () async {
    final insideAct = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    final beforeAct = DateTime.utc(2026, 9, 1).millisecondsSinceEpoch;

    // Page 0 returns 20 items: 19 inside act, 20th before act
    final historyPage0 = [
      for (var i = 0; i < 19; i++) {'MatchID': 'm-$i', 'GameStartTime': insideAct, 'QueueID': 'competitive'},
      {'MatchID': 'm-19', 'GameStartTime': beforeAct, 'QueueID': 'competitive'},
    ];

    http.routes['/match-history/v1/history/puuid-1'] = (
      200,
      jsonEncode({'Total': 100, 'History': historyPage0}),
    );

    for (var i = 0; i < 19; i++) {
      http.routes['/match-details/v1/matches/m-$i'] = (200, jsonEncode(makeMatchDetails('m-$i', startMillis: insideAct)));
    }

    final c = app();
    final query = StatsQuery(StatsQueue.competitive, const ActRange(actVI));
    final view = await fetchStats(c, query);
    expect(view, isNotNull);
    expect(view!.lines, hasLength(19));
    expect(view.total, 19);

    // Assert only 1 request was made to history (no paging to startIndex=20)
    final historyCalls = http.requests.where((r) => r.startsWith('/match-history/v1/history/')).length;
    expect(historyCalls, 1);
  });

  test('two queries loading at once both keep their matches and history on disk', () async {
    final startMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    http.routes['/match-history/v1/history/puuid-1'] = (
      200,
      jsonEncode({
        'Total': 2,
        'History': [
          for (var i = 1; i <= 2; i++) {'MatchID': 'm-$i', 'GameStartTime': startMillis, 'QueueID': 'competitive'},
        ],
      }),
    );
    for (var i = 1; i <= 2; i++) {
      http.routes['/match-details/v1/matches/m-$i'] = (200, jsonEncode(makeMatchDetails('m-$i', startMillis: startMillis)));
    }

    final c = app();
    await Future.wait([
      fetchStats(c, const StatsQuery(StatsQueue.competitive, RecentRange(1))),
      fetchStats(c, const StatsQuery(StatsQueue.unrated, RecentRange(2))),
    ]);

    final (savedLines, savedHistory) = await MatchArchive(dir.path, puuid).load();
    expect(savedLines.keys, unorderedEquals(['m-1', 'm-2']));
    expect(savedHistory.keys, unorderedEquals(['competitive', 'unrated']));
  });

  test('matches Riot stops listing still count toward the act and all matches', () async {
    final startMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    String history(List<String> ids) => jsonEncode({
          'Total': ids.length,
          'History': [for (final id in ids) {'MatchID': id, 'GameStartTime': startMillis, 'QueueID': 'competitive'}],
        });
    http.routes['/match-history/v1/history/puuid-1'] = (200, history(['m-2', 'm-1']));
    for (var i = 1; i <= 2; i++) {
      http.routes['/match-details/v1/matches/m-$i'] = (200, jsonEncode(makeMatchDetails('m-$i', startMillis: startMillis)));
    }
    expect((await fetchStats(app(), const StatsQuery(StatsQueue.competitive, ActRange(actVI))))!.lines, hasLength(2));

    now = now.add(const Duration(hours: 7));
    http.routes['/match-history/v1/history/puuid-1'] = (200, history(['m-2']));
    final act = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, ActRange(actVI)));
    final all = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, AllRange()));
    expect(act!.lines.map((l) => l.matchId), ['m-2', 'm-1']);
    expect(all!.lines.map((l) => l.matchId), ['m-2', 'm-1']);
    expect(http.requests.where((r) => r.startsWith('/match-details/')), hasLength(2));
  });

  test('second run makes zero match-details requests and zero history requests', () async {
    final startMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    http.routes['/match-history/v1/history/puuid-1'] = (
      200,
      jsonEncode({
        'Total': 2,
        'History': [
          {'MatchID': 'm-1', 'GameStartTime': startMillis, 'QueueID': 'competitive'},
          {'MatchID': 'm-2', 'GameStartTime': startMillis, 'QueueID': 'competitive'},
        ],
      }),
    );
    http.routes['/match-details/v1/matches/m-1'] = (200, jsonEncode(makeMatchDetails('m-1', startMillis: startMillis)));
    http.routes['/match-details/v1/matches/m-2'] = (200, jsonEncode(makeMatchDetails('m-2', startMillis: startMillis)));

    final query = const StatsQuery(StatsQueue.competitive, RecentRange(2));

    // First run
    final c1 = app();
    final view1 = await fetchStats(c1, query);
    expect(view1!.lines, hasLength(2));

    final matchDetailsCalls1 = http.requests.where((r) => r.startsWith('/match-details/v1/matches/')).length;
    expect(matchDetailsCalls1, 2);

    // Second run (fresh container reading the cached file)
    final c2 = app();
    final view2 = await fetchStats(c2, query);
    expect(view2!.lines, hasLength(2));

    final matchDetailsCalls2 = http.requests.where((r) => r.startsWith('/match-details/v1/matches/')).length;
    expect(matchDetailsCalls2, 2); // No new match-details requests

    final historyCalls = http.requests.where((r) => r.startsWith('/match-history/v1/history/')).length;
    expect(historyCalls, 1); // No new history requests within 6 hours
  });

  test('429 midway returns partial lines with error, and a rerun fetches only the rest', () async {
    final startMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    http.routes['/match-history/v1/history/puuid-1'] = (
      200,
      jsonEncode({
        'Total': 4,
        'History': [
          for (var i = 1; i <= 4; i++) {'MatchID': 'm-$i', 'GameStartTime': startMillis, 'QueueID': 'competitive'},
        ],
      }),
    );

    // Batch 1 (m-1, m-2, m-3) succeeds
    http.routes['/match-details/v1/matches/m-1'] = (200, jsonEncode(makeMatchDetails('m-1', startMillis: startMillis)));
    http.routes['/match-details/v1/matches/m-2'] = (200, jsonEncode(makeMatchDetails('m-2', startMillis: startMillis)));
    http.routes['/match-details/v1/matches/m-3'] = (200, jsonEncode(makeMatchDetails('m-3', startMillis: startMillis)));
    // Batch 2 (m-4) hits 429
    http.routes['/match-details/v1/matches/m-4'] = (429, 'Rate limited');

    final query = const StatsQuery(StatsQueue.competitive, RecentRange(4));

    final c1 = app();
    final view1 = await fetchStats(c1, query);
    expect(view1, isNotNull);
    expect(view1!.lines, hasLength(3));
    expect(view1.loaded, 3);
    expect(view1.total, 4);
    expect(view1.error, isA<RiotRateLimited>());

    // Now m-4 recovers
    http.routes['/match-details/v1/matches/m-4'] = (200, jsonEncode(makeMatchDetails('m-4', startMillis: startMillis)));

    // Rerun query: only m-4 should be requested
    final c2 = app();
    final view2 = await fetchStats(c2, query);
    expect(view2, isNotNull);
    expect(view2!.lines, hasLength(4));
    expect(view2.loaded, 4);
    expect(view2.total, 4);
    expect(view2.error, isNull);

    // m-1, m-2, m-3 were requested once; m-4 was requested twice (1 failing + 1 success) = 5 total
    final m1Calls = http.requests.where((r) => r == '/match-details/v1/matches/m-1').length;
    expect(m1Calls, 1);
  });

  test('lines saved for account A survive sign-out and load again after signing back in as A', () async {
    final startMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    http.routes['/match-history/v1/history/puuid-1'] = (
      200,
      jsonEncode({
        'Total': 2,
        'History': [
          {'MatchID': 'm-a1', 'GameStartTime': startMillis, 'QueueID': 'competitive'},
          {'MatchID': 'm-a2', 'GameStartTime': startMillis + 1000, 'QueueID': 'competitive'},
        ],
      }),
    );
    http.routes['/match-details/v1/matches/m-a1'] = (200, jsonEncode(makeMatchDetails('m-a1', startMillis: startMillis)));
    http.routes['/match-details/v1/matches/m-a2'] = (200, jsonEncode(makeMatchDetails('m-a2', startMillis: startMillis + 1000)));

    final c1 = app();
    final view1 = await fetchStats(c1, const StatsQuery(StatsQueue.competitive, ActRange(actVI)));
    expect(view1!.lines.map((l) => l.matchId), ['m-a2', 'm-a1']);

    await c1.read(authProvider.notifier).signOut();
    expect(c1.read(authProvider), isA<SignedOut>());
    expect(MatchArchive(dir.path, 'puuid-1').indexFile.existsSync(), isTrue);

    // Sign back in as A after Riot stops listing m-a1.
    now = now.add(const Duration(hours: 7));
    http.routes['/match-history/v1/history/puuid-1'] = (
      200,
      jsonEncode({
        'Total': 1,
        'History': [
          {'MatchID': 'm-a2', 'GameStartTime': startMillis + 1000, 'QueueID': 'competitive'},
        ],
      }),
    );
    http.routes.remove('/match-details/v1/matches/m-a1');
    http.routes.remove('/match-details/v1/matches/m-a2');

    final c2 = app();
    final view2 = await fetchStats(c2, const StatsQuery(StatsQueue.competitive, ActRange(actVI)));
    expect(view2!.lines.map((l) => l.matchId), ['m-a2', 'm-a1']);
    expect(http.requests.where((r) => r.startsWith('/match-details/')), hasLength(2));
  });

  test("account B sees none of A's lines, and A's are intact after B uses the app", () async {
    final startMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    http.routes['/match-history/v1/history/puuid-1'] = (
      200,
      jsonEncode({
        'Total': 1,
        'History': [
          {'MatchID': 'm-a', 'GameStartTime': startMillis, 'QueueID': 'competitive'},
        ],
      }),
    );
    http.routes['/match-details/v1/matches/m-a'] = (200, jsonEncode(makeMatchDetails('m-a', startMillis: startMillis)));

    final viewA1 = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, ActRange(actVI)));
    expect(viewA1!.lines.map((l) => l.matchId), ['m-a']);

    // Switch to account B.
    puuid = 'puuid-2';
    http.routes['/match-history/v1/history/puuid-2'] = (
      200,
      jsonEncode({
        'Total': 1,
        'History': [
          {'MatchID': 'm-b', 'GameStartTime': startMillis, 'QueueID': 'competitive'},
        ],
      }),
    );
    final bDetails = makeMatchDetails('m-b', startMillis: startMillis);
    (bDetails['players'] as List).cast<Map<String, dynamic>>().first['subject'] = 'puuid-2';
    http.routes['/match-details/v1/matches/m-b'] = (200, jsonEncode(bDetails));

    final viewB = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, ActRange(actVI)));
    expect(viewB!.lines.map((l) => l.matchId), ['m-b']);

    final (aLines, _) = await MatchArchive(dir.path, 'puuid-1').load();
    expect(aLines.keys, ['m-a']);

    // Switch back to account A and confirm A's lines load intact.
    puuid = 'puuid-1';
    final viewA2 = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, ActRange(actVI)));
    expect(viewA2!.lines.map((l) => l.matchId), ['m-a']);
  });

  test('loads v0.3.2 cached lines without outcome and parses new draw/missed-round matches', () async {
    final startMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    final legacyDrawLine = {
      'matchId': 'm-legacy-draw',
      'start': DateTime.utc(2026, 11, 20).toIso8601String(),
      'queueId': 'competitive',
      'seasonId': actVI,
      'mapId': '/Game/Maps/Ascent/Ascent',
      'agentId': 'add6443a-41bd-e414-f6ad-e58d267f4e95',
      'won': false,
      'roundsPlayed': 26,
      'roundsWon': 13,
      'roundsLost': 13,
      'kills': 18,
      'deaths': 18,
      'assists': 4,
      'score': 4200,
      'damage': 2800,
      'headshots': 10,
      'bodyshots': 20,
      'legshots': 2,
      'firstKills': 2,
      'firstDeaths': 2,
      'kastRounds': 18,
      'plants': 1,
      'defuses': 1,
    };

    final legacyFile = File('${dir.path}/matches.json');
    await JsonCache(legacyFile).write(
      CacheEntry(
        owner: 'puuid-1',
        fetchedAt: now,
        expiresAt: null,
        data: {
          'lines': {'m-legacy-draw': legacyDrawLine},
          'history': {
            'competitive': {
              'fetchedAt': now.toIso8601String(),
              'ids': ['m-new-loss', 'm-legacy-draw'],
              'starts': [startMillis + 1000, startMillis],
            }
          },
        },
      ),
    );

    http.routes['/match-details/v1/matches/m-new-loss'] = (
      200,
      jsonEncode({
        'matchInfo': {
          'matchId': 'm-new-loss',
          'mapId': '/Game/Maps/Ascent/Ascent',
          'gameStartMillis': startMillis + 1000,
          'queueID': 'competitive',
          'seasonId': actVI,
        },
        'players': [
          {
            'subject': 'puuid-1',
            'teamId': 'Blue',
            'characterId': 'add6443a-41bd-e414-f6ad-e58d267f4e95',
            'stats': {'score': 3000, 'roundsPlayed': 22, 'kills': 15, 'deaths': 16, 'assists': 3},
          }
        ],
        'teams': [
          {'teamId': 'Blue', 'won': false, 'roundsWon': 11, 'roundsPlayed': 24},
          {'teamId': 'Red', 'won': true, 'roundsWon': 13, 'roundsPlayed': 24},
        ],
        'roundResults': <Map<String, dynamic>>[],
      }),
    );

    final view = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, RecentRange(2)));
    expect(view, isNotNull);
    expect(view!.lines, hasLength(2));

    final summary = StatsSummary.of(view.lines);
    expect(summary.wins, 0);
    expect(summary.losses, 1);
    expect(summary.draws, 1);
    expect(view.lines.first.roundsWon, 11);
    expect(view.lines.first.roundsLost, 13);
    expect(view.lines.last.outcome, MatchOutcome.draw);
    expect(legacyFile.existsSync(), isFalse);
  });

  test('newly fetched match saves both the detail file and an enriched line with one request', () async {
    final startMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    final raw = fixtureMatchDetails('match_details_overtime.json', matchId: 'm-ot', startMillis: startMillis);
    http.routes['/match-history/v1/history/puuid-1'] = (
      200,
      jsonEncode({
        'Total': 1,
        'History': [
          {'MatchID': 'm-ot', 'GameStartTime': startMillis, 'QueueID': 'competitive'},
        ],
      }),
    );
    http.routes['/match-details/v1/matches/m-ot'] = (200, jsonEncode(raw));

    final view = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, RecentRange(1)));
    expect(view, isNotNull);
    expect(view!.lines, hasLength(1));

    final line = view.lines.single;
    expect(line.mvp, MvpKind.match);
    expect(line.lobbyAvgTier, 15);
    expect(line.durationMs, 2799348);
    expect(line.puuids, hasLength(9));
    expect(line.puuids, isNot(contains('puuid-1')));
    expect(line.placement, isNull);
    expect(line.detail, DetailState.saved);

    final archive = MatchArchive(dir.path, puuid);
    final savedDetail = await archive.loadDetail('m-ot');
    expect(savedDetail, equals(parseMatchDetail(raw)));

    final (savedLines, _) = await archive.load();
    expect(savedLines['m-ot'], equals(line));
    expect(http.requests.where((r) => r == '/match-details/v1/matches/m-ot'), hasLength(1));
  });

  test('Deathmatch fixture sets placement and leaves mvp as none unless match MVP', () async {
    final startMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    final raw = fixtureMatchDetails('match_details_deathmatch.json', matchId: 'm-dm', startMillis: startMillis);
    http.routes['/match-history/v1/history/puuid-1'] = (
      200,
      jsonEncode({
        'Total': 1,
        'History': [
          {'MatchID': 'm-dm', 'GameStartTime': startMillis, 'QueueID': 'deathmatch'},
        ],
      }),
    );
    http.routes['/match-details/v1/matches/m-dm'] = (200, jsonEncode(raw));

    final view = await fetchStats(app(), const StatsQuery(StatsQueue.deathmatch, RecentRange(1)));
    expect(view!.lines, hasLength(1));
    expect(view.lines.single.placement, 8);
    expect(view.lines.single.mvp, MvpKind.none);
    expect(view.lines.single.puuids, hasLength(11));
    expect(view.lines.single.detail, DetailState.saved);

    // Match MVP in Deathmatch gets MvpKind.match and placement 1.
    puuid = 'p6';
    http.routes['/match-history/v1/history/p6'] = (
      200,
      jsonEncode({
        'Total': 1,
        'History': [
          {'MatchID': 'm-dm', 'GameStartTime': startMillis, 'QueueID': 'deathmatch'},
        ],
      }),
    );
    final winnerView = await fetchStats(app(), const StatsQuery(StatsQueue.deathmatch, RecentRange(1)));
    expect(winnerView!.lines.single.placement, 1);
    expect(winnerView.lines.single.mvp, MvpKind.match);
  });

  test('fill sends at most 20 requests for 25 legacy lines spaced by requestGap, and second build sends 0', () async {
    final baseMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    final archive = MatchArchive(dir.path, puuid);
    final seedLines = <String, MatchLine>{};
    final ids = <String>[];
    final starts = <int>[];

    // m-24 (newest) .. m-0 (oldest), all detail == none.
    for (var i = 24; i >= 0; i--) {
      final id = 'm-$i';
      final startMs = baseMillis + i * 60000;
      ids.add(id);
      starts.add(startMs);
      seedLines[id] = parseMatch(
        fixtureMatchDetails('match_details_regulation.json', matchId: id, startMillis: startMs),
        puuid,
      )!;
      http.routes['/match-details/v1/matches/$id'] = (
        200,
        jsonEncode(fixtureMatchDetails('match_details_regulation.json', matchId: id, startMillis: startMs)),
      );
    }
    await archive.save(
      seedLines,
      {'competitive': QueueHistory(fetchedAt: now, ids: ids, starts: starts)},
    );

    StatsController.requestGap = const Duration(seconds: 1);
    final gaps = <(Duration, int)>[];
    final c1 = app(extra: [
      delayProvider.overrideWithValue((d) async {
        gaps.add((d, http.requests.where((r) => r.startsWith('/match-details/')).length));
      }),
    ]);

    // Query only RecentRange(5), yet fill takes newest 20 of the queue across any range.
    final view1 = await fetchStats(c1, const StatsQuery(StatsQueue.competitive, RecentRange(5)));
    expect(view1!.error, isNull);
    expect(view1.lines.map((l) => l.matchId), ['m-24', 'm-23', 'm-22', 'm-21', 'm-20']);
    expect(view1.lines.every((l) => l.detail == DetailState.saved), isTrue);

    final fetched = http.requests.where((r) => r.startsWith('/match-details/')).toList();
    expect(fetched, [for (var i = 24; i >= 5; i--) '/match-details/v1/matches/m-$i']);
    expect(gaps, [for (var count = 1; count <= 19; count++) (const Duration(seconds: 1), count)]);

    final (savedLines, _) = await archive.load();
    for (var i = 24; i >= 5; i--) {
      expect(savedLines['m-$i']!.detail, DetailState.saved);
      expect(await archive.hasDetail('m-$i'), isTrue);
    }
    for (var i = 4; i >= 0; i--) {
      expect(savedLines['m-$i']!.detail, DetailState.none);
      expect(await archive.hasDetail('m-$i'), isFalse);
    }

    // Second build sends 0 requests even when viewing AllRange.
    http.requests.clear();
    final view2 = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, AllRange()));
    expect(view2!.lines, hasLength(25));
    expect(http.requests.where((r) => r.startsWith('/match-details/')), isEmpty);
  });

  test('fill waits requestGap between the last missing-line request and the first fill request', () async {
    final baseMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    final archive = MatchArchive(dir.path, puuid);
    final oldLine = parseMatch(
      fixtureMatchDetails('match_details_regulation.json', matchId: 'm-old', startMillis: baseMillis),
      puuid,
    )!;
    final olderLine = parseMatch(
      fixtureMatchDetails('match_details_regulation.json', matchId: 'm-older', startMillis: baseMillis - 60000),
      puuid,
    )!;
    await archive.save(
      {'m-old': oldLine, 'm-older': olderLine},
      {
        'competitive': QueueHistory(
          fetchedAt: now,
          ids: ['m-new', 'm-old', 'm-older'],
          starts: [baseMillis + 60000, baseMillis, baseMillis - 60000],
        ),
      },
    );

    for (final id in ['m-new', 'm-old', 'm-older']) {
      http.routes['/match-details/v1/matches/$id'] = (
        200,
        jsonEncode(fixtureMatchDetails('match_details_regulation.json', matchId: id, startMillis: baseMillis)),
      );
    }

    StatsController.requestGap = const Duration(seconds: 1);
    final gaps = <int>[];
    final c = app(extra: [
      delayProvider.overrideWithValue((d) async {
        gaps.add(http.requests.where((r) => r.startsWith('/match-details/')).length);
      }),
    ]);

    final view = await fetchStats(c, const StatsQuery(StatsQueue.competitive, RecentRange(3)));
    expect(view!.error, isNull);
    expect(http.requests.where((r) => r.startsWith('/match-details/')), [
      '/match-details/v1/matches/m-new',
      '/match-details/v1/matches/m-old',
      '/match-details/v1/matches/m-older',
    ]);
    // Gap after m-new (count 1) before m-old, and after m-old (count 2) before m-older.
    expect(gaps, [1, 2]);
  });

  test('fill stops at first 429 and first 403 with no retry', () async {
    final baseMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    final archive = MatchArchive(dir.path, puuid);
    final ids = ['m-3', 'm-2', 'm-1', 'm-0'];
    await archive.save(
      {
        for (var i = 0; i < ids.length; i++)
          ids[i]: parseMatch(makeMatchDetails(ids[i], startMillis: baseMillis - i * 60000), puuid)!,
      },
      {
        'competitive': QueueHistory(
          fetchedAt: now,
          ids: ids,
          starts: [for (var i = 0; i < ids.length; i++) baseMillis - i * 60000],
        ),
      },
    );

    http.routes['/match-details/v1/matches/m-3'] = (
      200,
      jsonEncode(fixtureMatchDetails('match_details_regulation.json', matchId: 'm-3', startMillis: baseMillis)),
    );
    http.routes['/match-details/v1/matches/m-2'] = (429, 'Rate limited');
    http.routes['/match-details/v1/matches/m-1'] = (200, jsonEncode(makeMatchDetails('m-1')));

    final view429 = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, RecentRange(4)));
    expect(view429!.error, isA<RiotRateLimited>());
    expect(http.requests.where((r) => r.startsWith('/match-details/')), [
      '/match-details/v1/matches/m-3',
      '/match-details/v1/matches/m-2',
    ]);
    final (after429, _) = await archive.load();
    expect(after429['m-3']!.detail, DetailState.saved);
    expect(after429['m-2']!.detail, DetailState.none);
    expect(after429['m-1']!.detail, DetailState.none);

    // Next attempt encounters 403 on m-2 and stops immediately with no retry.
    http.requests.clear();
    http.routes['/match-details/v1/matches/m-2'] = (403, 'Forbidden');
    final view403 = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, RecentRange(4)));
    expect(view403!.error, isA<RiotForbidden>());
    expect(http.requests.where((r) => r.startsWith('/match-details/')), ['/match-details/v1/matches/m-2']);
  });

  test('fill marks 404 match as gone, continues filling, and skips it on next build', () async {
    final baseMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    final archive = MatchArchive(dir.path, puuid);
    final ids = ['m-2', 'm-1', 'm-0'];
    await archive.save(
      {
        for (var i = 0; i < ids.length; i++)
          ids[i]: parseMatch(makeMatchDetails(ids[i], startMillis: baseMillis - i * 60000), puuid)!,
      },
      {
        'competitive': QueueHistory(
          fetchedAt: now,
          ids: ids,
          starts: [for (var i = 0; i < ids.length; i++) baseMillis - i * 60000],
        ),
      },
    );

    http.routes['/match-details/v1/matches/m-2'] = (
      200,
      jsonEncode(fixtureMatchDetails('match_details_regulation.json', matchId: 'm-2', startMillis: baseMillis)),
    );
    http.routes['/match-details/v1/matches/m-1'] = (404, 'Not found');
    http.routes['/match-details/v1/matches/m-0'] = (
      200,
      jsonEncode(fixtureMatchDetails('match_details_overtime.json', matchId: 'm-0', startMillis: baseMillis - 120000)),
    );

    final view1 = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, RecentRange(3)));
    expect(view1!.error, isNull);
    expect(view1.lines.map((l) => (l.matchId, l.detail)), [
      ('m-2', DetailState.saved),
      ('m-1', DetailState.gone),
      ('m-0', DetailState.saved),
    ]);
    expect(await archive.hasDetail('m-1'), isFalse);

    http.requests.clear();
    final view2 = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, RecentRange(3)));
    expect(view2!.error, isNull);
    expect(http.requests.where((r) => r.startsWith('/match-details/')), isEmpty);
  });

  test('fill uses a detail file already on disk without a request', () async {
    final baseMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    final archive = MatchArchive(dir.path, puuid);
    final regRaw = fixtureMatchDetails('match_details_regulation.json', matchId: 'm-disk', startMillis: baseMillis);
    final diskLine = parseMatch(regRaw, puuid)!; // detail == none

    await archive.saveDetail(parseMatchDetail(regRaw)!);
    await archive.save(
      {'m-disk': diskLine},
      {'competitive': QueueHistory(fetchedAt: now, ids: ['m-disk'], starts: [baseMillis])},
    );

    final view = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, RecentRange(1)));
    expect(view!.error, isNull);
    expect(http.requests.where((r) => r.startsWith('/match-details/')), isEmpty);
    expect(view.lines.single.detail, DetailState.saved);
    expect(view.lines.single.lobbyAvgTier, 12);
    expect(view.lines.single.puuids, hasLength(9));

    final (savedLines, _) = await archive.load();
    expect(savedLines['m-disk']!.detail, DetailState.saved);
  });

  test('fill replaces a v0.3.2 line with the exact re-parsed line', () async {
    final regRaw = fixtureMatchDetails('match_details_regulation.json', matchId: 'm-v032');
    final startMillis = (regRaw['matchInfo'] as Map<String, dynamic>)['gameStartMillis'] as int;
    // Simulate a v0.3.2 line whose fallback outcome was wrongly inferred as draw (missed rounds -> 11 == 11) and wrong score.
    final v032LineJson = parseMatch(regRaw, puuid)!.toJson()
      ..remove('outcome')
      ..remove('mvp')
      ..remove('lobbyAvgTier')
      ..remove('durationMs')
      ..remove('puuids')
      ..remove('placement')
      ..remove('detail')
      ..['won'] = false
      ..['roundsWon'] = 11
      ..['roundsLost'] = 11
      ..['score'] = 1234;

    final legacyFile = File('${dir.path}/matches.json');
    await JsonCache(legacyFile).write(CacheEntry(
      owner: puuid,
      fetchedAt: now,
      expiresAt: null,
      data: {
        'lines': {'m-v032': v032LineJson},
        'history': {
          'competitive': {
            'fetchedAt': now.toIso8601String(),
            'ids': ['m-v032'],
            'starts': [startMillis],
          },
        },
      },
    ));
    http.routes['/match-details/v1/matches/m-v032'] = (200, jsonEncode(regRaw));

    final view = await fetchStats(app(), const StatsQuery(StatsQueue.competitive, RecentRange(1)));
    expect(view!.error, isNull);

    final expected = parseMatch(regRaw, puuid)!.withDetail(parseMatchDetail(regRaw)!, puuid);
    expect(view.lines.single, equals(expected));
    expect(view.lines.single.outcome, MatchOutcome.loss);
    expect(view.lines.single.roundsWon, 11);
    expect(view.lines.single.roundsLost, 13);
    expect(view.lines.single.score, 8267);
    expect(view.lines.single.detail, DetailState.saved);
  });

  test('two concurrent queries needing the same match send only one request', () async {
    final startMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
    final raw = fixtureMatchDetails('match_details_regulation.json', matchId: 'm-shared', startMillis: startMillis);
    http.routes['/match-history/v1/history/puuid-1'] = (
      200,
      jsonEncode({
        'Total': 1,
        'History': [
          {'MatchID': 'm-shared', 'GameStartTime': startMillis, 'QueueID': 'competitive'},
        ],
      }),
    );
    http.routes['/match-details/v1/matches/m-shared'] = (200, jsonEncode(raw));

    final delayedDio = Dio()..httpClientAdapter = _DelayedHttp(http, const Duration(milliseconds: 20));
    final c = app(dio: delayedDio);

    final views = await Future.wait([
      fetchStats(c, const StatsQuery(StatsQueue.competitive, RecentRange(1))),
      fetchStats(c, const StatsQuery(StatsQueue.competitive, AllRange())),
    ]);

    expect(views[0]!.lines.single.matchId, 'm-shared');
    expect(views[1]!.lines.single.matchId, 'm-shared');
    expect(http.requests.where((r) => r == '/match-details/v1/matches/m-shared'), hasLength(1));

    // Also during concurrent fill of a legacy line across two overlapping queries.
    http.requests.clear();
    final archive = MatchArchive(dir.path, puuid);
    final rawFill = fixtureMatchDetails('match_details_overtime.json', matchId: 'm-fill-shared', startMillis: startMillis);
    await archive.save(
      {'m-fill-shared': parseMatch(rawFill, puuid)!},
      {'competitive': QueueHistory(fetchedAt: now, ids: ['m-fill-shared'], starts: [startMillis])},
    );
    http.routes['/match-details/v1/matches/m-fill-shared'] = (200, jsonEncode(rawFill));

    final c2 = app(dio: delayedDio);
    final fillViews = await Future.wait([
      fetchStats(c2, const StatsQuery(StatsQueue.competitive, RecentRange(1))),
      fetchStats(c2, const StatsQuery(StatsQueue.competitive, AllRange())),
    ]);

    expect(fillViews[0]!.lines.any((l) => l.matchId == 'm-fill-shared' && l.detail == DetailState.saved), isTrue);
    expect(fillViews[1]!.lines.any((l) => l.matchId == 'm-fill-shared' && l.detail == DetailState.saved), isTrue);
    expect(http.requests.where((r) => r == '/match-details/v1/matches/m-fill-shared'), hasLength(1));
  });

  group('matchDetailProvider', () {
    test('throws StateError when signed out', () async {
      final c = ProviderContainer(overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        accountFileProvider.overrideWithValue(File('${dir.path}/missing_account.json')),
        dioProvider.overrideWithValue(http.dio()),
      ]);
      addTearDown(c.dispose);

      await expectLater(c.read(matchDetailProvider('m-1').future), throwsStateError);
      expect(http.requests, isEmpty);
    });

    test('file present returns DetailLoaded with no request', () async {
      final raw = fixtureMatchDetails('match_details_regulation.json', matchId: 'm-cached');
      final detail = parseMatchDetail(raw)!;
      await MatchArchive(dir.path, puuid).saveDetail(detail);

      final result = await app().read(matchDetailProvider('m-cached').future);
      expect(result, DetailLoaded(detail));
      expect(http.requests, isEmpty);
    });

    test('missing detail sends one request, saves detail and enriched line, and returns DetailLoaded', () async {
      final raw = fixtureMatchDetails('match_details_overtime.json', matchId: 'm-lazy');
      final legacyLine = parseMatch(raw, puuid)!; // detail == none
      final archive = MatchArchive(dir.path, puuid);
      await archive.save({'m-lazy': legacyLine}, const {});
      http.routes['/match-details/v1/matches/m-lazy'] = (200, jsonEncode(raw));

      final result = await app().read(matchDetailProvider('m-lazy').future);
      final expectedDetail = parseMatchDetail(raw)!;
      expect(result, DetailLoaded(expectedDetail));
      expect(http.requests.where((r) => r == '/match-details/v1/matches/m-lazy'), hasLength(1));
      expect(await archive.loadDetail('m-lazy'), equals(expectedDetail));

      final (lines, _) = await archive.load();
      expect(lines['m-lazy']!.detail, DetailState.saved);
      expect(lines['m-lazy']!.mvp, MvpKind.match);
      expect(lines['m-lazy']!.lobbyAvgTier, 15);
      expect(lines['m-lazy']!.puuids, hasLength(9));
    });

    test('404 marks line gone in index and returns DetailGone; subsequent read sends no request', () async {
      final raw = fixtureMatchDetails('match_details_regulation.json', matchId: 'm-404');
      final legacyLine = parseMatch(raw, puuid)!;
      final archive = MatchArchive(dir.path, puuid);
      await archive.save({'m-404': legacyLine}, const {});
      http.routes['/match-details/v1/matches/m-404'] = (404, 'Not found');

      final result1 = await app().read(matchDetailProvider('m-404').future);
      expect(result1, isA<DetailGone>());
      final goneLine = (result1 as DetailGone).line;
      expect(goneLine, isNotNull);
      expect(goneLine!.detail, DetailState.gone);
      expect(http.requests.where((r) => r == '/match-details/v1/matches/m-404'), hasLength(1));

      final (lines, _) = await archive.load();
      expect(lines['m-404']!.detail, DetailState.gone);

      // Next read returns DetailGone(line) without hitting Riot.
      http.requests.clear();
      final result2 = await app().read(matchDetailProvider('m-404').future);
      expect(result2, DetailGone(goneLine));
      expect(http.requests, isEmpty);

      // Missing line that 404s returns DetailGone(null).
      http.routes['/match-details/v1/matches/m-unindexed-404'] = (404, 'Not found');
      final result3 = await app().read(matchDetailProvider('m-unindexed-404').future);
      expect(result3, const DetailGone(null));
    });

    test('rethrows 429 and 403 without retry and shares in-flight map with StatsController', () async {
      http.routes['/match-details/v1/matches/m-429'] = (429, 'Rate limited');
      await expectLater(app().read(matchDetailProvider('m-429').future), throwsA(isA<RiotRateLimited>()));
      expect(http.requests.where((r) => r == '/match-details/v1/matches/m-429'), hasLength(1));

      http.routes['/match-details/v1/matches/m-403'] = (403, 'Forbidden');
      await expectLater(app().read(matchDetailProvider('m-403').future), throwsA(isA<RiotForbidden>()));
      expect(http.requests.where((r) => r == '/match-details/v1/matches/m-403'), hasLength(1));

      // Shares matchRequestsProvider with StatsController.
      http.requests.clear();
      final startMillis = DateTime.utc(2026, 11, 20).millisecondsSinceEpoch;
      final raw = fixtureMatchDetails('match_details_regulation.json', matchId: 'm-inflight', startMillis: startMillis);
      http.routes['/match-history/v1/history/puuid-1'] = (
        200,
        jsonEncode({
          'Total': 1,
          'History': [
            {'MatchID': 'm-inflight', 'GameStartTime': startMillis, 'QueueID': 'competitive'},
          ],
        }),
      );
      http.routes['/match-details/v1/matches/m-inflight'] = (200, jsonEncode(raw));
      final delayedDio = Dio()..httpClientAdapter = _DelayedHttp(http, const Duration(milliseconds: 20));
      final c = app(dio: delayedDio);

      final (view, detailResult) = await (
        fetchStats(c, const StatsQuery(StatsQueue.competitive, RecentRange(1))),
        c.read(matchDetailProvider('m-inflight').future),
      ).wait;

      expect(view!.lines.single.matchId, 'm-inflight');
      expect(detailResult, DetailLoaded(parseMatchDetail(raw)!));
      expect(http.requests.where((r) => r == '/match-details/v1/matches/m-inflight'), hasLength(1));
    });
  });
}
