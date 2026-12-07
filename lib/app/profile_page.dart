import 'dart:ui' show ImageFilter;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../loadout/loadout_controller.dart';
import '../profile/model.dart';
import '../profile/profile_controller.dart';
import '../riot/wallet.dart';
import '../stats/model.dart';
import '../stats/stats_controller.dart';
import 'career_tab.dart';
import 'images.dart';
import 'riot_tab.dart';
import 'settings_sheet.dart';
import 'shell.dart';
import 'stats_radar.dart';
import 'theme.dart';
import 'ui.dart';

/// Opens the profile with a fade and rise; the top bar's avatar flies into the tall player card.
Future<void> openProfile(BuildContext context) => Navigator.of(context).push(PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 520),
      reverseTransitionDuration: const Duration(milliseconds: 340),
      pageBuilder: (_, _, _) => const ProfilePage(),
      transitionsBuilder: (_, anim, _, child) {
        final curved = anim.drive(CurveTween(curve: Curves.easeOutCubic));
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: anim.drive(
              Tween(begin: const Offset(0, 0.04), end: Offset.zero).chain(CurveTween(curve: Curves.easeOutCubic)),
            ),
            child: child,
          ),
        );
      },
    ));

/// Player card, title, account level, competitive rank and wallet.
class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authProvider);
    final catalog = ref.watch(catalogProvider).value;
    final loadout = ref.watch(loadoutProvider).value;
    final card = loadout?.cardId == null ? null : catalog?.cards[loadout!.cardId];
    final title = loadout?.titleId == null ? null : catalog?.titles[loadout!.titleId];
    final profile = ref.watch(profileProvider);
    final wallet = ref.watch(walletProvider).value;

    return Scaffold(
      body: switch (session) {
        SignedIn(:final account) => RefreshIndicator(
            color: Palette.red,
            backgroundColor: Palette.panelHigh,
            onRefresh: () => refreshResource(
              context,
              ref.read(profileProvider.notifier),
              then: () async {
                if (!context.mounted) return;
                await ref.read(walletProvider.notifier).refresh();
                if (!context.mounted) return;
                await ref.read(loadoutProvider.notifier).refresh();
                if (!context.mounted) return;
                if (catalog != null) await ref.read(statsProvider(defaultStatsQuery(catalog, DateTime.now())).notifier).refresh();
              },
            ),
            child: CustomScrollView(slivers: [
              SliverToBoxAdapter(
                child: _Header(
                  account: account,
                  card: card,
                  title: title?.name,
                  level: profile.value?.level,
                  catalog: catalog,
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                sliver: SliverList.list(children: [
                  Entrance(
                    index: 2,
                    child: switch (profile) {
                      AsyncData(value: final p?) when catalog != null => _RankPanel(profile: p, catalog: catalog),
                      AsyncError(:final error) => _Panel(child: Text(describeError(error), style: Theme.of(context).textTheme.bodyMedium)),
                      _ => const _Panel(height: 190, child: Center(child: CircularProgressIndicator(strokeWidth: 3))),
                    },
                  ),
                  const SizedBox(height: 14),
                  Entrance(index: 3, child: _StatsPanel(catalog: catalog)),
                  const SizedBox(height: 14),
                  if (profile.value case final p?) ...[
                    Entrance(index: 4, child: _LevelPanel(profile: p, catalog: catalog)),
                    const SizedBox(height: 14),
                  ],
                  if (wallet != null) Entrance(index: 5, child: _WalletPanel(wallet: wallet)),
                  const SizedBox(height: 14),
                  Entrance(
                    index: 6,
                    child: _Panel(
                      padding: EdgeInsets.zero,
                      child: Material(
                        type: MaterialType.transparency,
                        child: ListTile(
                          leading: const Icon(Icons.public),
                          title: Text('Region ${account.shard.name.toUpperCase()}'),
                          subtitle: const Text('Settings, cache and sign out'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => showSettingsSheet(context, ref),
                        ),
                      ),
                    ),
                  ),
                ]),
              ),
            ]),
          ),
        _ => SafeArea(
            child: Stack(children: [
              SignInGate(what: 'profile', icon: Icons.person, child: const SizedBox()),
              const _BackButton(),
            ]),
          ),
      },
    );
  }
}

class _BackButton extends StatelessWidget {
  const _BackButton();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(8),
      child: IconButton(
        tooltip: 'Back',
        style: IconButton.styleFrom(backgroundColor: Palette.deep.withValues(alpha: 0.7), shape: const CutCornerBorder(cut: 8)),
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
    );
  }
}

/// Blurred card art behind the tall card, Riot ID, title and level badge.
class _Header extends StatelessWidget {
  const _Header({required this.account, required this.card, required this.title, required this.level, required this.catalog});
  final Account account;
  final PlayerCard? card;
  final String? title;
  final int? level;
  final Catalog? catalog;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final top = MediaQuery.paddingOf(context).top;
    const cardW = 112.0, cardH = 268.0;
    return SizedBox(
      height: top + cardH + 84,
      child: Stack(fit: StackFit.expand, children: [
        if (card?.large case final art?)
          ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 22, sigmaY: 22, tileMode: TileMode.decal),
            child: Opacity(opacity: 0.55, child: SkinImage(art, width: double.infinity, height: top + cardH + 84, fit: BoxFit.cover)),
          ),
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0x660F1923), Palette.ink],
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          top: top + 64,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Hero(
              tag: PlayerAvatar.heroTag,
              child: Container(
                width: cardW,
                height: cardH,
                clipBehavior: Clip.antiAlias,
                decoration: const ShapeDecoration(
                  color: Palette.panel,
                  shape: CutCornerBorder(cut: 18, topLeft: true, side: BorderSide(color: Palette.line)),
                  shadows: [BoxShadow(color: Colors.black54, blurRadius: 24, offset: Offset(0, 10))],
                ),
                child: card?.large == null
                    ? const Icon(Icons.person, size: 48, color: Palette.muted)
                    : SkinImage(card!.large, width: cardW, height: cardH, fit: BoxFit.cover),
              ),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Entrance(
                index: 1,
                offset: 16,
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  if (level case final lvl? when lvl > 0) ...[
                    _LevelBadge(level: lvl, catalog: catalog),
                    const SizedBox(height: 12),
                  ],
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(account.gameName.toUpperCase(), style: t.displayMedium),
                  ),
                  Text('#${account.tagLine}', style: t.titleMedium?.copyWith(color: Palette.muted)),
                  if (title case final name? when name.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: const ShapeDecoration(
                        color: Color(0x33ECE8E1),
                        shape: CutCornerBorder(cut: 6),
                      ),
                      child: Text(name.toUpperCase(), style: t.labelLarge?.copyWith(letterSpacing: 2)),
                    ),
                  ],
                  const SizedBox(height: 6),
                ]),
              ),
            ),
          ]),
        ),
        const Positioned(left: 0, top: 0, child: SafeArea(child: _BackButton())),
      ]),
    );
  }
}

/// The level number on the game's border plate for that level.
class _LevelBadge extends StatelessWidget {
  const _LevelBadge({required this.level, required this.catalog});
  final int level;
  final Catalog? catalog;

  @override
  Widget build(BuildContext context) {
    final badge = catalog?.borderFor(level)?.badge;
    return SizedBox(
      width: 95,
      height: 40,
      child: Stack(alignment: Alignment.center, children: [
        if (badge != null)
          SkinImage(badge, width: 95, height: 40)
        else
          Container(decoration: const ShapeDecoration(color: Palette.panelHigh, shape: CutCornerBorder(cut: 8))),
        Text(
          '$level',
          style: const TextStyle(fontFamily: body, fontWeight: FontWeight.w700, fontSize: 16, color: Colors.white, shadows: [
            Shadow(color: Colors.black, blurRadius: 4),
          ]),
        ),
      ]),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.height, this.padding = const EdgeInsets.all(16)});
  final Widget child;
  final double? height;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      padding: padding,
      decoration: const ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 14, side: BorderSide(color: Palette.line)),
      ),
      child: child,
    );
  }
}

class _RankPanel extends StatelessWidget {
  const _RankPanel({required this.profile, required this.catalog});
  final PlayerProfile profile;
  final Catalog catalog;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final now = DateTime.now();
    final r = currentRank(profile, catalog, now);
    final peak = peakRank(profile, catalog);
    final color = Color(r.rank.argb);
    final record = r.record;
    final actLabel = [if (!r.isCurrentAct) 'LAST RATED', ?r.act?.title].join(' · ');
    return _Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text('COMPETITIVE', style: t.labelSmall),
          const Spacer(),
          Flexible(child: Text(actLabel, style: t.labelSmall, overflow: TextOverflow.ellipsis)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              gradient: RadialGradient(colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0)]),
            ),
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.6, end: 1),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutBack,
              builder: (_, s, child) => Transform.scale(scale: s, child: child),
              child: r.rank.icon == null
                  ? Icon(Icons.shield_outlined, size: 56, color: color)
                  : SkinImage(r.rank.icon, width: 84, height: 84),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(r.rank.name, style: t.headlineMedium?.copyWith(color: color)),
              if (r.rank.tier > 0) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Text('${r.rr}', style: t.titleLarge),
                  const SizedBox(width: 4),
                  Text('RR', style: t.labelSmall),
                  const Spacer(),
                  if (r.rr < 100) Text('${100 - r.rr} to rank up', style: t.bodySmall),
                ]),
                const SizedBox(height: 6),
                GrowBar(value: r.rr / 100, color: color),
              ] else
                Text('Play competitive to get a rank', style: t.bodySmall),
            ]),
          ),
        ]),
        if (record != null || peak != null) ...[
          const SizedBox(height: 14),
          const Divider(),
          const SizedBox(height: 12),
          Row(children: [
            if (record != null) ...[
              _Stat(label: 'WINS', value: '${record.wins}'),
              _Stat(label: 'GAMES', value: '${record.games}'),
              _Stat(label: 'WIN %', value: record.games == 0 ? '—' : '${(100 * record.wins / record.games).round()}'),
            ],
            if (peak != null)
              Expanded(
                flex: 2,
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  if (peak.rank.icon != null) SkinImage(peak.rank.icon, width: 30, height: 30),
                  const SizedBox(width: 8),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('PEAK', style: t.labelSmall),
                    Text(peak.rank.name, style: t.labelLarge?.copyWith(color: Color(peak.rank.argb))),
                    Text(peak.act.title, style: t.labelSmall?.copyWith(fontSize: 9)),
                  ]),
                ]),
              ),
          ]),
        ],
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: t.titleLarge),
        Text(label, style: t.labelSmall),
      ]),
    );
  }
}

class _LevelPanel extends StatelessWidget {
  const _LevelPanel({required this.profile, required this.catalog});
  final PlayerProfile profile;
  final Catalog? catalog;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return _Panel(
      child: Row(children: [
        _LevelBadge(level: profile.level, catalog: catalog),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ACCOUNT LEVEL', style: t.labelSmall),
            const SizedBox(height: 6),
            GrowBar(value: profile.xp / PlayerProfile.xpPerLevel, color: Palette.bone, height: 5),
            const SizedBox(height: 6),
            Text('${grouped(profile.xp)} / ${grouped(PlayerProfile.xpPerLevel)} XP to level ${profile.level + 1}', style: t.bodySmall),
          ]),
        ),
      ]),
    );
  }
}

class _WalletPanel extends StatelessWidget {
  const _WalletPanel({required this.wallet});
  final Wallet wallet;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget tile(Currency c, int amount, String label) => Expanded(
          child: Container(
            height: 84,
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
            decoration: const ShapeDecoration(color: Palette.panelHigh, shape: CutCornerBorder(cut: 10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(child: CurrencyAmount(c, amount, size: 20, animate: true, style: t.titleLarge)),
              const Spacer(),
              Text(label, style: t.labelSmall?.copyWith(fontSize: 9)),
            ]),
          ),
        );
    return _Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('WALLET', style: t.labelSmall),
        const SizedBox(height: 12),
        Row(children: [
          tile(Currency.vp, wallet.vp, 'VALORANT\nPOINTS'),
          const SizedBox(width: 8),
          tile(Currency.rp, wallet.rp, 'RADIANITE\nPOINTS'),
          const SizedBox(width: 8),
          tile(Currency.kc, wallet.kingdomCredits, 'KINGDOM\nCREDITS'),
        ]),
      ]),
    );
  }
}

/// The equipped player card's square crop, or a red monogram until the loadout loads.
/// Shares a hero tag with the profile page header, so it flies there when the profile opens.
class PlayerAvatar extends ConsumerWidget {
  const PlayerAvatar({super.key, required this.size});
  final double size;

  static const heroTag = 'player-avatar';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(catalogProvider).value;
    final cardId = ref.watch(loadoutProvider).value?.cardId;
    final art = cardId == null ? null : catalog?.cards[cardId]?.small;
    final name = switch (ref.watch(authProvider)) {
      SignedIn(:final account) || Expired(:final account) => account.gameName,
      SignedOut() => '',
    };
    return Hero(
      tag: heroTag,
      child: Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(
          color: Palette.red,
          shape: CutCornerBorder(cut: size / 5, side: const BorderSide(color: Palette.line)),
        ),
        clipBehavior: Clip.antiAlias,
        child: art != null
            ? SkinImage(art, width: size, height: size, fit: BoxFit.cover)
            : Center(
                child: Text(
                  name.isEmpty ? '?' : name.characters.first.toUpperCase(),
                  style: TextStyle(fontFamily: display, fontSize: size * 0.6, color: Colors.white, height: 1),
                ),
              ),
      ),
    );
  }
}

class _StatsPanel extends ConsumerWidget {
  const _StatsPanel({required this.catalog});
  final Catalog? catalog;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final catalog = this.catalog;
    if (catalog == null) {
      return const _Panel(child: SizedBox(height: 160, child: Center(child: CircularProgressIndicator(strokeWidth: 3))));
    }
    final now = DateTime.now();
    final query = defaultStatsQuery(catalog, now);
    final statsAsync = ref.watch(statsProvider(query));

    final act = query.range is ActRange ? catalog.acts[(query.range as ActRange).actId] : null;
    final rangeLabel = act?.title ?? 'CURRENT ACT';

    return _Panel(
      child: switch (statsAsync) {
        AsyncLoading(:final value) when value == null => SizedBox(
            height: 160,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(strokeWidth: 3),
                  const SizedBox(height: 12),
                  Text('Loading matches…', style: t.bodySmall),
                ],
              ),
            ),
          ),
        AsyncError(:final error) => EmptyState(
            icon: Icons.bar_chart,
            title: 'STATS UNAVAILABLE',
            message: describeError(error),
          ),
        _ when statsAsync.value != null => _buildContent(context, ref, statsAsync.value!, rangeLabel),
        _ => const SizedBox(height: 160, child: Center(child: CircularProgressIndicator(strokeWidth: 3))),
      },
    );
  }

  Widget _buildContent(BuildContext context, WidgetRef ref, StatsView view, String rangeLabel) {
    final t = Theme.of(context).textTheme;

    if (view.error == null && view.loaded < view.total && view.lines.isEmpty) {
      return SizedBox(
        height: 160,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(strokeWidth: 3),
              const SizedBox(height: 12),
              Text('Loading ${view.loaded} / ${view.total} matches', style: t.bodySmall),
            ],
          ),
        ),
      );
    }

    if (view.lines.isEmpty && view.error != null) {
      return EmptyState(icon: Icons.bar_chart, title: 'STATS UNAVAILABLE', message: describeError(view.error!));
    }

    if (view.lines.isEmpty) {
      return const EmptyState(
        icon: Icons.bar_chart,
        title: 'NO STATS YET',
        message: 'Play competitive games in this act to see your stats breakdown.',
      );
    }

    final summary = StatsSummary.of(view.lines);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('PLAYER STATS', style: t.labelSmall),
            const Spacer(),
            Text('${view.lines.length} MATCHES · $rangeLabel', style: t.labelSmall),
          ],
        ),
        if (view.loaded < view.total) ...[
          const SizedBox(height: 8),
          Text(
            view.error == null
                ? 'Loading ${view.loaded} / ${view.total} matches'
                : '${view.lines.length} of ${view.total} matches. ${describeError(view.error!)}',
            style: t.bodySmall?.copyWith(color: Palette.muted),
          ),
        ],
        const SizedBox(height: 12),
        Center(child: StatsRadar(summary: summary)),
        const SizedBox(height: 16),
        Row(
          children: [
            _Stat(label: 'HS%', value: '${summary.hsPct.round()}%'),
            _Stat(label: 'K/D', value: summary.kd.toStringAsFixed(2)),
            _Stat(label: 'ADR', value: '${summary.adr.round()}'),
            _Stat(label: 'WIN%', value: '${summary.winPct.round()}%'),
          ],
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: () {
              ref.read(careerViewProvider.notifier).select(CareerView.stats);
              ref.read(selectedTabProvider.notifier).select(AppTab.career);
              Navigator.of(context).pop();
            },
            child: const Text('FULL BREAKDOWN'),
          ),
        ),
      ],
    );
  }
}
