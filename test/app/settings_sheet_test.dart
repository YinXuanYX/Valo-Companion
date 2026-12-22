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
import 'package:valo_companion/catalog/asset_pack.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/catalog/video_cache.dart';
import 'package:valo_companion/collection/alerts.dart';
import 'package:valo_companion/common/data_settings.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/main.dart';

import '../catalog/parse_test.dart' show fixtureData, parse;
import '../support/fake_http.dart';
import '../support/pump_until.dart';
import '../support/temp_dir.dart';

class _StaticCatalog extends CatalogNotifier {
  _StaticCatalog(this.catalog);
  final Catalog catalog;
  @override
  Future<Catalog> build() async => catalog;
}

class _MemoryAssetStore implements AssetStore {
  final cached = <String>{};
  var cleared = 0;

  @override
  Future<bool> has(String url) async => cached.contains(url);

  @override
  Future<void> download(String url) async => cached.add(url);

  @override
  Future<void> clear() async {
    cleared++;
    cached.clear();
  }
}

class _Host extends ConsumerWidget {
  const _Host();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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

  testWidgets('signing out turns the daily background check off and cancels the job', (tester) async {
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

    await tester.pumpWidget(appScope(
      overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        dioProvider.overrideWithValue(FakeHttp({}).dio()),
        accountFileProvider.overrideWithValue(accountFile),
        clearCookiesProvider.overrideWithValue(() async {}),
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
    await pumpUntil(tester, () => container.read(authProvider) is SignedOut);

    expect(container.read(authProvider), isA<SignedOut>());
    expect((await container.read(alertsProvider.future)).enabled, isFalse);
    final rawAlerts = jsonDecode(File('${dir.path}/alerts.json').readAsStringSync()) as Map<String, dynamic>;
    expect(rawAlerts['enabled'], isFalse);
    expect(platformCalls, contains('cancelShopCheck'));
  });

  testWidgets('Data & offline storage downloads core pack on Wi-Fi, guards cellular, and clears video cache',
      (tester) async {
    final catalog = parse(fixtureData());
    final store = _MemoryAssetStore();
    var metered = true;

    // Seed a cached video file so Clear videos shows up.
    final vCache = VideoCache(Directory('${dir.path}/video_cache'));
    final vf = vCache.fileFor('https://videos.test/clip.mp4');
    vf.parent.createSync(recursive: true);
    vf.writeAsBytesSync(List.filled(2048, 7));

    await tester.pumpWidget(appScope(
      overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        dioProvider.overrideWithValue(FakeHttp({}).dio()),
        accountFileProvider.overrideWithValue(File('${dir.path}/account.json')),
        catalogProvider.overrideWith(() => _StaticCatalog(catalog)),
        assetStoreProvider.overrideWithValue(store),
        networkMeteredProvider.overrideWithValue(() async => metered),
      ],
      child: MaterialApp(theme: buildTheme(), home: const _Host()),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();

    await tester.tap(find.text('OPEN SETTINGS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Data & offline storage'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await pumpUntil(tester, () => find.textContaining('Cached on device').evaluate().isNotEmpty);

    expect(find.text('OFFLINE SKIN PACK (WI-FI)'), findsOneWidget);
    expect(find.text('Include skin variants'), findsOneWidget);
    expect(find.text('WARN ON MOBILE DATA'), findsOneWidget);
    expect(find.textContaining('Videos 2 KB'), findsOneWidget);

    // Turning offline pack on while metered pauses and downloads 0 files.
    final packSwitch = find.descendant(
      of: find.ancestor(of: find.text('OFFLINE SKIN PACK (WI-FI)'), matching: find.byType(Row)),
      matching: find.byType(Switch),
    );
    await tester.tap(packSwitch);
    await pumpUntil(tester, () => find.textContaining('connect to Wi-Fi').evaluate().isNotEmpty);
    expect(store.cached, isEmpty);

    // On Wi-Fi, tapping RETRY downloads every core URL and reports Up to date.
    metered = false;
    await tester.tap(find.text('RETRY'));
    await pumpUntil(tester, () => find.textContaining('Up to date').evaluate().isNotEmpty);
    expect(store.cached, hasLength(coreAssetUrls(catalog).length));

    // Clear cached videos resets video storage to 0 B.
    await tester.tap(find.text('CLEAR VIDEOS'));
    await pumpUntil(tester, () => find.textContaining('Videos 0 B').evaluate().isNotEmpty);
    expect(await tester.runAsync(vCache.totalBytes), 0);

    // Settings persisted to disk.
    final saved = DataSettings.fromJson(jsonDecode(File('${dir.path}/data_settings.json').readAsStringSync()));
    expect(saved.offlinePackEnabled, isTrue);
    expect(saved.warnVideoOnCellular, isTrue);
  });
}
