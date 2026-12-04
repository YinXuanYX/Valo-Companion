import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/stats/match_filter.dart';
import 'package:valo_companion/stats/model.dart';

const _ascent = '/Game/Maps/Ascent/Ascent';
const _bind = '/Game/Maps/Duality/Duality';
const _split = '/Game/Maps/Bonsai/Bonsai';
const _haven = '/Game/Maps/Triad/Triad';

const _jett = 'add6443a-41bd-e414-f6ad-e58d267f4e95';
const _omen = '8e253930-4c05-31dd-1b6c-968525494517';
const _reyna = 'a3bfb853-43b2-7238-a4f1-ad90e9e46bcc';

Catalog _catalog() => const Catalog(
      manifestId: 'm',
      clientVersion: 'v',
      weapons: {},
      skins: {},
      levelToSkin: {},
      chromaToSkin: {},
      tiers: [],
      bundles: {},
      buddies: {},
      cards: {},
      sprays: {},
      titles: {},
      flex: {},
      ranks: {},
      acts: {},
      levelBorders: [],
      agents: {
        _reyna: Agent(id: _reyna, name: 'Reyna', icon: null),
        _omen: Agent(id: _omen, name: 'Omen', icon: null),
        _jett: Agent(id: _jett, name: 'Jett', icon: null),
      },
      maps: {
        _split: GameMap(id: 'split', mapUrl: _split, name: 'Split', icon: null),
        _ascent: GameMap(id: 'ascent', mapUrl: _ascent, name: 'Ascent', icon: null),
        _bind: GameMap(id: 'bind', mapUrl: _bind, name: 'Bind', icon: null),
        _haven: GameMap(id: 'haven', mapUrl: _haven, name: 'Haven', icon: null),
      },
    );

MatchLine _line(
  String id, {
  String mapId = _ascent,
  String agentId = _jett,
  MatchOutcome outcome = MatchOutcome.win,
  int minutesAgo = 0,
}) =>
    MatchLine(
      matchId: id,
      start: DateTime.utc(2026, 11, 24).subtract(Duration(minutes: minutesAgo)),
      queueId: 'competitive',
      seasonId: 'act',
      mapId: mapId,
      agentId: agentId,
      outcome: outcome,
      roundsPlayed: 20,
      roundsWon: outcome == MatchOutcome.win ? 13 : (outcome == MatchOutcome.draw ? 13 : 7),
      roundsLost: outcome == MatchOutcome.win ? 7 : 13,
      kills: 20,
      deaths: 12,
      assists: 5,
      score: 4800,
      damage: 2900,
      headshots: 12,
      bodyshots: 24,
      legshots: 4,
      firstKills: 3,
      firstDeaths: 2,
      kastRounds: 15,
      plants: 2,
      defuses: 1,
    );

void main() {
  final catalog = _catalog();
  final lines = [
    _line('m1', mapId: _ascent, agentId: _jett, outcome: MatchOutcome.win, minutesAgo: 10),
    _line('m2', mapId: _split, agentId: _reyna, outcome: MatchOutcome.loss, minutesAgo: 20),
    _line('m3', mapId: _bind, agentId: _omen, outcome: MatchOutcome.draw, minutesAgo: 30),
    _line('m4', mapId: _ascent, agentId: _omen, outcome: MatchOutcome.loss, minutesAgo: 40),
    _line('m5', mapId: _split, agentId: _jett, outcome: MatchOutcome.win, minutesAgo: 50),
  ];

  test('default MatchFilter is empty and returns all lines in order', () {
    const f = MatchFilter();
    expect(f.isEmpty, isTrue);
    expect(filterMatches(lines, f, catalog).map((l) => l.matchId), ['m1', 'm2', 'm3', 'm4', 'm5']);
  });

  test('outcome filter matches wins, losses, and draws alone', () {
    expect(
      filterMatches(lines, const MatchFilter(outcome: OutcomeFilter.wins), catalog).map((l) => l.matchId),
      ['m1', 'm5'],
    );
    expect(
      filterMatches(lines, const MatchFilter(outcome: OutcomeFilter.losses), catalog).map((l) => l.matchId),
      ['m2', 'm4'],
    );
    expect(
      filterMatches(lines, const MatchFilter(outcome: OutcomeFilter.draws), catalog).map((l) => l.matchId),
      ['m3'],
    );
  });

  test('mapId and agentId filter by exact id and keep order', () {
    expect(
      filterMatches(lines, const MatchFilter(mapId: _ascent), catalog).map((l) => l.matchId),
      ['m1', 'm4'],
    );
    expect(
      filterMatches(lines, const MatchFilter(agentId: _omen), catalog).map((l) => l.matchId),
      ['m3', 'm4'],
    );
  });

  test('text filter trims and matches map or agent name case-insensitively', () {
    expect(
      filterMatches(lines, const MatchFilter(text: '  sPlIt '), catalog).map((l) => l.matchId),
      ['m2', 'm5'],
    );
    expect(
      filterMatches(lines, const MatchFilter(text: 'REY'), catalog).map((l) => l.matchId),
      ['m2'],
    );
    expect(
      filterMatches(lines, const MatchFilter(text: '   '), catalog).map((l) => l.matchId),
      ['m1', 'm2', 'm3', 'm4', 'm5'],
    );
    expect(filterMatches(lines, const MatchFilter(text: 'unknown'), catalog), isEmpty);
  });

  test('combined filters narrow by all active criteria and keep order', () {
    final res = filterMatches(
      lines,
      const MatchFilter(text: 'je', outcome: OutcomeFilter.wins, mapId: _split, agentId: _jett),
      catalog,
    );
    expect(res.map((l) => l.matchId), ['m5']);

    final none = filterMatches(
      lines,
      const MatchFilter(outcome: OutcomeFilter.wins, mapId: _bind),
      catalog,
    );
    expect(none, isEmpty);
  });

  test('mapsIn and agentsIn return distinct present ids sorted by display name', () {
    // Haven is in catalog but absent from lines, so it must not appear.
    expect(mapsIn(lines, catalog), [_ascent, _bind, _split]);
    expect(agentsIn(lines, catalog), [_jett, _omen, _reyna]);

    final single = [_line('s1', mapId: _split, agentId: _reyna)];
    expect(mapsIn(single, catalog), [_split]);
    expect(agentsIn(single, catalog), [_reyna]);
  });

  test('copyWith updates fields and clears mapId and agentId explicitly', () {
    const start = MatchFilter(text: 'asc', outcome: OutcomeFilter.wins, mapId: _ascent, agentId: _jett);
    expect(start.isEmpty, isFalse);

    final kept = start.copyWith(text: 'split');
    expect(kept.mapId, _ascent);
    expect(kept.agentId, _jett);
    expect(kept.outcome, OutcomeFilter.wins);

    final clearedMap = start.copyWith(mapId: () => null);
    expect(clearedMap.mapId, isNull);
    expect(clearedMap.agentId, _jett);

    final clearedBoth = clearedMap.copyWith(agentId: () => null, text: '', outcome: OutcomeFilter.all);
    expect(clearedBoth.isEmpty, isTrue);
    expect(clearedBoth, const MatchFilter());
  });

  test('filtering 1,000 lines by text stays well under 20 ms median', () {
    const mapIds = [_ascent, _bind, _split, _haven];
    const agentIds = [_jett, _omen, _reyna];
    const outcomes = MatchOutcome.values;
    final thousand = List.generate(
      1000,
      (i) => _line(
        'm$i',
        mapId: mapIds[i % mapIds.length],
        agentId: agentIds[i % agentIds.length],
        outcome: outcomes[i % outcomes.length],
        minutesAgo: i,
      ),
    );
    const query = MatchFilter(text: 'reyna');

    // Warm up JIT before measuring.
    for (var i = 0; i < 10; i++) {
      filterMatches(thousand, query, catalog);
    }

    final samplesUs = <int>[];
    final sw = Stopwatch();
    for (var i = 0; i < 100; i++) {
      sw
        ..reset()
        ..start();
      final out = filterMatches(thousand, query, catalog);
      sw.stop();
      expect(out, isNotEmpty);
      samplesUs.add(sw.elapsedMicroseconds);
    }
    samplesUs.sort();
    final medianUs = samplesUs[samplesUs.length ~/ 2];
    // ignore: avoid_print
    print('filterMatches 1000-line text query median: $medianUs us');
    expect(medianUs, lessThan(20000));
  });

  group('visibleOutcomeFilters', () {
    test('returns empty for Deathmatch regardless of draws or selected filter', () {
      final drawLines = [_line('d1', outcome: MatchOutcome.draw)];
      expect(visibleOutcomeFilters(StatsQueue.deathmatch, lines), isEmpty);
      expect(visibleOutcomeFilters(StatsQueue.deathmatch, drawLines), isEmpty);
      expect(
        visibleOutcomeFilters(StatsQueue.deathmatch, lines, selected: OutcomeFilter.wins),
        isEmpty,
      );
      expect(
        visibleOutcomeFilters(StatsQueue.deathmatch, drawLines, selected: OutcomeFilter.draws),
        isEmpty,
      );
    });

    test('omits draws on other queues unless list contains a draw or DRAWS is selected', () {
      final noDraws = [
        _line('w1', outcome: MatchOutcome.win),
        _line('l1', outcome: MatchOutcome.loss),
      ];
      expect(
        visibleOutcomeFilters(StatsQueue.competitive, noDraws),
        [OutcomeFilter.all, OutcomeFilter.wins, OutcomeFilter.losses],
      );
      expect(
        visibleOutcomeFilters(StatsQueue.unrated, noDraws, selected: OutcomeFilter.draws),
        [OutcomeFilter.all, OutcomeFilter.wins, OutcomeFilter.losses, OutcomeFilter.draws],
      );
      expect(
        visibleOutcomeFilters(StatsQueue.competitive, lines),
        [OutcomeFilter.all, OutcomeFilter.wins, OutcomeFilter.losses, OutcomeFilter.draws],
      );
    });
  });
}
