import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/auth/model.dart';
import 'package:valo_companion/catalog/model.dart';
import 'package:valo_companion/collection/wishlist.dart';
import 'package:valo_companion/common/providers.dart';

import '../support/temp_dir.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('wishlist_test'));
  tearDown(() => deleteTempDir(dir));

  ProviderContainer app() {
    final c = ProviderContainer(overrides: [
      filesDirProvider.overrideWithValue(dir.path),
      accountFileProvider.overrideWithValue(File('${dir.path}/account.json')),
      clearCookiesProvider.overrideWithValue(() async {}),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  const vandal = SkinId('prime-vandal'), phantom = SkinId('reaver-phantom');

  test('starts empty; a star is saved at once and still there after a restart', () async {
    final c = app();
    expect(await c.read(wishlistProvider.future), isEmpty);
    await c.read(wishlistProvider.notifier).toggle(vandal);
    await c.read(wishlistProvider.notifier).toggle(phantom);
    expect(c.read(wishlistProvider).value, {vandal, phantom});

    expect(await app().read(wishlistProvider.future), {vandal, phantom});
  });

  test('toggling again unstars', () async {
    final c = app();
    await c.read(wishlistProvider.notifier).toggle(vandal);
    await c.read(wishlistProvider.notifier).toggle(vandal);
    expect(await app().read(wishlistProvider.future), isEmpty);
  });

  test('two quick taps without waiting both land on disk', () async {
    final c = app();
    await c.read(wishlistProvider.future);
    await Future.wait([c.read(wishlistProvider.notifier).toggle(vandal), c.read(wishlistProvider.notifier).toggle(phantom)]);
    expect(await app().read(wishlistProvider.future), {vandal, phantom});
  });

  test('a corrupt file reads as an empty wishlist', () async {
    File('${dir.path}/wishlist.json').writeAsStringSync('{not json');
    expect(await app().read(wishlistProvider.future), isEmpty);
  });

  test('sign-out keeps the wishlist', () async {
    File('${dir.path}/account.json').writeAsStringSync(
        jsonEncode(const Account(puuid: Puuid('p'), shard: Shard.ap, gameName: 'P', tagLine: 'T').toJson()));
    final c = app();
    await c.read(wishlistProvider.notifier).toggle(vandal);
    await c.read(authProvider.notifier).signOut();
    expect(await app().read(wishlistProvider.future), {vandal});
  });
}
