import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/images.dart';
import 'package:valo_companion/app/labels.dart';
import 'package:valo_companion/app/match_card.dart';
import 'package:valo_companion/app/match_detail_page.dart';
import 'package:valo_companion/app/match_performance.dart';
import 'package:valo_companion/app/match_rounds.dart';
import 'package:valo_companion/app/match_scoreboard.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/riot/errors.dart';
import 'package:valo_companion/stats/match_detail.dart';
import 'package:valo_companion/stats/match_stats.dart';
import 'package:valo_companion/stats/model.dart';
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

Catalog _catalogWithFixtureEntries(Catalog base, Iterable<MatchDetail> details) {
  final maps = Map<String, GameMap>.from(base.maps);
  final agents = Map<String, Agent>.from(base.agents);
  final ranks = Map<int, RankTier>.from(base.ranks);

  var agentNum = 0;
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
      if (p.tier > 0) {
        ranks.putIfAbsent(
          p.tier,
          () => RankTier(
            tier: p.tier,
            name: 'TIER ${p.tier}',
            argb: 0xFFCCCCCC,
            icon: 'https://example.test/rank/${p.tier}.png',
          ),
        );
      }
    }
    if (d.lobbyAvgTier case final avg?) {
      ranks.putIfAbsent(
        avg,
        () => RankTier(
          tier: avg,
          name: 'TIER $avg',
          argb: 0xFFCCCCCC,
          icon: 'https://example.test/rank/$avg.png',
        ),
      );
    }
  }

  return Catalog(
    manifestId: base.manifestId,
    clientVersion: base.clientVersion,
    weapons: base.weapons,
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
    ranks: ranks,
    acts: base.acts,
    levelBorders: base.levelBorders,
    agents: agents,
    maps: maps,
  );
}

void main() {
  late Catalog catalog;
  late MatchDetail regulation;
  late MatchDetail draw;
  late MatchDetail suddenDeath;
  late MatchDetail deathmatch;
  const account = Account(puuid: Puuid('puuid-1'), shard: Shard.ap, gameName: 'TestUser', tagLine: 'NA1');

  setUp(() {
    regulation = parseMatchDetail(_loadFixture('match_details_regulation.json'))!;
    draw = parseMatchDetail(_loadFixture('match_details_draw_synthetic.json'))!;
    suddenDeath = parseMatchDetail(_loadFixture('match_details_sudden_death.json'))!;
    deathmatch = parseMatchDetail(_loadFixture('match_details_deathmatch.json'))!;
    catalog = _catalogWithFixtureEntries(parse(fixtureData()), [regulation, draw, suddenDeath, deathmatch]);
  });

  Widget wrapDetail({
    required String matchId,
    MatchLine? line,
    Account signedInAs = account,
    required FutureOr<MatchDetailResult> Function(Ref ref) loader,
  }) =>
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          authProvider.overrideWith(() => _FakeAuthController(SignedIn(signedInAs))),
          catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
          matchDetailProvider(matchId).overrideWith(loader),
        ],
        child: MaterialApp(
          theme: buildTheme(),
          home: MatchDetailPage(matchId: matchId, line: line),
        ),
      );

  testWidgets('shows loading spinner while detail is pending', (tester) async {
    final completer = Completer<MatchDetailResult>();
    await tester.pumpWidget(wrapDetail(matchId: 'm-load', loader: (_) => completer.future));

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    completer.complete(DetailLoaded(regulation));
    await tester.pumpAndSettle();
  });

  testWidgets('shows error EmptyState and RETRY invalidates provider', (tester) async {
    var attempts = 0;
    await tester.pumpWidget(wrapDetail(
      matchId: regulation.matchId,
      loader: (_) async {
        attempts++;
        if (attempts == 1) throw const RiotNetworkError('offline');
        return DetailLoaded(regulation);
      },
    ));
    await tester.pumpAndSettle();

    expect(find.text("Couldn't reach Riot. Check your connection."), findsOneWidget);
    expect(find.text('RETRY'), findsOneWidget);

    await tester.tap(find.text('RETRY'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.text('DEFEAT'), findsOneWidget);
  });

  testWidgets('two-team header shows DEFEAT, score, metadata, lobby rank, map banner, and ATK/DEF', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(wrapDetail(
      matchId: regulation.matchId,
      loader: (_) async => DetailLoaded(regulation),
    ));
    await tester.pumpAndSettle();

    final sides = sideScoreOf(regulation, 'Blue');
    final expectedMeta = '${weekdayDayMonth(regulation.start)} · ${(regulation.durationMs / 60000).round()} min';
    final lobbyRank = catalog.ranks[regulation.lobbyAvgTier]!;
    final mapIcon = catalog.maps[regulation.mapId]!.icon!;

    expect(find.text('DEFEAT'), findsOneWidget);
    expect(find.text('11 – 13'), findsOneWidget);
    expect(find.text('Competitive'), findsOneWidget);
    expect(find.text(expectedMeta), findsOneWidget);
    expect(find.text('ATK ${sides.atkWon}–${sides.atkLost} · DEF ${sides.defWon}–${sides.defLost}'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is SkinImage && w.url == mapIcon), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is SkinImage && w.url == lobbyRank.icon), findsAtLeastNWidgets(1));
    // Two-team detail shows the tab bar once multiple tabs exist.
    expect(find.text('SCOREBOARD'), findsOneWidget);
    expect(find.text('ROUNDS'), findsOneWidget);
    expect(find.text('PERFORMANCE'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('two-team header shows VICTORY when signed-in player won', (tester) async {
    final redPlayer = regulation.players.firstWhere((p) => p.teamId == 'Red');
    final winnerAccount = Account(puuid: Puuid(redPlayer.puuid), shard: Shard.ap, gameName: 'Winner', tagLine: '001');

    await tester.pumpWidget(wrapDetail(
      matchId: regulation.matchId,
      signedInAs: winnerAccount,
      loader: (_) async => DetailLoaded(regulation),
    ));
    await tester.pumpAndSettle();

    final sides = sideScoreOf(regulation, 'Red');
    expect(find.text('VICTORY'), findsOneWidget);
    expect(find.text('13 – 11'), findsOneWidget);
    expect(find.text('ATK ${sides.atkWon}–${sides.atkLost} · DEF ${sides.defWon}–${sides.defLost}'), findsOneWidget);
  });

  testWidgets('two-team header shows DRAW on synthetic draw fixture', (tester) async {
    await tester.pumpWidget(wrapDetail(
      matchId: draw.matchId,
      loader: (_) async => DetailLoaded(draw),
    ));
    await tester.pumpAndSettle();

    final sides = sideScoreOf(draw, 'Blue');
    expect(find.text('DRAW'), findsOneWidget);
    expect(find.text('13 – 13'), findsOneWidget);
    expect(find.text('ATK ${sides.atkWon}–${sides.atkLost} · DEF ${sides.defWon}–${sides.defLost}'), findsOneWidget);
  });

  testWidgets('scoreboard renders 5+5 rows at 360dp with Riot ID, YOU, agent names, and MVP tags', (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(wrapDetail(
      matchId: regulation.matchId,
      loader: (_) async => DetailLoaded(regulation),
    ));
    await tester.pumpAndSettle();

    expect(find.byType(MatchScoreboard), findsOneWidget);
    expect(find.text('YOUR TEAM'), findsOneWidget);
    expect(find.text('ENEMY TEAM'), findsOneWidget);

    for (var i = 0; i < 10; i++) {
      expect(find.byKey(ValueKey('scoreboard-row-$i')), findsOneWidget);
    }

    // Your row shows your Riot ID and YOU tag; others show their agent names.
    expect(find.text('TestUser#NA1'), findsOneWidget);
    expect(find.text('YOU'), findsOneWidget);

    for (final p in regulation.players) {
      if (p.puuid == 'puuid-1') continue;
      final agentName = catalog.agents[p.agentId]!.name;
      expect(find.text(agentName), findsAtLeastNWidgets(1));
    }

    expect(find.text('MATCH MVP'), findsOneWidget);
    expect(find.text('TEAM MVP'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('scoreboard omits rank icon for tier 0 players (unrated sudden death)', (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final tier0Icon = catalog.ranks[0]?.icon;

    await tester.pumpWidget(wrapDetail(
      matchId: suddenDeath.matchId,
      loader: (_) async => DetailLoaded(suddenDeath),
    ));
    await tester.pumpAndSettle();

    if (tier0Icon != null) {
      expect(find.byWidgetPredicate((w) => w is SkinImage && w.url == tier0Icon), findsNothing);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('sort toggle reorders rows inside each team', (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(wrapDetail(
      matchId: regulation.matchId,
      loader: (_) async => DetailLoaded(regulation),
    ));
    await tester.pumpAndSettle();

    final allStats = playerStatsOf(regulation);
    final blueStats = [for (final s in allStats) if (s.player.teamId == 'Blue') s];

    List<int> renderedBlueOrder() {
      final pairs = [
        for (final s in blueStats)
          (s.index, tester.getTopLeft(find.byKey(ValueKey('scoreboard-row-${s.index}'))).dy),
      ]..sort((a, b) => a.$2.compareTo(b.$2));
      return [for (final p in pairs) p.$1];
    }

    final expectedAcs = (List<PlayerStats>.from(blueStats)..sort((a, b) => comparePlayerStats(a, b, ScoreboardSort.acs)))
        .map((s) => s.index)
        .toList();
    expect(renderedBlueOrder(), expectedAcs);

    final sortBar = find.byKey(const Key('scoreboard-sort'));
    for (final (label, sort) in [
      ('K/D', ScoreboardSort.kd),
      ('ADR', ScoreboardSort.adr),
      ('HS%', ScoreboardSort.hsPct),
    ]) {
      await tester.tap(find.descendant(of: sortBar, matching: find.text(label)));
      await tester.pump();

      final expected = (List<PlayerStats>.from(blueStats)..sort((a, b) => comparePlayerStats(a, b, sort)))
          .map((s) => s.index)
          .toList();
      expect(renderedBlueOrder(), expected, reason: 'sorted by $label');
    }
  });

  testWidgets('tapping a MatchCard opens MatchDetailPage', (tester) async {
    final raw = _loadFixture('match_details_regulation.json');
    final line = parseMatch(raw, 'puuid-1')!.withDetail(regulation, 'puuid-1');

    await tester.pumpWidget(ProviderScope(
      retry: (_, _) => null,
      overrides: [
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 2, 12, 0)),
        authProvider.overrideWith(() => _FakeAuthController(const SignedIn(account))),
        catalogProvider.overrideWith(() => _FakeCatalogNotifier(catalog)),
        matchDetailProvider(line.matchId).overrideWith((_) async => DetailLoaded(regulation)),
      ],
      child: MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: MatchCard(line: line, catalog: catalog)),
      ),
    ));

    await tester.tap(find.byType(MatchCard));
    await tester.pumpAndSettle();

    expect(find.byType(MatchDetailPage), findsOneWidget);
    expect(find.byType(MatchScoreboard), findsOneWidget);
    expect(find.text('DEFEAT'), findsOneWidget);
  });

  testWidgets('Deathmatch shows K/D/A, K/D, score, muted caption, and STANDINGS sorted by placement',
      (tester) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final myIndex = deathmatch.indexOf('puuid-1')!;
    final me = deathmatch.players[myIndex];
    final placement = placementOf(deathmatch, 'puuid-1')!;
    final standings = standingsOf(deathmatch);

    await tester.pumpWidget(wrapDetail(
      matchId: deathmatch.matchId,
      loader: (_) async => DetailLoaded(deathmatch),
    ));
    await tester.pumpAndSettle();

    expect(find.text('#${placement.rank} of ${placement.total}'), findsOneWidget);
    expect(find.text('Deathmatch'), findsOneWidget);
    expect(find.text('${me.kills} / ${me.deaths} / ${me.assists}'), findsOneWidget);
    expect(find.text('K/D'), findsOneWidget);
    expect(find.text((me.kills / me.deaths).toStringAsFixed(2)), findsOneWidget);
    expect(find.text('${me.score}'), findsAtLeastNWidgets(1));
    expect(
      find.text("Riot doesn't record damage in Deathmatch, so ADR and HS% aren't available."),
      findsOneWidget,
    );
    expect(find.text('KILLS'), findsNothing);
    expect(find.text('ADR'), findsNothing);
    expect(find.text('HS%'), findsNothing);
    expect(find.text('—'), findsNothing);
    expect(find.byType(MatchScoreboard), findsNothing);
    expect(find.text('SCOREBOARD'), findsNothing);

    expect(find.text('STANDINGS'), findsOneWidget);
    var prevDy = -double.infinity;
    for (final s in standings) {
      final rowFinder = find.byKey(ValueKey('standings-row-${s.index}'));
      expect(rowFinder, findsOneWidget);
      final dy = tester.getTopLeft(rowFinder).dy;
      expect(dy, greaterThan(prevDy));
      prevDy = dy;

      final agent = catalog.agents[s.player.agentId]!;
      expect(find.descendant(of: rowFinder, matching: find.text('#${s.rank}')), findsOneWidget);
      expect(find.descendant(of: rowFinder, matching: find.text(agent.name)), findsOneWidget);
      expect(
        find.descendant(
          of: rowFinder,
          matching: find.text('${s.player.kills}/${s.player.deaths}/${s.player.assists}'),
        ),
        findsOneWidget,
      );
      expect(find.descendant(of: rowFinder, matching: find.text('${s.player.score}')), findsOneWidget);
      expect(
        find.descendant(
          of: rowFinder,
          matching: find.byWidgetPredicate((w) => w is SkinImage && w.url == agent.icon),
        ),
        findsOneWidget,
      );

      final container = tester.widget<Container>(
        find.descendant(of: rowFinder, matching: find.byType(Container)).first,
      );
      final decoration = container.decoration! as BoxDecoration;
      if (s.index == myIndex) {
        expect(find.descendant(of: rowFinder, matching: find.text('TestUser#NA1')), findsOneWidget);
        expect(find.descendant(of: rowFinder, matching: find.text('YOU')), findsOneWidget);
        expect(decoration.color, Palette.redWash);
      } else {
        expect(find.descendant(of: rowFinder, matching: find.text('YOU')), findsNothing);
        expect(decoration.color, Colors.transparent);
      }
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('DetailGone shows MatchLine summary and Riot retention message', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final raw = _loadFixture('match_details_regulation.json');
    final line = parseMatch(raw, 'puuid-1')!.withDetail(regulation, 'puuid-1');
    final acs = (line.score / line.roundsPlayed).round();
    final hits = line.headshots + line.bodyshots + line.legshots;
    final hsText = '${((line.headshots / hits) * 100).round()}%';

    await tester.pumpWidget(wrapDetail(
      matchId: line.matchId,
      line: line,
      loader: (_) async => DetailGone(line),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Riot no longer keeps the full details of this match.'), findsOneWidget);
    expect(find.text('${line.roundsWon} – ${line.roundsLost}'), findsOneWidget);
    expect(find.text('${line.kills} / ${line.deaths} / ${line.assists}'), findsOneWidget);
    expect(find.text('$acs'), findsOneWidget);
    expect(find.text(hsText), findsOneWidget);
    expect(find.textContaining(weekdayDayMonth(line.start)), findsOneWidget);
    expect(find.byType(MatchScoreboard), findsNothing);
    expect(find.text('SCOREBOARD'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('DetailGone without a MatchLine shows fallback empty state', (tester) async {
    await tester.pumpWidget(wrapDetail(
      matchId: 'gone-no-line',
      loader: (_) async => const DetailGone(null),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Riot no longer keeps the full details of this match.'), findsOneWidget);
  });

  group('landscape / short layout', () {
    testWidgets('at 853x394 landscape, two-team collapses header, pins tab bar, and scrolls tab content without overflow',
        (tester) async {
      tester.view.physicalSize = const Size(853, 394);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(wrapDetail(
        matchId: regulation.matchId,
        loader: (_) async => DetailLoaded(regulation),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final tabBarDyInitial = tester.getTopLeft(find.text('SCOREBOARD')).dy;
      final appBarBottom = tester.getBottomLeft(find.byType(AppBar)).dy;
      expect(tabBarDyInitial, greaterThan(appBarBottom + 80));

      // Scroll past the banner header: header collapses away, tab bar pins under AppBar, scoreboard gets the screen.
      await tester.drag(find.byType(CustomScrollView), const Offset(0, -220));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      expect(find.text('11 – 13'), findsNothing);
      final tabBarDyPinned = tester.getTopLeft(find.text('SCOREBOARD')).dy;
      expect(tabBarDyPinned, closeTo(appBarBottom + 10, 12));
      expect(find.byType(MatchScoreboard), findsOneWidget);
      expect(find.byKey(const ValueKey('scoreboard-row-0')).hitTestable(), findsOneWidget);

      // Switching tabs while collapsed keeps the tab bar pinned and shows the new tab from its top.
      await tester.tap(find.text('ROUNDS'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(MatchRounds), findsOneWidget);
      expect(find.text('1ST HALF').hitTestable(), findsOneWidget);
      expect(find.text('ROUND 1 · WON · Elimination').hitTestable(), findsOneWidget);

      await tester.tap(find.text('PERFORMANCE'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(MatchPerformance), findsOneWidget);
      expect(find.text('HEAD TO HEAD').hitTestable(), findsOneWidget);
    });

    testWidgets('at 853x394 landscape, Deathmatch renders and scrolls with no overflow', (tester) async {
      tester.view.physicalSize = const Size(853, 394);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(wrapDetail(
        matchId: deathmatch.matchId,
        loader: (_) async => DetailLoaded(deathmatch),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('STANDINGS'),
        150,
        scrollable: find.byType(Scrollable),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('STANDINGS').hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('standings-row-0')).hitTestable(), findsOneWidget);
    });

    testWidgets('at 853x394 landscape, expired-match summary renders and scrolls with no overflow', (tester) async {
      tester.view.physicalSize = const Size(853, 394);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final raw = _loadFixture('match_details_regulation.json');
      final line = parseMatch(raw, 'puuid-1')!.withDetail(regulation, 'puuid-1');
      await tester.pumpWidget(wrapDetail(
        matchId: '${line.matchId}-gone',
        line: line,
        loader: (_) async => DetailGone(line),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.scrollUntilVisible(
        find.text('Riot no longer keeps the full details of this match.'),
        150,
        scrollable: find.byType(Scrollable),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Riot no longer keeps the full details of this match.').hitTestable(), findsOneWidget);
    });
  });
}
