import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import 'flip_card.dart' show Tag;
import 'images.dart';
import 'theme.dart';
import 'ui.dart';

/// A player card, spray or flex item in a catalog grid: its art over its name. Tapping opens the preview.
class AccessoryTile extends StatelessWidget {
  const AccessoryTile({super.key, required this.item, required this.label, this.owned = false});
  final Accessory item;
  final String label;
  final bool owned;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: () => showAccessoryPreview(context, item, label: label),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: const ShapeDecoration(
          color: Palette.panel,
          shape: CutCornerBorder(cut: 10, side: BorderSide(color: Palette.line)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(fit: StackFit.expand, children: [
              SkinImage(item.icon, width: double.infinity, height: double.infinity),
              if (owned) const Align(alignment: Alignment.topRight, child: Tag('OWNED', color: Palette.success, foreground: Palette.ink)),
            ]),
          ),
          const SizedBox(height: 6),
          Text(
            item.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(height: 1.15, letterSpacing: 0.3),
          ),
        ]),
      ),
    );
  }
}

/// The art at full width with its name, for a card, spray or flex item.
Future<void> showAccessoryPreview(BuildContext context, Accessory item, {required String label}) {
  final t = Theme.of(context).textTheme;
  return showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: Palette.panel,
      shape: const CutCornerBorder(cut: 18, side: BorderSide(color: Palette.line)),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          SkinImage(item.preview, width: double.infinity, height: 320),
          const SizedBox(height: 16),
          Text(item.name.toUpperCase(), style: t.headlineSmall),
          Text(label.toUpperCase(), style: t.labelSmall),
        ]),
      ),
    ),
  );
}
