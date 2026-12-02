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
  static const resyncCooldown = Duration(minutes: 5);
  static const checkCooldown = Duration(minutes: 5);
  static const failureCooldown = Duration(seconds: 30);
  static const manualCooldown = Duration(seconds: 15);

  DateTime? _nextCheck;
  DateTime? _nextAutoResync;
  DateTime? _nextManualForce;

  DateTime _now() => ref.read(clockProvider)();

  @override
  Future<Catalog> build() async {
    final store = ref.watch(catalogStoreProvider);
    final cached = await store.load();
    if (cached == null) return (await store.sync(force: true))!;
    _nextCheck = _now().add(checkCooldown);
    unawaited(_sync(force: false, store: store));
    return cached;
  }

  /// Checks `/v1/version` at most once per [checkCooldown], downloading when a new patch is live.
  Future<void> checkForUpdates() async {
    final now = _now();
    if (_nextCheck case final next? when now.isBefore(next)) return;
    _nextCheck = now.add(checkCooldown);
    final ok = await _sync(force: false);
    if (!ok && ref.mounted) _nextCheck = _now().add(failureCooldown);
  }

  /// Called when the shop or loadout shows an item or bundle the catalog can't render yet (e.g. released
  /// before valorant-api.com updated). Forces a cache-busted download at most once per [resyncCooldown].
  Future<void> resyncIfNeeded() async {
    final now = _now();
    if (_nextAutoResync case final next? when now.isBefore(next)) return;
    _nextAutoResync = now.add(resyncCooldown);
    final ok = await _sync(force: true);
    if (!ok && ref.mounted) _nextAutoResync = _now().add(failureCooldown);
  }

  /// User-initiated refresh. Forced pulls bypass the CDN cache at most once per [manualCooldown]; a failure
  /// clears the cooldown so the user can retry immediately.
  Future<void> refresh({bool force = false}) async {
    if (force) {
      final now = _now();
      if (_nextManualForce case final next? when now.isBefore(next)) return;
      _nextManualForce = now.add(manualCooldown);
    }
    final ok = await _sync(force: force);
    if (force && !ok) _nextManualForce = null;
  }

  Future<bool> _sync({required bool force, CatalogStore? store}) async {
    try {
      final target = store ?? ref.read<CatalogStore>(catalogStoreProvider);
      final fresh = await target.sync(force: force);
      if (fresh != null && ref.mounted) state = AsyncData(fresh);
      return true;
    } on Object {
      return false;
    }
  }
}
