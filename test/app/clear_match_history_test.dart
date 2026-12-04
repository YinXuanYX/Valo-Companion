import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/settings_sheet.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/loadout/loadout_controller.dart';
import 'package:valo_companion/loadout/model.dart';
import 'package:valo_companion/main.dart';
import 'package:valo_companion/stats/archive.dart';
import 'package:valo_companion/stats/model.dart';
import 'package:valo_companion/stats/stats_controller.dart';

import '../catalog/parse_test.dart' show fixtureData, parse;
import '../support/fake_http.dart';
import '../support/temp_dir.dart';

class _FakeCatalog extends CatalogNotifier {
  _FakeCatalog(this._catalog);
  final Catalog _catalog;
  @override
  Future<Catalog> build() async => _catalog;
}

class _NoLoadout extends LoadoutController {
  @override
  Future<Loadout?> build() async => null;
}

class _FakeAuth extends AuthController {
  _FakeAuth(this._session);
  final Session _session;
  @override
  Session build() => _session;
}

class _CountingStats extends StatsController {
  _CountingStats(super.query, this.onBuild);
  final VoidCallback onBuild;
  @override
  Future<StatsView?> build() async {
    onBuild();
    return const StatsView(lines: [], loaded: 0, total: 0);
  }
}

void main() {
  late Directory dir;
  late Catalog catalog;

  const account = Account(puuid: Puuid('puuid-1'), shard: Shard.ap, gameName: 'Player', tagLine: '1234');
  const query = StatsQuery(StatsQueue.competitive, RecentRange(20));

  setUp(() {
    dir = Directory.systemTemp.createTempSync('settings_sheet_test');
    catalog = parse(fixtureData());
  });

  tearDown(() {
    FakeHttp.closeAll();
    deleteTempDir(dir);
  });

  Future<void> pumpHost(
    WidgetTester tester, {
    required Session session,
    List<Override> extra = const [],
  }) async {
    final accountFile = File('${dir.path}/account.json');
    if (session is SignedIn) {
      accountFile.writeAsStringSync(jsonEncode(session.account.toJson()));
    }
    await tester.pumpWidget(
      appScope(
        overrides: [
          filesDirProvider.overrideWithValue(dir.path),
          accountFileProvider.overrideWithValue(accountFile),
          dioProvider.overrideWithValue(FakeHttp({}).dio()),
          catalogProvider.overrideWith(() => _FakeCatalog(catalog)),
          loadoutProvider.overrideWith(_NoLoadout.new),
          if (session is Expired) authProvider.overrideWith(() => _FakeAuth(session)),
          ...extra,
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                ref.watch(statsProvider(query));
                return Center(
                  child: FilledButton(
                    onPressed: () => showSettingsSheet(context, ref),
                    child: const Text('OPEN SETTINGS'),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('does not show Clear match history when signed out', (tester) async {
    await pumpHost(tester, session: const SignedOut());
    await tester.tap(find.text('OPEN SETTINGS'));
    await tester.pumpAndSettle();

    expect(find.text('SETTINGS'), findsOneWidget);
    expect(find.text('Clear match history'), findsNothing);
    expect(find.text('Sign out'), findsNothing);
  });

  testWidgets('shows Clear match history when session is expired', (tester) async {
    await pumpHost(tester, session: const Expired(account));
    await tester.tap(find.text('OPEN SETTINGS'));
    await tester.pumpAndSettle();

    expect(find.text('Clear match history'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
  });

  testWidgets('shows Clear match history when signed in and confirmation deletes only current account archive',
      (tester) async {
    final archiveA = MatchArchive(dir.path, 'puuid-1');
    final archiveB = MatchArchive(dir.path, 'puuid-2');
    final line = MatchLine(
      matchId: 'm-1',
      start: DateTime.utc(2026, 11, 20),
      queueId: 'competitive',
      seasonId: 'act-1',
      mapId: '/Game/Maps/Ascent/Ascent',
      agentId: 'jett',
      outcome: MatchOutcome.win,
      roundsPlayed: 20,
      roundsWon: 13,
      roundsLost: 7,
      kills: 20,
      deaths: 10,
      assists: 5,
      score: 4500,
      damage: 2800,
      headshots: 10,
      bodyshots: 20,
      legshots: 2,
      firstKills: 3,
      firstDeaths: 1,
      kastRounds: 16,
      plants: 1,
      defuses: 1,
    );
    await tester.runAsync(() async {
      await archiveA.save({'m-1': line}, const {});
      await archiveB.save({'m-2': line}, const {});
      final detail = File('${archiveA.dir.path}/details/m-1.json');
      await detail.parent.create(recursive: true);
      await detail.writeAsString('{"v":1}');
    });

    var statsBuilds = 0;
    await pumpHost(
      tester,
      session: const SignedIn(account),
      extra: [
        statsProvider(query).overrideWith(() => _CountingStats(query, () => statsBuilds++)),
      ],
    );
    expect(statsBuilds, 1);

    await tester.tap(find.text('OPEN SETTINGS'));
    await tester.pumpAndSettle();

    expect(find.text('Clear match history'), findsOneWidget);
    expect(find.byIcon(Icons.delete_sweep_outlined), findsOneWidget);
    expect(find.text('Deletes the matches saved on this phone for this account'), findsOneWidget);
    expect(
      find.text(
        'Removes your Riot session and cached data from this phone. Your wishlist, shop history, and match history stay.',
      ),
      findsOneWidget,
    );

    // Tapping opens confirm dialog; Cancel leaves archive intact.
    await tester.tap(find.text('Clear match history'));
    await tester.pumpAndSettle();

    expect(find.text('Clear match history?'), findsOneWidget);
    expect(
      find.text(
        "This deletes every match saved on this phone for Player#1234. Riot only lists about the last 30 days, so older matches can't be loaded again.",
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(archiveA.dir.existsSync(), isTrue);

    // Re-open sheet and confirm Clear.
    await tester.tap(find.text('OPEN SETTINGS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear match history'));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Clear'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 50 && find.text('Match history cleared').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pump();

    expect(archiveA.dir.existsSync(), isFalse);
    expect(archiveB.dir.existsSync(), isTrue);
    expect(find.text('Match history cleared'), findsOneWidget);
    expect(statsBuilds, 2);
  });
}
