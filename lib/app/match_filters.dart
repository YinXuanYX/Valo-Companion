import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import '../stats/match_filter.dart';
import '../stats/model.dart';
import 'images.dart';
import 'theme.dart';

class CareerFilterNotifier extends Notifier<MatchFilter> {
  @override
  MatchFilter build() => const MatchFilter();

  void setText(String text) {
    if (state.text != text) state = state.copyWith(text: text);
  }

  void setOutcome(OutcomeFilter outcome) {
    if (state.outcome != outcome) state = state.copyWith(outcome: outcome);
  }

  void toggleMap(String mapId) {
    state = state.copyWith(mapId: () => state.mapId == mapId ? null : mapId);
  }

  void toggleAgent(String agentId) {
    state = state.copyWith(agentId: () => state.agentId == agentId ? null : agentId);
  }

  /// Keeps text while dropping map, agent, and outcome filters hidden for [lines] and [queue].
  void retainAvailable(List<MatchLine> lines, {StatsQueue? queue}) {
    final mapId = state.mapId;
    final agentId = state.agentId;
    final dropOutcome = queue != null &&
        state.outcome != OutcomeFilter.all &&
        !visibleOutcomeFilters(queue, lines, selected: state.outcome).contains(state.outcome);
    final keepMap = mapId != null && lines.any((l) => l.mapId == mapId);
    final keepAgent = agentId != null && lines.any((l) => l.agentId == agentId);
    if (!dropOutcome && keepMap == (mapId != null) && keepAgent == (agentId != null)) return;
    state = state.copyWith(
      outcome: dropOutcome ? OutcomeFilter.all : null,
      mapId: () => keepMap ? mapId : null,
      agentId: () => keepAgent ? agentId : null,
    );
  }

  void clear() {
    if (state != const MatchFilter()) state = const MatchFilter();
  }
}

final careerFilterProvider = NotifierProvider<CareerFilterNotifier, MatchFilter>(CareerFilterNotifier.new);

/// Search box and outcome/map/agent filter chips shown above the Career match list.
class MatchFilterBar extends ConsumerStatefulWidget {
  const MatchFilterBar({
    super.key,
    required this.lines,
    required this.catalog,
    required this.queue,
  });

  final List<MatchLine> lines;
  final Catalog catalog;
  final StatsQueue queue;

  @override
  ConsumerState<MatchFilterBar> createState() => _MatchFilterBarState();
}

class _MatchFilterBarState extends ConsumerState<MatchFilterBar> {
  late final TextEditingController _search;

  @override
  void initState() {
    super.initState();
    _search = TextEditingController(text: ref.read(careerFilterProvider).text);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(careerFilterProvider);
    final notifier = ref.read(careerFilterProvider.notifier);

    ref.listen(careerFilterProvider.select((f) => f.text), (_, next) {
      if (_search.text != next) {
        _search.value = TextEditingValue(
          text: next,
          selection: TextSelection.collapsed(offset: next.length),
        );
      }
    });

    final outcomes = visibleOutcomeFilters(widget.queue, widget.lines, selected: filter.outcome);
    if (filter.outcome != OutcomeFilter.all && !outcomes.contains(filter.outcome)) {
      Future.microtask(() {
        if (mounted) notifier.setOutcome(OutcomeFilter.all);
      });
    }
    final maps = mapsIn(widget.lines, widget.catalog);
    final agents = agentsIn(widget.lines, widget.catalog);
    final showMapAgentRow = maps.length > 1 || agents.length > 1;

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                hintText: 'Search map or agent',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                suffixIcon: filter.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _search.clear();
                          notifier.setText('');
                        },
                      ),
              ),
              onChanged: notifier.setText,
            ),
          ),
          if (outcomes.isNotEmpty) ...[
            const SizedBox(height: 8),
            _chipRow([
              for (final value in outcomes)
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(_outcomeLabels[value]!),
                  selected: filter.outcome == value,
                  onSelected: (_) => notifier.setOutcome(value),
                ),
            ]),
          ],
          if (showMapAgentRow) ...[
            SizedBox(height: outcomes.isNotEmpty ? 4 : 8),
            _chipRow([
              for (final mapId in maps)
                ChoiceChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(widget.catalog.maps[mapId]?.name ?? mapId.split('/').last),
                  selected: filter.mapId == mapId,
                  onSelected: (_) => notifier.toggleMap(mapId),
                ),
              if (maps.isNotEmpty && agents.isNotEmpty)
                Container(
                  width: 1,
                  height: 18,
                  margin: const EdgeInsets.only(right: 6),
                  color: Palette.line,
                ),
              for (final agentId in agents)
                () {
                  final agent = widget.catalog.agents[agentId];
                  return ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    avatar: agent?.icon != null
                        ? SkinImage(agent!.icon, width: 18, height: 18, fit: BoxFit.cover)
                        : const Icon(Icons.person, size: 16, color: Palette.muted),
                    label: Text(agent?.name ?? agentId),
                    selected: filter.agentId == agentId,
                    onSelected: (_) => notifier.toggleAgent(agentId),
                  );
                }(),
            ]),
          ],
        ],
      ),
    );
  }

  static const _outcomeLabels = {
    OutcomeFilter.all: 'ALL',
    OutcomeFilter.wins: 'WINS',
    OutcomeFilter.losses: 'LOSSES',
    OutcomeFilter.draws: 'DRAWS',
  };

  static Widget _chipRow(List<Widget> children) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            for (var i = 0; i < children.length; i++)
              Padding(
                padding: EdgeInsets.only(right: i == children.length - 1 ? 0 : 6),
                child: children[i],
              ),
          ],
        ),
      );
}
