import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import 'images.dart';
import 'theme.dart';
import 'ui.dart';

const _cardShape = CutCornerBorder(cut: 14);

/// A shop card that starts face down in the skin's tier [color], turns over in 3D, then flashes that colour.
///
/// It is controlled: the parent owns [revealed]. A tap on the back calls [onReveal] and flips at once; when
/// [revealed] turns true without a tap ("Reveal all"), the card flips after [batchIndex] × a short stagger.
class FlipCard extends StatefulWidget {
  const FlipCard({
    super.key,
    required this.revealed,
    required this.onReveal,
    required this.front,
    required this.color,
    this.onTapFront,
    this.batchIndex = 0,
  });

  final bool revealed;
  final VoidCallback onReveal;
  final VoidCallback? onTapFront;
  final Widget front;
  final Color color;
  final int batchIndex;

  static const hint = 'TAP TO REVEAL';

  @override
  State<FlipCard> createState() => _FlipCardState();
}

class _FlipCardState extends State<FlipCard> with TickerProviderStateMixin {
  late final _flip = AnimationController(vsync: this, duration: const Duration(milliseconds: 760));
  late final _glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  late final _idle = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    _flip.value = widget.revealed ? 1 : 0;
    if (!widget.revealed) _idle.repeat();
  }

  @override
  void didUpdateWidget(FlipCard old) {
    super.didUpdateWidget(old);
    if (!old.revealed && widget.revealed && _flip.value == 0 && !_flip.isAnimating) {
      _delay = Timer(Duration(milliseconds: 150 * widget.batchIndex), () {
        HapticFeedback.lightImpact();
        _turn();
      });
    }
  }

  @override
  void dispose() {
    _delay?.cancel();
    _flip.dispose();
    _glow.dispose();
    _idle.dispose();
    super.dispose();
  }

  void _turn() {
    if (!mounted) return;
    _flip.forward().whenComplete(() {
      if (!mounted) return;
      _idle.stop();
      _glow.forward(from: 0);
    });
  }

  void _tapBack() {
    HapticFeedback.mediumImpact();
    widget.onReveal();
    _turn();
  }

  @override
  Widget build(BuildContext context) {
    final back = RepaintBoundary(child: _CardBack(accent: widget.color, idle: _idle));
    return Pressable(
      onTap: () {
        if (_flip.value == 1) return widget.onTapFront?.call();
        if (!_flip.isAnimating) _tapBack();
      },
      child: AnimatedBuilder(
        animation: Listenable.merge([_flip, _glow]),
        builder: (context, _) {
          final t = Curves.easeInOutCubic.transform(_flip.value);
          final angle = t * math.pi;
          final frontUp = angle > math.pi / 2;
          final lift = math.sin(t * math.pi) * 0.07;
          final glow = math.sin(_glow.value * math.pi);
          final face = frontUp
              ? Transform(
                  alignment: Alignment.center,
                  transform: Matrix4.rotationY(math.pi),
                  child: Stack(fit: StackFit.expand, children: [
                    widget.front,
                    if (_glow.isAnimating) CardSweep(progress: _glow.value),
                  ]),
                )
              : back;
          return Transform(
            alignment: Alignment.center,
            transform: Matrix4.identity()
              ..setEntry(3, 2, 0.0014)
              ..rotateY(angle)
              ..scaleByDouble(1 + lift, 1 + lift, 1, 1),
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: _cardShape,
                shadows: [
                  if (glow > 0)
                    BoxShadow(color: widget.color.withValues(alpha: 0.75 * glow), blurRadius: 30 * glow, spreadRadius: 2 * glow),
                ],
              ),
              child: face,
            ),
          );
        },
      ),
    );
  }
}

/// A band of light that crosses the front once, right after it turns up.
class CardSweep extends StatelessWidget {
  const CardSweep({super.key, required this.progress});
  final double progress;

  @override
  Widget build(BuildContext context) {
    final x = -1.6 + 3.2 * Curves.easeOut.transform(progress);
    return IgnorePointer(
      child: ClipPath(
        clipper: const ShapeBorderClipper(shape: _cardShape),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment(x - 0.5, -1),
              end: Alignment(x + 0.5, 1),
              colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.28), Colors.white.withValues(alpha: 0)],
            ),
          ),
        ),
      ),
    );
  }
}

class _CardBack extends StatelessWidget {
  const _CardBack({required this.accent, required this.idle});
  final Color accent;
  final Animation<double> idle;

  @override
  Widget build(BuildContext context) {
    return ClipPath(
      clipper: const ShapeBorderClipper(shape: _cardShape),
      child: CustomPaint(
        painter: _BackPainter(accent: accent, idle: idle),
        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 34),
            child: Text(
              FlipCard.hint,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(letterSpacing: 3, color: Palette.bone.withValues(alpha: 0.85)),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Hatched dark face, HUD corner brackets, a breathing diamond emblem and a slow light sweep.
class _BackPainter extends CustomPainter {
  _BackPainter({required this.accent, required this.idle}) : super(repaint: idle);
  final Color accent;
  final Animation<double> idle;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(accent, Palette.ink, 0.78)!, Palette.deep, Color.lerp(accent, Palette.deep, 0.86)!],
        ).createShader(r),
    );

    final hatch = Paint()
      ..color = accent.withValues(alpha: 0.07)
      ..strokeWidth = 1;
    for (var x = -size.height; x < size.width; x += 11) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), hatch);
    }

    // Light sweep, once per idle cycle.
    final s = idle.value;
    final band = -0.4 + 1.8 * s;
    canvas.drawRect(
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(band * 2 - 1.4, -1),
          end: Alignment(band * 2 - 0.6, 1),
          colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.07), Colors.white.withValues(alpha: 0)],
        ).createShader(r),
    );

    final bracket = Paint()
      ..color = accent.withValues(alpha: 0.85)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    const inset = 10.0, len = 14.0;
    for (final (cx, cy, dx, dy) in [
      (inset, inset, 1.0, 1.0),
      (size.width - inset, inset, -1.0, 1.0),
      (inset, size.height - inset, 1.0, -1.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(cx, cy + dy * len)
          ..lineTo(cx, cy)
          ..lineTo(cx + dx * len, cy),
        bracket,
      );
    }

    // Emblem: an outlined diamond around a filled one, breathing with the idle cycle.
    final c = Offset(size.width / 2, size.height * 0.44);
    final breathe = 1 + 0.06 * math.sin(s * 2 * math.pi);
    final outer = 30.0 * breathe, inner = 17.0 * breathe;
    Path diamond(double h) => Path()
      ..moveTo(c.dx, c.dy - h)
      ..lineTo(c.dx + h, c.dy)
      ..lineTo(c.dx, c.dy + h)
      ..lineTo(c.dx - h, c.dy)
      ..close();
    canvas.drawPath(
      diamond(outer + 6),
      Paint()
        ..color = accent.withValues(alpha: 0.25)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12),
    );
    canvas.drawPath(
      diamond(outer),
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawPath(diamond(inner), Paint()..color = accent.withValues(alpha: 0.9));
    canvas.drawPath(diamond(inner * 0.45), Paint()..color = Palette.deep);

    canvas.drawPath(
      _cardShape.getOuterPath(r.deflate(0.75)),
      Paint()
        ..color = accent.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_BackPainter old) => old.accent != accent;
}

/// The face-up side shared by daily and Night Market cards: a wash of the tier colour behind the skin.
/// [highlight] (a wishlist skin) swaps the tier border for a red glow. [owned] (already in the account's
/// collection) dims the art, swaps the price for [OwnedLabel] and drops the badge and highlight.
class CardFront extends StatelessWidget {
  const CardFront({
    super.key,
    required this.tierColor,
    required this.tierIcon,
    required this.image,
    required this.name,
    required this.price,
    this.badge,
    this.highlight = false,
    this.owned = false,
  });
  final Color tierColor;
  final Widget? tierIcon;
  final Widget image;
  final String name;
  final Widget price;
  final Widget? badge;
  final bool highlight, owned;

  @override
  Widget build(BuildContext context) {
    final glow = highlight && !owned;
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: _cardShape.copyWith(
          side: glow
              ? const BorderSide(color: Palette.red, width: 1.6)
              : BorderSide(color: tierColor.withValues(alpha: owned ? 0.3 : 0.7), width: 1.2),
        ),
        shadows: [if (glow) BoxShadow(color: Palette.red.withValues(alpha: 0.45), blurRadius: 16, spreadRadius: 1)],
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.65, 1],
          colors: [Color.lerp(tierColor, Palette.panel, owned ? 0.8 : 0.55)!, Palette.panel, Palette.deep],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 10, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            SizedBox(width: 22, height: 22, child: tierIcon),
            const SizedBox(width: 8),
            Expanded(child: Align(alignment: Alignment.centerRight, child: owned ? null : badge)),
          ]),
          Expanded(child: Center(child: owned ? Opacity(opacity: 0.45, child: image) : image)),
          Text(
            name.toUpperCase(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 13, height: 1.15, letterSpacing: 0.6),
          ),
          const SizedBox(height: 6),
          owned ? const OwnedLabel() : price,
        ]),
      ),
    );
  }
}

/// Where the price goes for an item the account already owns, as the game shows it.
class OwnedLabel extends StatelessWidget {
  const OwnedLabel({super.key, this.size = 14});
  final double size;

  static const text = 'OWNED';

  @override
  Widget build(BuildContext context) {
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.check_circle, size: size, color: Palette.success),
      const SizedBox(width: 5),
      Text(
        text,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Palette.success, fontSize: size, letterSpacing: 0.8),
      ),
    ]);
  }
}

/// A small filled tag with a cut corner, e.g. a discount.
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, required this.color, this.foreground = Colors.white});
  final String text;
  final Color color, foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: ShapeDecoration(color: color, shape: const CutCornerBorder(cut: 5)),
      child: Text(text, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: foreground, letterSpacing: 0.6)),
    );
  }
}

/// The VP price with the old one struck through when discounted.
class VpPrice extends StatelessWidget {
  const VpPrice({super.key, required this.price, this.base, this.size = 14});
  final int price;
  final int? base;
  final double size;

  @override
  Widget build(BuildContext context) {
    final base = this.base;
    return Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
      if (price == 0 && (base ?? 0) > 0)
        Text('FREE', style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Palette.success))
      else
        CurrencyAmount(Currency.vp, price, size: size),
      if (base != null && price < base)
        Text(
          grouped(base),
          style: Theme.of(context).textTheme.bodySmall?.copyWith(decoration: TextDecoration.lineThrough, decorationColor: Palette.muted),
        ),
    ]);
  }
}

/// Two shop cards per row, portrait like the game's.
Widget cardGrid(List<Widget> cards) => GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.zero,
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.8,
      children: cards,
    );

Color tierColor(Skin? skin, {Color fallback = Palette.muted}) => skin?.tier == null ? fallback : Color(skin!.tier!.argb);

const wishlistTag = Tag('★ WISHLIST', color: Palette.red);

/// The face-up side of a shop card for [skin] (or a placeholder when the catalog doesn't know it yet).
Widget skinFront(Skin? skin, {required Widget price, Widget? badge, bool highlight = false, bool owned = false}) =>
    CardFront(
      tierColor: tierColor(skin),
      tierIcon: skin?.tier?.icon == null ? null : SkinImage(skin!.tier!.icon, width: 22, height: 22),
      image: skin == null
          ? const Icon(Icons.new_releases_outlined, size: 40, color: Palette.muted)
          : SkinImage(skin.icon, width: double.infinity, height: 84),
      name: skin?.name ?? 'New skin',
      price: price,
      badge: badge,
      highlight: highlight,
      owned: owned,
    );
