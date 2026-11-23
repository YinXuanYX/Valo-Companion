/// Who is signed in, and the short-lived tokens that prove it.
///
/// Only [Account] is persisted. Tokens live in memory: a hidden reauth mints fresh ones in ~300 ms, and Riot's
/// session cookies stay in the WebView's own cookie store.
library;

extension type const Puuid(String value) {}

/// Riot's regional "pd" shard that hosts store and personalization data.
enum Shard { ap, eu, kr, na, pbe }

final class Account {
  const Account({required this.puuid, required this.shard, required this.gameName, required this.tagLine});

  final Puuid puuid;
  final Shard shard;
  final String gameName, tagLine;

  String get riotId => '$gameName#$tagLine';

  Map<String, Object> toJson() =>
      {'puuid': puuid.value, 'shard': shard.name, 'gameName': gameName, 'tagLine': tagLine};

  static Account fromJson(Map<String, dynamic> j) => Account(
        puuid: Puuid(j['puuid'] as String),
        shard: Shard.values.byName(j['shard'] as String),
        gameName: j['gameName'] as String,
        tagLine: j['tagLine'] as String,
      );
}

/// What the opt_in redirect fragment carries.
final class RiotTokens {
  const RiotTokens({required this.accessToken, required this.idToken, required this.expiresIn});
  final String accessToken, idToken;
  final Duration expiresIn;
}

/// Everything a `pd.{shard}` request needs besides the client headers.
final class AuthTokens {
  const AuthTokens({required this.accessToken, required this.entitlementsToken, required this.expiresAt});
  final String accessToken, entitlementsToken;
  final DateTime expiresAt;
}

/// The UI-facing session. Tokens are not part of it: they are fetched on demand.
sealed class Session {
  const Session();
}

final class SignedOut extends Session {
  const SignedOut();
}

final class SignedIn extends Session {
  const SignedIn(this.account);
  final Account account;
}

/// Riot sent the hidden reauth to its login page: the cookies expired and the user must sign in again.
final class Expired extends Session {
  const Expired(this.account);
  final Account account;
}

/// Result of one hidden-WebView reauth attempt.
sealed class ReauthOutcome {
  const ReauthOutcome();
}

final class Reauthed extends ReauthOutcome {
  const Reauthed(this.tokens);
  final RiotTokens tokens;
}

/// Definitive: Riot wants an interactive login. Never retried.
final class LoginRequired extends ReauthOutcome {
  const LoginRequired();
}

/// Transient: timeout or network error. Retried once (decision D3).
final class ReauthFailed extends ReauthOutcome {
  const ReauthFailed(this.reason);
  final String reason;
}
