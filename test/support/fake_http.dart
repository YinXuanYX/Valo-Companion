import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Serves canned responses by URL path and records every path requested.
class FakeHttp implements HttpClientAdapter {
  FakeHttp(this.routes) {
    _open.add(this);
  }

  /// Like the real adapter's native HttpClient, this can't be sent to another isolate. It makes tests fail
  /// if code accidentally captures the Dio (or anything holding it) in an `Isolate.run` closure.
  final _unsendable = RawReceivePort();
  static final _open = <FakeHttp>[];

  /// Call from tearDown so the open ports don't keep the test isolate alive.
  static void closeAll() {
    for (final f in _open) {
      f._unsendable.close();
    }
    _open.clear();
  }

  /// Path -> (status, JSON body). Unknown paths return 404.
  final Map<String, (int, String)> routes;

  /// Path -> responses served in order before falling back to [routes] (e.g. a 401, then a 200).
  final sequences = <String, List<(int, String)>>{};

  final requests = <String>[];
  final sent = <RequestOptions>[];

  Dio dio() => Dio()..httpClientAdapter = this;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancel) async {
    requests.add(options.uri.path);
    sent.add(options);
    final queued = sequences[options.uri.path];
    final (status, body) = (queued != null && queued.isNotEmpty ? queued.removeAt(0) : null) ??
        routes[options.uri.path] ??
        (404, '{}');
    return ResponseBody.fromString(body, status, headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    });
  }

  @override
  void close({bool force = false}) {}
}

/// The trimmed real valorant-api.com payloads in test/fixtures/valapi, keyed by API path.
Map<String, (int, String)> valapiRoutes({String manifestId = 'M1'}) => {
      '/v1/version': (
        200,
        jsonEncode({
          'status': 200,
          'data': {'manifestId': manifestId, 'riotClientVersion': 'release-13.10-shipping-18-5893614'},
        }),
      ),
      for (final (name, path) in [
        ('weapons', '/v1/weapons'),
        ('contenttiers', '/v1/contenttiers'),
        ('bundles', '/v1/bundles'),
        ('buddies', '/v1/buddies'),
        ('playercards', '/v1/playercards'),
        ('sprays', '/v1/sprays'),
        ('playertitles', '/v1/playertitles'),
      ])
        path: (200, File('test/fixtures/valapi/$name.json').readAsStringSync()),
    };
