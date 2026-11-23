// Builds test/fixtures/riot/storefront.json from a real storefront v3 response.
//
//   dart run tool/trim_storefront_fixture.dart <storefront.json>
//
// Keeps the sections the app reads (daily offers, featured bundles, Night Market when present) and drops the
// accessory and plugin stores. The response holds offer ids and prices only, no tokens.
import 'dart:convert';
import 'dart:io';

const _keep = {'SkinsPanelLayout', 'FeaturedBundle', 'BonusStore'};

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/trim_storefront_fixture.dart <storefront.json>');
    exit(64);
  }
  final full = jsonDecode(File(args[0]).readAsStringSync()) as Map<String, dynamic>;
  final trimmed = {for (final e in full.entries) if (_keep.contains(e.key)) e.key: e.value};
  final out = File('test/fixtures/riot/storefront.json')..parent.createSync(recursive: true);
  out.writeAsStringSync(const JsonEncoder.withIndent(' ').convert(trimmed));
  stdout.writeln('kept ${trimmed.keys.join(', ')} -> ${out.lengthSync()} bytes');
}
