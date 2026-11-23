import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../catalog/model.dart';
import '../owned/model.dart';
import 'images.dart';

/// Detail sheet for one skin: chroma swatches, upgrade levels and preview videos (PRD FR-1.5 / FR-4.4).
/// With [owned], locked levels and variants are marked (PRD Feature 3 acceptance).
Future<void> showSkinInspector(BuildContext context, Skin skin, Catalog catalog, {int? priceVp, OwnedSkin? owned}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      maxChildSize: 0.95,
      builder: (_, scroll) =>
          _Inspector(skin: skin, catalog: catalog, priceVp: priceVp, owned: owned, scroll: scroll),
    ),
  );
}

class _Inspector extends StatefulWidget {
  const _Inspector({
    required this.skin,
    required this.catalog,
    required this.priceVp,
    required this.owned,
    required this.scroll,
  });
  final Skin skin;
  final Catalog catalog;
  final int? priceVp;
  final OwnedSkin? owned;
  final ScrollController scroll;

  @override
  State<_Inspector> createState() => _InspectorState();
}

class _InspectorState extends State<_Inspector> {
  int _chroma = 0;
  String? _video;

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    final chroma = skin.chromas.elementAtOrNull(_chroma);
    final tier = skin.tier;
    final text = Theme.of(context).textTheme;
    return ListView(controller: widget.scroll, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
      Text(skin.name, style: text.headlineSmall),
      Text(
        [
          widget.catalog.weapons[skin.weapon]?.name ?? '',
          tier?.name ?? 'Standard',
          if (widget.priceVp != null) '${widget.priceVp} VP',
        ].join(' · '),
        style: text.bodyMedium?.copyWith(color: tier == null ? null : Color(tier.argb)),
      ),
      const SizedBox(height: 12),
      if (_video case final url?)
        _VideoView(url, key: ValueKey(url))
      else
        SkinImage(chroma?.render ?? chroma?.icon ?? skin.icon, width: double.infinity, height: 180),
      if (skin.chromas.length > 1) ...[
        const SizedBox(height: 16),
        Text('Variants', style: text.titleMedium),
        const SizedBox(height: 8),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final (i, c) in skin.chromas.indexed)
            GestureDetector(
              onTap: () => setState(() {
                _chroma = i;
                _video = null;
              }),
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: i == _chroma ? Theme.of(context).colorScheme.primary : Colors.transparent,
                    width: 2,
                  ),
                ),
                child: Stack(alignment: Alignment.center, children: [
                  Opacity(
                    opacity: _locked(c) ? 0.35 : 1,
                    child: ClipOval(child: SkinImage(c.swatch ?? c.icon, width: 40, height: 40)),
                  ),
                  if (_locked(c)) const Icon(Icons.lock, size: 18),
                ]),
              ),
            ),
        ]),
        if (chroma?.video != null)
          TextButton.icon(
            onPressed: () => setState(() => _video = chroma.video),
            icon: const Icon(Icons.play_circle_outline),
            label: Text('Preview ${chroma!.name}'),
          ),
      ],
      const SizedBox(height: 16),
      Text('Levels', style: text.titleMedium),
      for (final (i, l) in skin.levels.indexed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(radius: 14, child: Text('${i + 1}')),
          title: Text(_levelLabel(l.name, skin.name, i)),
          subtitle: widget.owned == null ? null : Text(widget.owned!.ownsLevel(l) ? 'Unlocked' : 'Locked'),
          trailing: l.video == null
              ? null
              : IconButton(
                  icon: Icon(_video == l.video ? Icons.stop_circle_outlined : Icons.play_circle_outline),
                  onPressed: () => setState(() => _video = _video == l.video ? null : l.video),
                ),
        ),
    ]);
  }

  bool _locked(SkinChroma c) => widget.owned != null && !widget.owned!.ownsChroma(c);

  /// Level names repeat the skin name ("Reaver Vandal Level 2"); show just what's new.
  static String _levelLabel(String level, String skin, int index) {
    final rest = level.replaceFirst(skin, '').trim();
    return index == 0 ? 'Base' : (rest.isEmpty ? level : rest);
  }
}

/// Plays one preview MP4 with sound (mute button in the corner), looping, sized to its aspect ratio. Disposed when the sheet or the selection changes.
class _VideoView extends StatefulWidget {
  const _VideoView(this.url, {super.key});
  final String url;

  @override
  State<_VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends State<_VideoView> {
  late final VideoPlayerController _c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
  bool _failed = false;
  bool _muted = false;

  @override
  void initState() {
    super.initState();
    _c.initialize().then((_) {
      if (!mounted) return;
      _c
        ..setLooping(true)
        ..setVolume(1)
        ..play();
      setState(() {});
    }, onError: (Object _) {
      if (mounted) setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const SizedBox(height: 180, child: Center(child: Text("Couldn't play this preview.")));
    if (!_c.value.isInitialized) return const SizedBox(height: 180, child: Center(child: CircularProgressIndicator()));
    return AspectRatio(
      aspectRatio: _c.value.aspectRatio,
      child: Stack(children: [
        VideoPlayer(_c),
        Positioned(
          right: 4,
          bottom: 4,
          child: IconButton.filledTonal(
            tooltip: _muted ? 'Unmute' : 'Mute',
            icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
            onPressed: () => setState(() {
              _muted = !_muted;
              _c.setVolume(_muted ? 0 : 1);
            }),
          ),
        ),
      ]),
    );
  }
}
