import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../common/account_cache.dart';
import '../common/json_cache.dart';
import '../common/providers.dart';

/// Shop cards the player has flipped face up, each remembered until its rotation ends, so a card is flipped
/// once per rotation rather than on every launch. Local only: nothing is sent to Riot.
final revealsProvider = AsyncNotifierProvider<RevealsController, Map<String, DateTime>>(RevealsController.new);

/// The key a daily offer and a Night Market offer are remembered under. They differ so the same skin in both
/// stores is flipped separately.
String dailyRevealKey(String offerId) => offerId;
String nightRevealKey(String offerId) => 'nm:$offerId';

class RevealsController extends AsyncNotifier<Map<String, DateTime>> {
  JsonCache get _cache => JsonCache(File('${ref.read(filesDirProvider)}/${AccountCache.reveals.file}'));
  DateTime _now() => ref.read(clockProvider)();

  @override
  Future<Map<String, DateTime>> build() async {
    final session = ref.watch(authProvider);
    if (session is! SignedIn) return const {};
    final entry = await _cache.read();
    if (entry == null || entry.owner != session.account.puuid.value || entry.data is! Map) return const {};
    final now = _now();
    return {
      for (final MapEntry(:key, :value) in (entry.data! as Map).entries)
        if (DateTime.tryParse('$value') case final until? when until.isAfter(now)) '$key': until,
    };
  }

  /// Marks [keys] face up until [until] (the rotation's end).
  Future<void> reveal(Iterable<String> keys, DateTime until) async {
    final owner = switch (ref.read(authProvider)) {
      SignedIn(:final account) => account.puuid.value,
      _ => null,
    };
    final next = {...?state.value, for (final k in keys) k: until};
    state = AsyncData(next);
    if (owner == null || next.isEmpty) return;
    final latest = next.values.reduce((a, b) => a.isAfter(b) ? a : b);
    try {
      await _cache.write(CacheEntry(
        owner: owner,
        fetchedAt: _now(),
        expiresAt: latest,
        data: {for (final e in next.entries) e.key: e.value.toIso8601String()},
      ));
    } on Object {
      // The flip still shows; it just won't be remembered after a restart.
    }
  }
}
