import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../collection/alerts.dart';
import '../collection/history.dart';
import '../collection/value.dart';
import '../collection/wishlist.dart';
import '../owned/model.dart';
import '../owned/owned_controller.dart';
import '../platform.dart';
import '../shop/model.dart';
import '../shop/shop_controller.dart';
import 'flip_card.dart';
import 'images.dart';
import 'labels.dart';
import 'login_screen.dart';
import 'riot_tab.dart';
import 'skin_inspector.dart';
import 'skin_row.dart';
import 'theme.dart';
import 'ui.dart';

/// What the collection is worth, the wishlist with its daily shop alerts, and every shop seen on this phone.
class CollectionTab extends ConsumerStatefulWidget {
  const CollectionTab({super.key});

  @override
  ConsumerState<CollectionTab> createState() => _CollectionTabState();
}

class _CollectionTabState extends ConsumerState<CollectionTab> {
  bool _allWeapons = false, _allHistory = false;

  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    // The background check writes alerts.json and shop_history.json while the app is away.
    _life = AppLifecycleListener(onResume: () {
      ref.invalidate(alertsProvider);
      ref.invalidate(shopHistoryProvider);
      ref.invalidate(notificationsAllowedProvider);
      ref.invalidate(hasShopWidgetProvider);
      ref.invalidate(canPinShopWidgetProvider);
    });
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(alertScheduleProvider, (_, _) {});
    final session = ref.watch(authProvider);
    final catalog = ref.watch(catalogProvider).value;
    final shop = session is SignedIn ? ref.watch(shopProvider).value : null;
    final history = ref.watch(shopHistoryProvider).value;

    return RefreshIndicator(
      color: Palette.red,
      backgroundColor: Palette.panelHigh,
      onRefresh: () async {
        if (session is! SignedIn) return;
        await refreshResource(context, ref.read(ownedProvider.notifier), then: () async {
          await ref.read(pricesProvider.notifier).refresh();
        });
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(0, 12, 0, 32), children: [
        _gutter(Entrance(child: _value(context, session, catalog))),
        const SizedBox(height: 28),
        _gutter(const Entrance(index: 1, child: SectionTitle('Wishlist'))),
        _gutter(Entrance(index: 2, child: _AlertsCard(signedIn: session is SignedIn, resetAt: shop?.dailyExpiresAt))),
        const SizedBox(height: 10),
        if (catalog == null) _gutter(const _Loading()) else ..._wishlist(context, catalog, shop, history),
        const SizedBox(height: 28),
        _gutter(const Entrance(index: 4, child: SectionTitle('Shop history'))),
        if (catalog == null) _gutter(const _Loading()) else ..._history(context, catalog, history),
      ]),
    );
  }

  /// SkinRows bring their own 16 px inset; everything else gets it here.
  static Widget _gutter(Widget child) => Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: child);

  Widget _value(BuildContext context, Session session, Catalog? catalog) {
    if (session is! SignedIn) return _SignInPanel(expired: session is Expired);
    if (catalog == null) return const _Panel(child: _Loading());
    final owned = ref.watch(ownedProvider);
    final prices = ref.watch(pricesProvider);
    final p = prices.value;
    final skins = switch (owned.value) { final o? => ownedSkins(o, catalog), null => null };
    return switch (owned) {
      AsyncData() when skins != null => _ValuePanel(
          ownedCount: skins.length,
          value: p == null || p.isEmpty ? null : collectionValue(skins, p, catalog),
          pricesLoading: prices.isLoading && p == null,
          allWeapons: _allWeapons,
          onToggleWeapons: () => setState(() => _allWeapons = !_allWeapons),
        ),
      AsyncError(:final error) => _Panel(child: Text(describeError(error), style: Theme.of(context).textTheme.bodyMedium)),
      _ => const _Panel(child: SizedBox(height: 120, child: Center(child: CircularProgressIndicator(strokeWidth: 3)))),
    };
  }

  List<Widget> _wishlist(BuildContext context, Catalog catalog, Shop? shop, ShopHistory? history) {
    final t = Theme.of(context).textTheme;
    final starred = ref.watch(wishlistProvider).value ?? const {};
    final skins = [for (final id in starred) ?catalog.skins[id]];
    if (skins.isEmpty) {
      return [
        _gutter(Entrance(
          index: 3,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text('Tap the star on any skin in Catalog to add it here.', style: t.bodySmall),
          ),
        )),
      ];
    }
    final hits = shop == null ? const <WishlistHit>[] : wishlistHits(shop, starred, catalog);
    final hitBySkin = {for (final h in hits) h.skin.id: h};
    final seen = history?.sightings(catalog) ?? const {};
    final owned = ref.watch(ownedProvider).value;
    final ownedBySkin = {for (final o in owned == null ? const <OwnedSkin>[] : ownedSkins(owned, catalog)) o.skin.id: o};
    skins.sort((a, b) {
      final inShop = (hitBySkin.containsKey(a.id) ? 0 : 1).compareTo(hitBySkin.containsKey(b.id) ? 0 : 1);
      return inShop != 0 ? inShop : a.name.compareTo(b.name);
    });
    return [
      for (final (i, s) in skins.indexed)
        Entrance(
          index: 3 + i,
          child: SkinRow(
            skin: s,
            detail: [
              catalog.weapons[s.weapon]?.name ?? '',
              s.tier?.name ?? 'Standard',
              if (history != null) seen[s.id] == null ? 'Not seen yet' : 'Seen ${sightingsLabel(seen[s.id]!)}',
            ].join(' · '),
            badge: switch (hitBySkin[s.id]?.store) {
              StoreKind.daily => const Tag('IN SHOP', color: Palette.red),
              StoreKind.nightMarket => const Tag('NIGHT MARKET', color: Palette.night),
              null => null,
            },
            starred: true,
            onStar: () => _unstar(context, s),
            onTap: () => showSkinInspector(context, s, catalog, priceVp: hitBySkin[s.id]?.vp, owned: ownedBySkin[s.id]),
          ),
        ),
    ];
  }

  void _unstar(BuildContext context, Skin s) {
    final wishlist = ref.read(wishlistProvider.notifier);
    wishlist.toggle(s.id).ignore();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('Removed ${s.name} from your wishlist'),
        action: SnackBarAction(label: 'UNDO', onPressed: () => wishlist.toggle(s.id).ignore()),
      ));
  }

  List<Widget> _history(BuildContext context, Catalog catalog, ShopHistory? history) {
    final t = Theme.of(context).textTheme;
    final rotations = history?.dailyNewestFirst ?? const [];
    final since = history?.since;
    if (rotations.isEmpty || since == null) {
      return [
        _gutter(Entrance(
          index: 5,
          child: Text("Shops you load are saved here. Riot doesn't share past shops, so history starts today.",
              style: t.bodySmall),
        )),
      ];
    }
    final shown = _allHistory ? rotations : rotations.take(7).toList();
    return [
      _gutter(Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text('Tracking since ${dayMonth(since)} · ${rotations.length} ${rotations.length == 1 ? 'shop' : 'shops'}',
            style: t.bodySmall),
      )),
      for (final (i, r) in shown.indexed)
        _gutter(Entrance(
          index: 5 + i,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _HistoryRow(end: r.end, offers: r.offers, catalog: catalog),
          ),
        )),
      if (rotations.length > 7)
        _gutter(Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => setState(() => _allHistory = !_allHistory),
            child: Text(_allHistory ? 'SHOW LESS' : 'SHOW ALL ${rotations.length}'),
          ),
        )),
    ];
  }
}

/// Waiting for the skin catalog.
class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) =>
      const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: LinearProgressIndicator());
}

class _Panel extends StatelessWidget {
  const _Panel({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: const ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 16, side: BorderSide(color: Palette.line)),
      ),
      child: child,
    );
  }
}

/// The value section while signed out: the rest of the tab still works.
class _SignInPanel extends ConsumerWidget {
  const _SignInPanel({required this.expired});
  final bool expired;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    return _Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('COLLECTION VALUE', style: t.labelSmall),
        const SizedBox(height: 8),
        Text(
          expired ? 'Your Riot session expired. Sign in again to see what your skins are worth.' : 'Sign in to see what your skins are worth.',
          style: t.bodyMedium,
        ),
        const SizedBox(height: 14),
        FilledButton(onPressed: () => signIn(context, ref), child: Text(expired ? 'SIGN IN AGAIN' : 'SIGN IN WITH RIOT')),
      ]),
    );
  }
}

class _ValuePanel extends StatelessWidget {
  const _ValuePanel({
    required this.ownedCount,
    required this.value,
    required this.pricesLoading,
    required this.allWeapons,
    required this.onToggleWeapons,
  });
  final int ownedCount;

  /// Null when prices are unavailable: a wrong total is worse than none.
  final CollectionValue? value;
  final bool pricesLoading;
  final bool allWeapons;
  final VoidCallback onToggleWeapons;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final v = value;
    final skins = '$ownedCount ${ownedCount == 1 ? 'skin' : 'skins'}';
    return _Panel(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('COLLECTION VALUE', style: t.labelSmall),
        const SizedBox(height: 10),
        if (v != null) ...[
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: CurrencyAmount(Currency.vp, v.totalVp, size: 40, animate: true, style: t.displaySmall),
          ),
          const SizedBox(height: 6),
          Text(
            [
              '${v.pricedCount} ${v.pricedCount == 1 ? 'skin' : 'skins'}',
              if (v.unpricedCount > 0) '${v.unpricedCount} battle pass or reward ${v.unpricedCount == 1 ? 'skin' : 'skins'} not counted',
            ].join(' · '),
            style: t.bodySmall,
          ),
          const SizedBox(height: 18),
          Text('BY TIER', style: t.labelSmall),
          const SizedBox(height: 4),
          for (final tier in v.byTier)
            _ShareRow(
              icon: tier.tier?.icon == null
                  ? const Icon(Icons.inventory_2_outlined, size: 18, color: Palette.muted)
                  : SkinImage(tier.tier!.icon, width: 20, height: 20),
              label: tier.tier?.name ?? 'Other',
              color: tier.tier == null ? Palette.muted : Color(tier.tier!.argb),
              count: tier.count,
              vp: tier.vp,
              share: _share(tier.vp, v.byTier.map((x) => x.vp)),
            ),
          const SizedBox(height: 14),
          Text('BY WEAPON', style: t.labelSmall),
          const SizedBox(height: 4),
          for (final w in allWeapons ? v.byWeapon : v.byWeapon.take(5))
            _ShareRow(
              icon: SkinImage(w.weapon.icon, width: 44, height: 18),
              label: w.weapon.name,
              color: Palette.red,
              count: w.count,
              vp: w.vp,
              share: _share(w.vp, v.byWeapon.map((x) => x.vp)),
            ),
          if (v.byWeapon.length > 5)
            TextButton(onPressed: onToggleWeapons, child: Text(allWeapons ? 'SHOW LESS' : 'SHOW ALL')),
        ] else ...[
          Text(skins.toUpperCase(), style: t.displaySmall),
          const SizedBox(height: 6),
          if (pricesLoading)
            const SizedBox(width: 120, child: LinearProgressIndicator())
          else
            Text('Prices unavailable. Pull down to try again.', style: t.bodySmall),
        ],
      ]),
    );
  }

  /// Bars are relative to the biggest row, so the top one is full.
  static double _share(int vp, Iterable<int> all) {
    final top = all.fold(0, (a, b) => a > b ? a : b);
    return top == 0 ? 0 : vp / top;
  }
}

/// One line of a breakdown: icon, name in [color], how many and their VP, then a bar.
class _ShareRow extends StatelessWidget {
  const _ShareRow({
    required this.icon,
    required this.label,
    required this.color,
    required this.count,
    required this.vp,
    required this.share,
  });
  final Widget icon;
  final String label;
  final Color color;
  final int count, vp;
  final double share;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(children: [
        SizedBox(width: 44, child: Center(child: icon)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelLarge?.copyWith(color: color)),
              ),
              Text('$count', style: t.bodySmall),
              const SizedBox(width: 12),
              CurrencyAmount(Currency.vp, vp, size: 13),
            ]),
            const SizedBox(height: 6),
            GrowBar(value: share, color: color, height: 4),
          ]),
        ),
      ]),
    );
  }
}

/// The master switch for daily background shop checks and its wishlist notifications sub-option.
class _AlertsCard extends ConsumerStatefulWidget {
  const _AlertsCard({required this.signedIn, required this.resetAt});
  final bool signedIn;

  /// When the loaded shop resets; the next check runs just after.
  final DateTime? resetAt;

  @override
  ConsumerState<_AlertsCard> createState() => _AlertsCardState();
}

class _AlertsCardState extends ConsumerState<_AlertsCard> {
  bool _busy = false;

  Future<bool> _ensureNotifications(ScaffoldMessengerState messenger) async {
    final allowed = await requestNotifications();
    ref.invalidate(notificationsAllowedProvider);
    if (!allowed) {
      messenger.showSnackBar(SnackBar(
        content: const Text('Allow notifications to get shop alerts.'),
        action: SnackBarAction(label: 'SETTINGS', onPressed: () => openAppSettings()),
      ));
    }
    return allowed;
  }

  Future<void> _setEnabled(bool on) async {
    unawaited(HapticFeedback.selectionClick());
    final messenger = ScaffoldMessenger.of(context);
    final notify = (ref.read(alertsProvider).value ?? const AlertsState()).notify;
    setState(() => _busy = true);
    try {
      if (on && notify) await _ensureNotifications(messenger);
      await ref.read(alertsProvider.notifier).setEnabled(on);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setNotify(bool on) async {
    unawaited(HapticFeedback.selectionClick());
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      if (on && !await _ensureNotifications(messenger)) return;
      await ref.read(alertsProvider.notifier).setNotify(on);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pinWidget() async {
    unawaited(HapticFeedback.selectionClick());
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(requestPinShopWidgetProvider)();
    // Xiaomi phones drop the request silently unless "Home screen shortcuts" is allowed for the app.
    messenger.showSnackBar(SnackBar(
      content: const Text("Nothing appeared? Allow Home screen shortcuts in this app's Other permissions, or add the "
          "widget from your home screen's widget list."),
      duration: const Duration(seconds: 8),
      action: SnackBarAction(label: 'SETTINGS', onPressed: () => openAppSettings()),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final alerts = ref.watch(alertsProvider).value ?? const AlertsState();
    final on = alerts.enabled;
    final notify = alerts.notify;
    final last = alerts.lastCheckAt;
    final reset = widget.resetAt;
    final canPin = ref.watch(canPinShopWidgetProvider).value == true;
    final hasWidget = ref.watch(hasShopWidgetProvider).value;
    final showPinButton = canPin && hasWidget == false;
    final manufacturer = (ref.watch(deviceManufacturerProvider).value ?? '').trim().toLowerCase();
    final isXiaomi = manufacturer == 'xiaomi' || manufacturer == 'redmi' || manufacturer == 'poco';
    final status = [
      if (last != null)
        'Last check ${_sameDay(last) ? '' : '${dayMonth(last)} '}${clockTime(last)} · ${alerts.lastResult ?? ''}',
      if (reset != null) 'Next check after the ${clockTime(reset)} reset',
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 12),
      decoration: const ShapeDecoration(color: Palette.panelHigh, shape: CutCornerBorder(cut: 12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(on ? Icons.notifications_active : Icons.notifications_none, size: 20, color: on ? Palette.red : Palette.muted),
          const SizedBox(width: 10),
          Expanded(child: Text('DAILY BACKGROUND CHECK', style: t.labelLarge)),
          Switch(value: on, onChanged: _busy || (!widget.signedIn && !on) ? null : _setEnabled),
        ]),
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: Text(
            'Once a day, a few minutes after the shop resets, checks your shop in the background with 1 request. '
            'It refreshes the home screen widget and can tell you when a wishlist skin is in your shop. '
            'Off means no background requests: the widget updates when you open the app.',
            style: t.bodySmall,
          ),
        ),
        if (!widget.signedIn && !on) ...[
          const SizedBox(height: 6),
          Text('Sign in to turn the background check on.', style: t.bodySmall?.copyWith(color: Palette.bone)),
        ],
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: Text(
              'Notify me about wishlist skins',
              style: t.bodyMedium?.copyWith(color: on ? Palette.bone : Palette.muted),
            ),
          ),
          Switch(value: notify, onChanged: _busy || !on ? null : _setNotify),
        ]),
        if (on) ...[
          if (notify && ref.watch(notificationsAllowedProvider).value == false) ...[
            const SizedBox(height: 10),
            Text("Notifications are off for Valo Companion, so alerts can't show.",
                style: t.bodySmall?.copyWith(color: Palette.red)),
            TextButton(
              onPressed: () => openAppSettings(),
              style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
              child: const Text('NOTIFICATION SETTINGS'),
            ),
          ],
          if (status.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final line in status) Text(line, style: t.bodySmall?.copyWith(color: Palette.bone)),
          ],
          const SizedBox(height: 10),
          Text('Checks not running? Set battery use to Unrestricted.', style: t.bodySmall),
          TextButton(
            onPressed: () => openAppSettings(),
            style: TextButton.styleFrom(padding: EdgeInsets.zero, visualDensity: VisualDensity.compact),
            child: const Text('BATTERY SETTINGS'),
          ),
        ],
        if (showPinButton) ...[
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _pinWidget,
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10)),
                icon: const Icon(Icons.widgets_outlined, size: 18),
                label: const Text('ADD WIDGET TO HOME SCREEN'),
              ),
            ),
          ),
        ],
        if (isXiaomi) ...[
          SizedBox(height: showPinButton ? 8 : 10),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(
              "Xiaomi's home screen may only redraw this widget after it restarts.",
              style: t.bodySmall,
            ),
          ),
        ],
      ]),
    );
  }

  static bool _sameDay(DateTime t) {
    final a = t.toLocal(), b = DateTime.now();
    return a.year == b.year && a.month == b.month && a.day == b.day;
  }
}

/// One past daily shop: its day and the four skins, each opening the inspector.
class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.end, required this.offers, required this.catalog});
  final DateTime end;
  final List<SkinLevelId> offers;
  final Catalog catalog;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final current = end.isAfter(DateTime.now());
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
      decoration: ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 10, side: BorderSide(color: current ? Palette.red.withValues(alpha: 0.5) : Palette.line)),
      ),
      child: Row(children: [
        SizedBox(
          width: 52,
          child: Text(
            current ? 'TODAY' : weekdayDayMonth(end.subtract(ShopHistory.dailyLength)).toUpperCase().replaceFirst(' ', '\n'),
            style: t.labelMedium?.copyWith(color: current ? Palette.bone : Palette.muted, height: 1.25),
          ),
        ),
        const SizedBox(width: 8),
        for (final (i, id) in offers.indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(child: _Thumb(skin: catalog.skins[catalog.levelToSkin[id]], catalog: catalog)),
        ],
      ]),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.skin, required this.catalog});
  final Skin? skin;
  final Catalog catalog;

  @override
  Widget build(BuildContext context) {
    final skin = this.skin;
    final color = skin?.tier == null ? Palette.muted : Color(skin!.tier!.argb);
    return Pressable(
      onTap: skin == null ? null : () => showSkinInspector(context, skin, catalog),
      child: Container(
        height: 50,
        clipBehavior: Clip.antiAlias,
        decoration: const ShapeDecoration(color: Palette.panelHigh, shape: CutCornerBorder(cut: 6)),
        child: Column(children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
              child: skin == null
                  ? const Icon(Icons.new_releases_outlined, size: 18, color: Palette.muted)
                  : SkinImage(skin.icon, width: double.infinity, height: 38),
            ),
          ),
          Container(height: 2, color: color),
        ]),
      ),
    );
  }
}
