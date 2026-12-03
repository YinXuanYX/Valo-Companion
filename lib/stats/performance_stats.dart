/// Pure per-player performance statistics computed on demand from a pruned [MatchDetail].
library;

import 'dart:math' as math;

import '../catalog/model.dart';
import 'match_detail.dart';

/// Head-to-head kill/death record against one enemy player.
final class DuelRecord {
  const DuelRecord({
    required this.enemyIndex,
    required this.enemy,
    required this.kills,
    required this.deaths,
  });

  final int enemyIndex;
  final DetailPlayer enemy;
  final int kills;
  final int deaths;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DuelRecord &&
          other.enemyIndex == enemyIndex &&
          other.enemy == enemy &&
          other.kills == kills &&
          other.deaths == deaths;

  @override
  int get hashCode => Object.hash(enemyIndex, enemy, kills, deaths);
}

/// Performance metrics for one side (attack or defence) of a match.
final class SidePerformance {
  const SidePerformance({
    required this.rounds,
    required this.roundsWon,
    required this.kills,
    required this.deaths,
    required this.score,
    required this.damage,
    required this.headshots,
    required this.bodyshots,
    required this.legshots,
    required this.firstKills,
    required this.firstDeaths,
  });

  static const empty = SidePerformance(
    rounds: 0,
    roundsWon: 0,
    kills: 0,
    deaths: 0,
    score: 0,
    damage: 0,
    headshots: 0,
    bodyshots: 0,
    legshots: 0,
    firstKills: 0,
    firstDeaths: 0,
  );

  final int rounds;
  final int roundsWon;
  final int kills;
  final int deaths;
  final int score;
  final int damage;
  final int headshots;
  final int bodyshots;
  final int legshots;
  final int firstKills;
  final int firstDeaths;

  int get roundsLost => rounds - roundsWon;
  double? get winPct => rounds == 0 ? null : (roundsWon / rounds) * 100.0;
  double get kd => kills / math.max(1, deaths);
  double get acs => rounds == 0 ? 0.0 : score / rounds;
  double get adr => rounds == 0 ? 0.0 : damage / rounds;

  double? get hsPct {
    final hits = headshots + bodyshots + legshots;
    return hits == 0 ? null : (headshots / hits) * 100.0;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SidePerformance &&
          other.rounds == rounds &&
          other.roundsWon == roundsWon &&
          other.kills == kills &&
          other.deaths == deaths &&
          other.score == score &&
          other.damage == damage &&
          other.headshots == headshots &&
          other.bodyshots == bodyshots &&
          other.legshots == legshots &&
          other.firstKills == firstKills &&
          other.firstDeaths == firstDeaths;

  @override
  int get hashCode => Object.hash(
        rounds,
        roundsWon,
        kills,
        deaths,
        score,
        damage,
        headshots,
        bodyshots,
        legshots,
        firstKills,
        firstDeaths,
      );
}

final class SideSplit {
  const SideSplit({required this.attack, required this.defence});

  static const empty = SideSplit(attack: SidePerformance.empty, defence: SidePerformance.empty);

  final SidePerformance attack;
  final SidePerformance defence;

  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is SideSplit && other.attack == attack && other.defence == defence;

  @override
  int get hashCode => Object.hash(attack, defence);
}

enum WeaponGroupKind { weapon, abilities, other }

/// Kill count for one weapon item or non-weapon kill group (`Abilities`, `Other`).
final class WeaponKills {
  const WeaponKills({
    required this.kind,
    required this.name,
    required this.kills,
    this.weaponId,
    this.icon,
  });

  final WeaponGroupKind kind;
  final String name;
  final int kills;
  final WeaponId? weaponId;
  final String? icon;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WeaponKills &&
          other.kind == kind &&
          other.name == name &&
          other.kills == kills &&
          other.weaponId == weaponId &&
          other.icon == icon;

  @override
  int get hashCode => Object.hash(kind, name, kills, weaponId, icon);
}

final class PerformanceStats {
  const PerformanceStats({
    required this.duels,
    required this.sides,
    required this.weapons,
  });

  static const empty = PerformanceStats(duels: [], sides: SideSplit.empty, weapons: []);

  final List<DuelRecord> duels;
  final SideSplit sides;
  final List<WeaponKills> weapons;
}

String? _attackingTeam(MatchDetail detail, Round round) {
  final atk = round.attackingTeam;
  if (atk != null) return atk;
  if (detail.isTwoTeam && round.winningSide == Side.defender && round.winningTeam.isNotEmpty) {
    for (final t in detail.teams) {
      if (t.teamId != round.winningTeam) return t.teamId;
    }
  }
  return null;
}

/// Computes head-to-head kills and deaths for [myIndex] against each enemy player, skipping surrendered rounds.
List<DuelRecord> duelsOf(MatchDetail detail, int myIndex) {
  if (myIndex < 0 || myIndex >= detail.players.length) return const [];
  final myTeamId = detail.players[myIndex].teamId;

  final enemies = <int>[];
  final kills = <int, int>{};
  final deaths = <int, int>{};
  for (var i = 0; i < detail.players.length; i++) {
    if (detail.players[i].teamId == myTeamId) continue;
    enemies.add(i);
    kills[i] = 0;
    deaths[i] = 0;
  }

  for (final round in detail.rounds) {
    if (round.end == RoundEnd.surrendered) continue;
    for (final k in round.kills) {
      if (k.killer == myIndex && kills.containsKey(k.victim)) {
        kills[k.victim] = kills[k.victim]! + 1;
      } else if (k.victim == myIndex && deaths.containsKey(k.killer)) {
        deaths[k.killer] = deaths[k.killer]! + 1;
      }
    }
  }

  return List<DuelRecord>.unmodifiable([
    for (final i in enemies)
      DuelRecord(
        enemyIndex: i,
        enemy: detail.players[i],
        kills: kills[i]!,
        deaths: deaths[i]!,
      ),
  ]);
}

final class _SideAcc {
  int rounds = 0;
  int roundsWon = 0;
  int kills = 0;
  int deaths = 0;
  int score = 0;
  int damage = 0;
  int headshots = 0;
  int bodyshots = 0;
  int legshots = 0;
  int firstKills = 0;
  int firstDeaths = 0;

  SidePerformance build() => SidePerformance(
        rounds: rounds,
        roundsWon: roundsWon,
        kills: kills,
        deaths: deaths,
        score: score,
        damage: damage,
        headshots: headshots,
        bodyshots: bodyshots,
        legshots: legshots,
        firstKills: firstKills,
        firstDeaths: firstDeaths,
      );
}

/// Computes attack vs defence performance for [myIndex], skipping surrendered rounds.
SideSplit sideSplitOf(MatchDetail detail, int myIndex) {
  if (myIndex < 0 || myIndex >= detail.players.length) return SideSplit.empty;
  final myTeamId = detail.players[myIndex].teamId;
  final atk = _SideAcc();
  final def = _SideAcc();

  for (final round in detail.rounds) {
    if (round.end == RoundEnd.surrendered) continue;
    final atkTeam = _attackingTeam(detail, round);
    if (atkTeam == null || round.winningTeam.isEmpty) continue;
    final side = atkTeam == myTeamId ? atk : def;

    side.rounds++;
    if (round.winningTeam == myTeamId) side.roundsWon++;

    for (final s in round.stats) {
      if (s.player != myIndex) continue;
      side.score += s.score;
      side.damage += s.damage;
      side.headshots += s.headshots;
      side.bodyshots += s.bodyshots;
      side.legshots += s.legshots;
    }

    for (final k in round.kills) {
      if (k.killer == myIndex && detail.players[k.victim].teamId != myTeamId) {
        side.kills++;
      }
      // Spike detonation deaths are recorded with killer == victim and kind == bomb, and do not count as deaths.
      if (k.victim == myIndex && k.kind != KillKind.bomb) {
        side.deaths++;
      }
    }

    if (round.kills.isNotEmpty) {
      var earliest = round.kills.first;
      for (var i = 1; i < round.kills.length; i++) {
        if (round.kills[i].ms < earliest.ms) earliest = round.kills[i];
      }
      if (earliest.killer == myIndex) side.firstKills++;
      if (earliest.victim == myIndex) side.firstDeaths++;
    }
  }

  return SideSplit(attack: atk.build(), defence: def.build());
}

/// Ability weapons Riot records as `damageType: Weapon` with an item UUID absent from `/v1/weapons`.
///
/// Identified from 24 real matches: Headhunter kills happen in pistol rounds and in matches with 0 ultimate
/// casts, while Tour De Force and Overdrive kills happen only in matches with ultimate casts and in no more
/// rounds than the number of casts.
const abilityWeaponSlots = <String, String>{
  '856d9a7e-4b06-dc37-15dc-9d809c37cb90': 'Ability1', // Chamber, Headhunter
  '39099fb5-4293-def4-1e09-2e9080ce7456': 'Ultimate', // Chamber, Tour De Force
  '95336ae4-45d4-1032-cfaf-6bad01910607': 'Ultimate', // Neon, Overdrive
};

String? _killItem(Kill kill, List<String> items) =>
    kill.item != null && kill.item! >= 0 && kill.item! < items.length ? items[kill.item!] : null;

Weapon? _catalogWeapon(String? item, Catalog? catalog) {
  if (item == null || item.isEmpty || catalog == null) return null;
  return catalog.weapons[WeaponId(item)] ?? catalog.weapons[WeaponId(item.toLowerCase())];
}

/// Maps a [Kill] to its valorant-api ability slot (`Ability1`, `Ability2`, `Grenade`, `Ultimate`, `Passive`),
/// or null when the kill is not a recognized ability kill.
String? abilitySlotOf(Kill kill, List<String> items) {
  final item = _killItem(kill, items);
  if (item == null || item.isEmpty) return null;
  return switch (kill.kind) {
    KillKind.ability => item == 'GrenadeAbility' ? 'Grenade' : item,
    KillKind.weapon => abilityWeaponSlots[item.toLowerCase()],
    KillKind.bomb || KillKind.melee || KillKind.fall || KillKind.other => null,
  };
}

String? _abilityName(Kill kill, MatchDetail detail, Catalog? catalog) {
  final slot = abilitySlotOf(kill, detail.items);
  if (slot == null) return null;
  final agentId = kill.killer >= 0 && kill.killer < detail.players.length
      ? detail.players[kill.killer].agentId
      : null;
  final name = agentId == null ? null : catalog?.agents[agentId]?.abilities[slot];
  return name != null && name.isNotEmpty ? name : null;
}

/// Returns the user-facing label for a [kill]: catalog weapon name, killer agent's ability name, or fallback.
String killLabel(Kill kill, MatchDetail detail, Catalog? catalog) {
  final item = _killItem(kill, detail.items);
  if (kill.kind == KillKind.weapon) {
    final weapon = _catalogWeapon(item, catalog);
    if (weapon != null && weapon.name.isNotEmpty) return weapon.name;
  }

  if (abilitySlotOf(kill, detail.items) != null) {
    return _abilityName(kill, detail, catalog) ?? 'Ability';
  }

  return switch (kill.kind) {
    KillKind.weapon => 'Weapon',
    KillKind.ability => 'Ability',
    KillKind.bomb => 'Spike',
    KillKind.melee => 'Melee',
    KillKind.fall => 'Fall',
    KillKind.other => 'Other',
  };
}

/// Groups [myIndex]'s kills on enemy players by weapon item, named ability (falling back to `Abilities`),
/// and `Other` (bomb/melee/fall/other), sorted by kills descending. Surrendered rounds are skipped.
List<WeaponKills> weaponKillsOf(MatchDetail detail, int myIndex, Catalog? catalog) {
  if (myIndex < 0 || myIndex >= detail.players.length) return const [];
  final myTeamId = detail.players[myIndex].teamId;
  final myAgent = catalog?.agents[detail.players[myIndex].agentId];

  final weaponCounts = <String, int>{};
  final matchedWeapons = <String, Weapon>{};
  final abilityCounts = <String, int>{};
  var otherKills = 0;

  void countAbility(Kill kill) {
    final name = _abilityName(kill, detail, catalog) ?? 'Abilities';
    abilityCounts[name] = (abilityCounts[name] ?? 0) + 1;
  }

  for (final round in detail.rounds) {
    if (round.end == RoundEnd.surrendered) continue;
    for (final k in round.kills) {
      if (k.killer != myIndex) continue;
      if (detail.players[k.victim].teamId == myTeamId) continue;
      switch (k.kind) {
        case KillKind.weapon:
          final rawItem = _killItem(k, detail.items);
          final weapon = _catalogWeapon(rawItem, catalog);
          if (weapon != null) {
            final key = rawItem!.toLowerCase();
            matchedWeapons[key] = weapon;
            weaponCounts[key] = (weaponCounts[key] ?? 0) + 1;
          } else if (abilitySlotOf(k, detail.items) != null) {
            countAbility(k);
          } else {
            final key = rawItem?.toLowerCase() ?? '';
            weaponCounts[key] = (weaponCounts[key] ?? 0) + 1;
          }
        case KillKind.ability:
          countAbility(k);
        case KillKind.bomb || KillKind.melee || KillKind.fall || KillKind.other:
          otherKills++;
      }
    }
  }

  final rows = <WeaponKills>[
    for (final entry in weaponCounts.entries)
      () {
        final id = entry.key.isEmpty ? null : WeaponId(entry.key);
        final weapon = matchedWeapons[entry.key];
        return WeaponKills(
          kind: WeaponGroupKind.weapon,
          name: weapon?.name ?? 'Unknown weapon',
          kills: entry.value,
          weaponId: id,
          icon: weapon?.icon,
        );
      }(),
    for (final entry in abilityCounts.entries)
      WeaponKills(
        kind: WeaponGroupKind.abilities,
        name: entry.key,
        kills: entry.value,
        icon: myAgent?.icon,
      ),
    if (otherKills > 0)
      WeaponKills(
        kind: WeaponGroupKind.other,
        name: 'Other',
        kills: otherKills,
      ),
  ];

  rows.sort((a, b) {
    final byKills = b.kills.compareTo(a.kills);
    if (byKills != 0) return byKills;
    final byKind = a.kind.index.compareTo(b.kind.index);
    if (byKind != 0) return byKind;
    final byName = a.name.compareTo(b.name);
    if (byName != 0) return byName;
    return (a.weaponId?.value ?? '').compareTo(b.weaponId?.value ?? '');
  });

  return List<WeaponKills>.unmodifiable(rows);
}

PerformanceStats performanceStatsOf(MatchDetail detail, int myIndex, Catalog? catalog) => PerformanceStats(
      duels: duelsOf(detail, myIndex),
      sides: sideSplitOf(detail, myIndex),
      weapons: weaponKillsOf(detail, myIndex, catalog),
    );
