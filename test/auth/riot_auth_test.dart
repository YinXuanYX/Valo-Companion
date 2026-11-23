import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/auth/riot_auth.dart';

void main() {
  group('parseRedirect', () {
    test('reads tokens and lifetime from the opt_in fragment', () {
      final t = parseRedirect('https://playvalorant.com/opt_in#access_token=AAA&scope=openid&iss=https%3A%2F%2Fauth.riotgames.com'
          '&id_token=III&token_type=Bearer&session_state=x&expires_in=3600')!;
      expect(t.accessToken, 'AAA');
      expect(t.idToken, 'III');
      expect(t.expiresIn, const Duration(hours: 1));
    });

    test('ignores other URLs and incomplete fragments', () {
      expect(parseRedirect('https://auth.riotgames.com/authorize?x=1'), isNull);
      expect(parseRedirect('https://playvalorant.com/opt_in'), isNull);
      expect(parseRedirect('https://playvalorant.com/opt_in#access_token=AAA'), isNull);
    });
  });

  test('Americas regions share the na shard; others map one to one', () {
    expect(shardFor('na'), Shard.na);
    expect(shardFor('latam'), Shard.na);
    expect(shardFor('br'), Shard.na);
    expect(shardFor('ap'), Shard.ap);
    expect(shardFor('EU'), Shard.eu);
    expect(shardFor('kr'), Shard.kr);
    expect(() => shardFor('mars'), throwsFormatException);
  });

  test('the login page is recognised; the redirect target is not', () {
    expect(isLoginPage('https://authenticate.riotgames.com/login?x'), isTrue);
    expect(isLoginPage('https://auth.riotgames.com/authorize'), isFalse);
  });

  test('login and reauth share one URL that asks for account and openid scopes', () {
    expect(authorizeUrl.queryParameters['scope'], 'account openid');
    expect(authorizeUrl.queryParameters['redirect_uri'], optInUrl);
    expect(authorizeUrl.queryParameters['client_id'], 'play-valorant-web-prod');
  });
}
