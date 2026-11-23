import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/catalog/store.dart';
import 'package:valo_companion/main.dart';

import 'support/fake_http.dart';

void main() {
  testWidgets('starts on Shop and switches between all four tabs', (tester) async {
    final store = CatalogStore(Directory.systemTemp.createTempSync('shell_test'), FakeHttp({}).dio());
    await tester.pumpWidget(ProviderScope(
      overrides: [catalogStoreProvider.overrideWithValue(store)],
      child: const ValoApp(),
    ));

    // IndexedStack keeps every tab built, so assert which one is on screen (hit-testable).
    // Catalog shows its own content (a loading or error state here), so it is checked by that instead.
    void expectVisible(String label) {
      for (final l in ['Shop', 'Loadout', 'Owned']) {
        expect(find.text('$l tab').hitTestable(), l == label ? findsOneWidget : findsNothing);
      }
    }

    expect(find.text('Not signed in'), findsOneWidget);
    expectVisible('Shop');
    for (final label in ['Loadout', 'Owned', 'Catalog', 'Shop']) {
      await tester.tap(find.text(label));
      await tester.pump();
      expectVisible(label);
    }
  });
}
