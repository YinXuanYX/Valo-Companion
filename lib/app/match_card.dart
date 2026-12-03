import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../catalog/model.dart';
import '../stats/model.dart';
import 'flip_card.dart';
import 'images.dart';
import 'labels.dart';
import 'match_detail_page.dart';
import 'theme.dart';
import 'ui.dart';

/// Formats [start] relative to [now] for match list cards.
/// Days are calendar days in local time, so a match 42 hours ago on Monday reads '2d ago' on Wednesday.
String relativeMatchTime(DateTime start, DateTime now) {
  final diff = now.difference(start);
  if (diff.inMinutes < 1) return 'now';
  if (diff.inHours < 1) return '${diff.inMinutes}m ago';
  final s = start.toLocal(), n = now.toLocal();
  final days = DateTime(n.year, n.month, n.day).difference(DateTime(s.year, s.month, s.day)).inDays;
  if (days == 0) return '${diff.inHours}h ago';
  if (days == 1) return 'Yesterday';
  if (days < 7) return '${days}d ago';
  return dayMonth(start);
}

/// One match in the Career list: outcome/placement edge and badge, map art, agent, and headline stats.
class MatchCard extends ConsumerWidget {
  const MatchCard({super.key, required this.line, required this.catalog});

  final MatchLine line;
  final Catalog? catalog;

  static const cardHeight = 100.0;
  static const extent = cardHeight + 8.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(clockProvider)();
    final t = Theme.of(context).textTheme;
    final isPlacement = line.placement != null;

    final (edgeColor, badgeLabel, badgeBg, badgeFg) = isPlacement
        ? (Palette.muted, '#${line.placement}', Palette.muted, Palette.ink)
        : switch (line.outcome) {
            MatchOutcome.win => (Palette.success, 'WIN', Palette.success, Palette.ink),
            MatchOutcome.loss => (Palette.red, 'LOSS', Palette.red, Colors.white),
            MatchOutcome.draw => (Palette.muted, 'DRAW', Palette.muted, Palette.ink),
          };

    final gameMap = catalog?.maps[line.mapId];
    final mapIcon = gameMap?.icon;
    final mapName = (gameMap?.name ?? line.mapId.split('/').last).toUpperCase();
    final queueLabel = StatsQueue.fromId(line.queueId).label;
    final timeLabel = relativeMatchTime(line.start, now);

    final agent = catalog?.agents[line.agentId];
    // Your rank at match time; the lobby average lives on the detail screen, labelled.
    final rank = (line.myTier ?? 0) == 0 ? null : catalog?.ranks[line.myTier];

    final totalHits = line.headshots + line.bodyshots + line.legshots;
    final acs = line.roundsPlayed == 0 ? 0 : (line.score / line.roundsPlayed).round();

    final mvpTag = switch (line.mvp) {
      MvpKind.match => const Tag('MATCH MVP', color: Palette.night),
      MvpKind.team => const Tag('TEAM MVP', color: Palette.teal, foreground: Palette.ink),
      MvpKind.none => null,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Pressable(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => MatchDetailPage(matchId: line.matchId, line: line),
          ),
        ),
        child: SizedBox(
          height: cardHeight,
          child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: const ShapeDecoration(
            color: Palette.panel,
            shape: CutCornerBorder(cut: 10, side: BorderSide(color: Palette.line)),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (mapIcon != null)
                Opacity(
                  opacity: 0.25,
                  child: SkinImage(mapIcon, width: double.infinity, height: cardHeight, fit: BoxFit.cover),
                ),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Palette.panel.withValues(alpha: 0.92),
                      Palette.panel.withValues(alpha: 0.72),
                      Palette.ink.withValues(alpha: 0.86),
                    ],
                    stops: const [0.0, 0.55, 1.0],
                  ),
                ),
              ),
              Row(
                children: [
                  Container(width: 4, color: edgeColor),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Tag(badgeLabel, color: badgeBg, foreground: badgeFg),
                              if (mvpTag != null) ...[
                                const SizedBox(width: 6),
                                mvpTag,
                              ],
                              const Spacer(),
                              if (rank?.icon case final rankIcon?) ...[
                                Tooltip(
                                  message: 'Your rank: ${rank!.name}',
                                  child: SkinImage(rankIcon, width: 22, height: 22),
                                ),
                                const SizedBox(width: 8),
                              ],
                              Text(timeLabel, style: t.bodySmall),
                            ],
                          ),
                          Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                clipBehavior: Clip.antiAlias,
                                decoration: const ShapeDecoration(
                                  color: Palette.panelHigh,
                                  shape: CutCornerBorder(cut: 6, side: BorderSide(color: Palette.line)),
                                ),
                                child: agent?.icon != null
                                    ? SkinImage(agent!.icon, width: 42, height: 42, fit: BoxFit.cover)
                                    : const Icon(Icons.person, size: 22, color: Palette.muted),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            mapName,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontFamily: display,
                                              fontSize: 18,
                                              height: 1.05,
                                              letterSpacing: 1,
                                              color: Palette.bone,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            queueLabel,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: t.bodySmall,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Row(
                                        children: [
                                          if (!isPlacement) ...[
                                            Text(
                                              '${line.roundsWon} – ${line.roundsLost}',
                                              style: const TextStyle(
                                                fontFamily: display,
                                                fontSize: 18,
                                                height: 1,
                                                letterSpacing: 0.8,
                                                color: Palette.bone,
                                                fontFeatures: [FontFeature.tabularFigures()],
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                          ],
                                          _InlineStat(
                                            value: '${line.kills} / ${line.deaths} / ${line.assists}',
                                            label: 'KDA',
                                          ),
                                          if (!isPlacement) ...[
                                            const SizedBox(width: 12),
                                            _InlineStat(value: '$acs', label: 'ACS'),
                                          ],
                                          if (totalHits > 0) ...[
                                            const SizedBox(width: 12),
                                            _InlineStat(
                                              value: '${((line.headshots / totalHits) * 100).round()}%',
                                              label: 'HS%',
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

class _InlineStat extends StatelessWidget {
  const _InlineStat({required this.value, required this.label});
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          value,
          style: const TextStyle(
            fontFamily: body,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: Palette.bone,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          style: const TextStyle(
            fontFamily: body,
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: Palette.muted,
            letterSpacing: 0.6,
          ),
        ),
      ],
    );
  }
}
