import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../auth/auth_controller.dart';
import '../catalog/asset_pack.dart' show formatBytes;
import '../catalog/model.dart';
import '../catalog/video_cache.dart';
import '../collection/history.dart';
import '../collection/wishlist.dart';
import '../common/data_settings.dart';
import '../common/providers.dart';
import '../owned/model.dart';
import 'images.dart';
import 'labels.dart';
import 'theme.dart';
import 'ui.dart';

/// Detail sheet for one skin: chroma swatches, upgrade levels and preview videos (PRD FR-1.5 / FR-4.4).
/// With [owned], locked levels and variants are marked (PRD Feature 3 acceptance). A star adds it to the
/// wishlist, and when signed in a line says how often it was in the shop.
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

class _Inspector extends ConsumerStatefulWidget {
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
  ConsumerState<_Inspector> createState() => _InspectorState();
}

class _InspectorState extends ConsumerState<_Inspector> {
  int _chroma = 0;
  String? _video;

  Future<void> _playVideo(String url) async {
    if (_video == url) {
      setState(() => _video = null);
      return;
    }
    final cached = await ref.read(videoCacheProvider).cachedFile(url);
    if (!mounted) return;
    if (cached == null) {
      final warn = (await ref.read(dataSettingsProvider.future)).warnVideoOnCellular;
      if (!mounted) return;
      if (warn && await ref.read(networkMeteredProvider)()) {
        if (!mounted) return;
        final ok = await showDialog<bool>(
          context: context,
          builder: (d) => AlertDialog(
            title: const Text('Play on mobile data?'),
            content: const Text(
              'Skin preview videos are around 40 MB each. Watched clips are cached locally (up to 250 MB) so replaying them uses no extra data.',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Play anyway')),
            ],
          ),
        );
        if (!(ok ?? false) || !mounted) return;
      }
    }
    setState(() => _video = url);
  }

  @override
  Widget build(BuildContext context) {
    final skin = widget.skin;
    final chroma = skin.chromas.elementAtOrNull(_chroma);
    final tier = skin.tier;
    final color = tier == null ? Palette.muted : Color(tier.argb);
    final text = Theme.of(context).textTheme;
    final image = chroma?.image ?? skin.icon;
    final starred = ref.watch(wishlistProvider).value?.contains(skin.id) ?? false;
    final history = ref.watch(shopHistoryProvider).value;
    final seen = history?.sightings(widget.catalog)[skin.id];
    return ListView(controller: widget.scroll, padding: const EdgeInsets.fromLTRB(20, 0, 20, 32), children: [
      Row(children: [
        Expanded(child: Text(skin.name.toUpperCase(), style: text.headlineMedium)),
        IconButton(
          tooltip: starred ? 'Remove from wishlist' : 'Add to wishlist',
          icon: Icon(starred ? Icons.star : Icons.star_border, size: 28, color: starred ? Palette.red : Palette.muted),
          onPressed: () {
            HapticFeedback.selectionClick();
            ref.read(wishlistProvider.notifier).toggle(skin.id).ignore();
          },
        ),
      ]),
      const SizedBox(height: 6),
      Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        if (tier?.icon != null) SkinImage(tier!.icon, width: 18, height: 18),
        Text((tier?.name ?? 'Standard').toUpperCase(), style: text.labelMedium?.copyWith(color: color)),
        Text(widget.catalog.weapons[skin.weapon]?.name.toUpperCase() ?? '', style: text.labelSmall),
        if (widget.priceVp case final vp?) CurrencyAmount(Currency.vp, vp, size: 14),
      ]),
      if (history != null) ...[
        const SizedBox(height: 6),
        Text(
          seen == null
              ? 'Not seen in your shop yet'
              : 'In your shop ${sightingsLabel(seen)}',
          style: text.bodySmall,
        ),
      ],
      const SizedBox(height: 16),
      Container(
        height: 200,
        decoration: ShapeDecoration(
          shape: const CutCornerBorder(cut: 16, side: BorderSide(color: Palette.line)),
          gradient: RadialGradient(colors: [color.withValues(alpha: 0.28), Palette.panel], radius: 0.9),
        ),
        clipBehavior: Clip.antiAlias,
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          switchInCurve: Curves.easeOutCubic,
          transitionBuilder: (child, anim) => FadeTransition(
            opacity: anim,
            child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(anim), child: child),
          ),
          child: switch (_video) {
            final url? => _VideoView(url, key: ValueKey(url)),
            null => Padding(
                key: ValueKey(image),
                padding: const EdgeInsets.all(16),
                child: SkinImage(image, width: double.infinity, height: 168),
              ),
          },
        ),
      ),
      if (skin.chromas.length > 1) ...[
        const SizedBox(height: 22),
        const SectionTitle('Variants'),
        Wrap(spacing: 12, runSpacing: 12, children: [
          for (final (i, c) in skin.chromas.indexed)
            Pressable(
              onTap: () => setState(() {
                _chroma = i;
                _video = null;
              }),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOut,
                padding: const EdgeInsets.all(3),
                decoration: ShapeDecoration(
                  shape: CutCornerBorder(
                    cut: 10,
                    side: BorderSide(color: i == _chroma ? Palette.red : Palette.line, width: i == _chroma ? 2 : 1),
                  ),
                ),
                child: Stack(alignment: Alignment.center, children: [
                  Opacity(
                    opacity: _locked(c) ? 0.35 : 1,
                    child: ClipPath(
                      clipper: const ShapeBorderClipper(shape: CutCornerBorder(cut: 8)),
                      child: SkinImage(c.swatch ?? c.image, width: 44, height: 44),
                    ),
                  ),
                  if (_locked(c)) const Icon(Icons.lock, size: 18),
                ]),
              ),
            ),
        ]),
        if (chroma?.video case final video?) ...[
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => _playVideo(video),
              icon: Icon(_video == video ? Icons.stop : Icons.play_arrow),
              label: Text('PREVIEW ${chroma!.name.toUpperCase()}', overflow: TextOverflow.ellipsis),
            ),
          ),
        ],
      ],
      const SizedBox(height: 22),
      const SectionTitle('Levels'),
      for (final (i, l) in skin.levels.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            decoration: const ShapeDecoration(color: Palette.panel, shape: CutCornerBorder(cut: 8)),
            child: ListTile(
              leading: Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: widget.owned?.ownsLevel(l) == false ? Palette.panelHigh : color.withValues(alpha: 0.85),
                  shape: const CutCornerBorder(cut: 6),
                ),
                child: Text('${i + 1}', style: const TextStyle(fontFamily: display, fontSize: 20, color: Colors.white, height: 1)),
              ),
              title: Text(_levelLabel(l.name, skin.name, i)),
              subtitle: widget.owned == null ? null : Text(widget.owned!.ownsLevel(l) ? 'Unlocked' : 'Locked'),
              trailing: l.video == null
                  ? null
                  : IconButton(
                      icon: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 200),
                        child: Icon(
                          _video == l.video ? Icons.stop_circle_outlined : Icons.play_circle_outline,
                          key: ValueKey(_video == l.video),
                        ),
                      ),
                      onPressed: () => _playVideo(l.video!),
                    ),
            ),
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

/// Downloads once into [VideoCache] (with progress), then plays the cached MP4 looping with sound.
class _VideoView extends ConsumerStatefulWidget {
  const _VideoView(this.url, {super.key});
  final String url;

  @override
  ConsumerState<_VideoView> createState() => _VideoViewState();
}

class _VideoViewState extends ConsumerState<_VideoView> {
  final _cancel = CancelToken();
  VideoPlayerController? _c;
  bool _failed = false;
  bool _muted = false;
  int _received = 0, _total = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final file = await ref.read(videoCacheProvider).fetch(
            widget.url,
            dio: ref.read(dioProvider),
            cancelToken: _cancel,
            onProgress: (r, t) {
              if (mounted) {
                setState(() {
                  _received = r;
                  _total = t;
                });
              }
            },
          );
      if (!mounted) return;
      final c = VideoPlayerController.file(file);
      _c = c;
      await c.initialize();
      if (!mounted) return;
      await c.setLooping(true);
      await c.setVolume(1);
      await c.play();
      if (mounted) setState(() {});
    } on DioException catch (e) {
      if (e.type != DioExceptionType.cancel && mounted) setState(() => _failed = true);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _cancel.cancel();
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return const Center(child: Text("Couldn't play this preview."));
    final c = _c;
    if (c == null || !c.value.isInitialized) {
      final fraction = _total > 0 ? (_received / _total).clamp(0.0, 1.0) : null;
      final progress = _received > 0
          ? (_total > 0 ? '${formatBytes(_received)} / ${formatBytes(_total)}' : formatBytes(_received))
          : 'Loading preview…';
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 160, child: LinearProgressIndicator(value: fraction)),
            const SizedBox(height: 10),
            Text(progress, style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      );
    }
    return Center(
      child: AspectRatio(
        aspectRatio: c.value.aspectRatio,
        child: Stack(children: [
          VideoPlayer(c),
          Positioned(
            right: 4,
            bottom: 4,
            child: IconButton.filledTonal(
              tooltip: _muted ? 'Unmute' : 'Mute',
              icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
              onPressed: () => setState(() {
                _muted = !_muted;
                c.setVolume(_muted ? 0 : 1);
              }),
            ),
          ),
        ]),
      ),
    );
  }
}
