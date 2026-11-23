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
  @override
  Future<Catalog> build() async {
    final store = ref.watch(catalogStoreProvider);
    final cached = await store.load();
    if (cached == null) return (await store.sync(force: true))!;
    unawaited(_refresh(store));
    return cached;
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
