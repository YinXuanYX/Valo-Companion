import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import '../shop/model.dart';
import '../shop/ownership.dart';
import 'flip_card.dart';
import 'images.dart';
import 'skin_inspector.dart';
import 'theme.dart';
import 'ui.dart';

/// "8d 15h", "3h 12m", "45m".
String timeLeft(DateTime until) {
  final d = until.difference(DateTime.now());
  if (d.isNegative) return 'ended';
  if (d.inDays > 0) return '${d.inDays}d ${d.inHours % 24}h';
  if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes % 60}m';
  return '${math.max(1, d.inMinutes)}m';
}

/// A small dark capsule with a clock, for countdowns.
class TimerPill extends StatelessWidget {
  const TimerPill({super.key, required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: const ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 6, side: BorderSide(color: Palette.line)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.timer_outlined, size: 14, color: Palette.muted),
        const SizedBox(width: 6),
        Text(
          label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                fontSize: 13,
                letterSpacing: 0.8,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
      ]),
    );
  }
}

const kindLabels = {
  ItemKind.skin: 'Skin',
  ItemKind.chroma: 'Variant',
  ItemKind.buddy: 'Gun buddy',
  ItemKind.card: 'Player card',
  ItemKind.spray: 'Spray',
  ItemKind.title: 'Title',
  ItemKind.flex: 'Flex',
  ItemKind.other: 'Item',
};

/// A featured bundle: its banner art, the total, and a strip of what's inside.
class BundleSection extends StatelessWidget {
  const BundleSection({super.key, required this.bundle, required this.catalog, this.ownership = ShopOwnership.none});
  final FeaturedBundle bundle;
  final Catalog? catalog;
  final ShopOwnership ownership;

  static final _patchPattern = RegExp(r'release-(\d+\.\d+)');

  String _missingBundleNote(String clientVersion) {
    final patch = _patchPattern.firstMatch(clientVersion)?.group(1);
    final source = patch == null ? 'valorant-api.com' : 'valorant-api.com (patch $patch)';
    return "$source hasn't added this bundle yet. Its name and art appear here once it does.";
  }

  @override
  Widget build(BuildContext context) {
    final catalog = this.catalog;
    final art = catalog?.bundles[bundle.assetId];
    final t = Theme.of(context).textTheme;
    final pct = bundle.totalBase == 0 ? 0 : (100 * (bundle.totalBase - bundle.totalDiscounted) / bundle.totalBase).round();
    final ownedCount = ownedItemCount(bundle, ownership);
    final ownedState = bundleOwnership(bundle, ownership);
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: const CutCornerBorder(cut: 18, side: BorderSide(color: Palette.line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 180,
          child: Stack(fit: StackFit.expand, children: [
            if (catalog != null && art == null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 42, 20, 50),
                child: Center(
                  child: Text(
                    _missingBundleNote(catalog.clientVersion),
                    textAlign: TextAlign.center,
                    style: t.bodySmall,
                  ),
                ),
              )
            else ...[
              SkinImage(art?.banner, width: double.infinity, height: 180, fit: BoxFit.cover),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: [0.35, 1],
                    colors: [Colors.transparent, Palette.panel],
                  ),
                ),
              ),
            ],
            Positioned(
              left: 14,
              right: 14,
              top: 12,
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                const Tag('FEATURED', color: Palette.red),
                if (ownedState == BundleOwnership.all)
                  const Tag(OwnedLabel.text, color: Palette.success, foreground: Palette.ink)
                else ...[
                  if (pct > 0) Tag('-$pct%', color: Palette.bone, foreground: Palette.ink),
                  if (ownedState == BundleOwnership.partial)
                    Tag('$ownedCount/${bundle.items.length} ${OwnedLabel.text}', color: Palette.success, foreground: Palette.ink),
                ],
              ]),
            ),
            Positioned(
              left: 14,
              right: 14,
              bottom: 6,
              child: Text(
                (art?.name ?? 'New bundle').toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.displaySmall,
              ),
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 12),
          child: Row(children: [
            VpPrice(price: bundle.totalDiscounted, base: bundle.totalBase, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                const Icon(Icons.timer_outlined, size: 14, color: Palette.muted),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    [timeLeft(bundle.expiresAt), if (bundle.wholesaleOnly) 'bundle only'].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.bodySmall,
                  ),
                ),
              ]),
            ),
          ]),
        ),
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            itemCount: bundle.items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) => _BundleItemTile(item: bundle.items[i], catalog: catalog, ownership: ownership),
          ),
        ),
      ]),
    );
  }
}

class _BundleItemTile extends StatelessWidget {
  const _BundleItemTile({required this.item, required this.catalog, required this.ownership});
  final BundleItem item;
  final Catalog? catalog;
  final ShopOwnership ownership;

  @override
  Widget build(BuildContext context) {
    final catalog = this.catalog;
    final shown = catalog == null ? null : describeItem(catalog, item.kind, item.itemId);
    final skin = item.kind == ItemKind.skin ? catalog?.skins[catalog.levelToSkin[SkinLevelId(item.itemId)]] : null;
    final owned = ownership.owns(item.kind, item.itemId);
    final t = Theme.of(context).textTheme;
    final accent = skin?.tier == null ? Palette.line : Color(skin!.tier!.argb).withValues(alpha: owned ? 0.3 : 0.6);
    final art = SkinImage(shown?.icon, width: 116, height: 52);
    return Pressable(
      onTap: skin == null
          ? null
          : () => showSkinInspector(
                context,
                skin,
                catalog!,
                priceVp: owned ? null : item.discountedPrice,
                owned: ownership.skin(skin),
              ),
      child: Container(
        width: 132,
        padding: const EdgeInsets.all(8),
        decoration: ShapeDecoration(
          color: Palette.panelHigh,
          shape: CutCornerBorder(cut: 10, side: BorderSide(color: accent)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: Center(child: owned ? Opacity(opacity: 0.45, child: art) : art)),
          Text(
            shown?.name ?? 'New ${kindLabels[item.kind]!.toLowerCase()}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.labelMedium?.copyWith(letterSpacing: 0.3),
          ),
          Text(
            kindLabels[item.kind]!.toUpperCase() + (item.amount > 1 ? ' ×${item.amount}' : ''),
            style: t.labelSmall?.copyWith(fontSize: 9),
          ),
          const SizedBox(height: 4),
          owned ? const OwnedLabel(size: 12) : VpPrice(price: item.discountedPrice, base: item.basePrice, size: 12),
        ]),
      ),
    );
  }
}
