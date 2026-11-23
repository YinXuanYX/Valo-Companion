import 'package:material_ui/material_ui.dart';

import 'catalog_tab.dart';
import 'diag.dart';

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
          for (final t in AppTab.values) t == AppTab.catalog ? const CatalogTab() : _Placeholder(t),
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

/// Riot ID on the left, wallet on the right. Filled in by P3 (session) and P5 (wallet).
class _TopBar extends StatelessWidget implements PreferredSizeWidget {
  const _TopBar();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return AppBar(
      title: diagEnabled
          ? ValueListenableBuilder(
              valueListenable: firstRowsMs,
              builder: (_, ms, _) => Text('first rows: ${ms ?? '…'} ms'),
            )
          : const Text('Not signed in'),
      actions: const [
        Padding(padding: EdgeInsets.only(right: 16), child: Center(child: Text('— VP'))),
      ],
    );
  }
}

class _Placeholder extends StatelessWidget {
  const _Placeholder(this.tab);
  final AppTab tab;

  @override
  Widget build(BuildContext context) {
    return Center(child: Text('${tab.label} tab', key: ValueKey('tab-${tab.name}')));
  }
}
