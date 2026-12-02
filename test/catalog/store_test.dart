import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/catalog/parse.dart' show catalogEndpoints;
import 'package:valo_companion/catalog/store.dart';

import '../support/fake_http.dart';

class _DelayedHttp implements HttpClientAdapter {
  _DelayedHttp(this._inner, this.delay);
  final FakeHttp _inner;
  final Duration delay;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancel) async {
    await Future<void>.delayed(delay);
    return _inner.fetch(options, requestStream, cancel);
  }

  @override
  void close({bool force = false}) => _inner.close(force: force);
}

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

  test('forced sync sends cb on /v1/version and all 13 endpoints; same-patch sync sends no query params', () async {
    final now = DateTime.utc(2026, 12, 1, 12);
    await CatalogStore(dir, FakeHttp(valapiRoutes(manifestId: 'M1')).dio(), clock: () => now).sync();

    final samePatch = FakeHttp(valapiRoutes(manifestId: 'M1'));
    expect(await CatalogStore(dir, samePatch.dio(), clock: () => now).sync(), isNull);
    expect(samePatch.sent, hasLength(1));
    expect(samePatch.sent.single.uri.path, '/v1/version');
    expect(samePatch.sent.single.uri.queryParameters, isEmpty);

    final forced = FakeHttp(valapiRoutes(manifestId: 'M1'));
    final catalog = await CatalogStore(dir, forced.dio(), clock: () => now).sync(force: true);
    expect(catalog!.manifestId, 'M1');
    expect(forced.sent, hasLength(1 + catalogEndpoints.length));

    final versionReq = forced.sent.singleWhere((o) => o.uri.path == '/v1/version');
    expect(versionReq.uri.queryParameters['cb'], isNotNull);
    expect(versionReq.uri.queryParameters['cb'], isNotEmpty);

    final dataReqs = forced.sent.where((o) => o.uri.path != '/v1/version').toList();
    expect(dataReqs, hasLength(catalogEndpoints.length));
    for (final req in dataReqs) {
      expect(req.uri.queryParameters['cb'], isNotNull, reason: req.uri.path);
      expect(req.uri.queryParameters['cb'], isNotEmpty, reason: req.uri.path);
    }
    final agentsReq = dataReqs.singleWhere((o) => o.uri.path == '/v1/agents');
    expect(agentsReq.uri.queryParameters['isPlayableCharacter'], 'true');
  });

  test('non-forced patch change sends v=<manifestId> on all 13 endpoints while preserving existing query params', () async {
    await storeWith(FakeHttp(valapiRoutes(manifestId: 'M1'))).sync();

    final http = FakeHttp(valapiRoutes(manifestId: 'M2'));
    final catalog = await storeWith(http).sync();
    expect(catalog!.manifestId, 'M2');
    expect(http.sent, hasLength(1 + catalogEndpoints.length));

    final versionReq = http.sent.singleWhere((o) => o.uri.path == '/v1/version');
    expect(versionReq.uri.queryParameters, isEmpty);

    final dataReqs = http.sent.where((o) => o.uri.path != '/v1/version').toList();
    expect(dataReqs, hasLength(catalogEndpoints.length));
    for (final req in dataReqs) {
      expect(req.uri.queryParameters['v'], 'M2', reason: req.uri.path);
      expect(req.uri.queryParameters.containsKey('cb'), isFalse, reason: req.uri.path);
    }
    final agentsReq = dataReqs.singleWhere((o) => o.uri.path == '/v1/agents');
    expect(agentsReq.uri.queryParameters['isPlayableCharacter'], 'true');
  });

  test('concurrent sync() and sync(force: true) coalesce cleanly without duplicate downloads or temp-file races', () async {
    await storeWith(FakeHttp(valapiRoutes(manifestId: 'M1'))).sync();

    final patchHttp = FakeHttp(valapiRoutes(manifestId: 'M2'));
    final patchDio = Dio()..httpClientAdapter = _DelayedHttp(patchHttp, const Duration(milliseconds: 20));
    final patchStore = CatalogStore(dir, patchDio);

    final patchResults = await Future.wait([patchStore.sync(), patchStore.sync(force: true)]);
    expect(patchResults[0]?.manifestId, 'M2');
    expect(patchResults[1]?.manifestId, 'M2');
    expect(patchHttp.requests.where((p) => p == '/v1/weapons'), hasLength(1));

    final sameHttp = FakeHttp(valapiRoutes(manifestId: 'M2'));
    final sameDio = Dio()..httpClientAdapter = _DelayedHttp(sameHttp, const Duration(milliseconds: 20));
    final sameStore = CatalogStore(dir, sameDio);

    final mixed = await Future.wait([sameStore.sync(), sameStore.sync(force: true)]);
    expect(mixed[0], isNull);
    expect(mixed[1]?.manifestId, 'M2');
    expect(sameHttp.requests.where((p) => p == '/v1/weapons'), hasLength(1));

    final bothForced = await Future.wait([sameStore.sync(force: true), sameStore.sync(force: true)]);
    expect(bothForced[0]?.manifestId, 'M2');
    expect(bothForced[1]?.manifestId, 'M2');
    expect(sameHttp.requests.where((p) => p == '/v1/weapons'), hasLength(2));
  });
}
