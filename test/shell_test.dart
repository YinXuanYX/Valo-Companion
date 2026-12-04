import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/catalog/store.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/main.dart';
import 'package:valo_companion/platform.dart';
import 'package:valo_companion/shop/widget_snapshot.dart';

import 'support/fake_http.dart';
import 'support/temp_dir.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('shell_test'));
  tearDown(() {
    openTabRequest.value = null;
    FakeHttp.closeAll();
    deleteTempDir(dir);
  });

  Widget app() {
    final http = FakeHttp({});
    return appScope(
      overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        dioProvider.overrideWithValue(http.dio()),
        catalogStoreProvider.overrideWithValue(CatalogStore(Directory('${dir.path}/catalog'), http.dio())),
        accountFileProvider.overrideWithValue(File('${dir.path}/account.json')),
        reauthProvider.overrideWithValue(() async => const LoginRequired()),
        clearCookiesProvider.overrideWithValue(() async {}),
        shopWidgetRedrawProvider.overrideWithValue(() async {}),
      ],
      child: const ValoApp(),
    );
  }

  testWidgets('starts on Shop and switches between every tab', (tester) async {
    await tester.pumpWidget(app());

    // IndexedStack keeps every tab built, so assert which one is on screen (hit-testable).
    // Each tab is identified by text only it shows; Catalog shows a loading or error state here.
    const marks = {
      'Shop': 'Sign in to see your daily shop.',
      'Career': 'Sign in to see your career.',
      'Loadout': 'Sign in to see your loadout.',
      'Collection': 'Sign in to see what your skins are worth.',
    };
    void expectVisible(String label) {
      for (final e in marks.entries) {
        expect(find.text(e.value).hitTestable(), e.key == label ? findsOneWidget : findsNothing);
      }
    }

    // The bottom bar, in order.
    final labels = [for (final l in ['SHOP', 'CAREER', 'LOADOUT', 'COLLECTION', 'CATALOG']) tester.getCenter(find.text(l)).dx];
    expect(labels, [...labels]..sort());

    expectVisible('Shop');
    for (final label in ['Career', 'Loadout', 'Collection', 'Catalog', 'Shop']) {
      await tester.tap(find.text(label.toUpperCase()));
      await tester.pump();
      expectVisible(label);
    }
  });

  testWidgets('at 360x780 logical size the bottom bar fits all 5 labels inside their slots with no overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final errors = <FlutterErrorDetails>[];
    final prevOnError = FlutterError.onError;
    FlutterError.onError = errors.add;
    addTearDown(() => FlutterError.onError = prevOnError);

    await tester.pumpWidget(app());
    await tester.pump();

    expect(errors, isEmpty);
    const slotWidth = 360.0 / 5;
    const labels = ['SHOP', 'CAREER', 'LOADOUT', 'COLLECTION', 'CATALOG'];
    for (var i = 0; i < labels.length; i++) {
      final rect = tester.getRect(find.text(labels[i]));
      expect(rect.width, lessThanOrEqualTo(slotWidth), reason: '${labels[i]} width ${rect.width} > $slotWidth');
      expect(rect.left, greaterThanOrEqualTo(i * slotWidth - 0.01), reason: '${labels[i]} overflows slot left');
      expect(rect.right, lessThanOrEqualTo((i + 1) * slotWidth + 0.01), reason: '${labels[i]} overflows slot right');
    }
  });

  testWidgets('the gear opens settings: account status, clear cache, no sign-out when signed out', (tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byTooltip('Settings'));
    await tester.pump(const Duration(milliseconds: 600)); // not pumpAndSettle: the catalog spinner never settles
    expect(find.text('Not signed in'), findsOneWidget);
    expect(find.text('Clear image & catalog cache'), findsOneWidget);
    expect(find.text('Sign out'), findsNothing);
    expect(find.text('Refresh store'), findsNothing);
  });

  testWidgets('top bar offers sign-in when signed out and shows the Riot ID when signed in', (tester) async {
    await tester.pumpWidget(app());
    expect(find.widgetWithText(AppBar, 'SIGN IN'), findsOneWidget);

    File('${dir.path}/account.json').writeAsStringSync(jsonEncode(
        const Account(puuid: Puuid('p'), shard: Shard.ap, gameName: 'Player', tagLine: 'TAG').toJson()));
    await tester.pumpWidget(const SizedBox()); // unmount, then relaunch with the saved account
    await tester.pumpWidget(app());
    expect(find.widgetWithText(AppBar, 'Player'), findsOneWidget);
    expect(find.widgetWithText(AppBar, '#TAG'), findsOneWidget);
    expect(find.widgetWithText(AppBar, 'SIGN IN'), findsNothing);
  });

  testWidgets('openTabRequest for shop returns to Shop from another tab or open sheet', (tester) async {
    await tester.pumpWidget(app());

    await tester.tap(find.text('COLLECTION'));
    await tester.pump();
    expect(find.text('Sign in to see your daily shop.').hitTestable(), findsNothing);
    expect(find.text('Sign in to see what your skins are worth.').hitTestable(), findsOneWidget);

    openTabRequest.value = 'shop';
    await tester.pump();
    expect(openTabRequest.value, isNull);
    expect(find.text('Sign in to see your daily shop.').hitTestable(), findsOneWidget);

    await tester.tap(find.text('LOADOUT'));
    await tester.pump();
    await tester.tap(find.byTooltip('Settings'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Not signed in'), findsOneWidget);

    openTabRequest.value = 'shop';
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Not signed in'), findsNothing);
    expect(find.text('Sign in to see your daily shop.').hitTestable(), findsOneWidget);
  });

  testWidgets('incoming openTab platform call updates openTabRequest and selects Shop', (tester) async {
    initPlatformHandlers();
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('valo/platform'), null));

    await tester.pumpWidget(app());
    await tester.tap(find.text('COLLECTION'));
    await tester.pump();
    expect(find.text('Sign in to see your daily shop.').hitTestable(), findsNothing);

    final codec = const StandardMethodCodec();
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'valo/platform',
      codec.encodeMethodCall(const MethodCall('openTab', 'shop')),
      (_) {},
    );
    await tester.pump();
    expect(find.text('Sign in to see your daily shop.').hitTestable(), findsOneWidget);
  });
}
