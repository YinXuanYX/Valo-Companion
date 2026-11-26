import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/account_cache.dart';
import '../riot/cached_resource.dart';
import '../riot/client.dart';
import 'model.dart';

final loadoutProvider = AsyncNotifierProvider<LoadoutController, Loadout?>(LoadoutController.new);

/// The equipped loadout, kept until a refresh (pull to refresh on Loadout or Profile).
class LoadoutController extends CachedResource<Loadout> {
  @override
  String get cacheName => AccountCache.loadout.file;

  @override
  Future<Object?> fetchRaw(RiotClient client) => client.get('/personalization/v3/players/{puuid}/playerloadout');

  @override
  Loadout parse(Object? raw, DateTime fetchedAt) => parseLoadout(raw);

  @override
  DateTime? expiresAt(Loadout value, DateTime fetchedAt) => null;
}
