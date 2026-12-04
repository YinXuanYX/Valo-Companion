import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/images.dart';
import 'package:valo_companion/app/match_detail_page.dart';
import 'package:valo_companion/app/match_performance.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/stats/match_detail.dart';
import 'package:valo_companion/stats/performance_stats.dart';
import 'package:valo_companion/stats/stats_controller.dart';

import '../catalog/parse_test.dart' show fixtureData, parse;

Map<String, dynamic> _loadFixture(String name) =>
    jsonDecode(File('test/fixtures/riot/$name').readAsStringSync()) as Map<String, dynamic>;

class _FakeCatalogNotifier extends CatalogNotifier {
  _FakeCatalogNotifier(this._catalog);
  final Catalog _catalog;
  @override
  Future<Catalog> build() async => _catalog;
}

class _FakeAuthController extends AuthController {
  _FakeAuthController(this._session);
  final Session _session;
  @override
  Session build() => _session;
}

Catalog _catalogForFixture(Catalog base, MatchDetail detail) {
  final agents = Map<String, Agent>.from(base.agents);
  final weapons = Map<WeaponId, Weapon>.from(base.weapons);

  var agentNum = 0;
  for (final p in detail.players) {
    agents.putIfAbsent(
      p.agentId,
      () => Agent(
        id: p.agentId,
        name: 'EnemyAgent${++agentNum}',
        icon: 'https://example.test/agent/${p.agentId}.png',
      ),
    );
  }

  var weaponNum = 0;
  for (final item in detail.items) {
    final id = WeaponId(item.toLowerCase());
    weapons.putIfAbsent(
      id,
      () => Weapon(
        id: id,
        name: 'Gun${++weaponNum}',
        category: WeaponCategory.rifle,
        icon: 'https://example.test/weapon/$item.png',
      ),
    );
  }

  return Catalog(
    manifestId: base.manifestId,
    clientVersion: base.clientVersion,
    weapons: weapons,
    skins: base.skins,
    levelToSkin: base.levelToSkin,
    chromaToSkin: base.chromaToSkin,
    tiers: base.tiers,
    bundles: base.bundles,
    buddies: base.buddies,
    cards: base.cards,
    sprays: base.sprays,
    titles: base.titles,
    flex: base.flex,
    ranks: base.ranks,
    acts: base.acts,
    levelBorders: base.levelBorders,
    agents: agents,
    maps: base.maps,
  );
}

void main() {
  late Catalog catalog;
  late MatchDetail regulation;

  setUp(() {
    regulation = parseMatchDetail(_loadFixture('match_details_regulation.json'))!;
    catalog = _catalogForFixture(parse(fixtureData()), regulation);
  });

  testWidgets('renders five duel rows, ATK/DEF split, and weapon kills sorted descending at 360dp', (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final myIndex = regulation.indexOf('puuid-1')!;
    final stats = performanceStatsOf(regulation, myIndex, catalog);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListView(
            children: [
              MatchPerformance(
                detail: regulation,
                myIndex: myIndex,
                catalog: catalog,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('HEAD TO HEAD'), findsOneWidget);
    expect(find.text('ATTACK VS DEFENCE'), findsOneWidget);
    expect(find.text('KILLS BY WEAPON'), findsOneWidget);

    // Five duel rows with enemy agent names, icons, and K – D text.
    final duelsSection = find.byKey(const Key('performance-duels'));
    expect(stats.duels, hasLength(5));
    for (final duel in stats.duels) {
      final row = find.byKey(ValueKey('duel-row-${duel.enemyIndex}'));
      expect(row, findsOneWidget);
      final agent = catalog.agents[duel.enemy.agentId]!;
      expect(find.descendant(of: row, matching: find.text(agent.name)), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('${duel.kills} – ${duel.deaths}')), findsOneWidget);
      expect(
        find.descendant(
          of: row,
          matching: find.byWidgetPredicate((w) => w is SkinImage && w.url == agent.icon),
        ),
        findsOneWidget,
      );
    }
    expect(find.descendant(of: duelsSection, matching: find.byType(SkinImage)), findsNWidgets(5));

    // ATK and DEF columns and all 7 stat rows.
    final sidesSection = find.byKey(const Key('performance-sides'));
    expect(find.descendant(of: sidesSection, matching: find.text('ATK')), findsOneWidget);
    expect(find.descendant(of: sidesSection, matching: find.text('DEF')), findsOneWidget);
    for (final label in ['Rounds won', 'Win %', 'K/D', 'ACS', 'ADR', 'HS%', 'FK / FD']) {
      expect(find.descendant(of: sidesSection, matching: find.text(label)), findsOneWidget);
    }

    // Weapon rows sorted by kills descending, with icons and NO HS% header in the weapon section.
    final weaponsSection = find.byKey(const Key('performance-weapons'));
    expect(stats.weapons.length, greaterThanOrEqualTo(2));

    final yPositions = <double>[];
    for (final w in stats.weapons) {
      final row = find.byKey(ValueKey('weapon-row-${w.kind.name}-${w.weaponId?.value ?? w.name}'));
      expect(row, findsOneWidget);
      expect(find.descendant(of: row, matching: find.text(w.name)), findsOneWidget);
      expect(find.descendant(of: row, matching: find.text('${w.kills}')), findsOneWidget);
      if (w.icon != null) {
        expect(
          find.descendant(
            of: row,
            matching: find.byWidgetPredicate((widget) => widget is SkinImage && widget.url == w.icon),
          ),
          findsOneWidget,
        );
      }
      yPositions.add(tester.getTopLeft(row).dy);
    }
    for (var i = 1; i < yPositions.length; i++) {
      expect(yPositions[i], greaterThan(yPositions[i - 1]));
      expect(stats.weapons[i - 1].kills, greaterThanOrEqualTo(stats.weapons[i].kills));
    }

    expect(find.descendant(of: weaponsSection, matching: find.textContaining('HS%')), findsNothing);
    expect(find.descendant(of: weaponsSection, matching: find.textContaining('ADR')), findsNothing);
    expect(find.descendant(of: weaponsSection, matching: find.textContaining('DMG')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping PERFORMANCE tab in MatchDetailPage displays MatchPerformance', (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const account = Account(puuid: Puuid('puuid-1'), shard: Shard.ap, gameName: 'TestUser', tagLine: 'NA1');

    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          authProvider.overrideWith(() => _FakeAuthController(const SignedIn(account))),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          matchDetailProvider(regulation.matchId).overrideWith((_) async => DetailLoaded(regulation)),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: MatchDetailPage(matchId: regulation.matchId),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(MatchPerformance), findsNothing);
    await tester.tap(find.text('PERFORMANCE'));
    await tester.pumpAndSettle();

    expect(find.byType(MatchPerformance), findsOneWidget);
    expect(find.text('HEAD TO HEAD'), findsOneWidget);
    expect(find.text('ATTACK VS DEFENCE'), findsOneWidget);
    expect(find.text('KILLS BY WEAPON'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('ability rows show named ability with agent icon or nothing when icon is null', (tester) async {
    const chamberId = 'chamber';
    const tourDeForce = '39099fb5-4293-def4-1e09-2e9080ce7456';
    final detail = MatchDetail(
      matchId: 'ability-perf',
      mapId: '/Game/Maps/Ascent/Ascent',
      queueId: 'competitive',
      start: DateTime.utc(2026, 12, 2),
      durationMs: 60000,
      completionState: 'Completed',
      players: const [
        DetailPlayer(puuid: 'me', gameName: '', tagLine: '', teamId: 'Red', partyId: '', agentId: chamberId, tier: 0, score: 400, roundsPlayed: 1, kills: 2, deaths: 0, assists: 0),
        DetailPlayer(puuid: 'e1', gameName: '', tagLine: '', teamId: 'Blue', partyId: '', agentId: 'e', tier: 0, score: 0, roundsPlayed: 1, kills: 0, deaths: 2, assists: 0),
      ],
      teams: const [
        TeamResult(teamId: 'Red', won: true, roundsWon: 1, numPoints: 1),
        TeamResult(teamId: 'Blue', won: false, roundsWon: 0, numPoints: 0),
      ],
      items: const [tourDeForce, 'Ability1'],
      rounds: const [
        Round(
          number: 0,
          winningTeam: 'Red',
          winningSide: Side.attacker,
          end: RoundEnd.elimination,
          kills: [
            Kill(ms: 100, killer: 0, victim: 1, item: 0, kind: KillKind.weapon),
            Kill(ms: 200, killer: 0, victim: 1, item: 1, kind: KillKind.ability),
          ],
          stats: [],
        ),
      ],
    );

    final withIconCatalog = Catalog(
      manifestId: catalog.manifestId,
      clientVersion: catalog.clientVersion,
      weapons: const {},
      skins: const {},
      levelToSkin: const {},
      chromaToSkin: const {},
      tiers: const [],
      bundles: const {},
      buddies: const {},
      cards: const {},
      sprays: const {},
      titles: const {},
      flex: const {},
      ranks: const {},
      acts: const {},
      levelBorders: const [],
      agents: const {
        chamberId: Agent(
          id: chamberId,
          name: 'Chamber',
          icon: 'https://example.test/chamber.png',
          abilities: {'Ultimate': 'Tour De Force'},
        ),
      },
      maps: const {},
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListView(
            children: [MatchPerformance(detail: detail, myIndex: 0, catalog: withIconCatalog)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final tourRow = find.byKey(const ValueKey('weapon-row-abilities-Tour De Force'));
    expect(find.descendant(of: tourRow, matching: find.text('Tour De Force')), findsOneWidget);
    expect(
      find.descendant(
        of: tourRow,
        matching: find.byWidgetPredicate((w) => w is SkinImage && w.url == 'https://example.test/chamber.png'),
      ),
      findsOneWidget,
    );

    final fallbackRow = find.byKey(const ValueKey('weapon-row-abilities-Abilities'));
    expect(find.descendant(of: fallbackRow, matching: find.text('Abilities')), findsOneWidget);

    // With null catalog, ability row shows no icon widget at all (nothing, not a placeholder weapon icon).
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ListView(
            children: [MatchPerformance(detail: detail, myIndex: 0, catalog: null)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final weaponsSection = find.byKey(const Key('performance-weapons'));
    expect(find.descendant(of: weaponsSection, matching: find.text('Abilities')), findsOneWidget);
    expect(find.descendant(of: weaponsSection, matching: find.byType(SkinImage)), findsNothing);
    expect(find.descendant(of: weaponsSection, matching: find.byType(Icon)), findsNothing);
  });
}
