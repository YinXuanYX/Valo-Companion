import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../common/account_cache.dart' show AccountCache;
import '../common/json_cache.dart';
import '../common/providers.dart';
import 'client.dart';
import 'providers.dart';

/// One per-account Riot resource (shop, wallet, loadout, owned items) with the app's shared rules:
/// - served from a disk cache until it expires, or until a manual refresh when [expiresAt] is null, so relaunching
///   costs zero Riot requests;
/// - a cache written for another account is never shown;
/// - manual refresh at most once per [cooldown] (PRD anti-spam rule);
/// - a failed refresh throws and leaves the current value on screen.
/// Null while signed out.
abstract class CachedResource<T> extends AsyncNotifier<T?> {
  static const cooldown = Duration(seconds: 30);

  /// File name under the app's files dir; must be an [AccountCache] entry so sign-out deletes it.
  String get cacheName;

  /// The Riot request(s). Return JSON-encodable data; it is cached as-is.
  Future<Object?> fetchRaw(RiotClient client);

  T parse(Object? raw, DateTime fetchedAt);

  /// When the cached value goes stale. Null keeps it until the user refreshes.
  DateTime? expiresAt(T value, DateTime fetchedAt);

  DateTime? _fetchedAt;

  /// When the current value was fetched from Riot (from the cache entry on a cache hit).
  DateTime? get fetchedAt => _fetchedAt;

  JsonCache get _cache => JsonCache(File('${ref.read(filesDirProvider)}/$cacheName'));
  DateTime _now() => ref.read(clockProvider)();

  @override
  Future<T?> build() async {
    final session = ref.watch(authProvider);
    if (session is! SignedIn) return null;
    final cached = await _cache.read();
    final expires = cached?.expiresAt;
    if (cached != null && cached.owner == session.account.puuid.value && (expires == null || _now().isBefore(expires))) {
      try {
        final parsed = parse(cached.data, cached.fetchedAt);
        _fetchedAt = cached.fetchedAt;
        return parsed;
      } on Object {
        // Corrupt cached payload: fall through and re-fetch.
      }
    }
    return _fetch();
  }

  /// Returns how long to wait instead when the last fetch was under [cooldown] ago.
  Future<Duration?> refresh() async {
    final last = _fetchedAt;
    if (state.value != null && last != null) {
      final since = _now().difference(last);
      if (since < cooldown) return cooldown - since;
      final next = await _fetch();
      if (ref.mounted) state = AsyncData(next);
    } else {
      state = const AsyncLoading();
      final next = await AsyncValue.guard(_fetch);
      if (ref.mounted) state = next;
    }
    return null;
  }

  Future<T> _fetch() async {
    final owner = switch (ref.read(authProvider)) {
      SignedIn(:final account) => account.puuid.value,
      _ => throw const SessionExpired(),
    };
    final raw = await fetchRaw(ref.read(riotClientProvider));
    final now = _now();
    final value = parse(raw, now);
    await _cache.write(CacheEntry(owner: owner, fetchedAt: now, expiresAt: expiresAt(value, now), data: raw));
    _fetchedAt = now;
    return value;
  }
}
