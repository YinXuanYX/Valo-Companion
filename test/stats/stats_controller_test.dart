import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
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
      if (view.loaded == view.total || view.error != null) {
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

  ProviderContainer app() {
    final account = File('${dir.path}/account.json')
      ..writeAsStringSync(jsonEncode(Account(puuid: Puuid(puuid), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));
    final catalog = parse(fixtureData());
    final c = ProviderContainer(overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      dioProvider.overrideWithValue(http.dio()),
      catalogStoreProvider.overrideWithValue(CatalogStore(Directory('${dir.path}/catalog'), http.dio())),
      catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
      accountFileProvider.overrideWithValue(account),
      reauthProvider.overrideWithValue(() async => const Reauthed(RiotTokens(accessToken: 'A', idToken: 'I', expiresIn: Duration(hours: 1)))),
      clearCookiesProvider.overrideWithValue(() async {}),
      clockProvider.overrideWithValue(() => now),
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
}
