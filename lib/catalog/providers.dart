import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import 'model.dart';
import 'store.dart';

/// Overridden in `main` once the files dir is known.
final catalogStoreProvider = Provider<CatalogStore>((ref) => throw UnimplementedError('override in main'));

final catalogProvider = AsyncNotifierProvider<CatalogNotifier, Catalog>(CatalogNotifier.new);

/// Shows the cached catalog immediately and checks for a new patch in the background.
/// With no cache, the first download is the loading state.
class CatalogNotifier extends AsyncNotifier<Catalog> {
  static const checkCooldown = Duration(minutes: 5);
  static const failureCooldown = Duration(seconds: 30);

  DateTime? _nextCheck;

  DateTime _now() => ref.read(clockProvider)();

  @override
  Future<Catalog> build() async {
    final store = ref.watch(catalogStoreProvider);
    final cached = await store.load();
    if (cached == null) return (await store.sync(force: true))!;
    _nextCheck = _now().add(checkCooldown);
    unawaited(_sync(store: store));
    return cached;
  }

  /// Checks `/v1/version` at most once per [checkCooldown], downloading when a new patch is live.
  Future<void> checkForUpdates() async {
    final now = _now();
    if (_nextCheck case final next? when now.isBefore(next)) return;
    _nextCheck = now.add(checkCooldown);
    final ok = await _sync();
    if (!ok && ref.mounted) _nextCheck = _now().add(failureCooldown);
  }

  /// Pull-to-refresh: syncs now, ignoring [checkCooldown] and metered-network deferral.
  Future<bool> refresh() => _sync(allowMetered: true);

  Future<bool> _sync({CatalogStore? store, bool allowMetered = false}) async {
    try {
      final target = store ?? ref.read<CatalogStore>(catalogStoreProvider);
      final fresh = await target.sync(allowMetered: allowMetered);
      if (fresh != null && ref.mounted) state = AsyncData(fresh);
      return true;
    } on Object {
      return false;
    }
  }
}
