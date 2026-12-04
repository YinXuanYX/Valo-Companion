import 'dart:convert';
import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/stats_page.dart';
import 'package:valo_companion/app/stats_radar.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/stats/model.dart';
import 'package:valo_companion/stats/stats_controller.dart';

import '../catalog/parse_test.dart' show fixtureData, parse;
import '../support/fake_http.dart';
import '../support/temp_dir.dart';

class _FakeCatalogNotifier extends CatalogNotifier {
  _FakeCatalogNotifier(this._cat);
  final Catalog _cat;
  @override
  Future<Catalog> build() async => _cat;
}

class _FakeStatsNotifier extends StatsController {
  _FakeStatsNotifier(super.query, this._view);
  final StatsView _view;

  @override
  Future<StatsView?> build() async => _view;
}

void main() {
  late Directory dir;
  late Catalog catalog;

  final sampleLine = MatchLine(
    matchId: 'm1',
    start: DateTime.utc(2026, 11, 24),
    queueId: 'competitive',
    seasonId: 'act',
    mapId: '/Game/Maps/Ascent/Ascent',
    agentId: 'jett',
    outcome: MatchOutcome.win,
    roundsPlayed: 20,
    roundsWon: 13,
    roundsLost: 7,
    kills: 24,
    deaths: 12,
    assists: 6,
    score: 5400,
    damage: 3100,
    headshots: 18,
    bodyshots: 32,
    legshots: 2,
    firstKills: 4,
    firstDeaths: 2,
    kastRounds: 16,
    plants: 3,
    defuses: 1,
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('stats_page_test');
    catalog = parse(fixtureData());
  });

  tearDown(() {
    deleteTempDir(dir);
  });

  testWidgets('StatsPage renders filters, radar, grid, trend line chart, and breakdown tables', (tester) async {
    final account = File('${dir.path}/account.json')
      ..writeAsStringSync(jsonEncode(const Account(puuid: Puuid('p1'), shard: Shard.ap, gameName: 'Player', tagLine: '1234').toJson()));

    final compQuery = defaultStatsQuery(catalog, DateTime.now());
    final compView = StatsView(lines: [sampleLine], loaded: 1, total: 1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const StatsPage(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('CAREER STATS'), findsOneWidget);
    expect(find.byType(StatsRadar), findsOneWidget);
    expect(find.text('SUMMARY STATS'), findsOneWidget);

    // Verify stat grid entries
    expect(find.text('K / D / A'), findsOneWidget);
    expect(find.text('24/12/6'), findsOneWidget);
    expect(find.text('1W - 0L'), findsOneWidget);

    // Scroll to see trends and breakdown sections
    await tester.scrollUntilVisible(find.text('MATCH TRENDS'), 200);
    expect(find.text('MATCH TRENDS'), findsOneWidget);
    expect(find.byType(LineChart), findsOneWidget);

    await tester.scrollUntilVisible(find.text('AGENT BREAKDOWN'), 200);
    expect(find.text('AGENT BREAKDOWN'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('MAP BREAKDOWN'), 200);
    expect(find.text('MAP BREAKDOWN'), findsOneWidget);
  });

  testWidgets('StatsPage switches queue and loads new query data', (tester) async {
    final account = File('${dir.path}/account.json')
      ..writeAsStringSync(jsonEncode(const Account(puuid: Puuid('p1'), shard: Shard.ap, gameName: 'Player', tagLine: '1234').toJson()));

    final compQuery = defaultStatsQuery(catalog, DateTime.now());
    final compView = StatsView(lines: [sampleLine], loaded: 1, total: 1);

    final unratedQuery = StatsQuery(StatsQueue.unrated, compQuery.range);
    final unratedView = const StatsView(lines: [], loaded: 0, total: 0);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
          statsProvider(unratedQuery).overrideWith(() => _FakeStatsNotifier(unratedQuery, unratedView)),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const StatsPage(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Starts on competitive
    expect(find.byType(StatsRadar), findsOneWidget);

    // Switch queue dropdown to UNRATED
    await tester.tap(find.text('COMPETITIVE'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('UNRATED').last);
    await tester.pumpAndSettle();

    // Now unrated with empty lines shows empty state
    expect(find.text('NO MATCHES FOUND'), findsOneWidget);
  });

  testWidgets('StatsPage shows partial error banner when view has error', (tester) async {
    final account = File('${dir.path}/account.json')
      ..writeAsStringSync(jsonEncode(const Account(puuid: Puuid('p1'), shard: Shard.ap, gameName: 'Player', tagLine: '1234').toJson()));

    final compQuery = defaultStatsQuery(catalog, DateTime.now());
    final partialView = StatsView(lines: [sampleLine], loaded: 1, total: 2, error: const FormatException('timeout'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, partialView)),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const StatsPage(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.textContaining('Showing partial data (1/2 matches loaded)'), findsOneWidget);
    expect(find.byType(StatsRadar), findsOneWidget);
  });

  testWidgets('range menu lists ALL SAVED MATCHES and LAST 20 MATCHES at top, and info dialog explains saved matches', (tester) async {
    final account = File('${dir.path}/account.json')
      ..writeAsStringSync(jsonEncode(const Account(puuid: Puuid('p1'), shard: Shard.ap, gameName: 'Player', tagLine: '1234').toJson()));

    final compQuery = defaultStatsQuery(catalog, DateTime.now());
    final allQuery = StatsQuery(compQuery.queue, const AllRange());
    final compView = StatsView(lines: [sampleLine], loaded: 1, total: 1);
    final allView = StatsView(lines: [sampleLine, sampleLine], loaded: 2, total: 2);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
          statsProvider(allQuery).overrideWith(() => _FakeStatsNotifier(allQuery, allView)),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const StatsPage(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Tap the info icon to verify the dialog
    expect(find.byTooltip('About saved matches'), findsOneWidget);
    await tester.tap(find.byTooltip('About saved matches'));
    await tester.pumpAndSettle();

    expect(find.text('SAVED MATCHES'), findsOneWidget);
    expect(find.textContaining('Riot only lists about the last 30 days of matches'), findsOneWidget);
    expect(find.textContaining('stay on this phone after sign-out'), findsOneWidget);
    expect(find.textContaining('Settings > Clear match history'), findsOneWidget);
    expect(find.text('GOT IT'), findsOneWidget);

    // Dismiss dialog
    await tester.tap(find.text('GOT IT'));
    await tester.pumpAndSettle();
    expect(find.text('SAVED MATCHES'), findsNothing);

    // Open the range menu
    final currentActTitle = catalog.actAt(DateTime.now())!.title.toUpperCase();
    await tester.tap(find.text('$currentActTitle (CURRENT)'));
    await tester.pumpAndSettle();

    // Verify ALL SAVED MATCHES and LAST 20 MATCHES exist
    expect(find.text('ALL SAVED MATCHES'), findsOneWidget);
    expect(find.text('LAST 20 MATCHES'), findsOneWidget);

    // Switch to ALL SAVED MATCHES
    await tester.tap(find.text('ALL SAVED MATCHES'));
    await tester.pumpAndSettle();

    expect(find.text('ALL SAVED MATCHES'), findsOneWidget);
  });

  testWidgets('StatsPage displays W - L - D record when draws > 0', (tester) async {
    final account = File('${dir.path}/account.json')
      ..writeAsStringSync(jsonEncode(const Account(puuid: Puuid('p1'), shard: Shard.ap, gameName: 'Player', tagLine: '1234').toJson()));

    final lossLine = MatchLine.fromJson({...sampleLine.toJson(), 'matchId': 'm2', 'outcome': 'loss'});
    final drawLine = MatchLine.fromJson({
      ...sampleLine.toJson(),
      'matchId': 'm3',
      'outcome': 'draw',
      'roundsWon': 13,
      'roundsLost': 13,
    });
    final compQuery = defaultStatsQuery(catalog, DateTime.now());
    final compView = StatsView(lines: [sampleLine, lossLine, drawLine], loaded: 3, total: 3);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const StatsPage(),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.text('WIN - LOSS'), findsOneWidget);
    expect(find.text('1W - 1L - 1D'), findsOneWidget);
    expect(find.text('33%'), findsWidgets); // winPct = 1 / 3 -> 33%
  });
}
