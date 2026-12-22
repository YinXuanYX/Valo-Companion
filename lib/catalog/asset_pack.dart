import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/images.dart';
import '../common/data_settings.dart';
import '../common/providers.dart';
import 'model.dart';
import 'providers.dart';

/// Every core image URL in [catalog] needed for offline Shop, Night Market, Loadout, Career, Collection and
/// Catalog Skins browsing. Excludes historical bundle banners (~439 MB), full card/spray grids, and videos.
/// With [includeVariants], also includes every skin chroma fullRender and swatch.
Set<String> coreAssetUrls(Catalog catalog, {bool includeVariants = false}) {
  final urls = <String>{};
  void add(String? url) {
    if (url != null && url.isNotEmpty) urls.add(url);
  }

  for (final w in catalog.weapons.values) {
    add(w.icon);
  }
  for (final s in catalog.skins.values) {
    if (s.kind == SkinKind.randomFavorite) continue;
    add(s.icon);
    if (includeVariants) {
      for (final c in s.chromas) {
        add(c.image);
        add(c.swatch);
      }
    }
  }
  for (final t in catalog.tiers) {
    add(t.icon);
  }
  for (final b in catalog.buddies.values) {
    add(b.icon);
  }
  for (final f in catalog.flex.values) {
    add(f.icon);
  }
  for (final r in catalog.ranks.values) {
    add(r.icon);
  }
  for (final b in catalog.levelBorders) {
    add(b.badge);
  }
  for (final a in catalog.agents.values) {
    add(a.icon);
  }
  for (final m in catalog.maps.values) {
    add(m.icon);
  }
  return urls;
}

/// Disk-backed image cache contract used by [AssetPackController] so unit tests don't need SQLite.
abstract interface class AssetStore {
  Future<bool> has(String url);
  Future<void> download(String url);
  Future<void> clear();
}

final class CacheManagerAssetStore implements AssetStore {
  const CacheManagerAssetStore(this._manager);
  final BaseCacheManager _manager;

  @override
  Future<bool> has(String url) async => await _manager.getFileFromCache(url) != null;

  @override
  Future<void> download(String url) => _manager.downloadFile(url);

  @override
  Future<void> clear() => _manager.emptyCache();
}

final assetStoreProvider = Provider<AssetStore>((_) => CacheManagerAssetStore(skinImageCache));

enum AssetPackStatus { idle, checking, downloading, pausedOnCellular, done, error }

final class AssetPackState {
  const AssetPackState({
    this.status = AssetPackStatus.idle,
    this.cached = 0,
    this.total = 0,
    this.failed = 0,
  });

  final AssetPackStatus status;
  final int cached, total, failed;

  double get progress => total == 0 ? 0 : (cached / total).clamp(0.0, 1.0);
  bool get active => status == AssetPackStatus.checking || status == AssetPackStatus.downloading;
}

final assetPackProvider = NotifierProvider<AssetPackController, AssetPackState>(AssetPackController.new);

/// Downloads and maintains the opt-in Wi-Fi offline image pack inside [skinImageCache].
/// Already-cached files are skipped, so resuming after cancel or updating after a new Riot patch only fetches
/// the missing delta.
class AssetPackController extends Notifier<AssetPackState> {
  static const concurrency = 6;
  static const meteredCheckInterval = 25;

  var _runId = 0;

  @override
  AssetPackState build() => const AssetPackState();

  /// Counts how many pack URLs are already on disk without downloading anything.
  Future<void> inspect() async {
    if (state.active) return;
    final catalog = ref.read(catalogProvider).value;
    if (catalog == null) return;
    final includeVariants = ref.read(dataSettingsProvider).value?.includeVariants ?? false;
    final urls = coreAssetUrls(catalog, includeVariants: includeVariants);
    final run = ++_runId;
    final store = ref.read(assetStoreProvider);
    state = AssetPackState(status: AssetPackStatus.checking, cached: 0, total: urls.length);

    var cached = 0;
    for (final url in urls) {
      if (_runId != run || !ref.mounted) return;
      if (await store.has(url)) cached++;
    }
    if (_runId != run || !ref.mounted) return;
    state = AssetPackState(
      status: urls.isNotEmpty && cached == urls.length ? AssetPackStatus.done : AssetPackStatus.idle,
      cached: cached,
      total: urls.length,
    );
  }

  /// Downloads missing pack images over unmetered Wi-Fi. When [auto] is true (triggered by a patch update
  /// after opting in), being on mobile data is a quiet no-op instead of showing a paused banner.
  Future<void> download({bool auto = false, bool? includeVariants}) async {
    final catalog = ref.read(catalogProvider).value;
    if (catalog == null) return;
    if (auto && state.active) return;

    final isMetered = ref.read(networkMeteredProvider);
    if (await isMetered()) {
      if (!ref.mounted) return;
      if (!auto) {
        state = AssetPackState(
          status: AssetPackStatus.pausedOnCellular,
          cached: state.cached,
          total: state.total,
        );
      }
      return;
    }

    final variants = includeVariants ?? ref.read(dataSettingsProvider).value?.includeVariants ?? false;
    final urls = coreAssetUrls(catalog, includeVariants: variants);
    final run = ++_runId;
    final store = ref.read(assetStoreProvider);
    state = AssetPackState(status: AssetPackStatus.checking, cached: 0, total: urls.length);

    final missing = Queue<String>();
    var cached = 0;
    for (final url in urls) {
      if (_runId != run || !ref.mounted) return;
      if (await store.has(url)) {
        cached++;
      } else {
        missing.add(url);
      }
    }
    if (_runId != run || !ref.mounted) return;
    if (missing.isEmpty) {
      state = AssetPackState(status: AssetPackStatus.done, cached: cached, total: urls.length);
      return;
    }

    var failed = 0;
    var sinceCheck = 0;
    var pausedOnCellular = false;
    state = AssetPackState(status: AssetPackStatus.downloading, cached: cached, total: urls.length);

    Future<void> worker() async {
      while (missing.isNotEmpty) {
        if (_runId != run || !ref.mounted || pausedOnCellular) return;
        if (sinceCheck >= meteredCheckInterval) {
          sinceCheck = 0;
          if (await isMetered()) {
            pausedOnCellular = true;
            return;
          }
          if (_runId != run || !ref.mounted) return;
        }
        if (missing.isEmpty) return;
        final url = missing.removeFirst();
        sinceCheck++;
        try {
          await store.download(url);
          cached++;
        } on Object {
          failed++;
        }
        if (_runId != run || !ref.mounted) return;
        state = AssetPackState(
          status: AssetPackStatus.downloading,
          cached: cached,
          total: urls.length,
          failed: failed,
        );
      }
    }

    await Future.wait([for (var i = 0; i < concurrency; i++) worker()]);
    if (_runId != run || !ref.mounted) return;

    final nextStatus = pausedOnCellular
        ? AssetPackStatus.pausedOnCellular
        : failed > 0
            ? AssetPackStatus.error
            : AssetPackStatus.done;
    state = AssetPackState(status: nextStatus, cached: cached, total: urls.length, failed: failed);
  }

  /// Stops an active download; files already written stay cached.
  void cancel() {
    _runId++;
    state = AssetPackState(status: AssetPackStatus.idle, cached: state.cached, total: state.total);
  }

  /// Cancels any active run and resets counts (used after clearing the cache).
  void reset() {
    _runId++;
    state = const AssetPackState();
  }
}

/// Automatically downloads missing pack images on unmetered Wi-Fi whenever the user has opted in and a new
/// catalog patch loads (or when the variants toggle turns on). Listened to from [Shell].
final assetPackAutoSyncProvider = Provider<void>((ref) {
  final settings = ref.watch(dataSettingsProvider).value;
  final manifest = ref.watch(catalogProvider.select((c) => c.value?.manifestId));
  if (settings == null || !settings.offlinePackEnabled || manifest == null) return;
  Future.microtask(() {
    if (!ref.mounted) return;
    ref.read(assetPackProvider.notifier).download(auto: true, includeVariants: settings.includeVariants).ignore();
  });
});

/// Total bytes of regular files recursively inside [dir], or 0 when missing.
Future<int> directoryBytes(Directory dir) async {
  if (!await dir.exists()) return 0;
  var total = 0;
  try {
    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is File) {
        try {
          total += await entity.length();
        } on FileSystemException {
          // File may have been evicted concurrently.
        }
      }
    }
  } on FileSystemException {
    // Directory may have been cleared concurrently.
    return 0;
  }
  return total;
}

/// Human-readable size like "0 B", "450 KB", "103.4 MB".
String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  if (bytes < 1024 * 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}
