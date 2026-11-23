import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../riot/errors.dart';
import '../riot/providers.dart';
import '../shop/model.dart';
import '../shop/shop_controller.dart';
import 'diag.dart';
import 'images.dart';
import 'login_screen.dart';
import 'shop_sections.dart';
import 'skin_inspector.dart';

class ShopTab extends ConsumerWidget {
  const ShopTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(authProvider)) {
      SignedOut() => _Prompt('Sign in to see your daily shop.', action: ('Sign in', () => signIn(context, ref))),
      Expired() => _Prompt('Your Riot session expired.', action: ('Sign in again', () => signIn(context, ref))),
      SignedIn() => const _ShopBody(),
    };
  }
}

class _ShopBody extends ConsumerWidget {
  const _ShopBody();

  Future<void> _refresh(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final wait = await ref.read(shopProvider.notifier).refresh();
      if (wait != null) {
        messenger.showSnackBar(SnackBar(content: Text('Just refreshed. Try again in ${wait.inSeconds + 1} s.')));
        return;
      }
      await ref.read(walletProvider.notifier).refresh();
    } on Object catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(describeError(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(catalogProvider).value;
    return RefreshIndicator(
      onRefresh: () => _refresh(context, ref),
      child: switch (ref.watch(shopProvider)) {
        AsyncData(value: final shop?) => _ShopView(shop, catalog),
        AsyncError(:final error) => ListView(children: [
            const SizedBox(height: 160),
            Center(child: Text(describeError(error), textAlign: TextAlign.center)),
            const SizedBox(height: 8),
            const Center(child: Text('Pull down to try again.')),
          ]),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

/// A user-facing sentence for anything the shop's request chain can throw.
String describeError(Object e) => switch (e) {
      RiotRateLimited() => 'Riot is limiting requests right now. Try again in a few minutes.',
      RiotNetworkError() || ReauthUnavailable() => "Couldn't reach Riot. Check your connection.",
      SessionExpired() || RiotUnauthorized() => 'Your Riot session expired. Sign in again.',
      RiotForbidden() => 'Riot refused the request.',
      _ => "Couldn't load your shop.",
    };

class _ShopView extends ConsumerStatefulWidget {
  const _ShopView(this.shop, this.catalog);
  final Shop shop;
  final Catalog? catalog;

  @override
  ConsumerState<_ShopView> createState() => _ShopViewState();
}

class _ShopViewState extends ConsumerState<_ShopView> {
  @override
  void initState() {
    super.initState();
    recordProbe('shop');
  }

  @override
  Widget build(BuildContext context) {
    final catalog = widget.catalog;
    if (catalog != null && unresolvedSkins(widget.shop, catalog).isNotEmpty) {
      // A skin Riot sells that valorant-api.com doesn't list yet: re-check the catalog once this session.
      WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(catalogProvider.notifier).resyncOnce());
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _Countdown(widget.shop.dailyExpiresAt, onDone: () => ref.invalidate(shopProvider)),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 0.95,
          children: [
            for (final offer in widget.shop.daily)
              _OfferCard(offer: offer, skin: catalog?.skins[catalog.levelToSkin[offer.offerId]], catalog: catalog),
          ],
        ),
        if (widget.shop.nightMarket case final market?) ...[
          const SizedBox(height: 20),
          NightMarketSection(market: market, catalog: catalog),
        ],
        if (widget.shop.bundles.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            widget.shop.bundles.length == 1 ? 'Featured bundle' : 'Featured bundles',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          for (final b in widget.shop.bundles) BundleSection(bundle: b, catalog: catalog),
        ],
        if (diagEnabled)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'storefront requests this session: ${storefrontRequests.length} · '
              'fetched ${widget.shop.fetchedAt.toLocal().toIso8601String().substring(11, 19)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({required this.offer, required this.skin, required this.catalog});
  final DailyOffer offer;
  final Skin? skin;
  final Catalog? catalog;

  @override
  Widget build(BuildContext context) {
    final skin = this.skin, catalog = this.catalog;
    final tier = skin?.tier;
    final accent = tier == null ? Theme.of(context).colorScheme.outlineVariant : Color(tier.argb);
    final text = Theme.of(context).textTheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: accent, width: 1.5)),
      child: InkWell(
        onTap: skin == null || catalog == null ? null : () => showSkinInspector(context, skin, catalog, priceVp: offer.vp),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Center(
                child: skin == null
                    ? const Icon(Icons.new_releases_outlined, size: 40)
                    : SkinImage(skin.icon, width: 150, height: 80),
              ),
            ),
            Text(
              skin?.name ?? 'New skin',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: text.titleSmall,
            ),
            if (skin == null) Text('Details coming soon', style: text.bodySmall),
            const SizedBox(height: 4),
            Row(children: [
              if (tier?.icon != null) ...[SkinImage(tier!.icon, width: 18, height: 18), const SizedBox(width: 4)],
              Text(vp(offer.vp), style: text.labelLarge?.copyWith(color: accent)),
            ]),
          ]),
        ),
      ),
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
    return Row(children: [
      Text('Daily offers', style: Theme.of(context).textTheme.titleMedium),
      const Spacer(),
      const Icon(Icons.schedule, size: 16),
      const SizedBox(width: 4),
      Text('${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}',
          style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
    ]);
  }
}

class _Prompt extends StatelessWidget {
  const _Prompt(this.message, {required this.action});
  final String message;
  final (String, VoidCallback) action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(message),
        const SizedBox(height: 12),
        FilledButton(onPressed: action.$2, child: Text(action.$1)),
      ]),
    );
  }
}
