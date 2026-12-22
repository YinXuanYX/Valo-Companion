import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../catalog/model.dart';
import '../shop/model.dart';
import '../shop/ownership.dart';
import '../shop/reveals.dart';
import 'flip_card.dart';
import 'shop_sections.dart';
import 'skin_inspector.dart';
import 'theme.dart';
import 'ui.dart';

const _cardShape = CutCornerBorder(cut: 14);

/// Charge-up length by intensity (0..4), and the flip that follows it.
const _chargeMs = [200, 260, 340, 460, 540];
const _flipMs = 440;
const _skyTop = Color(0xFF120B26);
const _skyMid = Color(0xFF0B0920);
const _moon = Color(0xFFE9E1FF);

/// One Night Market offer resolved against the catalog: what its card shows and how loudly it opens.
final class _Slot {
  _Slot(this.offer, this.skin, Set<SkinId> wishlist, {this.owned = false})
      : wishlisted = !owned && skin != null && wishlist.contains(skin.id);
  final NightMarketOffer offer;
  final Skin? skin;
  final bool wishlisted, owned;

  String get key => nightRevealKey(offer.offerId.value);
  Color get color => tierColor(skin, fallback: Palette.night);

  /// The colour the card charges, bursts and glows in: wishlist red, else its tier.
  Color get revealColor => wishlisted ? Palette.red : color;
  int get saving => owned ? 0 : offer.basePrice - offer.price;

  /// 0..4, the rarity rank. A wishlist skin always gets the loudest reveal; an owned one gets the quietest.
  int get intensity => owned ? 0 : (wishlisted ? 4 : skin?.tier?.rank ?? 0);

  /// Orders the reveal: rarer first by tier, then by discount. Owned slots go first so the finale lands on an
  /// unowned skin when there is one.
  int get loudness => owned ? -1 : intensity * 100 + offer.discountPercent;
}

List<_Slot> _slots(NightMarket market, Catalog? catalog, Set<SkinId> wishlist, ShopOwnership ownership) => [
  for (final o in market.offers)
    _Slot(o, catalog?.skins[catalog.levelToSkin[o.offerId]], wishlist, owned: ownership.ownsOffer(o.offerId)),
];

bool _isOpen(_Slot s, Map<String, DateTime> reveals) => s.offer.seen || reveals.containsKey(s.key);

Widget _front(_Slot s, {bool animate = false}) {
  final discount = Tag('-${s.offer.discountPercent}%', color: Palette.night, foreground: Palette.ink);
  final tag = animate ? _Slam(child: discount) : discount;
  return skinFront(
    s.skin,
    price: animate
        ? _PriceDrop(base: s.offer.basePrice, price: s.offer.price)
        : VpPrice(price: s.offer.price, base: s.offer.basePrice),
    badge: s.wishlisted
        ? Wrap(alignment: WrapAlignment.end, spacing: 4, runSpacing: 4, children: [wishlistTag, tag])
        : tag,
    highlight: s.wishlisted,
    owned: s.owned,
  );
}

/// The Night Market in the shop tab: a sealed gate into the reveal while any card is face down, then the
/// opened cards with what they save.
class NightMarketSection extends ConsumerWidget {
  const NightMarketSection({
    super.key,
    required this.market,
    required this.catalog,
    this.wishlist = const {},
    this.ownership = ShopOwnership.none,
  });
  final NightMarket market;
  final Catalog? catalog;
  final Set<SkinId> wishlist;
  final ShopOwnership ownership;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = this.catalog;
    final reveals = ref.watch(revealsProvider).value ?? const {};
    final slots = _slots(market, catalog, wishlist, ownership);
    final sealed = slots.where((s) => !_isOpen(s, reveals)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Entrance(
          index: 1,
          child: SectionTitle(
            'Night Market',
            accent: Palette.night,
            trailing: TimerPill(label: timeLeft(market.expiresAt)),
          ),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 450),
          switchInCurve: Curves.easeOutCubic,
          child: sealed > 0
              ? Entrance(
                  key: const ValueKey('gate'),
                  index: 2,
                  child: _Gate(
                    sealed: sealed,
                    total: slots.length,
                    onOpen: (origin) => openNightMarket(
                      context,
                      market: market,
                      catalog: catalog,
                      wishlist: wishlist,
                      ownership: ownership,
                      origin: origin,
                    ),
                  ),
                )
              : Column(
                  key: const ValueKey('open'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Entrance(
                      index: 2,
                      child: _SavingsStrip(
                        market: market,
                        ownership: ownership,
                        onReplay: (origin) => openNightMarket(
                          context,
                          market: market,
                          catalog: catalog,
                          wishlist: wishlist,
                          ownership: ownership,
                          origin: origin,
                          replay: true,
                        ),
                      ),
                    ),
                    cardGrid([
                      for (final (i, s) in slots.indexed)
                        Entrance(
                          index: 3 + i,
                          child: Pressable(
                            onTap: s.skin == null || catalog == null
                                ? null
                                : () => showSkinInspector(
                                      context,
                                      s.skin!,
                                      catalog,
                                      priceVp: s.owned ? null : s.offer.price,
                                      owned: ownership.skin(s.skin!),
                                    ),
                            child: _front(s),
                          ),
                        ),
                    ]),
                  ],
                ),
        ),
      ],
    );
  }
}

/// "SAVES 3,210 VP · BEST -42%" above the opened cards, leaving owned slots out. Tapping it replays the reveal.
class _SavingsStrip extends StatelessWidget {
  const _SavingsStrip({required this.market, required this.ownership, required this.onReplay});
  final NightMarket market;
  final ShopOwnership ownership;
  final ValueChanged<Offset> onReplay;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final (:saving, :bestDiscount, :allOwned) = nightMarketSavings(market, ownership);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Pressable(
        onTap: () {
          final box = context.findRenderObject()! as RenderBox;
          onReplay(box.localToGlobal(box.size.center(Offset.zero)));
        },
        child: Container(
          height: 44,
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(
            shape: CutCornerBorder(cut: 8, side: BorderSide(color: Palette.night.withValues(alpha: 0.35))),
            gradient: LinearGradient(colors: [Color.lerp(Palette.night, Palette.panel, 0.78)!, Palette.panel]),
          ),
          child: Row(
            children: [
              Container(width: 3, color: Palette.night),
              const SizedBox(width: 12),
              if (allOwned) ...[
                Text('ALL OWNED', style: text.labelLarge?.copyWith(color: Palette.success)),
                const Spacer(),
              ] else ...[
                Text('SAVES', style: text.labelMedium?.copyWith(color: Palette.muted)),
                const SizedBox(width: 8),
                CurrencyAmount(Currency.vp, saving, size: 15, animate: true),
                const Spacer(),
                Text('BEST -$bestDiscount%', style: text.labelLarge?.copyWith(color: Palette.night)),
              ],
              const SizedBox(width: 10),
              const Icon(Icons.replay, size: 18, color: Palette.night, semanticLabel: 'Replay the reveal'),
              const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );
  }
}

/// A sealed panel of night sky with the face-down cards fanned on it. Tapping it opens the reveal.
class _Gate extends StatefulWidget {
  const _Gate({required this.sealed, required this.total, required this.onOpen});
  final int sealed, total;
  final ValueChanged<Offset> onOpen;

  static const cta = 'OPEN THE MARKET';

  @override
  State<_Gate> createState() => _GateState();
}

class _GateState extends State<_Gate> with SingleTickerProviderStateMixin {
  late final _ambient = AnimationController(vsync: this, duration: const Duration(seconds: 16));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ambient.stop();
    } else if (!_ambient.isAnimating) {
      _ambient.repeat();
    }
  }

  @override
  void dispose() {
    _ambient.dispose();
    super.dispose();
  }

  void _open() {
    HapticFeedback.mediumImpact();
    final box = context.findRenderObject()! as RenderBox;
    widget.onOpen(box.localToGlobal(box.size.center(Offset.zero)));
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sealed = widget.sealed == widget.total
        ? '${widget.total} SEALED OFFERS'
        : '${widget.sealed} OF ${widget.total} STILL SEALED';
    return Pressable(
      onTap: _open,
      child: Container(
        height: 196,
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          shape: const CutCornerBorder(cut: 16),
          shadows: [BoxShadow(color: Palette.night.withValues(alpha: 0.22), blurRadius: 24, spreadRadius: -4)],
        ),
        foregroundDecoration: ShapeDecoration(
          shape: CutCornerBorder(cut: 16, side: BorderSide(color: Palette.night.withValues(alpha: 0.55))),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(child: CustomPaint(painter: _SkyPainter(_ambient, stars: 46))),
            Positioned(
              right: -8,
              top: 0,
              bottom: 0,
              width: 164,
              child: _Fan(count: widget.sealed, ambient: _ambient),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xD90A1118), Color(0x000A1118)], stops: [0.15, 0.68]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('PERSONAL DISCOUNTS', style: text.labelMedium?.copyWith(color: Palette.night, letterSpacing: 3)),
                  const SizedBox(height: 6),
                  Text('NIGHT\nMARKET', style: text.displaySmall?.copyWith(height: 0.92, letterSpacing: 2)),
                  const SizedBox(height: 8),
                  Text(sealed, style: text.labelMedium?.copyWith(color: Palette.bone.withValues(alpha: 0.75))),
                  const Spacer(),
                  AnimatedBuilder(
                    animation: _ambient,
                    builder: (_, _) {
                      final pulse = 0.5 + 0.5 * math.sin(_ambient.value * 2 * math.pi * 8);
                      return DecoratedBox(
                        decoration: ShapeDecoration(
                          color: Color.lerp(Palette.night, _moon, 0.18 * pulse),
                          shape: const CutCornerBorder(cut: 6),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 7, 10, 7),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_Gate.cta, style: text.labelLarge?.copyWith(letterSpacing: 1.6, color: Palette.ink)),
                              SizedBox(width: 4 + 3 * pulse),
                              const Icon(Icons.arrow_forward, size: 16, color: Palette.ink),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The face-down cards fanned on the gate, bobbing out of step.
class _Fan extends StatelessWidget {
  const _Fan({required this.count, required this.ambient});
  final int count;
  final Animation<double> ambient;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: ambient,
      builder: (_, _) => Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          for (var i = 0; i < count; i++)
            () {
              final spread = count == 1 ? 0.0 : i / (count - 1) - 0.5;
              final bob = math.sin((ambient.value * 4 + i / count) * 2 * math.pi) * 3;
              return Transform(
                alignment: Alignment.bottomCenter,
                transform: Matrix4.translationValues(spread * 54, 18 + bob + (spread * spread) * 26, 0)
                  ..rotateZ(spread * 0.7),
                child: SizedBox(
                  width: 54,
                  height: 70,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape: const CutCornerBorder(cut: 7),
                      shadows: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), offset: const Offset(0, 3))],
                    ),
                    child: ClipPath(
                      clipper: const ShapeBorderClipper(shape: CutCornerBorder(cut: 7)),
                      child: CustomPaint(
                        painter: _BackPainter(seed: i, ambient: ambient, small: true),
                      ),
                    ),
                  ),
                ),
              );
            }(),
        ],
      ),
    );
  }
}

/// Opens the reveal over the shop, growing out of [origin] like a portal.
Future<void> openNightMarket(
  BuildContext context, {
  required NightMarket market,
  required Catalog? catalog,
  Set<SkinId> wishlist = const {},
  ShopOwnership ownership = ShopOwnership.none,
  Offset origin = Offset.zero,
  bool replay = false,
}) {
  return Navigator.of(context).push(
    PageRouteBuilder<void>(
      transitionDuration: const Duration(milliseconds: 440),
      reverseTransitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (_, _, _) =>
          NightMarketReveal(market: market, catalog: catalog, wishlist: wishlist, ownership: ownership, replay: replay),
      transitionsBuilder: (context, animation, _, child) {
        final t = Curves.easeOutCubic.transform(animation.value);
        if (t == 1) return child;
        final size = MediaQuery.sizeOf(context);
        final reach = [
          Offset.zero,
          Offset(size.width, 0),
          Offset(0, size.height),
          Offset(size.width, size.height),
        ].map((c) => (c.dx - origin.dx).abs() + (c.dy - origin.dy).abs()).reduce(math.max);
        return Stack(
          fit: StackFit.expand,
          children: [
            ClipPath(clipper: _PortalClipper(origin, reach * t), child: child),
            IgnorePointer(child: CustomPaint(painter: _PortalRingPainter(origin, reach * t, 1 - t))),
          ],
        );
      },
    ),
  );
}

/// A square turned 45°, [half] from [center] to each point.
Path _diamond(Offset center, double half) => Path()
  ..moveTo(center.dx, center.dy - half)
  ..lineTo(center.dx + half, center.dy)
  ..lineTo(center.dx, center.dy + half)
  ..lineTo(center.dx - half, center.dy)
  ..close();

class _PortalClipper extends CustomClipper<Path> {
  _PortalClipper(this.center, this.radius);
  final Offset center;
  final double radius;

  @override
  Path getClip(Size size) => _diamond(center, radius);

  @override
  bool shouldReclip(_PortalClipper old) => old.radius != radius || old.center != center;
}

class _PortalRingPainter extends CustomPainter {
  _PortalRingPainter(this.center, this.radius, this.fade);
  final Offset center;
  final double radius, fade;

  @override
  void paint(Canvas canvas, Size size) {
    if (radius <= 0) return;
    final edge = _diamond(center, radius);
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12
        ..color = Palette.night.withValues(alpha: 0.55 * fade),
    );
    canvas.drawPath(
      edge,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = Palette.bone.withValues(alpha: fade),
    );
  }

  @override
  bool shouldRepaint(_PortalRingPainter old) => old.radius != radius || old.fade != fade;
}

/// The full-screen reveal: cards dealt onto a night sky, each charging up and bursting open in its rarity
/// colour, then a tally of what the market saves.
class NightMarketReveal extends ConsumerStatefulWidget {
  const NightMarketReveal({
    super.key,
    required this.market,
    required this.catalog,
    this.wishlist = const {},
    this.ownership = ShopOwnership.none,
    this.replay = false,
  });
  final NightMarket market;
  final Catalog? catalog;
  final Set<SkinId> wishlist;
  final ShopOwnership ownership;

  /// Deal every card face down again, for the show. Nothing is remembered.
  final bool replay;

  /// The semantics label of a face-down card.
  static const sealedLabel = 'Sealed offer';
  static const revealAll = 'REVEAL ALL';

  @override
  ConsumerState<NightMarketReveal> createState() => _NightMarketRevealState();
}

class _NightMarketRevealState extends ConsumerState<NightMarketReveal> with TickerProviderStateMixin {
  static const _stagger = Duration(milliseconds: 260);

  /// Quiet between the last card before the finale landing and the finale starting to charge.
  static const _finalePause = Duration(milliseconds: 360);
  static const _footerHeight = 116.0;

  late final _ambient = AnimationController(vsync: this, duration: const Duration(seconds: 16))..repeat();
  late final _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  late final _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 380));
  late final _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 450));
  late final Ticker _fxTicker = createTicker((elapsed) {
    _fxClock.value = elapsed;
    _bursts.removeWhere((b) => elapsed - b.born > _Burst.life);
    if (_bursts.isEmpty) _fxTicker.stop();
  });
  final _fxClock = ValueNotifier(Duration.zero);
  final _bursts = <_Burst>[];
  late final List<_Slot> _slotList = _slots(widget.market, widget.catalog, widget.wishlist, widget.ownership);
  final _delays = <String, Duration>{};

  /// Face-up cards; the reveals provider only persists them.
  late final Set<String> _shown;
  late final Set<String> _opened;

  /// Paint order, last on top: a card that starts opening rises above its neighbours.
  late final List<String> _zOrder = [for (final s in _slotList) s.key];

  /// A top-tier card mid-reveal; the others dim while it opens.
  String? _spotlight;

  /// The card "reveal all" saves for last.
  String? _finale;
  Color _flashColor = Colors.white;
  var _shakeAmp = 0.0;
  Offset _flashOrigin = Offset.zero;
  final _gridKey = GlobalKey();
  var _landed = 0;
  Timer? _summaryTimer, _spotlightTimer;
  var _summary = false;

  @override
  void initState() {
    super.initState();
    final reveals = ref.read(revealsProvider).value ?? const {};
    _shown = {
      if (!widget.replay)
        for (final s in _slotList)
          if (_isOpen(s, reveals)) s.key,
    };
    _opened = {..._shown};
    _summary = _opened.length == _slotList.length;
    _intro.addListener(_tickLanding);
    _intro.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _intro.value = 1;
      _ambient.stop();
    }
  }

  @override
  void dispose() {
    _summaryTimer?.cancel();
    _spotlightTimer?.cancel();
    _fxTicker.dispose();
    _fxClock.dispose();
    _ambient.dispose();
    _intro.dispose();
    _flash.dispose();
    _shake.dispose();
    super.dispose();
  }

  void _tickLanding() {
    final landed = List.generate(_slotList.length, _deal).where((t) => t >= 1).length;
    if (landed > _landed) HapticFeedback.selectionClick();
    _landed = landed;
  }

  /// 0..1: how far card [i] has flown from the deck to its slot.
  double _deal(int i) => ((_intro.value - 0.18 - i * 0.065) / 0.45).clamp(0.0, 1.0);

  void _reveal(Iterable<_Slot> slots) {
    final keys = [for (final s in slots) s.key];
    setState(() => _shown.addAll(keys));
    if (!widget.replay) ref.read(revealsProvider.notifier).reveal(keys, widget.market.expiresAt);
  }

  /// Opens the sealed cards quietest first, so the run always ends on the best pull after a beat.
  void _revealAll(List<_Slot> sealed) {
    HapticFeedback.mediumImpact();
    final order = [...sealed]..sort((a, b) => a.loudness.compareTo(b.loudness));
    setState(() {
      _finale = order.last.key;
      for (final (i, s) in order.indexed) {
        _delays[s.key] = _stagger * i;
      }
      if (order.length > 1) {
        final before = order[order.length - 2];
        _delays[order.last.key] =
            _delays[before.key]! + Duration(milliseconds: _chargeMs[before.intensity] + _flipMs) + _finalePause;
      }
    });
    _reveal(order);
  }

  void _activate(_Slot s) {
    setState(() {
      _zOrder
        ..remove(s.key)
        ..add(s.key);
      if (s.intensity >= 3 && (_delays.isEmpty || s.key == _finale)) _spotlight = s.key;
    });
  }

  void _burst(_Slot s, Rect rect) {
    if (!_fxTicker.isActive) {
      _bursts.clear();
      _fxClock.value = Duration.zero;
      _fxTicker.start();
    }
    final grid = _gridKey.currentContext?.findRenderObject() as RenderBox?;
    final center = grid?.localToGlobal(rect.center) ?? rect.center;
    _bursts.add(
      _Burst(
        origin: center,
        half: rect.size / 2,
        color: s.revealColor,
        intensity: s.intensity,
        reach: rect.shortestSide * 0.6,
        born: _fxClock.value,
        seed: s.offer.offerId.value.hashCode,
      ),
    );
    if (s.intensity >= 3) {
      _flashColor = s.revealColor;
      _flashOrigin = center;
      _flash.forward(from: 0);
    }
    if (s.intensity >= 3) {
      _shakeAmp = s.intensity >= 4 ? 9 : 5;
      _shake.forward(from: 0);
    }
  }

  void _openedCard(_Slot s) {
    setState(() => _opened.add(s.key));
    if (_spotlight == s.key) {
      _spotlightTimer?.cancel();
      _spotlightTimer = Timer(const Duration(milliseconds: 450), () {
        if (mounted && _spotlight == s.key) setState(() => _spotlight = null);
      });
    }
    if (_opened.length == _slotList.length) {
      _summaryTimer?.cancel();
      _summaryTimer = Timer(const Duration(milliseconds: 650), () {
        if (!mounted) return;
        HapticFeedback.lightImpact();
        setState(() => _summary = true);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final sealed = [
      for (final s in _slotList)
        if (!_shown.contains(s.key)) s,
    ];
    final calm = MediaQuery.disableAnimationsOf(context);

    return Scaffold(
      backgroundColor: _skyMid,
      body: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(child: CustomPaint(painter: _SkyPainter(_ambient, stars: 130))),
          IgnorePointer(child: CustomPaint(painter: _BurstPainter(_bursts, _fxClock, front: false))),
          AnimatedBuilder(
            animation: _shake,
            builder: (_, child) {
              final t = _shake.value;
              final amp = _shake.isAnimating ? _shakeAmp * (1 - t) * (1 - t) : 0.0;
              return Transform.translate(
                offset: Offset(math.sin(t * 70) * amp, math.cos(t * 55) * amp * 0.6),
                child: child,
              );
            },
            child: SafeArea(
              child: Column(
                children: [
                  _Header(intro: _intro, market: widget.market),
                  Expanded(child: _stage(calm, sealed)),
                ],
              ),
            ),
          ),
          IgnorePointer(child: CustomPaint(painter: _BurstPainter(_bursts, _fxClock, front: true))),
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _flash,
              builder: (_, _) => _flash.isAnimating
                  ? CustomPaint(
                      size: Size.infinite,
                      painter: _BloomPainter(
                        origin: _flashOrigin,
                        color: _flashColor,
                        strength: math.pow(1 - _flash.value, 2.5).toDouble(),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _footerArea(List<_Slot> sealed) => FadeTransition(
    opacity: CurvedAnimation(
      parent: _intro,
      curve: const Interval(0.82, 1, curve: Curves.easeOut),
    ),
    child: AnimatedSwitcher(
      duration: const Duration(milliseconds: 520),
      reverseDuration: const Duration(milliseconds: 140),
      switchInCurve: const Interval(0.35, 1, curve: Curves.easeOutCubic),
      layoutBuilder: (current, previous) => Stack(alignment: Alignment.center, children: [...previous, ?current]),
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(a),
          child: child,
        ),
      ),
      child: _summary
          ? _Summary(key: const ValueKey('summary'), slots: _slotList, onDone: () => Navigator.of(context).maybePop())
          : _Footer(
              key: const ValueKey('footer'),
              status: switch (_slotList.length - _opened.length) {
                0 => 'ALL REVEALED',
                _ when _shown.isEmpty => 'TAP A CARD',
                final left when _delays.isNotEmpty || sealed.isEmpty => 'REVEALING · $left LEFT',
                _ => '${sealed.length} SEALED',
              },
              onRevealAll: sealed.isEmpty || _delays.isNotEmpty ? null : () => _revealAll(sealed),
            ),
    ),
  );

  /// The card grid, with the footer below it inset to the grid's outer edges.
  Widget _stage(bool calm, List<_Slot> sealed) {
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 12.0, pad = 20.0, ratio = 0.8;
        final gridHeight = box.maxHeight - _footerHeight;
        final rows = (_slotList.length / 2).ceil();
        var w = (box.maxWidth - 2 * pad - gap) / 2;
        var h = w / ratio;
        final room = gridHeight - 8;
        if (rows * h + (rows - 1) * gap > room) {
          h = (room - (rows - 1) * gap) / rows;
          w = math.min(w, h * 0.88);
        }
        final left = (box.maxWidth - 2 * w - gap) / 2, top = (gridHeight - rows * h - (rows - 1) * gap) / 2;
        Rect slot(int i) => Rect.fromLTWH(left + (i % 2) * (w + gap), top + (i ~/ 2) * (h + gap), w, h);
        final index = {for (final (i, s) in _slotList.indexed) s.key: i};

        final grid = Stack(
          key: _gridKey,
          clipBehavior: Clip.none,
          children: [
            for (final key in _zOrder)
              if ((index[key]!, _slotList[index[key]!]) case (final i, final s))
                Positioned.fromRect(
                  key: ValueKey(s.key),
                  rect: slot(i),
                  child: AnimatedBuilder(
                    animation: _intro,
                    builder: (_, child) {
                      final t = _deal(i);
                      if (t == 0) return const SizedBox.shrink();
                      final e = Curves.easeOutCubic.transform(t);
                      final grow = Curves.easeOutBack.transform(t);
                      final rise = (i % 2 == 0 ? -1 : 1) * 24.0 * (1 - e);
                      final spin = (i.isEven ? -1 : 1) * 0.22 * (1 - e);
                      final scale = 0.84 + 0.16 * grow;
                      return Opacity(
                        opacity: (t * 4).clamp(0.0, 1.0),
                        child: Transform(
                          alignment: Alignment.center,
                          transform: Matrix4.translationValues(rise, (190 + 20 * (i ~/ 2)) * (1 - e), 0)
                            ..rotateZ(spin)
                            ..scaleByDouble(scale, scale, 1, 1),
                          child: child,
                        ),
                      );
                    },
                    child: _RevealCard(
                      slot: s,
                      seed: i,
                      revealed: _shown.contains(s.key),
                      delay: _delays[s.key] ?? Duration.zero,
                      ambient: _ambient,
                      calm: calm,
                      onReveal: () => _reveal([s]),
                      onActivate: () => _activate(s),
                      onBurst: () => _burst(s, slot(i)),
                      onOpened: () => _openedCard(s),
                      dimmed: _spotlight != null && _spotlight != s.key,
                      onTapFront: s.skin == null || widget.catalog == null
                          ? null
                          : () => showSkinInspector(
                                context,
                                s.skin!,
                                widget.catalog!,
                                priceVp: s.owned ? null : s.offer.price,
                                owned: widget.ownership.skin(s.skin!),
                              ),
                    ),
                  ),
                ),
          ],
        );
        return Column(
          children: [
            SizedBox(height: gridHeight, child: grid),
            SizedBox(
              height: _footerHeight,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: left),
                child: _footerArea(sealed),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.intro, required this.market});
  final Animation<double> intro;
  final NightMarket market;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AnimatedBuilder(
      animation: intro,
      builder: (_, _) {
        final title = Curves.easeOutCubic.transform(((intro.value - 0.16) / 0.32).clamp(0.0, 1.0));
        final sub = Curves.easeOut.transform(((intro.value - 0.28) / 0.27).clamp(0.0, 1.0));
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Opacity(
                opacity: title,
                child: IconButton(
                  tooltip: 'Close',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
              Expanded(
                child: Column(
                  children: [
                    const SizedBox(height: 6),
                    Opacity(
                      opacity: title,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          'NIGHT MARKET',
                          maxLines: 1,
                          softWrap: false,
                          style: text.displaySmall?.copyWith(
                            letterSpacing: 3 + 8 * (1 - title),
                            shadows: [Shadow(color: Palette.night.withValues(alpha: 0.9), blurRadius: 24)],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Opacity(
                      opacity: sub,
                      child: Transform.translate(
                        offset: Offset(0, 8 * (1 - sub)),
                        child: Text(
                          '${market.offers.length} OFFERS · ENDS IN ${timeLeft(market.expiresAt).toUpperCase()}',
                          style: text.labelMedium?.copyWith(
                            color: Color.lerp(Palette.night, _moon, 0.45),
                            letterSpacing: 2.4,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 48),
            ],
          ),
        );
      },
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({super.key, required this.status, required this.onRevealAll});
  final String status;
  final VoidCallback? onRevealAll;

  @override
  Widget build(BuildContext context) {
    final label = Text(
      status,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Palette.muted, letterSpacing: 2),
    );
    final onRevealAll = this.onRevealAll;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      reverseDuration: const Duration(milliseconds: 90),
      switchInCurve: const Interval(0.45, 1, curve: Curves.easeOut),
      child: onRevealAll == null
          ? Center(key: const ValueKey('status'), child: label)
          : Row(
              key: const ValueKey('controls'),
              children: [
                Expanded(child: label),
                const SizedBox(width: 12),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Palette.night,
                    foregroundColor: Palette.ink,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                  ),
                  onPressed: onRevealAll,
                  icon: const Icon(Icons.auto_awesome, size: 18),
                  label: const Text(NightMarketReveal.revealAll),
                ),
              ],
            ),
    );
  }
}

/// The closing tally: what the six offers save together, and the pull the reveal ended on.
class _Summary extends StatelessWidget {
  const _Summary({super.key, required this.slots, required this.onDone});
  final List<_Slot> slots;
  final VoidCallback onDone;

  static const done = 'DONE';

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final best = slots.reduce((a, b) => b.loudness > a.loudness ? b : a);
    final saving = slots.fold(0, (sum, s) => sum + s.saving);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          shape: CutCornerBorder(cut: 12, side: BorderSide(color: best.revealColor.withValues(alpha: 0.5))),
          gradient: LinearGradient(
            colors: [Color.lerp(Palette.night, Palette.deep, 0.72)!, Palette.deep.withValues(alpha: 0.92)],
          ),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 1280),
                curve: const Interval(0.18, 1),
                builder: (_, t, _) => t == 0 || t == 1 ? const SizedBox.shrink() : CardSweep(progress: t),
              ),
            ),
            Positioned(left: 0, top: 0, bottom: 0, width: 3, child: ColoredBox(color: best.revealColor)),
            Padding(
              padding: const EdgeInsets.fromLTRB(17, 10, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'TOTAL SAVINGS',
                          style: text.labelMedium?.copyWith(color: Palette.muted, letterSpacing: 2),
                        ),
                        const SizedBox(height: 2),
                        TweenAnimationBuilder<double>(
                          tween: Tween(begin: 0, end: saving.toDouble()),
                          duration: const Duration(milliseconds: 1080),
                          curve: const Interval(0.18, 1, curve: Curves.easeOutCubic),
                          builder: (_, v, _) =>
                              CurrencyAmount(Currency.vp, v.round(), size: 24, style: text.headlineSmall),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            if (best.owned)
                              const Tag(OwnedLabel.text, color: Palette.success, foreground: Palette.ink)
                            else
                              Tag('-${best.offer.discountPercent}%', color: best.revealColor, foreground: Palette.ink),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                (best.skin?.name ?? 'New skin').toUpperCase(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: text.labelMedium,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Palette.night,
                      foregroundColor: Palette.ink,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    ),
                    onPressed: onDone,
                    child: const Text(done),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _Phase { sealed, charging, flipping, open }

/// A Night Market card. Face down it bobs on the sky; a tap (or "reveal all", after [delay]) charges it up
/// in its rarity colour, then it flips and bursts open. Higher tiers keep a halo and a running rim light.
class _RevealCard extends StatefulWidget {
  const _RevealCard({
    required this.slot,
    required this.seed,
    required this.revealed,
    required this.delay,
    required this.ambient,
    required this.calm,
    required this.onReveal,
    required this.onActivate,
    required this.onBurst,
    required this.onOpened,
    required this.dimmed,
    this.onTapFront,
  });
  final _Slot slot;
  final int seed;
  final bool revealed, calm;

  /// Another card holds the spotlight: this one sits under a dark veil.
  final bool dimmed;
  final Duration delay;
  final Animation<double> ambient;
  final VoidCallback onReveal, onActivate, onBurst, onOpened;
  final VoidCallback? onTapFront;

  @override
  State<_RevealCard> createState() => _RevealCardState();
}

class _RevealCardState extends State<_RevealCard> with TickerProviderStateMixin {
  late final _charge = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _chargeMs[widget.slot.intensity]),
  );
  late final _flip = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _flipMs),
  );
  static const _flipCurve = Cubic(0.28, 0, 0.2, 1);
  late final _settle = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500));
  late var _phase = widget.revealed ? _Phase.open : _Phase.sealed;
  var _animatedOpen = false;
  Timer? _delay;

  @override
  void initState() {
    super.initState();
    if (_phase == _Phase.open) {
      _flip.value = 1;
      _settle.value = 1;
    }
  }

  @override
  void didUpdateWidget(_RevealCard old) {
    super.didUpdateWidget(old);
    if (!old.revealed && widget.revealed && _phase == _Phase.sealed) _delay = Timer(widget.delay, _open);
  }

  @override
  void dispose() {
    _delay?.cancel();
    _charge.dispose();
    _flip.dispose();
    _settle.dispose();
    super.dispose();
  }

  void _tap() {
    switch (_phase) {
      case _Phase.sealed:
        widget.onReveal();
        _open();
      case _Phase.open:
        widget.onTapFront?.call();
      case _Phase.charging || _Phase.flipping:
        break;
    }
  }

  Future<void> _open() async {
    if (!mounted || _phase != _Phase.sealed) return;
    final s = widget.slot;
    try {
      setState(() => _phase = _Phase.charging);
      widget.onActivate();
      unawaited(HapticFeedback.selectionClick());
      if (!widget.calm) await _charge.forward().orCancel;
      setState(() {
        _phase = _Phase.flipping;
        _animatedOpen = true;
      });
      unawaited(s.intensity >= 3 ? HapticFeedback.heavyImpact() : HapticFeedback.mediumImpact());
      var burst = false;
      void onFlip() {
        if (!burst && _flipCurve.transform(_flip.value) >= 0.5) {
          burst = true;
          if (!widget.calm) widget.onBurst();
        }
      }

      _flip.addListener(onFlip);
      await _flip.forward().orCancel;
      _flip.removeListener(onFlip);
      setState(() => _phase = _Phase.open);
      widget.onOpened();
      await _settle.forward().orCancel;
    } on TickerCanceled {
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.slot;
    return Semantics(
      button: true,
      label: _phase == _Phase.sealed ? NightMarketReveal.sealedLabel : s.skin?.name,
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Built offstage while face down, so the skin art is decoded before the flip shows it.
          if (_phase == _Phase.sealed || _phase == _Phase.charging) Offstage(child: _front(s)),
          Pressable(
            onTap: _tap,
            child: AnimatedBuilder(
              animation: Listenable.merge([_charge, _flip, _settle, widget.ambient]),
              builder: (context, _) {
                final raw = _charge.value;
                final charge = Curves.easeOutCubic.transform(raw);
                final flip = _flip.value;
                final angle = _flipCurve.transform(flip) * math.pi;
                final frontUp = angle > math.pi / 2;
                final settle = Curves.easeOut.transform(_settle.value);
                final ambient = widget.ambient.value;

                final bob = _phase == _Phase.sealed ? math.sin((ambient * 3 + widget.seed / 6) * 2 * math.pi) * 3 : 0.0;
                final tremor = _phase == _Phase.charging ? ((raw - 0.6) / 0.4).clamp(0.0, 1.0) : 0.0;
                final shake = math.sin(raw * math.pi * 34) * 3 * tremor;
                final squash = _phase == _Phase.charging
                    ? -0.03 * math.sin((raw / 0.3).clamp(0.0, 1.0) * math.pi)
                    : 0.0;
                final pop =
                    1 + squash + 0.04 * raw * (_phase == _Phase.charging ? 1 : 0) + math.sin(flip * math.pi) * 0.12;

                final glowColor = Color.lerp(
                  Palette.night,
                  s.revealColor,
                  _phase == _Phase.sealed ? 0 : math.max(charge, flip),
                )!;
                final glow = switch (_phase) {
                  _Phase.sealed => 0.0,
                  _Phase.charging => 0.35 + 0.65 * charge,
                  _Phase.flipping => 1.0,
                  _Phase.open => (1 - settle) * 0.8,
                };
                final auraColor = s.revealColor;
                final aura = _phase == _Phase.open && s.intensity >= 3;
                final dim = widget.dimmed ? 0.35 : 1.0;
                final halo = math.max(glow, aura ? 0.55 * settle : 0.0) * dim;
                final haloColor = aura ? Color.lerp(glowColor, auraColor, settle)! : glowColor;

                final face = frontUp
                    ? Transform(
                        alignment: Alignment.center,
                        transform: Matrix4.rotationY(math.pi),
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            _front(s, animate: _animatedOpen),
                            if (_settle.isAnimating) CardSweep(progress: _settle.value),
                          ],
                        ),
                      )
                    : ClipPath(
                        clipper: const ShapeBorderClipper(shape: _cardShape),
                        child: CustomPaint(
                          painter: _BackPainter(
                            seed: widget.seed,
                            ambient: widget.ambient,
                            charge: charge,
                            chargeColor: s.revealColor,
                          ),
                        ),
                      );

                return Stack(
                  clipBehavior: Clip.none,
                  fit: StackFit.expand,
                  children: [
                    if (halo > 0)
                      Positioned(
                        left: -30,
                        right: -30,
                        top: -30,
                        bottom: -30,
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _GlowPainter(color: haloColor, strength: halo),
                            ),
                          ),
                        ),
                      ),
                    Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.translationValues(shake, bob, 0)
                        ..setEntry(3, 2, 0.0014)
                        ..rotateY(angle)
                        ..scaleByDouble(pop, pop, 1, 1),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          RepaintBoundary(child: face),
                          IgnorePointer(
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(end: widget.dimmed ? 0.62 : 0),
                              duration: const Duration(milliseconds: 260),
                              builder: (_, veil, _) => veil == 0
                                  ? const SizedBox.shrink()
                                  : Transform(
                                      alignment: Alignment.center,
                                      transform: Matrix4.rotationY(frontUp ? math.pi : 0),
                                      child: DecoratedBox(
                                        decoration: ShapeDecoration(
                                          shape: _cardShape,
                                          color: _skyMid.withValues(alpha: veil),
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (aura)
                      IgnorePointer(
                        child: CustomPaint(
                          painter: _RimPainter(spin: ambient, color: auraColor, strength: settle * dim),
                        ),
                      ),
                    if (_phase == _Phase.charging && !widget.calm)
                      Positioned(
                        left: -18,
                        right: -18,
                        top: -18,
                        bottom: -18,
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _ChargePainter(
                              t: Curves.easeInQuad.transform(raw),
                              color: s.revealColor,
                              seed: widget.seed,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// The discount tag slamming onto the card a beat after it lands.
class _Slam extends StatelessWidget {
  const _Slam({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 620),
      builder: (_, t, child) {
        final land = const Interval(0.38, 1, curve: Curves.easeOutBack).transform(t);
        final show = const Interval(0.38, 0.48).transform(t);
        return Opacity(
          opacity: show,
          child: Transform.rotate(
            angle: (1 - land) * -0.12,
            child: Transform.scale(scale: 1.9 - 0.9 * land, child: child),
          ),
        );
      },
      child: child,
    );
  }
}

/// The price counting down from the full price to the Night Market one; the struck-through full price
/// appears as soon as it drops.
class _PriceDrop extends StatelessWidget {
  const _PriceDrop({required this.base, required this.price});
  final int base, price;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: base.toDouble(), end: price.toDouble()),
      duration: const Duration(milliseconds: 900),
      curve: const Interval(0.3, 1, curve: Curves.easeOutQuart),
      builder: (_, v, _) => VpPrice(price: v.round(), base: base),
    );
  }
}

/// Deep violet sky: drifting nebula glows, two aurora ribbons, twinkling stars and rising motes. Every motion
/// is a whole number of cycles per [t] loop, so the loop is seamless.
class _SkyPainter extends CustomPainter {
  _SkyPainter(this.t, {required this.stars}) : super(repaint: t);
  final Animation<double> t;
  final int stars;

  static final _field = _starField(160);

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    final v = t.value, tau = 2 * math.pi;
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [_skyTop, _skyMid, Palette.ink],
          stops: [0, 0.55, 1],
        ).createShader(r),
    );

    for (final (cx, cy, rad, color, phase) in const [
      (0.15, 0.18, 0.75, Palette.night, 0.0),
      (0.9, 0.42, 0.6, Color(0xFF5B3FD6), 0.33),
      (0.3, 0.85, 0.7, Palette.teal, 0.66),
    ]) {
      final c = Offset(
        size.width * cx + math.cos(tau * (v + phase)) * size.width * 0.06,
        size.height * cy + math.sin(tau * (v + phase)) * size.height * 0.03,
      );
      final radius = size.longestSide * rad * 0.6;
      canvas.drawCircle(
        c,
        radius,
        Paint()
          ..shader = RadialGradient(colors: [color.withValues(alpha: 0.22), color.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: radius)),
      );
    }

    for (final (x0, width, color, alpha, k) in const [
      (0.18, 0.26, Palette.night, 0.11, 1),
      (0.58, 0.14, Palette.teal, 0.07, 2),
      (0.92, 0.34, Palette.night, 0.07, 1),
    ]) {
      final rect = Rect.fromCenter(center: Offset.zero, width: size.width * width, height: size.longestSide * 2.2);
      final pulse = 0.7 + 0.3 * math.sin(tau * (v * k * 2 + x0));
      canvas
        ..save()
        ..translate(size.width * (x0 + 0.06 * math.sin(tau * (v * k + x0))), size.height * 0.3)
        ..rotate(-math.pi / 4)
        ..drawRect(
          rect,
          Paint()
            ..blendMode = BlendMode.plus
            ..shader = LinearGradient(
              colors: [
                color.withValues(alpha: 0),
                color.withValues(alpha: alpha * pulse),
                color.withValues(alpha: 0),
              ],
            ).createShader(rect),
        )
        ..restore();
    }

    final star = Paint();
    for (final s in _field.take(stars)) {
      final twinkle = 0.5 + 0.5 * math.sin(tau * (v * s.speed + s.phase));
      final a = 0.2 + 0.8 * twinkle;
      final p = Offset(s.x * size.width, s.y * size.height);
      star.color = _moon.withValues(alpha: a * s.bright);
      canvas.drawCircle(p, s.r, star);
      if (s.r > 1.3 && s.y > 0.16 && s.y < 0.86) {
        final len = s.r * (2 + 2.5 * twinkle), w = s.r * 0.35;
        star.color = _moon.withValues(alpha: a * 0.7);
        canvas.drawPath(
          Path()
            ..moveTo(p.dx, p.dy - len)
            ..quadraticBezierTo(p.dx + w, p.dy - w, p.dx + len, p.dy)
            ..quadraticBezierTo(p.dx + w, p.dy + w, p.dx, p.dy + len)
            ..quadraticBezierTo(p.dx - w, p.dy + w, p.dx - len, p.dy)
            ..quadraticBezierTo(p.dx - w, p.dy - w, p.dx, p.dy - len)
            ..close(),
          star,
        );
      }
    }

    for (final s in _field.take(stars ~/ 6)) {
      final y = ((s.y - v * s.speed) % 1) * size.height;
      final x = (s.x + 0.02 * math.sin(tau * (v * 2 + s.phase))) * size.width;
      final fade = math.sin((y / size.height) * math.pi);
      star.color = Palette.night.withValues(alpha: 0.5 * fade);
      canvas.drawCircle(Offset(x, y), s.r * 1.2, star);
    }
  }

  @override
  bool shouldRepaint(_SkyPainter old) => old.stars != stars;
}

final class _Star {
  const _Star(this.x, this.y, this.r, this.bright, this.phase, this.speed);
  final double x, y, r, bright, phase;
  final int speed;
}

List<_Star> _starField(int n) {
  final rnd = math.Random(7);
  return [
    for (var i = 0; i < n; i++)
      _Star(
        rnd.nextDouble(),
        rnd.nextDouble(),
        0.5 + math.pow(rnd.nextDouble(), 3) * 1.6,
        0.4 + 0.6 * rnd.nextDouble(),
        rnd.nextDouble(),
        1 + rnd.nextInt(4),
      ),
  ];
}

/// A card's face-down side: violet with fine diagonal hatching, an angular crest (a crescent inside two
/// diamonds), HUD brackets and a slow sheen. [charge] lights the crest and edge in the tier colour.
class _BackPainter extends CustomPainter {
  _BackPainter({
    required this.seed,
    required this.ambient,
    this.charge = 0,
    this.chargeColor = Palette.night,
    this.small = false,
  }) : super(repaint: ambient);
  final int seed;
  final Animation<double> ambient;
  final double charge;
  final Color chargeColor;
  final bool small;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size, v = ambient.value;
    canvas.drawRect(
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF261A52), Color(0xFF130D2E), Color(0xFF0A0A1C)],
        ).createShader(r),
    );

    final hatch = Paint()
      ..color = Palette.night.withValues(alpha: 0.07)
      ..strokeWidth = 1;
    for (var x = -size.height; x < size.width; x += small ? 7 : 10) {
      canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), hatch);
    }

    final band = (v * 4 + seed * 0.17) % 1 * 2.2 - 0.6;
    canvas.drawRect(
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment(band * 2 - 1.4, -1),
          end: Alignment(band * 2 - 0.6, 1),
          colors: [
            Colors.white.withValues(alpha: 0),
            Colors.white.withValues(alpha: 0.07),
            Colors.white.withValues(alpha: 0),
          ],
        ).createShader(r),
    );

    final c = Offset(size.width / 2, size.height * (small ? 0.46 : 0.45));
    final unit = size.shortestSide * (small ? 0.15 : 0.11);
    final accent = Color.lerp(Palette.night, chargeColor, charge)!;

    final glow = unit * (3.2 + 1.6 * charge);
    canvas.drawCircle(
      c,
      glow,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            accent.withValues(alpha: 0.28 + 0.55 * charge),
            accent.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: c, radius: glow)),
    );

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.miter
      ..color = accent.withValues(alpha: 0.85);
    canvas.drawPath(_diamond(c, unit * 2.35), line..strokeWidth = small ? 1 : 1.4);
    canvas.drawPath(_diamond(c, unit * 1.85), Paint()..color = const Color(0xFF0E0A24));
    canvas.drawPath(_diamond(c, unit * 1.85), line..strokeWidth = small ? 0.8 : 1);
    if (!small) {
      for (final d in const [Offset(0, -1), Offset(1, 0), Offset(0, 1), Offset(-1, 0)]) {
        canvas.drawLine(c + d * unit * 2.6, c + d * unit * 3.1, line..strokeWidth = 1.4);
      }
    }

    final moon = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: c, radius: unit)),
      Path()..addOval(Rect.fromCircle(center: c + Offset(unit * 0.42, -unit * 0.28), radius: unit * 0.82)),
    );
    canvas.drawPath(moon, Paint()..color = Color.lerp(_moon, Colors.white, charge)!);

    if (!small) {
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
    }

    final shape = small ? const CutCornerBorder(cut: 7) : _cardShape;
    canvas.drawPath(
      shape.getOuterPath(r.deflate(0.75 + charge)),
      Paint()
        ..color = accent.withValues(alpha: 0.6 + 0.4 * charge)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (small ? 1 : 1.5) + 1.5 * charge,
    );
  }

  @override
  bool shouldRepaint(_BackPainter old) => old.charge != charge || old.chargeColor != chargeColor || old.seed != seed;
}

/// Sparks pulled in from all sides while a card charges.
class _ChargePainter extends CustomPainter {
  _ChargePainter({required this.t, required this.color, required this.seed});
  final double t;
  final Color color;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), reach = size.longestSide * 0.62, rnd = math.Random(seed);
    final p = Paint()..blendMode = BlendMode.plus;
    for (var i = 0; i < 22; i++) {
      final a = i * 2 * math.pi / 22 + rnd.nextDouble() * 0.3;
      final lag = rnd.nextDouble() * 0.45;
      final k = ((t - lag) / (1 - lag)).clamp(0.0, 1.0);
      if (k == 0) continue;
      final dir = Offset(math.cos(a), math.sin(a)), side = Offset(-dir.dy, dir.dx);
      final head = c + dir * (reach * (1 - k) + size.shortestSide * 0.14);
      final tail = head + dir * (8 + 16 * k), w = 0.6 + 0.8 * rnd.nextDouble();
      p.color = Color.lerp(
        Colors.white,
        color,
        0.65,
      )!.withValues(alpha: Curves.easeIn.transform(k) * (1 - ((k - 0.85) / 0.15).clamp(0.0, 1.0)));
      canvas.drawPath(
        Path()
          ..moveTo(head.dx, head.dy)
          ..lineTo(tail.dx + side.dx * w, tail.dy + side.dy * w)
          ..lineTo(tail.dx - side.dx * w, tail.dy - side.dy * w)
          ..close(),
        p,
      );
    }
  }

  @override
  bool shouldRepaint(_ChargePainter old) => old.t != t || old.color != color;
}

/// A soft halo behind a card: its charge and burst glow, and the lasting aura of an opened top-tier card. A
/// stretched radial gradient: blurred shadows on animating cards dropped frames on a mid-range phone.
class _GlowPainter extends CustomPainter {
  _GlowPainter({required this.color, required this.strength});
  final Color color;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(1, size.height / size.width)
      ..drawCircle(
        Offset.zero,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: 0.85 * strength),
              color.withValues(alpha: 0.55 * strength),
              color.withValues(alpha: 0),
            ],
            stops: const [0, 0.7, 1],
          ).createShader(Rect.fromCircle(center: Offset.zero, radius: radius)),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_GlowPainter old) => old.strength != strength || old.color != color;
}

/// A highlight that runs round the edge of an opened top-tier card, like light catching metal.
class _RimPainter extends CustomPainter {
  _RimPainter({required this.spin, required this.color, required this.strength});
  final double spin, strength;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (strength == 0) return;
    final r = Offset.zero & size;
    canvas.drawPath(
      _cardShape.getOuterPath(r.deflate(1)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..shader = SweepGradient(
          transform: GradientRotation(spin * 2 * math.pi * 4),
          colors: [
            color.withValues(alpha: 0.5 * strength),
            Colors.white.withValues(alpha: 0.95 * strength),
            color.withValues(alpha: 0.5 * strength),
            color.withValues(alpha: 0.5 * strength),
          ],
          stops: const [0, 0.08, 0.2, 1],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(_RimPainter old) => old.spin != spin || old.strength != strength || old.color != color;
}

/// A radial bloom from a bursting top-tier card, added to the screen's light rather than laid over it.
class _BloomPainter extends CustomPainter {
  _BloomPainter({required this.origin, required this.color, required this.strength});
  final Offset origin;
  final Color color;
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.longestSide * 0.75;
    canvas.drawCircle(
      origin,
      radius,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.38 * strength),
            color.withValues(alpha: 0.24 * strength),
            color.withValues(alpha: 0),
          ],
          stops: const [0, 0.25, 1],
        ).createShader(Rect.fromCircle(center: origin, radius: radius)),
    );
  }

  @override
  bool shouldRepaint(_BloomPainter old) => old.strength != strength || old.origin != origin || old.color != color;
}

/// One card bursting open: a white-hot core, diamond shockwaves and a spray of sparks. Louder tiers get more
/// sparks, crystal shards and extra shockwaves.
final class _Burst {
  _Burst({
    required this.origin,
    required this.half,
    required this.color,
    required this.intensity,
    required this.reach,
    required this.born,
    required int seed,
  }) : sparks = _sparksFor(seed, intensity);
  final Offset origin;

  /// Half the card's size: sparks start just outside this ellipse.
  final Size half;
  final Color color;
  final int intensity;
  final double reach;
  final Duration born;
  final List<_Spark> sparks;

  static const life = Duration(milliseconds: 1700);
}

final class _Spark {
  const _Spark(
    this.angle,
    this.speed,
    this.size,
    this.life,
    this.spin,
    this.start, {
    required this.shard,
    required this.white,
  });
  final double angle, speed, size, life, spin;

  /// 0..1: how far outside the card's edge it starts.
  final double start;
  final bool shard, white;
}

List<_Spark> _sparksFor(int seed, int intensity) {
  final rnd = math.Random(seed);
  return [
    for (var i = 0; i < 24 + intensity * 16; i++)
      _Spark(
        rnd.nextDouble() * 2 * math.pi,
        240 + rnd.nextDouble() * (260 + 110.0 * intensity),
        1.2 + rnd.nextDouble() * 2.2,
        0.55 + rnd.nextDouble() * (0.6 + 0.1 * intensity),
        (rnd.nextDouble() - 0.5) * 14,
        rnd.nextDouble(),
        shard: intensity >= 2 && rnd.nextDouble() < 0.35,
        white: rnd.nextDouble() < 0.3,
      ),
  ];
}

/// Paints the bursts in two layers: the core and shockwaves behind the cards ([front] false), so they flare out
/// from around the card, and the sparks above them.
class _BurstPainter extends CustomPainter {
  _BurstPainter(this.bursts, this.clock, {required this.front}) : super(repaint: clock);
  final List<_Burst> bursts;
  final ValueListenable<Duration> clock;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    for (final b in bursts) {
      final t = (clock.value - b.born).inMicroseconds / 1e6;
      if (t < 0 || t > _Burst.life.inMicroseconds / 1e6) continue;
      if (front) {
        _sparks(canvas, b, t);
        continue;
      }
      _core(canvas, b, t);
      _ring(canvas, b, t, delay: 0, reach: b.reach * 2.2, width: 8, color: b.color);
      if (b.intensity >= 3) _ring(canvas, b, t, delay: 0.1, reach: b.reach * 3, width: 4, color: Colors.white);
      if (b.intensity >= 4) _ring(canvas, b, t, delay: 0.22, reach: b.reach * 4, width: 3, color: b.color);
    }
  }

  void _core(Canvas canvas, _Burst b, double t) {
    final k = (1 - t / 0.4).clamp(0.0, 1.0);
    if (k == 0) return;
    final radius = b.reach * (1.1 + 0.5 * (1 - k));
    canvas.drawCircle(
      b.origin,
      radius,
      Paint()
        ..blendMode = BlendMode.plus
        ..shader = RadialGradient(
          colors: [
            Colors.white.withValues(alpha: 0.85 * k),
            b.color.withValues(alpha: 0.55 * k),
            b.color.withValues(alpha: 0),
          ],
          stops: const [0, 0.35, 1],
        ).createShader(Rect.fromCircle(center: b.origin, radius: radius)),
    );
  }

  void _ring(
    Canvas canvas,
    _Burst b,
    double t, {
    required double delay,
    required double reach,
    required double width,
    required Color color,
  }) {
    final p = ((t - delay) / 0.6).clamp(0.0, 1.0);
    if (p == 0 || p == 1) return;
    final e = Curves.easeOutCubic.transform(p);
    final edge = _diamond(b.origin, reach * e), stroke = width * (1 - e) + 0.5;
    final paint = Paint()
      ..blendMode = BlendMode.plus
      ..style = PaintingStyle.stroke;
    canvas
      ..drawPath(
        edge,
        paint
          ..strokeWidth = stroke * 2.4
          ..color = color.withValues(alpha: (1 - p) * 0.22),
      )
      ..drawPath(
        edge,
        paint
          ..strokeWidth = stroke
          ..color = color.withValues(alpha: (1 - p) * 0.9),
      );
  }

  void _sparks(Canvas canvas, _Burst b, double t) {
    const drag = 3.4, gravity = 260.0;

    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..blendMode = BlendMode.plus;
    for (final s in b.sparks) {
      if (t > s.life) continue;
      final p = t / s.life;
      final dir = Offset(math.cos(s.angle), math.sin(s.angle));
      final rim = Offset(dir.dx * b.half.width, dir.dy * b.half.height) * (0.95 + 0.25 * s.start);
      final fly = s.speed / drag * (1 - math.exp(-drag * t));
      final pos = b.origin + rim + dir * fly + Offset(0, gravity * t * t * 0.5);
      final speed = s.speed * math.exp(-drag * t);
      final color = (s.white ? Colors.white : Color.lerp(Colors.white, b.color, 0.35 + 0.65 * math.min(1, p * 2))!)
          .withValues(alpha: 1 - p);
      if (s.shard) {
        final h = s.size * 1.45 * (t / 0.06).clamp(0.0, 1.0);
        canvas.save();
        canvas.translate(pos.dx, pos.dy);
        canvas.rotate(s.spin * t);
        canvas.drawPath(
          Path()
            ..moveTo(0, -h * 1.6)
            ..lineTo(h * 0.7, 0)
            ..lineTo(0, h * 1.6)
            ..lineTo(-h * 0.7, 0)
            ..close(),
          paint..color = color,
        );
        canvas.restore();
      } else {
        paint
          ..color = color
          ..strokeWidth = s.size;
        canvas.drawLine(pos - dir * math.min(speed * 0.032, fly), pos, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_BurstPainter old) => false;
}
