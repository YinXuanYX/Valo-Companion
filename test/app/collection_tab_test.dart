import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/collection_tab.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/collection/alerts.dart';
import 'package:valo_companion/collection/value.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/main.dart';
import 'package:valo_companion/owned/model.dart';
import 'package:valo_companion/owned/owned_controller.dart';
import 'package:valo_companion/platform.dart';
import 'package:valo_companion/shop/model.dart';
import 'package:valo_companion/shop/shop_controller.dart';
import 'package:valo_companion/shop/widget_snapshot.dart';

import '../catalog/parse_test.dart' show fixtureData, parse, named;
import '../support/fake_http.dart';
import '../support/temp_dir.dart';

class _Catalog extends CatalogNotifier {
  _Catalog(this.catalog);
  final Catalog catalog;
  @override
  Future<Catalog> build() async => catalog;
}

class _Owned extends OwnedController {
  _Owned(this.owned);
  final Owned owned;
  @override
  Future<Owned?> build() async => owned;
}

class _Prices extends PricesController {
  _Prices(this.prices);
  final Prices prices;
  @override
  Future<Prices?> build() async => prices;
}

class _NoShop extends ShopController {
  @override
  Future<Shop?> build() async => null;
}

void main() {
  final catalog = parse(fixtureData());
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('collection_tab_test'));
  tearDown(() {
    FakeHttp.closeAll();
    deleteTempDir(dir);
  });

  Future<void> pump(WidgetTester tester, {bool signedIn = false, List<Override> extra = const []}) async {
    final account = File('${dir.path}/account.json');
    if (signedIn) {
      account.writeAsStringSync(
          jsonEncode(const Account(puuid: Puuid('p'), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));
    }
    await tester.pumpWidget(appScope(
      overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        accountFileProvider.overrideWithValue(account),
        catalogProvider.overrideWith(() => _Catalog(catalog)),
        shopProvider.overrideWith(_NoShop.new),
        ...extra,
      ],
      child: MaterialApp(theme: buildTheme(), home: const Scaffold(body: CollectionTab())),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100))); // local files load
    await tester.pump(); // rebuild with the loaded data
    await tester.pump(const Duration(seconds: 1)); // count-up and entrance animations
    await tester.pump(const Duration(seconds: 1));
  }

  Finder switchFor(String label) => find.descendant(
        of: find.ancestor(of: find.text(label), matching: find.byType(Row)),
        matching: find.byType(Switch),
      );

  testWidgets('daily background check is off by default and wishlist notify sub-switch is disabled while off',
      (tester) async {
    await pump(tester, signedIn: true, extra: [
      ownedProvider.overrideWith(() => _Owned(const Owned(levels: {}, chromas: {}))),
      pricesProvider.overrideWith(() => _Prices(const {})),
    ]);
    expect(find.text('DAILY BACKGROUND CHECK'), findsOneWidget);
    expect(find.text('Notify me about wishlist skins'), findsOneWidget);
    final master = tester.widget<Switch>(switchFor('DAILY BACKGROUND CHECK'));
    final notify = tester.widget<Switch>(switchFor('Notify me about wishlist skins'));
    expect(master.value, isFalse);
    expect(master.onChanged, isNotNull);
    expect(notify.value, isTrue);
    expect(notify.onChanged, isNull);
    expect(find.textContaining('BATTERY SETTINGS'), findsNothing);
    expect(find.text('NOTIFICATION SETTINGS'), findsNothing);
  });

  testWidgets('signed out: a sign-in prompt for the value, the rest of the tab still shows', (tester) async {
    await pump(tester);
    expect(find.text('Sign in to see what your skins are worth.'), findsOneWidget);
    expect(find.text('Tap the star on any skin in Catalog to add it here.'), findsOneWidget);
    expect(tester.widget<Switch>(switchFor('DAILY BACKGROUND CHECK')).onChanged, isNull);
    expect(tester.widget<Switch>(switchFor('Notify me about wishlist skins')).onChanged, isNull);
  });

  Future<void> waitUntil(WidgetTester tester, bool Function() done) async {
    final limit = DateTime.now().add(const Duration(seconds: 5));
    while (!done() && DateTime.now().isBefore(limit)) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 10));
    }
  }

  testWidgets('sub-switch enables with master, asks permission on enable, and gates notifications-blocked warning',
      (tester) async {
    var requestCalls = 0;
    var allowNotifications = true;
    const channel = MethodChannel('valo/platform');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'requestNotifications') {
        requestCalls++;
        return allowNotifications;
      }
      if (call.method == 'notificationsAllowed') return false;
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    await pump(tester, signedIn: true, extra: [
      ownedProvider.overrideWith(() => _Owned(const Owned(levels: {}, chromas: {}))),
      pricesProvider.overrideWith(() => _Prices(const {})),
    ]);

    // Master off: sub-switch disabled, no warning.
    expect(tester.widget<Switch>(switchFor('Notify me about wishlist skins')).onChanged, isNull);
    expect(find.text('NOTIFICATION SETTINGS'), findsNothing);

    // Turning master on while notify is on asks for permission; both on + blocked shows warning.
    await tester.tap(switchFor('DAILY BACKGROUND CHECK'));
    await waitUntil(tester, () => tester.widget<Switch>(switchFor('DAILY BACKGROUND CHECK')).value);
    expect(requestCalls, 1);
    expect(tester.widget<Switch>(switchFor('DAILY BACKGROUND CHECK')).value, isTrue);
    expect(tester.widget<Switch>(switchFor('Notify me about wishlist skins')).onChanged, isNotNull);
    await waitUntil(tester, () => find.text('NOTIFICATION SETTINGS').evaluate().isNotEmpty);
    expect(find.text('NOTIFICATION SETTINGS'), findsOneWidget);

    // Turning notify off hides the notifications-blocked warning without asking permission.
    await tester.tap(switchFor('Notify me about wishlist skins'));
    await waitUntil(tester, () => !tester.widget<Switch>(switchFor('Notify me about wishlist skins')).value);
    expect(requestCalls, 1);
    expect(tester.widget<Switch>(switchFor('Notify me about wishlist skins')).value, isFalse);
    expect(find.text('NOTIFICATION SETTINGS'), findsNothing);

    // Turning notify back on while denied shows the SnackBar and leaves notify off.
    allowNotifications = false;
    await tester.tap(switchFor('Notify me about wishlist skins'));
    await waitUntil(tester, () => find.text('Allow notifications to get shop alerts.').evaluate().isNotEmpty);
    expect(requestCalls, 2);
    expect(tester.widget<Switch>(switchFor('Notify me about wishlist skins')).value, isFalse);
    expect(find.text('Allow notifications to get shop alerts.'), findsOneWidget);
  });

  testWidgets('the value panel totals owned skins at store prices', (tester) async {
    final rgx = named(catalog, 'RGX 11z Pro Vandal'), odin = named(catalog, 'Altitude Odin');
    final immortalized = named(catalog, 'Immortalized Vandal');
    await pump(tester, signedIn: true, extra: [
      ownedProvider.overrideWith(() => _Owned(Owned(
            levels: {rgx.levels.first.id, odin.levels.first.id, immortalized.levels.first.id},
            chromas: const {},
          ))),
      pricesProvider.overrideWith(() => _Prices({rgx.levels.first.id: 2175, odin.levels.first.id: 1275})),
    ]);
    expect(find.text('3,450'), findsOneWidget);
    expect(find.text('2 skins · 1 battle pass or reward skin not counted'), findsOneWidget);
    expect(find.text('EXCLUSIVE'), findsOneWidget);
    expect(find.text('VANDAL'), findsOneWidget);
  });

  testWidgets('no prices: the owned count, never a wrong total', (tester) async {
    await pump(tester, signedIn: true, extra: [
      ownedProvider.overrideWith(() => _Owned(Owned(levels: {named(catalog, 'Altitude Odin').levels.first.id}, chromas: const {}))),
      pricesProvider.overrideWith(() => _Prices(const {})),
    ]);
    expect(find.text('1 SKIN'), findsOneWidget);
    expect(find.textContaining('Prices unavailable'), findsOneWidget);
  });

  testWidgets('tapping a star in Catalog adds the skin to the Collection wishlist', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(appScope(
      overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        dioProvider.overrideWithValue(FakeHttp({}).dio()),
        accountFileProvider.overrideWithValue(File('${dir.path}/account.json')),
        catalogProvider.overrideWith(() => _Catalog(catalog)),
        shopProvider.overrideWith(_NoShop.new),
        shopWidgetRedrawProvider.overrideWithValue(() async {}),
      ],
      child: const ValoApp(),
    ));
    await tester.pump(); // the catalog is in, so every tab now reads its local files
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();

    await tester.tap(find.text('CATALOG'));
    await tester.pump(const Duration(seconds: 1));
    final firstRow = find.text('RGX 11z Pro Blade').hitTestable(); // highest rarity sorts first
    expect(firstRow, findsOneWidget);
    await tester.tap(find.byTooltip('Add to wishlist').hitTestable().first);
    await tester.pump();
    expect(find.byTooltip('Remove from wishlist').hitTestable(), findsOneWidget);

    await tester.tap(find.text('COLLECTION'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('RGX 11z Pro Blade').hitTestable(), findsOneWidget);
    expect(find.text('Tap the star on any skin in Catalog to add it here.').hitTestable(), findsNothing);
  });

  testWidgets('add widget button shows only when pinning is supported and no widget is placed, and refreshes on resume',
      (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    // Hidden when pinning is unsupported.
    await pump(tester, extra: [
      canPinShopWidgetProvider.overrideWith((_) async => false),
      hasShopWidgetProvider.overrideWith((_) async => false),
    ]);
    expect(find.text('ADD WIDGET TO HOME SCREEN'), findsNothing);

    await tester.pumpWidget(const SizedBox());

    // Hidden when a widget is already placed.
    await pump(tester, extra: [
      canPinShopWidgetProvider.overrideWith((_) async => true),
      hasShopWidgetProvider.overrideWith((_) async => true),
    ]);
    expect(find.text('ADD WIDGET TO HOME SCREEN'), findsNothing);

    await tester.pumpWidget(const SizedBox());

    // Shown when pinning is supported and no widget is placed; tapping requests a pin; resume re-reads both.
    var pinCalls = 0;
    var canPinReads = 0;
    var hasWidget = false;
    await pump(tester, extra: [
      canPinShopWidgetProvider.overrideWith((_) async {
        canPinReads++;
        return true;
      }),
      hasShopWidgetProvider.overrideWith((_) async => hasWidget),
      requestPinShopWidgetProvider.overrideWithValue(() async {
        pinCalls++;
        return true;
      }),
    ]);
    final button = find.ancestor(
      of: find.text('ADD WIDGET TO HOME SCREEN'),
      matching: find.bySubtype<OutlinedButton>(),
    );
    expect(button, findsOneWidget);
    expect(find.byIcon(Icons.widgets_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
    final readsBeforeResume = canPinReads;

    await tester.tap(button);
    await tester.pump();
    expect(pinCalls, 1);

    hasWidget = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(canPinReads, greaterThan(readsBeforeResume));
    expect(find.text('ADD WIDGET TO HOME SCREEN'), findsNothing);
  });

  testWidgets('Xiaomi widget lag caption shows only for xiaomi, redmi, or poco manufacturers', (tester) async {
    tester.view.physicalSize = const Size(360 * 3, 900 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    const caption = "Xiaomi's home screen may only redraw this widget after it restarts.";

    for (final brand in ['Xiaomi', 'Redmi', 'POCO']) {
      await pump(tester, extra: [
        canPinShopWidgetProvider.overrideWith((_) async => true),
        hasShopWidgetProvider.overrideWith((_) async => false),
        deviceManufacturerProvider.overrideWith((_) async => brand),
      ]);
      expect(find.text('ADD WIDGET TO HOME SCREEN'), findsOneWidget);
      expect(find.text(caption), findsOneWidget, reason: 'expected caption for $brand');
      expect(
        tester.getTopLeft(find.text(caption)).dy,
        greaterThan(tester.getBottomLeft(find.text('ADD WIDGET TO HOME SCREEN')).dy),
      );
      await tester.pumpWidget(const SizedBox());
    }

    for (final brand in ['Google', 'samsung', '']) {
      await pump(tester, extra: [
        canPinShopWidgetProvider.overrideWith((_) async => true),
        hasShopWidgetProvider.overrideWith((_) async => false),
        deviceManufacturerProvider.overrideWith((_) async => brand),
      ]);
      expect(find.text(caption), findsNothing, reason: 'unexpected caption for $brand');
      await tester.pumpWidget(const SizedBox());
    }
  });

  test('deviceManufacturer reads the platform channel and falls back to empty string', () async {
    expect(await deviceManufacturer(), '');

    const channel = MethodChannel('valo/platform');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => call.method == 'manufacturer' ? 'Xiaomi' : null);
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    expect(await deviceManufacturer(), 'Xiaomi');
  });
}
