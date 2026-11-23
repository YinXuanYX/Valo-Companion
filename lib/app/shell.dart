import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../common/diag_log.dart';
import '../riot/wallet.dart';
import 'catalog_tab.dart';
import 'diag.dart';
import 'loadout_tab.dart';
import 'login_screen.dart';
import 'shop_tab.dart';

/// The four top-level tabs. Order here is the order in the bottom bar.
enum AppTab {
  shop('Shop', Icons.storefront_outlined, Icons.storefront),
  loadout('Loadout', Icons.backpack_outlined, Icons.backpack),
  owned('Owned', Icons.lock_open_outlined, Icons.lock_open),
  catalog('Catalog', Icons.auto_stories_outlined, Icons.auto_stories);

  const AppTab(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon, selectedIcon;
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  AppTab _tab = AppTab.shop;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const _TopBar(),
      // IndexedStack keeps each tab's scroll position and state when switching.
      body: IndexedStack(
        index: _tab.index,
        children: [
          for (final t in AppTab.values)
            switch (t) {
              AppTab.shop => const ShopTab(),
              AppTab.loadout => const LoadoutTab(),
              AppTab.catalog => const CatalogTab(),
              _ => _Placeholder(t),
            },
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab.index,
        onDestinationSelected: (i) => setState(() => _tab = AppTab.values[i]),
        destinations: [
          for (final t in AppTab.values)
            NavigationDestination(icon: Icon(t.icon), selectedIcon: Icon(t.selectedIcon), label: t.label),
        ],
      ),
    );
  }
}

/// Riot ID (or a sign-in button) on the left, wallet on the right. The wallet arrives in P5.
class _TopBar extends ConsumerWidget implements PreferredSizeWidget {
  const _TopBar();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(authProvider);
    return AppBar(
      title: switch (session) {
        SignedOut() => TextButton.icon(
            onPressed: () => signIn(context, ref),
            icon: const Icon(Icons.login),
            label: const Text('Sign in'),
          ),
        SignedIn(:final account) => TextButton(
            onPressed: () => _showAccountSheet(context, ref, account),
            child: Text(
              account.riotId,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        Expired() => TextButton.icon(
            onPressed: () => signIn(context, ref),
            icon: Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error),
            label: const Text('Session expired · Sign in'),
          ),
      },
      actions: [
        if (diagEnabled)
          ValueListenableBuilder(
            valueListenable: probes,
            builder: (_, p, _) => Text(
              '${[for (final e in p.entries) '${e.key} ${e.value}'].join(' · ')}  ',
              style: Theme.of(context).textTheme.labelSmall,
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(right: 16),
          child: Center(
            child: Text(switch (ref.watch(walletProvider)) {
              AsyncData(value: final w?) => '${w.vp} VP · ${w.rp} RP',
              _ => '— VP',
            }),
          ),
        ),
      ],
    );
  }
}

void _showAccountSheet(BuildContext context, WidgetRef ref, Account account) {
  showModalBottomSheet<void>(
    context: context,
    builder: (sheet) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text(account.riotId), subtitle: Text('Region: ${account.shard.name.toUpperCase()}')),
        if (diagEnabled)
          ListTile(
            leading: const Icon(Icons.refresh),
            title: const Text('Test token refresh'),
            onTap: () async {
              final messenger = ScaffoldMessenger.of(context);
              Navigator.pop(sheet);
              final sw = Stopwatch()..start();
              try {
                await ref.read(authProvider.notifier).forceRefresh();
                messenger.showSnackBar(SnackBar(content: Text('Token refreshed in ${sw.elapsedMilliseconds} ms')));
              } on Object catch (e) {
                messenger.showSnackBar(SnackBar(content: Text('Refresh failed: ${e.runtimeType}')));
              }
            },
          ),
        if (diagEnabled)
          ValueListenableBuilder(
            valueListenable: diagLog,
            builder: (_, lines, _) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                lines.reversed.take(14).join('\n'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
              ),
            ),
          ),
        ListTile(
          leading: const Icon(Icons.logout),
          title: const Text('Sign out'),
          onTap: () {
            Navigator.pop(sheet);
            ref.read(authProvider.notifier).signOut();
          },
        ),
      ]),
    ),
  );
}

class _Placeholder extends StatelessWidget {
  const _Placeholder(this.tab);
  final AppTab tab;

  @override
  Widget build(BuildContext context) {
    return Center(child: Text('${tab.label} tab', key: ValueKey('tab-${tab.name}')));
  }
}
