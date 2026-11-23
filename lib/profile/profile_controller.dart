import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/account_cache.dart';
import '../riot/cached_resource.dart';
import '../riot/client.dart';
import 'model.dart';

final profileProvider = AsyncNotifierProvider<ProfileController, PlayerProfile?>(ProfileController.new);

/// Account level and competitive history, cached for 15 minutes like the wallet and loadout.
class ProfileController extends CachedResource<PlayerProfile> {
  static const maxAge = Duration(minutes: 15);

  @override
  String get cacheName => AccountCache.profile.file;

  @override
  Future<Object?> fetchRaw(RiotClient client) async => {
        'xp': await client.get('/account-xp/v1/players/{puuid}'),
        'mmr': await client.get('/mmr/v1/players/{puuid}'),
      };

  @override
  PlayerProfile parse(Object? raw, DateTime fetchedAt) => parseProfile(raw);

  @override
  DateTime expiresAt(PlayerProfile value, DateTime fetchedAt) => fetchedAt.add(maxAge);
}
