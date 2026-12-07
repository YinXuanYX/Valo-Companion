import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/account_cache.dart';
import '../common/diag_log.dart';
import '../riot/cached_resource.dart';
import '../riot/client.dart';
import 'model.dart';

/// Counts storefront requests this app session (shown in DIAG builds to prove the cache works).
final storefrontRequests = <DateTime>[];

final shopProvider = AsyncNotifierProvider<ShopController, Shop?>(ShopController.new);

/// The daily shop, cached until Riot's own reset countdown ends.
class ShopController extends CachedResource<Shop> {
  @override
  String get cacheName => AccountCache.storefront.file;

  @override
  Future<Object?> fetchRaw(RiotClient client) async {
    if (diagLogEnabled) storefrontRequests.add(DateTime.now());
    return client.postRead('/store/v3/storefront/{puuid}');
  }

  @override
  Shop parse(Object? raw, DateTime fetchedAt) => parseShop(raw, fetchedAt: fetchedAt);

  @override
  DateTime? expiresAt(Shop value, DateTime fetchedAt) => value.expiresAt;
}
