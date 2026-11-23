import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/main.dart';

void main() {
  testWidgets('starts on Shop and switches between all four tabs', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: ValoApp()));

    const labels = ['Shop', 'Loadout', 'Owned', 'Catalog'];
    // IndexedStack keeps every tab built, so assert which one is on screen (hit-testable).
    void expectVisible(String label) {
      for (final l in labels) {
        expect(find.text('$l tab').hitTestable(), l == label ? findsOneWidget : findsNothing);
      }
    }

    expect(find.text('Not signed in'), findsOneWidget);
    expectVisible('Shop');
    for (final label in ['Loadout', 'Owned', 'Catalog', 'Shop']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expectVisible(label);
    }
  });
}
