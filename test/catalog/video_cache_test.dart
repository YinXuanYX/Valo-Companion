import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/catalog/video_cache.dart';

import '../support/temp_dir.dart';

class _BytesAdapter implements HttpClientAdapter {
  _BytesAdapter(this.payloads, {this.delay = Duration.zero});
  final Map<String, Uint8List> payloads;
  final Duration delay;
  final requests = <String>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final url = options.uri.toString();
    requests.add(url);
    if (delay > Duration.zero) {
      await Future.any<void>([Future<void>.delayed(delay), ?cancelFuture]);
      if (options.cancelToken?.isCancelled ?? false) {
        throw DioException.requestCancelled(requestOptions: options, reason: 'cancelled');
      }
    }
    final bytes = payloads[url];
    if (bytes == null) return ResponseBody.fromString('not found', 404);
    return ResponseBody.fromBytes(
      bytes,
      200,
      headers: {
        Headers.contentLengthHeader: ['${bytes.length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('video_cache_test'));
  tearDown(() => deleteTempDir(dir));

  test('downloads once, serves replays from disk with zero HTTP, and clears cleanly', () async {
    const url = 'https://videos.test/reaver_lvl4.mp4';
    final payload = Uint8List.fromList(List.generate(1200, (i) => i % 256));
    final adapter = _BytesAdapter({url: payload});
    final dio = Dio()..httpClientAdapter = adapter;
    final cache = VideoCache(dir, maxBytes: 5000);

    expect(await cache.cachedFile(url), isNull);
    var lastProgress = (0, 0);
    final file1 = await cache.fetch(url, dio: dio, onProgress: (r, t) => lastProgress = (r, t));
    expect(file1.readAsBytesSync(), payload);
    expect(lastProgress, (1200, 1200));
    expect(adapter.requests, [url]);
    expect(await cache.totalBytes(), 1200);

    // Second fetch hits local cache with 0 network calls.
    final file2 = await cache.fetch(url, dio: dio);
    expect(file2.path, file1.path);
    expect(adapter.requests, [url]);

    await cache.clear();
    expect(await cache.totalBytes(), 0);
    expect(await cache.cachedFile(url), isNull);
  });

  test('LRU eviction drops the least recently played clip when maxBytes is exceeded', () async {
    const u1 = 'https://videos.test/1.mp4';
    const u2 = 'https://videos.test/2.mp4';
    const u3 = 'https://videos.test/3.mp4';
    final adapter = _BytesAdapter({
      u1: Uint8List(1000),
      u2: Uint8List(1000),
      u3: Uint8List(1000),
    });
    final dio = Dio()..httpClientAdapter = adapter;
    var now = DateTime.utc(2026, 12, 1, 10, 0, 0);
    final cache = VideoCache(dir, maxBytes: 2000, clock: () => now);

    await cache.fetch(u1, dio: dio);
    now = now.add(const Duration(minutes: 1));
    await cache.fetch(u2, dio: dio);

    // Touch u1 so u2 becomes the least recently used clip.
    now = now.add(const Duration(minutes: 1));
    expect(await cache.cachedFile(u1), isNotNull);

    // Adding u3 pushes total to 3000 > 2000, evicting u2 while keeping u1 and u3.
    now = now.add(const Duration(minutes: 1));
    await cache.fetch(u3, dio: dio);

    expect(await cache.totalBytes(), 2000);
    expect(await cache.cachedFile(u1), isNotNull);
    expect(await cache.cachedFile(u2), isNull);
    expect(await cache.cachedFile(u3), isNotNull);
  });

  test('cancelling an in-flight download leaves no .mp4 or .tmp file behind', () async {
    const url = 'https://videos.test/slow.mp4';
    final adapter = _BytesAdapter({url: Uint8List(500)}, delay: const Duration(milliseconds: 80));
    final dio = Dio()..httpClientAdapter = adapter;
    final cache = VideoCache(dir, maxBytes: 5000);
    final cancel = CancelToken();

    final future = cache.fetch(url, dio: dio, cancelToken: cancel);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    cancel.cancel('closed');
    await expectLater(future, throwsA(isA<DioException>()));
    expect(await cache.cachedFile(url), isNull);
    expect(dir.existsSync() ? dir.listSync() : const <FileSystemEntity>[], isEmpty);
  });
}
