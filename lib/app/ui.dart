import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// The in-game currencies, with their real icons bundled so the wallet draws on the first frame.
enum Currency {
  vp('assets/currency/vp.png', 'VP'),
  rp('assets/currency/rp.png', 'RP'),
  kc('assets/currency/kc.png', 'KC');

  const Currency(this.asset, this.label);
  final String asset, label;
}

/// "1775" -> "1,775".
String grouped(int n) => n.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// An amount with its currency icon in front: [icon] 1,775.
class CurrencyAmount extends StatelessWidget {
  const CurrencyAmount(this.currency, this.amount, {super.key, this.size = 15, this.style, this.animate = false});
  final Currency currency;
  final int amount;
  final double size;
  final TextStyle? style;

  /// Counts up from zero the first time it shows.
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final style = this.style ?? Theme.of(context).textTheme.labelLarge!.copyWith(fontSize: size, letterSpacing: 0.4);
    Widget number(int n) => Text(grouped(n), style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()]));
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Image.asset(currency.asset, width: size * 1.05, height: size * 1.05, semanticLabel: currency.label),
      SizedBox(width: size * 0.35),
      if (animate)
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: amount.toDouble()),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (_, v, _) => number(v.round()),
        )
      else
        number(amount),
    ]);
  }
}

/// A section heading: a red tick, the title in the display face, and an optional widget on the right.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.trailing, this.accent = Palette.red});
  final String title;
  final Widget? trailing;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Container(width: 4, height: 20, color: accent),
        const SizedBox(width: 10),
        Expanded(child: Text(title.toUpperCase(), style: Theme.of(context).textTheme.titleLarge)),
        ?trailing,
      ]),
    );
  }
}

/// Fades and slides its child up into place once, after [index] × a short stagger. Lists pass the row index so
/// the first screenful cascades in; anything past [maxStagger] appears with no delay.
class Entrance extends StatefulWidget {
  const Entrance({super.key, required this.child, this.index = 0, this.offset = 24});
  final Widget child;
  final int index;
  final double offset;

  static const maxStagger = 10;
  static const step = Duration(milliseconds: 45);

  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  late final _curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    final i = widget.index.clamp(0, Entrance.maxStagger);
    if (i == 0) {
      _c.forward();
    } else {
      _delay = Timer(Entrance.step * i, _c.forward);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _c.value = 1;
  }

  @override
  void dispose() {
    _delay?.cancel();
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (_, child) => Opacity(
        opacity: _curve.value,
        child: Transform.translate(offset: Offset(0, (1 - _curve.value) * widget.offset), child: child),
      ),
    );
  }
}

/// Shrinks slightly while pressed, so every tappable card answers the finger.
class Pressable extends StatefulWidget {
  const Pressable({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: enabled ? () => _set(false) : null,
      child: AnimatedScale(
        scale: _down ? 0.96 : 1,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// A big centred message with an optional action, for empty, signed-out and error states.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Entrance(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 48, color: Palette.red),
            const SizedBox(height: 16),
            Text(title.toUpperCase(), style: t.headlineMedium, textAlign: TextAlign.center),
            if (message case final m?) ...[
              const SizedBox(height: 8),
              Text(m, style: t.bodyMedium?.copyWith(color: Palette.muted), textAlign: TextAlign.center),
            ],
            if (action case final a?) ...[const SizedBox(height: 24), a],
          ]),
        ),
      ),
    );
  }
}

/// A thin bar that fills from zero to [value] (0..1) when it first appears.
class GrowBar extends StatelessWidget {
  const GrowBar({super.key, required this.value, required this.color, this.height = 6});
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0, 1)),
      duration: const Duration(milliseconds: 1100),
      curve: Curves.easeOutQuart,
      builder: (_, v, _) => Container(
        height: height,
        color: Palette.line,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: v,
          child: Container(
            decoration: BoxDecoration(
              color: color,
              boxShadow: [BoxShadow(color: color.withValues(alpha: 0.6), blurRadius: 8)],
            ),
          ),
        ),
      ),
    );
  }
}
