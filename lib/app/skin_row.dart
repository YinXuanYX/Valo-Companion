import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import 'images.dart';
import 'theme.dart';
import 'ui.dart';

/// One skin in a list: a tier-coloured edge, the art, name and a detail line, and the tier badge.
class SkinRow extends StatelessWidget {
  const SkinRow({super.key, required this.skin, required this.detail, required this.onTap, this.owned = false});
  final Skin skin;
  final String detail;
  final VoidCallback onTap;
  final bool owned;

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
                Text(skin.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall),
                const SizedBox(height: 2),
                Text(detail, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
              ]),
            ),
            if (owned) ...[
              const Icon(Icons.check_circle, size: 18, color: Palette.success, semanticLabel: 'Owned'),
              const SizedBox(width: 8),
            ],
            if (tier?.icon != null) SkinImage(tier!.icon, width: 20, height: 20),
            const SizedBox(width: 14),
          ]),
        ),
      ),
    );
  }
}
