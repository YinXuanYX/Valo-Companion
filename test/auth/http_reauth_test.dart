import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/auth/http_reauth.dart';
import 'package:valo_companion/auth/model.dart';

import '../support/fake_http.dart';

void main() {
  late FakeHttp http;
  late List<List<String>> saved;
  setUp(() {
    http = FakeHttp({});
    saved = [];
  });
  tearDown(FakeHttp.closeAll);

  void redirect(String location, {List<String> setCookies = const []}) {
    http.routes['/authorize'] = (303, '');
    http.headers['/authorize'] = {'location': [location], if (setCookies.isNotEmpty) 'set-cookie': setCookies};
  }

  Future<ReauthOutcome> run({String? cookies = 'ssid=OLD; clid=c1'}) => httpReauth(
        http.dio(),
        cookies: cookies,
        userAgent: 'Mozilla/5.0 (Linux; Android 15; wv)',
        saveCookies: (c) async => saved.add(c),
      );

  test('a 303 to opt_in with a token fragment is a reauth; the request carries the cookies and WebView UA', () async {
    redirect('https://playvalorant.com/opt_in#access_token=AT&scope=account&id_token=IT&expires_in=3600');
    final outcome = await run();
    expect(outcome, isA<Reauthed>());
    expect(((outcome as Reauthed).tokens.accessToken, outcome.tokens.idToken), ('AT', 'IT'));
    final sent = http.sent.single;
    expect(sent.headers['Cookie'], 'ssid=OLD; clid=c1');
    expect(sent.headers['User-Agent'], 'Mozilla/5.0 (Linux; Android 15; wv)');
    expect(sent.followRedirects, isFalse);
  });

  test('a redirect to the login page means the session ended', () async {
    redirect('https://authenticate.riotgames.com/?client_id=play-valorant-web-prod');
    expect(await run(), isA<LoginRequired>());
  });

  test("Riot's rotated cookies are saved back, whatever the outcome", () async {
    redirect('https://playvalorant.com/opt_in#access_token=AT&id_token=IT',
        setCookies: ['ssid=NEW; Domain=auth.riotgames.com; Path=/; HttpOnly; Secure', 'clid=c2; Path=/']);
    await run();
    redirect('https://authenticate.riotgames.com/', setCookies: ['ssid=; Max-Age=0']);
    await run();
    expect(saved, [
      ['ssid=NEW; Domain=auth.riotgames.com; Path=/; HttpOnly; Secure', 'clid=c2; Path=/'],
      ['ssid=; Max-Age=0'],
    ]);
  });

  test('no redirect, or a redirect elsewhere, is a transient failure', () async {
    http.routes['/authorize'] = (200, '<html>');
    expect(await run(), isA<ReauthFailed>());
    redirect('/somewhere-else');
    expect(await run(), isA<ReauthFailed>());
    expect(saved, isEmpty);
  });
}
