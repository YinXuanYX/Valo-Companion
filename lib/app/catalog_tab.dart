import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import '../catalog/providers.dart';
import 'diag.dart';
import 'images.dart';
import 'skin_inspector.dart';

/// P2: a plain, offline-capable list of every skin. Search, filters and art arrive in P9.
class CatalogTab extends ConsumerWidget {
  const CatalogTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return switch (ref.watch(catalogProvider)) {
      AsyncData(:final value) => _SkinList(value),
      AsyncError(:final error) => Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text("Couldn't download the skin catalog.\nCheck your connection.", textAlign: TextAlign.center),
            if (diagEnabled) Text('$error'.split('\n').first, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            FilledButton(onPressed: () => ref.invalidate(catalogProvider), child: const Text('Retry')),
          ]),
        ),
      _ => const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Downloading skin catalog…'),
          ]),
        ),
    };
  }
}

class _SkinList extends StatefulWidget {
  const _SkinList(this.catalog);
  final Catalog catalog;

  @override
  State<_SkinList> createState() => _SkinListState();
}

class _SkinListState extends State<_SkinList> {
  late List<Skin> _skins;

  @override
  void initState() {
    super.initState();
    _skins = _sorted(widget.catalog);
    recordProbe('cat');
  }

  @override
  void didUpdateWidget(_SkinList old) {
    super.didUpdateWidget(old);
    if (!identical(old.catalog, widget.catalog)) _skins = _sorted(widget.catalog);
  }

  static List<Skin> _sorted(Catalog c) =>
      c.skins.values.where((s) => s.kind != SkinKind.randomFavorite).toList()..sort((a, b) => a.name.compareTo(b.name));

  @override
  Widget build(BuildContext context) {
    final weapons = widget.catalog.weapons;
    return ListView.builder(
      itemCount: _skins.length + 1,
      itemExtent: 72,
      itemBuilder: (context, i) {
        if (i == 0) {
          return ListTile(title: Text('${_skins.length} skins', style: Theme.of(context).textTheme.titleMedium));
        }
        final s = _skins[i - 1];
        final tier = s.tier;
        return ListTile(
          dense: true,
          onTap: () => showSkinInspector(context, s, widget.catalog),
          leading: SkinImage(s.icon, width: 96, height: 48),
          title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(weapons[s.weapon]?.name ?? ''),
          trailing: Text(
            tier?.name ?? 'Standard',
            style: TextStyle(color: tier == null ? null : Color(tier.argb), fontWeight: FontWeight.w600),
          ),
        );
      },
    );
  }
}
