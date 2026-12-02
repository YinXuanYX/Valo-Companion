import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../catalog/query.dart';
import '../collection/history.dart';
import '../collection/wishlist.dart';
import '../owned/model.dart';
import '../owned/owned_controller.dart';
import '../riot/cached_resource.dart';
import 'accessory_preview.dart';
import 'diag.dart';
import 'riot_tab.dart' show refreshResource;
import 'images.dart';
import 'labels.dart';
import 'skin_inspector.dart';
import 'skin_row.dart';
import 'theme.dart';
import 'ui.dart';

/// Every skin in the game, offline: search, weapon and tier filters, rarity or A–Z sort, and owned badges when
/// signed in. A switch at the top browses player cards, sprays and flex items instead.
class CatalogTab extends ConsumerWidget {
  const CatalogTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(catalogProvider)) {
      AsyncData(:final value) => _CatalogView(value),
      AsyncError(:final error) => EmptyState(
          icon: Icons.cloud_off,
          title: 'Catalog unavailable',
          message: [
            "Couldn't download the skin catalog. Check your connection.",
            if (diagEnabled) '$error'.split('\n').first,
          ].join('\n'),
          action: FilledButton(onPressed: () => ref.invalidate(catalogProvider), child: const Text('RETRY')),
        ),
      _ => EmptyState(
          icon: Icons.auto_stories,
          title: 'Loading catalog',
          message: 'Downloading every skin once. After this it works offline.',
          action: const SizedBox(width: 160, child: LinearProgressIndicator()),
        ),
    };
  }
}

class _CatalogView extends ConsumerStatefulWidget {
  const _CatalogView(this.catalog);
  final Catalog catalog;

  @override
  ConsumerState<_CatalogView> createState() => _CatalogViewState();
}

class _CatalogViewState extends ConsumerState<_CatalogView> {
  CatalogFilter _filter = const CatalogFilter();
  final _search = TextEditingController();

  /// Null browses skins.
  AccessoryKind? _kind;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _set(CatalogFilter f) => setState(() => _filter = f);

  void _browse(AccessoryKind? kind) {
    _search.clear();
    setState(() {
      _kind = kind;
      _filter = _filter.copyWith(search: '');
    });
  }

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    if (_kind case final kind?) return _accessories(context, catalog, kind);
    final signedIn = ref.watch(authProvider) is SignedIn;
    final owned = signedIn ? ref.watch(ownedProvider).value : null;
    final ownedList = owned == null ? null : ownedSkins(owned, catalog);
    final ownedIds = ownedList?.map((o) => o.skin.id).toSet();
    final ownedBySkin = {for (final o in ownedList ?? const <OwnedSkin>[]) o.skin.id: o};
    final wishlist = ref.watch(wishlistProvider).value ?? const {};
    final seen = ref.watch(shopHistoryProvider).value?.sightings(catalog) ?? const {};
    final skins = queryCatalog(catalog, _filter, ownedSkins: ownedIds, wishlist: wishlist);

    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (n is ScrollStartNotification) frameStatsStart();
        if (n is ScrollEndNotification) frameStatsReport('catalog scroll');
        return false;
      },
      child: _pullToRefresh(signedIn ? ref.read(ownedProvider.notifier) : null, CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
        SliverToBoxAdapter(child: _filters(context, catalog, skins.length, ownedIds != null)),
        SliverFixedExtentList(
          itemExtent: SkinRow.extent,
          delegate: SliverChildBuilderDelegate(
            childCount: skins.length,
            (context, i) => _row(context, skins[i], catalog, ownedIds, ownedBySkin[skins[i].id],
                starred: wishlist.contains(skins[i].id), seen: seen[skins[i].id]?.total ?? 0),
          ),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
      ])),
    );
  }

  Widget _accessories(BuildContext context, Catalog catalog, AccessoryKind kind) {
    final signedIn = ref.watch(authProvider) is SignedIn;
    final owned = signedIn ? ref.watch(ownedAccessoriesProvider).value?.byKind[kind] : null;
    final items = queryAccessories(catalog, kind, _filter.search, owned: owned, filter: _filter.owned);
    final (label, plural) = _kindNames[kind]!;
    return _pullToRefresh(signedIn ? ref.read(ownedAccessoriesProvider.notifier) : null, CustomScrollView(physics: const AlwaysScrollableScrollPhysics(), slivers: [
      SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            _kindPicker(),
            const SizedBox(height: 8),
            _searchField('Search ${plural.toLowerCase()}'),
            const SizedBox(height: 8),
            Row(children: [
              _count(context, items.length, items.length == 1 ? label : plural),
              const Spacer(),
              if (owned != null) _ownedPicker(),
            ]),
          ]),
        ),
      ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        sliver: SliverGrid(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            // A card's portrait crop is about 2:5; sprays and flex art are square.
            childAspectRatio: kind == AccessoryKind.cards ? 0.45 : 0.75,
          ),
          delegate: SliverChildBuilderDelegate(
            childCount: items.length,
            (context, i) => AccessoryTile(item: items[i], label: label, owned: owned?.contains(items[i].id) ?? false),
          ),
        ),
      ),
    ]));
  }

  Widget _pullToRefresh(CachedResource<Object>? owned, Widget scrollView) => RefreshIndicator(
        color: Palette.red,
        backgroundColor: Palette.panelHigh,
        onRefresh: () async {
          await ref.read(catalogProvider.notifier).refresh(force: true);
          if (owned != null && mounted) await refreshResource(context, owned);
        },
        child: scrollView,
      );

  Widget _ownedPicker() => SegmentedButton<OwnedFilter>(
        showSelectedIcon: false,
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        segments: const [
          ButtonSegment(value: OwnedFilter.all, label: Text('ALL')),
          ButtonSegment(value: OwnedFilter.owned, label: Text('OWNED')),
          ButtonSegment(value: OwnedFilter.unowned, label: Text('NEW')),
        ],
        selected: {_filter.owned},
        onSelectionChanged: (s) => _set(_filter.copyWith(owned: s.first)),
      );

  static const _kindNames = {
    AccessoryKind.cards: ('Player card', 'Player cards'),
    AccessoryKind.sprays: ('Spray', 'Sprays'),
    AccessoryKind.flex: ('Flex', 'Flex'),
  };

  Widget _kindPicker() => SizedBox(
        width: double.infinity,
        child: SegmentedButton<AccessoryKind?>(
          showSelectedIcon: false,
          style: const ButtonStyle(visualDensity: VisualDensity.compact),
          segments: const [
            ButtonSegment(value: null, label: Text('SKINS')),
            ButtonSegment(value: AccessoryKind.cards, label: Text('CARDS')),
            ButtonSegment(value: AccessoryKind.sprays, label: Text('SPRAYS')),
            ButtonSegment(value: AccessoryKind.flex, label: Text('FLEX')),
          ],
          selected: {_kind},
          onSelectionChanged: (s) => _browse(s.first),
        ),
      );

  Widget _searchField(String hint) => TextField(
        controller: _search,
        decoration: InputDecoration(
          hintText: hint,
          prefixIcon: const Icon(Icons.search),
          isDense: true,
          suffixIcon: _filter.search.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear),
                  onPressed: () {
                    _search.clear();
                    _set(_filter.copyWith(search: ''));
                  },
                ),
        ),
        onChanged: (v) => _set(_filter.copyWith(search: v)),
      );

  static Widget _count(BuildContext context, int count, String noun) {
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text('$count', style: t.titleLarge),
      Text(noun.toUpperCase(), style: t.labelSmall?.copyWith(fontSize: 9)),
    ]);
  }

  Widget _filters(BuildContext context, Catalog catalog, int count, bool canFilterOwned) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        _kindPicker(),
        const SizedBox(height: 8),
        _searchField('Search skins, e.g. Kuronami, Prime, Vandal'),
        const SizedBox(height: 8),
        _chipRow([
          for (final c in [null, ...WeaponCategory.values])
            ChoiceChip(
              label: Text(c == null ? 'All weapons' : categoryLabels[c]!),
              selected: _filter.category == c,
              onSelected: (_) => _set(_filter.copyWith(category: () => c)),
            ),
        ]),
        const SizedBox(height: 4),
        _chipRow([
          for (final tier in catalog.tiers.reversed)
            FilterChip(
              avatar: SkinImage(tier.icon, width: 18, height: 18),
              label: Text(tier.name),
              selectedColor: Color(tier.argb).withValues(alpha: 0.35),
              selected: _filter.tierRanks.contains(tier.rank),
              onSelected: (on) => _set(_filter.copyWith(
                tierRanks: on ? {..._filter.tierRanks, tier.rank} : ({..._filter.tierRanks}..remove(tier.rank)),
              )),
            ),
          FilterChip(
            label: const Text('Standard'),
            selected: _filter.includeStandard,
            onSelected: (on) => _set(_filter.copyWith(includeStandard: on)),
          ),
        ]),
        const SizedBox(height: 4),
        Row(children: [
          _count(context, count, count == 1 ? 'Skin' : 'Skins'),
          const SizedBox(width: 8),
          // Scrolls rather than overflows on narrow phones.
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              reverse: true,
              child: Row(children: [
                FilterChip(
                  avatar: Icon(Icons.star, size: 16, color: _filter.wishlistOnly ? Colors.white : Palette.red),
                  label: const Text('Wishlist'),
                  visualDensity: VisualDensity.compact,
                  selected: _filter.wishlistOnly,
                  onSelected: (on) => _set(_filter.copyWith(wishlistOnly: on)),
                ),
                if (canFilterOwned) ...[
                  const SizedBox(width: 6),
                  _ownedPicker(),
                ],
              ]),
            ),
          ),
          PopupMenuButton<CatalogSort>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort),
            initialValue: _filter.sort,
            onSelected: (s) => _set(_filter.copyWith(sort: s)),
            itemBuilder: (_) => const [
              PopupMenuItem(value: CatalogSort.rarityHighFirst, child: Text('Rarity: highest first')),
              PopupMenuItem(value: CatalogSort.rarityLowFirst, child: Text('Rarity: lowest first')),
              PopupMenuItem(value: CatalogSort.name, child: Text('Name A–Z')),
            ],
          ),
        ]),
      ]),
    );
  }

  static Widget _chipRow(List<Widget> chips) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [for (final c in chips) Padding(padding: const EdgeInsets.only(right: 6), child: c)]),
      );

  Widget _row(BuildContext context, Skin s, Catalog catalog, Set<SkinId>? ownedIds, OwnedSkin? owned,
      {required bool starred, required int seen}) {
    return SkinRow(
      skin: s,
      detail: [catalog.weapons[s.weapon]?.name ?? '', s.tier?.name ?? 'Standard', if (seen > 0) 'seen $seen×'].join(' · '),
      owned: ownedIds?.contains(s.id) ?? false,
      starred: starred,
      onStar: () => ref.read(wishlistProvider.notifier).toggle(s.id).ignore(),
      onTap: () => showSkinInspector(context, s, catalog, owned: owned),
    );
  }
}
