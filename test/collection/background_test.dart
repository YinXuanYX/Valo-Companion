import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/collection/alerts.dart';
import 'package:valo_companion/collection/background.dart';
import 'package:valo_companion/collection/history.dart';
import 'package:valo_companion/collection/wishlist.dart';
import 'package:valo_companion/common/account_cache.dart';
import 'package:valo_companion/common/json_cache.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/shop/widget_snapshot.dart';

import '../catalog/parse_test.dart' show fixtureData, parse, named;
import '../support/fake_http.dart';
import '../support/temp_dir.dart';

class _FixtureCatalog extends CatalogNotifier {
  _FixtureCatalog(this.catalog);
  final Catalog catalog;
  @override
  Future<Catalog> build() async => catalog;
}

void main() {
  final catalog = parse(fixtureData());
  final odin = named(catalog, 'Altitude Odin'); // in the fixture storefront's daily offers
  final storefront = File('test/fixtures/riot/storefront.json').readAsStringSync();
  const storefrontPath = '/store/v3/storefront/puuid-1';

  late Directory dir;
  late FakeHttp http;
  late DateTime now;
  late List<ReauthOutcome> reauths;
  late List<(int, String, String)> notifications;
  late int redraws;
  late Future<void> Function() onRedraw;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('background_test');
    now = DateTime.utc(2026, 11, 24, 0, 10);
    reauths = [];
    notifications = [];
    redraws = 0;
    onRedraw = () async => redraws++;
    http = FakeHttp({
      '/api/token/v1': (200, jsonEncode({'entitlements_token': 'ENT'})),
      storefrontPath: (200, storefront),
    });
    File('${dir.path}/account.json').writeAsStringSync(
        jsonEncode(const Account(puuid: Puuid('puuid-1'), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));
  });
  tearDown(() {
    FakeHttp.closeAll();
    deleteTempDir(dir);
  });

  ProviderContainer container() {
    final c = ProviderContainer(retry: noRetry, overrides: [
      ...deviceOverrides(dir.path, http.dio()),
      catalogProvider.overrideWith(() => _FixtureCatalog(catalog)),
      reauthProvider.overrideWithValue(() async =>
          reauths.isEmpty ? const Reauthed(RiotTokens(accessToken: 'A', idToken: 'I', expiresIn: Duration(hours: 1))) : reauths.removeAt(0)),
      clockProvider.overrideWithValue(() => now),
      shopWidgetRedrawProvider.overrideWithValue(() => onRedraw()),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Future<CheckResult> check({bool ignoreCache = false}) => runShopCheck(
        container: container(),
        notify: (id, title, body) async => notifications.add((id, title, body)),
        now: now,
        ignoreCache: ignoreCache,
      );

  Future<void> setUpAlerts({bool enabled = true, bool notify = true}) async {
    final c = container();
    await c.read(alertsProvider.notifier).recordCheck(at: now, result: 'setup');
    if (enabled) await c.read(alertsProvider.notifier).setEnabled(true);
    if (!notify) await c.read(alertsProvider.notifier).setNotify(false);
    await c.read(wishlistProvider.notifier).toggle(odin.id);
  }

  Future<void> cacheShop({required DateTime expiresAt}) => JsonCache(File('${dir.path}/${AccountCache.storefront.file}'))
      .write(CacheEntry(owner: 'puuid-1', fetchedAt: expiresAt.subtract(const Duration(hours: 20)), expiresAt: expiresAt, data: jsonDecode(storefront)));

  int storefrontCalls() => http.requests.where((p) => p == storefrontPath).length;
  Map<String, dynamic> readWidgetJson() =>
      jsonDecode(File('${dir.path}/widget_shop.json').readAsStringSync()) as Map<String, dynamic>;

  test('background check off: nothing is sent, shown or saved, and no next run', () async {
    await setUpAlerts(enabled: false);
    final r = await check();
    expect(r.outcome, isA<Skipped>().having((s) => s.reason, 'reason', 'background check off'));
    expect(describeCheck(r.outcome), 'background check off');
    expect(r.nextRun, isNull);
    expect(http.requests, isEmpty);
    expect(notifications, isEmpty);
    expect(redraws, 0);
    expect(File('${dir.path}/widget_shop.json').existsSync(), isFalse);
    expect((await container().read(alertsProvider.future)).lastResult, 'setup');
  });

  test("the app already loaded today's shop: zero Riot requests and no notification", () async {
    await setUpAlerts();
    final reset = now.add(const Duration(hours: 23, minutes: 50));
    await cacheShop(expiresAt: reset);
    final r = await check();
    expect(r.outcome, isA<Skipped>());
    expect(r.nextRun, reset.add(const Duration(minutes: 10)));
    expect(storefrontCalls(), 0);
    expect(http.requests.where((p) => p.startsWith('/store/') || p.startsWith('/api/')), isEmpty);
    expect(notifications, isEmpty);
    expect(redraws, 1);
    final widget = readWidgetJson();
    expect(widget['status'], 'ok');
    expect(widget['wishlistHit'], isTrue);
    expect(widget['skins'], hasLength(4));
  });

  test('a DIAG forced run fetches past a fresh cache, once', () async {
    await setUpAlerts();
    await cacheShop(expiresAt: now.add(const Duration(hours: 3))); // loaded 17 h ago
    final r = await check(ignoreCache: true);
    expect(r.outcome, isA<Checked>());
    expect(storefrontCalls(), 1);
  });

  test('a new rotation: one storefront request, one notification, recorded; never announced twice', () async {
    await setUpAlerts();
    await cacheShop(expiresAt: now.subtract(const Duration(minutes: 10))); // yesterday's shop
    http.routes[Uri.parse(odin.icon!).path] = (200, 'odin-png');

    final r = await check();
    expect(r.outcome, isA<Checked>());
    expect(storefrontCalls(), 1);
    expect(notifications, [(hitsNotification, 'Altitude Odin is in your shop today', '1,275 VP · Daily shop')]);
    expect(r.nextRun, now.add(const Duration(seconds: 55838, minutes: 10))); // Riot's countdown, then 10 min
    expect((await container().read(shopHistoryProvider.future))!.daily, hasLength(1));
    final alerts = await container().read(alertsProvider.future);
    expect((alerts.lastCheckAt, alerts.lastResult), (now, 'Altitude Odin in your shop'));
    final widget = readWidgetJson();
    expect(widget['status'], 'ok');
    expect(widget['skins'], hasLength(4));
    expect(widget['wishlistHit'], isTrue);
    expect(File('${dir.path}/widget_thumbs/${odin.id.value}.png').readAsStringSync(), 'odin-png');
    expect(redraws, 1);

    // Again in the same rotation: the cache it wrote is fresh, so nothing is sent.
    await check();
    expect(storefrontCalls(), 1);
    // Even with the cache gone, a hit already announced is not announced again.
    File('${dir.path}/${AccountCache.storefront.file}').deleteSync();
    await check();
    expect(storefrontCalls(), 2);
    expect(notifications, hasLength(1));
  });

  test('Riot wants a sign-in: one session notification and no next run', () async {
    await setUpAlerts();
    reauths.add(const LoginRequired());
    final r = await check();
    expect(r.outcome, isA<SessionEnded>());
    expect(r.nextRun, isNull);
    expect(storefrontCalls(), 0);
    expect(notifications.single.$1, sessionNotification);
    expect(notifications.single.$2, 'Riot session expired');
    final widget = readWidgetJson();
    expect(widget['status'], 'sessionExpired');
    expect(widget['skins'], isEmpty);
    expect(redraws, 1);
  });

  test('enabled with notify off: fetches once, updates widget_shop.json, sends no notification, records no announced keys',
      () async {
    await setUpAlerts(enabled: true, notify: false);
    await cacheShop(expiresAt: now.subtract(const Duration(minutes: 10)));
    http.routes[Uri.parse(odin.icon!).path] = (200, 'odin-png');

    final r = await check();
    expect(r.outcome, isA<Checked>().having((c) => c.hits.map((h) => h.skin.id), 'hits', [odin.id]));
    expect(storefrontCalls(), 1);
    expect(notifications, isEmpty);
    expect(r.nextRun, now.add(const Duration(seconds: 55838, minutes: 10)));

    final alerts = await container().read(alertsProvider.future);
    expect((alerts.lastCheckAt, alerts.lastResult), (now, 'Altitude Odin in your shop'));
    expect(alerts.notified, isEmpty);

    final widget = readWidgetJson();
    expect(widget['status'], 'ok');
    expect(widget['wishlistHit'], isTrue);
    expect(widget['skins'], hasLength(4));
    expect(File('${dir.path}/widget_thumbs/${odin.id.value}.png').readAsStringSync(), 'odin-png');
    expect(redraws, 1);

    // Turning notifications on later and removing the cache notifies once, because nothing was recorded earlier.
    await container().read(alertsProvider.notifier).setNotify(true);
    File('${dir.path}/${AccountCache.storefront.file}').deleteSync();
    await check();
    expect(storefrontCalls(), 2);
    expect(notifications, [(hitsNotification, 'Altitude Odin is in your shop today', '1,275 VP · Daily shop')]);
    expect((await container().read(alertsProvider.future)).notified, hasLength(1));
  });

  test('Riot wants a sign-in with notify off: writes sessionExpired snapshot, sends no notification, no next run', () async {
    await setUpAlerts(enabled: true, notify: false);
    reauths.add(const LoginRequired());

    final r = await check();
    expect(r.outcome, isA<SessionEnded>());
    expect(r.nextRun, isNull);
    expect(storefrontCalls(), 0);
    expect(notifications, isEmpty);
    expect((await container().read(alertsProvider.future)).lastResult, 'Riot session expired');
    final widget = readWidgetJson();
    expect(widget['status'], 'sessionExpired');
    expect(widget['skins'], isEmpty);
    expect(redraws, 1);
  });

  test('a widget redraw failure never changes the check outcome or nextRun', () async {
    await setUpAlerts();
    onRedraw = () async => throw PlatformException(code: 'widget-fail');
    final r = await check();
    expect(r.outcome, isA<Checked>());
    expect(r.nextRun, now.add(const Duration(seconds: 55838, minutes: 10)));
    expect(readWidgetJson()['status'], 'ok');
  });

  test('a 429 is not retried; the next try is after the next reset', () async {
    await setUpAlerts();
    final lastReset = now.subtract(const Duration(minutes: 10));
    await cacheShop(expiresAt: lastReset);
    http.routes[storefrontPath] = (429, '{}');
    final r = await check();
    expect(r.outcome, isA<Failed>());
    expect(storefrontCalls(), 1);
    expect(notifications, isEmpty);
    expect(r.nextRun, lastReset.add(const Duration(days: 1, minutes: 10)));
    expect((await container().read(alertsProvider.future)).lastResult, 'Riot was limiting requests');
  });

  test('a failure with no known reset tries again in a day', () async {
    await setUpAlerts();
    http.routes[storefrontPath] = (500, 'down');
    final r = await check();
    expect(r.nextRun, now.add(const Duration(days: 1)));
  });

  test('signed out: nothing is sent and no next run', () async {
    await setUpAlerts();
    File('${dir.path}/account.json').deleteSync();
    final r = await check();
    expect(r.outcome, isA<Skipped>());
    expect(r.nextRun, isNull);
    expect(http.requests, isEmpty);
  });

  test('several hits share one notification, one line each', () {
    final rgx = named(catalog, 'RGX 11z Pro Vandal');
    final n = hitNotification([
      WishlistHit(skin: odin, store: StoreKind.daily, vp: 1275, key: 'a'),
      WishlistHit(skin: rgx, store: StoreKind.nightMarket, vp: 1305, key: 'b'),
    ]);
    expect(n.title, '2 wishlist skins are in your shop');
    expect(n.body, 'Altitude Odin · 1,275 VP · Daily shop\nRGX 11z Pro Vandal · 1,305 VP · Night Market');
  });
}
