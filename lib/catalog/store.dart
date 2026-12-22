import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:dio/dio.dart';

import 'model.dart';
import 'parse.dart';

/// Caches the catalog as one pruned JSON file per endpoint plus `meta.json`.
///
/// `meta.json` is written last and deleted first, so a crash mid-write leaves "no catalog" (next launch
/// re-syncs) rather than a mix of two patches.
class CatalogStore {
  CatalogStore(this.dir, this._dio, {DateTime Function()? clock, this.isMetered}) : _clock = clock ?? DateTime.now;

  final Directory dir;
  final Dio _dio;
  final DateTime Function() _clock;
  final Future<bool> Function()? isMetered;
  Future<Catalog?>? _inFlight;
  bool _inFlightForced = false;
  bool _inFlightAllowMetered = false;

  /// Re-download even on the same patch after this long, in case valorant-api.com corrected or added data
  /// without a new manifest.
  static const maxAge = Duration(days: 7);
  static const _base = 'https://valorant-api.com';
  static final _random = Random();

  File _file(String name) => File('${dir.path}/$name.json');
  File get _meta => _file('meta');

  Uri _uri(String path, Map<String, String> extra) {
    final u = Uri.parse('$_base$path');
    return u.replace(queryParameters: {...u.queryParameters, ...extra});
  }

  /// The cached catalog, or null when no complete, readable cache exists.
  Future<Catalog?> load() async {
    try {
      final meta = await _meta.readAsString();
      final bodies = {for (final n in catalogEndpoints.keys) n: await _file(n).readAsString()};
      return await _parseCachedInIsolate(meta, bodies);
    } on Object {
      return null; // missing or corrupt: the next sync rewrites it
    }
  }

  /// Asks `/v1/version` for the live patch past the CDN cache, then downloads the catalog when that patch
  /// differs from the cache, the cache is older than [maxAge] (on unmetered Wi-Fi unless [allowMetered]), or
  /// [force] is set.
  /// Returns the new catalog, or null when the cache is already current.
  /// Concurrent calls coalesce so only one download writes to disk at a time.
  /// Throws on any network or parse failure, leaving the cache untouched.
  Future<Catalog?> sync({bool force = false, bool allowMetered = false}) async {
    while (_inFlight != null) {
      final running = _inFlight!;
      final covers = (!force || _inFlightForced) && (!allowMetered || _inFlightAllowMetered);
      if (covers) return running;
      final result = await running.then<Catalog?>((c) => c, onError: (Object _) => null);
      if (result != null) return result;
    }
    _inFlightForced = force;
    _inFlightAllowMetered = allowMetered;
    late final Future<Catalog?> run;
    run = _runSync(force: force, allowMetered: allowMetered).whenComplete(() {
      if (identical(_inFlight, run)) {
        _inFlight = null;
        _inFlightForced = false;
        _inFlightAllowMetered = false;
      }
    });
    _inFlight = run;
    return run;
  }

  Future<Catalog?> _runSync({required bool force, required bool allowMetered}) async {
    final version = (await _dio.getUri<Map<String, dynamic>>(
      _uri('/v1/version', {'cb': '${_random.nextInt(1 << 32)}'}),
    )).data!['data'] as Map<String, dynamic>;
    final manifestId = version['manifestId'] as String;
    final clientVersion = version['riotClientVersion'] as String;
    final (cachedManifest, syncedAt) = await _cachedMeta();
    final fresh = syncedAt != null && _clock().difference(syncedAt) < maxAge;
    if (!force && manifestId == cachedManifest) {
      if (fresh) return null;
      // Same patch past maxAge is non-urgent: wait for Wi-Fi unless the user pulled to refresh.
      if (!allowMetered && isMetered != null && await isMetered!()) return null;
    }

    // Cold valorant-api.com responses took 8-18 s in P0, so allow a long read.
    final bodies = Map.fromEntries(await Future.wait(catalogEndpoints.entries.map((e) async {
      final r = await _dio.getUri<String>(
        _uri(e.value, {'v': manifestId}),
        options: Options(responseType: ResponseType.plain, receiveTimeout: const Duration(seconds: 60)),
      );
      return MapEntry(e.key, r.data!);
    })));
    final (catalog, pruned) = await _parseLiveInIsolate(manifestId, clientVersion, bodies);

    await dir.create(recursive: true);
    if (await _meta.exists()) await _meta.delete();
    for (final e in pruned.entries) {
      await _writeAtomically(_file(e.key), e.value);
    }
    await _writeAtomically(_meta, jsonEncode({
      'manifestId': manifestId,
      'clientVersion': clientVersion,
      'syncedAt': _clock().toIso8601String(),
    }));
    return catalog;
  }

  Future<(String?, DateTime?)> _cachedMeta() async {
    try {
      final m = jsonDecode(await _meta.readAsString()) as Map;
      return (m['manifestId'] as String?, DateTime.tryParse(m['syncedAt'] as String? ?? ''));
    } on Object {
      return (null, null);
    }
  }

  /// Deletes the cached catalog ("Clear asset cache"); the next load re-downloads it.
  Future<void> clear() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  static Future<void> _writeAtomically(File f, String contents) async {
    final tmp = File('${f.path}.${_random.nextInt(1 << 32)}.tmp');
    await tmp.writeAsString(contents, flush: true);
    await tmp.rename(f.path);
  }
}

// Isolates start only from these top-level functions. A closure created inside a CatalogStore method shares
// its variable context with sibling closures that use `_dio`, so it would try to copy the Dio (and its native
// HttpClient) into the new isolate and fail with "Illegal argument in isolate message".
Future<(Catalog, Map<String, String>)> _parseLiveInIsolate(
        String manifestId, String clientVersion, Map<String, String> bodies) =>
    Isolate.run(() => _parseLive(manifestId, clientVersion, bodies));

Future<Catalog> _parseCachedInIsolate(String meta, Map<String, String> bodies) =>
    Isolate.run(() => _parseCached(meta, bodies));

(Catalog, Map<String, String>) _parseLive(String manifestId, String clientVersion, Map<String, String> bodies) {
  final data = {
    for (final e in bodies.entries) e.key: prune((jsonDecode(e.value) as Map<String, dynamic>)['data']) as List<dynamic>,
  };
  return (
    parseCatalog(manifestId: manifestId, clientVersion: clientVersion, data: data),
    {for (final e in data.entries) e.key: jsonEncode(e.value)},
  );
}

Catalog _parseCached(String meta, Map<String, String> bodies) {
  final m = jsonDecode(meta) as Map<String, dynamic>;
  return parseCatalog(
    manifestId: m['manifestId'] as String,
    clientVersion: m['clientVersion'] as String,
    data: {for (final e in bodies.entries) e.key: jsonDecode(e.value) as List<dynamic>},
  );
}
