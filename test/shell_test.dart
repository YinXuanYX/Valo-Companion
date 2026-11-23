import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/catalog/store.dart';
import 'package:valo_companion/main.dart';

import 'support/fake_http.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('shell_test'));
  tearDown(() {
    FakeHttp.closeAll();
    dir.deleteSync(recursive: true);
  });

  Widget app() {
    final http = FakeHttp({});
    return ProviderScope(
      overrides: [
        dioProvider.overrideWithValue(http.dio()),
        catalogStoreProvider.overrideWithValue(CatalogStore(Directory('${dir.path}/catalog'), http.dio())),
        accountFileProvider.overrideWithValue(File('${dir.path}/account.json')),
        reauthProvider.overrideWithValue(() async => const LoginRequired()),
        clearCookiesProvider.overrideWithValue(() async {}),
      ],
      child: const ValoApp(),
    );
  }

  testWidgets('starts on Shop and switches between all four tabs', (tester) async {
    await tester.pumpWidget(app());

    // IndexedStack keeps every tab built, so assert which one is on screen (hit-testable).
    // Catalog shows its own content (a loading or error state here), so it is checked by that instead.
    void expectVisible(String label) {
      for (final l in ['Shop', 'Loadout', 'Owned']) {
        expect(find.text('$l tab').hitTestable(), l == label ? findsOneWidget : findsNothing);
      }
    }

    expectVisible('Shop');
    for (final label in ['Loadout', 'Owned', 'Catalog', 'Shop']) {
      await tester.tap(find.text(label));
      await tester.pump();
      expectVisible(label);
    }
  });

  testWidgets('top bar offers sign-in when signed out and shows the Riot ID when signed in', (tester) async {
    await tester.pumpWidget(app());
    expect(find.text('Sign in'), findsOneWidget);

    File('${dir.path}/account.json').writeAsStringSync(jsonEncode(
        const Account(puuid: Puuid('p'), shard: Shard.ap, gameName: 'Player', tagLine: 'TAG').toJson()));
    await tester.pumpWidget(const SizedBox()); // unmount, then relaunch with the saved account
    await tester.pumpWidget(app());
    expect(find.text('Player#TAG'), findsOneWidget);
    expect(find.text('Sign in'), findsNothing);
  });
}
