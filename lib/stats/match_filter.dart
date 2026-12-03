import '../catalog/model.dart';
import 'model.dart';

enum OutcomeFilter { all, wins, losses, draws }

/// Outcome filter chips shown for [queue] and [lines].
///
/// Deathmatch omits win/loss/draw chips; other queues include `DRAWS` only when
/// [lines] contains at least one draw or [selected] is already [OutcomeFilter.draws].
List<OutcomeFilter> visibleOutcomeFilters(
  StatsQueue queue,
  List<MatchLine> lines, {
  OutcomeFilter selected = OutcomeFilter.all,
}) {
  if (queue == StatsQueue.deathmatch) return const [];
  final hasDraw = selected == OutcomeFilter.draws || lines.any((l) => l.outcome == MatchOutcome.draw);
  return [
    OutcomeFilter.all,
    OutcomeFilter.wins,
    OutcomeFilter.losses,
    if (hasDraw) OutcomeFilter.draws,
  ];
}

/// In-memory filter for the Career match list.
final class MatchFilter {
  const MatchFilter({
    this.text = '',
    this.outcome = OutcomeFilter.all,
    this.mapId,
    this.agentId,
  });

  final String text;
  final OutcomeFilter outcome;
  final String? mapId;
  final String? agentId;

  bool get isEmpty => text.trim().isEmpty && outcome == OutcomeFilter.all && mapId == null && agentId == null;

  MatchFilter copyWith({
    String? text,
    OutcomeFilter? outcome,
    String? Function()? mapId,
    String? Function()? agentId,
  }) =>
      MatchFilter(
        text: text ?? this.text,
        outcome: outcome ?? this.outcome,
        mapId: mapId == null ? this.mapId : mapId(),
        agentId: agentId == null ? this.agentId : agentId(),
      );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MatchFilter &&
          other.text == text &&
          other.outcome == outcome &&
          other.mapId == mapId &&
          other.agentId == agentId;

  @override
  int get hashCode => Object.hash(text, outcome, mapId, agentId);
}

/// Filters [lines] by [f] while preserving their order.
List<MatchLine> filterMatches(List<MatchLine> lines, MatchFilter f, Catalog catalog) {
  if (f.isEmpty) return List<MatchLine>.of(lines);

  final needle = f.text.trim().toLowerCase();
  Set<String>? matchingMaps;
  Set<String>? matchingAgents;
  if (needle.isNotEmpty) {
    matchingMaps = {
      for (final e in catalog.maps.entries)
        if (e.value.name.toLowerCase().contains(needle)) e.key,
    };
    matchingAgents = {
      for (final e in catalog.agents.entries)
        if (e.value.name.toLowerCase().contains(needle)) e.key,
    };
    if (matchingMaps.isEmpty && matchingAgents.isEmpty) return const [];
  }

  final wantOutcome = switch (f.outcome) {
    OutcomeFilter.all => null,
    OutcomeFilter.wins => MatchOutcome.win,
    OutcomeFilter.losses => MatchOutcome.loss,
    OutcomeFilter.draws => MatchOutcome.draw,
  };

  final result = <MatchLine>[];
  for (final line in lines) {
    if (wantOutcome != null && line.outcome != wantOutcome) continue;
    if (f.mapId != null && line.mapId != f.mapId) continue;
    if (f.agentId != null && line.agentId != f.agentId) continue;
    if (matchingMaps != null && !matchingMaps.contains(line.mapId) && !matchingAgents!.contains(line.agentId)) {
      continue;
    }
    result.add(line);
  }
  return result;
}

/// Distinct map ids present in [lines], sorted by catalog display name.
List<String> mapsIn(List<MatchLine> lines, Catalog catalog) {
  final ids = {for (final l in lines) if (l.mapId.isNotEmpty) l.mapId}.toList();
  ids.sort((a, b) {
    final cmp = _mapName(a, catalog).toLowerCase().compareTo(_mapName(b, catalog).toLowerCase());
    return cmp != 0 ? cmp : a.compareTo(b);
  });
  return ids;
}

/// Distinct agent ids present in [lines], sorted by catalog display name.
List<String> agentsIn(List<MatchLine> lines, Catalog catalog) {
  final ids = {for (final l in lines) if (l.agentId.isNotEmpty) l.agentId}.toList();
  ids.sort((a, b) {
    final cmp = _agentName(a, catalog).toLowerCase().compareTo(_agentName(b, catalog).toLowerCase());
    return cmp != 0 ? cmp : a.compareTo(b);
  });
  return ids;
}

String _mapName(String mapId, Catalog catalog) => catalog.maps[mapId]?.name ?? mapId.split('/').last;

String _agentName(String agentId, Catalog catalog) => catalog.agents[agentId]?.name ?? agentId;
