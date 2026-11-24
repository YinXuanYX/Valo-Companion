import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/model.dart';
import '../common/json_cache.dart';
import '../common/providers.dart';
import '../shop/model.dart';
import '../shop/shop_controller.dart';

/// A rotation's id: its end rounded to the nearest hour, in UTC. Two fetches of one shop compute ends that differ
/// by a few seconds, so they land on the same key.
DateTime rotationKey(DateTime end) {
  final u = end.toUtc();
  final hour = DateTime.utc(u.year, u.month, u.day, u.hour);
  return u.minute >= 30 ? hour.add(const Duration(hours: 1)) : hour;
}

/// How often a skin was in the shop. [last] is the day it was last on offer: a daily rotation's start, or a
/// Night Market's end (which can be in the future while it runs).
final class Sightings {
  const Sightings({required this.daily, required this.night, required this.last});
  final int daily, night;
  final DateTime last;

  int get total => daily + night;
}

/// Every shop this account loaded on this phone. Riot keeps no history, so this is the only record.
final class ShopHistory {
  const ShopHistory({this.daily = const {}, this.night = const {}});

  /// Keyed by [rotationKey] of the rotation's end.
  final Map<DateTime, List<SkinLevelId>> daily, night;

  static const dailyLength = Duration(days: 1);

  /// Adds [shop]'s rotations. Recording a rotation already present changes nothing.
  ShopHistory record(Shop shop) {
    final d = rotationKey(shop.dailyExpiresAt);
    final market = shop.nightMarket;
    final n = market == null ? null : rotationKey(market.expiresAt);
    final addDaily = !daily.containsKey(d), addNight = n != null && !night.containsKey(n);
    if (!addDaily && !addNight) return this;
    return ShopHistory(
      daily: addDaily ? {...daily, d: [for (final o in shop.daily) o.offerId]} : daily,
      night: addNight ? {...night, n: [for (final o in market!.offers) o.offerId]} : night,
    );
  }

  /// When the first recorded daily rotation started.
  DateTime? get since =>
      daily.isEmpty ? null : daily.keys.reduce((a, b) => a.isBefore(b) ? a : b).subtract(dailyLength);

  /// Daily rotations, newest first.
  List<({DateTime end, List<SkinLevelId> offers})> get dailyNewestFirst =>
      [for (final e in daily.entries) (end: e.key, offers: e.value)]..sort((a, b) => b.end.compareTo(a.end));

  Map<SkinId, Sightings> sightings(Catalog c) {
    final out = <SkinId, Sightings>{};
    void add(Map<DateTime, List<SkinLevelId>> rotations, {required bool isNight}) {
      for (final MapEntry(key: end, value: offers) in rotations.entries) {
        final day = isNight ? end : end.subtract(dailyLength);
        for (final skin in {for (final o in offers) ?c.levelToSkin[o]}) {
          final s = out[skin];
          out[skin] = Sightings(
            daily: (s?.daily ?? 0) + (isNight ? 0 : 1),
            night: (s?.night ?? 0) + (isNight ? 1 : 0),
            last: s == null || day.isAfter(s.last) ? day : s.last,
          );
        }
      }
    }

    add(daily, isNight: false);
    add(night, isNight: true);
    return out;
  }

  Map<String, Object> toJson() => {'daily': _encode(daily), 'night': _encode(night)};

  /// Tolerates a missing or damaged entry: whatever can't be read is dropped.
  static ShopHistory fromJson(Object? json) {
    final j = json is Map ? json : const <Object?, Object?>{};
    return ShopHistory(daily: _decode(j['daily']), night: _decode(j['night']));
  }

  static Map<String, List<String>> _encode(Map<DateTime, List<SkinLevelId>> m) =>
      {for (final e in m.entries) e.key.toIso8601String(): [for (final id in e.value) id.value]};

  static Map<DateTime, List<SkinLevelId>> _decode(Object? json) => {
        if (json is Map)
          for (final MapEntry(:key, :value) in json.entries)
            if (DateTime.tryParse('$key') case final end? when value is List)
              end.toUtc(): [for (final id in value) if (id is String) SkinLevelId(id)],
      };
}

/// The account's shop history, or null while signed out. Kept on sign-out (Riot can't rebuild it), in
/// `shop_history.json` keyed by PUUID. Every shop the app loads is recorded, from the cache or from Riot.
final shopHistoryProvider = AsyncNotifierProvider<ShopHistoryController, ShopHistory?>(ShopHistoryController.new);

class ShopHistoryController extends AsyncNotifier<ShopHistory?> {
  late final _file = JsonFile(File('${ref.read(filesDirProvider)}/shop_history.json'));

  static String? _owner(Session s) => switch (s) {
        SignedIn(:final account) || Expired(:final account) => account.puuid.value,
        SignedOut() => null,
      };

  @override
  Future<ShopHistory?> build() async {
    final owner = _owner(ref.watch(authProvider));
    if (owner == null) return null;
    ref.listen(shopProvider, (_, next) {
      // Best effort: a failed write is retried by the next shop load.
      if (next.value case final shop?) record(shop).ignore();
    }, fireImmediately: true);
    final all = await _file.read();
    return ShopHistory.fromJson(all is Map ? all[owner] : null);
  }

  /// The one place shops are recorded, by the app and by the background check. Idempotent.
  Future<void> record(Shop shop) async {
    final owner = _owner(ref.read(authProvider));
    if (owner == null) return;
    await future;
    late ShopHistory updated;
    await _file.update((all) {
      final m = all is Map ? Map<String, Object?>.of(all.cast()) : <String, Object?>{};
      updated = ShopHistory.fromJson(m[owner]).record(shop);
      return {...m, owner: updated.toJson()};
    });
    if (ref.mounted) state = AsyncData(updated);
  }
}
