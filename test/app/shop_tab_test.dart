import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/shop_tab.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/collection/wishlist.dart';
import 'package:valo_companion/shop/model.dart';
import 'package:valo_companion/shop/reveals.dart';
import 'package:valo_companion/shop/shop_controller.dart';

import '../catalog/parse_test.dart' show fixtureData, parse, named;
import '../collection/history_test.dart' show shopOf;
import '../support/temp_dir.dart';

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
  setUp(() => dir = Directory.systemTemp.createTempSync('shop_tab_test'));
  tearDown(() => deleteTempDir(dir));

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
}
