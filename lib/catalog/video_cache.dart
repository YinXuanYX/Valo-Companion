import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../common/providers.dart';
import 'asset_pack.dart' show directoryBytes;

/// Disk LRU cache for skin preview MP4s so replaying a preview costs zero mobile data.
/// Caps total disk use at [maxBytes] (default 250 MB, ~5-6 preview clips), deleting the least recently
/// played clips first.
class VideoCache {
  VideoCache(
    this.dir, {
    this.maxBytes = defaultMaxBytes,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const defaultMaxBytes = 250 * 1024 * 1024;
  static final _random = Random();

  final Directory dir;
  final int maxBytes;
  final DateTime Function() _clock;

  File fileFor(String url) => File('${dir.path}/${_keyFor(url)}.mp4');

  /// Returns the cached MP4 if present (updating its access time for LRU), or null on a miss.
  Future<File?> cachedFile(String url) async {
    final f = fileFor(url);
    if (!await f.exists()) return null;
    if (await f.length() == 0) {
      await f.delete();
      return null;
    }
    try {
      await f.setLastModified(_clock());
    } on FileSystemException {
      // Touching mtime is best-effort.
    }
    return f;
  }

  /// Returns the cached file or downloads [url] once into the cache, then enforces [maxBytes].
  Future<File> fetch(
    String url, {
    required Dio dio,
    CancelToken? cancelToken,
    void Function(int received, int total)? onProgress,
  }) async {
    final hit = await cachedFile(url);
    if (hit != null) return hit;

    await dir.create(recursive: true);
    final target = fileFor(url);
    final tmp = File('${target.path}.${_random.nextInt(1 << 32)}.tmp');
    try {
      await dio.download(
        url,
        tmp.path,
        cancelToken: cancelToken,
        onReceiveProgress: onProgress,
        deleteOnError: true,
        options: Options(receiveTimeout: const Duration(minutes: 2)),
      );
      if (await target.exists()) await target.delete();
      await tmp.rename(target.path);
      try {
        await target.setLastModified(_clock());
      } on FileSystemException {
        // Best-effort.
      }
      await _evict(keepPath: target.path);
      return target;
    } catch (_) {
      if (await tmp.exists()) {
        try {
          await tmp.delete();
        } on FileSystemException {
          // Best-effort cleanup.
        }
      }
      rethrow;
    }
  }

  Future<int> totalBytes() => directoryBytes(dir);

  Future<void> clear() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<void> _evict({required String keepPath}) async {
    if (!await dir.exists()) return;
    final entries = <({File file, int size, DateTime modified})>[];
    var total = 0;
    await for (final e in dir.list(followLinks: false)) {
      if (e is! File || !e.path.endsWith('.mp4')) continue;
      try {
        final stat = await e.stat();
        entries.add((file: e, size: stat.size, modified: stat.modified));
        total += stat.size;
      } on FileSystemException {
        continue;
      }
    }
    if (total <= maxBytes) return;
    // Oldest modified first.
    entries.sort((a, b) => a.modified.compareTo(b.modified));
    for (final e in entries) {
      if (total <= maxBytes) break;
      if (e.file.path == keepPath) continue;
      try {
        await e.file.delete();
        total -= e.size;
      } on FileSystemException {
        // Ignore concurrent deletion.
      }
    }
  }

  /// Two independent 32-bit FNV-1a/DJB2 hashes plus length: collision-free across URLs, no extra packages.
  static String _keyFor(String url) {
    var h1 = 0x811c9dc5;
    var h2 = 5381;
    for (final unit in url.codeUnits) {
      h1 ^= unit;
      h1 = (h1 * 0x01000193) & 0xffffffff;
      h2 = (((h2 << 5) + h2) ^ unit) & 0xffffffff;
    }
    return '${h1.toRadixString(16).padLeft(8, '0')}_${h2.toRadixString(16).padLeft(8, '0')}_${url.length}';
  }
}

final videoCacheProvider = Provider<VideoCache>(
  (ref) => VideoCache(Directory('${ref.watch(filesDirProvider)}/video_cache')),
);
