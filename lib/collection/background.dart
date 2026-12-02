import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import '../app/ui.dart' show grouped;
import '../auth/auth_controller.dart';
import '../auth/http_reauth.dart';
import '../auth/model.dart';
import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../catalog/store.dart';
import '../common/account_cache.dart';
import '../common/json_cache.dart';
import '../common/providers.dart';
import '../riot/errors.dart';
import '../shop/shop_controller.dart';
import '../shop/widget_snapshot.dart';
import 'alerts.dart';
import 'history.dart';
import 'wishlist.dart';

/// The app's HTTP client, shared by the app and the background check.
Dio newDio() => Dio(BaseOptions(connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 20)));

/// What the app and the background check both run on: the files dir, the HTTP client, the saved catalog and
/// account. Each adds its own way to reauth.
List<Override> deviceOverrides(String files, Dio dio) => [
      filesDirProvider.overrideWithValue(files),
      dioProvider.overrideWithValue(dio),
      catalogStoreProvider.overrideWithValue(CatalogStore(Directory('$files/catalog'), dio)),
      accountFileProvider.overrideWithValue(File('$files/account.json')),
    ];

sealed class CheckOutcome {
  const CheckOutcome();
}

final class Skipped extends CheckOutcome {
  const Skipped(this.reason);
  final String reason;
}

/// The shop was fetched. [hits] are every starred skin in it, announced before or not.
final class Checked extends CheckOutcome {
  const Checked(this.hits);
  final List<WishlistHit> hits;
}

/// Riot wants an interactive sign-in. Checks stop until the app books the next one.
final class SessionEnded extends CheckOutcome {
  const SessionEnded();
}

final class Failed extends CheckOutcome {
  const Failed(this.error);
  final Object error;
}

typedef CheckResult = ({CheckOutcome outcome, DateTime? nextRun});
typedef Notify = Future<void> Function(int id, String title, String body);

const hitsNotification = 1, sessionNotification = 2;

/// One daily background check: fetch the shop once, record it, and announce new wishlist hits.
///
/// It never sends a Riot request when the app already loaded this rotation's shop, and never retries: a failure
/// waits for the next rotation. [CheckResult.nextRun] is null when checks should stop. [ignoreCache] (DIAG
/// test runs only) fetches even when the app already loaded this rotation's shop.
Future<CheckResult> runShopCheck({
  required ProviderContainer container,
  required Notify notify,
  required DateTime now,
  bool ignoreCache = false,
  Future<void> Function()? redraw,
}) async {
  final alerts = await container.read(alertsProvider.future);
  final session = container.read(authProvider);
  if (!alerts.enabled) return (outcome: const Skipped('alerts off'), nextRun: null);
  if (session is! SignedIn) return (outcome: const Skipped('signed out'), nextRun: null);

  final cached = await JsonCache(File('${container.read(filesDirProvider)}/${AccountCache.storefront.file}')).read();
  final lastReset = cached?.owner == session.account.puuid.value ? cached!.expiresAt : null;
  final (result, announced) = !ignoreCache && lastReset != null && now.isBefore(lastReset)
      // The app loaded today's shop, and its banner showed any hits.
      ? ((outcome: const Skipped('shop already loaded'), nextRun: nextCheckAfter(lastReset)), const <String>[])
      : await _fetchAndAnnounce(container, alerts, notify, lastReset, now, refetch: ignoreCache);
  await container.read(alertsProvider.notifier).recordCheck(at: now, result: describeCheck(result.outcome), announced: announced);
  await _writeWidgetFromCheck(container, result.outcome, redraw);
  return result;
}

Future<void> _writeWidgetFromCheck(
  ProviderContainer container,
  CheckOutcome outcome,
  Future<void> Function()? redraw,
) async {
  try {
    final WidgetSnapshot snapshot;
    switch (outcome) {
      case Checked():
        final shop = container.read(shopProvider).value;
        if (shop == null) return;
        snapshot = widgetSnapshot(
          session: container.read(authProvider),
          shop: shop,
          wishlist: container.read(wishlistProvider).value ?? const {},
          catalog: container.read(catalogProvider).value,
        );
      case SessionEnded():
        snapshot = const WidgetSnapshot(status: WidgetStatus.sessionExpired);
      case Skipped(reason: 'shop already loaded'):
        final shop = await container.read(shopProvider.future);
        if (shop == null) return;
        Catalog? catalog;
        try {
          catalog = await container.read(catalogProvider.future);
        } on Object {
          catalog = null;
        }
        Set<SkinId> wishlist;
        try {
          wishlist = await container.read(wishlistProvider.future);
        } on Object {
          wishlist = const {};
        }
        snapshot = widgetSnapshot(
          session: container.read(authProvider),
          shop: shop,
          wishlist: wishlist,
          catalog: catalog,
        );
      case Skipped() || Failed():
        return;
    }
    await writeShopWidget(
      filesDir: container.read(filesDirProvider),
      snapshot: snapshot,
      dio: container.read(dioProvider),
      redraw: redraw ?? container.read(shopWidgetRedrawProvider),
    );
  } on Object {
    // A widget failure never changes the check's outcome or its next run.
  }
}

Future<(CheckResult, List<String>)> _fetchAndAnnounce(
    ProviderContainer container, AlertsState alerts, Notify notify, DateTime? lastReset, DateTime now,
    {required bool refetch}) async {
  try {
    final catalog = await container.read(catalogProvider.future);
    final wishlist = await container.read(wishlistProvider.future);
    // Listened to, so the rebuild after a reauth ends the session runs and settles the future (with null).
    final sub = container.listen(shopProvider, (_, _) {});
    final shop = await container.read(shopProvider.future).then((cached) async {
      if (refetch && cached != null) await container.read(shopProvider.notifier).refresh();
      return container.read(shopProvider).value;
    }).whenComplete(sub.close) ?? (throw const SessionExpired());
    await container.read(shopHistoryProvider.notifier).record(shop);
    final hits = wishlistHits(shop, wishlist, catalog);
    final fresh = [for (final h in hits) if (!alerts.notified.contains(h.key)) h];
    if (fresh.isNotEmpty) {
      final n = hitNotification(fresh);
      await notify(hitsNotification, n.title, n.body);
    }
    return ((outcome: Checked(hits), nextRun: nextCheckAfter(shop.dailyExpiresAt)), [for (final h in fresh) h.key]);
  } on SessionExpired {
    await notify(sessionNotification, 'Riot session expired', 'Open Valo Companion and sign in to keep shop alerts on.');
    return ((outcome: const SessionEnded(), nextRun: null), const <String>[]);
  } on Object catch (e) {
    return ((outcome: Failed(e), nextRun: _afterNextReset(lastReset, now)), const <String>[]);
  }
}

/// After a failure, skip to the next rotation: the last known reset plus whole days, or a day from now.
DateTime _afterNextReset(DateTime? lastReset, DateTime now) {
  if (lastReset == null) return now.add(ShopHistory.dailyLength);
  var reset = lastReset;
  while (!reset.isAfter(now)) {
    reset = reset.add(ShopHistory.dailyLength);
  }
  return nextCheckAfter(reset);
}

/// "Prime Vandal is in your shop today", or "2 wishlist skins are in your shop" with one line per skin.
({String title, String body}) hitNotification(List<WishlistHit> hits) {
  String where(WishlistHit h) => h.store == StoreKind.daily ? 'Daily shop' : 'Night Market';
  if (hits.length == 1) {
    final h = hits.single;
    final place = h.store == StoreKind.daily ? 'your shop today' : 'your Night Market';
    return (title: '${h.skin.name} is in $place', body: '${grouped(h.vp)} VP · ${where(h)}');
  }
  return (
    title: '${hits.length} wishlist skins are in your shop',
    body: [for (final h in hits) '${h.skin.name} · ${grouped(h.vp)} VP · ${where(h)}'].join('\n'),
  );
}

/// The status line the Collection tab shows after "Last check 08:06 · ".
String describeCheck(CheckOutcome o) => switch (o) {
      Checked(hits: []) => 'no wishlist skins',
      Checked(hits: [final h]) => '${h.skin.name} in your shop',
      Checked(:final hits) => '${hits.length} wishlist skins in your shop',
      Skipped(:final reason) => reason,
      SessionEnded() => 'Riot session expired',
      Failed(error: RiotRateLimited()) => 'Riot was limiting requests',
      Failed(error: RiotNetworkError() || ReauthUnavailable()) => "couldn't reach Riot",
      Failed() => "couldn't check the shop",
    };

const _channel = MethodChannel('valo/background');
const _authOrigin = 'https://auth.riotgames.com';

/// The saved catalog with no patch check, so the background sends no request it doesn't need.
class _SavedCatalog extends CatalogNotifier {
  @override
  Future<Catalog> build() async => await ref.watch(catalogStoreProvider).load() ?? (throw StateError('no saved catalog'));
}

/// Android's ShopCheckJob starts a headless engine here. Ends by calling `done` with the next run, if any.
@pragma('vm:entry-point')
Future<void> backgroundCheck() async {
  WidgetsFlutterBinding.ensureInitialized();
  DateTime? next;
  try {
    final files = (await _channel.invokeMethod<String>('filesDir'))!;
    final userAgent = (await _channel.invokeMethod<String>('userAgent'))!;
    final force = await _channel.invokeMethod<bool>('force') ?? false;
    final dio = newDio();
    final container = ProviderContainer(retry: noRetry, overrides: [
      ...deviceOverrides(files, dio),
      catalogProvider.overrideWith(_SavedCatalog.new),
      shopWidgetRedrawProvider.overrideWithValue(() => _channel.invokeMethod('updateShopWidget')),
      reauthProvider.overrideWithValue(() async => httpReauth(
            dio,
            cookies: await _channel.invokeMethod<String>('cookies', _authOrigin),
            userAgent: userAgent,
            saveCookies: (c) => _channel.invokeMethod('saveCookies', {'url': _authOrigin, 'cookies': c}),
          )),
    ]);
    try {
      next = (await runShopCheck(
        container: container,
        notify: (id, title, body) => _channel.invokeMethod('notify', {'id': id, 'title': title, 'body': body}),
        now: DateTime.now(),
        ignoreCache: force,
        redraw: () => _channel.invokeMethod('updateShopWidget'),
      ))
          .nextRun;
    } finally {
      container.dispose();
    }
  } finally {
    await _channel.invokeMethod('done', next?.millisecondsSinceEpoch);
  }
}
