import 'package:dio/dio.dart';

import '../common/diag_log.dart';
import 'model.dart';
import 'riot_auth.dart';

/// Riot's cookie reauth over plain HTTP, for the background check, which has no WebView: GET the authorize URL
/// with the WebView's cookies and read the redirect without following it (P0 saw a 303 to `opt_in#access_token`).
///
/// Riot rotates the session cookie on every reauth, so [saveCookies] always gets the response's `Set-Cookie`
/// headers back; without that the WebView's copy goes stale and the session dies in about a week.
Future<ReauthOutcome> httpReauth(
  Dio dio, {
  required String? cookies,
  required String userAgent,
  required Future<void> Function(List<String> setCookies) saveCookies,
}) async {
  final Response<String> r;
  try {
    r = await dio.getUri<String>(
      authorizeUrl,
      options: Options(
        headers: {'Cookie': ?cookies, 'User-Agent': userAgent},
        followRedirects: false,
        validateStatus: (_) => true,
        responseType: ResponseType.plain,
      ),
    );
  } on DioException catch (e) {
    return ReauthFailed(e.type.name);
  }
  final setCookies = r.headers['set-cookie'] ?? const [];
  if (setCookies.isNotEmpty) await saveCookies(setCookies);
  final location = r.headers['location']?.firstOrNull;
  if (location == null) return ReauthFailed('status ${r.statusCode}');
  final target = authorizeUrl.resolve(location).toString();
  diag('reauth (http): ${r.statusCode} -> ${safeUrl(target)}');
  if (parseRedirect(target) case final tokens?) return Reauthed(tokens);
  if (isLoginPage(target)) return const LoginRequired();
  return ReauthFailed('redirect to ${safeUrl(target)}');
}
