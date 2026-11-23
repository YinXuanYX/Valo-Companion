import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/providers.dart';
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

/// The signed-in player's balances; null when signed out. P5 adds the 15-minute cache and pull-to-refresh.
final walletProvider = FutureProvider<Wallet?>((ref) async {
  if (ref.watch(authProvider) is! SignedIn) return null;
  return fetchWallet(ref.watch(riotClientProvider));
});
