import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/skin_inspector.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/catalog/video_cache.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/main.dart';

import '../catalog/parse_test.dart' show fixtureData, named, parse;
import '../support/fake_http.dart';
import '../support/pump_until.dart';
import '../support/temp_dir.dart';

void main() {
  final catalog = parse(fixtureData());
  final rgx = named(catalog, 'RGX 11z Pro Vandal');
  late Directory dir;

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  setUp(() {
    dir = Directory.systemTemp.createTempSync('skin_inspector_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, (_) async => dir.path);
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProviderChannel, null);
    FakeHttp.closeAll();
    deleteTempDir(dir);
  });

  Future<void> openInspector(
    WidgetTester tester, {
    required bool metered,
    required FakeHttp http,
  }) async {
    await tester.pumpWidget(appScope(
      overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        dioProvider.overrideWithValue(http.dio()),
        accountFileProvider.overrideWithValue(File('${dir.path}/account.json')),
        networkMeteredProvider.overrideWithValue(() async => metered),
      ],
      child: MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showSkinInspector(context, rgx, catalog),
              child: const Text('OPEN INSPECTOR'),
            ),
          ),
        ),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump();
    await tester.tap(find.text('OPEN INSPECTOR'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('uncached preview video asks before playing on mobile data; Cancel makes zero requests', (tester) async {
    tester.view.physicalSize = const Size(420 * 3, 1200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final http = FakeHttp({});
    await openInspector(tester, metered: true, http: http);

    await tester.tap(find.byIcon(Icons.play_circle_outline).first);
    await tester.pump();
    await pumpUntil(tester, () => find.text('Play on mobile data?').evaluate().isNotEmpty);
    expect(find.text('Play on mobile data?'), findsOneWidget);

    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Play on mobile data?'), findsNothing);
    expect(http.requests, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('cached preview video plays on mobile data without warning or network request', (tester) async {
    tester.view.physicalSize = const Size(420 * 3, 1200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final videoUrl = rgx.levels.firstWhere((l) => l.video != null).video!;
    final cache = VideoCache(Directory('${dir.path}/video_cache'));
    final f = cache.fileFor(videoUrl);
    f.parent.createSync(recursive: true);
    f.writeAsBytesSync(List.filled(64, 1));

    final http = FakeHttp({});
    await openInspector(tester, metered: true, http: http);

    await tester.tap(find.byIcon(Icons.play_circle_outline).first);
    await tester.pump();
    await pumpUntil(tester, () => find.byIcon(Icons.stop_circle_outlined).evaluate().isNotEmpty);
    expect(find.text('Play on mobile data?'), findsNothing);
    expect(find.byIcon(Icons.stop_circle_outlined), findsOneWidget);
    expect(http.requests, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('turning off warnVideoOnCellular skips the mobile-data dialog', (tester) async {
    tester.view.physicalSize = const Size(420 * 3, 1200 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    File('${dir.path}/data_settings.json').writeAsStringSync(jsonEncode({
      'offlinePackEnabled': false,
      'includeVariants': false,
      'warnVideoOnCellular': false,
    }));

    final http = FakeHttp({});
    await openInspector(tester, metered: true, http: http);

    await tester.tap(find.byIcon(Icons.play_circle_outline).first);
    await tester.pump();
    await pumpUntil(tester, () => find.byIcon(Icons.stop_circle_outlined).evaluate().isNotEmpty);
    expect(find.text('Play on mobile data?'), findsNothing);
    expect(find.byIcon(Icons.stop_circle_outlined), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });
}
