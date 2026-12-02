import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every Riot pd path the app called in v0.3.2. v0.4.0 adds no endpoint (PRD section 1), so a new path here
/// needs a decision, not just a test update. `*` stands for an interpolated value.
const _v032Endpoints = {
  '/account-xp/v1/players/{puuid}',
  '/match-details/v1/matches/*',
  '/match-history/v1/history/{puuid}',
  '/mmr/v1/players/{puuid}',
  '/personalization/v3/players/{puuid}/playerloadout',
  '/store/v1/entitlements/{puuid}/*',
  '/store/v1/entitlements/{puuid}/f85cb6f7-33e5-4dc8-b609-ec7212301948',
  '/store/v1/offers/',
  '/store/v1/wallet/{puuid}',
  '/store/v3/storefront/{puuid}',
};

/// A quoted string that starts like a pd path: `/<service>/v<n>/...`.
final _pathLiteral = RegExp(r"""['"](/[a-z-]+/v\d+/[^'"]*)['"]""");

String _normalize(String path) =>
    path.split('?').first.replaceAll(RegExp(r'\$\{[^}]*\}|\$[A-Za-z_][A-Za-z0-9_.]*'), '*');

void main() {
  test('lib/ calls only the Riot endpoints v0.3.2 called', () {
    final found = <String, String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final m in _pathLiteral.allMatches(f.readAsStringSync())) {
        found[_normalize(m.group(1)!)] = f.path;
      }
    }
    final added = {for (final e in found.entries) if (!_v032Endpoints.contains(e.key)) e.key: e.value};
    expect(added, isEmpty, reason: 'new Riot endpoints');
    expect(found.keys.toSet(), _v032Endpoints, reason: 'an endpoint left the allowlist; drop it from the list');
  });

  test('the home screen widget has no network code', () {
    final files = Directory('android/app/src/main/kotlin')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('ShopWidgetProvider.kt'));
    for (final f in files) {
      expect(f.readAsStringSync(), isNot(matches(RegExp(r'https?://|URL\(|Socket|HttpURLConnection|okhttp'))),
          reason: f.path);
    }
  });
}
