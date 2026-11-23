import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/providers.dart';
import 'package:valo_companion/catalog/store.dart';
import 'package:valo_companion/common/providers.dart';
import 'package:valo_companion/main.dart';
import 'package:valo_companion/shop/shop_controller.dart';

import '../support/fake_http.dart';
import '../support/temp_dir.dart';

/// Found on the device: Riverpod 3 re-ran a 404ing loadout request every ~6.5 s, forever.
void main() {
  late Directory dir;
  late FakeHttp http;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('no_retry_test');
    File('${dir.path}/account.json').writeAsStringSync(
        jsonEncode(const Account(puuid: Puuid('puuid-1'), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));
    http = FakeHttp({
      ...valapiRoutes(),
      '/api/token/v1': (200, jsonEncode({'entitlements_token': 'ENT'})),
      '/store/v3/storefront/puuid-1': (404, '{}'),
    });
  });
  tearDown(() {
    FakeHttp.closeAll();
    deleteTempDir(dir);
  });

  ProviderContainer container(Duration? Function(int, Object)? retry) {
    final c = ProviderContainer(retry: retry, overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      dioProvider.overrideWithValue(http.dio()),
      catalogStoreProvider.overrideWithValue(CatalogStore(Directory('${dir.path}/catalog'), http.dio())),
      accountFileProvider.overrideWithValue(File('${dir.path}/account.json')),
      reauthProvider.overrideWithValue(
          () async => const Reauthed(RiotTokens(accessToken: 'A', idToken: 'I', expiresIn: Duration(hours: 1)))),
      clearCookiesProvider.overrideWithValue(() async {}),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  int storefrontCalls() => http.requests.where((p) => p.startsWith('/store/v3/storefront/')).length;

  /// Watch the shop like a visible tab does for 1.5 s and return the last state.
  Future<AsyncValue<Object?>> watchFor1500ms(ProviderContainer c) async {
    final sub = c.listen(shopProvider, (_, _) {});
    addTearDown(sub.close);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    return c.read(shopProvider);
  }

  test("the app's scope never lets Riverpod retry a failed Riot request", () async {
    final appRetry = appScope(overrides: const [], child: const SizedBox()).retry;
    final state = await watchFor1500ms(container(appRetry));
    expect(storefrontCalls(), 1);
    expect(state.hasError, isTrue); // the error reaches the screen instead of an endless spinner
  });

  test("control: Riverpod's default retry re-requests and keeps the screen loading", () async {
    final state = await watchFor1500ms(container(null));
    expect(storefrontCalls(), greaterThan(1));
    expect(state.isLoading, isTrue);
  });
}
