import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/account_cache.dart';
import 'cached_resource.dart';
import 'client.dart';

const vpCurrency = '85ad13f7-3d1b-5128-9eb2-7cd8ee0b5741';
const rpCurrency = 'e59aa87c-4cbf-517a-5983-6e81511be9b7';
const kingdomCreditsCurrency = '85ca954a-41f2-ce94-9b45-8ca3dd39a00d';

final class Wallet {
  const Wallet({required this.vp, required this.rp, required this.kingdomCredits});
  final int vp, rp, kingdomCredits;
}

/// `Balances` may omit currencies the account has never held, so a missing key means 0.
Wallet parseWallet(Object? json) {
  final balances = (json as Map?)?['Balances'] as Map? ?? const {};
  int of(String id) => (balances[id] as num?)?.toInt() ?? 0;
  return Wallet(vp: of(vpCurrency), rp: of(rpCurrency), kingdomCredits: of(kingdomCreditsCurrency));
}

Future<Wallet> fetchWallet(RiotClient client) async => parseWallet(await client.get('/store/v1/wallet/{puuid}'));

final walletProvider = AsyncNotifierProvider<WalletController, Wallet?>(WalletController.new);

/// The signed-in player's balances, cached for 15 minutes (PRD).
class WalletController extends CachedResource<Wallet> {
  static const maxAge = Duration(minutes: 15);

  @override
  String get cacheName => AccountCache.wallet.file;

  @override
  Future<Object?> fetchRaw(RiotClient client) => client.get('/store/v1/wallet/{puuid}');

  @override
  Wallet parse(Object? raw, DateTime fetchedAt) => parseWallet(raw);

  @override
  DateTime expiresAt(Wallet value, DateTime fetchedAt) => fetchedAt.add(maxAge);
}
