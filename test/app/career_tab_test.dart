import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/career_tab.dart';
import 'package:valo_companion/app/shell.dart';
import 'package:valo_companion/app/match_card.dart';
import 'package:valo_companion/app/stats_radar.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/stats/match_filter.dart';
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
  _FakeStatsNotifier(super.query, this._view, {this.onRefresh});
  final StatsView _view;
  final Future<Duration?> Function()? onRefresh;

  @override
  Future<StatsView?> build() async => _view;

  @override
  Future<Duration?> refresh() async => onRefresh != null ? onRefresh!() : null;
}

class _PendingOrErrorStatsNotifier extends StatsController {
  _PendingOrErrorStatsNotifier(super.query, this._loader);
  final Future<StatsView?> Function() _loader;

  @override
  Future<StatsView?> build() => _loader();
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

  File writeAccount() => File('${dir.path}/account.json')
    ..writeAsStringSync(
        jsonEncode(const Account(puuid: Puuid('p1'), shard: Shard.ap, gameName: 'Player', tagLine: '1234').toJson()));

  setUp(() {
    dir = Directory.systemTemp.createTempSync('career_tab_test');
    catalog = parse(fixtureData());
  });

  tearDown(() {
    deleteTempDir(dir);
  });

  testWidgets('CareerTab loads nothing until the Career tab is first opened', (tester) async {
    final account = writeAccount();
    final compQuery = defaultStatsQuery(catalog, DateTime.now());
    var builds = 0;
    final container = ProviderContainer(overrides: [
      dioProvider.overrideWithValue(FakeHttp({}).dio()),
      filesDirProvider.overrideWithValue(dir.path),
      accountFileProvider.overrideWithValue(account),
      catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
      statsProvider(compQuery).overrideWith(() {
        builds++;
        return _FakeStatsNotifier(compQuery, StatsView(lines: [sampleLine], loaded: 1, total: 1));
      }),
    ]);
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: CareerTab())),
    ));
    await tester.pumpAndSettle();
    expect(builds, 0);
    expect(find.text('MATCHES'), findsNothing);

    container.read(selectedTabProvider.notifier).select(AppTab.career);
    await tester.pumpAndSettle();
    expect(builds, 1);
    expect(find.byType(MatchCard), findsOneWidget);

    container.read(selectedTabProvider.notifier).select(AppTab.shop);
    await tester.pumpAndSettle();
    expect(find.byType(MatchCard), findsOneWidget, reason: 'stays built once opened, like the other tabs');
  });

  testWidgets('CareerTab opens on MATCHES and switches to STATS with radar, grid, trends, and breakdowns', (tester) async {
    final account = writeAccount();
    final compQuery = defaultStatsQuery(catalog, DateTime.now());
    final compView = StatsView(lines: [sampleLine], loaded: 1, total: 1);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectedTabProvider.overrideWith(_CareerSelected.new),
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(body: CareerTab()),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Opens on MATCHES
    expect(find.text('MATCHES'), findsOneWidget);
    expect(find.text('STATS'), findsOneWidget);
    expect(find.byType(MatchCard), findsOneWidget);
    expect(find.byType(StatsRadar), findsNothing);

    // Switch to STATS
    await tester.tap(find.text('STATS'));
    await tester.pumpAndSettle();

    expect(find.byType(MatchCard), findsNothing);
    expect(find.byType(StatsRadar), findsOneWidget);
    expect(find.text('SUMMARY STATS'), findsOneWidget);

    expect(find.text('K / D / A'), findsOneWidget);
    expect(find.text('24/12/6'), findsOneWidget);
    expect(find.text('1W - 0L'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('MATCH TRENDS'), 200);
    expect(find.text('MATCH TRENDS'), findsOneWidget);
    expect(find.byType(LineChart), findsOneWidget);

    await tester.scrollUntilVisible(find.text('AGENT BREAKDOWN'), 200);
    expect(find.text('AGENT BREAKDOWN'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('MAP BREAKDOWN'), 200);
    expect(find.text('MAP BREAKDOWN'), findsOneWidget);
  });

  testWidgets('pull-to-refresh calls refresh on MATCHES and STATS and shows cooldown snackbar', (tester) async {
    final account = writeAccount();
    final compQuery = defaultStatsQuery(catalog, DateTime.now());
    final compView = StatsView(lines: [sampleLine], loaded: 1, total: 1);

    var refreshCount = 0;
    Duration? nextCooldown;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectedTabProvider.overrideWith(_CareerSelected.new),
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          statsProvider(compQuery).overrideWith(
            () => _FakeStatsNotifier(
              compQuery,
              compView,
              onRefresh: () async {
                refreshCount++;
                return nextCooldown;
              },
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(body: CareerTab()),
        ),
      ),
    );

    await tester.pumpAndSettle();

    // Pull to refresh on MATCHES
    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();
    expect(refreshCount, 1);

    // Cooldown triggers SnackBar
    nextCooldown = const Duration(seconds: 20);
    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();
    expect(refreshCount, 2);
    expect(find.text('Just refreshed. Try again in 21 s.'), findsOneWidget);

    // Pull to refresh on STATS
    nextCooldown = null;
    await tester.tap(find.text('STATS'));
    await tester.pumpAndSettle();
    await tester.fling(find.byType(ListView), const Offset(0, 300), 1000);
    await tester.pumpAndSettle();
    expect(refreshCount, 3);
  });

  testWidgets('CareerTab switches queue and loads new query data', (tester) async {
    final account = writeAccount();
    final compQuery = defaultStatsQuery(catalog, DateTime.now());
    final compView = StatsView(lines: [sampleLine], loaded: 1, total: 1);

    final unratedQuery = StatsQuery(StatsQueue.unrated, compQuery.range);
    const unratedView = StatsView(lines: [], loaded: 0, total: 0);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectedTabProvider.overrideWith(_CareerSelected.new),
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
          statsProvider(unratedQuery).overrideWith(() => _FakeStatsNotifier(unratedQuery, unratedView)),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(body: CareerTab()),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byType(MatchCard), findsOneWidget);

    await tester.tap(find.text('COMPETITIVE'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('UNRATED').last);
    await tester.pumpAndSettle();

    expect(find.text('NO MATCHES FOUND'), findsOneWidget);
  });

  testWidgets('CareerTab shows partial error banner and loading progress line', (tester) async {
    final account = writeAccount();
    final compQuery = defaultStatsQuery(catalog, DateTime.now());
    final partialView = StatsView(lines: [sampleLine], loaded: 1, total: 3, error: const FormatException('timeout'));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectedTabProvider.overrideWith(_CareerSelected.new),
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, partialView)),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(body: CareerTab()),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.textContaining('Showing partial data (1/3 matches loaded)'), findsOneWidget);
    expect(find.text('Loading 1 / 3 matches'), findsOneWidget);
    expect(find.byType(MatchCard), findsOneWidget);

    await tester.tap(find.text('STATS'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Showing partial data (1/3 matches loaded)'), findsOneWidget);
    expect(find.byType(StatsRadar), findsOneWidget);
  });

  testWidgets('range menu lists ALL SAVED MATCHES and LAST 20 MATCHES at top, and info dialog explains saved matches', (tester) async {
    final account = writeAccount();
    final compQuery = defaultStatsQuery(catalog, DateTime.now());
    final allQuery = StatsQuery(compQuery.queue, const AllRange());
    final compView = StatsView(lines: [sampleLine], loaded: 1, total: 1);
    final allView = StatsView(lines: [sampleLine, sampleLine], loaded: 2, total: 2);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectedTabProvider.overrideWith(_CareerSelected.new),
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
          statsProvider(allQuery).overrideWith(() => _FakeStatsNotifier(allQuery, allView)),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(body: CareerTab()),
        ),
      ),
    );

    await tester.pumpAndSettle();

    expect(find.byTooltip('About saved matches'), findsOneWidget);
    await tester.tap(find.byTooltip('About saved matches'));
    await tester.pumpAndSettle();

    expect(find.text('SAVED MATCHES'), findsOneWidget);
    expect(find.textContaining('Riot only lists about the last 30 days of matches'), findsOneWidget);
    expect(find.textContaining('stay on this phone after sign-out'), findsOneWidget);
    expect(find.textContaining('Settings > Clear match history'), findsOneWidget);
    expect(find.text('GOT IT'), findsOneWidget);

    await tester.tap(find.text('GOT IT'));
    await tester.pumpAndSettle();
    expect(find.text('SAVED MATCHES'), findsNothing);

    final currentActTitle = catalog.actAt(DateTime.now())!.title.toUpperCase();
    await tester.tap(find.text('$currentActTitle (CURRENT)'));
    await tester.pumpAndSettle();

    expect(find.text('ALL SAVED MATCHES'), findsOneWidget);
    expect(find.text('LAST 20 MATCHES'), findsOneWidget);

    await tester.tap(find.text('ALL SAVED MATCHES'));
    await tester.pumpAndSettle();

    expect(find.text('ALL SAVED MATCHES'), findsOneWidget);
    expect(find.byType(MatchCard), findsNWidgets(2));
  });

  testWidgets('CareerTab STATS displays W - L - D record when draws > 0', (tester) async {
    final account = writeAccount();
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
          selectedTabProvider.overrideWith(_CareerSelected.new),
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: const Scaffold(body: CareerTab()),
        ),
      ),
    );

    await tester.pumpAndSettle();

    await tester.tap(find.text('STATS'));
    await tester.pumpAndSettle();

    expect(find.text('WIN - LOSS'), findsOneWidget);
    expect(find.text('1W - 1L - 1D'), findsOneWidget);
    expect(find.text('33%'), findsWidgets);
  });

  group('MATCHES search and filter chips', () {
    const ascent = '/Game/Maps/Ascent/Ascent';
    const split = '/Game/Maps/Bonsai/Bonsai';
    const bind = '/Game/Maps/Duality/Duality';
    const jett = 'add6443a-41bd-e414-f6ad-e58d267f4e95';
    const reyna = 'a3bfb853-43b2-7238-a4f1-ad90e9e46bcc';
    const omen = '8e253930-4c05-31dd-1b6c-968525494517';

    MatchLine makeLine(
      String id, {
      String mapId = ascent,
      String agentId = jett,
      MatchOutcome outcome = MatchOutcome.win,
      String queueId = 'competitive',
    }) =>
        MatchLine.fromJson({
          ...sampleLine.toJson(),
          'matchId': id,
          'mapId': mapId,
          'agentId': agentId,
          'outcome': outcome.name,
          'queueId': queueId,
        });

    testWidgets('typing an agent name narrows the list, WINS chip filters wins, and STATS stays unfiltered',
        (tester) async {
      final account = writeAccount();
      final compQuery = defaultStatsQuery(catalog, DateTime.now());
      final compView = StatsView(
        lines: [
          makeLine('m1', mapId: ascent, agentId: jett, outcome: MatchOutcome.win),
          makeLine('m2', mapId: split, agentId: reyna, outcome: MatchOutcome.loss),
          makeLine('m3', mapId: bind, agentId: reyna, outcome: MatchOutcome.win),
        ],
        loaded: 3,
        total: 3,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedTabProvider.overrideWith(_CareerSelected.new),
            dioProvider.overrideWithValue(FakeHttp({}).dio()),
            filesDirProvider.overrideWithValue(dir.path),
            accountFileProvider.overrideWithValue(account),
            catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
            statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
          ],
          child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: CareerTab())),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MatchCard), findsNWidgets(3));

      // Typing an agent name narrows the list.
      await tester.enterText(find.byType(TextField), 'reyna');
      await tester.pumpAndSettle();
      expect(find.byType(MatchCard), findsNWidgets(2));
      expect(find.text('ASCENT'), findsNothing);
      expect(find.text('SPLIT'), findsOneWidget);
      expect(find.text('BIND'), findsOneWidget);

      // Combining with WINS chip keeps only the Reyna win.
      await tester.tap(find.text('WINS'));
      await tester.pumpAndSettle();
      expect(find.byType(MatchCard), findsOneWidget);
      expect(find.text('BIND'), findsOneWidget);

      // STATS still summarizes all 3 matches.
      await tester.tap(find.text('STATS'));
      await tester.pumpAndSettle();
      expect(find.text('3 MATCHES'), findsOneWidget);
      expect(find.text('2W - 1L'), findsOneWidget);

      // Clear search button resets the query.
      await tester.tap(find.text('MATCHES').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Clear search'));
      await tester.pumpAndSettle();
      // WINS is still active, so 2 wins remain.
      expect(find.byType(MatchCard), findsNWidgets(2));
    });

    testWidgets('map chip filters and tapping it again clears it', (tester) async {
      final account = writeAccount();
      final compQuery = defaultStatsQuery(catalog, DateTime.now());
      final compView = StatsView(
        lines: [
          makeLine('m1', mapId: ascent, agentId: jett, outcome: MatchOutcome.win),
          makeLine('m2', mapId: split, agentId: reyna, outcome: MatchOutcome.loss),
        ],
        loaded: 2,
        total: 2,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedTabProvider.overrideWith(_CareerSelected.new),
            dioProvider.overrideWithValue(FakeHttp({}).dio()),
            filesDirProvider.overrideWithValue(dir.path),
            accountFileProvider.overrideWithValue(account),
            catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
            statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
          ],
          child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: CareerTab())),
        ),
      );
      await tester.pumpAndSettle();

      // Tap Ascent map chip -> only 1 match shown.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Ascent'));
      await tester.pumpAndSettle();
      expect(find.byType(MatchCard), findsOneWidget);
      expect(find.text('ASCENT'), findsOneWidget);
      expect(find.text('SPLIT'), findsNothing);

      // Tap Ascent chip again -> cleared, both matches back.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Ascent'));
      await tester.pumpAndSettle();
      expect(find.byType(MatchCard), findsNWidgets(2));
    });

    testWidgets('second chip row hides when only one map and one agent are present', (tester) async {
      final account = writeAccount();
      final compQuery = defaultStatsQuery(catalog, DateTime.now());
      final singleView = StatsView(
        lines: [makeLine('s1', mapId: ascent, agentId: jett)],
        loaded: 1,
        total: 1,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedTabProvider.overrideWith(_CareerSelected.new),
            dioProvider.overrideWithValue(FakeHttp({}).dio()),
            filesDirProvider.overrideWithValue(dir.path),
            accountFileProvider.overrideWithValue(account),
            catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
            statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, singleView)),
          ],
          child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: CareerTab())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'Ascent'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'Jett'), findsNothing);
    });

    testWidgets('empty filtered state shows NO MATCHES and CLEAR FILTERS restores the list', (tester) async {
      final account = writeAccount();
      final compQuery = defaultStatsQuery(catalog, DateTime.now());
      final compView = StatsView(
        lines: [
          makeLine('m1', mapId: ascent, agentId: jett, outcome: MatchOutcome.win),
          makeLine('m2', mapId: split, agentId: reyna, outcome: MatchOutcome.loss),
        ],
        loaded: 2,
        total: 2,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            selectedTabProvider.overrideWith(_CareerSelected.new),
            dioProvider.overrideWithValue(FakeHttp({}).dio()),
            filesDirProvider.overrideWithValue(dir.path),
            accountFileProvider.overrideWithValue(account),
            catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
            statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
          ],
          child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: CareerTab())),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'omen');
      await tester.tap(find.text('WINS'));
      await tester.pumpAndSettle();

      expect(find.byType(MatchCard), findsNothing);
      expect(find.text('NO MATCHES'), findsOneWidget);
      expect(find.text('No saved matches fit these filters.'), findsOneWidget);
      expect(find.text('CLEAR FILTERS'), findsOneWidget);

      await tester.tap(find.text('CLEAR FILTERS'));
      await tester.pumpAndSettle();

      expect(find.byType(MatchCard), findsNWidgets(2));
      expect(find.text('NO MATCHES'), findsNothing);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller?.text, isEmpty);
    });

    testWidgets('changing queue drops a missing map chip while keeping outcome, text, and still-present agent',
        (tester) async {
      final account = writeAccount();
      final compQuery = defaultStatsQuery(catalog, DateTime.now());
      final unratedQuery = StatsQuery(StatsQueue.unrated, compQuery.range);
      final compView = StatsView(
        lines: [
          makeLine('c1', mapId: ascent, agentId: jett, outcome: MatchOutcome.win),
          makeLine('c2', mapId: split, agentId: reyna, outcome: MatchOutcome.loss),
        ],
        loaded: 2,
        total: 2,
      );
      final unratedView = StatsView(
        lines: [
          makeLine('u1', mapId: bind, agentId: jett, outcome: MatchOutcome.win, queueId: 'unrated'),
          makeLine('u2', mapId: bind, agentId: omen, outcome: MatchOutcome.loss, queueId: 'unrated'),
        ],
        loaded: 2,
        total: 2,
      );

      final container = ProviderContainer(overrides: [
        selectedTabProvider.overrideWith(_CareerSelected.new),
        dioProvider.overrideWithValue(FakeHttp({}).dio()),
        filesDirProvider.overrideWithValue(dir.path),
        accountFileProvider.overrideWithValue(account),
        catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
        statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
        statsProvider(unratedQuery).overrideWith(() => _FakeStatsNotifier(unratedQuery, unratedView)),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: CareerTab())),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'je');
      await tester.tap(find.text('WINS'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Ascent'));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Jett'));
      await tester.pumpAndSettle();
      expect(find.byType(MatchCard), findsOneWidget);

      // Switch queue to UNRATED (has Bind + Jett/Omen, no Ascent).
      await tester.tap(find.text('COMPETITIVE'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('UNRATED').last);
      await tester.pumpAndSettle();

      final f = container.read(careerFilterProvider);
      expect(f.mapId, isNull);
      expect(f.agentId, jett);
      expect(f.text, 'je');
      expect(f.outcome.name, 'wins');
      expect(find.byType(MatchCard), findsOneWidget);
      expect(find.text('BIND'), findsOneWidget);
    });

    testWidgets('hides DRAWS chip without draws, shows it with a draw, and hides outcomes on Deathmatch',
        (tester) async {
      final account = writeAccount();
      final compQuery = defaultStatsQuery(catalog, DateTime.now());
      final unratedQuery = StatsQuery(StatsQueue.unrated, compQuery.range);
      final dmQuery = StatsQuery(StatsQueue.deathmatch, compQuery.range);
      final compView = StatsView(
        lines: [
          makeLine('c1', mapId: ascent, agentId: jett, outcome: MatchOutcome.win),
          makeLine('c2', mapId: split, agentId: reyna, outcome: MatchOutcome.loss),
        ],
        loaded: 2,
        total: 2,
      );
      final unratedView = StatsView(
        lines: [
          makeLine('u1', mapId: bind, agentId: jett, outcome: MatchOutcome.win, queueId: 'unrated'),
          makeLine('u2', mapId: bind, agentId: omen, outcome: MatchOutcome.draw, queueId: 'unrated'),
        ],
        loaded: 2,
        total: 2,
      );
      final dmView = StatsView(
        lines: [
          makeLine('d1', mapId: ascent, agentId: jett, outcome: MatchOutcome.win, queueId: 'deathmatch'),
          makeLine('d2', mapId: split, agentId: reyna, outcome: MatchOutcome.loss, queueId: 'deathmatch'),
        ],
        loaded: 2,
        total: 2,
      );

      final container = ProviderContainer(overrides: [
        selectedTabProvider.overrideWith(_CareerSelected.new),
        dioProvider.overrideWithValue(FakeHttp({}).dio()),
        filesDirProvider.overrideWithValue(dir.path),
        accountFileProvider.overrideWithValue(account),
        catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
        statsProvider(compQuery).overrideWith(() => _FakeStatsNotifier(compQuery, compView)),
        statsProvider(unratedQuery).overrideWith(() => _FakeStatsNotifier(unratedQuery, unratedView)),
        statsProvider(dmQuery).overrideWith(() => _FakeStatsNotifier(dmQuery, dmView)),
      ]);
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: CareerTab())),
        ),
      );
      await tester.pumpAndSettle();

      // Competitive without draws: ALL, WINS, LOSSES shown; DRAWS hidden.
      expect(find.widgetWithText(ChoiceChip, 'ALL'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'WINS'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'LOSSES'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'DRAWS'), findsNothing);

      // Select WINS before leaving Competitive.
      await tester.tap(find.widgetWithText(ChoiceChip, 'WINS'));
      await tester.pumpAndSettle();
      expect(find.byType(MatchCard), findsOneWidget);

      // Unrated has a draw, so DRAWS chip appears.
      await tester.tap(find.text('COMPETITIVE'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('UNRATED').last);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ChoiceChip, 'DRAWS'), findsOneWidget);

      // Switching to Deathmatch hides outcome chips and resets selected WINS filter.
      await tester.tap(find.text('UNRATED'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('DEATHMATCH').last);
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ChoiceChip, 'ALL'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'WINS'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'LOSSES'), findsNothing);
      expect(find.widgetWithText(ChoiceChip, 'DRAWS'), findsNothing);
      expect(container.read(careerFilterProvider).outcome, OutcomeFilter.all);
      expect(find.byType(MatchCard), findsNWidgets(2));
    });
  });

  testWidgets('Deathmatch STATS renders placement summary and omits round/damage metrics', (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final account = writeAccount();
    final compQuery = defaultStatsQuery(catalog, DateTime.now());
    final dmQuery = StatsQuery(StatsQueue.deathmatch, compQuery.range);
    MatchLine dmLine(
      String id, {
      required int placement,
      required int kills,
      required int deaths,
      required String agentId,
      required String mapId,
    }) =>
        MatchLine.fromJson({
          ...sampleLine.toJson(),
          'matchId': id,
          'queueId': 'deathmatch',
          'agentId': agentId,
          'mapId': mapId,
          'placement': placement,
          'kills': kills,
          'deaths': deaths,
          'assists': 1,
          'roundsPlayed': 1,
          'roundsWon': placement == 1 ? 1 : 0,
          'roundsLost': placement == 1 ? 0 : 1,
          'outcome': placement == 1 ? 'win' : 'loss',
          'damage': 0,
          'headshots': 0,
          'bodyshots': 0,
          'legshots': 0,
          'firstKills': 0,
          'firstDeaths': 0,
          'kastRounds': 0,
          'plants': 0,
          'defuses': 0,
        });

    const ascent = '/Game/Maps/Ascent/Ascent';
    const split = '/Game/Maps/Bonsai/Bonsai';
    const jett = 'add6443a-41bd-e414-f6ad-e58d267f4e95';
    const reyna = 'a3bfb853-43b2-7238-a4f1-ad90e9e46bcc';

    final dmView = StatsView(
      lines: [
        dmLine('dm1', placement: 2, kills: 28, deaths: 20, agentId: jett, mapId: ascent),
        dmLine('dm2', placement: 5, kills: 32, deaths: 20, agentId: reyna, mapId: split),
        dmLine('dm3', placement: 1, kills: 40, deaths: 10, agentId: jett, mapId: ascent),
      ],
      loaded: 3,
      total: 3,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          selectedTabProvider.overrideWith(_CareerSelected.new),
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          statsProvider(compQuery).overrideWith(
            () => _FakeStatsNotifier(compQuery, const StatsView(lines: [], loaded: 0, total: 0)),
          ),
          statsProvider(dmQuery).overrideWith(() => _FakeStatsNotifier(dmQuery, dmView)),
        ],
        child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: CareerTab())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('COMPETITIVE'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DEATHMATCH').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('STATS'));
    await tester.pumpAndSettle();

    expect(find.text('PLACEMENT SUMMARY'), findsOneWidget);
    expect(find.text('3 MATCHES'), findsOneWidget);
    expect(find.text('AVG PLACEMENT'), findsOneWidget);
    expect(find.text('2.7'), findsOneWidget);
    expect(find.text('BEST PLACEMENT'), findsOneWidget);
    expect(find.text('#1'), findsOneWidget);
    expect(find.text('TOP-3 FINISHES'), findsOneWidget);
    expect(find.text('KILLS / MATCH'), findsOneWidget);
    expect(find.text('33.3'), findsOneWidget);
    expect(find.text('2.00'), findsWidgets);
    expect(
      find.text("Riot doesn't record damage in Deathmatch, so ADR and HS% aren't available."),
      findsOneWidget,
    );

    expect(find.byType(StatsRadar), findsNothing);
    expect(find.text('PERFORMANCE RADAR'), findsNothing);
    expect(find.text('WIN RATE'), findsNothing);
    expect(find.text('WIN %'), findsNothing);
    expect(find.text('WIN - LOSS'), findsNothing);
    expect(find.text('WIN%'), findsNothing);
    expect(find.text('ADR'), findsNothing);
    expect(find.text('HS%'), findsNothing);
    expect(find.text('ACS'), findsNothing);
    expect(find.text('KAST%'), findsNothing);
    expect(find.text('FK / ROUND'), findsNothing);
    expect(find.text('FD / ROUND'), findsNothing);
    expect(find.text('PLANTS'), findsNothing);
    expect(find.text('DEFUSES'), findsNothing);

    expect(find.text('MATCH TRENDS'), findsOneWidget);
    expect(find.text('KILLS'), findsAtLeastNWidgets(1));
    expect(find.text('K/D'), findsAtLeastNWidgets(1));
    await tester.tap(find.widgetWithText(GestureDetector, 'K/D').first);
    await tester.pumpAndSettle();

    expect(find.text('AGENT BREAKDOWN'), findsOneWidget);
    expect(find.text('MAP BREAKDOWN'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('short / landscape layout', () {
    const ascent = '/Game/Maps/Ascent/Ascent';
    const split = '/Game/Maps/Bonsai/Bonsai';
    const bind = '/Game/Maps/Duality/Duality';
    const jett = 'add6443a-41bd-e414-f6ad-e58d267f4e95';
    const reyna = 'a3bfb853-43b2-7238-a4f1-ad90e9e46bcc';
    const omen = '8e253930-4c05-31dd-1b6c-968525494517';

    MatchLine makeLine(
      String id, {
      String mapId = ascent,
      String agentId = jett,
      MatchOutcome outcome = MatchOutcome.win,
    }) =>
        MatchLine.fromJson({
          ...sampleLine.toJson(),
          'matchId': id,
          'mapId': mapId,
          'agentId': agentId,
          'outcome': outcome.name,
        });

    Widget wrapShellSized(
      StatsQuery compQuery,
      StatsController Function() createStats,
      File account,
    ) =>
        ProviderScope(
          key: UniqueKey(),
          retry: (_, _) => null,
          overrides: [
            selectedTabProvider.overrideWith(_CareerSelected.new),
            dioProvider.overrideWithValue(FakeHttp({}).dio()),
            filesDirProvider.overrideWithValue(dir.path),
            accountFileProvider.overrideWithValue(account),
            catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
            statsProvider(compQuery).overrideWith(createStats),
          ],
          child: MaterialApp(
            theme: buildTheme(),
            // Matches Shell's 64dp top bar + 65dp bottom nav bar so CareerTab sees the real landscape height.
            home: Scaffold(
              appBar: const PreferredSize(preferredSize: Size.fromHeight(64), child: SizedBox(height: 64)),
              bottomNavigationBar: const SizedBox(height: 65),
              body: const CareerTab(),
            ),
          ),
        );

    testWidgets('at 853x394 landscape, MATCHES scrolls headers away so match cards get the screen and pull-to-refresh works',
        (tester) async {
      tester.view.physicalSize = const Size(853, 394);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final account = writeAccount();
      final compQuery = defaultStatsQuery(catalog, DateTime.now());
      final view = StatsView(
        lines: [
          makeLine('m1', mapId: ascent, agentId: jett, outcome: MatchOutcome.win),
          makeLine('m2', mapId: split, agentId: reyna, outcome: MatchOutcome.loss),
          makeLine('m3', mapId: bind, agentId: omen, outcome: MatchOutcome.win),
          makeLine('m4', mapId: ascent, agentId: reyna, outcome: MatchOutcome.win),
          makeLine('m5', mapId: split, agentId: jett, outcome: MatchOutcome.loss),
          makeLine('m6', mapId: bind, agentId: jett, outcome: MatchOutcome.win),
        ],
        loaded: 6,
        total: 6,
      );
      var refreshCount = 0;

      await tester.pumpWidget(wrapShellSized(
        compQuery,
        () => _FakeStatsNotifier(compQuery, view, onRefresh: () async {
          refreshCount++;
          return null;
        }),
        account,
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Pull-to-refresh still works when CareerTab uses a CustomScrollView.
      await tester.fling(find.byType(CustomScrollView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(refreshCount, 1);

      final careerRect = tester.getRect(find.byType(CareerTab));
      expect(careerRect.height, closeTo(394 - 64 - 65, 1));

      // Scroll the headers (Queue/Range bar, MATCHES|STATS toggle, and MatchFilterBar) away.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -280));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('COMPETITIVE'), findsNothing);
      final visibleCards = find.byType(MatchCard).evaluate().where((e) {
        final box = e.renderObject! as RenderBox;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        return rect.top >= careerRect.top - 1 && rect.bottom <= careerRect.bottom + 1;
      }).toList();
      expect(visibleCards, isNotEmpty, reason: 'at least one full match card should be on screen after scrolling');
    });

    testWidgets('at 853x394 landscape, typing in search filters list, keeps focus/text, and keyboard opening has no overflow',
        (tester) async {
      tester.view.physicalSize = const Size(853, 394);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final account = writeAccount();
      final compQuery = defaultStatsQuery(catalog, DateTime.now());
      final view = StatsView(
        lines: [
          makeLine('m1', mapId: ascent, agentId: jett, outcome: MatchOutcome.win),
          makeLine('m2', mapId: split, agentId: reyna, outcome: MatchOutcome.loss),
          makeLine('m3', mapId: bind, agentId: omen, outcome: MatchOutcome.win),
        ],
        loaded: 3,
        total: 3,
      );

      await tester.pumpWidget(wrapShellSized(
        compQuery,
        () => _FakeStatsNotifier(compQuery, view),
        account,
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Focus the search field and simulate the soft keyboard opening.
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      bool searchHasFocus() => tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;
      expect(searchHasFocus(), isTrue);

      // Typing via the active IME connection filters matches without losing focus or text.
      tester.testTextInput.enterText('reyna');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(searchHasFocus(), isTrue);
      expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, 'reyna');
      expect(find.byType(MatchCard, skipOffstage: false), findsOneWidget);
      expect(find.text('SPLIT', skipOffstage: false), findsOneWidget);

      // Filtering down to 0 matches keeps the search field mounted and focused.
      tester.testTextInput.enterText('nonexistent');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(searchHasFocus(), isTrue);
      expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, 'nonexistent');
      expect(find.text('NO MATCHES', skipOffstage: false), findsOneWidget);

      // Typing another matching query restores cards while keeping focus.
      tester.testTextInput.enterText('bind');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(searchHasFocus(), isTrue);
      expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, 'bind');
      expect(find.byType(MatchCard, skipOffstage: false), findsOneWidget);
      expect(find.text('BIND', skipOffstage: false), findsOneWidget);

      // Closing the keyboard brings the filtered result back into view.
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byType(MatchCard),
        120,
        scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.widget<TextField>(find.byType(TextField, skipOffstage: false)).controller?.text, 'bind');
      expect(find.byType(MatchCard), findsOneWidget);
      expect(find.text('BIND'), findsOneWidget);
    });

    testWidgets('at 853x394 landscape, STATS view and loading/error/empty states render without overflow', (tester) async {
      tester.view.physicalSize = const Size(853, 394);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final account = writeAccount();
      final compQuery = defaultStatsQuery(catalog, DateTime.now());
      final view = StatsView(
        lines: [
          makeLine('m1', mapId: ascent, agentId: jett, outcome: MatchOutcome.win),
          makeLine('m2', mapId: split, agentId: reyna, outcome: MatchOutcome.loss),
        ],
        loaded: 2,
        total: 2,
      );
      var refreshCount = 0;

      await tester.pumpWidget(wrapShellSized(
        compQuery,
        () => _FakeStatsNotifier(compQuery, view, onRefresh: () async {
          refreshCount++;
          return null;
        }),
        account,
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.text('STATS'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(StatsRadar), findsOneWidget);

      await tester.fling(find.byType(CustomScrollView), const Offset(0, 300), 1000);
      await tester.pumpAndSettle();
      expect(refreshCount, 1);

      final careerRect = tester.getRect(find.byType(CareerTab));
      await tester.scrollUntilVisible(
        find.text('MAP BREAKDOWN'),
        150,
        scrollable: find.descendant(of: find.byType(CustomScrollView), matching: find.byType(Scrollable)),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getTopLeft(find.text('MAP BREAKDOWN')).dy, lessThan(careerRect.bottom));
      expect(find.text('COMPETITIVE'), findsNothing);

      // Loading state
      final pending = Completer<StatsView?>();
      await tester.pumpWidget(wrapShellSized(
        compQuery,
        () => _PendingOrErrorStatsNotifier(compQuery, () => pending.future),
        account,
      ));
      await tester.pump();
      await tester.pump();
      expect(find.text('Loading matches…'), findsOneWidget);
      expect(tester.takeException(), isNull);
      pending.complete(const StatsView(lines: [], loaded: 0, total: 0));
      await tester.pumpAndSettle();

      // Empty state
      expect(find.text('NO MATCHES FOUND'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Error state
      await tester.pumpWidget(wrapShellSized(
        compQuery,
        () => _PendingOrErrorStatsNotifier(compQuery, () => Future<StatsView?>.error(const FormatException('bad'))),
        account,
      ));
      await tester.pumpAndSettle();
      expect(find.text('FAILED TO LOAD STATS'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('at 393x852 portrait, headers stay pinned while the match list scrolls under them', (tester) async {
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final account = writeAccount();
      final compQuery = defaultStatsQuery(catalog, DateTime.now());
      final lines = [
        for (var i = 0; i < 10; i++)
          makeLine(
            'm$i',
            mapId: i == 9 ? bind : (i.isEven ? ascent : split),
            agentId: i.isEven ? jett : reyna,
            outcome: i.isEven ? MatchOutcome.win : MatchOutcome.loss,
          ),
      ];

      await tester.pumpWidget(wrapShellSized(
        compQuery,
        () => _FakeStatsNotifier(compQuery, StatsView(lines: lines, loaded: 10, total: 10)),
        account,
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final queueDyBefore = tester.getTopLeft(find.text('COMPETITIVE')).dy;
      final toggleDyBefore = tester.getTopLeft(find.text('MATCHES')).dy;
      final searchDyBefore = tester.getTopLeft(find.byType(TextField)).dy;
      final firstCardDyBefore = tester.getTopLeft(find.byType(MatchCard).first).dy;

      await tester.drag(find.byType(ListView), const Offset(0, -320));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(tester.getTopLeft(find.text('COMPETITIVE')).dy, queueDyBefore);
      expect(tester.getTopLeft(find.text('MATCHES')).dy, toggleDyBefore);
      expect(tester.getTopLeft(find.byType(TextField)).dy, searchDyBefore);
      expect(tester.getTopLeft(find.byType(MatchCard).first).dy, lessThan(firstCardDyBefore));

      // Opening a tall keyboard in portrait preserves search focus across the 480dp threshold.
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 350);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
      tester.testTextInput.enterText('bind');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.widget<TextField>(find.byType(TextField)).controller?.text, 'bind');
      expect(find.byType(MatchCard, skipOffstage: false), findsOneWidget);
    });
  });
}

/// Career is the open tab, as when the user has selected it.
class _CareerSelected extends SelectedTabNotifier {
  @override
  AppTab build() => AppTab.career;
}
