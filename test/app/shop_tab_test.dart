import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/flip_card.dart';
import 'package:valo_companion/app/shop_sections.dart';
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
import 'package:valo_companion/owned/model.dart';
import 'package:valo_companion/owned/owned_controller.dart';
import 'package:valo_companion/riot/wallet.dart';
import 'package:valo_companion/shop/model.dart';
import 'package:valo_companion/shop/ownership.dart';
import 'package:valo_companion/shop/reveals.dart';
import 'package:valo_companion/shop/shop_controller.dart';

import '../catalog/parse_test.dart' show fixtureData, parse, named;
import '../collection/history_test.dart' show shopOf;
import '../owned/owned_test.dart' show entitlements;
import '../support/fake_http.dart';
import '../support/pump_until.dart';
import '../support/temp_dir.dart';

const _graveMattersId = 'afdba6be-446d-81c3-bf8d-20a6a1cc5af0';
const _graveCardId = 'f35491d4-40a6-9988-1d9e-c097b445428a';
const _graveSprayId = 'f11aebd4-46f9-25ae-4715-25b76062d7e7';
const _graveBuddyId = '07139eca-4bc6-7e06-e0ce-3a8d12530ffe';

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

class _CountingStore extends CatalogStore {
  _CountingStore(super.dir, super.dio, {super.clock});
  var finished = 0;

  @override
  Future<Catalog?> sync({bool force = false, bool allowMetered = false}) =>
      super.sync(force: force, allowMetered: allowMetered).whenComplete(() => finished++);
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

class _Owned extends OwnedController {
  _Owned(this.owned);
  final Owned? owned;
  @override
  Future<Owned?> build() async => owned;
}

class _OwnedAccessories extends OwnedAccessoriesController {
  _OwnedAccessories(this.accessories);
  final OwnedAccessories? accessories;
  @override
  Future<OwnedAccessories?> build() async => accessories;
}

String _kcOnlyStorefront(Catalog catalog) {
  final odin = named(catalog, 'Altitude Odin').levels.first.id.value;
  final rgx = named(catalog, 'RGX 11z Pro Vandal').levels.first.id.value;
  return jsonEncode({
    'SkinsPanelLayout': {
      'SingleItemOffers': [odin, rgx],
      'SingleItemStoreOffers': [
        for (final id in [odin, rgx])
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
    'AccessoryStore': {
      'AccessoryStoreOffers': [
        for (final (kind, id, kc) in [(ItemKind.card, _graveCardId, 4000), (ItemKind.spray, _graveSprayId, 4500)])
          {
            'Offer': {
              'OfferID': 'offer-$id',
              'IsDirectPurchase': true,
              'StartDate': '2026-11-20T00:00:00Z',
              'Cost': {kingdomCreditsCurrency: kc},
              'Rewards': [
                {'ItemTypeID': kind.typeId, 'ItemID': id, 'Quantity': 1},
              ],
            },
            'ContractID': 'contract-$id',
          },
      ],
      'AccessoryStoreRemainingDurationInSeconds': 4 * 86400,
    },
  });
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

  Map<String, (int, String)> shopRoutes(
    String storefrontJson, {
    required bool laggedBundles,
    Iterable<String> ownedLevels = const [],
    Iterable<String> ownedChromas = const [],
    Map<ItemKind, Iterable<String>> ownedAccessories = const {},
  }) =>
      {
        ...valapiRoutes(manifestId: 'M1'),
        if (laggedBundles) '/v1/bundles': (200, _bundlesWithoutGraveMatters()),
        '/api/token/v1': (200, jsonEncode({'entitlements_token': 'ENT'})),
        '/store/v3/storefront/puuid-1': (200, storefrontJson),
        '/store/v1/wallet/puuid-1': (200, jsonEncode({'Balances': {vpCurrency: 1000}})),
        '/personalization/v3/players/puuid-1/playerloadout': (200, jsonEncode({'Guns': <Object>[], 'Identity': <String, Object>{}})),
        '/store/v1/entitlements/puuid-1/$skinLevelType': (200, jsonEncode(entitlements(skinLevelType, ownedLevels))),
        '/store/v1/entitlements/puuid-1/$chromaType': (200, jsonEncode(entitlements(chromaType, ownedChromas))),
        for (final kind in accessoryItemKinds)
          '/store/v1/entitlements/puuid-1/${kind.typeId}': (
            200,
            jsonEncode(entitlements(kind.typeId, ownedAccessories[kind] ?? const [])),
          ),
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
      ownedProvider.overrideWith(() => _Owned(null)),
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

    const resumes = 2;
    for (var i = 0; i < resumes; i++) {
      now = now.add(const Duration(minutes: 6));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
    }
    await pumpUntil(tester, () => store.finished >= 1 + resumes);
    expect(http.requests.where((p) => p == '/v1/weapons'), isEmpty,
        reason: 'valorant-api.com is still on the cached patch, so there is nothing new to download');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  void publishPatchWithGraveMatters(FakeHttp http) {
    http.routes['/v1/version'] = valapiRoutes(manifestId: 'M2')['/v1/version']!;
    http.routes['/v1/bundles'] = valapiRoutes()['/v1/bundles']!;
  }

  Future<Dio> cdnHoldingOldVersion(WidgetTester tester, FakeHttp http) async {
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
    final store = _CountingStore(catalogDir, await cdnHoldingOldVersion(tester, http), clock: () => now);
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

    await pumpUntil(tester, () => store.finished >= 1);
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
    final store = _CountingStore(catalogDir, await cdnHoldingOldVersion(tester, http), clock: () => now);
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

    await pumpUntil(tester, () => store.finished >= 1);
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

  testWidgets('daily, Night Market, bundle and KC cards show OWNED, drop wishlist banner, and pass owned to inspector',
      (tester) async {
    tester.view.physicalSize = const Size(420 * 3, 2800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final end = DateTime.now().add(const Duration(hours: 5));
    final grave = parseShop(
      jsonDecode(File('test/fixtures/riot/storefront.json').readAsStringSync()),
      fetchedAt: DateTime.now(),
    ).bundles[1];
    final shop = Shop(
      daily: [
        DailyOffer(offerId: odin.levels.first.id, vp: 1275),
        DailyOffer(offerId: rgx.levels.first.id, vp: 2175),
      ],
      dailyExpiresAt: end,
      bundles: [grave],
      nightMarket: NightMarket(
        offers: [
          NightMarketOffer(offerId: odin.levels.first.id, basePrice: 1275, price: 740, seen: true), // -42%, owned
          NightMarketOffer(offerId: rgx.levels.first.id, basePrice: 2175, price: 1522, seen: true), // -30%, unowned
        ],
        expiresAt: end.add(const Duration(days: 5)),
      ),
      accessories: AccessoryStore(
        offers: const [
          AccessoryOffer(kind: ItemKind.card, itemId: _graveCardId, kc: 4000),
          AccessoryOffer(kind: ItemKind.spray, itemId: _graveSprayId, kc: 4500),
        ],
        expiresAt: end.add(const Duration(days: 3)),
      ),
      fetchedAt: DateTime.now(),
    );

    final account = File('${dir.path}/account.json')
      ..writeAsStringSync(jsonEncode(const Account(puuid: Puuid('p'), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));
    File('${dir.path}/wishlist.json').writeAsStringSync(jsonEncode([odin.id.value]));
    File('${dir.path}/reveals.json').writeAsStringSync(jsonEncode({
      'owner': 'p',
      'fetchedAt': DateTime.now().toIso8601String(),
      'expiresAt': end.toIso8601String(),
      'data': {
        for (final s in [odin, rgx]) dailyRevealKey(s.levels.first.id.value): end.toIso8601String(),
      },
    }));

    final container = ProviderContainer(retry: noRetry, overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      accountFileProvider.overrideWithValue(account),
      catalogProvider.overrideWith(() => _Catalog(catalog)),
      shopProvider.overrideWith(() => _Shop(shop)),
      ownedProvider.overrideWith(() => _Owned(Owned(levels: {odin.levels.first.id}, chromas: const {}))),
      ownedAccessoriesProvider.overrideWith(() => _OwnedAccessories(const OwnedAccessories({
            ItemKind.card: {_graveCardId},
            ItemKind.spray: {},
            ItemKind.flex: {},
            ItemKind.buddy: {_graveBuddyId},
            ItemKind.title: {},
          }))),
    ]);
    addTearDown(container.dispose);
    await tester.runAsync(() => Future.wait([
          container.read(revealsProvider.future),
          container.read(wishlistProvider.future),
          container.read(ownedProvider.future),
          container.read(ownedAccessoriesProvider.future),
        ]));

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: ShopTab())),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    // Wishlist banner and tag drop once the starred skin is owned.
    expect(find.text('ALTITUDE ODIN IS IN YOUR SHOP'), findsNothing);
    expect(find.text('★ WISHLIST'), findsNothing);

    // Daily (1) + KC card (1) + Night Market (1) + Bundle items (2) = 5 OwnedLabel widgets.
    expect(find.byType(OwnedLabel), findsNWidgets(5));
    expect(find.text('1,275'), findsNothing, reason: 'owned daily & Night Market prices are replaced by OWNED');
    expect(find.text('4,000'), findsNothing, reason: 'owned KC card price is replaced by OWNED');
    expect(find.text('4,500'), findsOneWidget, reason: 'unowned KC spray keeps its price');
    expect(find.text('2,175'), findsNWidgets(2), reason: 'unowned RGX keeps its daily and NM base price');

    // Night Market savings strip leaves the owned -42% slot out.
    expect(find.text('BEST -30%'), findsOneWidget);
    expect(find.text('-42%'), findsNothing);
    expect(find.text('653'), findsOneWidget);

    // Bundle header shows 2/3 OWNED while keeping Riot's listed total.
    expect(find.text('2/3 OWNED'), findsOneWidget);
    expect(find.text('1,375'), findsOneWidget);
    expect(find.text('283'), findsOneWidget, reason: 'unowned spray tile keeps its price');
    expect(find.text('518'), findsNothing, reason: 'owned card tile replaced by OWNED');

    // Tapping an owned daily card passes OwnedSkin to the inspector.
    await tester.tap(find.text('ALTITUDE ODIN').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Unlocked'), findsOneWidget);
  });

  testWidgets('a fully owned bundle shows OWNED in the header and keeps Riot total', (tester) async {
    final grave = parseShop(
      jsonDecode(File('test/fixtures/riot/storefront.json').readAsStringSync()),
      fetchedAt: DateTime.now(),
    ).bundles[1];
    const ownership = ShopOwnership(
      accessories: OwnedAccessories({
        ItemKind.card: {_graveCardId},
        ItemKind.spray: {_graveSprayId},
        ItemKind.flex: {},
        ItemKind.buddy: {_graveBuddyId},
        ItemKind.title: {},
      }),
    );
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: SingleChildScrollView(child: BundleSection(bundle: grave, catalog: catalog, ownership: ownership))),
    ));
    await tester.pump();
    expect(find.widgetWithText(Tag, 'OWNED'), findsOneWidget);
    expect(find.text('-13%'), findsNothing);
    expect(find.text('1,375'), findsOneWidget);
    expect(find.byType(OwnedLabel), findsNWidgets(3));
  });

  testWidgets('pull-to-refresh re-reads entitlements and switches a card to OWNED without a restart', (tester) async {
    tester.view.physicalSize = const Size(600 * 3, 1200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var now = DateTime.now();
    final catalogDir = Directory('${dir.path}/catalog');
    await tester.runAsync(() => CatalogStore(catalogDir, FakeHttp(valapiRoutes(manifestId: 'M1')).dio(), clock: () => now).sync());
    final account = writeAccount();
    final end = now.add(const Duration(hours: 5));
    File('${dir.path}/wishlist.json').writeAsStringSync(jsonEncode([odin.id.value]));
    File('${dir.path}/reveals.json').writeAsStringSync(jsonEncode({
      'owner': 'puuid-1',
      'fetchedAt': now.toIso8601String(),
      'expiresAt': end.toIso8601String(),
      'data': {
        for (final s in [odin, rgx]) dailyRevealKey(s.levels.first.id.value): end.toIso8601String(),
      },
    }));

    final http = FakeHttp(shopRoutes(_kcOnlyStorefront(catalog), laggedBundles: false));
    final container = realContainer(http, catalogDir, () => now, account);
    await tester.runAsync(() => Future.wait([
          container.read(catalogProvider.future),
          container.read(shopProvider.future),
          container.read(walletProvider.future),
          container.read(ownedProvider.future),
          container.read(revealsProvider.future),
          container.read(wishlistProvider.future),
        ]));

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: ShopTab())),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('ALTITUDE ODIN IS IN YOUR SHOP'), findsOneWidget);
    expect(find.byType(OwnedLabel), findsNothing);
    expect(find.text('1,775'), findsNWidgets(2));

    // User buys Altitude Odin in game, then pulls down on Shop after the 30 s cooldown.
    http.routes['/store/v1/entitlements/puuid-1/$skinLevelType'] =
        (200, jsonEncode(entitlements(skinLevelType, [odin.levels.first.id.value])));
    now = now.add(const Duration(seconds: 31));
    await tester.fling(find.byType(ListView).first, const Offset(0, 300), 1000);
    await tester.pump();
    await pumpUntil(tester, () => find.byType(OwnedLabel).evaluate().isNotEmpty);
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(OwnedLabel), findsOneWidget);
    expect(find.text('ALTITUDE ODIN IS IN YOUR SHOP'), findsNothing);
    expect(find.text('1,775'), findsOneWidget);
    expect(http.requests.where((p) => p == '/store/v1/entitlements/puuid-1/$skinLevelType'), hasLength(2));
    expect(http.requests.where((p) => p == '/store/v1/entitlements/puuid-1/$chromaType'), hasLength(2));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('request-count guards: resume makes 0 entitlement calls; KC-only shop never fetches accessories on its own',
      (tester) async {
    tester.view.physicalSize = const Size(600 * 3, 1200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var now = DateTime.now();
    final catalogDir = Directory('${dir.path}/catalog');
    await tester.runAsync(() => CatalogStore(catalogDir, FakeHttp(valapiRoutes(manifestId: 'M1')).dio(), clock: () => now).sync());
    final account = writeAccount();
    final http = FakeHttp(shopRoutes(
      _kcOnlyStorefront(catalog),
      laggedBundles: false,
      ownedAccessories: {ItemKind.card: [_graveCardId]},
    ));
    final store = _CountingStore(catalogDir, http.dio(), clock: () => now);
    final container = realContainer(http, catalogDir, () => now, account, catalogStore: store);

    await tester.runAsync(() => Future.wait([
          container.read(catalogProvider.future),
          container.read(shopProvider.future),
          container.read(walletProvider.future),
          container.read(ownedProvider.future),
          container.read(revealsProvider.future),
          container.read(wishlistProvider.future),
        ]));
    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const ValoApp()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final accessoryPaths = {for (final k in accessoryItemKinds) '/store/v1/entitlements/puuid-1/${k.typeId}'};
    int accessoryCalls() => http.requests.where(accessoryPaths.contains).length;
    int skinEntitlementCalls() => http.requests
        .where((p) => p == '/store/v1/entitlements/puuid-1/$skinLevelType' || p == '/store/v1/entitlements/puuid-1/$chromaType')
        .length;

    // Cold accessory cache + KC-only shop: 0 accessory requests, prices shown as today.
    expect(accessoryCalls(), 0);
    expect(container.read(ownedAccessoriesProvider.exists), isFalse);
    expect(find.text('4,000'), findsOneWidget);
    final initialSkinCalls = skinEntitlementCalls();

    // App resume never refetches entitlements.
    now = now.add(const Duration(minutes: 15));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await pumpUntil(tester, () => store.finished >= 2);
    expect(skinEntitlementCalls(), initialSkinCalls);
    expect(accessoryCalls(), 0);

    // Pull-to-refresh on KC-only shop refreshes skin+chroma (+2), still 0 accessory requests.
    await tester.fling(find.byType(ListView).hitTestable().first, const Offset(0, 300), 1000);
    await tester.pump();
    await pumpUntil(tester, () => skinEntitlementCalls() == initialSkinCalls + 2 && store.finished >= 3);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(accessoryCalls(), 0);
    expect(container.read(ownedAccessoriesProvider.exists), isFalse);

    // Opening Catalog > CARDS loads accessories once (+5), and returning to Shop marks the owned KC card with 0 extra calls.
    await tester.tap(find.text('CATALOG'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('CARDS').hitTestable());
    await tester.pump();
    await pumpUntil(tester, () => container.read(ownedAccessoriesProvider).value != null);
    expect(accessoryCalls(), 5);

    await tester.tap(find.text('SHOP'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(accessoryCalls(), 5);
    expect(find.byType(OwnedLabel).hitTestable(), findsOneWidget);
    expect(find.text('4,000').hitTestable(), findsNothing);

    // Now that accessories are loaded, pulling down on Shop refreshes them too (+5).
    now = now.add(const Duration(seconds: 31));
    await tester.fling(find.byType(ListView).hitTestable().first, const Offset(0, 300), 1000);
    await tester.pump();
    await pumpUntil(tester, () => accessoryCalls() == 10);
    await tester.pump(const Duration(seconds: 1));
    expect(skinEntitlementCalls(), initialSkinCalls + 4);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('a failed entitlements refresh keeps the previous shop and shows the error snackbar', (tester) async {
    tester.view.physicalSize = const Size(600 * 3, 1200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var now = DateTime.now();
    final catalogDir = Directory('${dir.path}/catalog');
    await tester.runAsync(() => CatalogStore(catalogDir, FakeHttp(valapiRoutes(manifestId: 'M1')).dio(), clock: () => now).sync());
    final account = writeAccount();
    final end = now.add(const Duration(hours: 5));
    File('${dir.path}/reveals.json').writeAsStringSync(jsonEncode({
      'owner': 'puuid-1',
      'fetchedAt': now.toIso8601String(),
      'expiresAt': end.toIso8601String(),
      'data': {
        for (final s in [odin, rgx]) dailyRevealKey(s.levels.first.id.value): end.toIso8601String(),
      },
    }));

    final http = FakeHttp(shopRoutes(
      _kcOnlyStorefront(catalog),
      laggedBundles: false,
      ownedLevels: [odin.levels.first.id.value],
    ));
    final container = realContainer(http, catalogDir, () => now, account);
    await tester.runAsync(() => Future.wait([
          container.read(catalogProvider.future),
          container.read(shopProvider.future),
          container.read(walletProvider.future),
          container.read(ownedProvider.future),
          container.read(revealsProvider.future),
          container.read(wishlistProvider.future),
        ]));

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: ShopTab())),
    ));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(OwnedLabel), findsOneWidget);

    http.routes['/store/v1/entitlements/puuid-1/$skinLevelType'] = (429, '{}');
    now = now.add(const Duration(seconds: 31));
    await tester.fling(find.byType(ListView).first, const Offset(0, 300), 1000);
    await tester.pump();
    await pumpUntil(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.textContaining('limiting requests'), findsOneWidget);
    expect(find.byType(OwnedLabel), findsOneWidget, reason: 'previous ownership stays on screen after a failed refresh');
    expect(find.text('ALTITUDE ODIN'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });
}
