import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/catalog/asset_pack.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/common/data_settings.dart';
import 'package:valo_companion/common/providers.dart';

import '../support/temp_dir.dart';
import 'parse_test.dart' show fixtureData, named, parse;

class _StaticCatalog extends CatalogNotifier {
  _StaticCatalog(this.catalog);
  final Catalog catalog;
  @override
  Future<Catalog> build() async => catalog;
}

class _FakeAssetStore implements AssetStore {
  _FakeAssetStore({Set<String>? initial, this.failUrls = const {}, this.onDownload})
      : cached = {...?initial};

  final Set<String> cached;
  final Set<String> failUrls;
  final Future<void> Function(String url)? onDownload;
  final downloaded = <String>[];
  var cleared = 0;

  @override
  Future<bool> has(String url) async => cached.contains(url);

  @override
  Future<void> download(String url) async {
    await onDownload?.call(url);
    downloaded.add(url);
    if (failUrls.contains(url)) throw StateError('failed $url');
    cached.add(url);
  }

  @override
  Future<void> clear() async {
    cleared++;
    cached.clear();
  }
}

void main() {
  final catalog = parse(fixtureData());
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('asset_pack_test'));
  tearDown(() => deleteTempDir(dir));

  test('coreAssetUrls includes skins, buddies, agents, maps, tiers, ranks and borders, excluding bundles/cards/sprays/videos',
      () {
    final core = coreAssetUrls(catalog);
    final withVariants = coreAssetUrls(catalog, includeVariants: true);

    final rgx = named(catalog, 'RGX 11z Pro Vandal');
    expect(core, contains(rgx.icon));
    expect(core, contains(catalog.agents.values.first.icon));
    expect(core, contains(catalog.buddies.values.first.icon));
    expect(core, isNot(contains(catalog.bundles.values.first.banner)));
    expect(core, isNot(contains(catalog.cards.values.first.large)));
    expect(core, isNot(contains(catalog.sprays.values.first.icon)));
    expect(core.where((u) => u.endsWith('.mp4')), isEmpty);

    // Extra chroma renders and swatches are added only when includeVariants is true.
    expect(core, isNot(contains(rgx.chromas[2].image)));
    expect(core, isNot(contains(rgx.chromas[2].swatch)));
    expect(withVariants, contains(rgx.chromas[2].image));
    expect(withVariants, contains(rgx.chromas[2].swatch));
    expect(withVariants.length, greaterThan(core.length));
  });

  test('download skips already-cached URLs, blocks on mobile data, and pauses if Wi-Fi drops mid-run', () async {
    final allUrls = coreAssetUrls(catalog).toList();
    final preCached = allUrls.take(3).toSet();
    var metered = true;
    final store = _FakeAssetStore(initial: preCached);

    final c = ProviderContainer(overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      catalogProvider.overrideWith(() => _StaticCatalog(catalog)),
      assetStoreProvider.overrideWithValue(store),
      networkMeteredProvider.overrideWithValue(() async => metered),
    ]);
    addTearDown(c.dispose);
    await c.read(catalogProvider.future);
    await c.read(dataSettingsProvider.future);

    // Manual download on mobile data pauses immediately with 0 downloads.
    await c.read(assetPackProvider.notifier).download();
    expect(c.read(assetPackProvider).status, AssetPackStatus.pausedOnCellular);
    expect(store.downloaded, isEmpty);

    // Auto download on mobile data stays quietly idle.
    c.read(assetPackProvider.notifier).reset();
    await c.read(assetPackProvider.notifier).download(auto: true);
    expect(c.read(assetPackProvider).status, AssetPackStatus.idle);
    expect(store.downloaded, isEmpty);

    // On Wi-Fi, downloads only the missing URLs (skips preCached).
    metered = false;
    await c.read(assetPackProvider.notifier).download();
    expect(c.read(assetPackProvider).status, AssetPackStatus.done);
    expect(c.read(assetPackProvider).cached, allUrls.length);
    expect(store.downloaded, hasLength(allUrls.length - preCached.length));
    expect(store.downloaded.toSet().intersection(preCached), isEmpty);

    // Running again when already cached downloads 0 files.
    await c.read(assetPackProvider.notifier).download();
    expect(store.downloaded, hasLength(allUrls.length - preCached.length));
  });

  test('download pauses automatically if connection becomes metered after meteredCheckInterval files', () async {
    // Build a synthetic catalog with >25 unique skin icons so the mid-run metered check triggers.
    final skins = <SkinId, Skin>{
      for (var i = 0; i < 40; i++)
        SkinId('s-$i'): Skin(
          id: SkinId('s-$i'),
          weapon: const WeaponId('w'),
          name: 'Skin $i',
          tier: null,
          kind: SkinKind.normal,
          icon: 'https://example.test/skin_$i.png',
          levels: const [],
          chromas: const [],
        ),
    };
    final bigCatalog = Catalog(
      manifestId: 'M1',
      clientVersion: '1',
      weapons: const {},
      skins: skins,
      levelToSkin: const {},
      chromaToSkin: const {},
      tiers: const [],
      bundles: const {},
      buddies: const {},
      cards: const {},
      sprays: const {},
      titles: const {},
      flex: const {},
      ranks: const {},
      acts: const {},
      levelBorders: const [],
      agents: const {},
      maps: const {},
    );

    var metered = false;
    var count = 0;
    final store = _FakeAssetStore(onDownload: (_) async {
      count++;
      if (count >= 25) metered = true;
    });

    final c = ProviderContainer(overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      catalogProvider.overrideWith(() => _StaticCatalog(bigCatalog)),
      assetStoreProvider.overrideWithValue(store),
      networkMeteredProvider.overrideWithValue(() async => metered),
    ]);
    addTearDown(c.dispose);
    await c.read(catalogProvider.future);
    await c.read(dataSettingsProvider.future);

    await c.read(assetPackProvider.notifier).download();
    final state = c.read(assetPackProvider);
    expect(state.status, AssetPackStatus.pausedOnCellular);
    expect(state.cached, lessThan(40));
    expect(state.cached, greaterThanOrEqualTo(25));
  });

  test('assetPackAutoSyncProvider runs on Wi-Fi only when opted in', () async {
    File('${dir.path}/data_settings.json').writeAsStringSync(jsonEncode({
      'offlinePackEnabled': true,
      'includeVariants': false,
      'warnVideoOnCellular': true,
    }));
    final store = _FakeAssetStore();
    final c = ProviderContainer(overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      catalogProvider.overrideWith(() => _StaticCatalog(catalog)),
      assetStoreProvider.overrideWithValue(store),
      networkMeteredProvider.overrideWithValue(() async => false),
    ]);
    addTearDown(c.dispose);
    c.listen(assetPackAutoSyncProvider, (_, _) {});
    await c.read(catalogProvider.future);
    await c.read(dataSettingsProvider.future);
    for (var i = 0; i < 50 && c.read(assetPackProvider).status != AssetPackStatus.done; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(c.read(assetPackProvider).status, AssetPackStatus.done);
    expect(store.downloaded, hasLength(coreAssetUrls(catalog).length));
  });

  test('download continues past individual URL errors and reports failed count', () async {
    final urls = coreAssetUrls(catalog).toList();
    final bad = urls.first;
    final store = _FakeAssetStore(failUrls: {bad});
    final c = ProviderContainer(overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      catalogProvider.overrideWith(() => _StaticCatalog(catalog)),
      assetStoreProvider.overrideWithValue(store),
      networkMeteredProvider.overrideWithValue(() async => false),
    ]);
    addTearDown(c.dispose);
    await c.read(catalogProvider.future);
    await c.read(dataSettingsProvider.future);

    await c.read(assetPackProvider.notifier).download();
    final state = c.read(assetPackProvider);
    expect(state.status, AssetPackStatus.error);
    expect(state.failed, 1);
    expect(state.cached, urls.length - 1);
  });

  test('formatBytes and directoryBytes report sizes accurately', () async {
    expect(formatBytes(512), '512 B');
    expect(formatBytes(2048), '2 KB');
    expect(formatBytes(5 * 1024 * 1024), '5.0 MB');

    final sub = Directory('${dir.path}/sub')..createSync();
    File('${dir.path}/a.bin').writeAsBytesSync(List.filled(100, 1));
    File('${sub.path}/b.bin').writeAsBytesSync(List.filled(250, 2));
    expect(await directoryBytes(dir), 350);
    expect(await directoryBytes(Directory('${dir.path}/missing')), 0);
  });
}
