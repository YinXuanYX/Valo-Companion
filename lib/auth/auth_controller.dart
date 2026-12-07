import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/diag_log.dart';
import '../common/account_cache.dart';
import '../common/providers.dart';
import 'model.dart';
import 'riot_auth.dart';

/// The hidden reauth needs the WebView in the widget tree, so it is injected as a function.
typedef Reauth = Future<ReauthOutcome> Function();

/// All overridden in `main` (and in tests).
final dioProvider = Provider<Dio>((ref) => throw UnimplementedError('override in main'));
final accountFileProvider = Provider<File>((ref) => throw UnimplementedError('override in main'));
final reauthProvider = Provider<Reauth>((ref) => throw UnimplementedError('override in main'));
final clearCookiesProvider = Provider<Future<void> Function()>((ref) => throw UnimplementedError('override in main'));
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The account saved by the last sign-in, read once at startup so the first frame already shows the Riot ID.
Account? readSavedAccount(File f) {
  try {
    return Account.fromJson(jsonDecode(f.readAsStringSync()) as Map<String, dynamic>);
  } on Object {
    return null;
  }
}

final authProvider = NotifierProvider<AuthController, Session>(AuthController.new);

/// Thrown by [AuthController.tokens] when Riot needs an interactive login. The session is now [Expired].
class SessionExpired implements Exception {
  const SessionExpired();
}

/// Thrown when reauth failed twice for a transient reason (offline, timeout). The session stays signed in.
class ReauthUnavailable implements Exception {
  const ReauthUnavailable(this.reason);
  final String reason;
  @override
  String toString() => 'ReauthUnavailable: $reason';
}

class AuthController extends Notifier<Session> {
  AuthTokens? _tokens;
  Future<AuthTokens>? _inFlight;

  /// Refresh this long before Riot's 1-hour expiry so a request never goes out with a dying token.
  static const refreshMargin = Duration(minutes: 5);
  static const retryDelay = Duration(seconds: 2);

  @override
  Session build() {
    final saved = readSavedAccount(ref.watch(accountFileProvider));
    return saved == null ? const SignedOut() : SignedIn(saved);
  }

  /// Finishes an interactive login with the tokens the login WebView caught.
  Future<void> completeLogin(RiotTokens riot) async {
    final dio = ref.read(dioProvider);
    final (account, entitlements) = await (fetchAccount(dio, riot), fetchEntitlementsToken(dio, riot.accessToken)).wait;
    await _writeAccount(account);
    _tokens = _authTokens(riot, entitlements);
    state = SignedIn(account);
  }

  /// Valid tokens for a pd request, minting new ones through a hidden reauth when needed.
  /// Concurrent callers share one refresh.
  Future<AuthTokens> tokens() {
    final t = _tokens;
    if (t != null && t.expiresAt.isAfter(ref.read(clockProvider)().add(refreshMargin))) return Future.value(t);
    return _inFlight ??= _refresh().whenComplete(() => _inFlight = null);
  }

  Future<AuthTokens> _refresh() async {
    final current = state;
    if (current is! SignedIn) throw const SessionExpired();

    // D3: two attempts for transient failures; a redirect to the login page is final.
    late ReauthOutcome outcome;
    for (var attempt = 1; attempt <= 2; attempt++) {
      outcome = await ref.read(reauthProvider)();
      diag('tokens: attempt $attempt -> ${outcome.runtimeType}');
      if (outcome is! ReauthFailed) break;
      if (attempt == 1) await Future<void>.delayed(retryDelay);
    }
    switch (outcome) {
      case Reauthed(:final tokens):
        if (state is! SignedIn) throw const SessionExpired();
        final String entitlements;
        try {
          entitlements = await fetchEntitlementsToken(ref.read(dioProvider), tokens.accessToken);
        } on DioException catch (e) {
          throw ReauthUnavailable(e.type.name);
        }
        if (state is! SignedIn) throw const SessionExpired();
        return _tokens = _authTokens(tokens, entitlements);
      case LoginRequired():
        _tokens = null;
        if (state is SignedIn) state = Expired(current.account);
        throw const SessionExpired();
      case ReauthFailed(:final reason):
        throw ReauthUnavailable(reason);
    }
  }

  /// Drops cached tokens and mints new ones (DIAG builds use this to prove the hidden reauth on a device).
  Future<AuthTokens> forceRefresh() {
    _tokens = null;
    return tokens();
  }

  /// Wipes the saved account, every per-account cache file (shop, wallet, loadout, owned), in-memory tokens and
  /// every WebView cookie (Riot's and any Google sign-in's).
  Future<void> signOut() async {
    _tokens = null;
    await ref.read(clearCookiesProvider)();
    final files = ref.read(filesDirProvider);
    for (final f in [ref.read(accountFileProvider), for (final c in AccountCache.values) File('$files/${c.file}')]) {
      if (await f.exists()) await f.delete();
    }
    state = const SignedOut();
  }

  AuthTokens _authTokens(RiotTokens riot, String entitlements) => AuthTokens(
        accessToken: riot.accessToken,
        entitlementsToken: entitlements,
        expiresAt: ref.read(clockProvider)().add(riot.expiresIn),
      );

  Future<void> _writeAccount(Account a) async {
    final f = ref.read(accountFileProvider);
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode(a.toJson()), flush: true);
    await tmp.rename(f.path);
  }
}
