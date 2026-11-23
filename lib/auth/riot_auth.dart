import 'package:dio/dio.dart';

import 'model.dart';

const optInUrl = 'https://playvalorant.com/opt_in';

/// One URL for login and reauth (the research doc's reauth URL dropped `scope`; P0 used this one for both).
final authorizeUrl = Uri.https('auth.riotgames.com', '/authorize', {
  'redirect_uri': optInUrl,
  'client_id': 'play-valorant-web-prod',
  'response_type': 'token id_token',
  'nonce': '1',
  'scope': 'account openid',
});

/// Tokens from the opt_in redirect, or null for any other URL.
RiotTokens? parseRedirect(String url) {
  if (!url.startsWith('$optInUrl#')) return null;
  final q = Uri.splitQueryString(Uri.parse(url).fragment);
  final access = q['access_token'], id = q['id_token'];
  if (access == null || id == null) return null;
  return RiotTokens(
    accessToken: access,
    idToken: id,
    expiresIn: Duration(seconds: int.tryParse(q['expires_in'] ?? '') ?? 3600),
  );
}

/// True when Riot sent a navigation to its interactive login page (expired cookies).
bool isLoginPage(String url) => Uri.tryParse(url)?.host == 'authenticate.riotgames.com';

/// Riot Geo `affinities.live` -> pd shard. Americas regions share the `na` shard.
Shard shardFor(String liveAffinity) => switch (liveAffinity.toLowerCase()) {
      'na' || 'latam' || 'br' => Shard.na,
      'ap' => Shard.ap,
      'eu' => Shard.eu,
      'kr' => Shard.kr,
      'pbe' => Shard.pbe,
      final other => throw FormatException('Unknown Riot region "$other"'),
    };

Map<String, String> _bearer(String accessToken) => {'Authorization': 'Bearer $accessToken'};

Future<String> fetchEntitlementsToken(Dio dio, String accessToken) async {
  final r = await dio.post<Map<String, dynamic>>(
    'https://entitlements.auth.riotgames.com/api/token/v1',
    data: const <String, Object>{},
    options: Options(headers: _bearer(accessToken), contentType: Headers.jsonContentType),
  );
  return r.data!['entitlements_token'] as String;
}

/// Who the tokens belong to: PUUID and Riot ID from userinfo, shard from Riot Geo.
Future<Account> fetchAccount(Dio dio, RiotTokens tokens) async {
  final (info, geo) = await (
    dio.get<Map<String, dynamic>>('https://auth.riotgames.com/userinfo',
        options: Options(headers: _bearer(tokens.accessToken))),
    dio.put<Map<String, dynamic>>(
      'https://riot-geo.pas.si.riotgames.com/pas/v1/product/valorant',
      data: {'id_token': tokens.idToken},
      options: Options(headers: _bearer(tokens.accessToken), contentType: Headers.jsonContentType),
    ),
  ).wait;
  final acct = info.data!['acct'] as Map<String, dynamic>? ?? const {};
  return Account(
    puuid: Puuid(info.data!['sub'] as String),
    shard: shardFor((geo.data!['affinities'] as Map<String, dynamic>)['live'] as String),
    gameName: acct['game_name'] as String? ?? '',
    tagLine: acct['tag_line'] as String? ?? '',
  );
}
