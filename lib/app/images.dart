import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:material_ui/material_ui.dart';

/// Disk cache for skin art. The library default keeps only 200 files for 30 days, which a 1,400-skin
/// catalog would churn through; this keeps every image you've seen (plus the opt-in offline pack and
/// optional variants) for a year, so they work offline.
final skinImageCache = CacheManager(Config(
  'skinImages',
  stalePeriod: const Duration(days: 365),
  maxNrOfCacheObjects: 10000,
));

/// A skin or weapon picture, decoded at display size (not the full-resolution PNG) and cached on disk.
class SkinImage extends StatelessWidget {
  const SkinImage(this.url, {super.key, required this.width, required this.height, this.fit = BoxFit.contain});

  final String? url;
  final double width, height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    // `width: double.infinity` means "fill the row": measure it, since the decode size must be finite.
    if (!width.isFinite) {
      return LayoutBuilder(
        builder: (_, c) => c.maxWidth.isFinite
            ? SkinImage(this.url, width: c.maxWidth, height: height, fit: fit)
            : const SizedBox.shrink(),
      );
    }
    final url = this.url;
    final fallback = SizedBox(width: width, height: height, child: const Icon(Icons.image_not_supported_outlined));
    if (url == null || url.isEmpty) return fallback;
    final cacheWidth = (width * MediaQuery.devicePixelRatioOf(context)).round();
    return CachedNetworkImage(
      imageUrl: url,
      cacheManager: skinImageCache,
      width: width,
      height: height,
      fit: fit,
      memCacheWidth: cacheWidth > 0 ? cacheWidth : null,
      fadeInDuration: const Duration(milliseconds: 120),
      placeholder: (_, _) => SizedBox(width: width, height: height),
      errorWidget: (_, _, _) => fallback,
    );
  }
}
