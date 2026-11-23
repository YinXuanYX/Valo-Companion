import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../common/json_cache.dart';
import '../common/providers.dart';
import '../riot/providers.dart';
import 'model.dart';

final shopCacheProvider = Provider<JsonCache>((ref) => JsonCache(File('${ref.watch(filesDirProvider)}/storefront.json')));

/// Counts storefront requests this app session (shown in DIAG builds to prove the cache works).
final storefrontRequests = <DateTime>[];

final shopProvider = AsyncNotifierProvider<ShopController, Shop?>(ShopController.new);

/// The daily shop: served from disk until Riot's reset, so reopening the app costs zero Riot requests.
/// Null when signed out.
class ShopController extends AsyncNotifier<Shop?> {
  /// PRD: manual refresh at most once per 30 s.
  static const cooldown = Duration(seconds: 30);

  @override
  Future<Shop?> build() async {
    final session = ref.watch(authProvider);
    if (session is! SignedIn) return null;
    final cached = await ref.read(shopCacheProvider).read();
    if (cached != null &&
        cached.owner == session.account.puuid.value &&
        ref.read(clockProvider)().isBefore(cached.expiresAt)) {
      return parseShop(cached.data, fetchedAt: cached.fetchedAt);
    }
    return _fetch();
  }

  /// Pull-to-refresh. Returns how long to wait instead when the last fetch was under [cooldown] ago.
  /// If a shop is already showing, a failed fetch throws and leaves it on screen.
  Future<Duration?> refresh() async {
    final current = state.value;
    if (current != null) {
      final since = ref.read(clockProvider)().difference(current.fetchedAt);
      if (since < cooldown) return cooldown - since;
      state = AsyncData(await _fetch());
    } else {
      state = const AsyncLoading();
      state = await AsyncValue.guard(_fetch);
    }
    return null;
  }

  Future<Shop> _fetch() async {
    final owner = switch (ref.read(authProvider)) {
      SignedIn(:final account) => account.puuid.value,
      _ => throw const SessionExpired(),
    };
    final raw = await ref.read(riotClientProvider).postRead('/store/v3/storefront/{puuid}');
    final now = ref.read(clockProvider)();
    storefrontRequests.add(now);
    final shop = parseShop(raw, fetchedAt: now);
    await ref
        .read(shopCacheProvider)
        .write(CacheEntry(owner: owner, fetchedAt: now, expiresAt: shop.dailyExpiresAt, data: raw));
    return shop;
  }
}
