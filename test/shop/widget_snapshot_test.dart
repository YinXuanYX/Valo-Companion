import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/catalog/store.dart';
import 'package:valo_companion/collection/wishlist.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/main.dart';
import 'package:valo_companion/shop/model.dart';
import 'package:valo_companion/shop/shop_controller.dart';
import 'package:valo_companion/shop/widget_snapshot.dart';

import '../catalog/parse_test.dart' show fixtureData, named, parse;
import '../collection/history_test.dart' show shopOf;
import '../support/fake_http.dart';
import '../support/temp_dir.dart';

class _TestCatalog extends CatalogNotifier {
  _TestCatalog(this.futureCatalog);
  final Future<Catalog> futureCatalog;
  @override
  Future<Catalog> build() => futureCatalog;
}

class _TestShop extends ShopController {
  _TestShop(this.futureShop);
  final Future<Shop?> futureShop;
  @override
  Future<Shop?> build() => futureShop;
}

Future<void> _waitUntil(bool Function() done, {Duration timeout = const Duration(seconds: 5)}) async {
  final limit = DateTime.now().add(timeout);
  while (!done() && DateTime.now().isBefore(limit)) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  await Future<void>.delayed(const Duration(milliseconds: 20));
}

void main() {
  final catalog = parse(fixtureData());
  final odin = named(catalog, 'Altitude Odin');
  final rgx = named(catalog, 'RGX 11z Pro Vandal');
  final blade = named(catalog, 'RGX 11z Pro Blade');
  final aristocrat = named(catalog, 'Aristocrat Vandal');
  const account = Account(puuid: Puuid('p1'), shard: Shard.ap, gameName: 'Player', tagLine: 'TAG');

  group('widgetSnapshot', () {
    test('signed out, session expired, and signed in with no shop', () {
      expect(
        widgetSnapshot(session: const SignedOut(), shop: null, wishlist: {odin.id}, catalog: catalog).toJson(),
        {'v': 1, 'status': 'signedOut', 'wishlistHit': false, 'skins': <Object>[]},
      );
      expect(
        widgetSnapshot(session: const Expired(account), shop: null, wishlist: {odin.id}, catalog: catalog).toJson(),
        {'v': 1, 'status': 'sessionExpired', 'wishlistHit': false, 'skins': <Object>[]},
      );
      expect(
        widgetSnapshot(session: const SignedIn(account), shop: null, wishlist: {odin.id}, catalog: catalog).toJson(),
        {'v': 1, 'status': 'noShop', 'wishlistHit': false, 'skins': <Object>[]},
      );
    });

    test('signed in with shop preserves order, prices, tier colours, wishlist hits, and unknown skins', () {
      final expires = DateTime.utc(2026, 11, 25, 0, 0);
      final base = shopOf([odin, rgx, blade, aristocrat], expires);
      final shop = Shop(
        daily: [
          DailyOffer(offerId: odin.levels.first.id, vp: 1275),
          DailyOffer(offerId: rgx.levels.first.id, vp: 2175),
          const DailyOffer(offerId: SkinLevelId('missing-offer-uuid'), vp: 1775),
          DailyOffer(offerId: named(catalog, 'Standard Vandal').levels.first.id, vp: 875),
        ],
        dailyExpiresAt: expires,
        bundles: base.bundles,
        nightMarket: null,
        accessories: null,
        fetchedAt: base.fetchedAt,
      );

      final snap = widgetSnapshot(
        session: const SignedIn(account),
        shop: shop,
        wishlist: {rgx.id},
        catalog: catalog,
      );

      expect(snap.status, WidgetStatus.ok);
      expect(snap.expiresAt, expires);
      expect(snap.wishlistHit, isTrue);
      expect(snap.skins, hasLength(4));

      expect(snap.skins[0].name, 'Altitude Odin');
      expect(snap.skins[0].vp, 1275);
      expect(snap.skins[0].tierArgb, odin.tier!.argb);
      expect(snap.skins[0].starred, isFalse);
      expect(snap.skins[0].thumb, '${odin.id.value}.png');
      expect(snap.skins[0].imageUrl, odin.icon);

      expect(snap.skins[1].name, 'RGX 11z Pro Vandal');
      expect(snap.skins[1].vp, 2175);
      expect(snap.skins[1].tierArgb, rgx.tier!.argb);
      expect(snap.skins[1].starred, isTrue);
      expect(snap.skins[1].thumb, '${rgx.id.value}.png');
      expect(snap.skins[1].imageUrl, rgx.icon);

      expect(snap.skins[2].name, 'New skin');
      expect(snap.skins[2].vp, 1775);
      expect(snap.skins[2].tierArgb, Palette.muted.toARGB32());
      expect(snap.skins[2].starred, isFalse);
      expect(snap.skins[2].thumb, 'missing-offer-uuid.png');
      expect(snap.skins[2].imageUrl, isNull);

      expect(snap.skins[3].name, 'Standard Vandal');
      expect(snap.skins[3].tierArgb, Palette.muted.toARGB32());
      expect(snap.skins[3].starred, isFalse);

      final noHits = widgetSnapshot(session: const SignedIn(account), shop: shop, wishlist: const {}, catalog: catalog);
      expect(noHits.wishlistHit, isFalse);
    });

    test('toJson matches the exact Kotlin schema without imageUrl', () {
      final snap = WidgetSnapshot(
        status: WidgetStatus.ok,
        expiresAt: DateTime.fromMillisecondsSinceEpoch(1764720000000, isUtc: true),
        skins: const [
          WidgetSkin(
            name: 'Prime Vandal',
            vp: 1775,
            tierArgb: 4294901760,
            starred: true,
            thumb: 'prime.png',
            imageUrl: 'https://media.valorant-api.com/prime.png',
          ),
        ],
      );
      expect(
        jsonEncode(snap.toJson()),
        '{"v":1,"status":"ok","expiresAtMs":1764720000000,"wishlistHit":true,'
        '"skins":[{"name":"Prime Vandal","vp":1775,"tierArgb":4294901760,"starred":true,"thumb":"prime.png"}]}',
      );
    });
  });

  group('writeShopWidget', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('widget_snapshot_test'));
    tearDown(() {
      FakeHttp.closeAll();
      deleteTempDir(dir);
    });

    test('downloads missing thumbnails, deletes stale ones, writes JSON, calls redraw, and skips downloads on repeat',
        () async {
      final thumbs = Directory('${dir.path}/widget_thumbs')..createSync();
      File('${thumbs.path}/stale.png').writeAsStringSync('old');
      File('${thumbs.path}/skin1.png').writeAsStringSync('cached-1');

      final http = FakeHttp({
        '/img/skin1.png': (200, 'new-1'),
        '/img/skin2.png': (200, 'png-2'),
      });
      const snapshot = WidgetSnapshot(
        status: WidgetStatus.ok,
        skins: [
          WidgetSkin(name: 'Skin 1', vp: 1275, tierArgb: 0xFF5A9FE2, starred: false, thumb: 'skin1.png', imageUrl: 'https://x/img/skin1.png'),
          WidgetSkin(name: 'Skin 2', vp: 1775, tierArgb: 0xFFD1548D, starred: true, thumb: 'skin2.png', imageUrl: 'https://x/img/skin2.png'),
          WidgetSkin(name: 'New skin', vp: 875, tierArgb: 0xFF8E9AA3, starred: false, thumb: 'offer3.png'),
        ],
      );

      var redraws = 0;
      await writeShopWidget(filesDir: dir.path, snapshot: snapshot, dio: http.dio(), redraw: () async => redraws++);

      expect(redraws, 1);
      expect(http.requests, ['/img/skin2.png']);
      expect(thumbs.listSync().map((e) => e.uri.pathSegments.last), unorderedEquals(['skin1.png', 'skin2.png']));
      expect(File('${thumbs.path}/skin1.png').readAsStringSync(), 'cached-1');
      expect(File('${thumbs.path}/skin2.png').readAsStringSync(), 'png-2');
      expect(jsonDecode(File('${dir.path}/widget_shop.json').readAsStringSync()), snapshot.toJson());

      await writeShopWidget(filesDir: dir.path, snapshot: snapshot, dio: http.dio(), redraw: () async => redraws++);
      expect(redraws, 2);
      expect(http.requests, ['/img/skin2.png']);
      expect(thumbs.listSync().map((e) => e.uri.pathSegments.last), unorderedEquals(['skin1.png', 'skin2.png']));
    });

    test('never throws when a thumbnail fails or redraw throws MissingPluginException / PlatformException', () async {
      final http = FakeHttp({
        '/img/good.png': (200, 'good-bytes'),
        '/img/bad.png': (500, 'err'),
      });
      const snapshot = WidgetSnapshot(
        status: WidgetStatus.ok,
        skins: [
          WidgetSkin(name: 'Good', vp: 1275, tierArgb: 0xFF5A9FE2, starred: false, thumb: 'good.png', imageUrl: 'https://x/img/good.png'),
          WidgetSkin(name: 'Bad', vp: 1775, tierArgb: 0xFFD1548D, starred: false, thumb: 'bad.png', imageUrl: 'https://x/img/bad.png'),
        ],
      );

      await writeShopWidget(
        filesDir: dir.path,
        snapshot: snapshot,
        dio: http.dio(),
        redraw: () async => throw MissingPluginException('missing'),
      );

      final thumbs = Directory('${dir.path}/widget_thumbs');
      expect(thumbs.listSync().map((e) => e.uri.pathSegments.last), ['good.png']);
      expect(File('${thumbs.path}/good.png').readAsStringSync(), 'good-bytes');
      expect(jsonDecode(File('${dir.path}/widget_shop.json').readAsStringSync()), snapshot.toJson());

      await writeShopWidget(
        filesDir: dir.path,
        snapshot: const WidgetSnapshot(status: WidgetStatus.signedOut),
        dio: http.dio(),
        redraw: () async => throw PlatformException(code: 'err'),
      );
      expect(thumbs.listSync(), isEmpty);
      expect(jsonDecode(File('${dir.path}/widget_shop.json').readAsStringSync())['status'], 'signedOut');
    });
  });

  group('shopWidgetProvider', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('widget_provider_test'));
    tearDown(() {
      FakeHttp.closeAll();
      deleteTempDir(dir);
    });

    test('waits for catalog, wishlist, and shop on start before writing noShop', () async {
      final accountFile = File('${dir.path}/account.json')..writeAsStringSync(jsonEncode(account.toJson()));
      final catalogCompleter = Completer<Catalog>();
      final shopCompleter = Completer<Shop?>();
      var redraws = 0;

      final container = ProviderContainer(retry: noRetry, overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        dioProvider.overrideWithValue(FakeHttp({}).dio()),
        accountFileProvider.overrideWithValue(accountFile),
        catalogProvider.overrideWith(() => _TestCatalog(catalogCompleter.future)),
        shopProvider.overrideWith(() => _TestShop(shopCompleter.future)),
        shopWidgetRedrawProvider.overrideWithValue(() async => redraws++),
      ]);
      addTearDown(container.dispose);

      container.listen(shopWidgetProvider, (_, _) {});
      await container.read(wishlistProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final snapshotFile = File('${dir.path}/widget_shop.json');
      expect(snapshotFile.existsSync(), isFalse);

      catalogCompleter.complete(catalog);
      await container.read(catalogProvider.future);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(snapshotFile.existsSync(), isFalse);
      expect(redraws, 0);

      shopCompleter.complete(null);
      await _waitUntil(() => snapshotFile.existsSync() && redraws == 1);
      expect((jsonDecode(snapshotFile.readAsStringSync()) as Map<String, dynamic>)['status'], 'noShop');
    });

    test('writes ok snapshot, updates on wishlist toggle, and writes signedOut on signOut', () async {
      final accountFile = File('${dir.path}/account.json')..writeAsStringSync(jsonEncode(account.toJson()));
      final shop = shopOf([odin, rgx, blade, aristocrat], DateTime.utc(2026, 11, 25));
      final http = FakeHttp({
        for (final s in [odin, rgx, blade, aristocrat]) Uri.parse(s.icon!).path: (200, 'img-${s.name}'),
      });
      var redraws = 0;

      final container = ProviderContainer(retry: noRetry, overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        dioProvider.overrideWithValue(http.dio()),
        accountFileProvider.overrideWithValue(accountFile),
        clearCookiesProvider.overrideWithValue(() async {}),
        catalogProvider.overrideWith(() => _TestCatalog(Future.value(catalog))),
        shopProvider.overrideWith(() => _TestShop(Future.value(shop))),
        shopWidgetRedrawProvider.overrideWithValue(() async => redraws++),
      ]);
      addTearDown(container.dispose);

      container.listen(shopWidgetProvider, (_, _) {});
      final snapshotFile = File('${dir.path}/widget_shop.json');
      await _waitUntil(() => redraws >= 1 && snapshotFile.existsSync());

      var json = jsonDecode(snapshotFile.readAsStringSync()) as Map<String, dynamic>;
      expect(json['status'], 'ok');
      expect(json['wishlistHit'], isFalse);
      expect(json['skins'], hasLength(4));
      expect(Directory('${dir.path}/widget_thumbs').listSync(), hasLength(4));

      await container.read(wishlistProvider.notifier).toggle(rgx.id);
      await _waitUntil(() => redraws >= 2);
      json = jsonDecode(snapshotFile.readAsStringSync()) as Map<String, dynamic>;
      expect(json['wishlistHit'], isTrue);
      expect((json['skins'] as List)[1]['starred'], isTrue);

      await container.read(authProvider.notifier).signOut();
      await _waitUntil(() => redraws >= 3);
      json = jsonDecode(snapshotFile.readAsStringSync()) as Map<String, dynamic>;
      expect(json['status'], 'signedOut');
      expect(Directory('${dir.path}/widget_thumbs').listSync(), isEmpty);
    });

    testWidgets('Shell keeps shopWidgetProvider alive and calls injected redraw', (tester) async {
      const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProviderChannel, (_) async => dir.path);
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(pathProviderChannel, null));

      final accountFile = File('${dir.path}/account.json')..writeAsStringSync(jsonEncode(account.toJson()));
      final shop = shopOf([odin, rgx, blade, aristocrat], DateTime.now().add(const Duration(hours: 5)));
      final http = FakeHttp({
        for (final s in [odin, rgx, blade, aristocrat]) Uri.parse(s.icon!).path: (200, 'img-${s.name}'),
      });
      var redraws = 0;

      await tester.pumpWidget(appScope(
        overrides: [
          filesDirProvider.overrideWithValue(dir.path),
          dioProvider.overrideWithValue(http.dio()),
          catalogStoreProvider.overrideWithValue(CatalogStore(Directory('${dir.path}/catalog'), http.dio())),
          accountFileProvider.overrideWithValue(accountFile),
          reauthProvider.overrideWithValue(
              () async => const Reauthed(RiotTokens(accessToken: 'A', idToken: 'I', expiresIn: Duration(hours: 1)))),
          clearCookiesProvider.overrideWithValue(() async {}),
          catalogProvider.overrideWith(() => _TestCatalog(Future.value(catalog))),
          shopProvider.overrideWith(() => _TestShop(Future.value(shop))),
          shopWidgetRedrawProvider.overrideWithValue(() async => redraws++),
        ],
        child: const ValoApp(),
      ));

      final snapshotFile = File('${dir.path}/widget_shop.json');
      final limit = DateTime.now().add(const Duration(seconds: 5));
      while (redraws < 1 && DateTime.now().isBefore(limit)) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(redraws, greaterThanOrEqualTo(1));
      expect((jsonDecode(snapshotFile.readAsStringSync()) as Map<String, dynamic>)['status'], 'ok');
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 11));
    });
  });
}
