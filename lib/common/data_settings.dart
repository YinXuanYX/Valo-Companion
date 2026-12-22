import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'json_cache.dart';
import 'providers.dart';

/// Device-wide data-saver and offline asset pack preferences, stored in `data_settings.json`.
final class DataSettings {
  const DataSettings({
    this.offlinePackEnabled = false,
    this.includeVariants = false,
    this.warnVideoOnCellular = true,
  });

  /// Opt-in to keeping the core image pack cached on Wi-Fi (including automatic deltas on new patches).
  final bool offlinePackEnabled;

  /// Also cache extra skin chroma renders and swatches as part of the offline pack.
  final bool includeVariants;

  /// Ask before streaming an uncached skin preview video on mobile data.
  final bool warnVideoOnCellular;

  DataSettings copyWith({
    bool? offlinePackEnabled,
    bool? includeVariants,
    bool? warnVideoOnCellular,
  }) =>
      DataSettings(
        offlinePackEnabled: offlinePackEnabled ?? this.offlinePackEnabled,
        includeVariants: includeVariants ?? this.includeVariants,
        warnVideoOnCellular: warnVideoOnCellular ?? this.warnVideoOnCellular,
      );

  Map<String, Object?> toJson() => {
        'offlinePackEnabled': offlinePackEnabled,
        'includeVariants': includeVariants,
        'warnVideoOnCellular': warnVideoOnCellular,
      };

  static DataSettings fromJson(Object? json) {
    final j = json is Map ? json : const <Object?, Object?>{};
    return DataSettings(
      offlinePackEnabled: j['offlinePackEnabled'] == true,
      includeVariants: j['includeVariants'] == true,
      warnVideoOnCellular: j['warnVideoOnCellular'] != false,
    );
  }
}

final dataSettingsProvider = AsyncNotifierProvider<DataSettingsController, DataSettings>(DataSettingsController.new);

class DataSettingsController extends AsyncNotifier<DataSettings> {
  late final _file = JsonFile(File('${ref.read(filesDirProvider)}/data_settings.json'));

  @override
  Future<DataSettings> build() async => DataSettings.fromJson(await _file.read());

  Future<void> setOfflinePackEnabled(bool on) => _update((s) => s.copyWith(offlinePackEnabled: on));

  Future<void> setIncludeVariants(bool on) => _update((s) => s.copyWith(includeVariants: on));

  Future<void> setWarnVideoOnCellular(bool on) => _update((s) => s.copyWith(warnVideoOnCellular: on));

  Future<void> _update(DataSettings Function(DataSettings) change) async {
    late DataSettings next;
    await _file.update((json) => (next = change(DataSettings.fromJson(json))).toJson());
    if (ref.mounted) state = AsyncData(next);
  }
}
