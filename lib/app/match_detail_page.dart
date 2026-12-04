import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../stats/match_detail.dart';
import '../stats/match_stats.dart';
import '../stats/model.dart';
import '../stats/stats_controller.dart';
import 'flip_card.dart';
import 'images.dart';
import 'labels.dart';
import 'match_performance.dart';
import 'match_rounds.dart';
import 'match_scoreboard.dart';
import 'riot_tab.dart';
import 'theme.dart';
import 'ui.dart';

String _queueLabel(String queueId) =>
    StatsQueue.values.where((q) => q.id == queueId).firstOrNull?.label ?? queueId;

String _mapTitle(String mapId, Catalog? catalog) =>
    (catalog?.maps[mapId]?.name ?? mapId.split('/').last).toUpperCase();

String _dateAndDuration(DateTime start, int? durationMs) {
  final date = weekdayDayMonth(start);
  if (durationMs == null || durationMs <= 0) return date;
  return '$date · ${(durationMs / 60000).round()} min';
}

/// Detail screen for a single match: header, extensible tabs, and scoreboard (or summary fallback).
class MatchDetailPage extends ConsumerStatefulWidget {
  const MatchDetailPage({super.key, required this.matchId, this.line});

  final String matchId;
  final MatchLine? line;

  @override
  ConsumerState<MatchDetailPage> createState() => _MatchDetailPageState();
}

class _MatchDetailPageState extends ConsumerState<MatchDetailPage> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final detailAsync = ref.watch(matchDetailProvider(widget.matchId));
    final catalog = ref.watch(catalogProvider).value;
    final session = ref.watch(authProvider);
    final account = switch (session) {
      SignedIn(:final account) => account,
      Expired(:final account) => account,
      SignedOut() => null,
    };

    final titleMapId = switch (detailAsync.value) {
      DetailLoaded(:final detail) => detail.mapId,
      DetailGone(:final line) => (line ?? widget.line)?.mapId,
      null => widget.line?.mapId,
    };
    final title = titleMapId != null && titleMapId.isNotEmpty ? _mapTitle(titleMapId, catalog) : 'MATCH DETAIL';

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: switch (detailAsync) {
        AsyncLoading() => const Center(child: CircularProgressIndicator(strokeWidth: 3)),
        AsyncError(:final error) => EmptyState(
            icon: Icons.error_outline,
            title: 'FAILED TO LOAD MATCH',
            message: describeError(error),
            action: FilledButton(
              onPressed: () => ref.invalidate(matchDetailProvider(widget.matchId)),
              child: const Text('RETRY'),
            ),
          ),
        AsyncData(:final value) => switch (value) {
            DetailLoaded(:final detail) when detail.isTwoTeam => _buildTwoTeam(context, detail, catalog, account),
            DetailLoaded(:final detail) => _buildNonTwoTeam(context, detail, catalog, account),
            DetailGone(:final line) => _buildGone(context, line ?? widget.line, catalog),
          },
      },
    );
  }

  Widget _buildTwoTeam(BuildContext context, MatchDetail detail, Catalog? catalog, Account? account) {
    final myIndex = account == null ? null : detail.indexOf(account.puuid.value);
    final yourTeamId = myIndex != null ? detail.players[myIndex].teamId : detail.teams.first.teamId;
    final myTeam = detail.teams.firstWhere((t) => t.teamId == yourTeamId, orElse: () => detail.teams.first);
    final enemyTeam = detail.teams.firstWhere((t) => t.teamId != myTeam.teamId, orElse: () => detail.teams.last);
    final outcome = outcomeForTeam(detail, myTeam.teamId);
    final sides = sideScoreOf(detail, myTeam.teamId);

    final tabs = <(String, Widget)>[
      (
        'SCOREBOARD',
        MatchScoreboard(
          detail: detail,
          catalog: catalog,
          myIndex: myIndex,
          myRiotId: account?.riotId,
        ),
      ),
      (
        'ROUNDS',
        MatchRounds(
          detail: detail,
          myIndex: myIndex,
          catalog: catalog,
        ),
      ),
      (
        'PERFORMANCE',
        MatchPerformance(
          detail: detail,
          myIndex: myIndex,
          catalog: catalog,
        ),
      ),
    ];
    final selectedTab = _tabIndex.clamp(0, tabs.length - 1);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _TwoTeamHeader(
          detail: detail,
          myTeam: myTeam,
          enemyTeam: enemyTeam,
          outcome: outcome,
          sides: sides,
          catalog: catalog,
        ),
        if (tabs.length > 1)
          _DetailTabBar(
            labels: [for (final (label, _) in tabs) label],
            selected: selectedTab,
            onSelect: (i) => setState(() => _tabIndex = i),
          ),
        tabs[selectedTab].$2,
      ],
    );
  }

  Widget _buildNonTwoTeam(BuildContext context, MatchDetail detail, Catalog? catalog, Account? account) {
    final myIndex = account == null ? null : detail.indexOf(account.puuid.value);
    final player = myIndex != null
        ? detail.players[myIndex]
        : (detail.players.isNotEmpty ? detail.players.first : null);
    final placement = player == null ? null : placementOf(detail, player.puuid);
    final agent = player == null ? null : catalog?.agents[player.agentId];
    final mapIcon = catalog?.maps[detail.mapId]?.icon;
    final t = Theme.of(context).textTheme;

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _BannerHeader(
          mapIcon: mapIcon,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (placement != null)
                Text(
                  '#${placement.rank} of ${placement.total}',
                  style: TextStyle(
                    fontFamily: display,
                    fontSize: 38,
                    height: 1,
                    letterSpacing: 1.2,
                    color: placement.rank == 1 ? Palette.success : Palette.bone,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(_queueLabel(detail.queueId), style: t.titleSmall?.copyWith(color: Palette.bone)),
                  Text(_dateAndDuration(detail.start, detail.durationMs), style: t.bodySmall),
                ],
              ),
            ],
          ),
        ),
        if (player != null)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: const ShapeDecoration(
                color: Palette.panel,
                shape: CutCornerBorder(cut: 12, side: BorderSide(color: Palette.line)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      _AgentAvatar(icon: agent?.icon),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              account?.riotId ?? agent?.name ?? 'Unknown',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.titleMedium,
                            ),
                            if (account != null && agent != null)
                              Text(agent.name, style: t.bodySmall),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  _StatTileGrid(
                    tiles: [
                      ('K / D / A', '${player.kills} / ${player.deaths} / ${player.assists}'),
                      ('KILLS', '${player.kills}'),
                      ('SCORE', '${player.score}'),
                      ('ADR', '—'),
                      ('HS%', '—'),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildGone(BuildContext context, MatchLine? line, Catalog? catalog) {
    const goneMessage = 'Riot no longer keeps the full details of this match.';
    if (line == null) {
      return const EmptyState(
        icon: Icons.history_toggle_off,
        title: 'MATCH UNAVAILABLE',
        message: goneMessage,
      );
    }

    final isTwoTeam = line.placement == null;
    final mapIcon = catalog?.maps[line.mapId]?.icon;
    final mapName = _mapTitle(line.mapId, catalog);
    final agent = catalog?.agents[line.agentId];
    final lobbyRank = line.lobbyAvgTier == null ? null : catalog?.ranks[line.lobbyAvgTier];
    final acs = line.roundsPlayed == 0 ? 0 : (line.score / line.roundsPlayed).round();
    final totalHits = line.headshots + line.bodyshots + line.legshots;
    final hsText = totalHits == 0 ? '—' : '${((line.headshots / totalHits) * 100).round()}%';
    final t = Theme.of(context).textTheme;

    final (outcomeLabel, outcomeColor, outcomeFg) = switch (line.outcome) {
      MatchOutcome.win => ('VICTORY', Palette.success, Palette.ink),
      MatchOutcome.loss => ('DEFEAT', Palette.red, Colors.white),
      MatchOutcome.draw => ('DRAW', Palette.muted, Palette.ink),
    };

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        _BannerHeader(
          mapIcon: mapIcon,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          if (isTwoTeam) ...[
                            Text(
                              '${line.roundsWon} – ${line.roundsLost}',
                              style: const TextStyle(
                                fontFamily: display,
                                fontSize: 38,
                                height: 1,
                                letterSpacing: 1.2,
                                color: Palette.bone,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Tag(outcomeLabel, color: outcomeColor, foreground: outcomeFg),
                          ] else
                            Text(
                              '#${line.placement}',
                              style: const TextStyle(
                                fontFamily: display,
                                fontSize: 38,
                                height: 1,
                                letterSpacing: 1.2,
                                color: Palette.bone,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (lobbyRank?.icon case final rankIcon?)
                    _LobbyAvg(name: lobbyRank!.name, icon: rankIcon),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(_queueLabel(line.queueId), style: t.titleSmall?.copyWith(color: Palette.bone)),
                  Text(_dateAndDuration(line.start, line.durationMs), style: t.bodySmall),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: const ShapeDecoration(
                  color: Palette.panel,
                  shape: CutCornerBorder(cut: 12, side: BorderSide(color: Palette.line)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        _AgentAvatar(icon: agent?.icon),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(mapName, style: t.titleLarge),
                              if (agent != null) Text(agent.name, style: t.bodySmall),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _StatTileGrid(
                      tiles: [
                        ('K / D / A', '${line.kills} / ${line.deaths} / ${line.assists}'),
                        ('ACS', '$acs'),
                        ('HS%', hsText),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: const ShapeDecoration(
                  color: Palette.panelHigh,
                  shape: CutCornerBorder(cut: 8, side: BorderSide(color: Palette.line)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.info_outline, size: 18, color: Palette.muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        goneMessage,
                        style: t.bodyMedium?.copyWith(color: Palette.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BannerHeader extends StatelessWidget {
  const _BannerHeader({required this.mapIcon, required this.child});

  final String? mapIcon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Palette.panel,
        border: Border(bottom: BorderSide(color: Palette.line)),
      ),
      child: Stack(
        children: [
          if (mapIcon != null)
            Positioned.fill(
              child: Opacity(
                opacity: 0.28,
                child: LayoutBuilder(
                  builder: (_, c) => SkinImage(
                    mapIcon,
                    width: c.maxWidth,
                    height: c.maxHeight,
                    fit: BoxFit.cover,
                  ),
                ),
              ),
            ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Palette.panel.withValues(alpha: 0.72),
                    Palette.ink.withValues(alpha: 0.92),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: child,
          ),
        ],
      ),
    );
  }
}

class _AgentAvatar extends StatelessWidget {
  const _AgentAvatar({required this.icon});

  final String? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 38,
      height: 38,
      clipBehavior: Clip.antiAlias,
      decoration: const ShapeDecoration(
        color: Palette.panelHigh,
        shape: CutCornerBorder(cut: 6, side: BorderSide(color: Palette.line)),
      ),
      child: icon != null
          ? SkinImage(icon, width: 38, height: 38, fit: BoxFit.cover)
          : const Icon(Icons.person, size: 20, color: Palette.muted),
    );
  }
}

class _StatTileGrid extends StatelessWidget {
  const _StatTileGrid({required this.tiles});

  final List<(String label, String value)> tiles;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (_, constraints) {
        const spacing = 8.0;
        final cols = tiles.length <= 3 ? tiles.length : 3;
        final tileWidth = ((constraints.maxWidth - spacing * (cols - 1)) / cols).clamp(80.0, 200.0);
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final (label, value) in tiles)
              Container(
                width: tileWidth,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: const ShapeDecoration(
                  color: Palette.panelHigh,
                  shape: CutCornerBorder(cut: 8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontFamily: body,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.6,
                        color: Palette.muted,
                      ),
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        value,
                        style: const TextStyle(
                          fontFamily: display,
                          fontSize: 20,
                          height: 1.05,
                          color: Palette.bone,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _TwoTeamHeader extends StatelessWidget {
  const _TwoTeamHeader({
    required this.detail,
    required this.myTeam,
    required this.enemyTeam,
    required this.outcome,
    required this.sides,
    required this.catalog,
  });

  final MatchDetail detail;
  final TeamResult myTeam;
  final TeamResult enemyTeam;
  final MatchOutcome outcome;
  final SideScore sides;
  final Catalog? catalog;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final mapIcon = catalog?.maps[detail.mapId]?.icon;
    final lobbyRank = detail.lobbyAvgTier == null ? null : catalog?.ranks[detail.lobbyAvgTier];

    final (outcomeLabel, outcomeColor, outcomeFg) = switch (outcome) {
      MatchOutcome.win => ('VICTORY', Palette.success, Palette.ink),
      MatchOutcome.loss => ('DEFEAT', Palette.red, Colors.white),
      MatchOutcome.draw => ('DRAW', Palette.muted, Palette.ink),
    };

    return _BannerHeader(
      mapIcon: mapIcon,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        '${myTeam.roundsWon} – ${enemyTeam.roundsWon}',
                        style: const TextStyle(
                          fontFamily: display,
                          fontSize: 38,
                          height: 1,
                          letterSpacing: 1.2,
                          color: Palette.bone,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Tag(outcomeLabel, color: outcomeColor, foreground: outcomeFg),
                    ],
                  ),
                ),
              ),
              if (lobbyRank?.icon case final rankIcon?)
                _LobbyAvg(name: lobbyRank!.name, icon: rankIcon),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                _queueLabel(detail.queueId),
                style: t.titleSmall?.copyWith(color: Palette.bone),
              ),
              Text(
                _dateAndDuration(detail.start, detail.durationMs),
                style: t.bodySmall?.copyWith(color: Palette.muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: const ShapeDecoration(
              color: Palette.panelHigh,
              shape: CutCornerBorder(cut: 6, side: BorderSide(color: Palette.line)),
            ),
            child: Text(
              'ATK ${sides.atkWon}–${sides.atkLost} · DEF ${sides.defWon}–${sides.defLost}',
              style: const TextStyle(
                fontFamily: body,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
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

class _DetailTabBar extends StatelessWidget {
  const _DetailTabBar({
    required this.labels,
    required this.selected,
    required this.onSelect,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Palette.panel,
        border: Border(bottom: BorderSide(color: Palette.line)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == selected,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect(i),
                  child: Container(
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: i == selected ? Palette.panelHigh : Palette.panel,
                      border: Border(
                        bottom: BorderSide(
                          color: i == selected ? Palette.red : Colors.transparent,
                          width: 2.5,
                        ),
                      ),
                    ),
                    child: Text(
                      labels[i],
                      style: TextStyle(
                        fontFamily: display,
                        fontSize: 15,
                        letterSpacing: 1.4,
                        color: i == selected ? Palette.bone : Palette.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The lobby's average rank, labelled so it is not read as your own.
class _LobbyAvg extends StatelessWidget {
  const _LobbyAvg({required this.name, required this.icon});
  final String name, icon;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Lobby average: $name',
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SkinImage(icon, width: 30, height: 30),
          const SizedBox(height: 2),
          Text('LOBBY AVG', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Palette.muted, fontSize: 9)),
        ]),
      );
}
