import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/shop_tab.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/catalog/store.dart';
import 'package:valo_companion/collection/wishlist.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/main.dart';
import 'package:valo_companion/owned/model.dart' show chromaType, skinLevelType;
import 'package:valo_companion/riot/wallet.dart';
import 'package:valo_companion/shop/model.dart';
import 'package:valo_companion/shop/reveals.dart';
import 'package:valo_companion/shop/shop_controller.dart';

import '../catalog/parse_test.dart' show fixtureData, parse, named;
import '../collection/history_test.dart' show shopOf;
import '../support/fake_http.dart';
import '../support/pump_until.dart';
import '../support/temp_dir.dart';

const _graveMattersId = 'afdba6be-446d-81c3-bf8d-20a6a1cc5af0';

String _bundlesWithoutGraveMatters() {
  final raw = jsonDecode(File('test/fixtures/valapi/bundles.json').readAsStringSync()) as Map<String, dynamic>;
  raw['data'] = (raw['data'] as List)
      .cast<Map<String, dynamic>>()
      .where((b) => b['uuid'] != _graveMattersId)
      .toList();
  return jsonEncode(raw);
}

String _graveMattersStorefront(Catalog catalog, {bool includeUnknownSkin = false}) {
  final fixture = jsonDecode(File('test/fixtures/riot/storefront.json').readAsStringSync()) as Map<String, dynamic>;
  final graveMatters = (((fixture['FeaturedBundle'] as Map<String, dynamic>)['Bundles'] as List)
          .cast<Map<String, dynamic>>())
      .singleWhere((b) => b['DataAssetID'] == _graveMattersId);
  final offerIds = [
    named(catalog, 'Altitude Odin').levels.first.id.value,
    named(catalog, 'RGX 11z Pro Vandal').levels.first.id.value,
    named(catalog, 'RGX 11z Pro Blade').levels.first.id.value,
    if (includeUnknownSkin) '00000000-0000-0000-0000-000000000001' else named(catalog, 'Aristocrat Vandal').levels.first.id.value,
  ];
  return jsonEncode({
    'FeaturedBundle': {
      'Bundle': graveMatters,
      'Bundles': [graveMatters],
      'BundleRemainingDurationInSeconds': graveMatters['DurationRemainingInSeconds'],
    },
    'SkinsPanelLayout': {
      'SingleItemOffers': offerIds,
      'SingleItemStoreOffers': [
        for (final id in offerIds)
          {
            'OfferID': id,
            'IsDirectPurchase': true,
            'StartDate': '2026-11-22T08:29:21Z',
            'Cost': {vpCurrency: 1775},
            'Rewards': [
              {'ItemTypeID': ItemKind.skin.typeId, 'ItemID': id, 'Quantity': 1},
            ],
          },
      ],
      'SingleItemOffersRemainingDurationInSeconds': 55838,
    },
  });
}

/// Counts finished syncs, so a test can wait for every catalog check to end before asserting what it fetched.
class _CountingStore extends CatalogStore {
  _CountingStore(super.dir, super.dio, {super.clock});
  var finished = 0;

  @override
  Future<Catalog?> sync({bool force = false}) => super.sync(force: force).whenComplete(() => finished++);
}

class _Catalog extends CatalogNotifier {
  _Catalog(this.catalog);
  final Catalog catalog;
  @override
  Future<Catalog> build() async => catalog;
}

class _Shop extends ShopController {
  _Shop(this.shop);
  final Shop shop;
  @override
  Future<Shop?> build() async => shop;
}

void main() {
  final catalog = parse(fixtureData());
  final odin = named(catalog, 'Altitude Odin'), rgx = named(catalog, 'RGX 11z Pro Vandal');
  late Directory dir;
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  setUp(() {
    dir = Directory.systemTemp.createTempSync('shop_tab_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (_) async => dir.path);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    FakeHttp.closeAll();
    deleteTempDir(dir);
  });

  File writeAccount() => File('${dir.path}/account.json')
    ..writeAsStringSync(
        jsonEncode(const Account(puuid: Puuid('puuid-1'), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));

  Future<void> seedCatalogWithoutGraveMatters(WidgetTester tester, Directory catalogDir, DateTime now) async {
    final seedRoutes = valapiRoutes(manifestId: 'M1')..['/v1/bundles'] = (200, _bundlesWithoutGraveMatters());
    await tester.runAsync(() => CatalogStore(catalogDir, FakeHttp(seedRoutes).dio(), clock: () => now).sync());
  }

  Map<String, (int, String)> shopRoutes(String storefrontJson, {required bool laggedBundles}) => {
        ...valapiRoutes(manifestId: 'M1'),
        if (laggedBundles) '/v1/bundles': (200, _bundlesWithoutGraveMatters()),
        '/api/token/v1': (200, jsonEncode({'entitlements_token': 'ENT'})),
        '/store/v3/storefront/puuid-1': (200, storefrontJson),
        '/store/v1/wallet/puuid-1': (200, jsonEncode({'Balances': {vpCurrency: 1000}})),
        '/personalization/v3/players/puuid-1/playerloadout': (200, jsonEncode({'Guns': <Object>[], 'Identity': <String, Object>{}})),
        '/store/v1/entitlements/puuid-1/$skinLevelType': (200, jsonEncode({'Entitlements': <Object>[]})),
        '/store/v1/entitlements/puuid-1/$chromaType': (200, jsonEncode({'Entitlements': <Object>[]})),
        '/store/v1/offers/': (200, jsonEncode({'Offers': <Object>[]})),
      };

  ProviderContainer realContainer(FakeHttp http, Directory catalogDir, DateTime Function() clock, File account,
      {CatalogStore? catalogStore}) {
    final container = ProviderContainer(retry: noRetry, overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      dioProvider.overrideWithValue(http.dio()),
      catalogStoreProvider.overrideWithValue(catalogStore ?? CatalogStore(catalogDir, http.dio(), clock: clock)),
      accountFileProvider.overrideWithValue(account),
      reauthProvider.overrideWithValue(
          () async => const Reauthed(RiotTokens(accessToken: 'A', idToken: 'I', expiresIn: Duration(hours: 1)))),
      clearCookiesProvider.overrideWithValue(() async {}),
      clockProvider.overrideWithValue(clock),
    ]);
    addTearDown(container.dispose);
    return container;
  }

  testWidgets('a starred skin gets a banner and a WISHLIST tag on its daily and Night Market cards', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 2400 * 3); // a narrow phone, tall enough to show every card
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final end = DateTime.now().add(const Duration(hours: 5));
    final shop = shopOf([odin, rgx], end, night: [odin, rgx], nightEnd: end.add(const Duration(days: 5)));
    final account = File('${dir.path}/account.json')
      ..writeAsStringSync(jsonEncode(const Account(puuid: Puuid('p'), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));
    File('${dir.path}/wishlist.json').writeAsStringSync(jsonEncode([odin.id.value]));
    // Every card already face up.
    File('${dir.path}/reveals.json').writeAsStringSync(jsonEncode({
      'owner': 'p',
      'fetchedAt': DateTime.now().toIso8601String(),
      'expiresAt': end.toIso8601String(),
      'data': {
        for (final s in [odin, rgx]) ...{
          dailyRevealKey(s.levels.first.id.value): end.toIso8601String(),
          nightRevealKey(s.levels.first.id.value): end.toIso8601String(),
        },
      },
    }));

    final container = ProviderContainer(retry: noRetry, overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      accountFileProvider.overrideWithValue(account),
      catalogProvider.overrideWith(() => _Catalog(catalog)),
      shopProvider.overrideWith(() => _Shop(shop)),
    ]);
    addTearDown(container.dispose);
    // Load the local files for real first; inside the widget test's fake clock, file reads never finish.
    await tester.runAsync(() => Future.wait([container.read(revealsProvider.future), container.read(wishlistProvider.future)]));
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: ShopTab())),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    const banner = 'ALTITUDE ODIN IS IN YOUR SHOP';
    expect(find.text(banner), findsOneWidget);
    expect(find.text('★ WISHLIST'), findsNWidgets(2)); // its daily card and its Night Market card
    expect(tester.takeException(), isNull); // two tags side by side still fit a narrow card
  });

  testWidgets("a bundle valorant-api.com hasn't added yet says so, and resuming never re-downloads the catalog",
      (tester) async {
    tester.view.physicalSize = const Size(600 * 3, 2400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var now = DateTime.now();
    final catalogDir = Directory('${dir.path}/catalog');
    await seedCatalogWithoutGraveMatters(tester, catalogDir, now);
    final http = FakeHttp(shopRoutes(_graveMattersStorefront(catalog), laggedBundles: true));
    final store = _CountingStore(catalogDir, http.dio(), clock: () => now);
    final container = realContainer(http, catalogDir, () => now, writeAccount(), catalogStore: store);

    await tester.runAsync(() => Future.wait([
          container.read(catalogProvider.future),
          container.read(shopProvider.future),
          container.read(walletProvider.future),
          container.read(revealsProvider.future),
          container.read(wishlistProvider.future),
        ]));
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const ValoApp()));
    await tester.pump();

    expect(find.text('NEW BUNDLE'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) =>
          w is Text && (w.data ?? '').contains('valorant-api.com') && (w.data ?? '').contains('13.10')),
      findsOneWidget,
      reason: 'the card names the source and the patch it is on',
    );

    for (var i = 0; i < 2; i++) {
      now = now.add(const Duration(minutes: 6));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    }
    await pumpUntil(tester, () => store.finished >= 3); // the launch check, then one per resume
    expect(http.requests.where((p) => p == '/v1/weapons'), isEmpty,
        reason: 'valorant-api.com is still on the cached patch, so there is nothing new to download');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  /// valorant-api.com publishes patch M2 with the bundle, while its CDN still holds the M1 `/v1/version`.
  void publishPatchWithGraveMatters(FakeHttp http) {
    http.routes['/v1/version'] = valapiRoutes(manifestId: 'M2')['/v1/version']!;
    http.routes['/v1/bundles'] = valapiRoutes()['/v1/bundles']!;
  }

  Future<Dio> warmCdn(WidgetTester tester, FakeHttp http) async {
    final cdn = FakeCdn(http);
    await tester.runAsync(() => cdn.dio().get<Object>('https://valorant-api.com/v1/version'));
    return cdn.dio();
  }

  testWidgets('pull-to-refresh shows a bundle once valorant-api.com publishes it, within Riot storefront cooldown',
      (tester) async {
    tester.view.physicalSize = const Size(600 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var now = DateTime.now();
    final catalogDir = Directory('${dir.path}/catalog');
    await seedCatalogWithoutGraveMatters(tester, catalogDir, now);
    final account = writeAccount();
    final http = FakeHttp(shopRoutes(_graveMattersStorefront(catalog, includeUnknownSkin: true), laggedBundles: true));
    final store = CatalogStore(catalogDir, await warmCdn(tester, http), clock: () => now);
    final container = realContainer(http, catalogDir, () => now, account, catalogStore: store);

    await tester.runAsync(() => Future.wait([
          container.read(catalogProvider.future),
          container.read(shopProvider.future),
          container.read(walletProvider.future),
          container.read(revealsProvider.future),
          container.read(wishlistProvider.future),
        ]));
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: ShopTab())),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('NEW BUNDLE'), findsOneWidget);
    expect(find.text('GRAVE MATTERS'), findsNothing);

    publishPatchWithGraveMatters(http);
    now = now.add(const Duration(seconds: 5));
    await tester.fling(find.byType(ListView).first, const Offset(0, 300), 1000);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await pumpUntil(tester, () => container.read(catalogProvider).value?.bundles.containsKey(_graveMattersId) ?? false);
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('GRAVE MATTERS'), findsOneWidget);
    expect(find.text('NEW BUNDLE'), findsNothing);
    expect(http.requests.where((p) => p.startsWith('/store/v3/storefront/')), hasLength(1));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('resuming the app shows a bundle once valorant-api.com publishes it', (tester) async {
    tester.view.physicalSize = const Size(600 * 3, 2400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var now = DateTime.now();
    final catalogDir = Directory('${dir.path}/catalog');
    await seedCatalogWithoutGraveMatters(tester, catalogDir, now);
    final account = writeAccount();
    final http = FakeHttp(shopRoutes(_graveMattersStorefront(catalog, includeUnknownSkin: true), laggedBundles: true));
    final store = CatalogStore(catalogDir, await warmCdn(tester, http), clock: () => now);
    final container = realContainer(http, catalogDir, () => now, account, catalogStore: store);

    await tester.runAsync(() => Future.wait([
          container.read(catalogProvider.future),
          container.read(shopProvider.future),
          container.read(walletProvider.future),
          container.read(revealsProvider.future),
          container.read(wishlistProvider.future),
        ]));
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const ValoApp(),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('NEW BUNDLE'), findsOneWidget);
    expect(find.text('GRAVE MATTERS'), findsNothing);

    now = now.add(const Duration(minutes: 6));
    publishPatchWithGraveMatters(http);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await pumpUntil(tester, () => container.read(catalogProvider).value?.bundles.containsKey(_graveMattersId) ?? false);
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('GRAVE MATTERS'), findsOneWidget);
    expect(find.text('NEW BUNDLE'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });
}
