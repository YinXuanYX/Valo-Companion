import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import '../auth/model.dart';
import '../common/diag_log.dart';
import 'errors.dart';

/// `{"platformType":"PC","platformOS":"Windows",...}` base64, byte-for-byte the community constant
/// (decoded and checked during the fact-check; Riot rejects pd requests without it).
const clientPlatform =
    'ew0KCSJwbGF0Zm9ybVR5cGUiOiAiUEMiLA0KCSJwbGF0Zm9ybU9TIjogIldpbmRvd3MiLA0KCSJwbGF0Zm9ybU9TVmVyc2lvbiI6ICIxMC4wLjE5MDQyLjEuMjU2LjY0Yml0IiwNCgkicGxhdGZvcm1DaGlwc2V0IjogIlVua25vd24iDQp9';

/// The one way the app talks to `pd.{shard}.a.pvp.net`. Read-only by construction: it only offers GET and the
/// storefront POST (which Riot defines as a read).
///
/// Retry policy (PRD anti-lock rules), each at most once per request:
/// | Response                     | Action                                   |
/// | 401                          | force one token refresh, retry once      |
/// | 400 naming the client version| refetch the live version, retry once     |
/// | 403, 429                     | stop and surface the error               |
class RiotClient {
  RiotClient({
    required this._dio,
    required this._tokens,
    required this._account,
    required this._clientVersion,
    this.onResponse,
  });

  /// DIAG builds save each 2xx body here (see riotClientProvider) so parsers can be checked against real data.
  final Future<void> Function(String path, String body)? onResponse;

  final Dio _dio;
  final Future<AuthTokens> Function({required bool force}) _tokens;
  final Account Function() _account;
  final Future<String> Function({required bool refresh}) _clientVersion;

  static const timeout = Duration(seconds: 10);

  /// `path` may use `{puuid}`; it is filled from the signed-in account.
  Future<Object?> get(String path) => _send('GET', path, null);

  /// Storefront v3 is a POST with `{}` that only reads.
  Future<Object?> postRead(String path) => _send('POST', path, const <String, Object>{});

  Future<Object?> _send(String method, String path, Object? body) async {
    final account = _account();
    final url = 'https://pd.${account.shard.name}.a.pvp.net${path.replaceAll('{puuid}', account.puuid.value)}';
    var refreshedToken = false, refreshedVersion = false;

    final sw = Stopwatch()..start();
    final shortPath = path.replaceAll('{puuid}', 'me');
    while (true) {
      final tokens = await _tokens(force: refreshedToken);
      diag('pd $shortPath: tokens @${sw.elapsedMilliseconds}');
      final version = await _clientVersion(refresh: refreshedVersion);
      diag('pd $shortPath: version @${sw.elapsedMilliseconds}');
      final Response<String> r;
      try {
        r = await _dio.request<String>(
          url,
          data: body,
          options: Options(
            method: method,
            responseType: ResponseType.plain,
            validateStatus: (_) => true,
            sendTimeout: timeout,
            receiveTimeout: timeout,
            contentType: body == null ? null : Headers.jsonContentType,
            headers: {
              'Authorization': 'Bearer ${tokens.accessToken}',
              'X-Riot-Entitlements-JWT': tokens.entitlementsToken,
              'X-Riot-ClientPlatform': clientPlatform,
              'X-Riot-ClientVersion': version,
            },
          ),
        );
      } on DioException catch (e) {
        diag('pd $shortPath: ${e.type.name} @${sw.elapsedMilliseconds}');
        throw RiotNetworkError(e.type.name);
      }

      final status = r.statusCode ?? 0;
      final text = r.data ?? '';
      diag('pd $shortPath: $status @${sw.elapsedMilliseconds}');
      if (status >= 200 && status < 300) {
        final cb = onResponse;
        if (cb != null) unawaited(cb(path, text).catchError((Object _) {}));
        return text.isEmpty ? null : jsonDecode(text);
      }
      switch (status) {
        case 401 when !refreshedToken:
          refreshedToken = true;
        case 400 when !refreshedVersion && text.toUpperCase().contains('VERSION'):
          refreshedVersion = true;
        case 401:
          throw const RiotUnauthorized();
        case 403:
          throw const RiotForbidden();
        case 429:
          throw const RiotRateLimited();
        default:
          throw RiotHttpError(status, text.length > 300 ? text.substring(0, 300) : text);
      }
    }
  }
}
