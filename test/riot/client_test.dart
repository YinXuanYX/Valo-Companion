import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/riot/client.dart';
import 'package:valo_companion/riot/errors.dart';
import 'package:valo_companion/riot/wallet.dart';

import '../support/fake_http.dart';

const _wallet = '/store/v1/wallet/puuid-1';
final _ok = (200, jsonEncode({'Balances': {vpCurrency: 1275, rpCurrency: 40}}));

void main() {
  late FakeHttp http;
  late int forcedRefreshes, versionRefreshes;
  late String version;

  setUp(() {
    http = FakeHttp({_wallet: _ok});
    forcedRefreshes = versionRefreshes = 0;
    version = 'release-13.10-shipping-18-5893614';
  });
  tearDown(FakeHttp.closeAll);

  RiotClient client() => RiotClient(
        dio: http.dio(),
        tokens: ({required force}) async {
          if (force) forcedRefreshes++;
          return AuthTokens(
            accessToken: force ? 'ACCESS2' : 'ACCESS1',
            entitlementsToken: 'ENT',
            expiresAt: DateTime(2100),
          );
        },
        account: () => const Account(puuid: Puuid('puuid-1'), shard: Shard.ap, gameName: 'P', tagLine: 'T'),
        clientVersion: ({required refresh}) async {
          if (refresh) {
            versionRefreshes++;
            version = 'release-13.11-shipping-1-1';
          }
          return version;
        },
      );

  test('sends the four Riot headers to the account shard', () async {
    final w = await fetchWallet(client());
    expect((w.vp, w.rp, w.kingdomCredits), (1275, 40, 0));

    final sent = http.sent.single;
    expect(sent.uri.toString(), 'https://pd.ap.a.pvp.net$_wallet');
    expect(sent.method, 'GET');
    expect(sent.headers['Authorization'], 'Bearer ACCESS1');
    expect(sent.headers['X-Riot-Entitlements-JWT'], 'ENT');
    expect(sent.headers['X-Riot-ClientPlatform'], clientPlatform);
    expect(sent.headers['X-Riot-ClientVersion'], 'release-13.10-shipping-18-5893614');
  });

  test('storefront POST sends an empty JSON object', () async {
    http.routes['/store/v3/storefront/puuid-1'] = (200, '{}');
    await client().postRead('/store/v3/storefront/{puuid}');
    expect(http.sent.single.method, 'POST');
    expect(http.sent.single.data, isEmpty);
  });

  test('401: one forced token refresh, one retry, then success', () async {
    http.sequences[_wallet] = [(401, '{}')];
    expect((await fetchWallet(client())).vp, 1275);
    expect(http.requests, [_wallet, _wallet]);
    expect(forcedRefreshes, 1);
    expect(http.sent.last.headers['Authorization'], 'Bearer ACCESS2');
  });

  test('401 twice: gives up after the single retry', () async {
    http.sequences[_wallet] = [(401, '{}'), (401, '{}'), (401, '{}')];
    await expectLater(fetchWallet(client()), throwsA(isA<RiotUnauthorized>()));
    expect(http.requests, hasLength(2));
  });

  test('400 naming the client version: refetch the version once and retry', () async {
    http.sequences[_wallet] = [(400, jsonEncode({'errorCode': 'BAD_CLIENT_VERSION'}))];
    expect((await fetchWallet(client())).vp, 1275);
    expect(versionRefreshes, 1);
    expect(http.sent.last.headers['X-Riot-ClientVersion'], 'release-13.11-shipping-1-1');
  });

  test('429 and 403 are never retried', () async {
    http.sequences[_wallet] = [(429, '{}')];
    await expectLater(fetchWallet(client()), throwsA(isA<RiotRateLimited>()));
    http.sequences[_wallet] = [(403, '{}')];
    await expectLater(fetchWallet(client()), throwsA(isA<RiotForbidden>()));
    expect(http.requests, hasLength(2)); // one request each
    expect(forcedRefreshes, 0);
  });

  test('other errors surface with their status, without retry', () async {
    http.sequences[_wallet] = [(500, 'boom')];
    await expectLater(
        fetchWallet(client()), throwsA(isA<RiotHttpError>().having((e) => e.status, 'status', 500)));
    expect(http.requests, hasLength(1));
  });

  test('a wallet missing a currency reads it as 0', () {
    final w = parseWallet({'Balances': {vpCurrency: 5}});
    expect((w.vp, w.rp, w.kingdomCredits), (5, 0, 0));
    expect(parseWallet({}).vp, 0);
  });
}
