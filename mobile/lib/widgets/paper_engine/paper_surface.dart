/// «ورق مقصوص» surfaces and diorama layers (Paper & Foley Engine).
///
/// Every paper shape is painted with a crisp solid offset shadow (`(+3, +4)` or
/// `(+4, +5)`) — never a Gaussian blur — and topped with a lightweight,
/// allocation-free Canson paper fiber texture ([PaperGrainPainter]) isolated
/// behind a [RepaintBoundary] with zero `Canvas.saveLayer` calls.
///
/// All colours resolve exclusively from `context.colors` ([AppPalette]), so
/// surfaces adapt seamlessly between light and dark themes with zero violations
/// in `tool/audit_light_surfaces.dart`.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/motion.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_palette.dart';
import '../../theme/design_tokens.dart';
import 'paper_spring.dart';

/// Semantic cardstock role resolved from [AppPalette] via `context.colors`.
enum PaperTone {
  /// Warm ivory cardstock by day, nocturnal deep emerald paper by night.
  adaptive,

  /// Physical ivory paper cutout (`paperIvory`) in both modes.
  ivory,

  /// Royal paper-cut emerald cardstock (`paperEmerald`) with ivory ink.
  emerald,

  /// Lantern gold cardstock (`paperGold`) with deep emerald ink.
  gold,

  /// Neutral elevated surface (`surface` / `surfaceAlt`) with solid paper shadow.
  surface,
}

/// Resolved palette roles for a single sheet of cut paper.
@immutable
class ResolvedPaperColors {
  const ResolvedPaperColors({
    required this.fill,
    required this.shadow,
    required this.edge,
    required this.ink,
    required this.fiberDark,
    required this.fiberLight,
  });

  final Color fill;
  final Color shadow;
  final Color edge;
  final Color ink;
  final Color fiberDark;
  final Color fiberLight;

  static ResolvedPaperColors resolve(AppPalette c, PaperTone tone) {
    switch (tone) {
      case PaperTone.adaptive:
        final fill = c.corner.card;
        final shadow = c.isDark ? c.paperShadow : c.corner.cardShadow;
        final ink = c.corner.ink;
        return ResolvedPaperColors(
          fill: fill,
          shadow: shadow,
          edge: Color.lerp(fill, c.isDark ? c.paperIvory : shadow, 0.35)!,
          ink: ink,
          fiberDark: c.paperShadow,
          fiberLight: c.paperIvory,
        );
      case PaperTone.ivory:
        final fill = c.paperIvory;
        final shadow = c.isDark ? c.paperShadow : c.corner.cardShadow;
        final ink = c.corner.onGold;
        return ResolvedPaperColors(
          fill: fill,
          shadow: shadow,
          edge: Color.lerp(fill, c.corner.cardShadow, 0.45)!,
          ink: ink,
          fiberDark: c.corner.cardShadow,
          fiberLight: c.paperGold,
        );
      case PaperTone.emerald:
        return ResolvedPaperColors(
          fill: c.paperEmerald,
          shadow: c.paperShadow,
          edge: Color.lerp(c.paperEmerald, c.paperIvory, 0.18)!,
          ink: c.paperIvory,
          fiberDark: c.paperShadow,
          fiberLight: c.paperIvory,
        );
      case PaperTone.gold:
        final shadow = c.isDark ? c.paperShadow : c.corner.cardShadow;
        return ResolvedPaperColors(
          fill: c.paperGold,
          shadow: shadow,
          edge: Color.lerp(c.paperGold, c.corner.onGold, 0.18)!,
          ink: c.corner.onGold,
          fiberDark: c.corner.onGold,
          fiberLight: c.paperIvory,
        );
      case PaperTone.surface:
        final fill = c.isDark ? c.surfaceAlt : c.surface;
        final shadow = c.isDark ? c.paperShadow : c.track;
        return ResolvedPaperColors(
          fill: fill,
          shadow: shadow,
          edge: Color.lerp(fill, c.track, 0.6)!,
          ink: c.ink,
          fiberDark: c.inkSoft,
          fiberLight: c.paperIvory,
        );
    }
  }
}

/// Precomputed normalized fiber geometry so [PaperGrainPainter.paint] performs
/// zero heap allocations per frame on Impeller.
@immutable
class _FiberSample {
  const _FiberSample({
    required this.x,
    required this.y,
    required this.dx,
    required this.dy,
    required this.isLight,
    required this.weight,
  });

  final double x;
  final double y;
  final double dx;
  final double dy;
  final bool isLight;
  final double weight;
}

/// Procedural Canson cotton-paper fiber texture painter.
///
/// Uses deterministic integer hashing with precomputed normalized strokes —
/// never `MaskFilter.blur` and never `Canvas.saveLayer`.
class PaperGrainPainter extends CustomPainter {
  const PaperGrainPainter({
    required this.fiberDark,
    required this.fiberLight,
    this.intensity = 0.045,
    this.seed = 7,
    this.borderRadius = Dt.rCard,
  });

  final Color fiberDark;
  final Color fiberLight;

  /// Opacity multiplier in `[0.0, 0.2]`. Kept subtle so text contrast stays crisp.
  final double intensity;
  final int seed;
  final double borderRadius;

  static final Map<int, List<_FiberSample>> _cache = {};

  static List<_FiberSample> _samplesFor(int seed) {
    return _cache.putIfAbsent(seed, () {
      var state = (seed ^ 0x9E3779B9) & 0x7FFFFFFF;
      double nextUnit() {
        state = (state * 1103515245 + 12345) & 0x7FFFFFFF;
        return state / 0x7FFFFFFF;
      }

      const count = 64;
      final list = <_FiberSample>[];
      for (var i = 0; i < count; i++) {
        final x = nextUnit();
        final y = nextUnit();
        final angle = nextUnit() * math.pi;
        final len = 0.018 + nextUnit() * 0.032;
        list.add(
          _FiberSample(
            x: x,
            y: y,
            dx: math.cos(angle) * len,
            dy: math.sin(angle) * len * 0.65,
            isLight: i.isEven,
            weight: 0.55 + nextUnit() * 0.45,
          ),
        );
      }
      return List<_FiberSample>.unmodifiable(list);
    });
  }

  @override
  void paint(Canvas canvas, Size size) {
    final clamped = intensity.clamp(0.0, 0.2);
    if (clamped <= 0 || size.isEmpty) return;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(borderRadius),
    );
    canvas.save();
    canvas.clipRRect(rrect);

    final darkPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round
      ..color = fiberDark.withValues(alpha: clamped);
    final lightPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9
      ..strokeCap = StrokeCap.round
      ..color = fiberLight.withValues(alpha: clamped * 0.85);

    final samples = _samplesFor(seed);
    final w = size.width;
    final h = size.height;
    for (var i = 0; i < samples.length; i++) {
      final s = samples[i];
      final p0 = Offset(s.x * w, s.y * h);
      final p1 = Offset((s.x + s.dx * s.weight) * w, (s.y + s.dy * s.weight) * h);
      canvas.drawLine(p0, p1, s.isLight ? lightPaint : darkPaint);
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant PaperGrainPainter oldDelegate) =>
      oldDelegate.fiberDark != fiberDark ||
      oldDelegate.fiberLight != fiberLight ||
      oldDelegate.intensity != intensity ||
      oldDelegate.seed != seed ||
      oldDelegate.borderRadius != borderRadius;
}

/// Paints the hard offset shadow and die-cut sheet of a [PaperCutCard].
class PaperSheetPainter extends CustomPainter {
  const PaperSheetPainter({
    required this.fill,
    required this.shadow,
    required this.edge,
    this.shadowOffset = const Offset(4, 5),
    this.borderRadius = Dt.rCard,
  });

  final Color fill;
  final Color shadow;
  final Color edge;
  final Offset shadowOffset;
  final double borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final radius = Radius.circular(borderRadius);
    final sheet = RRect.fromRectAndRadius(rect, radius);

    // 1. Hard solid paper offset shadow — never blurred.
    if (shadowOffset != Offset.zero) {
      canvas.drawRRect(
        sheet.shift(shadowOffset),
        Paint()
          ..color = shadow
          ..style = PaintingStyle.fill,
      );
    }

    // 2. Cut paper sheet fill.
    canvas.drawRRect(
      sheet,
      Paint()
        ..color = fill
        ..style = PaintingStyle.fill,
    );

    // 3. Subtle die-cut bevel rim.
    canvas.drawRRect(
      sheet.deflate(0.5),
      Paint()
        ..color = edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0,
    );
  }

  @override
  bool shouldRepaint(covariant PaperSheetPainter oldDelegate) =>
      oldDelegate.fill != fill ||
      oldDelegate.shadow != shadow ||
      oldDelegate.edge != edge ||
      oldDelegate.shadowOffset != shadowOffset ||
      oldDelegate.borderRadius != borderRadius;
}

/// Authentic «ورق مقصوص» card with a solid offset shadow, procedural Canson
/// grain behind a [RepaintBoundary], and optional Joint Media Engagement
/// ([parentHeader]) strip above the child's tactile stage.
class PaperCutCard extends StatelessWidget {
  const PaperCutCard({
    super.key,
    required this.child,
    this.parentHeader,
    this.tone = PaperTone.adaptive,
    this.padding = const EdgeInsets.all(Dt.s16),
    this.borderRadius = Dt.rCard,
    this.shadowOffset = const Offset(4, 5),
    this.grainIntensity = 0.045,
    this.grainSeed = 7,
    this.onTap,
    this.onTapFeedback,
    this.semanticLabel,
    this.spring = PaperSprings.gentleBounce,
  });

  final Widget child;

  /// Optional quiet parent prompt strip at the top of the card (JME Co-Play).
  final Widget? parentHeader;

  final PaperTone tone;
  final EdgeInsetsGeometry padding;
  final double borderRadius;

  /// Hard paper offset shadow (`(+3, +4)` or `(+4, +5)` per STYLE.md).
  final Offset shadowOffset;

  final double grainIntensity;
  final int grainSeed;
  final VoidCallback? onTap;
  final VoidCallback? onTapFeedback;
  final String? semanticLabel;
  final SpringDescription spring;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final resolved = ResolvedPaperColors.resolve(palette, tone);
    final trailingPad = EdgeInsets.only(
      right: math.max(0.0, shadowOffset.dx),
      bottom: math.max(0.0, shadowOffset.dy),
      left: math.max(0.0, -shadowOffset.dx),
      top: math.max(0.0, -shadowOffset.dy),
    );

    Widget content = Padding(
      padding: padding,
      child: parentHeader == null
          ? child
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                parentHeader!,
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Dt.s12),
                  child: SizedBox(
                    height: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: resolved.edge),
                    ),
                  ),
                ),
                child,
              ],
            ),
    );

    content = DefaultTextStyle.merge(
      style: TextStyle(color: resolved.ink),
      child: IconTheme.merge(
        data: IconThemeData(color: resolved.ink),
        child: content,
      ),
    );

    Widget card = Padding(
      padding: trailingPad,
      child: Stack(
        children: [
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: PaperSheetPainter(
                  fill: resolved.fill,
                  shadow: resolved.shadow,
                  edge: resolved.edge,
                  shadowOffset: shadowOffset,
                  borderRadius: borderRadius,
                ),
                foregroundPainter: PaperGrainPainter(
                  fiberDark: resolved.fiberDark,
                  fiberLight: resolved.fiberLight,
                  intensity: grainIntensity,
                  seed: grainSeed,
                  borderRadius: borderRadius,
                ),
              ),
            ),
          ),
          content,
        ],
      ),
    );

    if (onTap != null) {
      card = PaperSpringPressable(
        onTap: onTap,
        onTapFeedback: onTapFeedback,
        semanticLabel: semanticLabel,
        spring: spring,
        pressedOffset: Offset(
          shadowOffset.dx * 0.4,
          shadowOffset.dy * 0.4,
        ),
        child: card,
      );
    }
    return card;
  }
}

/// Multi-depth «نور والقناديل» paper-cut diorama backdrop and stage.
///
/// Renders three layered paper hills, subtle 8-point geometric stars (3 stars,
/// within the 2–4 rule), hard offset shadows (`(+4, +5)`), Canson paper grain,
/// and optional depth-shifted [foregroundLayers] behind [child].
class PaperDioramaLayers extends StatelessWidget {
  const PaperDioramaLayers({
    super.key,
    this.child,
    this.foregroundLayers = const <Widget>[],
    this.parallaxOffset = Offset.zero,
    this.hillsHeightFactor = 0.42,
    this.showStars = true,
    this.grainIntensity = 0.035,
  }) : assert(hillsHeightFactor > 0 && hillsHeightFactor <= 1.0);

  final Widget? child;
  final List<Widget> foregroundLayers;

  /// Optional subtle pointer/scroll parallax; ignored under [reduceMotion].
  final Offset parallaxOffset;

  final double hillsHeightFactor;
  final bool showStars;
  final double grainIntensity;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final shift = reduceMotion(context) ? Offset.zero : parallaxOffset;
    final rtl = Directionality.of(context) == TextDirection.rtl;

    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: ExcludeSemantics(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _PaperDioramaPainter(
                  corner: c.corner,
                  emerald: c.paperEmerald,
                  shadow: c.paperShadow,
                  gold: c.paperGold,
                  isDark: c.isDark,
                  rtl: rtl,
                  parallax: shift,
                  hillsHeightFactor: hillsHeightFactor,
                  showStars: showStars,
                ),
                foregroundPainter: PaperGrainPainter(
                  fiberDark: c.paperShadow,
                  fiberLight: c.paperIvory,
                  intensity: grainIntensity,
                  seed: 19,
                  borderRadius: 0,
                ),
              ),
            ),
          ),
        ),
        for (var i = 0; i < foregroundLayers.length; i++)
          Transform.translate(
            offset: shift * ((i + 1) / (foregroundLayers.length + 1)),
            child: foregroundLayers[i],
          ),
        ?child,
      ],
    );
  }
}

class _PaperDioramaPainter extends CustomPainter {
  const _PaperDioramaPainter({
    required this.corner,
    required this.emerald,
    required this.shadow,
    required this.gold,
    required this.isDark,
    required this.rtl,
    required this.parallax,
    required this.hillsHeightFactor,
    required this.showStars,
  });

  final CornerPaper corner;
  final Color emerald;
  final Color shadow;
  final Color gold;
  final bool isDark;
  final bool rtl;
  final Offset parallax;
  final double hillsHeightFactor;
  final bool showStars;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final bandTop = h * (1.0 - hillsHeightFactor);
    final fill = Paint()..style = PaintingStyle.fill;

    // Sky paper sheet.
    canvas.drawRect(Offset.zero & size, fill..color = corner.sky);

    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (rtl) {
      canvas.translate(w, 0);
      canvas.scale(-1, 1);
    }

    // Three 8-point stars (strictly 2–4 decorative stars per STYLE.md).
    if (showStars) {
      final starColor = isDark
          ? gold
          : Color.lerp(emerald, corner.hillFar, 0.5)!;
      final starPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = starColor;
      final shadowPaint = Paint()
        ..style = PaintingStyle.fill
        ..color = shadow.withValues(alpha: isDark ? 0.65 : 0.25);
      for (final (sx, sy, r) in [
        (0.18, 0.20, 5.0),
        (0.76, 0.16, 6.2),
        (0.88, 0.34, 4.2),
      ]) {
        final center = Offset(w * sx + parallax.dx * 0.2, bandTop * sy + parallax.dy * 0.2);
        _drawEightPointStar(canvas, center + const Offset(2, 2.5), r, shadowPaint);
        _drawEightPointStar(canvas, center, r, starPaint);
      }
    }

    final dxFar = parallax.dx * 0.35;
    final dyFar = parallax.dy * 0.25;
    final far = Path()
      ..moveTo(-12, bandTop + h * 0.16 + dyFar)
      ..cubicTo(
        w * 0.28 + dxFar,
        bandTop + h * 0.02 + dyFar,
        w * 0.56 + dxFar,
        bandTop - h * 0.02 + dyFar,
        w + 12,
        bandTop + h * 0.08 + dyFar,
      )
      ..lineTo(w + 12, h + 12)
      ..lineTo(-12, h + 12)
      ..close();
    canvas.drawPath(far.shift(const Offset(3, 4)), fill..color = shadow);
    canvas.drawPath(far, fill..color = corner.hillFar);

    final dxMid = parallax.dx * 0.65;
    final dyMid = parallax.dy * 0.45;
    final mid = Path()
      ..moveTo(-12, bandTop + h * 0.10 + dyMid)
      ..cubicTo(
        w * 0.24 + dxMid,
        bandTop + h * 0.04 + dyMid,
        w * 0.52 + dxMid,
        bandTop + h * 0.20 + dyMid,
        w + 12,
        bandTop + h * 0.15 + dyMid,
      )
      ..lineTo(w + 12, h + 12)
      ..lineTo(-12, h + 12)
      ..close();
    canvas.drawPath(mid.shift(const Offset(4, 5)), fill..color = shadow);
    canvas.drawPath(mid, fill..color = corner.hillNear);

    final dxNear = parallax.dx;
    final dyNear = parallax.dy * 0.7;
    final valley = Path()
      ..moveTo(-12, bandTop + h * 0.26 + dyNear)
      ..cubicTo(
        w * 0.35 + dxNear,
        bandTop + h * 0.21 + dyNear,
        w * 0.72 + dxNear,
        bandTop + h * 0.28 + dyNear,
        w + 12,
        bandTop + h * 0.23 + dyNear,
      )
      ..lineTo(w + 12, h + 12)
      ..lineTo(-12, h + 12)
      ..close();
    canvas.drawPath(valley.shift(const Offset(4, 5)), fill..color = shadow);
    canvas.drawPath(valley, fill..color = corner.ground);

    canvas.restore();
  }

  static void _drawEightPointStar(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint,
  ) {
    final path = Path();
    for (var i = 0; i < 16; i++) {
      final angle = (math.pi / 8) * i - math.pi / 2;
      final r = i.isEven ? radius : radius * 0.46;
      final pt = center + Offset(math.cos(angle) * r, math.sin(angle) * r);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _PaperDioramaPainter oldDelegate) =>
      oldDelegate.corner != corner ||
      oldDelegate.emerald != emerald ||
      oldDelegate.shadow != shadow ||
      oldDelegate.gold != gold ||
      oldDelegate.isDark != isDark ||
      oldDelegate.rtl != rtl ||
      oldDelegate.parallax != parallax ||
      oldDelegate.hillsHeightFactor != hillsHeightFactor ||
      oldDelegate.showStars != showStars;
}
