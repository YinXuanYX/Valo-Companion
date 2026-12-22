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
  Future<Catalog?> sync({bool force = false, bool allowMetered = false}) async {
    try {
      return await super.sync(force: force, allowMetered: allowMetered);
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

  /// Launches on cached patch M1 behind a CDN that already holds the M1 `/v1/version`, then publishes M2 at the origin.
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
