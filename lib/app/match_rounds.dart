import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import '../stats/match_detail.dart';
import '../stats/performance_stats.dart';
import '../stats/round_stats.dart';
import 'images.dart';
import 'theme.dart';
import 'ui.dart';

String _phaseLabel(RoundPhase phase) => switch (phase) {
      RoundPhase.firstHalf => '1ST HALF',
      RoundPhase.secondHalf => '2ND HALF',
      RoundPhase.overtime => 'OT',
      RoundPhase.surrendered => 'SURRENDER',
    };

String _roundEndLabel(RoundEnd end) => switch (end) {
      RoundEnd.elimination => 'Elimination',
      RoundEnd.detonate => 'Spike detonated',
      RoundEnd.defuse => 'Spike defused',
      RoundEnd.timer => 'Time expired',
      RoundEnd.surrendered => 'Surrendered',
      RoundEnd.other => 'Round ended',
    };

String _roundEndLegendLabel(RoundEnd end) => switch (end) {
      RoundEnd.timer => 'Time ran out',
      _ => _roundEndLabel(end),
    };

IconData _roundEndIcon(RoundEnd end) => switch (end) {
      RoundEnd.elimination => Icons.gps_fixed,
      RoundEnd.detonate => Icons.local_fire_department,
      RoundEnd.defuse => Icons.content_cut,
      RoundEnd.timer => Icons.timer_outlined,
      RoundEnd.surrendered => Icons.flag_outlined,
      RoundEnd.other => Icons.circle_outlined,
    };

String _buyTypeLabel(BuyType buyType) => switch (buyType) {
      BuyType.pistol => 'PISTOL',
      BuyType.eco => 'ECO',
      BuyType.halfBuy => 'HALF BUY',
      BuyType.fullBuy => 'FULL BUY',
    };

Color _buyTypeColor(BuyType buyType) => switch (buyType) {
      BuyType.pistol => Palette.sky,
      BuyType.eco => Palette.muted,
      BuyType.halfBuy => Palette.amber,
      BuyType.fullBuy => Palette.success,
    };

/// Match rounds tab: phase-grouped round strip and a per-round kill feed, spike events, and economy panel.
class MatchRounds extends StatefulWidget {
  const MatchRounds({
    super.key,
    required this.detail,
    this.myIndex,
    this.catalog,
  });

  final MatchDetail detail;
  final int? myIndex;
  final Catalog? catalog;

  @override
  State<MatchRounds> createState() => _MatchRoundsState();
}

class _MatchRoundsState extends State<MatchRounds> {
  late List<RoundSummary> _summaries;
  late List<RoundPhaseGroup> _groups;
  late final ValueNotifier<int> _selected = ValueNotifier<int>(0);

  @override
  void initState() {
    super.initState();
    _compute();
  }

  @override
  void didUpdateWidget(MatchRounds oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.detail != widget.detail || oldWidget.myIndex != widget.myIndex) {
      _compute();
      if (_summaries.isEmpty) {
        _selected.value = 0;
      } else if (_selected.value >= _summaries.length) {
        _selected.value = 0;
      }
    }
  }

  @override
  void dispose() {
    _selected.dispose();
    super.dispose();
  }

  void _compute() {
    _summaries = roundSummariesOf(widget.detail, myIndex: widget.myIndex);
    _groups = groupRoundsByPhase(_summaries);
  }

  @override
  Widget build(BuildContext context) {
    if (_summaries.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _RoundStrip(
            groups: _groups,
            selected: _selected,
          ),
          const SizedBox(height: 8),
          _RoundStripLegend(summaries: _summaries),
          const SizedBox(height: 12),
          ValueListenableBuilder<int>(
            valueListenable: _selected,
            builder: (context, index, _) => _RoundPanel(
              summary: _summaries[index.clamp(0, _summaries.length - 1)],
              detail: widget.detail,
              myIndex: widget.myIndex,
              catalog: widget.catalog,
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundStrip extends StatelessWidget {
  const _RoundStrip({required this.groups, required this.selected});

  final List<RoundPhaseGroup> groups;
  final ValueNotifier<int> selected;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 10, side: BorderSide(color: Palette.line)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
        child: ValueListenableBuilder<int>(
          valueListenable: selected,
          builder: (context, selectedIndex, _) => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var g = 0; g < groups.length; g++) ...[
                if (g > 0)
                  Container(
                    width: 1,
                    height: 46,
                    margin: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                    color: Palette.line,
                  ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _phaseLabel(groups[g].phase),
                      style: const TextStyle(
                        fontFamily: body,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                        color: Palette.muted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var r = 0; r < groups[g].rounds.length; r++) ...[
                          if (r > 0) const SizedBox(width: 4),
                          _RoundTile(
                            summary: groups[g].rounds[r],
                            selected: groups[g].rounds[r].index == selectedIndex,
                            onTap: () => selected.value = groups[g].rounds[r].index,
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RoundStripLegend extends StatelessWidget {
  const _RoundStripLegend({required this.summaries});

  final List<RoundSummary> summaries;

  static const _textStyle = TextStyle(
    fontFamily: body,
    fontSize: 11,
    fontWeight: FontWeight.w500,
    color: Palette.muted,
  );

  @override
  Widget build(BuildContext context) {
    final presentEnds = {for (final s in summaries) s.end};
    final hasHighlight = summaries.any((s) => s.hasHighlight);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Wrap(
        key: const Key('round-strip-legend'),
        spacing: 12,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final end in RoundEnd.values)
            if (presentEnds.contains(end))
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(_roundEndIcon(end), size: 12, color: Palette.muted),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(_roundEndLegendLabel(end), style: _textStyle),
                  ),
                ],
              ),
          if (hasHighlight)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 5,
                  height: 5,
                  decoration: const BoxDecoration(
                    color: Palette.amber,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
                const Flexible(
                  child: Text('Your first kill or 3+ kills', style: _textStyle),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _RoundTile extends StatelessWidget {
  const _RoundTile({
    required this.summary,
    required this.selected,
    required this.onTap,
  });

  final RoundSummary summary;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fill = summary.won ? Palette.success : Palette.red;
    final fg = summary.won ? Palette.ink : Colors.white;
    final highlightLabel = switch ((summary.firstBloodByMe, summary.multiKill)) {
      (true, true) => 'Your first kill and 3+ kills',
      (true, false) => 'Your first kill',
      (false, true) => '3+ kills',
      (false, false) => null,
    };
    final semanticsLabel = highlightLabel == null
        ? 'Round ${summary.displayNumber}'
        : 'Round ${summary.displayNumber}, $highlightLabel';

    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: semanticsLabel,
      child: GestureDetector(
        key: ValueKey('round-tile-${summary.index}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(2),
              decoration: ShapeDecoration(
                shape: CutCornerBorder(
                  cut: 5,
                  side: BorderSide(
                    color: selected ? Palette.bone : Colors.transparent,
                    width: 1.5,
                  ),
                ),
              ),
              child: Container(
                width: 30,
                height: 32,
                decoration: ShapeDecoration(
                  color: fill,
                  shape: const CutCornerBorder(cut: 4),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '${summary.displayNumber}',
                      style: TextStyle(
                        fontFamily: display,
                        fontSize: 12,
                        height: 1,
                        color: fg,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 1),
                    Icon(_roundEndIcon(summary.end), size: 12, color: fg),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              height: 5,
              child: summary.hasHighlight
                  ? Container(
                      key: ValueKey('round-dot-${summary.index}'),
                      width: 5,
                      height: 5,
                      decoration: const BoxDecoration(
                        color: Palette.amber,
                        shape: BoxShape.circle,
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundPanel extends StatelessWidget {
  const _RoundPanel({
    required this.summary,
    required this.detail,
    required this.myIndex,
    required this.catalog,
  });

  final RoundSummary summary;
  final MatchDetail detail;
  final int? myIndex;
  final Catalog? catalog;

  String _playerName(int index) {
    if (index == myIndex) return 'You';
    if (index < 0 || index >= detail.players.length) return 'Unknown';
    return catalog?.agents[detail.players[index].agentId]?.name ?? 'Unknown';
  }

  /// Mirror picks are allowed across teams, so names carry their team: teal for yours, red for the enemy.
  Color _teamColor(int index) {
    final me = myIndex;
    if (me == null || me < 0 || me >= detail.players.length || index == me || index < 0 || index >= detail.players.length) {
      return Palette.bone;
    }
    return detail.players[index].teamId == detail.players[me].teamId ? Palette.teal : Palette.red;
  }

  /// For one-line texts that cannot colour a name: 'Clove (enemy)'.
  String _objectiveName(int index) {
    final me = myIndex;
    final name = _playerName(index);
    if (me == null || me < 0 || me >= detail.players.length || index == me || index < 0 || index >= detail.players.length) {
      return name;
    }
    return detail.players[index].teamId == detail.players[me].teamId ? '$name (ally)' : '$name (enemy)';
  }

  String? _playerIcon(int index) {
    if (index < 0 || index >= detail.players.length) return null;
    return catalog?.agents[detail.players[index].agentId]?.icon;
  }

  List<_FeedEvent> _buildEvents(Round round) {
    final events = <_FeedEvent>[
      for (var i = 0; i < round.kills.length; i++) _KillEvent(i, round.kills[i]),
      if (round.plant case final plant?)
        _ObjectiveEvent(
          ms: plant.ms,
          order: 1,
          keyValue: 'plant-row',
          icon: Icons.local_fire_department,
          color: Palette.red,
          text: plant.site.isNotEmpty
              ? 'Spike planted on ${plant.site} at ${formatRoundTime(plant.ms)} by ${_objectiveName(plant.player)}'
              : 'Spike planted at ${formatRoundTime(plant.ms)} by ${_objectiveName(plant.player)}',
        ),
      if (round.defuse case final defuse?)
        _ObjectiveEvent(
          ms: defuse.ms,
          order: 2,
          keyValue: 'defuse-row',
          icon: Icons.content_cut,
          color: Palette.success,
          text: 'Defused at ${formatRoundTime(defuse.ms)} by ${_objectiveName(defuse.player)}',
        ),
    ];
    events.sort((a, b) {
      final byTime = a.ms.compareTo(b.ms);
      if (byTime != 0) return byTime;
      final byOrder = a.order.compareTo(b.order);
      if (byOrder != 0) return byOrder;
      return switch ((a, b)) {
        (_KillEvent ka, _KillEvent kb) => ka.index.compareTo(kb.index),
        _ => 0,
      };
    });
    return events;
  }

  @override
  Widget build(BuildContext context) {
    final round = summary.round;
    final outcomeWord = summary.won ? 'WON' : 'LOST';
    final accent = summary.won ? Palette.success : Palette.red;
    final headerText = 'ROUND ${summary.displayNumber} · $outcomeWord · ${_roundEndLabel(summary.end)}';
    final events = _buildEvents(round);

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 10, side: BorderSide(color: Palette.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            color: Palette.panelHigh,
            child: Row(
              children: [
                Container(width: 3, height: 16, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    headerText,
                    key: const Key('round-panel-header'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: display,
                      fontSize: 16,
                      letterSpacing: 1.0,
                      color: Palette.bone,
                    ),
                  ),
                ),
                Icon(_roundEndIcon(summary.end), size: 16, color: accent),
              ],
            ),
          ),
          const Divider(height: 1),
          if (events.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
              child: Text(
                summary.end == RoundEnd.surrendered ? 'Round surrendered' : 'No kills this round',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            )
          else
            for (final event in events)
              switch (event) {
                _KillEvent(:final index, :final kill) => _KillRow(
                    key: ValueKey('kill-row-$index'),
                    time: formatRoundTime(kill.ms),
                    killerName: _playerName(kill.killer),
                    killerIcon: _playerIcon(kill.killer),
                    killerColor: _teamColor(kill.killer),
                    weapon: killLabel(kill, detail, catalog),
                    victimName: _playerName(kill.victim),
                    victimIcon: _playerIcon(kill.victim),
                    victimColor: _teamColor(kill.victim),
                    killedByMe: myIndex != null && kill.killer == myIndex && kill.victim != myIndex,
                    diedAsMe: myIndex != null && kill.victim == myIndex,
                  ),
                _ObjectiveEvent(:final keyValue, :final icon, :final color, :final text) => _ObjectiveLine(
                    key: ValueKey(keyValue),
                    icon: icon,
                    color: color,
                    text: text,
                  ),
              },
          const Divider(height: 1),
          _EconomySection(
            yourEconomy: summary.yourEconomy,
            enemyEconomy: summary.enemyEconomy,
          ),
        ],
      ),
    );
  }
}

sealed class _FeedEvent {
  const _FeedEvent(this.ms, this.order);
  final int ms;
  final int order;
}

final class _KillEvent extends _FeedEvent {
  _KillEvent(this.index, this.kill) : super(kill.ms, 0);
  final int index;
  final Kill kill;
}

final class _ObjectiveEvent extends _FeedEvent {
  const _ObjectiveEvent({
    required int ms,
    required int order,
    required this.keyValue,
    required this.icon,
    required this.color,
    required this.text,
  }) : super(ms, order);
  final String keyValue;
  final IconData icon;
  final Color color;
  final String text;
}

class _KillRow extends StatelessWidget {
  const _KillRow({
    super.key,
    required this.time,
    required this.killerName,
    required this.killerColor,
    required this.killerIcon,
    required this.weapon,
    required this.victimName,
    required this.victimColor,
    required this.victimIcon,
    required this.killedByMe,
    required this.diedAsMe,
  });

  final String time;
  final String killerName;
  final Color killerColor;
  final String? killerIcon;
  final String weapon;
  final String victimName;
  final Color victimColor;
  final String? victimIcon;
  final bool killedByMe;
  final bool diedAsMe;

  @override
  Widget build(BuildContext context) {
    final tint = diedAsMe
        ? Palette.redWash
        : killedByMe
            ? Palette.success.withValues(alpha: 0.16)
            : Colors.transparent;
    final edge = diedAsMe
        ? Palette.red
        : killedByMe
            ? Palette.success
            : Colors.transparent;

    return Container(
      decoration: BoxDecoration(
        color: tint,
        border: Border(
          left: BorderSide(color: edge, width: 3),
          bottom: const BorderSide(color: Palette.line, width: 0.5),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(6, 6, 8, 6),
      child: Row(
        children: [
          SizedBox(
            width: 30,
            child: Text(
              time,
              maxLines: 1,
              style: const TextStyle(
                fontFamily: body,
                fontSize: 11,
                fontWeight: FontWeight.w500,
                color: Palette.muted,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            flex: 5,
            child: _AgentNameCell(
              name: killerName,
              color: killerColor,
              icon: killerIcon,
              bold: killedByMe,
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            flex: 4,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: const ShapeDecoration(
                  color: Palette.panelHigh,
                  shape: CutCornerBorder(cut: 3, side: BorderSide(color: Palette.line)),
                ),
                child: Text(
                  weapon,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: body,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: Palette.bone,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 4),
          Expanded(
            flex: 5,
            child: _AgentNameCell(
              name: victimName,
              color: victimColor,
              icon: victimIcon,
              bold: diedAsMe,
            ),
          ),
        ],
      ),
    );
  }
}

class _AgentNameCell extends StatelessWidget {
  const _AgentNameCell({required this.name, required this.color, required this.icon, required this.bold});

  final String name;
  final Color color;
  final String? icon;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 18,
          height: 18,
          clipBehavior: Clip.antiAlias,
          decoration: const ShapeDecoration(
            color: Palette.panelHigh,
            shape: CutCornerBorder(cut: 3, side: BorderSide(color: Palette.line)),
          ),
          child: icon != null
              ? SkinImage(icon, width: 18, height: 18, fit: BoxFit.cover)
              : const Icon(Icons.person, size: 12, color: Palette.muted),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontFamily: body,
              fontSize: 11.5,
              fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

class _ObjectiveLine extends StatelessWidget {
  const _ObjectiveLine({super.key, required this.icon, required this.color, required this.text});

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        border: Border(
          left: BorderSide(color: color, width: 3),
          bottom: const BorderSide(color: Palette.line, width: 0.5),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(6, 7, 10, 7),
      child: Row(
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                fontFamily: body,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Palette.bone,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EconomySection extends StatelessWidget {
  const _EconomySection({required this.yourEconomy, required this.enemyEconomy});

  final TeamEconomy yourEconomy;
  final TeamEconomy enemyEconomy;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 5),
          color: Palette.panelHigh,
          child: const Row(
            children: [
              Expanded(
                child: Text(
                  'ECONOMY',
                  style: TextStyle(
                    fontFamily: body,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: Palette.muted,
                  ),
                ),
              ),
              SizedBox(
                width: 64,
                child: Text(
                  'BUY',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: body,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: Palette.muted,
                  ),
                ),
              ),
              SizedBox(width: 6),
              SizedBox(
                width: 58,
                child: Text(
                  'LOADOUT',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFamily: body,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: Palette.muted,
                  ),
                ),
              ),
              SizedBox(width: 6),
              SizedBox(
                width: 54,
                child: Text(
                  'SPENT',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFamily: body,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: Palette.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
        _EconomyRow(
          key: const Key('economy-your'),
          label: 'YOUR TEAM',
          accent: Palette.success,
          economy: yourEconomy,
        ),
        _EconomyRow(
          key: const Key('economy-enemy'),
          label: 'ENEMY TEAM',
          accent: Palette.red,
          economy: enemyEconomy,
        ),
      ],
    );
  }
}

class _EconomyRow extends StatelessWidget {
  const _EconomyRow({
    super.key,
    required this.label,
    required this.accent,
    required this.economy,
  });

  final String label;
  final Color accent;
  final TeamEconomy economy;

  @override
  Widget build(BuildContext context) {
    final buyColor = _buyTypeColor(economy.buyType);
    return Container(
      decoration: BoxDecoration(
        border: Border(
          left: BorderSide(color: accent, width: 3),
          top: const BorderSide(color: Palette.line, width: 0.5),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(7, 7, 10, 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: body,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.4,
                color: Palette.bone,
              ),
            ),
          ),
          SizedBox(
            width: 64,
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                decoration: ShapeDecoration(
                  color: buyColor.withValues(alpha: 0.16),
                  shape: CutCornerBorder(cut: 3, side: BorderSide(color: buyColor.withValues(alpha: 0.6))),
                ),
                child: Text(
                  _buyTypeLabel(economy.buyType),
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: body,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                    color: buyColor,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 58,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                grouped(economy.loadout),
                style: const TextStyle(
                  fontFamily: body,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: Palette.bone,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 54,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                grouped(economy.spent),
                style: const TextStyle(
                  fontFamily: body,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: Palette.muted,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
