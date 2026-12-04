import 'dart:convert';
import 'dart:io';
import 'dart:math';

/// One cached API response, tagged with whose it is and when it stops being valid.
/// A null [expiresAt] keeps it until a manual refresh replaces it.
final class CacheEntry {
  const CacheEntry({required this.owner, required this.fetchedAt, required this.expiresAt, required this.data});

  /// The PUUID the data belongs to, so a different account never sees it.
  final String owner;
  final DateTime fetchedAt;
  final DateTime? expiresAt;
  final Object? data;
}

/// A single JSON file holding one [CacheEntry]. Writes are atomic (temp file + rename).
class JsonCache {
  JsonCache(this.file);
  final File file;

  Future<CacheEntry?> read() async {
    try {
      final j = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return CacheEntry(
        owner: j['owner'] as String,
        fetchedAt: DateTime.parse(j['fetchedAt'] as String),
        expiresAt: switch (j['expiresAt']) { final String s => DateTime.parse(s), _ => null },
        data: j['data'],
      );
    } on Object {
      return null; // missing or corrupt: treated as a cache miss
    }
  }

  Future<void> write(CacheEntry e) => writeJsonAtomically(file, {
        'owner': e.owner,
        'fetchedAt': e.fetchedAt.toIso8601String(),
        'expiresAt': e.expiresAt?.toIso8601String(),
        'data': e.data,
      });

  Future<void> clear() async {
    if (await file.exists()) await file.delete();
  }
}

/// A local JSON file that the app keeps updating (wishlist, shop history, alert settings).
///
/// Each update starts from what is on disk, so a write from the background check is never lost, and updates run
/// one at a time, so two quick ones never race on the temp file.
class JsonFile {
  JsonFile(this.file);
  final File file;
  Future<void> _last = Future.value();

  /// The file's JSON, or null when it is missing or corrupt.
  Future<Object?> read() async {
    try {
      return jsonDecode(await file.readAsString());
    } on Object {
      return null;
    }
  }

  /// Writes `change(current contents)`, skipping the write when nothing changed.
  Future<void> update(Object? Function(Object? current) change) {
    final run = _last.then((_) async {
      final before = await read();
      final after = change(before);
      if (jsonEncode(after) != jsonEncode(before)) await writeJsonAtomically(file, after);
    });
    _last = run.then((_) {}, onError: (Object _) {});
    return run;
  }
}

final _random = Random();

/// Writes [json] to [file] via a unique sibling temp file and rename.
///
/// The temp name is unique per write, so two writers (the app and the background check run in separate
/// isolates) never write into each other's temp file.
Future<void> writeJsonAtomically(File file, Object? json) async {
  await file.parent.create(recursive: true);
  final tmp = File('${file.path}.${_random.nextInt(1 << 32)}.tmp');
  await tmp.writeAsString(jsonEncode(json), flush: true);
  await tmp.rename(file.path);
}
