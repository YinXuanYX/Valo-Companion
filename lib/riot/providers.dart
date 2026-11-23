import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/providers.dart';
import '../common/json_cache.dart';
import '../common/providers.dart';
import 'client.dart';
import 'wallet.dart';

final riotClientProvider = Provider<RiotClient>((ref) {
  final dio = ref.watch(dioProvider);
  String? version = ref.read(catalogProvider).value?.clientVersion;
  return RiotClient(
    dio: dio,
    tokens: ({required force}) {
      final auth = ref.read(authProvider.notifier);
      return force ? auth.forceRefresh() : auth.tokens();
    },
    account: () => switch (ref.read(authProvider)) {
      SignedIn(:final account) => account,
      _ => throw const SessionExpired(),
    },
    clientVersion: ({required refresh}) async {
      if (refresh || version == null) version = await _liveClientVersion(dio);
      return version!;
    },
  );
});

/// The live patch's client version. Riot rejects requests with a stale one after a patch.
Future<String> _liveClientVersion(Dio dio) async {
  final r = await dio.get<Map<String, dynamic>>('https://valorant-api.com/v1/version');
  return (r.data!['data'] as Map<String, dynamic>)['riotClientVersion'] as String;
}

final walletProvider = AsyncNotifierProvider<WalletController, Wallet?>(WalletController.new);

/// The signed-in player's balances, cached on disk for 15 minutes (PRD). Null when signed out.
class WalletController extends AsyncNotifier<Wallet?> {
  static const maxAge = Duration(minutes: 15);

  JsonCache get _cache => JsonCache(File('${ref.read(filesDirProvider)}/wallet.json'));

  @override
  Future<Wallet?> build() async {
    final session = ref.watch(authProvider);
    if (session is! SignedIn) return null;
    final cached = await _cache.read();
    if (cached != null &&
        cached.owner == session.account.puuid.value &&
        ref.read(clockProvider)().isBefore(cached.expiresAt)) {
      return parseWallet(cached.data);
    }
    return _fetch(session.account);
  }

  /// Bypasses the 15-minute cache (called by the shop's pull-to-refresh, which has its own cooldown).
  Future<void> refresh() async {
    final session = ref.read(authProvider);
    if (session is! SignedIn) return;
    state = await AsyncValue.guard(() => _fetch(session.account));
  }

  Future<Wallet> _fetch(Account account) async {
    final raw = await ref.read(riotClientProvider).get('/store/v1/wallet/{puuid}');
    final now = ref.read(clockProvider)();
    await _cache.write(CacheEntry(owner: account.puuid.value, fetchedAt: now, expiresAt: now.add(maxAge), data: raw));
    return parseWallet(raw);
  }
}
