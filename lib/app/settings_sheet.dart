import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/asset_pack.dart';
import '../catalog/providers.dart';
import '../catalog/video_cache.dart';
import '../collection/alerts.dart';
import '../common/data_settings.dart';
import '../common/diag_log.dart';
import '../common/providers.dart';
import '../platform.dart';
import '../stats/archive.dart';
import '../stats/stats_controller.dart';
import 'diag.dart';
import 'login_screen.dart';
import 'profile_page.dart';
import 'shop_tab.dart';
import 'theme.dart';

/// PRD ⚙️ sheet: account status, refresh store, clear asset cache, sign out.
void showSettingsSheet(BuildContext context, WidgetRef ref) {
  final session = ref.read(authProvider);
  final account = switch (session) {
    SignedIn(:final account) || Expired(:final account) => account,
    SignedOut() => null,
  };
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
          switch (session) {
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
          if (session is SignedIn)
            ListTile(
              leading: const Icon(Icons.refresh),
              title: const Text('Refresh store'),
              subtitle: const Text('At most once every 30 seconds'),
              onTap: () => _then(sheet, () => refreshShop(context, ref)),
            ),
          ListTile(
            leading: const Icon(Icons.download_for_offline_outlined),
            title: const Text('Data & offline storage'),
            subtitle: const Text('Offline skin pack, preview video guard and cache size'),
            onTap: () => _then(sheet, () => showDataSaverSheet(context)),
          ),
          ListTile(
            leading: const Icon(Icons.cleaning_services_outlined),
            title: const Text('Clear image & catalog cache'),
            subtitle: const Text('Pictures, cached videos and the skin catalog download again'),
            onTap: () => _then(sheet, () async {
              final messenger = ScaffoldMessenger.of(context);
              ref.read(assetPackProvider.notifier).reset();
              await ref.read(assetStoreProvider).clear();
              await ref.read(videoCacheProvider).clear();
              if (!context.mounted) return;
              await ref.read(catalogStoreProvider).clear();
              if (!context.mounted) return;
              ref.invalidate(catalogProvider);
              messenger.showSnackBar(const SnackBar(content: Text('Cache cleared. Re-downloading the catalog…')));
            }),
          ),
          if (account != null)
            ListTile(
              leading: const Icon(Icons.delete_sweep_outlined),
              title: const Text('Clear match history'),
              subtitle: const Text('Deletes the matches saved on this phone for this account'),
              onTap: () => _then(sheet, () => _confirmClearHistory(context, ref, account)),
            ),
          if (account != null)
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sign out'),
              subtitle: const Text(
                  'Removes your Riot session and cached data from this phone. Your wishlist, shop history, and match history stay.'),
              onTap: () => _then(sheet, () => _confirmSignOut(context, ref)),
            ),
          if (diagEnabled) ..._diagItems(context, ref, sheet),
        ]),
      ),
    ),
  );
}

Future<void> showDataSaverSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => const _DataSaverSheet(),
  );
}

class _DataSaverSheet extends ConsumerStatefulWidget {
  const _DataSaverSheet();

  @override
  ConsumerState<_DataSaverSheet> createState() => _DataSaverSheetState();
}

class _DataSaverSheetState extends ConsumerState<_DataSaverSheet> {
  int? _imageBytes, _videoBytes;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref.read(assetPackProvider.notifier).inspect();
      await _measureStorage();
    });
  }

  Future<void> _measureStorage() async {
    final cDir = await cacheDir();
    final img = cDir == null ? 0 : await directoryBytes(Directory('$cDir/skinImages'));
    final vid = await ref.read(videoCacheProvider).totalBytes();
    if (!mounted) return;
    setState(() {
      _imageBytes = img;
      _videoBytes = vid;
    });
  }

  Future<void> _setOfflinePack(bool on) async {
    unawaited(HapticFeedback.selectionClick());
    await ref.read(dataSettingsProvider.notifier).setOfflinePackEnabled(on);
    if (!mounted) return;
    if (on) {
      await ref.read(assetPackProvider.notifier).download();
      await _measureStorage();
    } else {
      ref.read(assetPackProvider.notifier).cancel();
    }
  }

  Future<void> _setIncludeVariants(bool on) async {
    unawaited(HapticFeedback.selectionClick());
    await ref.read(dataSettingsProvider.notifier).setIncludeVariants(on);
    if (!mounted) return;
    final enabled = ref.read(dataSettingsProvider).value?.offlinePackEnabled ?? false;
    if (enabled && on) {
      await ref.read(assetPackProvider.notifier).download(includeVariants: true);
      await _measureStorage();
    } else {
      await ref.read(assetPackProvider.notifier).inspect();
    }
  }

  Future<void> _downloadNow() async {
    await ref.read(assetPackProvider.notifier).download();
    await _measureStorage();
  }

  Future<void> _clearVideoCache() async {
    await ref.read(videoCacheProvider).clear();
    await _measureStorage();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cached preview videos cleared')));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final settings = ref.watch(dataSettingsProvider).value ?? const DataSettings();
    final pack = ref.watch(assetPackProvider);
    final hasCatalog = ref.watch(catalogProvider).value != null;

    final statusLine = switch (pack.status) {
      AssetPackStatus.checking => 'Checking cached images…',
      AssetPackStatus.downloading => 'Downloading ${pack.cached} of ${pack.total} images…',
      AssetPackStatus.pausedOnCellular => 'Paused · connect to Wi-Fi to download (${pack.cached} of ${pack.total} cached)',
      AssetPackStatus.done => 'Up to date · ${pack.cached} images cached on device',
      AssetPackStatus.error => '${pack.cached} of ${pack.total} cached · ${pack.failed} failed',
      AssetPackStatus.idle => pack.total > 0 ? '${pack.cached} of ${pack.total} images already cached' : 'Not downloaded yet',
    };

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('DATA & OFFLINE STORAGE', style: t.headlineSmall),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 14),
            decoration: const ShapeDecoration(color: Palette.panelHigh, shape: CutCornerBorder(cut: 12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(
                  pack.status == AssetPackStatus.done ? Icons.offline_pin : Icons.download_for_offline_outlined,
                  size: 20,
                  color: settings.offlinePackEnabled ? Palette.success : Palette.muted,
                ),
                const SizedBox(width: 10),
                Expanded(child: Text('OFFLINE SKIN PACK (WI-FI)', style: t.labelLarge)),
                Switch(value: settings.offlinePackEnabled, onChanged: hasCatalog ? _setOfflinePack : null),
              ]),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(
                  'Downloads core skin art, buddies, agents, maps and rank icons (~103 MB) on Wi-Fi so Shop, Loadout, Career and Catalog use almost no mobile data. New patches auto-update on Wi-Fi.',
                  style: t.bodySmall,
                ),
              ),
              const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Include skin variants', style: t.bodyMedium),
                    Text('Chroma renders and swatches (+106 MB)', style: t.bodySmall),
                  ]),
                ),
                Switch(value: settings.includeVariants, onChanged: pack.active ? null : _setIncludeVariants),
              ]),
              const SizedBox(height: 10),
              if (pack.status == AssetPackStatus.checking)
                const LinearProgressIndicator()
              else if (pack.status == AssetPackStatus.downloading)
                LinearProgressIndicator(value: pack.progress),
              if (pack.active) const SizedBox(height: 8),
              Row(children: [
                Expanded(
                  child: Text(
                    statusLine,
                    style: t.bodySmall?.copyWith(
                      color: switch (pack.status) {
                        AssetPackStatus.done => Palette.success,
                        AssetPackStatus.pausedOnCellular || AssetPackStatus.error => Palette.amber,
                        _ => Palette.bone,
                      },
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                if (pack.active)
                  TextButton(
                    onPressed: () => ref.read(assetPackProvider.notifier).cancel(),
                    child: const Text('CANCEL'),
                  )
                else if (hasCatalog && pack.status != AssetPackStatus.done)
                  TextButton(
                    onPressed: _downloadNow,
                    child: Text(pack.status == AssetPackStatus.pausedOnCellular || pack.status == AssetPackStatus.error
                        ? 'RETRY'
                        : 'DOWNLOAD'),
                  ),
              ]),
            ]),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 12),
            decoration: const ShapeDecoration(color: Palette.panelHigh, shape: CutCornerBorder(cut: 12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.ondemand_video_outlined, size: 20, color: Palette.muted),
                const SizedBox(width: 10),
                Expanded(child: Text('WARN ON MOBILE DATA', style: t.labelLarge)),
                Switch(
                  value: settings.warnVideoOnCellular,
                  onChanged: (on) {
                    unawaited(HapticFeedback.selectionClick());
                    ref.read(dataSettingsProvider.notifier).setWarnVideoOnCellular(on);
                  },
                ),
              ]),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(
                  'Ask before playing uncached skin preview videos (~43 MB each) on cellular. Watched clips stay cached locally (up to 250 MB) so replaying uses no data.',
                  style: t.bodySmall,
                ),
              ),
            ]),
          ),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: Text(
                _imageBytes == null
                    ? 'Calculating cache size…'
                    : 'Cached on device · Images ${formatBytes(_imageBytes!)} · Videos ${formatBytes(_videoBytes ?? 0)}',
                style: t.bodySmall,
              ),
            ),
            if ((_videoBytes ?? 0) > 0)
              TextButton(
                onPressed: _clearVideoCache,
                child: const Text('CLEAR VIDEOS'),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// Closes the sheet, then runs [action] against the page underneath.
void _then(BuildContext sheet, Future<void> Function() action) {
  Navigator.pop(sheet);
  action();
}

Future<void> _confirmClearHistory(BuildContext context, WidgetRef ref, Account account) async {
  final messenger = ScaffoldMessenger.of(context);
  final filesDir = ref.read(filesDirProvider);
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Clear match history?'),
      content: Text(
          "This deletes every match saved on this phone for ${account.riotId}. Riot only lists about the last 30 days, so older matches can't be loaded again."),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Clear')),
      ],
    ),
  );
  if (!(ok ?? false)) return;
  await MatchArchive(filesDir, account.puuid.value).clear();
  if (context.mounted) ref.invalidate(statsProvider);
  messenger.showSnackBar(const SnackBar(content: Text('Match history cleared')));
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
  if (!(ok ?? false) || !context.mounted) return;
  await ref.read(alertsProvider.notifier).setEnabled(false);
  if (!context.mounted) return;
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
