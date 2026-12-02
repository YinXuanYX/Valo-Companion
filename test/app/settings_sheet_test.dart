import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/settings_sheet.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/collection/alerts.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/main.dart';
import 'package:valo_companion/shop/widget_snapshot.dart';

import '../support/fake_http.dart';
import '../support/temp_dir.dart';

class _Host extends ConsumerWidget {
  const _Host();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(shopWidgetProvider, (_, _) {});
    return Scaffold(
      body: TextButton(
        onPressed: () => showSettingsSheet(context, ref),
        child: const Text('OPEN SETTINGS'),
      ),
    );
  }
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('settings_sheet_test'));
  tearDown(() {
    FakeHttp.closeAll();
    deleteTempDir(dir);
  });

  testWidgets('signing out turns the daily background check off, cancels the job, and writes a signedOut widget snapshot',
      (tester) async {
    final platformCalls = <String>[];
    const channel = MethodChannel('valo/platform');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      platformCalls.add(call.method);
      return null;
    });
    addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    final accountFile = File('${dir.path}/account.json')
      ..writeAsStringSync(
          jsonEncode(const Account(puuid: Puuid('p'), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));
    File('${dir.path}/alerts.json').writeAsStringSync(jsonEncode({'enabled': true, 'notify': true}));
    var redraws = 0;

    await tester.pumpWidget(appScope(
      overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        dioProvider.overrideWithValue(FakeHttp({}).dio()),
        accountFileProvider.overrideWithValue(accountFile),
        clearCookiesProvider.overrideWithValue(() async {}),
        shopWidgetRedrawProvider.overrideWithValue(() async => redraws++),
      ],
      child: MaterialApp(theme: buildTheme(), home: const _Host()),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    await tester.tap(find.text('OPEN SETTINGS'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();
    expect(find.text('Sign out?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
    final container = ProviderScope.containerOf(tester.element(find.byType(_Host)));
    final limit = DateTime.now().add(const Duration(seconds: 5));
    while ((container.read(authProvider) is! SignedOut || redraws < 1) && DateTime.now().isBefore(limit)) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 10));
    }

    expect(container.read(authProvider), isA<SignedOut>());
    expect((await container.read(alertsProvider.future)).enabled, isFalse);
    final rawAlerts = jsonDecode(File('${dir.path}/alerts.json').readAsStringSync()) as Map<String, dynamic>;
    expect(rawAlerts['enabled'], isFalse);
    expect(platformCalls, contains('cancelShopCheck'));

    final widgetFile = File('${dir.path}/widget_shop.json');
    expect(widgetFile.existsSync(), isTrue);
    expect((jsonDecode(widgetFile.readAsStringSync()) as Map<String, dynamic>)['status'], 'signedOut');
    expect(redraws, greaterThanOrEqualTo(1));
  });
}
