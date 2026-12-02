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
    return const SizedBox.shrink();
  }

  Widget _buildGone(BuildContext context, MatchLine? line, Catalog? catalog) {
    return const SizedBox.shrink();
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
                      Tooltip(
                        message: lobbyRank!.name,
                        child: SkinImage(rankIcon, width: 34, height: 34),
                      ),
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
