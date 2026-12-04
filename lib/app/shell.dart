import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/providers.dart';
import '../loadout/loadout_controller.dart';
import '../loadout/model.dart';
import '../platform.dart';
import '../riot/wallet.dart';
import '../shop/model.dart';
import '../shop/shop_controller.dart';
import '../shop/widget_snapshot.dart';
import 'career_tab.dart';
import 'catalog_tab.dart';
import 'collection_tab.dart';
import 'loadout_tab.dart';
import 'login_screen.dart';
import 'profile_page.dart';
import 'settings_sheet.dart';
import 'shop_tab.dart';
import 'theme.dart';
import 'ui.dart';

/// The top-level tabs. Order here is the order in the bottom bar.
enum AppTab {
  shop('Shop', Icons.storefront_outlined, Icons.storefront),
  career('Career', Icons.insights_outlined, Icons.insights),
  loadout('Loadout', Icons.backpack_outlined, Icons.backpack),
  collection('Collection', Icons.star_outline, Icons.star),
  catalog('Catalog', Icons.auto_stories_outlined, Icons.auto_stories);

  const AppTab(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon, selectedIcon;
}

class SelectedTabNotifier extends Notifier<AppTab> {
  @override
  AppTab build() => AppTab.shop;

  void select(AppTab tab) {
    if (state != tab) state = tab;
  }
}

final selectedTabProvider = NotifierProvider<SelectedTabNotifier, AppTab>(SelectedTabNotifier.new);

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(vsync: this, duration: const Duration(milliseconds: 280), value: 1);
  late final _curve = CurvedAnimation(parent: _fade, curve: Curves.easeOutCubic);
  late final _slide = Tween(begin: const Offset(0, 0.02), end: Offset.zero).animate(_curve);
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    openTabRequest.addListener(_onOpenTab);
  }

  @override
  void dispose() {
    openTabRequest.removeListener(_onOpenTab);
    _lifecycle.dispose();
    _fade.dispose();
    super.dispose();
  }

  void _onOpenTab() {
    final tab = openTabRequest.value;
    if (tab == null) return;
    openTabRequest.value = null;
    if (tab == AppTab.shop.name) {
      Navigator.maybeOf(context)?.popUntil((route) => route.isFirst);
      _select(AppTab.shop);
    }
  }

  void _onResume() {
    final shop = ref.read(shopProvider).value;
    if (shop != null && !ref.read(clockProvider)().isBefore(shop.expiresAt)) {
      ref.invalidate(shopProvider);
    }
    final catalog = ref.read(catalogProvider).value;
    final loadout = ref.read(loadoutProvider).value;
    final missing = catalog != null &&
        ((shop != null && unresolvedShopIds(shop, catalog).isNotEmpty) ||
            (loadout != null && hasUnresolvedLoadout(loadout, catalog)));
    final notifier = ref.read(catalogProvider.notifier);
    unawaited(missing ? notifier.resyncIfNeeded() : notifier.checkForUpdates());
  }

  void _select(AppTab t) => ref.read(selectedTabProvider.notifier).select(t);

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(selectedTabProvider);
    ref.listen(selectedTabProvider, (prev, next) {
      if (prev != null && prev != next) {
        HapticFeedback.selectionClick();
        _fade.forward(from: 0);
      }
    });
    ref.listen(shopWidgetProvider, (_, _) {});
    return Scaffold(
      appBar: const _TopBar(),
      // IndexedStack keeps each tab's scroll position and state when switching. Every child keeps the same
      // wrapper; only the selected one is handed the moving animation, so switching never rebuilds a tab.
      body: IndexedStack(
        index: tab.index,
        children: [
          for (final t in AppTab.values)
            FadeTransition(
              opacity: t == tab ? _curve : kAlwaysCompleteAnimation,
              child: SlideTransition(
                position: t == tab ? _slide : const AlwaysStoppedAnimation(Offset.zero),
                child: switch (t) {
                  AppTab.shop => const ShopTab(),
                  AppTab.career => const CareerTab(),
                  AppTab.loadout => const LoadoutTab(),
                  AppTab.collection => const CollectionTab(),
                  AppTab.catalog => const CatalogTab(),
                },
              ),
            ),
        ],
      ),
      bottomNavigationBar: _NavBar(selected: tab, onSelect: _select),
    );
  }
}

/// Dark bar, uppercase labels, and a red indicator that slides to the selected tab.
class _NavBar extends StatelessWidget {
  const _NavBar({required this.selected, required this.onSelect});
  final AppTab selected;
  final ValueChanged<AppTab> onSelect;

  @override
  Widget build(BuildContext context) {
    final n = AppTab.values.length;
    final t = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: const BoxDecoration(
        color: Palette.deep,
        border: Border(top: BorderSide(color: Palette.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 64,
          child: Stack(children: [
            AnimatedAlign(
              duration: const Duration(milliseconds: 380),
              curve: Curves.easeOutBack,
              alignment: Alignment(-1 + 2 * selected.index / (n - 1), -1),
              child: FractionallySizedBox(
                widthFactor: 1 / n,
                child: Center(
                  child: Container(
                    width: 36,
                    height: 3,
                    decoration: const BoxDecoration(
                      color: Palette.red,
                      boxShadow: [BoxShadow(color: Palette.red, blurRadius: 12)],
                    ),
                  ),
                ),
              ),
            ),
            Row(children: [
              for (final tab in AppTab.values)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: tab == selected,
                    child: InkResponse(
                      onTap: () => onSelect(tab),
                      radius: 40,
                      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                        AnimatedScale(
                          scale: tab == selected ? 1.12 : 1,
                          duration: const Duration(milliseconds: 220),
                          child: Icon(
                            tab == selected ? tab.selectedIcon : tab.icon,
                            size: 22,
                            color: tab == selected ? Palette.bone : Palette.muted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 220),
                              style: t.labelSmall!.copyWith(
                                color: tab == selected ? Palette.bone : Palette.muted,
                                fontWeight: tab == selected ? FontWeight.w700 : FontWeight.w600,
                              ),
                              child: Text(tab.label.toUpperCase(), maxLines: 1, softWrap: false),
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
            ]),
          ]),
        ),
      ),
    );
  }
}

/// Player card and Riot ID (or a sign-in button) on the left, wallet and settings on the right.
class _TopBar extends ConsumerWidget implements PreferredSizeWidget {
  const _TopBar();

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authProvider);
    final t = Theme.of(context).textTheme;
    return AppBar(
      toolbarHeight: 64,
      titleSpacing: 16,
      title: switch (session) {
        SignedOut() => Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: () => signIn(context, ref),
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10)),
              icon: const Icon(Icons.login, size: 18),
              label: const Text('SIGN IN'),
            ),
          ),
        SignedIn(:final account) => Pressable(
            onTap: () => openProfile(context),
            child: Row(children: [
              const PlayerAvatar(size: 40),
              const SizedBox(width: 10),
              Flexible(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(account.gameName, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleLarge),
                  Text('#${account.tagLine}', style: t.labelSmall),
                ]),
              ),
            ]),
          ),
        Expired() => Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => signIn(context, ref),
              icon: Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error, size: 18),
              label: const Text('SIGN IN AGAIN'),
            ),
          ),
      },
      actions: [
        if (session is! SignedOut) const _WalletPill(),
        IconButton(
          tooltip: 'Settings',
          icon: const Icon(Icons.tune),
          onPressed: () => showSettingsSheet(context, ref),
        ),
        const SizedBox(width: 4),
      ],
    );
  }
}

class _WalletPill extends ConsumerWidget {
  const _WalletPill();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallet = ref.watch(walletProvider).value;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: const ShapeDecoration(
        color: Palette.panel,
        shape: CutCornerBorder(cut: 7, side: BorderSide(color: Palette.line)),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: wallet == null
            ? Text('—', key: const ValueKey('none'), style: Theme.of(context).textTheme.labelLarge)
            : Row(key: ValueKey((wallet.vp, wallet.rp, wallet.kingdomCredits)), mainAxisSize: MainAxisSize.min, children: [
                CurrencyAmount(Currency.vp, wallet.vp, size: 14),
                const SizedBox(width: 12),
                CurrencyAmount(Currency.rp, wallet.rp, size: 14),
                const SizedBox(width: 12),
                CurrencyAmount(Currency.kc, wallet.kingdomCredits, size: 14),
              ]),
      ),
    );
  }
}
