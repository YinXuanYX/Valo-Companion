import 'dart:convert';
import 'dart:io';

/// One cached API response, tagged with whose it is and when it stops being valid.
final class CacheEntry {
  const CacheEntry({required this.owner, required this.fetchedAt, required this.expiresAt, required this.data});

  /// The PUUID the data belongs to, so a different account never sees it.
  final String owner;
  final DateTime fetchedAt, expiresAt;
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
        expiresAt: DateTime.parse(j['expiresAt'] as String),
        data: j['data'],
      );
    } on Object {
      return null; // missing or corrupt: treated as a cache miss
    }
  }

  Future<void> write(CacheEntry e) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'owner': e.owner,
      'fetchedAt': e.fetchedAt.toIso8601String(),
      'expiresAt': e.expiresAt.toIso8601String(),
      'data': e.data,
    }), flush: true);
    await tmp.rename(file.path);
  }

  Future<void> clear() async {
    if (await file.exists()) await file.delete();
  }
}
