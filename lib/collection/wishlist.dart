import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../catalog/model.dart';
import '../common/json_cache.dart';
import '../common/providers.dart';

/// Skins the player wants. Device-wide rather than per account, so it survives sign-out. Local only.
final wishlistProvider = AsyncNotifierProvider<WishlistController, Set<SkinId>>(WishlistController.new);

class WishlistController extends AsyncNotifier<Set<SkinId>> {
  late final _file = JsonFile(File('${ref.read(filesDirProvider)}/wishlist.json'));

  @override
  Future<Set<SkinId>> build() async => switch (await _file.read()) {
        final List<Object?> ids => {for (final id in ids) if (id is String) SkinId(id)},
        _ => const {},
      };

  /// Stars or unstars [id] and saves at once.
  Future<void> toggle(SkinId id) async {
    final current = state.value ?? await future;
    final next = current.contains(id) ? ({...current}..remove(id)) : {...current, id};
    state = AsyncData(next);
    await _file.update((_) => [for (final s in next) s.value]..sort());
  }
}
