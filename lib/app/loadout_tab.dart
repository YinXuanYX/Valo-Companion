import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../loadout/loadout_controller.dart';
import '../loadout/model.dart';
import 'images.dart';
import 'riot_tab.dart';
import 'skin_inspector.dart';
import 'theme.dart';
import 'ui.dart';

class LoadoutTab extends ConsumerWidget {
  const LoadoutTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(catalogProvider).value;
    return SignInGate(
      what: 'loadout',
      icon: Icons.backpack,
      child: ResourceView(
        value: ref.watch(loadoutProvider),
        onRefresh: () async {
          await refreshResource(context, ref.read(loadoutProvider.notifier));
          if (!context.mounted) return;
          final loadout = ref.read(loadoutProvider).value;
          final latestCatalog = ref.read(catalogProvider).value;
          final missing = loadout != null && latestCatalog != null && hasUnresolvedLoadout(loadout, latestCatalog);
          await ref.read(catalogProvider.notifier).refresh(force: missing);
        },
        builder: (loadout) {
          if (catalog == null) return const Center(child: CircularProgressIndicator());
          if (hasUnresolvedLoadout(loadout, catalog)) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted) ref.read(catalogProvider.notifier).resyncIfNeeded();
            });
          }
          return _LoadoutView(loadout: loadout, catalog: catalog);
        },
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
    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 32), children: [
      Entrance(
        child: Container(
          height: 120,
          clipBehavior: Clip.antiAlias,
          decoration: const ShapeDecoration(
            color: Palette.panel,
            shape: CutCornerBorder(cut: 16, side: BorderSide(color: Palette.line)),
          ),
          child: Stack(fit: StackFit.expand, children: [
            SkinImage(card?.icon, width: double.infinity, height: 120, fit: BoxFit.cover),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xE60F1923), Color(0x000F1923)], stops: [0.15, 0.8]),
              ),
            ),
            Positioned(
              left: 16,
              top: 0,
              bottom: 0,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('EQUIPPED', style: t.labelSmall),
                const SizedBox(height: 4),
                Text(
                  (title?.name.isNotEmpty == true ? title!.name : (card?.name ?? 'Player card')).toUpperCase(),
                  style: t.headlineMedium,
                ),
              ]),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 20),
      const Entrance(index: 1, child: SectionTitle('Collection')),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.3,
        children: [for (final (i, r) in rows.indexed) Entrance(index: 2 + i, child: _GunTile(row: r, catalog: catalog))],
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
    final accent = tier == null ? Palette.muted : Color(tier.argb);
    final t = Theme.of(context).textTheme;
    return Pressable(
      onTap: row.skin == null ? null : () => showSkinInspector(context, row.skin!, catalog),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          shape: CutCornerBorder(cut: 12, side: BorderSide(color: tier == null ? Palette.line : accent.withValues(alpha: 0.45))),
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Color.lerp(accent, Palette.panel, tier == null ? 0.9 : 0.7)!, Palette.panel],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text((row.weapon?.name ?? 'Weapon').toUpperCase(), style: t.labelSmall)),
              if (row.buddy != null) SkinImage(row.buddy!.icon, width: 22, height: 22),
            ]),
            Expanded(child: Center(child: SkinImage(row.image, width: double.infinity, height: 56))),
            Text(row.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelMedium?.copyWith(letterSpacing: 0.3)),
          ]),
        ),
      ),
    );
  }
}
