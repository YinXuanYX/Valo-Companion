import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../owned/model.dart';
import '../owned/owned_controller.dart';
import 'images.dart';
import 'riot_tab.dart';
import 'skin_inspector.dart';

const categoryLabels = {
  WeaponCategory.sidearm: 'Sidearms',
  WeaponCategory.smg: 'SMGs',
  WeaponCategory.shotgun: 'Shotguns',
  WeaponCategory.rifle: 'Rifles',
  WeaponCategory.sniper: 'Snipers',
  WeaponCategory.heavy: 'Heavies',
  WeaponCategory.melee: 'Melee',
};

enum OwnedSort { rarity, name }

/// Owned skins after the weapon filter and sort. Rarity sorts highest tier first, then by name.
List<OwnedSkin> filterOwned(List<OwnedSkin> all, Catalog catalog, {WeaponCategory? category, required OwnedSort sort}) {
  final rows = [
    for (final o in all)
      if (category == null || catalog.weapons[o.skin.weapon]?.category == category) o,
  ];
  int byName(OwnedSkin a, OwnedSkin b) => a.skin.name.compareTo(b.skin.name);
  rows.sort(switch (sort) {
    OwnedSort.name => byName,
    OwnedSort.rarity => (a, b) {
        final r = (b.skin.tier?.rank ?? -1).compareTo(a.skin.tier?.rank ?? -1);
        return r != 0 ? r : byName(a, b);
      },
  });
  return rows;
}

class OwnedTab extends ConsumerStatefulWidget {
  const OwnedTab({super.key});

  @override
  ConsumerState<OwnedTab> createState() => _OwnedTabState();
}

class _OwnedTabState extends ConsumerState<OwnedTab> {
  WeaponCategory? _category;
  OwnedSort _sort = OwnedSort.rarity;

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(catalogProvider).value;
    return SignInGate(
      what: 'owned skins',
      child: ResourceView(
        value: ref.watch(ownedProvider),
        onRefresh: () => refreshResource(context, ref.read(ownedProvider.notifier)),
        builder: (owned) {
          if (catalog == null) return const Center(child: CircularProgressIndicator());
          final all = ownedSkins(owned, catalog);
          final rows = filterOwned(all, catalog, category: _category, sort: _sort);
          return ListView.builder(
            itemCount: rows.length + 1,
            itemBuilder: (context, i) => i == 0 ? _header(context, all.length, rows.length) : _row(context, rows[i - 1], catalog),
          );
        },
      ),
    );
  }

  Widget _header(BuildContext context, int total, int shown) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(_category == null ? '$total owned skins' : '$shown of $total owned skins', style: t.titleMedium),
          const Spacer(),
          SegmentedButton<OwnedSort>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: OwnedSort.rarity, label: Text('Rarity')),
              ButtonSegment(value: OwnedSort.name, label: Text('A–Z')),
            ],
            selected: {_sort},
            onSelectionChanged: (s) => setState(() => _sort = s.first),
          ),
        ]),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final c in [null, ...WeaponCategory.values])
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(c == null ? 'All' : categoryLabels[c]!),
                  selected: _category == c,
                  onSelected: (_) => setState(() => _category = c),
                ),
              ),
          ]),
        ),
      ]),
    );
  }

  Widget _row(BuildContext context, OwnedSkin o, Catalog catalog) {
    final s = o.skin;
    final tier = s.tier;
    final upgrades = [
      if (s.levels.length > 1) 'Lv ${o.levelsOwned.length}/${s.levels.length}',
      if (s.chromas.length > 1) '${o.chromasOwned.length}/${s.chromas.length} variants',
    ].join(' · ');
    return ListTile(
      onTap: () => showSkinInspector(context, s, catalog, owned: o),
      leading: SkinImage(s.icon, width: 96, height: 48),
      title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text([catalog.weapons[s.weapon]?.name ?? '', if (upgrades.isNotEmpty) upgrades].join(' · ')),
      trailing: Text(
        tier?.name ?? 'Standard',
        style: TextStyle(color: tier == null ? null : Color(tier.argb), fontWeight: FontWeight.w600),
      ),
    );
  }
}
