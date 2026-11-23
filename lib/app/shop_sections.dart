import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import '../shop/model.dart';
import 'images.dart';
import 'skin_inspector.dart';

/// "8d 15h", "3h 12m", "45m".
String timeLeft(DateTime until) {
  final d = until.difference(DateTime.now());
  if (d.isNegative) return 'ended';
  if (d.inDays > 0) return '${d.inDays}d ${d.inHours % 24}h';
  if (d.inHours > 0) return '${d.inHours}h ${d.inMinutes % 60}m';
  return '${math.max(1, d.inMinutes)}m';
}

String vp(int n) => '${n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',')} VP';

const _kindLabel = {
  ItemKind.skin: 'Skin',
  ItemKind.chroma: 'Variant',
  ItemKind.buddy: 'Gun buddy',
  ItemKind.card: 'Player card',
  ItemKind.spray: 'Spray',
  ItemKind.title: 'Title',
  ItemKind.other: 'Item',
};

/// Old price struck through next to the new one, or just the price when there is no discount.
class PriceLine extends StatelessWidget {
  const PriceLine({super.key, required this.base, required this.price, this.color});
  final int base, price;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (price < base)
        Text(vp(base), style: t.bodySmall?.copyWith(decoration: TextDecoration.lineThrough)),
      Text(price == 0 && base > 0 ? 'Free' : vp(price), style: t.labelLarge?.copyWith(color: color)),
    ]);
  }
}

class BundleSection extends StatelessWidget {
  const BundleSection({super.key, required this.bundle, required this.catalog});
  final FeaturedBundle bundle;
  final Catalog? catalog;

  @override
  Widget build(BuildContext context) {
    final catalog = this.catalog;
    final art = catalog?.bundles[bundle.assetId];
    final t = Theme.of(context).textTheme;
    final pct = bundle.totalBase == 0 ? 0 : (100 * (bundle.totalBase - bundle.totalDiscounted) / bundle.totalBase).round();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Stack(children: [
          SizedBox(height: 140, child: SkinImage(art?.banner, width: double.infinity, height: 140, fit: BoxFit.cover)),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 24, 12, 8),
              decoration: const BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, Colors.black87]),
              ),
              child: Text(art?.name ?? 'New bundle', style: t.titleLarge?.copyWith(color: Colors.white)),
            ),
          ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Row(children: [
            Expanded(child: PriceLine(base: bundle.totalBase, price: bundle.totalDiscounted)),
            if (pct > 0) Chip(label: Text('-$pct%'), visualDensity: VisualDensity.compact),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            ['Ends in ${timeLeft(bundle.expiresAt)}', if (bundle.wholesaleOnly) 'bundle only'].join(' · '),
            style: t.bodySmall,
          ),
        ),
        for (final item in bundle.items) _BundleItemRow(item: item, catalog: catalog),
        const SizedBox(height: 6),
      ]),
    );
  }
}

class _BundleItemRow extends StatelessWidget {
  const _BundleItemRow({required this.item, required this.catalog});
  final BundleItem item;
  final Catalog? catalog;

  @override
  Widget build(BuildContext context) {
    final catalog = this.catalog;
    final shown = catalog == null ? null : describeItem(catalog, item.kind, item.itemId);
    final skin = item.kind == ItemKind.skin ? catalog?.skins[catalog.levelToSkin[SkinLevelId(item.itemId)]] : null;
    return ListTile(
      dense: true,
      onTap: skin == null ? null : () => showSkinInspector(context, skin, catalog!, priceVp: item.discountedPrice),
      leading: SkinImage(shown?.icon, width: 64, height: 40),
      title: Text(shown?.name ?? 'New ${_kindLabel[item.kind]!.toLowerCase()}', maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(_kindLabel[item.kind]! + (item.amount > 1 ? ' ×${item.amount}' : '')),
      trailing: PriceLine(base: item.basePrice, price: item.discountedPrice),
    );
  }
}

class NightMarketSection extends StatelessWidget {
  const NightMarketSection({super.key, required this.market, required this.catalog});
  final NightMarket market;
  final Catalog? catalog;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Text('Night Market', style: Theme.of(context).textTheme.titleMedium),
        const Spacer(),
        Text('Ends in ${timeLeft(market.expiresAt)}', style: Theme.of(context).textTheme.bodySmall),
      ]),
      const SizedBox(height: 8),
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 0.95,
        children: [for (final o in market.offers) _NightCard(offer: o, catalog: catalog)],
      ),
    ]);
  }
}

/// Starts face down when Riot hasn't marked it seen; tapping flips it. Local only: nothing is sent to Riot.
class _NightCard extends StatefulWidget {
  const _NightCard({required this.offer, required this.catalog});
  final NightMarketOffer offer;
  final Catalog? catalog;

  @override
  State<_NightCard> createState() => _NightCardState();
}

class _NightCardState extends State<_NightCard> {
  late bool _revealed = widget.offer.seen;

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    final skin = catalog?.skins[catalog.levelToSkin[widget.offer.offerId]];
    final tier = skin?.tier;
    final accent = tier == null ? Theme.of(context).colorScheme.outlineVariant : Color(tier.argb);
    final t = Theme.of(context).textTheme;

    final front = Padding(
      key: const ValueKey('front'),
      padding: const EdgeInsets.all(10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Align(
          alignment: Alignment.topRight,
          child: Text('-${widget.offer.discountPercent}%', style: t.labelLarge?.copyWith(color: accent)),
        ),
        Expanded(child: Center(child: SkinImage(skin?.icon, width: 150, height: 70))),
        Text(skin?.name ?? 'New skin', maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleSmall),
        PriceLine(base: widget.offer.basePrice, price: widget.offer.price, color: accent),
      ]),
    );
    const back = Center(
      key: ValueKey('back'),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.nights_stay_outlined, size: 40),
        SizedBox(height: 8),
        Text('Tap to reveal'),
      ]),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: accent, width: 1.5)),
      child: InkWell(
        onTap: () {
          if (!_revealed) return setState(() => _revealed = true);
          if (skin != null && catalog != null) showSkinInspector(context, skin, catalog, priceVp: widget.offer.price);
        },
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 350),
          transitionBuilder: (child, anim) => AnimatedBuilder(
            animation: anim,
            child: child,
            builder: (_, c) => Transform(
              alignment: Alignment.center,
              transform: Matrix4.rotationY((1 - anim.value) * math.pi / 2),
              child: c,
            ),
          ),
          child: _revealed ? front : back,
        ),
      ),
    );
  }
}
