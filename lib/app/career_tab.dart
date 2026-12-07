import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../stats/match_filter.dart';
import '../stats/model.dart';
import '../stats/stats_controller.dart';
import 'images.dart';
import 'match_card.dart';
import 'match_filters.dart';
import 'riot_tab.dart';
import 'stats_radar.dart';
import 'shell.dart';
import 'theme.dart';
import 'ui.dart';

export 'match_filters.dart' show CareerFilterNotifier, careerFilterProvider;

enum CareerView { matches, stats }

class CareerViewNotifier extends Notifier<CareerView> {
  @override
  CareerView build() => CareerView.matches;

  void select(CareerView view) {
    if (state != view) state = view;
  }
}

final careerViewProvider = NotifierProvider<CareerViewNotifier, CareerView>(CareerViewNotifier.new);

enum _TrendMetric { all, acs, hsPct }

enum _DmTrendMetric { kills, kd }

/// Match history list and career stats behind shared Queue and Range filters.
class CareerTab extends ConsumerStatefulWidget {
  const CareerTab({super.key});

  @override
  ConsumerState<CareerTab> createState() => _CareerTabState();
}

class _CareerTabState extends ConsumerState<CareerTab> {
  bool _opened = false;

  @override
  Widget build(BuildContext context) {
    // The shell builds every tab at start; match history loads only once Career is opened, as it did in v0.3.2.
    _opened = _opened || ref.watch(selectedTabProvider) == AppTab.career;
    if (!_opened) return const SizedBox.shrink();
    return const SignInGate(
      what: 'career',
      icon: Icons.insights,
      child: _CareerBody(),
    );
  }
}

class _CareerBody extends ConsumerStatefulWidget {
  const _CareerBody();

  @override
  ConsumerState<_CareerBody> createState() => _CareerBodyState();
}

class _CareerBodyState extends ConsumerState<_CareerBody> {
  // Phone landscape (853x394 dp minus shell chrome) and split-screen panes sit well under 480 dp,
  // while portrait phones (even 360x640 minus shell chrome) stay above it with pinned headers.
  static const double _shortHeightThreshold = 480.0;

  final GlobalKey _filterBarKey = GlobalKey();
  StatsQueue? _selectedQueue;
  StatsRange? _selectedRange;
  StatsQuery? _pendingPruneQuery;
  _TrendMetric _trendMetric = _TrendMetric.all;
  _DmTrendMetric _dmTrendMetric = _DmTrendMetric.kills;

  void _onQueryChanged(StatsQuery nextQuery) {
    // Deathmatch hides the outcome chips, so a selected one would go on filtering the list unseen.
    if (nextQuery.queue == StatsQueue.deathmatch && ref.read(careerFilterProvider).outcome != OutcomeFilter.all) {
      ref.read(careerFilterProvider.notifier).setOutcome(OutcomeFilter.all);
    }
    _pendingPruneQuery = nextQuery;
    final existing = ref.read(statsProvider(nextQuery)).value;
    if (existing != null) {
      _pendingPruneQuery = null;
      ref.read(careerFilterProvider.notifier).retainAvailable(existing.lines);
    }
  }

  Future<void> _refresh(BuildContext context, StatsQuery query) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final wait = await ref.read(statsProvider(query).notifier).refresh();
      if (wait != null) {
        messenger.showSnackBar(SnackBar(content: Text('Just refreshed. Try again in ${wait.inSeconds + 1} s.')));
      }
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(describeError(e))));
    }
  }

  Widget _refreshable(BuildContext context, StatsQuery query, Widget child) => RefreshIndicator(
        color: Palette.red,
        backgroundColor: Palette.panelHigh,
        onRefresh: () => _refresh(context, query),
        child: child,
      );

  Widget _viewToggle(CareerView viewMode) => _ViewToggle(
        selected: viewMode,
        onSelect: (v) => ref.read(careerViewProvider.notifier).select(v),
      );

  Widget _loadingIndicator() => const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(strokeWidth: 3),
            SizedBox(height: 12),
            Text('Loading matches…', style: TextStyle(fontFamily: body, color: Palette.muted)),
          ],
        ),
      );

  EmptyState _loadErrorState(Object error) => EmptyState(
        icon: Icons.error_outline,
        title: 'FAILED TO LOAD STATS',
        message: describeError(error),
      );

  EmptyState _noSavedMatchesState(StatsQuery query) => EmptyState(
        icon: Icons.bar_chart,
        title: 'NO MATCHES FOUND',
        message: 'No ${query.queue.label} matches in this range. Riot only lists about the last 30 days of '
            'matches. The app keeps every match it loads, so older acts fill in if you open it at least monthly.',
      );

  EmptyState _noFilteredMatchesState() => EmptyState(
        icon: Icons.search_off,
        title: 'NO MATCHES',
        message: 'No saved matches fit these filters.',
        action: FilledButton(
          onPressed: () => ref.read(careerFilterProvider.notifier).clear(),
          child: const Text('CLEAR FILTERS'),
        ),
      );

  Widget _progressLine(BuildContext context, StatsView view, {EdgeInsetsGeometry padding = EdgeInsets.zero}) => Padding(
        padding: padding,
        child: Text(
          'Loading ${view.loaded} / ${view.total} matches',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Palette.muted),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(catalogProvider).value;
    if (catalog == null) return const Center(child: CircularProgressIndicator(strokeWidth: 3));
    final now = ref.watch(clockProvider)();
    final defaultQuery = defaultStatsQuery(catalog, now);

    final queue = _selectedQueue ?? defaultQuery.queue;
    final range = _selectedRange ?? defaultQuery.range;
    final query = StatsQuery(queue, range);

    ref.listen(statsProvider(query), (_, next) {
      final view = next.value;
      if (view != null && _pendingPruneQuery == query) {
        _pendingPruneQuery = null;
        ref.read(careerFilterProvider.notifier).retainAvailable(view.lines);
      }
    });

    final viewMode = ref.watch(careerViewProvider);
    final statsAsync = ref.watch(statsProvider(query));
    if (_pendingPruneQuery == query && statsAsync.value != null) {
      final lines = statsAsync.value!.lines;
      _pendingPruneQuery = null;
      Future.microtask(() {
        if (mounted) ref.read(careerFilterProvider.notifier).retainAvailable(lines);
      });
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxHeight < _shortHeightThreshold) {
          return _buildShortBody(context, catalog, queue, range, now, query, statsAsync, viewMode);
        }
        return Column(
          children: [
            _buildFilterBar(context, catalog, queue, range, now),
            _viewToggle(viewMode),
            Expanded(
              child: switch (statsAsync) {
                AsyncLoading(:final value) when value == null => _loadingIndicator(),
                AsyncError(:final error, :final value) when value == null => _refreshable(
                    context,
                    query,
                    ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(24),
                      children: [
                        const SizedBox(height: 60),
                        _loadErrorState(error),
                      ],
                    ),
                  ),
                _ when statsAsync.value != null => _buildContent(context, query, statsAsync.value!, catalog, viewMode),
                _ => const Center(child: CircularProgressIndicator(strokeWidth: 3)),
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildFilterBar(BuildContext context, Catalog? catalog, StatsQueue queue, StatsRange range, DateTime now) {
    final acts = catalog?.acts.values.toList() ?? [];
    acts.sort((a, b) => b.start.compareTo(a.start));
    final currentActId = catalog?.actAt(now)?.id;

    final rangeItems = <DropdownMenuItem<StatsRange>>[
      const DropdownMenuItem<StatsRange>(
        value: AllRange(),
        child: Text('ALL SAVED MATCHES', style: TextStyle(fontFamily: display, letterSpacing: 1, fontSize: 13)),
      ),
      const DropdownMenuItem<StatsRange>(
        value: RecentRange(20),
        child: Text('LAST 20 MATCHES', style: TextStyle(fontFamily: display, letterSpacing: 1, fontSize: 13)),
      ),
      ...acts.map((act) => DropdownMenuItem<StatsRange>(
            value: ActRange(act.id),
            child: Text(
              act.id == currentActId ? '${act.title.toUpperCase()} (CURRENT)' : act.title.toUpperCase(),
              style: const TextStyle(fontFamily: display, letterSpacing: 1, fontSize: 13),
            ),
          )),
    ];

    final safeRange = rangeItems.any((item) => item.value == range)
        ? range
        : (rangeItems.isNotEmpty ? rangeItems.first.value : range);

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      color: Palette.panel,
      child: Row(
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              decoration: const ShapeDecoration(
                color: Palette.panelHigh,
                shape: CutCornerBorder(cut: 8, side: BorderSide(color: Palette.line)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<StatsQueue>(
                  value: queue,
                  isExpanded: true,
                  dropdownColor: Palette.panelHigh,
                  icon: const Icon(Icons.arrow_drop_down, color: Palette.bone),
                  items: StatsQueue.values
                      .map((q) => DropdownMenuItem(
                            value: q,
                            child: Text(q.label.toUpperCase(),
                                style: const TextStyle(fontFamily: display, letterSpacing: 1, fontSize: 13)),
                          ))
                      .toList(),
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => _selectedQueue = val);
                      if (val != queue) _onQueryChanged(StatsQuery(val, range));
                    }
                  },
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              decoration: const ShapeDecoration(
                color: Palette.panelHigh,
                shape: CutCornerBorder(cut: 8, side: BorderSide(color: Palette.line)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<StatsRange>(
                  value: safeRange,
                  isExpanded: true,
                  dropdownColor: Palette.panelHigh,
                  icon: const Icon(Icons.arrow_drop_down, color: Palette.bone),
                  items: rangeItems,
                  onChanged: (val) {
                    if (val != null) {
                      setState(() => _selectedRange = val);
                      if (val != range) _onQueryChanged(StatsQuery(queue, val));
                    }
                  },
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'About saved matches',
            icon: const Icon(Icons.info_outline, size: 15, color: Palette.muted),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                backgroundColor: Palette.panelHigh,
                shape: const CutCornerBorder(cut: 14, side: BorderSide(color: Palette.line)),
                title: const Text('SAVED MATCHES', style: TextStyle(fontFamily: display, letterSpacing: 1.5)),
                content: const Text(
                  'Riot only lists about the last 30 days of matches. The app saves every match it loads on this '
                  'phone, so older acts and ALL SAVED MATCHES keep growing as long as you open it at least once a '
                  'month. Saved matches are kept per account, stay on this phone after sign-out, and can be deleted '
                  'with Settings > Clear match history.',
                  style: TextStyle(fontFamily: body, color: Palette.bone, height: 1.4),
                ),
                actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('GOT IT'))],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShortBody(
    BuildContext context,
    Catalog catalog,
    StatsQueue queue,
    StatsRange range,
    DateTime now,
    StatsQuery query,
    AsyncValue<StatsView?> statsAsync,
    CareerView viewMode,
  ) {
    final headerSlivers = <Widget>[
      SliverToBoxAdapter(child: _buildFilterBar(context, catalog, queue, range, now)),
      SliverToBoxAdapter(child: _viewToggle(viewMode)),
    ];

    return switch (statsAsync) {
      AsyncLoading(:final value) when value == null => CustomScrollView(
          slivers: [
            ...headerSlivers,
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: _loadingIndicator(),
              ),
            ),
          ],
        ),
      AsyncError(:final error, :final value) when value == null => _refreshable(
          context,
          query,
          CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              ...headerSlivers,
              SliverPadding(
                padding: const EdgeInsets.all(24),
                sliver: SliverToBoxAdapter(child: _loadErrorState(error)),
              ),
            ],
          ),
        ),
      _ when statsAsync.value != null => _refreshable(
          context,
          query,
          CustomScrollView(
            key: ValueKey(viewMode),
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              ...headerSlivers,
              ..._buildShortContentSlivers(context, query, statsAsync.value!, catalog, viewMode),
            ],
          ),
        ),
      _ => CustomScrollView(
          slivers: [
            ...headerSlivers,
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator(strokeWidth: 3)),
            ),
          ],
        ),
    };
  }

  List<Widget> _buildShortContentSlivers(
    BuildContext context,
    StatsQuery query,
    StatsView view,
    Catalog catalog,
    CareerView mode,
  ) {
    if (view.lines.isEmpty) {
      return [
        SliverPadding(
          padding: const EdgeInsets.all(24),
          sliver: SliverList.list(
            children: [
              if (view.error != null) _buildPartialErrorBanner(context, view),
              _noSavedMatchesState(query),
            ],
          ),
        ),
      ];
    }

    return switch (mode) {
      CareerView.matches => _buildShortMatchesSlivers(context, query, view, catalog),
      CareerView.stats => [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            sliver: SliverList.list(children: _statsItems(context, query, view, catalog)),
          ),
        ],
    };
  }

  List<Widget> _buildShortMatchesSlivers(
    BuildContext context,
    StatsQuery query,
    StatsView view,
    Catalog catalog,
  ) {
    final filter = ref.watch(careerFilterProvider);
    final filtered = filterMatches(view.lines, filter, catalog);
    final hasBanner = view.error != null;
    final hasProgress = view.loaded < view.total;

    return [
      SliverToBoxAdapter(
        child: MatchFilterBar(
          key: _filterBarKey,
          lines: view.lines,
          catalog: catalog,
          queue: query.queue,
        ),
      ),
      if (hasBanner)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: _buildPartialErrorBanner(context, view),
          ),
        ),
      if (hasProgress)
        SliverToBoxAdapter(
          child: _progressLine(
            context,
            view,
            padding: EdgeInsets.fromLTRB(16, hasBanner ? 0 : 8, 16, 12),
          ),
        ),
      if (filtered.isEmpty)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          sliver: SliverToBoxAdapter(child: _noFilteredMatchesState()),
        )
      else
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
          sliver: SliverFixedExtentList(
            itemExtent: MatchCard.extent,
            delegate: SliverChildBuilderDelegate(
              (context, index) => MatchCard(line: filtered[index], catalog: catalog),
              childCount: filtered.length,
            ),
          ),
        ),
    ];
  }

  Widget _buildContent(BuildContext context, StatsQuery query, StatsView view, Catalog catalog, CareerView mode) {
    if (view.lines.isEmpty) {
      return _refreshable(
        context,
        query,
        ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(24),
          children: [
            if (view.error != null) _buildPartialErrorBanner(context, view),
            const SizedBox(height: 60),
            _noSavedMatchesState(query),
          ],
        ),
      );
    }

    return switch (mode) {
      CareerView.matches => _buildMatchesBody(context, query, view, catalog),
      CareerView.stats => _buildStatsBody(context, query, view, catalog),
    };
  }

  Widget _buildMatchesBody(BuildContext context, StatsQuery query, StatsView view, Catalog catalog) {
    final filter = ref.watch(careerFilterProvider);
    final filtered = filterMatches(view.lines, filter, catalog);
    final hasBanner = view.error != null;
    final hasProgress = view.loaded < view.total;
    final headerCount = (hasBanner ? 1 : 0) + (hasProgress ? 1 : 0);

    return Column(
      children: [
        MatchFilterBar(key: _filterBarKey, lines: view.lines, catalog: catalog, queue: query.queue),
        Expanded(
          child: _refreshable(
            context,
            query,
            filtered.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(24),
                    children: [
                      if (hasBanner) _buildPartialErrorBanner(context, view),
                      if (hasProgress) _progressLine(context, view, padding: const EdgeInsets.only(bottom: 12)),
                      const SizedBox(height: 36),
                      _noFilteredMatchesState(),
                    ],
                  )
                : ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(0, 8, 0, 32),
                    itemExtent: headerCount == 0 ? MatchCard.extent : null,
                    itemCount: headerCount + filtered.length,
                    itemBuilder: (context, index) {
                      var cursor = 0;
                      if (hasBanner) {
                        if (index == cursor) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: _buildPartialErrorBanner(context, view),
                          );
                        }
                        cursor++;
                      }
                      if (hasProgress) {
                        if (index == cursor) {
                          return _progressLine(context, view, padding: const EdgeInsets.fromLTRB(16, 0, 16, 12));
                        }
                        cursor++;
                      }
                      return MatchCard(line: filtered[index - cursor], catalog: catalog);
                    },
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatsBody(BuildContext context, StatsQuery query, StatsView view, Catalog? catalog) {
    return _refreshable(
      context,
      query,
      ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: _statsItems(context, query, view, catalog),
      ),
    );
  }

  List<Widget> _statsItems(BuildContext context, StatsQuery query, StatsView view, Catalog? catalog) {
    final isDeathmatch = query.queue == StatsQueue.deathmatch;
    final summary = isDeathmatch ? null : StatsSummary.of(view.lines);
    final dmSummary = isDeathmatch ? DeathmatchSummary.of(view.lines) : null;

    return [
      if (view.error != null) _buildPartialErrorBanner(context, view),
      if (view.loaded < view.total) _progressLine(context, view, padding: const EdgeInsets.only(bottom: 12)),
      if (dmSummary != null) ...[
        _buildDeathmatchSummary(context, dmSummary),
        const SizedBox(height: 16),
        _buildDeathmatchTrendSection(context, view.lines),
      ] else if (summary != null) ...[
        _buildRadarSection(context, summary, view.lines.length),
        const SizedBox(height: 16),
        _buildStatGrid(context, summary),
        const SizedBox(height: 16),
        _buildTrendSection(context, view.lines),
      ],
      const SizedBox(height: 16),
      _buildAgentBreakdown(context, view.lines, catalog, deathmatch: isDeathmatch),
      const SizedBox(height: 16),
      _buildMapBreakdown(context, view.lines, catalog, deathmatch: isDeathmatch),
    ];
  }

  Widget _buildDeathmatchSummary(BuildContext context, DeathmatchSummary dm) {
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 14, side: BorderSide(color: Palette.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('PLACEMENT SUMMARY', overflow: TextOverflow.ellipsis, style: t.labelSmall),
              ),
              const SizedBox(width: 8),
              Text('${dm.matches} MATCHES', style: t.labelSmall?.copyWith(color: Palette.muted)),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _GridTile(
                label: 'AVG PLACEMENT',
                value: dm.avgPlacement == null ? '—' : dm.avgPlacement!.toStringAsFixed(1),
              ),
              _GridTile(
                label: 'BEST PLACEMENT',
                value: dm.bestPlacement == null ? '—' : '#${dm.bestPlacement}',
              ),
              _GridTile(label: 'TOP-3 FINISHES', value: '${dm.top3}'),
              _GridTile(label: 'K/D', value: dm.kd.toStringAsFixed(2)),
              _GridTile(label: 'KILLS / MATCH', value: dm.killsPerMatch.toStringAsFixed(1)),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            "Riot doesn't record damage in Deathmatch, so ADR and HS% aren't available.",
            style: t.bodySmall?.copyWith(color: Palette.muted),
          ),
        ],
      ),
    );
  }

  Widget _buildPartialErrorBanner(BuildContext context, StatsView view) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(12),
      decoration: const ShapeDecoration(
        color: Palette.redWash,
        shape: CutCornerBorder(cut: 8, side: BorderSide(color: Palette.red)),
      ),
      child: Row(
        children: [
          const Icon(Icons.warning_amber_rounded, color: Palette.red, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Showing partial data (${view.loaded}/${view.total} matches loaded). ${describeError(view.error!)}',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Palette.bone),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRadarSection(BuildContext context, StatsSummary summary, int count) {
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 14, side: BorderSide(color: Palette.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('PERFORMANCE RADAR', style: t.labelSmall),
              const Spacer(),
              Text('$count MATCHES', style: t.labelSmall?.copyWith(color: Palette.muted)),
            ],
          ),
          const SizedBox(height: 12),
          Center(child: StatsRadar(summary: summary)),
          const SizedBox(height: 16),
          Row(
            children: [
              _QuickChip(label: 'WIN RATE', value: '${summary.winPct.round()}%'),
              const SizedBox(width: 8),
              _QuickChip(label: 'K/D RATIO', value: summary.kd.toStringAsFixed(2)),
              const SizedBox(width: 8),
              _QuickChip(label: 'HEADSHOT %', value: '${summary.hsPct.round()}%'),
              const SizedBox(width: 8),
              _QuickChip(label: 'ADR', value: '${summary.adr.round()}'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatGrid(BuildContext context, StatsSummary summary) {
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 14, side: BorderSide(color: Palette.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('SUMMARY STATS', style: t.labelSmall),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _GridTile(label: 'MATCHES', value: '${summary.matches}'),
              _GridTile(
                label: 'WIN - LOSS',
                value: '${summary.wins}W - ${summary.losses}L${summary.draws > 0 ? ' - ${summary.draws}D' : ''}',
              ),
              _GridTile(label: 'WIN %', value: '${summary.winPct.round()}%'),
              _GridTile(label: 'K / D / A', value: '${summary.kills}/${summary.deaths}/${summary.assists}'),
              _GridTile(label: 'K/D', value: summary.kd.toStringAsFixed(2)),
              _GridTile(label: 'KDA', value: summary.kda.toStringAsFixed(2)),
              _GridTile(label: 'HS%', value: '${summary.hsPct.round()}%'),
              _GridTile(label: 'ADR', value: '${summary.adr.round()}'),
              _GridTile(label: 'ACS', value: '${summary.acs.round()}'),
              _GridTile(label: 'KAST%', value: '${summary.kastPct.round()}%'),
              _GridTile(label: 'FK / ROUND', value: summary.fkPerRound.toStringAsFixed(2)),
              _GridTile(label: 'FD / ROUND', value: summary.fdPerRound.toStringAsFixed(2)),
              _GridTile(label: 'PLANTS', value: '${summary.plants}'),
              _GridTile(label: 'DEFUSES', value: '${summary.defuses}'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTrendSection(BuildContext context, List<MatchLine> lines) {
    final chronological = lines.reversed.toList();
    final acsSpots = <FlSpot>[];
    final hsSpots = <FlSpot>[];
    for (var i = 0; i < chronological.length; i++) {
      final s = StatsSummary.of([chronological[i]]);
      acsSpots.add(FlSpot(i.toDouble(), s.acs));
      hsSpots.add(FlSpot(i.toDouble(), s.hsPct));
    }

    final showAcs = _trendMetric == _TrendMetric.all || _trendMetric == _TrendMetric.acs;
    final showHs = _trendMetric == _TrendMetric.all || _trendMetric == _TrendMetric.hsPct;
    final maxVal = chronological.isEmpty
        ? 100.0
        : (_trendMetric == _TrendMetric.hsPct
            ? 100.0
            : acsSpots.fold<double>(100.0, (m, s) => s.y > m ? s.y : m) * 1.15);

    return _buildTrendCard(
      context,
      count: chronological.length,
      toggle: _SegmentedToggle<_TrendMetric>(
        options: const [
          (_TrendMetric.all, 'ALL'),
          (_TrendMetric.acs, 'ACS'),
          (_TrendMetric.hsPct, 'HS%'),
        ],
        selected: _trendMetric,
        onSelected: (m) => setState(() => _trendMetric = m),
      ),
      legend: [
        if (showAcs) (Palette.teal, 'ACS'),
        if (showHs) (Palette.red, 'HS%'),
      ],
      lineBars: [
        if (showAcs) _trendBar(acsSpots, Palette.teal),
        if (showHs) _trendBar(hsSpots, Palette.red),
      ],
      maxY: maxVal,
      leftLabel: (val) => '${val.toInt()}',
      tooltipLabel: (spot) => spot.bar.color == Palette.teal
          ? 'ACS ${spot.y.toStringAsFixed(2)}'
          : 'HS ${spot.y.toStringAsFixed(2)}%',
    );
  }

  Widget _buildDeathmatchTrendSection(BuildContext context, List<MatchLine> lines) {
    final chronological = lines.reversed.toList();
    final spots = <FlSpot>[];
    for (var i = 0; i < chronological.length; i++) {
      final m = chronological[i];
      final y = _dmTrendMetric == _DmTrendMetric.kills ? m.kills.toDouble() : StatsSummary.of([m]).kd;
      spots.add(FlSpot(i.toDouble(), y));
    }

    final isKills = _dmTrendMetric == _DmTrendMetric.kills;
    final color = isKills ? Palette.teal : Palette.red;
    final baseline = isKills ? 30.0 : 1.5;
    final maxVal = chronological.isEmpty
        ? baseline
        : spots.fold<double>(baseline, (m, s) => s.y > m ? s.y : m) * 1.15;

    return _buildTrendCard(
      context,
      count: chronological.length,
      toggle: _SegmentedToggle<_DmTrendMetric>(
        options: const [
          (_DmTrendMetric.kills, 'KILLS'),
          (_DmTrendMetric.kd, 'K/D'),
        ],
        selected: _dmTrendMetric,
        onSelected: (m) => setState(() => _dmTrendMetric = m),
      ),
      legend: [(color, isKills ? 'KILLS' : 'K/D')],
      lineBars: [_trendBar(spots, color)],
      maxY: maxVal,
      leftLabel: (val) => isKills ? '${val.toInt()}' : val.toStringAsFixed(1),
      tooltipLabel: (spot) =>
          isKills ? 'KILLS ${spot.y.toInt()}' : 'K/D ${spot.y.toStringAsFixed(2)}',
    );
  }

  LineChartBarData _trendBar(List<FlSpot> spots, Color color) => LineChartBarData(
        spots: spots,
        isCurved: true,
        color: color,
        barWidth: 2.5,
        dotData: FlDotData(show: spots.length <= 25),
      );

  Widget _buildTrendCard(
    BuildContext context, {
    required int count,
    required Widget toggle,
    required List<(Color, String)> legend,
    required List<LineChartBarData> lineBars,
    required double maxY,
    required String Function(double) leftLabel,
    required String Function(LineBarSpot) tooltipLabel,
  }) {
    final t = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 14, side: BorderSide(color: Palette.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('MATCH TRENDS', style: t.labelSmall),
              const Spacer(),
              toggle,
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (var i = 0; i < legend.length; i++) ...[
                if (i > 0) const SizedBox(width: 14),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: legend[i].$1, shape: BoxShape.circle),
                ),
                const SizedBox(width: 6),
                Text(legend[i].$2, style: t.labelSmall?.copyWith(fontSize: 10, color: legend[i].$1)),
              ],
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: 180,
            child: LineChart(
              LineChartData(
                minX: 0,
                maxX: (count - 1).clamp(0, double.infinity).toDouble(),
                minY: 0,
                maxY: maxY,
                lineTouchData: LineTouchData(
                  touchTooltipData: LineTouchTooltipData(
                    getTooltipColor: (_) => Palette.panelHigh,
                    getTooltipItems: (spots) => [
                      for (final spot in spots)
                        LineTooltipItem(
                          tooltipLabel(spot),
                          TextStyle(fontFamily: body, fontWeight: FontWeight.w700, color: spot.bar.color),
                        ),
                    ],
                  ),
                ),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (val) => const FlLine(color: Palette.line, strokeWidth: 1),
                ),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 34,
                      getTitlesWidget: (val, meta) => Text(
                        leftLabel(val),
                        style: const TextStyle(fontFamily: body, color: Palette.muted, fontSize: 10),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      interval: 1,
                      reservedSize: 22,
                      getTitlesWidget: (val, meta) => val == val.roundToDouble()
                          ? Text(
                              'M${val.toInt() + 1}',
                              style: const TextStyle(fontFamily: body, color: Palette.muted, fontSize: 10),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),
                borderData: FlBorderData(show: false),
                lineBarsData: lineBars,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAgentBreakdown(
    BuildContext context,
    List<MatchLine> lines,
    Catalog? catalog, {
    bool deathmatch = false,
  }) {
    final t = Theme.of(context).textTheme;
    final groupedAgents = groupBy(lines, (l) => l.agentId);
    final sorted = groupedAgents.entries.toList()
      ..sort((a, b) => b.value.matches.compareTo(a.value.matches));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 14, side: BorderSide(color: Palette.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('AGENT BREAKDOWN', style: t.labelSmall),
          const SizedBox(height: 12),
          Table(
            columnWidths: deathmatch
                ? const {
                    0: FlexColumnWidth(5),
                    1: FlexColumnWidth(2),
                    2: FlexColumnWidth(2),
                    3: FlexColumnWidth(2),
                  }
                : const {
                    0: FlexColumnWidth(4),
                    1: FlexColumnWidth(2),
                    2: FlexColumnWidth(2),
                    3: FlexColumnWidth(2),
                    4: FlexColumnWidth(2),
                    5: FlexColumnWidth(2),
                  },
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Palette.line))),
                children: [
                  const _TableHeader('AGENT'),
                  const _TableHeader('MATCHES'),
                  if (!deathmatch) const _TableHeader('WIN%'),
                  const _TableHeader('K/D'),
                  if (deathmatch) ...const [
                    _TableHeader('KILLS'),
                  ] else ...const [
                    _TableHeader('ACS'),
                    _TableHeader('HS%'),
                  ],
                ],
              ),
              for (final entry in sorted) ...[
                () {
                  final agent = catalog?.agents[entry.key];
                  final name = agent?.name.toUpperCase() ?? entry.key;
                  final s = entry.value;
                  return TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          children: [
                            if (agent?.icon case final icon?)
                              SkinImage(icon, width: 28, height: 28)
                            else
                              const Icon(Icons.person, size: 24, color: Palette.muted),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontFamily: display, fontSize: 13, letterSpacing: 0.8),
                              ),
                            ),
                          ],
                        ),
                      ),
                      _TableCell('${s.matches}'),
                      if (!deathmatch) _TableCell('${s.winPct.round()}%'),
                      _TableCell(s.kd.toStringAsFixed(2)),
                      if (deathmatch) ...[
                        _TableCell('${s.kills}'),
                      ] else ...[
                        _TableCell('${s.acs.round()}'),
                        _TableCell('${s.hsPct.round()}%'),
                      ],
                    ],
                  );
                }(),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMapBreakdown(
    BuildContext context,
    List<MatchLine> lines,
    Catalog? catalog, {
    bool deathmatch = false,
  }) {
    final t = Theme.of(context).textTheme;
    final groupedMaps = groupBy(lines, (l) => l.mapId);
    final sorted = groupedMaps.entries.toList()
      ..sort((a, b) => b.value.matches.compareTo(a.value.matches));

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: const ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 14, side: BorderSide(color: Palette.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('MAP BREAKDOWN', style: t.labelSmall),
          const SizedBox(height: 12),
          Table(
            columnWidths: const {
              0: FlexColumnWidth(5),
              1: FlexColumnWidth(2),
              2: FlexColumnWidth(2),
              3: FlexColumnWidth(2),
            },
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(
                decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Palette.line))),
                children: [
                  const _TableHeader('MAP'),
                  const _TableHeader('MATCHES'),
                  if (deathmatch) ...const [
                    _TableHeader('K/D'),
                    _TableHeader('KILLS'),
                  ] else ...const [
                    _TableHeader('WIN%'),
                    _TableHeader('K/D'),
                  ],
                ],
              ),
              for (final entry in sorted) ...[
                () {
                  final gMap = catalog?.maps[entry.key];
                  final name = gMap?.name.toUpperCase() ?? entry.key.split('/').last.toUpperCase();
                  final s = entry.value;
                  return TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          name,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontFamily: display, fontSize: 13, letterSpacing: 0.8),
                        ),
                      ),
                      _TableCell('${s.matches}'),
                      if (deathmatch) ...[
                        _TableCell(s.kd.toStringAsFixed(2)),
                        _TableCell('${s.kills}'),
                      ] else ...[
                        _TableCell('${s.winPct.round()}%'),
                        _TableCell(s.kd.toStringAsFixed(2)),
                      ],
                    ],
                  );
                }(),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ViewToggle extends StatelessWidget {
  const _ViewToggle({required this.selected, required this.onSelect});
  final CareerView selected;
  final ValueChanged<CareerView> onSelect;

  @override
  Widget build(BuildContext context) {
    Widget segment(String label, CareerView view) {
      final active = selected == view;
      return Expanded(
        child: Semantics(
          button: true,
          selected: active,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onSelect(view),
            child: Container(
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: active ? Palette.panelHigh : Palette.panel,
                border: Border(
                  bottom: BorderSide(
                    color: active ? Palette.red : Colors.transparent,
                    width: 2.5,
                  ),
                ),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontFamily: display,
                  fontSize: 15,
                  letterSpacing: 1.4,
                  color: active ? Palette.bone : Palette.muted,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      decoration: const BoxDecoration(
        color: Palette.panel,
        border: Border(
          top: BorderSide(color: Palette.line),
          bottom: BorderSide(color: Palette.line),
        ),
      ),
      child: Row(
        children: [
          segment('MATCHES', CareerView.matches),
          segment('STATS', CareerView.stats),
        ],
      ),
    );
  }
}

class _QuickChip extends StatelessWidget {
  const _QuickChip({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: const ShapeDecoration(
          color: Palette.panelHigh,
          shape: CutCornerBorder(cut: 8),
        ),
        child: Column(
          children: [
            FittedBox(
              child: Text(value, style: const TextStyle(fontFamily: display, fontSize: 20, color: Palette.bone)),
            ),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontFamily: body, fontSize: 9, color: Palette.muted)),
          ],
        ),
      ),
    );
  }
}

class _GridTile extends StatelessWidget {
  const _GridTile({required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.of(context).size.width - 64) / 3;
    return Container(
      width: width.clamp(90, 140),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: const ShapeDecoration(
        color: Palette.panelHigh,
        shape: CutCornerBorder(cut: 8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontFamily: body, fontSize: 9, color: Palette.muted)),
          const SizedBox(height: 4),
          FittedBox(
            child: Text(value, style: const TextStyle(fontFamily: display, fontSize: 18, color: Palette.bone)),
          ),
        ],
      ),
    );
  }
}

class _TableHeader extends StatelessWidget {
  const _TableHeader(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Text(title, style: const TextStyle(fontFamily: body, fontSize: 10, color: Palette.muted)),
    );
  }
}

class _TableCell extends StatelessWidget {
  const _TableCell(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(text, style: const TextStyle(fontFamily: display, fontSize: 13, color: Palette.bone)),
    );
  }
}

class _SegmentedToggle<T> extends StatelessWidget {
  const _SegmentedToggle({
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    Widget button(T metric, String label) {
      final isSel = selected == metric;
      return GestureDetector(
        onTap: () => onSelected(metric),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: ShapeDecoration(
            color: isSel ? Palette.red : Palette.panelHigh,
            shape: const CutCornerBorder(cut: 4),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: display,
              fontSize: 10,
              letterSpacing: 0.8,
              color: isSel ? Colors.white : Palette.muted,
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          button(options[i].$1, options[i].$2),
        ],
      ],
    );
  }
}
