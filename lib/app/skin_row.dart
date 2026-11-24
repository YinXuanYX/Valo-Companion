import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import 'images.dart';
import 'theme.dart';
import 'ui.dart';

/// One skin in a list: a tier-coloured edge, the art, name and a detail line, and the tier badge. With [onStar],
/// a wishlist star sits at the right end.
class SkinRow extends StatelessWidget {
  const SkinRow({
    super.key,
    required this.skin,
    required this.detail,
    required this.onTap,
    this.owned = false,
    this.badge,
    this.starred = false,
    this.onStar,
  });
  final Skin skin;
  final String detail;
  final VoidCallback onTap;
  final bool owned;

  /// Shown after the name, e.g. an IN SHOP tag.
  final Widget? badge;
  final bool starred;
  final VoidCallback? onStar;

  /// Lists use this as their item extent.
  static const extent = 76.0;

  @override
  Widget build(BuildContext context) {
    final tier = skin.tier;
    final color = tier == null ? Palette.muted : Color(tier.argb);
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Pressable(
        onTap: onTap,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(
            shape: const CutCornerBorder(cut: 10),
            gradient: LinearGradient(colors: [Color.lerp(color, Palette.panel, 0.82)!, Palette.panel], stops: const [0, 0.45]),
          ),
          child: Row(children: [
            Container(width: 3, color: color),
            const SizedBox(width: 10),
            SkinImage(skin.icon, width: 96, height: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(skin.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall)),
                  if (badge case final b?) ...[const SizedBox(width: 6), b],
                ]),
                const SizedBox(height: 2),
                Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
              ]),
            ),
            if (owned) ...[
              const Icon(Icons.check_circle, size: 18, color: Palette.success, semanticLabel: 'Owned'),
              const SizedBox(width: 8),
            ],
            if (tier?.icon != null) SkinImage(tier!.icon, width: 20, height: 20),
            if (onStar case final star?)
              IconButton(
                tooltip: starred ? 'Remove from wishlist' : 'Add to wishlist',
                visualDensity: VisualDensity.compact,
                icon: Icon(starred ? Icons.star : Icons.star_border, size: 22, color: starred ? Palette.red : Palette.muted),
                onPressed: () {
                  HapticFeedback.selectionClick();
                  star();
                },
              )
            else
              const SizedBox(width: 14),
          ]),
        ),
      ),
    );
  }
}
