// Renders the Night Market reveal frame by frame to PNGs, with the app's real fonts, so the animation can be
// reviewed without a phone. Run: flutter test tool/night_market_frames_test.dart
// Frames land in build/night_market_frames/. Skin art is network-only, so cards show the placeholder icon.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/app/night_market.dart';
import 'package:valo_companion/app/theme.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/shop/model.dart';

import '../test/catalog/parse_test.dart' show fixtureData, parse;

Future<void> _loadFonts() async {
  Future<ByteData> file(String path) async => ByteData.sublistView(await File(path).readAsBytes());
  final flutterRoot = File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.parent.path;
  final fonts = {
    'BebasNeue': ['assets/fonts/BebasNeue-Regular.ttf'],
    'Barlow': [for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/Barlow-$w.ttf'],
    'MaterialIcons': ['$flutterRoot/bin/cache/artifacts/material_fonts/materialicons-regular.otf'],
  };
  for (final MapEntry(key: family, value: paths) in fonts.entries) {
    final loader = FontLoader(family);
    for (final p in paths) {
      loader.addFont(file(p));
    }
    await loader.load();
  }
}

const _bases = [1775, 2175, 1775, 875, 1775, 2475];
const _discounts = [32, 18, 46, 20, 41, 27];

void main() {
  final out = Directory('build/night_market_frames');
  final catalog = parse(fixtureData());

  testWidgets('render Night Market frames', (tester) async {
    await tester.runAsync(_loadFonts);
    if (out.existsSync()) out.deleteSync(recursive: true);
    out.createSync(recursive: true);
    tester.view.physicalSize = const Size(412 * 2, 892 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    SkinLevelId level(String name) => catalog.skins.values.singleWhere((s) => s.name == name).levels.first.id;
    final picks = [
      for (final name in ['RGX 11z Pro Vandal', 'Altitude Odin', 'Aristocrat Vandal', 'Immortalized Vandal', 'RGX 11z Pro Blade', 'Standard Odin'])
        level(name),
    ];
    final wishlist = {catalog.skins.values.singleWhere((s) => s.name == 'Aristocrat Vandal').id};
    final market = NightMarket(
      offers: [
        for (final (i, id) in picks.indexed)
          NightMarketOffer(offerId: id, basePrice: _bases[i], price: (_bases[i] * (100 - _discounts[i]) / 100).round(), seen: false),
      ],
      expiresAt: DateTime.now().add(const Duration(days: 4, hours: 7)),
    );

    final dir = Directory.systemTemp.createTempSync('nm_frames');
    const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(pathProvider, (_) async => dir.path);
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(pathProvider, null));
    final boundary = GlobalKey();
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        accountFileProvider.overrideWithValue(File('${dir.path}/account.json')),
      ],
      child: RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTheme(),
          home: Scaffold(
            body: ListView(padding: const EdgeInsets.fromLTRB(16, 40, 16, 16), children: [
              NightMarketSection(market: market, catalog: catalog, wishlist: wishlist),
            ]),
          ),
        ),
      ),
    ));

    var n = 0;
    Future<void> shot(String label) async {
      final image = await tester.runAsync(() async {
        final ro = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img = await ro.toImage(pixelRatio: tester.view.devicePixelRatio);
        return (await img.toByteData(format: ui.ImageByteFormat.png))!;
      });
      final name = label.startsWith('seq/') ? label : '${(n++).toString().padLeft(2, '0')}_$label';
      File('${out.path}/$name.png').writeAsBytesSync(image!.buffer.asUint8List());
    }

    // NM_SEQUENCE=1 also saves every third frame (~20 fps) to seq/, for stitching into a clip.
    final sequence = Platform.environment['NM_SEQUENCE'] == '1';
    if (sequence) Directory('${out.path}/seq').createSync();
    var tick = 0, seq = 0;
    Future<void> advance(int ms) async {
      for (var t = 0; t < ms; t += 16) {
        await tester.pump(const Duration(milliseconds: 16));
        if (sequence && tick++ % 3 == 0) await shot('seq/${(seq++).toString().padLeft(4, '0')}');
      }
    }

    await advance(900);
    await shot('gate');
    await tester.tap(find.text('OPEN THE MARKET'));
    await advance(220);
    await shot('portal_a');
    await advance(200);
    await shot('portal_b');
    await advance(330);
    await shot('deal_a');
    await advance(400);
    await shot('deal_b');
    await advance(500);
    await shot('deal_c');
    await advance(900);
    await shot('sealed');

    await tester.tap(find.bySemanticsLabel(NightMarketReveal.sealedLabel).first);
    await advance(250);
    await shot('charge_a');
    await advance(380);
    await shot('charge_b');
    await advance(150);
    await shot('flip_a');
    await advance(80);
    await shot('burst_a');
    await advance(130);
    await shot('burst_b');
    await advance(250);
    await shot('burst_c');
    await advance(600);
    await shot('slam');
    await advance(1200);
    await shot('ultra_open');

    await tester.tap(find.text(NightMarketReveal.revealAll));
    await advance(700);
    await shot('all_a');
    await advance(500);
    await shot('all_b');
    await advance(700);
    await shot('all_c');
    await advance(3200);
    await shot('summary');
    await tester.tap(find.text('DONE'));
    await advance(1400);
    await shot('opened_section');
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });
}
