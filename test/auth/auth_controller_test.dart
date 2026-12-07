import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/common/account_cache.dart';
import 'package:valo_companion/common/providers.dart';

import '../support/fake_http.dart';

RiotTokens riot(String access) =>
    RiotTokens(accessToken: access, idToken: 'id-$access', expiresIn: const Duration(hours: 1));

void main() {
  late Directory dir;
  late File accountFile;
  late List<ReauthOutcome> reauthQueue;
  late int reauthCalls;
  late int cookieClears;
  late DateTime now;
  late FakeHttp http;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('auth_test');
    accountFile = File('${dir.path}/account.json');
    reauthQueue = [];
    reauthCalls = 0;
    cookieClears = 0;
    now = DateTime(2026, 11, 23, 12);
    http = FakeHttp({
      '/api/token/v1': (200, jsonEncode({'entitlements_token': 'ENT'})),
      '/userinfo': (200, jsonEncode({'sub': 'puuid-1', 'acct': {'game_name': 'Player', 'tag_line': 'TAG'}})),
      '/pas/v1/product/valorant': (200, jsonEncode({'affinities': {'pbe': 'na', 'live': 'ap'}})),
    });
  });
  tearDown(() {
    FakeHttp.closeAll();
    dir.deleteSync(recursive: true);
  });

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      dioProvider.overrideWithValue(http.dio()),
      accountFileProvider.overrideWithValue(accountFile),
      reauthProvider.overrideWithValue(() async {
        reauthCalls++;
        return reauthQueue.removeAt(0);
      }),
      clearCookiesProvider.overrideWithValue(() async => cookieClears++),
      clockProvider.overrideWithValue(() => now),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Future<ProviderContainer> signedIn() async {
    final c = container();
    await c.read(authProvider.notifier).completeLogin(riot('A1'));
    return c;
  }

  test('no saved account: signed out', () {
    expect(container().read(authProvider), isA<SignedOut>());
  });

  test('login resolves the account and survives an app restart', () async {
    final c = await signedIn();
    final s = c.read(authProvider) as SignedIn;
    expect(s.account.riotId, 'Player#TAG');
    expect(s.account.shard, Shard.ap);
    expect(s.account.puuid, const Puuid('puuid-1'));

    final restarted = container(); // fresh container = relaunched app, no network needed
    expect((restarted.read(authProvider) as SignedIn).account.riotId, 'Player#TAG');
  });

  test('fresh tokens are reused without a reauth', () async {
    final c = await signedIn();
    final t = await c.read(authProvider.notifier).tokens();
    expect(t.accessToken, 'A1');
    expect(t.entitlementsToken, 'ENT');
    expect(reauthCalls, 0);
  });

  test('within 5 minutes of expiry, one hidden reauth mints new tokens', () async {
    final c = await signedIn();
    now = now.add(const Duration(minutes: 56));
    reauthQueue.add(Reauthed(riot('A2')));
    expect((await c.read(authProvider.notifier).tokens()).accessToken, 'A2');
    expect(reauthCalls, 1);
  });

  test('concurrent callers share one reauth', () async {
    final c = await signedIn();
    now = now.add(const Duration(hours: 2));
    reauthQueue.add(Reauthed(riot('A2')));
    final both = await Future.wait([c.read(authProvider.notifier).tokens(), c.read(authProvider.notifier).tokens()]);
    expect(both.map((t) => t.accessToken), ['A2', 'A2']);
    expect(reauthCalls, 1);
  });

  test('a redirect to the login page expires the session without retrying', () async {
    final c = await signedIn();
    now = now.add(const Duration(hours: 2));
    reauthQueue.add(const LoginRequired());
    await expectLater(c.read(authProvider.notifier).tokens(), throwsA(isA<SessionExpired>()));
    expect(c.read(authProvider), isA<Expired>());
    expect(reauthCalls, 1);
  });

  test('a transient failure is retried once and then succeeds', () async {
    final c = await signedIn();
    now = now.add(const Duration(hours: 2));
    reauthQueue.addAll([const ReauthFailed('timed out'), Reauthed(riot('A2'))]);
    expect((await c.read(authProvider.notifier).tokens()).accessToken, 'A2');
    expect(reauthCalls, 2);
  });

  test('two transient failures keep the session signed in (offline is not signed out)', () async {
    final c = await signedIn();
    now = now.add(const Duration(hours: 2));
    reauthQueue.addAll([const ReauthFailed('offline'), const ReauthFailed('offline')]);
    await expectLater(c.read(authProvider.notifier).tokens(), throwsA(isA<ReauthUnavailable>()));
    expect(c.read(authProvider), isA<SignedIn>());
    expect(reauthCalls, 2);
  });

  test('sign out clears the saved account, every cached Riot response and the WebView cookies', () async {
    final c = await signedIn();
    final caches = [for (final cache in AccountCache.values) File('${dir.path}/${cache.file}')..writeAsStringSync('{}')];
    await c.read(authProvider.notifier).signOut();
    expect(caches.where((f) => f.existsSync()), isEmpty);
    expect(c.read(authProvider), isA<SignedOut>());
    expect(accountFile.existsSync(), isFalse);
    expect(cookieClears, 1);
    expect(container().read(authProvider), isA<SignedOut>()); // and after a restart
  });

  test('signOut during an in-flight reauth is not overwritten by LoginRequired', () async {
    final gate = Completer<ReauthOutcome>();
    final c = ProviderContainer(overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      dioProvider.overrideWithValue(http.dio()),
      accountFileProvider.overrideWithValue(accountFile),
      reauthProvider.overrideWithValue(() => gate.future),
      clearCookiesProvider.overrideWithValue(() async => cookieClears++),
      clockProvider.overrideWithValue(() => now),
    ]);
    addTearDown(c.dispose);
    await c.read(authProvider.notifier).completeLogin(riot('A1'));
    now = now.add(const Duration(hours: 2));

    final pending = c.read(authProvider.notifier).tokens();
    await c.read(authProvider.notifier).signOut();
    gate.complete(const LoginRequired());
    await expectLater(pending, throwsA(isA<SessionExpired>()));
    expect(c.read(authProvider), isA<SignedOut>());
  });
}
