import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/catalog/store.dart';

import '../support/fake_http.dart';

class _TrackedStore extends CatalogStore {
  _TrackedStore(super.dir, super.dio, {super.clock});
  final firstSyncDone = Completer<void>();

  @override
  Future<Catalog?> sync({bool force = false}) async {
    try {
      return await super.sync(force: force);
    } finally {
      if (!firstSyncDone.isCompleted) firstSyncDone.complete();
    }
  }
}

void main() {
  late Directory dir;
  late DateTime now;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('catalog_providers_test');
    now = DateTime.utc(2026, 12, 1, 12);
  });
  tearDown(() {
    FakeHttp.closeAll();
    dir.deleteSync(recursive: true);
  });

  ProviderContainer containerWith(FakeHttp http) {
    final c = ProviderContainer(overrides: [
      clockProvider.overrideWithValue(() => now),
      catalogStoreProvider.overrideWithValue(CatalogStore(dir, http.dio(), clock: () => now)),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('an unknown shop item forces one catalog download within resyncCooldown, then retries after cooldown', () async {
    final http = FakeHttp(valapiRoutes());
    final c = containerWith(http);
    await c.read(catalogProvider.future); // first launch: one full download
    int downloads() => http.requests.where((p) => p == '/v1/weapons').length;
    expect(downloads(), 1);

    final notifier = c.read(catalogProvider.notifier);
    await notifier.resyncIfNeeded();
    await notifier.resyncIfNeeded();
    await notifier.resyncIfNeeded();
    expect(downloads(), 2);

    now = now.add(CatalogNotifier.resyncCooldown - const Duration(seconds: 1));
    await notifier.resyncIfNeeded();
    expect(downloads(), 2);

    now = now.add(const Duration(seconds: 1));
    await notifier.resyncIfNeeded();
    expect(downloads(), 3);
  });

  test('a failed auto-resync retries after failureCooldown instead of waiting the full resyncCooldown', () async {
    final http = FakeHttp(valapiRoutes());
    final c = containerWith(http);
    await c.read(catalogProvider.future);
    int versionChecks() => http.requests.where((p) => p == '/v1/version').length;
    int downloads() => http.requests.where((p) => p == '/v1/weapons').length;
    expect((versionChecks(), downloads()), (1, 1));

    final notifier = c.read(catalogProvider.notifier);
    http.sequences['/v1/version'] = [(500, '{}')];
    await notifier.resyncIfNeeded();
    expect((versionChecks(), downloads()), (2, 1));

    now = now.add(CatalogNotifier.failureCooldown - const Duration(seconds: 1));
    await notifier.resyncIfNeeded();
    expect((versionChecks(), downloads()), (2, 1));

    now = now.add(const Duration(seconds: 1));
    await notifier.resyncIfNeeded();
    expect((versionChecks(), downloads()), (3, 2));
  });

  test('manual forced refresh bypasses auto-resync cooldown, respects manualCooldown, and clears cooldown on failure', () async {
    final http = FakeHttp(valapiRoutes());
    final c = containerWith(http);
    await c.read(catalogProvider.future);
    int downloads() => http.requests.where((p) => p == '/v1/weapons').length;
    expect(downloads(), 1);

    final notifier = c.read(catalogProvider.notifier);
    await notifier.resyncIfNeeded();
    expect(downloads(), 2);

    await notifier.refresh(force: true);
    expect(downloads(), 3);

    now = now.add(CatalogNotifier.manualCooldown - const Duration(seconds: 1));
    await notifier.refresh(force: true);
    expect(downloads(), 3);

    now = now.add(const Duration(seconds: 1));
    http.sequences['/v1/version'] = [(500, '{}')];
    await notifier.refresh(force: true);
    expect(downloads(), 3);

    await notifier.refresh(force: true);
    expect(downloads(), 4);
  });

  /// A phone that synced patch M1 yesterday launches while valorant-api.com's CDN holds `/v1/version` (fetched
  /// by another client), then valorant-api.com publishes M2.
  Future<ProviderContainer> launchThenPublishPatch() async {
    await CatalogStore(dir, FakeHttp(valapiRoutes(manifestId: 'M1')).dio(), clock: () => now).sync();
    final origin = FakeHttp(valapiRoutes(manifestId: 'M1'));
    final cdn = FakeCdn(origin);
    await cdn.dio().get<Object>('https://valorant-api.com/v1/version');
    final store = _TrackedStore(dir, cdn.dio(), clock: () => now);
    final c = ProviderContainer(overrides: [
      clockProvider.overrideWithValue(() => now),
      catalogStoreProvider.overrideWithValue(store),
    ]);
    addTearDown(c.dispose);
    expect((await c.read(catalogProvider.future)).manifestId, 'M1');
    await store.firstSyncDone.future;
    origin.routes['/v1/version'] = valapiRoutes(manifestId: 'M2')['/v1/version']!;
    return c;
  }

  test('an automatic check sees a new patch at once, even while the CDN still serves the old /v1/version', () async {
    final c = await launchThenPublishPatch();
    now = now.add(CatalogNotifier.checkCooldown);
    await c.read(catalogProvider.notifier).checkForUpdates();
    expect(c.read(catalogProvider).value!.manifestId, 'M2');
  });

  test('a pull sees a new patch at once, even while the CDN still serves the old /v1/version', () async {
    final c = await launchThenPublishPatch();
    await c.read(catalogProvider.notifier).refresh();
    expect(c.read(catalogProvider).value!.manifestId, 'M2');
  });

  test('checkForUpdates checks /v1/version after checkCooldown and updates state when a new patch arrives', () async {
    await CatalogStore(dir, FakeHttp(valapiRoutes(manifestId: 'M1')).dio(), clock: () => now).sync();

    final http = FakeHttp(valapiRoutes(manifestId: 'M1'));
    final store = _TrackedStore(dir, http.dio(), clock: () => now);
    final c = ProviderContainer(overrides: [
      clockProvider.overrideWithValue(() => now),
      catalogStoreProvider.overrideWithValue(store),
    ]);
    addTearDown(c.dispose);

    final initial = await c.read(catalogProvider.future);
    expect(initial.manifestId, 'M1');
    await store.firstSyncDone.future;
    expect(http.requests.where((p) => p == '/v1/version'), hasLength(1));

    final notifier = c.read(catalogProvider.notifier);
    http.routes['/v1/version'] = valapiRoutes(manifestId: 'M2')['/v1/version']!;
    await notifier.checkForUpdates();
    expect(c.read(catalogProvider).value!.manifestId, 'M1');

    now = now.add(CatalogNotifier.checkCooldown);
    await notifier.checkForUpdates();
    expect(c.read(catalogProvider).value!.manifestId, 'M2');
  });
}
