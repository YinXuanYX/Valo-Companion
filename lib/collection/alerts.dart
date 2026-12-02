import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../catalog/model.dart';
import '../common/json_cache.dart';
import '../common/providers.dart';
import '../platform.dart';
import '../shop/model.dart';
import '../shop/shop_controller.dart';
import 'history.dart';

enum StoreKind { daily, nightMarket }

/// A starred skin on sale right now.
final class WishlistHit {
  const WishlistHit({required this.skin, required this.store, required this.vp, required this.key});
  final Skin skin;
  final StoreKind store;
  final int vp;

  /// `daily:<rotation end>:<level id>` or `nm:<end>:<level id>`, so each offer is announced once.
  final String key;
}

/// Daily and Night Market offers whose skin is on the wishlist.
List<WishlistHit> wishlistHits(Shop shop, Set<SkinId> wishlist, Catalog c) {
  Skin? starred(SkinLevelId id) => switch (c.skins[c.levelToSkin[id]]) {
        final s? when wishlist.contains(s.id) => s,
        _ => null,
      };
  final dailyEnd = rotationKey(shop.dailyExpiresAt).toIso8601String();
  final market = shop.nightMarket;
  return [
    for (final o in shop.daily)
      if (starred(o.offerId) case final s?)
        WishlistHit(skin: s, store: StoreKind.daily, vp: o.vp, key: 'daily:$dailyEnd:${o.offerId.value}'),
    if (market != null)
      for (final o in market.offers)
        if (starred(o.offerId) case final s?)
          WishlistHit(
            skin: s,
            store: StoreKind.nightMarket,
            vp: o.price,
            key: 'nm:${rotationKey(market.expiresAt).toIso8601String()}:${o.offerId.value}',
          ),
  ];
}

/// Background shop check settings and what it last did. Device-wide, in `alerts.json`.
final class AlertsState {
  const AlertsState({
    this.enabled = false,
    this.notify = true,
    this.notified = const {},
    this.lastCheckAt,
    this.lastResult,
  });
  final bool enabled;
  final bool notify;

  /// [WishlistHit.key]s already announced, dropped once their rotation ends.
  final Set<String> notified;
  final DateTime? lastCheckAt;
  final String? lastResult;

  AlertsState copyWith({
    bool? enabled,
    bool? notify,
    Set<String>? notified,
    DateTime? lastCheckAt,
    String? lastResult,
  }) =>
      AlertsState(
        enabled: enabled ?? this.enabled,
        notify: notify ?? this.notify,
        notified: notified ?? this.notified,
        lastCheckAt: lastCheckAt ?? this.lastCheckAt,
        lastResult: lastResult ?? this.lastResult,
      );

  Map<String, Object?> toJson() => {
        'enabled': enabled,
        'notify': notify,
        'notified': notified.toList()..sort(),
        'lastCheckAt': lastCheckAt?.toUtc().toIso8601String(),
        'lastResult': lastResult,
      };

  static AlertsState fromJson(Object? json) {
    final j = json is Map ? json : const <Object?, Object?>{};
    return AlertsState(
      enabled: j['enabled'] == true,
      notify: j['notify'] != false,
      notified: {for (final k in j['notified'] is List ? j['notified'] as List : const <Object?>[]) if (k is String) k},
      lastCheckAt: DateTime.tryParse('${j['lastCheckAt']}'),
      lastResult: j['lastResult'] is String ? j['lastResult'] as String : null,
    );
  }
}

/// The background check runs this long after Riot's reset, so the new shop is surely live.
DateTime nextCheckAfter(DateTime resetAt) => resetAt.add(const Duration(minutes: 10));

final alertsProvider = AsyncNotifierProvider<AlertsController, AlertsState>(AlertsController.new);

class AlertsController extends AsyncNotifier<AlertsState> {
  late final _file = JsonFile(File('${ref.read(filesDirProvider)}/alerts.json'));

  @override
  Future<AlertsState> build() async => AlertsState.fromJson(await _file.read());

  /// Off also cancels the booked background check. On books nothing itself: [alertScheduleProvider] does once a
  /// shop is loaded.
  Future<void> setEnabled(bool on) async {
    await _update((s) => s.copyWith(enabled: on));
    if (!on) await cancelShopCheck();
  }

  Future<void> setNotify(bool on) => _update((s) => s.copyWith(notify: on));

  /// Saves what a background check did, adding the hits it announced.
  Future<void> recordCheck({required DateTime at, required String result, Iterable<String> announced = const []}) =>
      _update((s) => s.copyWith(
            lastCheckAt: at,
            lastResult: result,
            notified: {
              for (final k in {...s.notified, ...announced})
                if (_keyEnd(k)?.isAfter(at) ?? false) k,
            },
          ));

  Future<void> _update(AlertsState Function(AlertsState) change) async {
    late AlertsState next;
    await _file.update((json) => (next = change(AlertsState.fromJson(json))).toJson());
    if (ref.mounted) state = AsyncData(next);
  }

  static DateTime? _keyEnd(String key) {
    final from = key.indexOf(':'), to = key.lastIndexOf(':');
    return to > from ? DateTime.tryParse(key.substring(from + 1, to)) : null;
  }
}

/// Whether Android lets the app notify. Re-read when the app resumes: the user may have changed it in settings.
final notificationsAllowedProvider = FutureProvider<bool>((ref) => notificationsAllowed());

/// Whether at least one shop widget is placed on the home screen. Re-read on resume.
final hasShopWidgetProvider = FutureProvider<bool>((ref) => hasShopWidget());

/// Whether the launcher supports pinning the shop widget from inside the app. Re-read on resume.
final canPinShopWidgetProvider = FutureProvider<bool>((ref) => canPinShopWidget());

/// Asks Android to pin the shop widget; overridden in widget tests.
final requestPinShopWidgetProvider = Provider<Future<bool> Function()>((ref) => requestPinShopWidget);

/// Device manufacturer (e.g. "Xiaomi"); overridden in widget tests.
final deviceManufacturerProvider = FutureProvider<String>((ref) => deviceManufacturer());

/// Foreground only: while the background check is on, keeps it booked for just after the loaded shop's reset.
/// Booking replaces the one pending job, so running again is harmless.
final alertScheduleProvider = Provider<void>((ref) {
  final on = ref.watch(alertsProvider.select((a) => a.value?.enabled ?? false));
  final resetAt = ref.watch(shopProvider.select((s) => s.value?.dailyExpiresAt));
  if (on && resetAt != null) scheduleShopCheck(nextCheckAfter(resetAt)).ignore();
});
