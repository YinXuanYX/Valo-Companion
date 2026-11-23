import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'model.dart';
import 'store.dart';

/// Overridden in `main` once the files dir is known.
final catalogStoreProvider = Provider<CatalogStore>((ref) => throw UnimplementedError('override in main'));

final catalogProvider = AsyncNotifierProvider<CatalogNotifier, Catalog>(CatalogNotifier.new);

/// Shows the cached catalog immediately and checks for a new patch in the background.
/// With no cache, the first download is the loading state.
class CatalogNotifier extends AsyncNotifier<Catalog> {
  bool _resynced = false;

  @override
  Future<Catalog> build() async {
    final store = ref.watch(catalogStoreProvider);
    final cached = await store.load();
    if (cached == null) return (await store.sync(force: true))!;
    unawaited(_refresh(store));
    return cached;
  }

  /// Called when the shop shows an item the catalog can't name (e.g. released before valorant-api.com
  /// updated). Forces one download per app session; later misses wait for the next launch.
  Future<void> resyncOnce() async {
    if (_resynced) return;
    _resynced = true;
    try {
      final fresh = await ref.read(catalogStoreProvider).sync(force: true);
      if (fresh != null && ref.mounted) state = AsyncData(fresh);
    } on Object {
      // Keep the current catalog; the unknown item stays a placeholder until a later launch.
    }
  }

  Future<void> _refresh(CatalogStore store) async {
    try {
      final fresh = await store.sync();
      if (fresh != null && ref.mounted) state = AsyncData(fresh);
    } on Object {
      // Offline or API down: keep the cached catalog and try again next launch.
    }
  }
}
