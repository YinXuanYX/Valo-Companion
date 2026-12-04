import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import '../stats/match_detail.dart';
import '../stats/match_stats.dart';
import 'images.dart';
import 'theme.dart';

const _partyPalette = [Palette.teal, Palette.night, Palette.amber, Palette.sky];

/// Two-team match scoreboard with per-team sorting, party stripes, rank icons, and MVP tags.
class MatchScoreboard extends StatefulWidget {
  const MatchScoreboard({
    super.key,
    required this.detail,
    required this.catalog,
    this.myIndex,
    this.myRiotId,
  });

  final MatchDetail detail;
  final Catalog? catalog;
  final int? myIndex;
  final String? myRiotId;

  @override
  State<MatchScoreboard> createState() => _MatchScoreboardState();
}

class _MatchScoreboardState extends State<MatchScoreboard> {
  ScoreboardSort _sort = ScoreboardSort.acs;
  late List<PlayerStats> _stats;
  late Map<String, int> _parties;

  @override
  void initState() {
    super.initState();
    _compute();
  }

  @override
  void didUpdateWidget(MatchScoreboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.detail != widget.detail) _compute();
  }

  void _compute() {
    _stats = playerStatsOf(widget.detail);
    _parties = partyColors(widget.detail.players, paletteSize: _partyPalette.length);
  }

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    if (detail.teams.isEmpty) return const SizedBox.shrink();

    final myIndex = widget.myIndex;
    final yourTeamId = myIndex != null && myIndex < detail.players.length
        ? detail.players[myIndex].teamId
        : detail.teams.first.teamId;

    final yourTeam = detail.teams.firstWhere((t) => t.teamId == yourTeamId, orElse: () => detail.teams.first);
    final enemyTeam = detail.teams.firstWhere((t) => t.teamId != yourTeam.teamId, orElse: () => detail.teams.last);

    final yourRows = [for (final s in _stats) if (s.player.teamId == yourTeam.teamId) s]
      ..sort((a, b) => comparePlayerStats(a, b, _sort));
    final enemyRows = [for (final s in _stats) if (s.player.teamId == enemyTeam.teamId) s]
      ..sort((a, b) => comparePlayerStats(a, b, _sort));

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SortBar(
            selected: _sort,
            onSelect: (s) => setState(() => _sort = s),
          ),
          const SizedBox(height: 12),
          _TeamBlock(
            title: 'YOUR TEAM',
            accent: Palette.success,
            roundsWon: yourTeam.roundsWon,
            rows: yourRows,
            sort: _sort,
            detail: detail,
            catalog: widget.catalog,
            parties: _parties,
            myIndex: myIndex,
            myRiotId: widget.myRiotId,
          ),
          const SizedBox(height: 14),
          _TeamBlock(
            title: 'ENEMY TEAM',
            accent: Palette.red,
            roundsWon: enemyTeam.roundsWon,
            rows: enemyRows,
            sort: _sort,
            detail: detail,
            catalog: widget.catalog,
            parties: _parties,
            myIndex: myIndex,
            myRiotId: widget.myRiotId,
          ),
        ],
      ),
    );
  }
}

class _SortBar extends StatelessWidget {
  const _SortBar({required this.selected, required this.onSelect});

  final ScoreboardSort selected;
  final ValueChanged<ScoreboardSort> onSelect;

  static const _options = [
    (ScoreboardSort.acs, 'ACS'),
    (ScoreboardSort.kd, 'K/D'),
    (ScoreboardSort.adr, 'ADR'),
    (ScoreboardSort.hsPct, 'HS%'),
  ];

  @override
  Widget build(BuildContext context) {
    return Row(
      key: const Key('scoreboard-sort'),
      children: [
        Text('SORT', style: Theme.of(context).textTheme.labelSmall),
        const SizedBox(width: 8),
        Expanded(
          child: Align(
            alignment: Alignment.centerRight,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < _options.length; i++) ...[
                    if (i > 0) const SizedBox(width: 5),
                    _SortChip(
                      label: _options[i].$2,
                      selected: selected == _options[i].$1,
                      onTap: () => onSelect(_options[i].$1),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SortChip extends StatelessWidget {
  const _SortChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: ShapeDecoration(
            color: selected ? Palette.red : Palette.panelHigh,
            shape: CutCornerBorder(
              cut: 4,
              side: BorderSide(color: selected ? Palette.red : Palette.line),
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: display,
              fontSize: 12,
              letterSpacing: 0.9,
              color: selected ? Colors.white : Palette.muted,
            ),
          ),
        ),
      ),
    );
  }
}

class _TeamBlock extends StatelessWidget {
  const _TeamBlock({
    required this.title,
    required this.accent,
    required this.roundsWon,
    required this.rows,
    required this.sort,
    required this.detail,
    required this.catalog,
    required this.parties,
    required this.myIndex,
    required this.myRiotId,
  });

  final String title;
  final Color accent;
  final int roundsWon;
  final List<PlayerStats> rows;
  final ScoreboardSort sort;
  final MatchDetail detail;
  final Catalog? catalog;
  final Map<String, int> parties;
  final int? myIndex;
  final String? myRiotId;

  @override
  Widget build(BuildContext context) {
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
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            color: Palette.panelHigh,
            child: Row(
              children: [
                Container(width: 3, height: 16, color: accent),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: const TextStyle(
                    fontFamily: display,
                    fontSize: 16,
                    letterSpacing: 1.2,
                    color: Palette.bone,
                  ),
                ),
                const Spacer(),
                Text(
                  '$roundsWon',
                  style: TextStyle(
                    fontFamily: display,
                    fontSize: 20,
                    height: 1,
                    color: accent,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          _ColumnHeader(sort: sort),
          for (final stats in rows)
            _PlayerRow(
              key: ValueKey('scoreboard-row-${stats.index}'),
              stats: stats,
              sort: sort,
              mvp: detail.mvpOf(stats.index),
              partyColor: switch (parties[stats.player.partyId]) {
                final idx? => _partyPalette[idx % _partyPalette.length],
                null => null,
              },
              catalog: catalog,
              isMe: stats.index == myIndex,
              myRiotId: myRiotId,
            ),
        ],
      ),
    );
  }
}

const _wAcs = 28.0;
const _wKda = 48.0;
const _wAdr = 28.0;
const _wHs = 28.0;
const _wFk = 20.0;
const _colGap = 4.0;

class _ColumnHeader extends StatelessWidget {
  const _ColumnHeader({required this.sort});

  final ScoreboardSort sort;

  Widget _head(String label, double width, {bool active = false}) => SizedBox(
        width: width,
        child: Text(
          label,
          textAlign: TextAlign.right,
          maxLines: 1,
          style: TextStyle(
            fontFamily: body,
            fontSize: 9,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
            color: active ? Palette.bone : Palette.muted,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 5, 8, 5),
      decoration: const BoxDecoration(
        border: Border(
          top: BorderSide(color: Palette.line),
          bottom: BorderSide(color: Palette.line),
        ),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'PLAYER',
              style: TextStyle(
                fontFamily: body,
                fontSize: 9,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.6,
                color: Palette.muted,
              ),
            ),
          ),
          const SizedBox(width: _colGap),
          _head('ACS', _wAcs, active: sort == ScoreboardSort.acs),
          const SizedBox(width: _colGap),
          _head('K/D/A', _wKda, active: sort == ScoreboardSort.kd),
          const SizedBox(width: _colGap),
          _head('ADR', _wAdr, active: sort == ScoreboardSort.adr),
          const SizedBox(width: _colGap),
          _head('HS%', _wHs, active: sort == ScoreboardSort.hsPct),
          const SizedBox(width: _colGap),
          _head('FK', _wFk),
        ],
      ),
    );
  }
}

class _PlayerRow extends StatelessWidget {
  const _PlayerRow({
    super.key,
    required this.stats,
    required this.sort,
    required this.mvp,
    required this.partyColor,
    required this.catalog,
    required this.isMe,
    required this.myRiotId,
  });

  final PlayerStats stats;
  final ScoreboardSort sort;
  final MvpKind mvp;
  final Color? partyColor;
  final Catalog? catalog;
  final bool isMe;
  final String? myRiotId;

  @override
  Widget build(BuildContext context) {
    final p = stats.player;
    final agent = catalog?.agents[p.agentId];
    final agentName = agent?.name ?? 'Unknown';
    final displayName = isMe ? (myRiotId ?? agentName) : agentName;
    final rank = p.tier > 0 ? catalog?.ranks[p.tier] : null;
    final rankIcon = rank?.icon;

    final hasSubRow = rankIcon != null || isMe || mvp != MvpKind.none;
    final hsText = stats.hsPct == null ? '—' : '${stats.hsPct!.round()}%';

    Widget statCell(String text, double width, {bool highlight = false}) => SizedBox(
          width: width,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              text,
              maxLines: 1,
              style: TextStyle(
                fontFamily: body,
                fontSize: 11,
                fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
                color: highlight ? Palette.bone : Palette.bone.withValues(alpha: 0.85),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        );

    return Container(
      decoration: BoxDecoration(
        color: isMe ? Palette.redWash : Colors.transparent,
        border: Border(
          left: BorderSide(color: partyColor ?? Colors.transparent, width: 3),
          bottom: const BorderSide(color: Palette.line, width: 0.5),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(5, 6, 8, 6),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            clipBehavior: Clip.antiAlias,
            decoration: const ShapeDecoration(
              color: Palette.panelHigh,
              shape: CutCornerBorder(cut: 4, side: BorderSide(color: Palette.line)),
            ),
            child: agent?.icon != null
                ? SkinImage(agent!.icon, width: 26, height: 26, fit: BoxFit.cover)
                : const Icon(Icons.person, size: 15, color: Palette.muted),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: body,
                    fontSize: 12,
                    fontWeight: isMe ? FontWeight.w700 : FontWeight.w600,
                    color: Palette.bone,
                    height: 1.15,
                  ),
                ),
                if (hasSubRow) ...[
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (rankIcon != null) ...[
                          Tooltip(
                            message: rank!.name,
                            child: SkinImage(rankIcon, width: 15, height: 15),
                          ),
                          const SizedBox(width: 4),
                        ],
                        if (isMe) ...[
                          const _MiniTag('YOU', color: Palette.red, foreground: Colors.white),
                          const SizedBox(width: 4),
                        ],
                        if (mvp == MvpKind.match)
                          const _MiniTag('MATCH MVP', color: Palette.night, foreground: Colors.white)
                        else if (mvp == MvpKind.team)
                          const _MiniTag('TEAM MVP', color: Palette.teal, foreground: Palette.ink),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: _colGap),
          statCell('${stats.acs.round()}', _wAcs, highlight: sort == ScoreboardSort.acs),
          const SizedBox(width: _colGap),
          statCell('${stats.kills}/${stats.deaths}/${stats.assists}', _wKda, highlight: sort == ScoreboardSort.kd),
          const SizedBox(width: _colGap),
          statCell('${stats.adr.round()}', _wAdr, highlight: sort == ScoreboardSort.adr),
          const SizedBox(width: _colGap),
          statCell(hsText, _wHs, highlight: sort == ScoreboardSort.hsPct),
          const SizedBox(width: _colGap),
          statCell('${stats.firstKills}', _wFk),
        ],
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag(this.label, {required this.color, required this.foreground});

  final String label;
  final Color color;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: ShapeDecoration(color: color, shape: const CutCornerBorder(cut: 3)),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: body,
          fontSize: 8.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.4,
          color: foreground,
          height: 1.1,
        ),
      ),
    );
  }
}
