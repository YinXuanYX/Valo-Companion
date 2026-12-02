import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../collection/alerts.dart';
import '../collection/wishlist.dart';
import '../riot/wallet.dart';
import '../shop/model.dart';
import '../shop/reveals.dart';
import '../shop/shop_controller.dart';
import 'accessory_preview.dart';
import 'diag.dart';
import 'flip_card.dart';
import 'images.dart';
import 'riot_tab.dart';
import 'shop_sections.dart';
import 'skin_inspector.dart';
import 'theme.dart';
import 'ui.dart';

/// Refreshes the storefront and wallet, then refreshes the catalog (forcing a cache-busted download when
/// the shop still contains an unresolved bundle, skin, or accessory).
Future<void> refreshShop(BuildContext context, WidgetRef ref) async {
  await refreshResource(
    context,
    ref.read(shopProvider.notifier),
    then: () => ref.read(walletProvider.notifier).refresh(),
  );
  if (!context.mounted) return;
  final shop = ref.read(shopProvider).value;
  final catalog = ref.read(catalogProvider).value;
  final missing = shop != null && catalog != null && unresolvedShopIds(shop, catalog).isNotEmpty;
  await ref.read(catalogProvider.notifier).refresh(force: missing);
}

class ShopTab extends ConsumerWidget {
  const ShopTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(catalogProvider).value;
    return SignInGate(
      what: 'daily shop',
      icon: Icons.storefront,
      child: ResourceView(
        value: ref.watch(shopProvider),
        onRefresh: () => refreshShop(context, ref),
        builder: (shop) => _ShopView(shop, catalog),
      ),
    );
  }
}

class _ShopView extends ConsumerStatefulWidget {
  const _ShopView(this.shop, this.catalog);
  final Shop shop;
  final Catalog? catalog;

  @override
  ConsumerState<_ShopView> createState() => _ShopViewState();
}

class _ShopViewState extends ConsumerState<_ShopView> {
  @override
  Widget build(BuildContext context) {
    final shop = widget.shop, catalog = widget.catalog;
    if (catalog != null && unresolvedShopIds(shop, catalog).isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) ref.read(catalogProvider.notifier).resyncIfNeeded();
      });
    }
    // Wait for the remembered flips (a tiny local file) so a revealed card never flips again on launch.
    final reveals = ref.watch(revealsProvider).value;
    if (reveals == null) return const SizedBox.shrink();
    final hidden = [
      for (final o in shop.daily)
        if (!reveals.containsKey(dailyRevealKey(o.offerId.value))) dailyRevealKey(o.offerId.value),
    ];
    final wishlist = ref.watch(wishlistProvider).value ?? const {};
    final hits = catalog == null ? const <WishlistHit>[] : wishlistHits(shop, wishlist, catalog);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (hits.isNotEmpty) Entrance(child: _WishlistBanner(hits)),
        Entrance(
          child: SectionTitle(
            'Daily offers',
            trailing: _Countdown(shop.dailyExpiresAt, onDone: () => ref.invalidate(shopProvider)),
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
          child: hidden.isEmpty
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(children: [
                    Text('${shop.daily.length - hidden.length} of ${shop.daily.length} revealed',
                        style: Theme.of(context).textTheme.bodySmall),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () => ref.read(revealsProvider.notifier).reveal(hidden, shop.dailyExpiresAt),
                      icon: const Icon(Icons.flip, size: 18),
                      label: const Text('REVEAL ALL'),
                    ),
                  ]),
                ),
        ),
        _cardGrid([
          for (final (i, offer) in shop.daily.indexed)
            _dailyCard(i, offer, catalog, reveals.containsKey(dailyRevealKey(offer.offerId.value)), wishlist),
        ]),
        if (shop.accessories case final store? when store.offers.isNotEmpty) ...[
          const SizedBox(height: 28),
          AccessorySection(store: store, catalog: catalog),
        ],
        if (shop.nightMarket case final market?) ...[
          const SizedBox(height: 28),
          NightMarketSection(market: market, catalog: catalog, wishlist: wishlist),
        ],
        if (shop.bundles.isNotEmpty) ...[
          const SizedBox(height: 28),
          Entrance(index: 2, child: SectionTitle(shop.bundles.length == 1 ? 'Featured bundle' : 'Featured bundles')),
          for (final (i, b) in shop.bundles.indexed)
            Entrance(
              index: 3 + i,
              child: Padding(padding: const EdgeInsets.only(bottom: 14), child: BundleSection(bundle: b, catalog: catalog)),
            ),
        ],
        if (diagEnabled)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'storefront requests this session: ${storefrontRequests.length} · '
              'fetched ${shop.fetchedAt.toLocal().toIso8601String().substring(11, 19)}'
              '${catalog == null ? '' : ' · catalog ${catalog.manifestId} · missing ${unresolvedShopIds(shop, catalog).length}'}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }

  Widget _dailyCard(int i, DailyOffer offer, Catalog? catalog, bool revealed, Set<SkinId> wishlist) {
    final skin = catalog?.skins[catalog.levelToSkin[offer.offerId]];
    final starred = skin != null && wishlist.contains(skin.id);
    final key = dailyRevealKey(offer.offerId.value);
    return Entrance(
      index: i,
      child: FlipCard(
        key: ValueKey(key),
        revealed: revealed,
        batchIndex: i,
        color: tierColor(skin, fallback: Palette.red),
        onReveal: () => ref.read(revealsProvider.notifier).reveal([key], widget.shop.dailyExpiresAt),
        onTapFront: skin == null || catalog == null ? null : () => showSkinInspector(context, skin, catalog, priceVp: offer.vp),
        front: skinFront(skin, price: VpPrice(price: offer.vp), badge: starred ? _wishlistTag : null, highlight: starred),
      ),
    );
  }
}

/// Two shop cards per row, portrait like the game's.
Widget _cardGrid(List<Widget> cards) => GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.8,
      children: cards,
    );

Color tierColor(Skin? skin, {Color fallback = Palette.muted}) => skin?.tier == null ? fallback : Color(skin!.tier!.argb);

const _wishlistTag = Tag('★ WISHLIST', color: Palette.red);

/// The face-up side of a shop card for [skin] (or a placeholder when the catalog doesn't know it yet).
Widget skinFront(Skin? skin, {required Widget price, Widget? badge, bool highlight = false}) => CardFront(
      tierColor: tierColor(skin),
      tierIcon: skin?.tier?.icon == null ? null : SkinImage(skin!.tier!.icon, width: 22, height: 22),
      image: skin == null
          ? const Icon(Icons.new_releases_outlined, size: 40, color: Palette.muted)
          : SkinImage(skin.icon, width: double.infinity, height: 84),
      name: skin?.name ?? 'New skin',
      price: price,
      badge: badge,
      highlight: highlight,
    );

/// "PRIME VANDAL IS IN YOUR SHOP" above the daily offers, with a red edge like a skin row's tier edge.
class _WishlistBanner extends StatelessWidget {
  const _WishlistBanner(this.hits);
  final List<WishlistHit> hits;

  @override
  Widget build(BuildContext context) {
    final skins = {for (final h in hits) h.skin.id: h.skin}.values.toList();
    final title = skins.length == 1 ? '${skins.single.name} is in your shop' : '${skins.length} wishlist skins in your shop';
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Container(
        height: 52,
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          shape: const CutCornerBorder(cut: 10),
          gradient: LinearGradient(colors: [Color.lerp(Palette.red, Palette.panel, 0.8)!, Palette.panel], stops: const [0, 0.5]),
        ),
        child: Row(children: [
          Container(width: 3, color: Palette.red),
          const SizedBox(width: 14),
          const Icon(Icons.star, size: 20, color: Palette.red),
          const SizedBox(width: 10),
          Expanded(
            child: Text(title.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelLarge),
          ),
          const SizedBox(width: 14),
        ]),
      ),
    );
  }
}

class NightMarketSection extends ConsumerWidget {
  const NightMarketSection({super.key, required this.market, required this.catalog, this.wishlist = const {}});
  final NightMarket market;
  final Catalog? catalog;
  final Set<SkinId> wishlist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = this.catalog;
    final reveals = ref.watch(revealsProvider).value ?? const {};
    bool revealed(NightMarketOffer o) => o.seen || reveals.containsKey(nightRevealKey(o.offerId.value));
    final hidden = [for (final o in market.offers) if (!revealed(o)) nightRevealKey(o.offerId.value)];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Entrance(
        index: 1,
        child: SectionTitle('Night Market', accent: Palette.night, trailing: TimerPill(label: timeLeft(market.expiresAt))),
      ),
      if (hidden.length > 1)
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () => ref.read(revealsProvider.notifier).reveal(hidden, market.expiresAt),
            icon: const Icon(Icons.flip, size: 18),
            label: const Text('REVEAL ALL'),
          ),
        ),
      _cardGrid([
        for (final (i, o) in market.offers.indexed)
          () {
            final skin = catalog?.skins[catalog.levelToSkin[o.offerId]];
            final starred = skin != null && wishlist.contains(skin.id);
            final key = nightRevealKey(o.offerId.value);
            final discount = Tag('-${o.discountPercent}%', color: Palette.night);
            return Entrance(
              index: 2 + i,
              child: FlipCard(
                key: ValueKey(key),
                revealed: revealed(o),
                batchIndex: i,
                color: tierColor(skin, fallback: Palette.night),
                onReveal: () => ref.read(revealsProvider.notifier).reveal([key], market.expiresAt),
                onTapFront: skin == null || catalog == null
                    ? null
                    : () => showSkinInspector(context, skin, catalog, priceVp: o.price),
                front: skinFront(
                  skin,
                  price: VpPrice(price: o.price, base: o.basePrice),
                  badge: starred
                      ? Wrap(alignment: WrapAlignment.end, spacing: 4, runSpacing: 4, children: [_wishlistTag, discount])
                      : discount,
                  highlight: starred,
                ),
              ),
            );
          }(),
      ]),
    ]);
  }
}

/// The Kingdom Credits store: player cards, sprays, buddies, titles and flex items, priced in KC.
class AccessorySection extends StatelessWidget {
  const AccessorySection({super.key, required this.store, required this.catalog});
  final AccessoryStore store;
  final Catalog? catalog;

  @override
  Widget build(BuildContext context) {
    final catalog = this.catalog;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Entrance(
        index: 1,
        child: SectionTitle('Accessories', accent: Palette.teal, trailing: TimerPill(label: timeLeft(store.expiresAt))),
      ),
      _cardGrid([
        for (final (i, o) in store.offers.indexed)
          () {
            final shown = catalog == null ? null : describeItem(catalog, o.kind, o.itemId);
            final label = kindLabels[o.kind]!;
            final icon = shown?.icon;
            return Entrance(
              index: 2 + i,
              child: Pressable(
                onTap: icon == null
                    ? null
                    : () => showAccessoryPreview(context, Accessory(id: o.itemId, name: shown!.name, icon: icon), label: label),
                child: CardFront(
                  tierColor: Palette.teal,
                  tierIcon: null,
                  image: icon == null
                      // Titles are text only; anything else without art is newer than the catalog.
                      ? Icon(o.kind == ItemKind.title ? Icons.badge_outlined : Icons.new_releases_outlined,
                          size: 40, color: Palette.muted)
                      : SkinImage(icon, width: double.infinity, height: 84),
                  name: shown?.name ?? 'New ${label.toLowerCase()}',
                  price: CurrencyAmount(Currency.kc, o.kc, size: 14),
                  badge: Tag(label.toUpperCase(), color: Palette.panelHigh),
                ),
              ),
            );
          }(),
      ]),
    ]);
  }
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

/// One timer for the whole tab, ticking once a second. Fires [onDone] once when Riot's reset passes.
class _Countdown extends StatefulWidget {
  const _Countdown(this.until, {required this.onDone});
  final DateTime until;
  final VoidCallback onDone;

  @override
  State<_Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<_Countdown> {
  late final Timer _timer;
  bool _fired = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.until.difference(DateTime.now());
    if (left.isNegative && !_fired) {
      _fired = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.onDone());
    }
    final d = left.isNegative ? Duration.zero : left;
    String two(int n) => n.toString().padLeft(2, '0');
    return TimerPill(label: '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}');
  }
}
