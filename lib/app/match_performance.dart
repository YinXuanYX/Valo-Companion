import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import '../stats/match_detail.dart';
import '../stats/performance_stats.dart';
import 'images.dart';
import 'theme.dart';

/// Signed-in player's performance tab: 1v5 head-to-head duels, ATK vs DEF split, and kills by weapon.
class MatchPerformance extends StatelessWidget {
  const MatchPerformance({
    super.key,
    required this.detail,
    required this.myIndex,
    required this.catalog,
  });

  final MatchDetail detail;
  final int? myIndex;
  final Catalog? catalog;

  @override
  Widget build(BuildContext context) {
    final idx = myIndex;
    if (idx == null || idx < 0 || idx >= detail.players.length) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(
          child: Text(
            'Performance stats are unavailable for this match.',
            style: TextStyle(fontFamily: body, fontSize: 13, color: Palette.muted),
          ),
        ),
      );
    }

    final stats = performanceStatsOf(detail, idx, catalog);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _DuelSection(duels: stats.duels, catalog: catalog),
          const SizedBox(height: 14),
          _SideSplitSection(sides: stats.sides),
          const SizedBox(height: 14),
          _WeaponSection(weapons: stats.weapons),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    super.key,
    required this.title,
    required this.accent,
    this.trailing,
    required this.children,
  });

  final String title;
  final Color accent;
  final String? trailing;
  final List<Widget> children;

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
            decoration: const BoxDecoration(
              color: Palette.panelHigh,
              border: Border(bottom: BorderSide(color: Palette.line)),
            ),
            child: Row(
              children: [
                Container(width: 3, height: 16, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: display,
                      fontSize: 16,
                      letterSpacing: 1.2,
                      color: Palette.bone,
                    ),
                  ),
                ),
                if (trailing != null)
                  Text(
                    trailing!,
                    style: const TextStyle(
                      fontFamily: body,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                      color: Palette.muted,
                    ),
                  ),
              ],
            ),
          ),
          ...children,
        ],
      ),
    );
  }
}

class _DuelSection extends StatelessWidget {
  const _DuelSection({required this.duels, required this.catalog});

  final List<DuelRecord> duels;
  final Catalog? catalog;

  @override
  Widget build(BuildContext context) {
    return _SectionCard(
      key: const Key('performance-duels'),
      title: 'HEAD TO HEAD',
      accent: Palette.red,
      trailing: 'K – D',
      children: [
        if (duels.isEmpty)
          const _EmptyRow('No enemy players recorded.')
        else
          for (var i = 0; i < duels.length; i++)
            _DuelRow(
              key: ValueKey('duel-row-${duels[i].enemyIndex}'),
              duel: duels[i],
              agent: catalog?.agents[duels[i].enemy.agentId],
              isLast: i == duels.length - 1,
            ),
      ],
    );
  }
}

class _DuelRow extends StatelessWidget {
  const _DuelRow({
    super.key,
    required this.duel,
    required this.agent,
    required this.isLast,
  });

  final DuelRecord duel;
  final Agent? agent;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final scoreColor = duel.kills > duel.deaths
        ? Palette.success
        : duel.kills < duel.deaths
            ? Palette.red
            : (duel.kills == 0 ? Palette.muted : Palette.bone);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        border: isLast ? null : const Border(bottom: BorderSide(color: Palette.line, width: 0.5)),
      ),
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
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              agent?.name ?? 'Unknown',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: body,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Palette.bone,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 48,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(
                '${duel.kills} – ${duel.deaths}',
                maxLines: 1,
                style: TextStyle(
                  fontFamily: body,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: scoreColor,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          _DuelBar(kills: duel.kills, deaths: duel.deaths),
        ],
      ),
    );
  }
}

class _DuelBar extends StatelessWidget {
  const _DuelBar({required this.kills, required this.deaths});

  final int kills;
  final int deaths;

  @override
  Widget build(BuildContext context) {
    final total = kills + deaths;
    return SizedBox(
      width: 72,
      height: 6,
      child: total == 0
          ? const ColoredBox(color: Palette.line)
          : Row(
              children: [
                if (kills > 0)
                  Expanded(
                    flex: kills,
                    child: const ColoredBox(color: Palette.success, child: SizedBox.expand()),
                  ),
                if (kills > 0 && deaths > 0) const SizedBox(width: 1.5),
                if (deaths > 0)
                  Expanded(
                    flex: deaths,
                    child: const ColoredBox(color: Palette.red, child: SizedBox.expand()),
                  ),
              ],
            ),
    );
  }
}

class _SideSplitSection extends StatelessWidget {
  const _SideSplitSection({required this.sides});

  final SideSplit sides;

  static const _colWidth = 76.0;

  static String _roundsWon(SidePerformance s) => s.rounds == 0 ? '—' : '${s.roundsWon} / ${s.rounds}';
  static String _winPct(SidePerformance s) => s.winPct == null ? '—' : '${s.winPct!.round()}%';
  static String _kd(SidePerformance s) => s.rounds == 0 ? '—' : s.kd.toStringAsFixed(2);
  static String _acs(SidePerformance s) => s.rounds == 0 ? '—' : '${s.acs.round()}';
  static String _adr(SidePerformance s) => s.rounds == 0 ? '—' : '${s.adr.round()}';
  static String _hsPct(SidePerformance s) => s.hsPct == null ? '—' : '${s.hsPct!.round()}%';
  static String _fkFd(SidePerformance s) => s.rounds == 0 ? '—' : '${s.firstKills} / ${s.firstDeaths}';

  @override
  Widget build(BuildContext context) {
    final atk = sides.attack;
    final def = sides.defence;
    final rows = <(String, String, String)>[
      ('Rounds won', _roundsWon(atk), _roundsWon(def)),
      ('Win %', _winPct(atk), _winPct(def)),
      ('K/D', _kd(atk), _kd(def)),
      ('ACS', _acs(atk), _acs(def)),
      ('ADR', _adr(atk), _adr(def)),
      ('HS%', _hsPct(atk), _hsPct(def)),
      ('FK / FD', _fkFd(atk), _fkFd(def)),
    ];

    return _SectionCard(
      key: const Key('performance-sides'),
      title: 'ATTACK VS DEFENCE',
      accent: Palette.teal,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: Palette.line)),
          ),
          child: const Row(
            children: [
              Expanded(
                child: Text(
                  'STAT',
                  style: TextStyle(
                    fontFamily: body,
                    fontSize: 9.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: Palette.muted,
                  ),
                ),
              ),
              SizedBox(
                width: _colWidth,
                child: Text(
                  'ATK',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFamily: body,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: Palette.red,
                  ),
                ),
              ),
              SizedBox(width: 8),
              SizedBox(
                width: _colWidth,
                child: Text(
                  'DEF',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontFamily: body,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: Palette.teal,
                  ),
                ),
              ),
            ],
          ),
        ),
        for (var i = 0; i < rows.length; i++)
          _SideRow(
            label: rows[i].$1,
            atk: rows[i].$2,
            def: rows[i].$3,
            colWidth: _colWidth,
            isLast: i == rows.length - 1,
          ),
      ],
    );
  }
}

class _SideRow extends StatelessWidget {
  const _SideRow({
    required this.label,
    required this.atk,
    required this.def,
    required this.colWidth,
    required this.isLast,
  });

  final String label;
  final String atk;
  final String def;
  final double colWidth;
  final bool isLast;

  Widget _cell(String text) => SizedBox(
        width: colWidth,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerRight,
          child: Text(
            text,
            maxLines: 1,
            style: TextStyle(
              fontFamily: body,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: text == '—' ? Palette.muted : Palette.bone,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        border: isLast ? null : const Border(bottom: BorderSide(color: Palette.line, width: 0.5)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: body,
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: Palette.muted,
              ),
            ),
          ),
          _cell(atk),
          const SizedBox(width: 8),
          _cell(def),
        ],
      ),
    );
  }
}

class _WeaponSection extends StatelessWidget {
  const _WeaponSection({required this.weapons});

  final List<WeaponKills> weapons;

  @override
  Widget build(BuildContext context) {
    final maxKills = weapons.isEmpty ? 1 : weapons.first.kills.clamp(1, 999);
    return _SectionCard(
      key: const Key('performance-weapons'),
      title: 'KILLS BY WEAPON',
      accent: Palette.red,
      trailing: 'KILLS',
      children: [
        if (weapons.isEmpty)
          const _EmptyRow('No kills recorded.')
        else
          for (var i = 0; i < weapons.length; i++)
            _WeaponRow(
              key: ValueKey('weapon-row-${weapons[i].kind.name}-${weapons[i].weaponId?.value ?? weapons[i].name}'),
              weapon: weapons[i],
              ratio: weapons[i].kills / maxKills,
              isLast: i == weapons.length - 1,
            ),
      ],
    );
  }
}

class _WeaponRow extends StatelessWidget {
  const _WeaponRow({
    super.key,
    required this.weapon,
    required this.ratio,
    required this.isLast,
  });

  final WeaponKills weapon;
  final double ratio;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final barColor = switch (weapon.kind) {
      WeaponGroupKind.weapon => Palette.red,
      WeaponGroupKind.abilities => Palette.teal,
      WeaponGroupKind.other => Palette.muted,
    };
    final fallbackIcon = switch (weapon.kind) {
      WeaponGroupKind.weapon => Icons.gps_fixed,
      WeaponGroupKind.abilities => null,
      WeaponGroupKind.other => Icons.bolt,
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        border: isLast ? null : const Border(bottom: BorderSide(color: Palette.line, width: 0.5)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            height: 22,
            child: weapon.icon != null
                ? SkinImage(weapon.icon, width: 48, height: 22, fit: BoxFit.contain)
                : fallbackIcon != null
                    ? Center(child: Icon(fallbackIcon, size: 16, color: Palette.muted))
                    : const SizedBox.shrink(),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        weapon.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontFamily: body,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: Palette.bone,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '${weapon.kills}',
                      style: const TextStyle(
                        fontFamily: body,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Palette.bone,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 5),
                Container(
                  height: 5,
                  color: Palette.line,
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: ratio.clamp(0.0, 1.0),
                    child: ColoredBox(color: barColor, child: const SizedBox.expand()),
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

class _EmptyRow extends StatelessWidget {
  const _EmptyRow(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Text(
        message,
        style: const TextStyle(fontFamily: body, fontSize: 12, color: Palette.muted),
      ),
    );
  }
}
