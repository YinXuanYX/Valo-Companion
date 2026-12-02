import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/theme.dart';
import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/model.dart';
import '../catalog/providers.dart';
import '../collection/wishlist.dart';
import '../common/json_cache.dart';
import '../common/providers.dart';
import '../platform.dart';
import 'model.dart';
import 'shop_controller.dart';

enum WidgetStatus { signedOut, sessionExpired, noShop, ok }

final class WidgetSkin {
  const WidgetSkin({
    required this.name,
    required this.vp,
    required this.tierArgb,
    required this.starred,
    required this.thumb,
    this.imageUrl,
  });

  final String name;
  final int vp;
  final int tierArgb;
  final bool starred;
  final String thumb;
  final String? imageUrl;

  Map<String, Object?> toJson() => {
        'name': name,
        'vp': vp,
        'tierArgb': tierArgb,
        'starred': starred,
        'thumb': thumb,
      };
}

final class WidgetSnapshot {
  const WidgetSnapshot({required this.status, this.expiresAt, this.skins = const []});

  final WidgetStatus status;
  final DateTime? expiresAt;
  final List<WidgetSkin> skins;

  bool get wishlistHit => skins.any((s) => s.starred);

  Map<String, Object?> toJson() => {
        'v': 1,
        'status': status.name,
        if (expiresAt case final e?) 'expiresAtMs': e.millisecondsSinceEpoch,
        'wishlistHit': wishlistHit,
        'skins': [for (final s in skins) s.toJson()],
      };
}

WidgetSnapshot widgetSnapshot({
  required Session session,
  required Shop? shop,
  required Set<SkinId> wishlist,
  required Catalog? catalog,
}) {
  final fallbackColor = Palette.muted.toARGB32();
  return switch ((session, shop)) {
    (SignedOut(), _) => const WidgetSnapshot(status: WidgetStatus.signedOut),
    (Expired(), _) => const WidgetSnapshot(status: WidgetStatus.sessionExpired),
    (SignedIn(), null) => const WidgetSnapshot(status: WidgetStatus.noShop),
    (SignedIn(), final shop?) => WidgetSnapshot(
        status: WidgetStatus.ok,
        expiresAt: shop.dailyExpiresAt,
        skins: [
          for (final offer in shop.daily)
            switch (catalog?.skins[catalog.levelToSkin[offer.offerId]]) {
              final skin? => WidgetSkin(
                  name: skin.name,
                  vp: offer.vp,
                  tierArgb: skin.tier?.argb ?? fallbackColor,
                  starred: wishlist.contains(skin.id),
                  thumb: '${skin.id.value}.png',
                  imageUrl: skin.icon,
                ),
              null => WidgetSkin(
                  name: 'New skin',
                  vp: offer.vp,
                  tierArgb: fallbackColor,
                  starred: false,
                  thumb: '${offer.offerId.value}.png',
                ),
            },
        ],
      ),
  };
}

final _random = Random();

Future<void> writeShopWidget({
  required String filesDir,
  required WidgetSnapshot snapshot,
  required Dio dio,
  required Future<void> Function() redraw,
}) async {
  try {
    final thumbsDir = Directory('$filesDir/widget_thumbs');
    final needed = <String, String>{
      for (final s in snapshot.skins) s.thumb: ?s.imageUrl,
    };
    if (needed.isNotEmpty) {
      await thumbsDir.create(recursive: true);
      await Future.wait([
        for (final MapEntry(key: thumb, value: url) in needed.entries)
          _ensureThumb(File('${thumbsDir.path}/$thumb'), url, dio),
      ]);
    }

    final keep = {for (final s in snapshot.skins) s.thumb};
    if (await thumbsDir.exists()) {
      await for (final entity in thumbsDir.list()) {
        if (entity is File && !keep.contains(_basename(entity.path))) {
          try {
            await entity.delete();
          } on Object {
            // Best effort.
          }
        }
      }
    }

    await JsonFile(File('$filesDir/widget_shop.json')).update((_) => snapshot.toJson());

    try {
      await redraw();
    } on MissingPluginException {
      // Native handler is added in a later PR.
    } on PlatformException {
      // Best effort.
    }
  } on Object {
    // Best effort: never throw.
  }
}

Future<void> _ensureThumb(File target, String url, Dio dio) async {
  if (await target.exists()) return;
  File? tmp;
  try {
    final res = await dio.get<List<int>>(url, options: Options(responseType: ResponseType.bytes));
    final bytes = res.data;
    if (bytes == null || bytes.isEmpty) return;
    tmp = File('${target.path}.${_random.nextInt(1 << 32)}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(target.path);
  } on Object {
    if (tmp != null) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } on Object {
        // Best effort.
      }
    }
  }
}

String _basename(String path) => path.split(RegExp(r'[/\\]')).last;

final shopWidgetRedrawProvider = Provider<Future<void> Function()>((ref) => updateShopWidget);

final _widgetWriteQueueProvider = Provider<_WriteQueue>((ref) {
  final queue = _WriteQueue();
  ref.onDispose(queue.dispose);
  return queue;
});

class _WriteQueue {
  Future<void> _last = Future.value();
  bool _disposed = false;

  void dispose() => _disposed = true;

  Future<void> enqueue(Future<void> Function() task) {
    final next = _last.then((_) => _disposed ? Future<void>.value() : task());
    _last = next.then((_) {}, onError: (Object _) {});
    return next;
  }
}

final shopWidgetProvider = Provider<void>((ref) {
  final session = ref.watch(authProvider);
  final filesDir = ref.watch(filesDirProvider);
  final dio = ref.watch(dioProvider);
  final redraw = ref.watch(shopWidgetRedrawProvider);
  final queue = ref.watch(_widgetWriteQueueProvider);

  final WidgetSnapshot snapshot;
  if (session is! SignedIn) {
    snapshot = widgetSnapshot(session: session, shop: null, wishlist: const {}, catalog: null);
  } else {
    final shopAsync = ref.watch(shopProvider);
    final wishlist = ref.watch(wishlistProvider.select((w) => w.value));
    final catalog = ref.watch(catalogProvider.select((c) => c.value));
    if (wishlist == null || catalog == null || shopAsync.isLoading) return;
    final shop = shopAsync.value;
    if (shop == null && shopAsync is! AsyncData<Shop?>) return;
    snapshot = widgetSnapshot(session: session, shop: shop, wishlist: wishlist, catalog: catalog);
  }

  unawaited(queue.enqueue(() => writeShopWidget(
        filesDir: filesDir,
        snapshot: snapshot,
        dio: dio,
        redraw: redraw,
      )));
});
