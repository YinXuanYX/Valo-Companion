import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:valo_companion/app/flip_card.dart';
import 'package:valo_companion/app/night_market.dart';
import 'package:valo_companion/app/ui.dart' show grouped;
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/owned/model.dart';
import 'package:valo_companion/riot/wallet.dart';
import 'package:valo_companion/shop/ownership.dart';
import 'package:valo_companion/shop/reveals.dart';
import 'package:valo_companion/shop/model.dart';

import '../catalog/parse_test.dart' show fixtureData, named, parse;
import '../support/temp_dir.dart';

final _fetched = DateTime(2026, 11, 23, 16, 29);
Map<String, dynamic> _storefront() =>
    jsonDecode(File('test/fixtures/riot/storefront.json').readAsStringSync()) as Map<String, dynamic>;

/// SYNTHETIC: no Night Market was running to capture, so this follows the documented BonusStore shape
/// (valorant-api-docs storefront). Skin ids are real level-1 ids from the catalog fixture.
Map<String, dynamic> _bonusStore() {
  Map<String, Object> offer(String levelId, int base, int price, bool seen) => {
        'BonusOfferID': 'bonus-$levelId',
        'Offer': {
          'OfferID': levelId,
          'IsDirectPurchase': true,
          'StartDate': '2026-11-20T00:00:00Z',
          'Cost': {vpCurrency: base},
          'Rewards': [
            {'ItemTypeID': ItemKind.skin.typeId, 'ItemID': levelId, 'Quantity': 1},
          ],
        },
        'DiscountPercent': 99, // deliberately wrong: the app must compute the discount from the prices
        'DiscountCosts': {vpCurrency: price},
        'IsSeen': seen,
      };
  return {
    'BonusStoreOffers': [
      offer('578e9077-4f88-260c-e54c-b988425c60e4', 1275, 740, false),
      for (var i = 0; i < 5; i++) offer('unknown-level-$i', 1775, 1065, true),
    ],
    'BonusStoreRemainingDurationInSeconds': 3 * 86400,
    'BonusStoreSecondsSinceItStarted': 3600,
  };
}

/// SYNTHETIC: follows the documented AccessoryStore shape (valorant-api-docs storefront v3), the same
/// Offer/Rewards format as `/store/v1/offers`. The parser read a live store correctly on 2026-11-26, but no
/// storefront payload was saved to copy. Item ids come from the catalog fixture; the flex type id is from a real
/// loadout's ActiveExpressions.
Map<String, dynamic> _accessoryStore() {
  Map<String, Object> offer(ItemKind kind, String id, int kc) => {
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
      };
  return {
    'AccessoryStoreOffers': [
      offer(ItemKind.card, 'f35491d4-40a6-9988-1d9e-c097b445428a', 4000),
      offer(ItemKind.spray, 'f11aebd4-46f9-25ae-4715-25b76062d7e7', 4000),
      offer(ItemKind.flex, 'af52b5a0-4a4c-03b2-c9d7-8187a08a2675', 6000),
      offer(ItemKind.buddy, '07139eca-4bc6-7e06-e0ce-3a8d12530ffe', 5000),
    ],
    'AccessoryStoreRemainingDurationInSeconds': 4 * 86400,
    'StorefrontID': 'storefront',
  };
}

void main() {
  final catalog = parse(fixtureData());

  test('parses the accessory store: one item per offer, priced in Kingdom Credits, with its own countdown', () {
    final store = parseShop({..._storefront(), 'AccessoryStore': _accessoryStore()}, fetchedAt: _fetched).accessories!;
    expect(store.offers.map((o) => (o.kind, o.kc)),
        [(ItemKind.card, 4000), (ItemKind.spray, 4000), (ItemKind.flex, 6000), (ItemKind.buddy, 5000)]);
    expect(store.expiresAt, _fetched.add(const Duration(days: 4)));
    for (final o in store.offers) {
      expect(describeItem(catalog, o.kind, o.itemId)?.name, isNotEmpty, reason: '${o.kind}');
    }
  });

  test('no AccessoryStore key means no accessory section', () {
    expect(parseShop(_storefront(), fetchedAt: _fetched).accessories, isNull);
  });

  test('parses both real featured bundles with totals, per-bundle expiry and item prices', () {
    final shop = parseShop(_storefront(), fetchedAt: _fetched);
    expect(shop.bundles, hasLength(2));

    final snowfall = shop.bundles[0];
    expect(snowfall.assetId, 'a4102640-42ce-c5e8-562a-06937ec4d844');
    expect((snowfall.totalBase, snowfall.totalDiscounted), (7650, 5100));
    expect(snowfall.expiresAt, _fetched.add(const Duration(seconds: 747038)));
    expect(snowfall.items.map((i) => i.kind).toSet(), {ItemKind.skin});
    expect((snowfall.items.first.basePrice, snowfall.items.first.discountedPrice), (2550, 0)); // the free knife
    expect(snowfall.wholesaleOnly, isFalse);

    final grave = shop.bundles[1];
    expect(grave.wholesaleOnly, isTrue);
    expect(grave.items.map((i) => i.kind), [ItemKind.card, ItemKind.spray, ItemKind.buddy]);
    expect((grave.totalBase, grave.totalDiscounted), (1575, 1375));
  });

  test('bundle accessories resolve to names and art; unknown types do not', () {
    final grave = parseShop(_storefront(), fetchedAt: _fetched).bundles[1];
    for (final item in grave.items) {
      final shown = describeItem(catalog, item.kind, item.itemId);
      expect(shown?.name, isNotEmpty, reason: '${item.kind} ${item.itemId}');
    }
    expect(catalog.bundles['afdba6be-446d-81c3-bf8d-20a6a1cc5af0']?.name, isNotEmpty);
    expect(describeItem(catalog, ItemKind.of('not-a-type'), 'x'), isNull);
  });

  test('describeItem for a chroma returns its fullRender even when displayIcon is null or present', () {
    final rgx = named(catalog, 'RGX 11z Pro Vandal');
    for (final chroma in [rgx.chromas[1], rgx.chromas[2]]) {
      expect(chroma.icon, isNull);
      final shown = describeItem(catalog, ItemKind.chroma, chroma.id.value);
      expect(shown?.name, chroma.name);
      expect(shown?.icon, chroma.render);
      expect(shown?.icon, endsWith('fullrender.png'));
      expect(shown?.icon, isNot(rgx.icon));
    }

    final immortalized = named(catalog, 'Immortalized Vandal');
    final variant = immortalized.chromas[1];
    expect(variant.icon, endsWith('displayicon.png'));
    expect(describeItem(catalog, ItemKind.chroma, variant.id.value)?.icon, variant.render);
  });

  test('no BonusStore key means no Night Market', () {
    expect(parseShop(_storefront(), fetchedAt: _fetched).nightMarket, isNull);
  });

  test('Night Market: six offers, discount computed from the prices, Riot\'s seen flag kept', () {
    final market = parseShop({..._storefront(), 'BonusStore': _bonusStore()}, fetchedAt: _fetched).nightMarket!;
    expect(market.offers, hasLength(6));
    final first = market.offers.first;
    expect((first.basePrice, first.price, first.discountPercent), (1275, 740, 42));
    expect(first.seen, isFalse);
    expect(market.expiresAt, _fetched.add(const Duration(days: 3)));
  });

  /// Cards are found by their semantics label, so the caller disposes the returned handle.
  Future<SemanticsHandle> pumpSection(
    WidgetTester tester,
    NightMarket market, {
    Set<SkinId> wishlist = const {},
    ShopOwnership ownership = ShopOwnership.none,
  }) async {
    final semantics = tester.ensureSemantics();
    tester.view.physicalSize = const Size(400 * 3, 860 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final dir = Directory.systemTemp.createTempSync('night_test');
    addTearDown(() => deleteTempDir(dir));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        accountFileProvider.overrideWithValue(File('${dir.path}/account.json')),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: NightMarketSection(market: market, catalog: catalog, wishlist: wishlist, ownership: ownership),
          ),
        ),
      ),
    ));
    await tester.pump();
    return semantics;
  }

  /// The reveal loops its sky forever, so it never settles: step through a fixed stretch instead.
  Future<void> play(WidgetTester tester, Duration d) async {
    for (var t = Duration.zero; t < d; t += const Duration(milliseconds: 50)) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('a sealed Night Market opens into the reveal; a tapped card shows its skin and discounted price',
      (tester) async {
    final market = parseShop({..._storefront(), 'BonusStore': _bonusStore()}, fetchedAt: _fetched).nightMarket!;
    final semantics = await pumpSection(tester, market);
    expect(find.text('1 OF 6 STILL SEALED'), findsOneWidget); // only the first offer is unseen
    expect(find.text('ALTITUDE ODIN'), findsNothing);

    await tester.tap(find.text('OPEN THE MARKET'));
    await play(tester, const Duration(seconds: 3));
    expect(find.bySemanticsLabel(NightMarketReveal.sealedLabel), findsOneWidget);
    expect(find.text('ALTITUDE ODIN'), findsNothing);

    await tester.tap(find.bySemanticsLabel(NightMarketReveal.sealedLabel));
    await play(tester, const Duration(seconds: 3));
    expect(find.bySemanticsLabel(NightMarketReveal.sealedLabel), findsNothing);
    expect(find.text('ALTITUDE ODIN'), findsNWidgets(2), reason: 'its card, and the tally names it the best deal');
    expect(find.text('740'), findsOneWidget);
    expect(find.text('1,275'), findsOneWidget); // the old price, struck through
    expect(find.text('-42%'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('DONE'));
    await play(tester, const Duration(seconds: 1));
    expect(find.text('OPEN THE MARKET'), findsNothing, reason: 'the flip is remembered, so the gate is gone');
    expect(find.text('ALTITUDE ODIN'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('an opened Night Market replays its reveal from the savings strip without remembering it',
      (tester) async {
    final parsed = parseShop({..._storefront(), 'BonusStore': _bonusStore()}, fetchedAt: _fetched).nightMarket!;
    final market = NightMarket(
      offers: [
        for (final o in parsed.offers) NightMarketOffer(offerId: o.offerId, basePrice: o.basePrice, price: o.price, seen: true),
      ],
      expiresAt: parsed.expiresAt,
    );
    final semantics = await pumpSection(tester, market);
    expect(find.text('OPEN THE MARKET'), findsNothing);

    await tester.tap(find.byIcon(Icons.replay));
    await play(tester, const Duration(seconds: 3));
    expect(find.bySemanticsLabel(NightMarketReveal.sealedLabel), findsNWidgets(6));

    expect(find.text('TAP A CARD'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(NightMarketReveal.sealedLabel).first);
    await tester.pump();
    expect(find.text('5 SEALED'), findsOneWidget, reason: 'the count drops on the tap, not when the flip ends');
    await play(tester, const Duration(seconds: 3));
    expect(find.bySemanticsLabel(NightMarketReveal.sealedLabel), findsNWidgets(5));
    final container = ProviderScope.containerOf(tester.element(find.byType(NightMarketReveal)));
    expect(container.read(revealsProvider).value, isEmpty);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('reveal all opens every sealed card, then tallies what the market saves', (tester) async {
    final parsed = parseShop({..._storefront(), 'BonusStore': _bonusStore()}, fetchedAt: _fetched).nightMarket!;
    final market = NightMarket(
      offers: [
        for (final o in parsed.offers) NightMarketOffer(offerId: o.offerId, basePrice: o.basePrice, price: o.price, seen: false),
      ],
      expiresAt: parsed.expiresAt,
    );
    final saving = market.offers.fold(0, (sum, o) => sum + o.basePrice - o.price);
    final semantics = await pumpSection(tester, market);
    expect(find.text('6 SEALED OFFERS'), findsOneWidget);

    await tester.tap(find.text('OPEN THE MARKET'));
    await play(tester, const Duration(seconds: 3));
    expect(find.bySemanticsLabel(NightMarketReveal.sealedLabel), findsNWidgets(6));
    expect(find.text('DONE'), findsNothing);

    await tester.tap(find.text(NightMarketReveal.revealAll));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('REVEALING · 6 LEFT'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 700));
    expect(find.text(NightMarketReveal.revealAll), findsNothing, reason: 'the button steps aside while cards open');
    var lastLeft = 6;
    for (var t = 0; t < 120; t++) {
      await tester.pump(const Duration(milliseconds: 50));
      final counter = find.textContaining('LEFT');
      if (counter.evaluate().isEmpty) continue;
      final left = int.parse(RegExp(r'(\d+) LEFT').firstMatch((tester.widget<Text>(counter.first)).data!)!.group(1)!);
      expect(left, inInclusiveRange(1, lastLeft), reason: 'counts down and never reads 0 LEFT');
      lastLeft = left;
    }
    expect(find.bySemanticsLabel(NightMarketReveal.sealedLabel), findsNothing);
    expect(find.text('ALTITUDE ODIN'), findsNWidgets(2), reason: 'its card, and the tally names it the best deal');
    expect(find.text('DONE'), findsOneWidget);
    expect(find.text(grouped(saving)), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('an owned Night Market offer shows OWNED in grid and reveal and is excluded from savings', (tester) async {
    final parsed = parseShop({..._storefront(), 'BonusStore': _bonusStore()}, fetchedAt: _fetched).nightMarket!;
    final market = NightMarket(
      offers: [
        for (final o in parsed.offers) NightMarketOffer(offerId: o.offerId, basePrice: o.basePrice, price: o.price, seen: true),
      ],
      expiresAt: parsed.expiresAt,
    );
    final odin = named(catalog, 'Altitude Odin');
    final ownership = ShopOwnership(owned: Owned(levels: {odin.levels.first.id}, chromas: const {}));
    final unownedSaving = market.offers.skip(1).fold(0, (sum, o) => sum + o.basePrice - o.price);

    final semantics = await pumpSection(tester, market, wishlist: {odin.id}, ownership: ownership);
    await play(tester, const Duration(seconds: 1));
    expect(find.byType(OwnedLabel), findsOneWidget);
    expect(find.text('-42%'), findsNothing);
    expect(find.text('★ WISHLIST'), findsNothing);
    expect(find.text('BEST -40%'), findsOneWidget);
    expect(find.text(grouped(unownedSaving)), findsOneWidget);

    await tester.tap(find.byIcon(Icons.replay));
    await play(tester, const Duration(seconds: 3));
    await tester.tap(find.text(NightMarketReveal.revealAll));
    await play(tester, const Duration(seconds: 6));

    expect(find.byType(OwnedLabel), findsOneWidget);
    expect(find.text('DONE'), findsOneWidget);
    expect(find.text(grouped(unownedSaving)), findsOneWidget);
    expect(find.text('-42%'), findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}
