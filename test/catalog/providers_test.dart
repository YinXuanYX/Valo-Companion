import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/catalog/store.dart';

import '../support/fake_http.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('catalog_providers_test'));
  tearDown(() {
    FakeHttp.closeAll();
    dir.deleteSync(recursive: true);
  });

  test('an unknown shop item forces one catalog download per session, not one per rebuild', () async {
    final http = FakeHttp(valapiRoutes());
    final c = ProviderContainer(overrides: [catalogStoreProvider.overrideWithValue(CatalogStore(dir, http.dio()))]);
    addTearDown(c.dispose);
    await c.read(catalogProvider.future); // first launch: one full download
    int downloads() => http.requests.where((p) => p == '/v1/weapons').length;
    expect(downloads(), 1);

    final notifier = c.read(catalogProvider.notifier);
    await notifier.resyncOnce();
    await notifier.resyncOnce();
    await notifier.resyncOnce();
    expect(downloads(), 2);
  });
}
