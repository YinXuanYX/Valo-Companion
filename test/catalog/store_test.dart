import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/catalog/store.dart';

import '../support/fake_http.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('catalog_test'));
  tearDown(() async {
    FakeHttp.closeAll();
    await dir.delete(recursive: true);
  });

  CatalogStore storeWith(FakeHttp http) => CatalogStore(dir, http.dio());

  test('nothing cached: load returns null', () async {
    expect(await storeWith(FakeHttp({})).load(), isNull);
  });

  test('after a sync the catalog loads offline', () async {
    final synced = await storeWith(FakeHttp(valapiRoutes())).sync();
    expect(synced!.skins, hasLength(10));

    final offline = FakeHttp({}); // every request would 404
    final loaded = await storeWith(offline).load();
    expect(loaded!.skins, hasLength(10));
    expect(loaded.manifestId, 'M1');
    expect(offline.requests, isEmpty);
  });

  test('same patch: only /v1/version is requested', () async {
    await storeWith(FakeHttp(valapiRoutes())).sync();
    final http = FakeHttp(valapiRoutes());
    expect(await storeWith(http).sync(), isNull);
    expect(http.requests, ['/v1/version']);
  });

  test('new patch with a failing endpoint keeps the last good catalog', () async {
    await storeWith(FakeHttp(valapiRoutes(manifestId: 'M1'))).sync();
    final routes = valapiRoutes(manifestId: 'M2')..['/v1/bundles'] = (500, '{}');
    await expectLater(storeWith(FakeHttp(routes)).sync(), throwsA(anything));

    final loaded = await storeWith(FakeHttp({})).load();
    expect(loaded!.manifestId, 'M1');
    expect(loaded.skins, hasLength(10));
  });

  test('new patch replaces the cache', () async {
    await storeWith(FakeHttp(valapiRoutes(manifestId: 'M1'))).sync();
    expect((await storeWith(FakeHttp(valapiRoutes(manifestId: 'M2'))).sync())!.manifestId, 'M2');
    expect((await storeWith(FakeHttp({})).load())!.manifestId, 'M2');
  });

  test('same patch but a week-old cache: downloads again; a day-old cache does not', () async {
    var now = DateTime(2026, 11, 1);
    CatalogStore at(FakeHttp http) => CatalogStore(dir, http.dio(), clock: () => now);
    await at(FakeHttp(valapiRoutes())).sync();

    now = now.add(const Duration(days: 1));
    final dayLater = FakeHttp(valapiRoutes());
    expect(await at(dayLater).sync(), isNull);
    expect(dayLater.requests, ['/v1/version']);

    now = now.add(const Duration(days: 7));
    final weekLater = FakeHttp(valapiRoutes());
    expect(await at(weekLater).sync(), isNotNull);
    expect(weekLater.requests, contains('/v1/weapons'));
  });

  test('a corrupt cache file loads as null instead of crashing', () async {
    await storeWith(FakeHttp(valapiRoutes())).sync();
    await File('${dir.path}/weapons.json').writeAsString('{not json');
    expect(await storeWith(FakeHttp({})).load(), isNull);
  });
}
