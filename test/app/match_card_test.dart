import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/images.dart';
import 'package:valo_companion/app/labels.dart';
import 'package:valo_companion/app/match_card.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/stats/model.dart';

import '../catalog/parse_test.dart' show fixtureData, parse;

void main() {
  late Catalog catalog;
  late GameMap map;
  late Agent agent;
  late RankTier rank;
  final now = DateTime.utc(2026, 12, 2, 12, 0);

  setUp(() {
    catalog = parse(fixtureData());
    map = catalog.maps.values.firstWhere((m) => m.icon != null);
    agent = catalog.agents.values.firstWhere((a) => a.icon != null);
    rank = catalog.ranks.values.firstWhere((r) => r.tier > 0 && r.icon != null);
  });

  MatchLine makeLine({
    MatchOutcome outcome = MatchOutcome.win,
    String queueId = 'competitive',
    DateTime? start,
    int roundsPlayed = 20,
    int roundsWon = 13,
    int roundsLost = 7,
    int kills = 24,
    int deaths = 12,
    int assists = 6,
    int score = 5400,
    int headshots = 18,
    int bodyshots = 30,
    int legshots = 2,
    MvpKind mvp = MvpKind.none,
    int? lobbyAvgTier,
    int? myTier,
    int? placement,
  }) =>
      MatchLine(
        matchId: 'm1',
        start: start ?? now.subtract(const Duration(hours: 2)),
        queueId: queueId,
        seasonId: 'act',
        mapId: map.mapUrl,
        agentId: agent.id,
        outcome: outcome,
        roundsPlayed: roundsPlayed,
        roundsWon: roundsWon,
        roundsLost: roundsLost,
        kills: kills,
        deaths: deaths,
        assists: assists,
        score: score,
        damage: 3100,
        headshots: headshots,
        bodyshots: bodyshots,
        legshots: legshots,
        firstKills: 4,
        firstDeaths: 2,
        kastRounds: 16,
        plants: 3,
        defuses: 1,
        mvp: mvp,
        lobbyAvgTier: lobbyAvgTier,
        myTier: myTier,
        placement: placement,
      );

  Widget wrap(MatchLine line) => ProviderScope(
        overrides: [clockProvider.overrideWithValue(() => now)],
        child: MaterialApp(
          theme: buildTheme(),
          home: Scaffold(body: MatchCard(line: line, catalog: catalog)),
        ),
      );

  test('relativeMatchTime covers now, minutes, hours, Yesterday, days, and dayMonth', () {
    expect(relativeMatchTime(now.subtract(const Duration(seconds: 30)), now), 'now');
    expect(relativeMatchTime(now.subtract(const Duration(minutes: 5)), now), '5m ago');
    expect(relativeMatchTime(now.subtract(const Duration(hours: 2)), now), '2h ago');
    final local = now.toLocal();
    final today = DateTime(local.year, local.month, local.day);
    expect(relativeMatchTime(today.subtract(const Duration(hours: 2)), today.add(const Duration(hours: 9))), 'Yesterday');
    // 42 hours earlier but two calendar days back: Monday 22:07 seen on Wednesday 16:00.
    expect(relativeMatchTime(today.subtract(const Duration(days: 2)).add(const Duration(hours: 22)),
        today.add(const Duration(hours: 16))), '2d ago');
    expect(relativeMatchTime(now.subtract(const Duration(days: 3)), now), '3d ago');
    final older = DateTime.utc(2026, 11, 12, 12, 0);
    expect(relativeMatchTime(older, now), dayMonth(older));
  });

  testWidgets('renders a win with map art, score, K/D/A, ACS, HS%, MVP tag, and your rank icon', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final line = makeLine(
      outcome: MatchOutcome.win,
      mvp: MvpKind.match,
      myTier: rank.tier,
    );

    await tester.pumpWidget(wrap(line));

    expect(find.text('WIN'), findsOneWidget);
    expect(find.text('MATCH MVP'), findsOneWidget);
    expect(find.text(map.name.toUpperCase()), findsOneWidget);
    expect(find.text('Competitive'), findsOneWidget);
    expect(find.text('2h ago'), findsOneWidget);
    expect(find.text('13 – 7'), findsOneWidget);
    expect(find.text('24 / 12 / 6'), findsOneWidget);
    expect(find.text('270'), findsOneWidget);
    expect(find.text('ACS'), findsOneWidget);
    expect(find.text('36%'), findsOneWidget);
    expect(find.text('HS%'), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is SkinImage && w.url == map.icon && w.width.isFinite), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is SkinImage && w.url == agent.icon), findsOneWidget);
    expect(find.byWidgetPredicate((w) => w is SkinImage && w.url == rank.icon), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('renders a loss with TEAM MVP tag', (tester) async {
    await tester.pumpWidget(wrap(makeLine(
      outcome: MatchOutcome.loss,
      roundsWon: 8,
      roundsLost: 13,
      mvp: MvpKind.team,
    )));

    expect(find.text('LOSS'), findsOneWidget);
    expect(find.text('TEAM MVP'), findsOneWidget);
    expect(find.text('8 – 13'), findsOneWidget);
  });

  testWidgets('renders a draw', (tester) async {
    await tester.pumpWidget(wrap(makeLine(
      outcome: MatchOutcome.draw,
      roundsWon: 14,
      roundsLost: 14,
      roundsPlayed: 28,
    )));

    expect(find.text('DRAW'), findsOneWidget);
    expect(find.text('14 – 14'), findsOneWidget);
  });

  testWidgets('renders a Deathmatch placement line with no score, no ACS, and no HS% when hits == 0',
      (tester) async {
    await tester.pumpWidget(wrap(makeLine(
      queueId: 'deathmatch',
      outcome: MatchOutcome.loss,
      placement: 3,
      roundsPlayed: 1,
      roundsWon: 0,
      roundsLost: 1,
      kills: 28,
      deaths: 19,
      assists: 4,
      score: 2800,
      headshots: 0,
      bodyshots: 0,
      legshots: 0,
    )));

    expect(find.text('#3'), findsOneWidget);
    expect(find.text('WIN'), findsNothing);
    expect(find.text('LOSS'), findsNothing);
    expect(find.text('DRAW'), findsNothing);
    expect(find.text('Deathmatch'), findsOneWidget);
    expect(find.text('0 – 1'), findsNothing);
    expect(find.text('ACS'), findsNothing);
    expect(find.text('28 / 19 / 4'), findsOneWidget);
    expect(find.text('—'), findsNothing);
    expect(find.text('HS%'), findsNothing);
  });

  testWidgets('omits HS% on any line with zero shot data', (tester) async {
    await tester.pumpWidget(wrap(makeLine(
      headshots: 0,
      bodyshots: 0,
      legshots: 0,
    )));

    expect(find.text('ACS'), findsOneWidget);
    expect(find.text('—'), findsNothing);
    expect(find.text('HS%'), findsNothing);
  });

  testWidgets('renders an older line with no MVP tag and no rank icon', (tester) async {
    await tester.pumpWidget(wrap(makeLine(
      mvp: MvpKind.none,
      lobbyAvgTier: null,
    )));

    expect(find.text('MATCH MVP'), findsNothing);
    expect(find.text('TEAM MVP'), findsNothing);
    expect(find.byWidgetPredicate((w) => w is SkinImage && w.url == rank.icon), findsNothing);
  });
}
