import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../loadout/loadout_controller.dart';
import '../loadout/model.dart';
import 'images.dart';
import 'riot_tab.dart';
import 'skin_inspector.dart';

class LoadoutTab extends ConsumerWidget {
  const LoadoutTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(catalogProvider).value;
    return SignInGate(
      what: 'loadout',
      child: ResourceView(
        value: ref.watch(loadoutProvider),
        onRefresh: () => refreshResource(context, ref.read(loadoutProvider.notifier)),
        builder: (loadout) => catalog == null
            ? const Center(child: CircularProgressIndicator())
            : _LoadoutView(loadout: loadout, catalog: catalog),
      ),
    );
  }
}

class _LoadoutView extends StatelessWidget {
  const _LoadoutView({required this.loadout, required this.catalog});
  final Loadout loadout;
  final Catalog catalog;

  @override
  Widget build(BuildContext context) {
    final rows = loadoutRows(loadout, catalog);
    final card = loadout.cardId == null ? null : catalog.cards[loadout.cardId];
    final title = loadout.titleId == null ? null : catalog.titles[loadout.titleId];
    final t = Theme.of(context).textTheme;
    return ListView(padding: const EdgeInsets.all(12), children: [
      Card(
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          SizedBox(height: 110, child: SkinImage(card?.icon, width: double.infinity, height: 110, fit: BoxFit.cover)),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 20, 12, 8),
              decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87]),
              ),
              child: Row(children: [
                Expanded(
                  child: Text(
                    title?.name.isNotEmpty == true ? title!.name : (card?.name ?? 'Player card'),
                    style: t.titleMedium?.copyWith(color: Colors.white),
                  ),
                ),
                if (loadout.accountLevel != null)
                  Text('Level ${loadout.accountLevel}', style: t.labelLarge?.copyWith(color: Colors.white)),
              ]),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 1.25,
        children: [for (final r in rows) _GunTile(row: r, catalog: catalog)],
      ),
    ]);
  }
}

class _GunTile extends StatelessWidget {
  const _GunTile({required this.row, required this.catalog});
  final LoadoutRow row;
  final Catalog catalog;

  @override
  Widget build(BuildContext context) {
    final tier = row.skin?.tier;
    final accent = tier == null ? Theme.of(context).colorScheme.outlineVariant : Color(tier.argb);
    final t = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: accent)),
      child: InkWell(
        onTap: row.skin == null ? null : () => showSkinInspector(context, row.skin!, catalog),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(row.weapon?.name ?? 'Weapon', style: t.labelMedium)),
              if (row.buddy != null) SkinImage(row.buddy!.icon, width: 24, height: 24),
            ]),
            Expanded(child: Center(child: SkinImage(row.image, width: 150, height: 60))),
            Text(row.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.bodySmall),
          ]),
        ),
      ),
    );
  }
}
