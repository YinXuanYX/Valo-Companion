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
    final [levels, chromas] = await Future.wait([
      client.get('/store/v1/entitlements/{puuid}/$skinLevelType'),
      client.get('/store/v1/entitlements/{puuid}/$chromaType'),
    ]);
    return {'levels': levels, 'chromas': chromas};
  }

  @override
  Owned parse(Object? raw, DateTime fetchedAt) => parseOwned(raw);

  @override
  DateTime? expiresAt(Owned value, DateTime fetchedAt) => null;
}

/// Owned player cards, sprays, flex, buddies and titles, kept until a refresh (pull to refresh on Catalog or Shop).
/// Five read-only GETs, sent together, and only once the Catalog shows one of those kinds or a shop bundle holds
/// one.
class OwnedAccessoriesController extends CachedResource<OwnedAccessories> {
  @override
  String get cacheName => AccountCache.ownedAccessories.file;

  @override
  Future<Object?> fetchRaw(RiotClient client) async {
    final bodies = await Future.wait([
      for (final kind in accessoryItemKinds) client.get('/store/v1/entitlements/{puuid}/${kind.typeId}'),
    ]);
    return {for (final (i, kind) in accessoryItemKinds.indexed) kind.name: bodies[i]};
  }

  @override
  OwnedAccessories parse(Object? raw, DateTime fetchedAt) => parseOwnedAccessories(raw);

  @override
  DateTime? expiresAt(OwnedAccessories value, DateTime fetchedAt) => null;
}
