import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

/// The app's colours. Everything on screen picks from these, never from raw hex values.
abstract final class Palette {
  static const ink = Color(0xFF0F1923); // page background
  static const deep = Color(0xFF0A1118); // nav bar, sheets
  static const panel = Color(0xFF1A2631); // cards
  static const panelHigh = Color(0xFF233240); // raised: chips, inputs, menus
  static const line = Color(0x24ECE8E1);
  static const red = Color(0xFFFF4655);
  static const bone = Color(0xFFECE8E1); // primary text
  static const muted = Color(0xFF8E9AA3); // secondary text
  static const night = Color(0xFF9D7BFF); // Night Market accent
  static const success = Color(0xFF4FE3A8);
  static const teal = Color(0xFF55C7B7); // second chart series
  static const amber = Color(0xFFF5B841); // party stripe accent
  static const sky = Color(0xFF5AA9FF); // party stripe accent
  static const redWash = Color(0x33FF4655); // error banner fill
}

const display = 'BebasNeue';
const body = 'Barlow';

/// A panel with its bottom-right corner (and optionally its top-left) cut off at 45°, the game's signature shape.
class CutCornerBorder extends OutlinedBorder {
  const CutCornerBorder({super.side, this.cut = 10, this.topLeft = false});

  final double cut;
  final bool topLeft;

  Path _path(Rect r) {
    final c = cut.clamp(0.0, r.shortestSide / 2);
    final tl = topLeft ? c : 0.0;
    return Path()
      ..moveTo(r.left + tl, r.top)
      ..lineTo(r.right, r.top)
      ..lineTo(r.right, r.bottom - c)
      ..lineTo(r.right - c, r.bottom)
      ..lineTo(r.left, r.bottom)
      ..lineTo(r.left, r.top + tl)
      ..close();
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.all(side.strokeInset);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _path(rect.deflate(side.strokeInset));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _path(rect);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    canvas.drawPath(_path(rect.deflate(side.strokeInset / 2)), side.toPaint());
  }

  @override
  CutCornerBorder copyWith({BorderSide? side, double? cut, bool? topLeft}) =>
      CutCornerBorder(side: side ?? this.side, cut: cut ?? this.cut, topLeft: topLeft ?? this.topLeft);

  @override
  ShapeBorder scale(double t) => CutCornerBorder(side: side.scale(t), cut: cut * t, topLeft: topLeft);

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is CutCornerBorder
      ? CutCornerBorder(side: BorderSide.lerp(a.side, side, t), cut: lerpDouble(a.cut, cut, t)!, topLeft: topLeft)
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is CutCornerBorder
      ? CutCornerBorder(side: BorderSide.lerp(side, b.side, t), cut: lerpDouble(cut, b.cut, t)!, topLeft: b.topLeft)
      : super.lerpTo(b, t);

  @override
  bool operator ==(Object other) =>
      other is CutCornerBorder && other.side == side && other.cut == cut && other.topLeft == topLeft;

  @override
  int get hashCode => Object.hash(side, cut, topLeft);
}

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: Palette.red,
    onPrimary: Colors.white,
    secondary: Palette.bone,
    onSecondary: Palette.ink,
    tertiary: Palette.night,
    surface: Palette.ink,
    onSurface: Palette.bone,
    onSurfaceVariant: Palette.muted,
    surfaceContainerLowest: Palette.deep,
    surfaceContainerLow: Palette.panel,
    surfaceContainer: Palette.panel,
    surfaceContainerHigh: Palette.panelHigh,
    surfaceContainerHighest: Palette.panelHigh,
    outline: Palette.line,
    outlineVariant: Palette.line,
    error: Color(0xFFFF6B6B),
  );

  TextStyle d(double size, {double spacing = 1}) =>
      TextStyle(fontFamily: display, fontSize: size, height: 1, letterSpacing: spacing, color: Palette.bone);
  TextStyle b(double size, FontWeight w, {double spacing = 0, Color color = Palette.bone}) =>
      TextStyle(fontFamily: body, fontSize: size, fontWeight: w, letterSpacing: spacing, color: color);

  final text = TextTheme(
    displayLarge: d(64),
    displayMedium: d(48),
    displaySmall: d(40),
    headlineLarge: d(36),
    headlineMedium: d(32),
    headlineSmall: d(28),
    titleLarge: d(24, spacing: 1.2),
    titleMedium: b(16, FontWeight.w600),
    titleSmall: b(14, FontWeight.w600),
    bodyLarge: b(16, FontWeight.w400),
    bodyMedium: b(14, FontWeight.w400),
    bodySmall: b(12, FontWeight.w400, color: Palette.muted),
    labelLarge: b(14, FontWeight.w700, spacing: 1),
    labelMedium: b(12, FontWeight.w600, spacing: 1.2),
    labelSmall: b(11, FontWeight.w600, spacing: 1.4, color: Palette.muted),
  );

  const cut = CutCornerBorder(cut: 8);
  final buttonText = b(14, FontWeight.w700, spacing: 1.6);

  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: Palette.ink,
    fontFamily: body,
    textTheme: text,
    splashFactory: InkSparkle.splashFactory,
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
    }),
    appBarTheme: AppBarTheme(
      backgroundColor: Palette.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: d(26, spacing: 1.5),
    ),
    cardTheme: const CardThemeData(
      color: Palette.panel,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: CutCornerBorder(cut: 12),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: Palette.red,
        foregroundColor: Colors.white,
        shape: cut,
        textStyle: buttonText,
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: Palette.bone,
        shape: cut,
        side: const BorderSide(color: Palette.line),
        textStyle: buttonText,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: Palette.bone, textStyle: buttonText, shape: cut),
    ),
    iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: Palette.bone)),
    chipTheme: ChipThemeData(
      backgroundColor: Palette.panel,
      selectedColor: Palette.red,
      side: const BorderSide(color: Palette.line),
      shape: const CutCornerBorder(cut: 6, side: BorderSide(color: Palette.line)),
      labelStyle: b(13, FontWeight.w600, spacing: 0.4),
      secondaryLabelStyle: b(13, FontWeight.w700, spacing: 0.4, color: Colors.white),
      showCheckmark: false,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    ),
    segmentedButtonTheme: SegmentedButtonThemeData(
      style: SegmentedButton.styleFrom(
        shape: const CutCornerBorder(cut: 6),
        side: const BorderSide(color: Palette.line),
        backgroundColor: Palette.panel,
        foregroundColor: Palette.muted,
        selectedBackgroundColor: Palette.bone,
        selectedForegroundColor: Palette.ink,
        textStyle: b(13, FontWeight.w700, spacing: 0.6),
        visualDensity: VisualDensity.compact,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Palette.panel,
      hintStyle: b(14, FontWeight.w400, color: Palette.muted),
      prefixIconColor: Palette.muted,
      suffixIconColor: Palette.muted,
      border: const UnderlineInputBorder(borderSide: BorderSide(color: Palette.line)),
      enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Palette.line)),
      focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: Palette.red, width: 2)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Palette.deep,
      surfaceTintColor: Colors.transparent,
      dragHandleColor: Palette.muted,
      shape: BeveledRectangleBorder(
        borderRadius: BorderRadius.only(topLeft: Radius.circular(18), topRight: Radius.circular(18)),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Palette.panel,
      surfaceTintColor: Colors.transparent,
      shape: const CutCornerBorder(cut: 16),
      titleTextStyle: d(28, spacing: 1.2),
      contentTextStyle: b(15, FontWeight.w400, color: Palette.muted),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: Palette.panelHigh,
      contentTextStyle: b(14, FontWeight.w500),
      shape: const CutCornerBorder(cut: 8, side: BorderSide(color: Palette.line)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Palette.panelHigh,
      surfaceTintColor: Colors.transparent,
      shape: const CutCornerBorder(cut: 8),
      textStyle: b(14, FontWeight.w500),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: Palette.red, linearTrackColor: Palette.line),
    listTileTheme: ListTileThemeData(
      iconColor: Palette.muted,
      titleTextStyle: b(15, FontWeight.w600),
      subtitleTextStyle: b(13, FontWeight.w400, color: Palette.muted),
    ),
    dividerTheme: const DividerThemeData(color: Palette.line, space: 1, thickness: 1),
    tooltipTheme: TooltipThemeData(
      decoration: const ShapeDecoration(color: Palette.panelHigh, shape: CutCornerBorder(cut: 4)),
      textStyle: b(12, FontWeight.w600),
    ),
  );
}
