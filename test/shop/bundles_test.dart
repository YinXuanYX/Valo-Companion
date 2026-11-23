import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:valo_companion/app/flip_card.dart';
import 'package:valo_companion/app/shop_tab.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/riot/wallet.dart';
import 'package:valo_companion/shop/model.dart';

import '../catalog/parse_test.dart' show fixtureData, parse;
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

void main() {
  final catalog = parse(fixtureData());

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

  testWidgets('an unseen Night Market card starts face down and flips on tap', (tester) async {
    final market = parseShop({..._storefront(), 'BonusStore': _bonusStore()}, fetchedAt: _fetched).nightMarket!;
    final dir = Directory.systemTemp.createTempSync('night_test');
    addTearDown(() => deleteTempDir(dir));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        accountFileProvider.overrideWithValue(File('${dir.path}/account.json')),
      ],
      child: MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: NightMarketSection(market: market, catalog: catalog))),
      ),
    ));
    await tester.pump();
    expect(find.text(FlipCard.hint), findsOneWidget); // only the first offer is unseen
    expect(find.text('ALTITUDE ODIN'), findsNothing);

    await tester.tap(find.text(FlipCard.hint));
    await tester.pumpAndSettle();
    expect(find.text(FlipCard.hint), findsNothing);
    expect(find.text('ALTITUDE ODIN'), findsOneWidget);
    expect(find.text('740'), findsOneWidget);
    expect(find.text('1,275'), findsOneWidget); // the old price, struck through
    expect(find.text('-42%'), findsOneWidget);
  });
}
