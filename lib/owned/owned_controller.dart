import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/account_cache.dart';
import '../riot/cached_resource.dart';
import '../riot/client.dart';
import 'model.dart';

final ownedProvider = AsyncNotifierProvider<OwnedController, Owned?>(OwnedController.new);

/// Owned skin levels and variants, kept until a refresh (pull to refresh on Collection). Two read-only GETs,
/// sent together.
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
