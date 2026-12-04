import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/match_detail_page.dart';
import 'package:valo_companion/app/match_rounds.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/app/ui.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/stats/match_detail.dart';
import 'package:valo_companion/stats/round_stats.dart';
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

Catalog _catalogForDetails(Catalog base, Iterable<MatchDetail> details) {
  final agents = Map<String, Agent>.from(base.agents);
  final weapons = Map<WeaponId, Weapon>.from(base.weapons);
  final maps = Map<String, GameMap>.from(base.maps);

  var agentNum = 0;
  var weaponNum = 0;
  for (final d in details) {
    maps.putIfAbsent(
      d.mapId,
      () => GameMap(
        id: d.mapId,
        mapUrl: d.mapId,
        name: d.mapId.split('/').last,
        icon: 'https://example.test/map/${d.mapId.split('/').last}.png',
      ),
    );
    for (final p in d.players) {
      agents.putIfAbsent(
        p.agentId,
        () => Agent(
          id: p.agentId,
          name: 'Agent${++agentNum}',
          icon: 'https://example.test/agent/${p.agentId}.png',
        ),
      );
    }
    for (final item in d.items) {
      final wid = WeaponId(item);
      weapons.putIfAbsent(
        wid,
        () => Weapon(
          id: wid,
          name: 'Weapon${++weaponNum}',
          category: WeaponCategory.rifle,
          icon: null,
        ),
      );
    }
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
    maps: maps,
  );
}

void main() {
  late MatchDetail regulation;
  late MatchDetail overtime;
  late MatchDetail surrender;
  late Catalog catalog;

  setUp(() {
    regulation = parseMatchDetail(_loadFixture('match_details_regulation.json'))!;
    overtime = parseMatchDetail(_loadFixture('match_details_overtime.json'))!;
    surrender = parseMatchDetail(_loadFixture('match_details_surrender.json'))!;
    catalog = _catalogForDetails(parse(fixtureData()), [regulation, overtime, surrender]);
  });

  Widget wrapRounds(MatchDetail detail, {int? myIndex, Catalog? cat}) => MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: MatchRounds(
              detail: detail,
              myIndex: myIndex ?? detail.indexOf('puuid-1'),
              catalog: cat ?? catalog,
            ),
          ),
        ),
      );

  testWidgets('overtime fixture shows 1ST HALF, 2ND HALF, and OT groups at 360dp', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(wrapRounds(overtime));
    await tester.pumpAndSettle();

    expect(find.text('1ST HALF'), findsOneWidget);
    expect(find.text('2ND HALF'), findsOneWidget);
    expect(find.text('OT'), findsOneWidget);
    expect(find.text('SURRENDER'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tapping a round updates header, kill feed count, You labels, spike events, and economy', (tester) async {
    tester.view.physicalSize = const Size(360, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final myIndex = regulation.indexOf('puuid-1')!;
    final summaries = roundSummariesOf(regulation, myIndex: myIndex);

    await tester.pumpWidget(wrapRounds(regulation, myIndex: myIndex));
    await tester.pumpAndSettle();

    // Default selection is round 1 (index 0): pistol round won by Blue via Elimination.
    expect(find.text('ROUND 1 · WON · Elimination'), findsOneWidget);
    expect(find.text('PISTOL'), findsNWidgets(2));
    expect(
      find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('kill-row-')),
      findsNWidgets(regulation.rounds[0].kills.length),
    );
    expect(find.text(grouped(summaries[0].yourEconomy.loadout)), findsOneWidget);
    expect(find.text(grouped(summaries[0].enemyEconomy.loadout)), findsOneWidget);

    // Tap round 5 (index 4): defused round with both plant and defuse events.
    final r5 = regulation.rounds[4];
    final s5 = summaries[4];
    await tester.tap(find.byKey(const ValueKey('round-tile-4')));
    await tester.pump();

    expect(find.text('ROUND 5 · WON · Spike defused'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('kill-row-')),
      findsNWidgets(r5.kills.length),
    );
    // Mirror picks are allowed, so plant and defuse lines say whose side the agent was on.
    String objectiveName(int p) {
      if (p == myIndex) return 'You';
      final name = catalog.agents[regulation.players[p].agentId]!.name;
      return regulation.players[p].teamId == regulation.players[myIndex].teamId ? '$name (ally)' : '$name (enemy)';
    }

    final planterName = objectiveName(r5.plant!.player);
    final defuserName = objectiveName(r5.defuse!.player);
    expect(
      find.text('Spike planted on ${r5.plant!.site} at ${formatRoundTime(r5.plant!.ms)} by $planterName'),
      findsOneWidget,
    );
    expect(
      find.text('Defused at ${formatRoundTime(r5.defuse!.ms)} by $defuserName'),
      findsOneWidget,
    );
    expect(find.text('FULL BUY'), findsNWidgets(2));
    expect(find.text(grouped(s5.yourEconomy.loadout)), findsOneWidget);
    expect(find.text(grouped(s5.enemyEconomy.loadout)), findsOneWidget);

    // Tap round 9 (index 8): puuid-1 has 4 kills and dies to Spike detonation.
    final r9 = regulation.rounds[8];
    await tester.ensureVisible(find.byKey(const ValueKey('round-tile-8')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('round-tile-8')));
    await tester.pump();

    expect(find.text('ROUND 9 · LOST · Spike detonated'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('kill-row-')),
      findsNWidgets(r9.kills.length),
    );
    expect(find.text('You'), findsAtLeastNWidgets(4));
    expect(find.text('Spike'), findsOneWidget);
    expect(find.text('HALF BUY'), findsOneWidget);
    expect(find.text('FULL BUY'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders highlight dots for first blood and 3+ kill rounds and SURRENDER group', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final myIndex = regulation.indexOf('puuid-1')!;
    final summaries = roundSummariesOf(regulation, myIndex: myIndex);
    final expectedHighlights = summaries.where((s) => s.hasHighlight).length;
    expect(expectedHighlights, greaterThan(0));

    await tester.pumpWidget(wrapRounds(regulation, myIndex: myIndex));
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('round-dot-')),
      findsNWidgets(expectedHighlights),
    );

    await tester.pumpWidget(wrapRounds(surrender));
    await tester.pumpAndSettle();

    expect(find.text('1ST HALF'), findsOneWidget);
    expect(find.text('SURRENDER'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders Ability, Spike, Melee, Fall, and catalog weapon names in kill feed', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const rifleUuid = '9c82e19d-4575-0200-1a81-3eacf00cf872';
    final customCatalog = Catalog(
      manifestId: catalog.manifestId,
      clientVersion: catalog.clientVersion,
      weapons: {
        const WeaponId(rifleUuid): const Weapon(
          id: WeaponId(rifleUuid),
          name: 'Vandal',
          category: WeaponCategory.rifle,
          icon: null,
        ),
      },
      skins: catalog.skins,
      levelToSkin: catalog.levelToSkin,
      chromaToSkin: catalog.chromaToSkin,
      tiers: catalog.tiers,
      bundles: catalog.bundles,
      buddies: catalog.buddies,
      cards: catalog.cards,
      sprays: catalog.sprays,
      titles: catalog.titles,
      flex: catalog.flex,
      ranks: catalog.ranks,
      acts: catalog.acts,
      levelBorders: catalog.levelBorders,
      agents: const {
        'a1': Agent(id: 'a1', name: 'Jett', icon: null, abilities: {'Ultimate': 'Blade Storm'}),
        'a2': Agent(id: 'a2', name: 'Omen', icon: null),
      },
      maps: catalog.maps,
    );

    final synthetic = MatchDetail(
      matchId: 'synth',
      mapId: '/Game/Maps/Ascent/Ascent',
      queueId: 'competitive',
      start: DateTime.utc(2026, 12, 2),
      durationMs: 60000,
      completionState: 'Completed',
      players: const [
        DetailPlayer(puuid: 'p1', gameName: '', tagLine: '', teamId: 'Red', partyId: '', agentId: 'a1', tier: 0, score: 500, roundsPlayed: 1, kills: 4, deaths: 1, assists: 0),
        DetailPlayer(puuid: 'p2', gameName: '', tagLine: '', teamId: 'Blue', partyId: '', agentId: 'a2', tier: 0, score: 100, roundsPlayed: 1, kills: 1, deaths: 4, assists: 0),
      ],
      teams: const [
        TeamResult(teamId: 'Red', won: true, roundsWon: 1, numPoints: 1),
        TeamResult(teamId: 'Blue', won: false, roundsWon: 0, numPoints: 0),
      ],
      items: const [rifleUuid, 'Ultimate'],
      rounds: const [
        Round(
          number: 0,
          winningTeam: 'Red',
          winningSide: Side.attacker,
          end: RoundEnd.elimination,
          kills: [
            Kill(ms: 10000, killer: 0, victim: 1, item: 0, kind: KillKind.weapon),
            Kill(ms: 15000, killer: 0, victim: 1, item: 1, kind: KillKind.ability),
            Kill(ms: 20000, killer: 0, victim: 1, kind: KillKind.ability),
            Kill(ms: 30000, killer: 0, victim: 1, kind: KillKind.bomb),
            Kill(ms: 40000, killer: 0, victim: 1, kind: KillKind.melee),
            Kill(ms: 50000, killer: 1, victim: 0, kind: KillKind.fall),
          ],
          stats: [
            RoundStat(player: 0, damage: 0, headshots: 0, bodyshots: 0, legshots: 0, score: 0, loadout: 3000, spent: 2000),
            RoundStat(player: 1, damage: 0, headshots: 0, bodyshots: 0, legshots: 0, score: 0, loadout: 3000, spent: 2000),
          ],
        ),
        Round(
          number: 1,
          winningTeam: 'Red',
          winningSide: Side.attacker,
          end: RoundEnd.timer,
          kills: [],
          stats: [
            RoundStat(player: 0, damage: 0, headshots: 0, bodyshots: 0, legshots: 0, score: 0, loadout: 4000, spent: 1000),
            RoundStat(player: 1, damage: 0, headshots: 0, bodyshots: 0, legshots: 0, score: 0, loadout: 20000, spent: 15000),
          ],
        ),
      ],
    );

    await tester.pumpWidget(wrapRounds(synthetic, myIndex: 0, cat: customCatalog));
    await tester.pumpAndSettle();

    expect(find.text('Vandal'), findsOneWidget);
    expect(find.text('Blade Storm'), findsOneWidget);
    expect(find.text('Ability'), findsOneWidget);
    expect(find.text('Spike'), findsOneWidget);
    expect(find.text('Melee'), findsOneWidget);
    expect(find.text('Fall'), findsOneWidget);
    expect(find.text('You'), findsNWidgets(6));
    expect(find.text('Omen'), findsNWidgets(6));

    await tester.tap(find.byKey(const ValueKey('round-tile-1')));
    await tester.pump();

    expect(find.text('ROUND 2 · WON · Time expired'), findsOneWidget);
    expect(find.text('ECO'), findsOneWidget);
    expect(find.text('FULL BUY'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('MatchDetailPage switches to ROUNDS tab when tapped', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const account = Account(puuid: Puuid('puuid-1'), shard: Shard.ap, gameName: 'TestUser', tagLine: 'NA1');
    await tester.pumpWidget(ProviderScope(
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
    ));
    await tester.pumpAndSettle();

    expect(find.text('ROUNDS'), findsOneWidget);
    expect(find.byType(MatchRounds), findsNothing);

    await tester.tap(find.text('ROUNDS'));
    await tester.pumpAndSettle();

    expect(find.byType(MatchRounds), findsOneWidget);
    expect(find.text('ROUND 1 · WON · Elimination'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('round strip legend lists only present round-end icons, highlight dot, and Semantics at 360dp',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final myIndex = regulation.indexOf('puuid-1')!;
    final summaries = roundSummariesOf(regulation, myIndex: myIndex);
    final fbSummary = summaries.firstWhere((s) => s.firstBloodByMe && !s.multiKill);
    final multiSummary = summaries.firstWhere((s) => !s.firstBloodByMe && s.multiKill);
    final plainSummary = summaries.firstWhere((s) => !s.hasHighlight);

    await tester.pumpWidget(wrapRounds(regulation, myIndex: myIndex));
    await tester.pumpAndSettle();

    final legend = find.byKey(const Key('round-strip-legend'));
    expect(legend, findsOneWidget);
    expect(find.descendant(of: legend, matching: find.text('Elimination')), findsOneWidget);
    expect(find.descendant(of: legend, matching: find.text('Spike detonated')), findsOneWidget);
    expect(find.descendant(of: legend, matching: find.text('Spike defused')), findsOneWidget);
    expect(find.descendant(of: legend, matching: find.text('Time ran out')), findsOneWidget);
    expect(find.descendant(of: legend, matching: find.text('Surrendered')), findsNothing);
    expect(find.descendant(of: legend, matching: find.text('Your first kill or 3+ kills')), findsOneWidget);

    // Highlighted round tiles carry their highlight in their Semantics label.
    final semanticsHandle = tester.ensureSemantics();
    try {
      final fbSemantics = tester.getSemantics(find.byKey(ValueKey('round-tile-${fbSummary.index}')));
      expect(fbSemantics.label, 'Round ${fbSummary.displayNumber}, Your first kill');

      final multiSemantics = tester.getSemantics(find.byKey(ValueKey('round-tile-${multiSummary.index}')));
      expect(multiSemantics.label, 'Round ${multiSummary.displayNumber}, 3+ kills');

      final plainSemantics = tester.getSemantics(find.byKey(ValueKey('round-tile-${plainSummary.index}')));
      expect(plainSemantics.label, 'Round ${plainSummary.displayNumber}');
    } finally {
      semanticsHandle.dispose();
    }

    // Surrender fixture with null myIndex shows present round ends and omits Spike detonated/Time ran out and highlight.
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: MatchRounds(detail: surrender, myIndex: null, catalog: catalog),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.descendant(of: legend, matching: find.text('Elimination')), findsOneWidget);
    expect(find.descendant(of: legend, matching: find.text('Spike defused')), findsOneWidget);
    expect(find.descendant(of: legend, matching: find.text('Surrendered')), findsOneWidget);
    expect(find.descendant(of: legend, matching: find.text('Spike detonated')), findsNothing);
    expect(find.descendant(of: legend, matching: find.text('Time ran out')), findsNothing);
    expect(find.descendant(of: legend, matching: find.text('Your first kill or 3+ kills')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('interleaves spike plant and defuse into the kill feed in round time order', (tester) async {
    tester.view.physicalSize = const Size(360, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final myIndex = regulation.indexOf('puuid-1')!;
    // Round 5 (index 4) has kills before plant (92958 ms), two kills after plant (95494, 96401 ms), and defuse (106408 ms).
    final r5 = regulation.rounds[4];
    expect(r5.kills.where((k) => k.ms < r5.plant!.ms), isNotEmpty);
    expect(r5.kills.where((k) => k.ms > r5.plant!.ms && k.ms < r5.defuse!.ms), isNotEmpty);

    await tester.pumpWidget(wrapRounds(regulation, myIndex: myIndex));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('round-tile-4')));
    await tester.pump();

    final plantDy = tester.getTopLeft(find.byKey(const ValueKey('plant-row'))).dy;
    final defuseDy = tester.getTopLeft(find.byKey(const ValueKey('defuse-row'))).dy;
    expect(defuseDy, greaterThan(plantDy));

    var prevDy = -double.infinity;
    for (var i = 0; i < r5.kills.length; i++) {
      final killDy = tester.getTopLeft(find.byKey(ValueKey('kill-row-$i'))).dy;
      expect(killDy, greaterThan(prevDy));
      prevDy = killDy;
      if (r5.kills[i].ms < r5.plant!.ms) {
        expect(killDy, lessThan(plantDy));
      } else {
        expect(killDy, greaterThan(plantDy));
        expect(killDy, lessThan(defuseDy));
      }
    }
    expect(tester.takeException(), isNull);
  });
}
