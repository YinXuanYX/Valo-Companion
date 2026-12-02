import 'dart:convert';
import 'dart:io';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/career_tab.dart';
import 'package:valo_companion/app/profile_page.dart';
import 'package:valo_companion/app/shell.dart';
import 'package:valo_companion/app/stats_radar.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/auth/riot_auth.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/profile/model.dart';
import 'package:valo_companion/profile/profile_controller.dart';
import 'package:valo_companion/riot/wallet.dart';
import 'package:valo_companion/shop/widget_snapshot.dart';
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

class _FakeProfileNotifier extends ProfileController {
  @override
  Future<PlayerProfile> build() async => const PlayerProfile(level: 50, xp: 1200, acts: {});
}

class _FakeWalletNotifier extends WalletController {
  @override
  Future<Wallet> build() async => const Wallet(vp: 1000, rp: 50, kingdomCredits: 2000);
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

  setUp(() {
    dir = Directory.systemTemp.createTempSync('stats_radar_test');
    catalog = parse(fixtureData());
  });

  tearDown(() {
    deleteTempDir(dir);
  });

  testWidgets('StatsRadar renders polygon radar chart with all 6 axes', (tester) async {
    final summary = StatsSummary.of(const []);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Center(child: StatsRadar(summary: summary)),
        ),
      ),
    );

    expect(find.byType(StatsRadar), findsOneWidget);
    expect(find.byType(RadarChart), findsOneWidget);
  });

  testWidgets('Profile panel renders radar, headline numbers and FULL BREAKDOWN opens Career stats', (tester) async {
    final line = MatchLine(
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
      kills: 25,
      deaths: 12,
      assists: 5,
      score: 5500,
      damage: 3200,
      headshots: 18,
      bodyshots: 30,
      legshots: 2,
      firstKills: 4,
      firstDeaths: 2,
      kastRounds: 16,
      plants: 2,
      defuses: 1,
    );
    final statsView = StatsView(lines: [line], loaded: 1, total: 1);

    final account = File('${dir.path}/account.json')
      ..writeAsStringSync(jsonEncode(const Account(puuid: Puuid('p1'), shard: Shard.ap, gameName: 'Player', tagLine: '1234').toJson()));

    final defaultQuery = defaultStatsQuery(catalog, DateTime.now());
    late ProviderContainer container;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(account),
          reauthProvider.overrideWithValue(
            () async => const Reauthed(RiotTokens(accessToken: 'A', idToken: 'I', expiresIn: Duration(hours: 1))),
          ),
          clearCookiesProvider.overrideWithValue(() async {}),
          shopWidgetRedrawProvider.overrideWithValue(() async {}),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          profileProvider.overrideWith(_FakeProfileNotifier.new),
          walletProvider.overrideWith(_FakeWalletNotifier.new),
          statsProvider(defaultQuery).overrideWith(() => _FakeStatsNotifier(defaultQuery, statsView)),
        ],
        child: Consumer(builder: (context, ref, _) {
          container = ProviderScope.containerOf(context);
          return MaterialApp(
            theme: buildTheme(),
            home: const Shell(),
          );
        }),
      ),
    );

    await tester.pump(const Duration(milliseconds: 600));

    // Open Profile from the Shell top bar
    await tester.tap(find.text('Player'));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(ProfilePage), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('FULL BREAKDOWN').hitTestable(),
      150,
      scrollable: find.descendant(of: find.byType(ProfilePage), matching: find.byType(Scrollable)),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.descendant(of: find.byType(ProfilePage), matching: find.byType(StatsRadar)), findsOneWidget);
    expect(find.text('PLAYER STATS'), findsOneWidget);
    expect(find.text('HS%'), findsOneWidget);
    expect(find.text('K/D'), findsOneWidget);
    expect(find.text('ADR'), findsOneWidget);
    expect(find.text('WIN%'), findsOneWidget);
    expect(find.text('FULL BREAKDOWN'), findsOneWidget);

    // Tap Full Breakdown button
    await tester.tap(find.text('FULL BREAKDOWN'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();

    // Profile is popped, no extra route on stack, and Shell is on Career + STATS
    expect(find.byType(ProfilePage), findsNothing);
    expect(Navigator.of(tester.element(find.byType(Shell))).canPop(), isFalse);
    expect(container.read(selectedTabProvider), AppTab.career);
    expect(container.read(careerViewProvider), CareerView.stats);
    expect(find.text('PERFORMANCE RADAR').hitTestable(), findsOneWidget);
    expect(find.descendant(of: find.byType(CareerTab), matching: find.byType(StatsRadar)), findsOneWidget);
  });
}
