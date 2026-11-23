import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/profile/model.dart';

import '../catalog/parse_test.dart' show fixtureData, parse;

// Act ids from the seasons fixture.
const actV = '8102cd81-43a0-d0d7-bd59-47b8fe9bed1b'; // 2026-08-19 .. 2026-10-14
const actVI = 'd816f426-48ea-f052-117f-9697a155b319'; // 2026-10-14 .. 2027-01-06

/// SYNTHETIC: shaped like the documented account-xp v1 and mmr v1 responses (valapidocs), trimmed to the
/// fields the app reads plus a few it must ignore.
Map<String, Object?> payload({Map<String, Object?>? seasons}) => {
      'xp': {
        'Subject': 'p1',
        'Progress': {'Level': 142, 'XP': 2850},
        'History': <Object?>[],
      },
      'mmr': {
        'Subject': 'p1',
        'QueueSkills': {
          'competitive': {'TotalGamesNeededForRating': 0, 'SeasonalInfoBySeasonID': seasons},
          'unrated': {'SeasonalInfoBySeasonID': null},
        },
        'LatestCompetitiveUpdate': {'TierAfterUpdate': 14, 'RankedRatingAfterUpdate': 54},
      },
    };

Map<String, Object?> act(String id, {required int tier, required int rr, int wins = 0, int games = 0, Map<String, int>? winsByTier}) => {
      'SeasonID': id,
      'NumberOfWins': wins,
      'NumberOfGames': games,
      'CompetitiveTier': tier,
      'RankedRating': rr,
      'WinsByTier': winsByTier,
      'Rank': 0,
    };

void main() {
  final catalog = parse(fixtureData());
  final now = DateTime.utc(2026, 11, 24);

  test('level and XP come from account-xp', () {
    final p = parseProfile(payload());
    expect((p.level, p.xp), (142, 2850));
    expect(p.acts, isEmpty); // SeasonalInfoBySeasonID can be null for a player who never played ranked
  });

  test('rank this act, with RR, wins, games and the peak tier from WinsByTier', () {
    final p = parseProfile(payload(seasons: {
      actVI: act(actVI, tier: 14, rr: 54, wins: 12, games: 20, winsByTier: {'14': 9, '21': 3, '27': 0}),
    }));
    final r = currentRank(p, catalog, now);
    expect((r.rank.name, r.rr, r.isCurrentAct, r.act?.title), ('GOLD 3', 54, true, 'V26 // ACT VI'));
    expect((r.record!.wins, r.record!.games), (12, 20));
    final peak = peakRank(p, catalog)!;
    expect(peak.rank.name, 'ASCENDANT 1'); // tier 27 had zero wins, so it doesn't count
  });

  test('peak tied across acts: the most recent act is named', () {
    final p = parseProfile(payload(seasons: {
      actVI: act(actVI, tier: 14, rr: 0, wins: 1, games: 1, winsByTier: {'21': 1}),
      actV: act(actV, tier: 21, rr: 0, wins: 1, games: 1, winsByTier: {'21': 1}),
    }));
    expect(peakRank(p, catalog)!.act.title, 'V26 // ACT VI');
  });

  test('no ranked games this act: shows the last act played, marked as not current', () {
    final p = parseProfile(payload(seasons: {
      actV: act(actV, tier: 21, rr: 10, wins: 30, games: 55),
      actVI: act(actVI, tier: 0, rr: 0),
    }));
    final r = currentRank(p, catalog, now);
    expect((r.rank.name, r.isCurrentAct, r.act?.title), ('ASCENDANT 1', false, 'V26 // ACT V'));
  });

  test('never played ranked: Unranked for the current act, no peak', () {
    final p = parseProfile(payload(seasons: {}));
    final r = currentRank(p, catalog, now);
    expect((r.rank.tier, r.isCurrentAct, r.record), (0, true, null));
    expect(peakRank(p, catalog), isNull);
  });

  test('an act the catalog does not know (older than the fixture) is ignored rather than crashing', () {
    final p = parseProfile(payload(seasons: {'old-act': act('old-act', tier: 27, rr: 400, wins: 1, games: 1)}));
    expect(currentRank(p, catalog, now).rank.tier, 0);
    expect(peakRank(p, catalog), isNull);
  });
}
