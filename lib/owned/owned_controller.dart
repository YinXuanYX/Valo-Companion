import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/account_cache.dart';
import '../riot/cached_resource.dart';
import '../riot/client.dart';
import 'model.dart';

final ownedProvider = AsyncNotifierProvider<OwnedController, Owned?>(OwnedController.new);

final ownedAccessoriesProvider =
    AsyncNotifierProvider<OwnedAccessoriesController, OwnedAccessories?>(OwnedAccessoriesController.new);

/// Owned skin levels and variants, kept until a refresh (pull to refresh on Collection or Catalog). Two
/// read-only GETs, sent together.
class OwnedController extends CachedResource<Owned> {
  @override
  String get cacheName => AccountCache.owned.file;

  @override
  Future<Object?> fetchRaw(RiotClient client) async {
    final (levels, chromas) = await (
      client.get('/store/v1/entitlements/{puuid}/$skinLevelType'),
      client.get('/store/v1/entitlements/{puuid}/$chromaType'),
    ).wait;
    return {'levels': levels, 'chromas': chromas};
  }

  @override
  Owned parse(Object? raw, DateTime fetchedAt) => parseOwned(raw);

  @override
  DateTime? expiresAt(Owned value, DateTime fetchedAt) => null;
}

/// Owned player cards, sprays and flex, kept until a refresh (pull to refresh on Catalog). Three read-only GETs,
/// sent together, and only once the Catalog shows one of those kinds.
class OwnedAccessoriesController extends CachedResource<OwnedAccessories> {
  @override
  String get cacheName => AccountCache.ownedAccessories.file;

  @override
  Future<Object?> fetchRaw(RiotClient client) async {
    final kinds = accessoryTypes.entries.toList();
    final bodies = await Future.wait([
      for (final e in kinds) client.get('/store/v1/entitlements/{puuid}/${e.value.typeId}'),
    ]);
    return {for (final (i, e) in kinds.indexed) e.key.name: bodies[i]};
  }

  @override
  OwnedAccessories parse(Object? raw, DateTime fetchedAt) => parseOwnedAccessories(raw);

  @override
  DateTime? expiresAt(OwnedAccessories value, DateTime fetchedAt) => null;
}
