import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/catalog/store.dart';
import 'package:valo_companion/collection/history.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/shop/model.dart';
import 'package:valo_companion/shop/shop_controller.dart';

import '../catalog/parse_test.dart' show fixtureData, parse, named;
import '../support/fake_http.dart';
import '../support/temp_dir.dart';

/// A shop whose daily rotation ends at [end] (plus a few seconds of countdown drift).
Shop shopOf(List<Skin> daily, DateTime end, {List<Skin>? night, DateTime? nightEnd, Duration drift = Duration.zero}) =>
    Shop(
      daily: [for (final s in daily) DailyOffer(offerId: s.levels.first.id, vp: 1775)],
      dailyExpiresAt: end.add(drift),
      bundles: const [],
      nightMarket: night == null
          ? null
          : NightMarket(
              offers: [
                for (final s in night) NightMarketOffer(offerId: s.levels.first.id, basePrice: 1775, price: 1065, seen: false),
              ],
              expiresAt: nightEnd!,
            ),
      accessories: null,
      fetchedAt: end.subtract(const Duration(hours: 5)),
    );

void main() {
  final catalog = parse(fixtureData());
  final odin = named(catalog, 'Altitude Odin'), rgx = named(catalog, 'RGX 11z Pro Vandal');
  final blade = named(catalog, 'RGX 11z Pro Blade'), aristocrat = named(catalog, 'Aristocrat Vandal');
  final nov24 = DateTime.utc(2026, 11, 24), nov25 = DateTime.utc(2026, 11, 25);

  test('two fetches of one rotation record it once, even when their countdowns differ by seconds', () {
    final once = const ShopHistory().record(shopOf([odin, rgx], nov25, drift: const Duration(seconds: -7)));
    final twice = once.record(shopOf([odin, rgx], nov25, drift: const Duration(seconds: 12)));
    expect(twice.daily, hasLength(1));
    expect(identical(once, twice), isTrue);
  });

  test('sightings count daily and Night Market appearances per skin, with the last day on offer', () {
    final h = const ShopHistory()
        .record(shopOf([odin, rgx], nov24))
        .record(shopOf([odin, blade], nov25, night: [odin, aristocrat], nightEnd: DateTime.utc(2026, 12, 3)));
    final seen = h.sightings(catalog);
    expect((seen[odin.id]!.daily, seen[odin.id]!.night), (2, 1));
    expect(seen[odin.id]!.total, 3);
    expect(seen[odin.id]!.last, DateTime.utc(2026, 12, 3)); // the Night Market's end
    expect((seen[rgx.id]!.daily, seen[rgx.id]!.last), (1, DateTime.utc(2026, 11, 23))); // that rotation's start
    expect(seen[aristocrat.id]!.night, 1);
    expect(seen.containsKey(named(catalog, 'Immortalized Vandal').id), isFalse);
  });

  test('tracking starts with the first daily rotation; newest rotation first', () {
    expect(const ShopHistory().since, isNull);
    final h = const ShopHistory().record(shopOf([odin], nov25)).record(shopOf([rgx], nov24));
    expect(h.since, DateTime.utc(2026, 11, 23));
    expect(h.dailyNewestFirst.map((r) => r.end), [nov25, nov24]);
  });

  test('survives a JSON round trip; damaged entries are dropped', () {
    final h = const ShopHistory().record(shopOf([odin], nov25, night: [rgx], nightEnd: DateTime.utc(2026, 12, 3)));
    final back = ShopHistory.fromJson(jsonDecode(jsonEncode(h.toJson())));
    expect(back.daily, {nov25: [odin.levels.first.id]});
    expect(back.night, {DateTime.utc(2026, 12, 3): [rgx.levels.first.id]});
    expect(ShopHistory.fromJson({'daily': {'not a date': ['x'], nov25.toIso8601String(): 'not a list'}}).daily, isEmpty);
    expect(ShopHistory.fromJson(null).daily, isEmpty);
  });

  group('ShopHistoryController', () {
    late Directory dir;
    late FakeHttp http;
    late String puuid;
    final storefront = File('test/fixtures/riot/storefront.json').readAsStringSync();

    setUp(() {
      dir = Directory.systemTemp.createTempSync('history_test');
      puuid = 'puuid-1';
      http = FakeHttp({
        ...valapiRoutes(),
        '/api/token/v1': (200, jsonEncode({'entitlements_token': 'ENT'})),
        '/store/v3/storefront/puuid-1': (200, storefront),
        '/store/v3/storefront/puuid-2': (200, storefront),
      });
    });
    tearDown(() {
      FakeHttp.closeAll();
      deleteTempDir(dir);
    });

    ProviderContainer app() {
      final account = File('${dir.path}/account.json')
        ..writeAsStringSync(jsonEncode(Account(puuid: Puuid(puuid), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));
      final c = ProviderContainer(overrides: [
        filesDirProvider.overrideWithValue(dir.path),
        dioProvider.overrideWithValue(http.dio()),
        catalogStoreProvider.overrideWithValue(CatalogStore(Directory('${dir.path}/catalog'), http.dio())),
        accountFileProvider.overrideWithValue(account),
        reauthProvider.overrideWithValue(
            () async => const Reauthed(RiotTokens(accessToken: 'A', idToken: 'I', expiresIn: Duration(hours: 1)))),
        clearCookiesProvider.overrideWithValue(() async {}),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    /// Waits for the shop to load and its rotation to be recorded.
    Future<ShopHistory?> settled(ProviderContainer c) async {
      await c.read(shopHistoryProvider.future);
      await c.read(shopProvider.future);
      for (var i = 0; i < 100 && c.read(shopHistoryProvider).value!.daily.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return c.read(shopHistoryProvider).value;
    }

    test('the loaded shop is recorded once, from Riot and again from the cache', () async {
      expect((await settled(app()))!.daily.values.single, hasLength(4));
      final relaunched = await settled(app()); // served from storefront.json this time
      expect(relaunched!.daily, hasLength(1));
      expect(http.requests.where((p) => p.startsWith('/store/v3/storefront/')), hasLength(1));
    });

    test('history is per account and survives sign-out', () async {
      await settled(app());
      puuid = 'puuid-2';
      expect((await app().read(shopHistoryProvider.future))!.daily, isEmpty);

      puuid = 'puuid-1';
      final c = app();
      await c.read(authProvider.notifier).signOut();
      expect(await c.read(shopHistoryProvider.future), isNull); // nothing to show while signed out
      expect((await settled(app()))!.daily, hasLength(1));
    });
  });
}
