import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/providers.dart';
import '../collection/alerts.dart';
import '../common/diag_log.dart';
import '../platform.dart';
import '../riot/wallet.dart';
import '../shop/shop_controller.dart';
import 'diag.dart';
import 'images.dart';
import 'login_screen.dart';
import 'profile_page.dart';
import 'riot_tab.dart';

/// PRD ⚙️ sheet: account status, refresh store, clear asset cache, sign out.
void showSettingsSheet(BuildContext context, WidgetRef ref) {
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(alignment: Alignment.centerLeft, child: Text('SETTINGS', style: Theme.of(sheet).textTheme.headlineSmall)),
          ),
          switch (ref.read(authProvider)) {
            SignedIn(:final account) => ListTile(
                leading: const PlayerAvatar(size: 40),
                title: Text(account.riotId),
                onTap: () => _then(sheet, () => openProfile(context)),
                subtitle: Text('Signed in · Region ${account.shard.name.toUpperCase()}'),
              ),
            Expired(:final account) => ListTile(
                leading: const Icon(Icons.error_outline),
                title: Text(account.riotId),
                subtitle: const Text('Session expired'),
                trailing: TextButton(onPressed: () => _then(sheet, () => signIn(context, ref)), child: const Text('Sign in')),
              ),
            SignedOut() => ListTile(
                leading: const Icon(Icons.person_outline),
                title: const Text('Not signed in'),
                trailing: TextButton(onPressed: () => _then(sheet, () => signIn(context, ref)), child: const Text('Sign in')),
              ),
          },
          if (ref.read(authProvider) is SignedIn)
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('Refresh store'),
              subtitle: const Text('At most once every 30 seconds'),
              onTap: () => _then(
                sheet,
                () => refreshResource(context, ref.read(shopProvider.notifier),
                    then: () => ref.read(walletProvider.notifier).refresh()),
              ),
            ),
          ListTile(
            leading: const Icon(Icons.cleaning_services_outlined),
            title: const Text('Clear image & catalog cache'),
            subtitle: const Text('Pictures and the skin catalog download again'),
            onTap: () => _then(sheet, () async {
              final messenger = ScaffoldMessenger.of(context);
              await skinImageCache.emptyCache();
              await ref.read(catalogStoreProvider).clear();
              ref.invalidate(catalogProvider);
              messenger.showSnackBar(const SnackBar(content: Text('Cache cleared. Re-downloading the catalog…')));
            }),
          ),
          if (ref.read(authProvider) is! SignedOut)
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sign out'),
              subtitle: const Text(
                  'Removes your Riot session and cached data from this phone. Your wishlist and shop history stay.'),
              onTap: () => _then(sheet, () => _confirmSignOut(context, ref)),
            ),
          if (diagEnabled) ..._diagItems(context, ref, sheet),
        ]),
      ),
    ),
  );
}

/// Closes the sheet, then runs [action] against the page underneath.
void _then(BuildContext sheet, Future<void> Function() action) {
  Navigator.pop(sheet);
  action();
}

Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Sign out?'),
      content: const Text("You'll need to sign in to Riot again to see your shop, loadout and owned skins."),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Sign out')),
      ],
    ),
  );
  if (!(ok ?? false)) return;
  await ref.read(alertsProvider.notifier).setEnabled(false);
  await ref.read(authProvider.notifier).signOut();
}

List<Widget> _diagItems(BuildContext context, WidgetRef ref, BuildContext sheet) => [
      const Divider(),
      if (ref.read(authProvider) is SignedIn)
        ListTile(
          leading: const Icon(Icons.bug_report_outlined),
          title: const Text('DIAG: test token refresh'),
          onTap: () => _then(sheet, () async {
            final messenger = ScaffoldMessenger.of(context);
            final sw = Stopwatch()..start();
            try {
              await ref.read(authProvider.notifier).forceRefresh();
              messenger.showSnackBar(SnackBar(content: Text('Token refreshed in ${sw.elapsedMilliseconds} ms')));
            } on Object catch (e) {
              messenger.showSnackBar(SnackBar(content: Text('Refresh failed: ${e.runtimeType}')));
            }
          }),
        ),
      ListTile(
        leading: const Icon(Icons.notifications_outlined),
        title: const Text('DIAG: run background check now'),
        subtitle: const Text('In 5 s, fetching even if the shop is cached. Swipe the app away to see it run.'),
        onTap: () => _then(sheet, () async {
          final messenger = ScaffoldMessenger.of(context);
          await scheduleShopCheck(DateTime.now().add(const Duration(seconds: 5)), force: true);
          messenger.showSnackBar(const SnackBar(content: Text('Background check booked for 5 s from now')));
        }),
      ),
      ValueListenableBuilder(
        valueListenable: diagLog,
        builder: (_, lines, _) => Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            lines.reversed.take(14).join('\n'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
          ),
        ),
      ),
    ];
