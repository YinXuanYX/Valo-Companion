import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../catalog/providers.dart';
import '../common/diag_log.dart';
import '../platform.dart';
import 'client.dart';
import 'errors.dart';

final riotClientProvider = Provider<RiotClient>((ref) {
  final dio = ref.watch(dioProvider);
  String? version = ref.read(catalogProvider).value?.clientVersion;
  return RiotClient(
    dio: dio,
    tokens: ({required force}) {
      final auth = ref.read(authProvider.notifier);
      return force ? auth.forceRefresh() : auth.tokens();
    },
    account: () => switch (ref.read(authProvider)) {
      SignedIn(:final account) => account,
      _ => throw const SessionExpired(),
    },
    onResponse: diagLogEnabled ? _saveDiag : null,
    clientVersion: ({required refresh}) async {
      if (refresh || version == null) version = await _liveClientVersion(dio);
      return version!;
    },
  );
});

/// DIAG only: saves each Riot payload as `/sdcard/Android/data/<pkg>/files/diag/<path>.json` so parsers can be
/// checked against real data with `adb pull` (this phone blocks logcat; release builds aren't debuggable).
Future<void> _saveDiag(String path, String body) async {
  final dir = await externalFilesDir();
  if (dir == null) return;
  final name = path.replaceAll(RegExp(r'[^A-Za-z0-9{}]+'), '_').replaceAll(RegExp(r'^_|_$'), '');
  final f = File('$dir/diag/$name.json');
  await f.parent.create(recursive: true);
  await f.writeAsString(body);
}

/// The live patch's client version. Riot rejects requests with a stale one after a patch.
Future<String> _liveClientVersion(Dio dio) async {
  final Response<Map<String, dynamic>> r;
  try {
    r = await dio.get<Map<String, dynamic>>('https://valorant-api.com/v1/version');
  } on DioException catch (e) {
    throw RiotNetworkError(e.type.name);
  }
  return (r.data!['data'] as Map<String, dynamic>)['riotClientVersion'] as String;
}
