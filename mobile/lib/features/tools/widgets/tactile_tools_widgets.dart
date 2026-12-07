/// Tactile «ورق مقصوص» widgets for the daily tools:
///   1. [TasbeehBeadCord] — wooden/paper 33-bead rosary loop with golden
///      witness finial (شاهد المسبحة) and spring-driven bead sliding on tap or
///      finger drag.
///   2. [HijriLunarObservatoryCard] — live paper-cut lunar phase observatory
///      rendering the exact Hijri lunar phase (`1..30`) inside a [PaperCutCard].
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/motion.dart';
import '../../../l10n/content_direction.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_palette.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/paper_engine/paper_spring.dart';
import '../../../widgets/paper_engine/paper_surface.dart';
import '../data/hijri_date.dart';

/// Number of beads in one visual loop of the paper/wooden tasbeeh cord.
const int kTasbeehLoopBeads = 33;

/// Eager pointer recognizer for the bead cord so vertical/horizontal scrollables
/// never steal a deliberate bead flick, while single taps still advance cleanly.
class _EagerCordGestureRecognizer extends OneSequenceGestureRecognizer {
  _EagerCordGestureRecognizer({
    required this.onBeadAdvance,
    required this.onDragFraction,
    required this.onDragRelease,
  });

  final VoidCallback onBeadAdvance;
  final ValueChanged<double> onDragFraction;
  final VoidCallback onDragRelease;

  static const double _stepPixels = 34.0;
  static const double _tapSlop = 16.0;

  Offset? _down;
  Offset? _last;
  double _totalMoved = 0.0;
  double _accum = 0.0;
  bool _advancedInGesture = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    startTrackingPointer(event.pointer, event.transform);
    resolve(GestureDisposition.accepted);
    _down = event.localPosition;
    _last = event.localPosition;
    _totalMoved = 0.0;
    _accum = 0.0;
    _advancedInGesture = false;
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      final prev = _last ?? event.localPosition;
      final delta = event.localPosition - prev;
      _last = event.localPosition;
      _totalMoved += delta.distance;

      // Pulling a bead downward or sliding sideways along the lower arc both
      // advance the cord naturally under one thumb.
      final pull = delta.dy + delta.dx.abs() * 0.72;
      _accum += pull;

      while (_accum >= _stepPixels) {
        _accum -= _stepPixels;
        _advancedInGesture = true;
        onBeadAdvance();
      }
      if (_accum < -_stepPixels * 0.5) {
        _accum = -_stepPixels * 0.5;
      }
      onDragFraction((_accum / _stepPixels).clamp(-0.35, 0.98));
    } else if (event is PointerUpEvent) {
      if (!_advancedInGesture &&
          _down != null &&
          _totalMoved <= _tapSlop) {
        onBeadAdvance();
      }
      onDragRelease();
      stopTrackingPointer(event.pointer);
      _reset();
    } else if (event is PointerCancelEvent) {
      onDragRelease();
      stopTrackingPointer(event.pointer);
      _reset();
    }
  }

  void _reset() {
    _down = null;
    _last = null;
    _totalMoved = 0.0;
    _accum = 0.0;
    _advancedInGesture = false;
  }

  @override
  String get debugDescription => 'tasbeehEagerCord';

  @override
  void didStopTrackingLastPointer(int pointer) {}
}

/// Interactive tactile tasbeeh bead cord with 33 loop beads, a golden witness
/// finial (شاهد المسبحة), and a sliding lower strand driven by [PaperSprings].
class TasbeehBeadCord extends StatefulWidget {
  const TasbeehBeadCord({
    super.key,
    required this.count,
    required this.target,
    required this.complete,
    required this.onAdvance,
    required this.centerChild,
  });

  final int count;
  final int? target;
  final bool complete;
  final VoidCallback onAdvance;
  final Widget centerChild;

  @override
  State<TasbeehBeadCord> createState() => _TasbeehBeadCordState();
}

class _TasbeehBeadCordState extends State<TasbeehBeadCord>
    with SingleTickerProviderStateMixin {
  late final AnimationController _slideController =
      AnimationController.unbounded(value: 0.0, vsync: this);

  double _dragPreview = 0.0;
  bool _reducedMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = reduceMotion(context);
    if (_reducedMotion && _slideController.isAnimating) {
      _slideController
        ..stop()
        ..value = 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant TasbeehBeadCord oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.count > oldWidget.count) {
      _triggerSlideSpring();
    } else if (widget.count == 0 && oldWidget.count != 0) {
      _slideController
        ..stop()
        ..value = 0.0;
    }
  }

  void _triggerSlideSpring() {
    if (_reducedMotion || !mounted) {
      _slideController
        ..stop()
        ..value = 0.0;
      return;
    }
    // Start displaced at -1.0 (previous bead station) and snap to 0.0 rest.
    _slideController.value = -1.0;
    _slideController.animateWith(
      PaperSprings.simulation(
        PaperSprings.pebbleSnap,
        start: -1.0,
        end: 0.0,
        velocity: 2.2,
      ),
    );
  }

  void _onDragFraction(double fraction) {
    if (_reducedMotion || !mounted) return;
    setState(() => _dragPreview = fraction);
  }

  void _onDragRelease() {
    if (!mounted || _dragPreview == 0.0) return;
    setState(() => _dragPreview = 0.0);
  }

  @override
  void dispose() {
    _slideController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final reduced = reduceMotion(context);
    final litBeads = widget.count == 0
        ? 0
        : (widget.complete && widget.target == kTasbeehLoopBeads
            ? kTasbeehLoopBeads
            : (widget.count % kTasbeehLoopBeads == 0
                ? kTasbeehLoopBeads
                : widget.count % kTasbeehLoopBeads));

    return FocusableActionDetector(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onAdvance();
            return null;
          },
        ),
      },
      child: RawGestureDetector(
        key: const ValueKey('tasbeeh_bead_cord'),
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        gestures: <Type, GestureRecognizerFactory>{
          _EagerCordGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<_EagerCordGestureRecognizer>(
            () => _EagerCordGestureRecognizer(
              onBeadAdvance: widget.onAdvance,
              onDragFraction: _onDragFraction,
              onDragRelease: _onDragRelease,
            ),
            (_) {},
          ),
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: 260,
            minHeight: 260,
            maxWidth: 360,
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: ExcludeSemantics(
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _slideController,
                      builder: (context, _) {
                        final slideOffset = reduced
                            ? 0.0
                            : (_slideController.value + _dragPreview)
                                .clamp(-1.25, 1.25);
                        return CustomPaint(
                          painter: TasbeehCordPainter(
                            palette: palette,
                            litBeads: litBeads,
                            totalBeads: kTasbeehLoopBeads,
                            slideOffset: slideOffset,
                            complete: widget.complete,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(44, 52, 44, 58),
                child: widget.centerChild,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Paints the 33-bead paper-cut rosary loop, the carved golden witness finial
/// (شاهد المسبحة الذهبي) at the crown, and the active sliding thumb strand at
/// the bottom with crisp `(+3, +4)` solid paper shadows.
class TasbeehCordPainter extends CustomPainter {
  const TasbeehCordPainter({
    required this.palette,
    required this.litBeads,
    required this.totalBeads,
    required this.slideOffset,
    required this.complete,
  });

  final AppPalette palette;
  final int litBeads;
  final int totalBeads;

  /// Spring displacement in `[-1.25, 1.25]` (`0.0` at rest).
  final double slideOffset;
  final bool complete;

  static const Offset _shadowShift = Offset(3, 4);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final cx = size.width / 2;
    final cy = size.height * 0.49;
    final rx = math.min(size.width * 0.41, 142.0);
    final ry = math.min(size.height * 0.37, 124.0);

    final shadowPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = palette.paperShadow;
    final cordShadowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round
      ..color = palette.paperShadow;
    final cordPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8
      ..strokeCap = StrokeCap.round
      ..color = Color.lerp(palette.paperGold, palette.paperIvory, 0.35)!;

    // 1. Warm oval rosary cord + hard offset shadow.
    final ovalRect = Rect.fromCenter(
      center: Offset(cx, cy),
      width: rx * 2,
      height: ry * 2,
    );
    canvas.drawOval(ovalRect.shift(_shadowShift), cordShadowPaint);
    canvas.drawOval(ovalRect, cordPaint);

    // 2. Golden Witness / Imama (شاهد المسبحة الذهبي) at the top crown (-π/2).
    final crown = Offset(cx, cy - ry);
    _drawGoldenWitness(canvas, crown, shadowPaint);

    // 3. 33 loop beads distributed along the cord from the right of the witness
    //    clockwise around to the left of the witness.
    const startGap = 0.20; // radians reserved for the witness finial
    final arcSpan = 2 * math.pi - startGap * 2;
    final beadRadius = (math.min(rx, ry) * 0.082).clamp(6.5, 10.5);

    for (var i = 0; i < totalBeads; i++) {
      final frac = i / (totalBeads - 1);
      final angle = -math.pi / 2 + startGap + frac * arcSpan;
      // Subtle physical ripple on the active frontier bead during slide.
      final isFrontier = i == (litBeads - 1).clamp(0, totalBeads - 1) && litBeads > 0;
      final angularShift = isFrontier ? slideOffset * 0.055 : 0.0;
      final a = angle + angularShift;
      final pos = Offset(cx + rx * math.cos(a), cy + ry * math.sin(a));
      final isLit = i < litBeads;
      final isDivider = (i + 1) == 11 || (i + 1) == 22;
      _drawPaperBead(
        canvas,
        center: pos,
        radius: isDivider ? beadRadius * 1.14 : beadRadius,
        isLit: isLit,
        isHero: isFrontier,
        isDivider: isDivider,
      );
    }

    // 4. Lower tactile sliding strand (catenary curve with 5 larger thumb beads)
    //    so every flick/tap visually glides a wooden/paper bead across the cord.
    final strandY = size.height - 24.0;
    final strandSpan = math.min(size.width * 0.66, 224.0);
    final leftPt = Offset(cx - strandSpan / 2, strandY - 10);
    final rightPt = Offset(cx + strandSpan / 2, strandY - 10);
    final ctrlPt = Offset(cx, strandY + 12);

    final strandPath = Path()
      ..moveTo(leftPt.dx, leftPt.dy)
      ..quadraticBezierTo(ctrlPt.dx, ctrlPt.dy, rightPt.dx, rightPt.dy);
    canvas.drawPath(strandPath.shift(const Offset(2.5, 3.5)), cordShadowPaint);
    canvas.drawPath(strandPath, cordPaint);

    final thumbRadius = (beadRadius * 1.32).clamp(9.0, 13.5);
    for (var k = -2; k <= 2; k++) {
      final t = (0.5 + (k + slideOffset * 0.65) * 0.19).clamp(0.06, 0.94);
      final pt = _quadBezier(leftPt, ctrlPt, rightPt, t);
      final isCenterThumb = k == 0;
      _drawPaperBead(
        canvas,
        center: pt,
        radius: isCenterThumb ? thumbRadius * 1.14 : thumbRadius * 0.92,
        isLit: k <= 0 && (litBeads > 0 || complete),
        isHero: isCenterThumb,
        isDivider: false,
      );
    }
  }

  static Offset _quadBezier(Offset p0, Offset p1, Offset p2, double t) {
    final u = 1.0 - t;
    return p0 * (u * u) + p1 * (2 * u * t) + p2 * (t * t);
  }

  void _drawGoldenWitness(Canvas canvas, Offset crown, Paint shadowPaint) {
    final goldFill = Paint()
      ..style = PaintingStyle.fill
      ..color = palette.paperGold;
    final emeraldTrim = Paint()
      ..style = PaintingStyle.fill
      ..color = palette.paperEmerald;
    final edgeStroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1
      ..color = palette.corner.onGold.withValues(alpha: 0.45);

    // Tapered paper-cut witness body + finial + tassel.
    final body = RRect.fromRectAndCorners(
      Rect.fromCenter(center: crown - const Offset(0, 10), width: 15, height: 24),
      topLeft: const Radius.circular(8),
      topRight: const Radius.circular(8),
      bottomLeft: const Radius.circular(5),
      bottomRight: const Radius.circular(5),
    );
    canvas.drawRRect(body.shift(_shadowShift), shadowPaint);
    canvas.drawRRect(body, goldFill);
    canvas.drawRRect(body, edgeStroke);

    // Emerald collar band across witness waist.
    final band = RRect.fromRectAndRadius(
      Rect.fromCenter(center: crown - const Offset(0, 9), width: 17, height: 5),
      const Radius.circular(3),
    );
    canvas.drawRRect(band, emeraldTrim);

    // Crown octagram star finial above the witness.
    final starCenter = crown - const Offset(0, 27);
    _drawEightPointStar(
      canvas,
      starCenter + const Offset(2, 3),
      7.0,
      shadowPaint,
    );
    _drawEightPointStar(canvas, starCenter, 7.0, goldFill);
  }

  void _drawPaperBead(
    Canvas canvas, {
    required Offset center,
    required double radius,
    required bool isLit,
    required bool isHero,
    required bool isDivider,
  }) {
    final fillColor = complete
        ? palette.paperGold
        : (isLit
            ? (isHero ? palette.paperGold : palette.paperEmerald)
            : (palette.isDark ? palette.surfaceAlt : palette.paperIvory));
    final rimColor = isLit || complete
        ? Color.lerp(fillColor, palette.paperIvory, 0.38)!
        : Color.lerp(fillColor, palette.track, 0.75)!;

    // 1. Solid offset paper shadow (never blurred).
    canvas.drawCircle(
      center + const Offset(2.5, 3.2),
      radius,
      Paint()
        ..style = PaintingStyle.fill
        ..color = palette.paperShadow,
    );

    // 2. Main cut-paper/wood bead disc.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.fill
        ..color = fillColor,
    );

    // 3. Bevel rim & subtle wood-turn inner arc.
    canvas.drawCircle(
      center,
      radius - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isHero ? 1.5 : 1.0
        ..color = rimColor,
    );

    if (isDivider) {
      canvas.drawCircle(
        center,
        radius * 0.42,
        Paint()
          ..style = PaintingStyle.fill
          ..color = palette.paperGold,
      );
    } else {
      // Tiny string eyelet highlight.
      canvas.drawCircle(
        center - Offset(radius * 0.24, radius * 0.24),
        radius * 0.22,
        Paint()
          ..style = PaintingStyle.fill
          ..color = palette.paperIvory.withValues(alpha: isLit ? 0.55 : 0.35),
      );
    }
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
  bool shouldRepaint(covariant TasbeehCordPainter oldDelegate) =>
      oldDelegate.palette != palette ||
      oldDelegate.litBeads != litBeads ||
      oldDelegate.totalBeads != totalBeads ||
      oldDelegate.slideOffset != slideOffset ||
      oldDelegate.complete != complete;
}

/// Paper-cut lunar observatory card for [HijriConverterScreen].
///
/// Renders the exact waxing/full/waning crescent geometry for [hijri.day]
/// (`1..30`) over layered emerald paper hills alongside the converted result.
class HijriLunarObservatoryCard extends StatelessWidget {
  const HijriLunarObservatoryCard({
    super.key,
    required this.hijri,
    required this.resultLabel,
    required this.resultValue,
    required this.resultIsArabic,
  });

  final HijriDate hijri;
  final String resultLabel;
  final String resultValue;
  final bool resultIsArabic;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final monthLen = hijriMonthLength(hijri.year, hijri.month);
    final isEn = Localizations.localeOf(context).languageCode.startsWith('en');
    final phaseCaption = _lunarPhaseCaption(hijri.day, isEn: isEn);

    final resultText = Text(
      resultValue,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: 24,
        fontWeight: FontWeight.w800,
        color: c.paperIvory,
      ),
    );

    return PaperCutCard(
      key: const ValueKey('hijri_lunar_observatory'),
      tone: PaperTone.emerald,
      shadowOffset: const Offset(4, 5),
      padding: const EdgeInsets.all(Dt.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 138,
            child: ExcludeSemantics(
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey('hijri_moon_phase_paint'),
                  painter: HijriMoonPhasePainter(
                    hijriDay: hijri.day,
                    monthLength: monthLen,
                    palette: c,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Dt.s12),
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: c.paperShadow.withValues(alpha: 0.45),
                borderRadius: BorderRadius.circular(Dt.rChip),
              ),
              child: Text(
                phaseCaption,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: c.paperGold,
                ),
              ),
            ),
          ),
          const SizedBox(height: Dt.s12),
          Text(
            resultLabel,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              color: c.paperIvory.withValues(alpha: 0.95),
            ),
          ),
          const SizedBox(height: Dt.s8),
          resultIsArabic
              ? ContentDirectionality(languageCode: 'ar', child: resultText)
              : resultText,
        ],
      ),
    );
  }

  static String _lunarPhaseCaption(int day, {required bool isEn}) {
    final d = day.clamp(1, 30);
    if (isEn) {
      if (d <= 3) return 'Waxing Crescent · Night $d';
      if (d <= 6) return 'Early Crescent · Night $d';
      if (d <= 10) return 'First Quarter · Night $d';
      if (d <= 13) return 'Waxing Gibbous · Night $d';
      if (d <= 16) return 'Full Moon (Badr) · Night $d';
      if (d <= 20) return 'Waning Gibbous · Night $d';
      if (d <= 24) return 'Last Quarter · Night $d';
      return 'Waning Crescent · Night $d';
    }
    final arDay = arabicDigits(d);
    if (d <= 3) return 'هلال أول الشهر · ليلة $arDay';
    if (d <= 6) return 'هلال متنامٍ · ليلة $arDay';
    if (d <= 10) return 'التربيع الأول · ليلة $arDay';
    if (d <= 13) return 'أحدب متزايد · ليلة $arDay';
    if (d <= 16) return 'بدر التمام · ليلة $arDay';
    if (d <= 20) return 'أحدب متناقص · ليلة $arDay';
    if (d <= 24) return 'التربيع الأخير · ليلة $arDay';
    return 'هلال آخر الشهر · ليلة $arDay';
  }
}

/// Vector paper-cut painter for the Hijri lunar cycle (`day` in `1..30`).
///
/// Draws a framed nocturnal sky window with 3 geometric stars, two paper hills,
/// and an analytically constructed paper moon phase with crisp offset shadows
/// (`(+3, +4)`) — zero `Canvas.saveLayer` and zero `MaskFilter.blur`.
class HijriMoonPhasePainter extends CustomPainter {
  const HijriMoonPhasePainter({
    required this.hijriDay,
    required this.monthLength,
    required this.palette,
  });

  final int hijriDay;
  final int monthLength;
  final AppPalette palette;

  /// Normalized synodic progress in `[0.0, 1.0]` (`0.0` = Night 1 crescent,
  /// `~0.5` = Night 14–15 full Badr, `1.0` = Night 29/30 waning crescent).
  double get normalizedPhase {
    final span = math.max(28, monthLength - 1);
    return ((hijriDay.clamp(1, 30) - 1) / span).clamp(0.0, 1.0);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final window = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(18),
    );

    // Nocturnal observatory sky frame + solid shadow.
    canvas.drawRRect(
      window.shift(const Offset(3, 4)),
      Paint()..color = palette.paperShadow,
    );
    final skyFill = Color.lerp(palette.paperEmerald, palette.paperShadow, 0.52)!;
    canvas.drawRRect(window, Paint()..color = skyFill);

    canvas.save();
    canvas.clipRRect(window);

    // Strictly 3 eight-point decorative stars (2–4 rule in STYLE.md).
    final starPaint = Paint()..color = palette.paperGold;
    final starShadow = Paint()..color = palette.paperShadow;
    for (final (sx, sy, r) in [
      (0.16, 0.26, 5.2),
      (0.83, 0.22, 6.0),
      (0.76, 0.56, 4.3),
    ]) {
      final pt = Offset(w * sx, h * sy);
      TasbeehCordPainter._drawEightPointStar(
        canvas,
        pt + const Offset(2, 2.5),
        r,
        starShadow,
      );
      TasbeehCordPainter._drawEightPointStar(canvas, pt, r, starPaint);
    }

    // Two layered paper-cut observatory hills along the bottom horizon.
    final farHill = Path()
      ..moveTo(-8, h * 0.80)
      ..cubicTo(w * 0.26, h * 0.68, w * 0.62, h * 0.72, w + 8, h * 0.78)
      ..lineTo(w + 8, h + 8)
      ..lineTo(-8, h + 8)
      ..close();
    canvas.drawPath(
      farHill.shift(const Offset(3, 4)),
      Paint()..color = palette.paperShadow,
    );
    canvas.drawPath(farHill, Paint()..color = palette.corner.hillFar);

    final nearHill = Path()
      ..moveTo(-8, h * 0.88)
      ..cubicTo(w * 0.34, h * 0.79, w * 0.70, h * 0.86, w + 8, h * 0.82)
      ..lineTo(w + 8, h + 8)
      ..lineTo(-8, h + 8)
      ..close();
    canvas.drawPath(
      nearHill.shift(const Offset(3, 4)),
      Paint()..color = palette.paperShadow,
    );
    canvas.drawPath(nearHill, Paint()..color = palette.corner.hillNear);

    // Paper-cut Moon disc & lit phase geometry.
    final center = Offset(w * 0.5, h * 0.43);
    final radius = math.min(w, h) * 0.27;

    // Solid offset paper shadow behind the moon disc.
    canvas.drawCircle(
      center + const Offset(3.5, 4.5),
      radius,
      Paint()..color = palette.paperShadow,
    );

    // Earthshine unlit lunar paper base.
    final darkMoonColor =
        Color.lerp(palette.paperEmerald, palette.paperShadow, 0.32)!;
    canvas.drawCircle(center, radius, Paint()..color = darkMoonColor);
    canvas.drawCircle(
      center,
      radius - 0.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..color = palette.paperIvory.withValues(alpha: 0.22),
    );

    // Construct the lit lunar paper cutout for hijriDay (1..30).
    // Remap normalizedPhase so day 1 still shows a visible newborn hilal sliver
    // (~8% illumination) and day 15 reaches full 100% Badr disc.
    final clampedDay = hijriDay.clamp(1, 30);
    final isBadr = clampedDay >= 14 && clampedDay <= 15;
    if (isBadr) {
      // Subtle paper-cut golden halo ring around Badr.
      canvas.drawCircle(
        center,
        radius + 5.0,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = palette.paperGold.withValues(alpha: 0.65),
      );
      canvas.drawCircle(center, radius, Paint()..color = palette.paperIvory);
      _drawPaperCraters(canvas, center, radius);
    } else {
      final litPath = _buildLitMoonPath(center, radius, clampedDay);
      // Inner paper thickness shadow on the dark lunar disc.
      canvas.save();
      canvas.clipPath(
        Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
      );
      canvas.drawPath(
        litPath.shift(const Offset(2.2, 2.8)),
        Paint()..color = palette.paperShadow.withValues(alpha: 0.65),
      );
      canvas.drawPath(litPath, Paint()..color = palette.paperIvory);
      canvas.restore();
    }

    canvas.restore();

    // Fine die-cut inner border on observatory window.
    canvas.drawRRect(
      window.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = palette.paperIvory.withValues(alpha: 0.22),
    );
  }

  /// Builds the exact lit paper polygon/curve between the outer lunar limb and
  /// the elliptical terminator without `saveLayer`.
  Path _buildLitMoonPath(Offset center, double r, int day) {
    final waxing = day < 15;
    // Illumination fraction k in [0.12, 0.96]:
    // Day 1 -> 0.12 (thin hilal), Day 8 -> 0.50 (half), Day 13 -> 0.92 (gibbous),
    // Day 16 -> 0.92 (waning gibbous), Day 22 -> 0.50, Day 30 -> 0.12.
    final distFromNew = waxing ? (day - 1) / 13.5 : (30 - day) / 14.5;
    final k = (0.12 + 0.84 * distFromNew.clamp(0.0, 1.0)).clamp(0.12, 0.96);
    // Terminator horizontal semi-axis: +r at new moon, 0 at quarter, -r at full.
    final tx = r * (1.0 - 2.0 * k);

    const steps = 32;
    final path = Path();
    // Outer limb from top (-π/2) to bottom (+π/2) on right (waxing) or left (waning).
    final limbSign = waxing ? 1.0 : -1.0;
    for (var i = 0; i <= steps; i++) {
      final theta = -math.pi / 2 + (math.pi * i / steps);
      final x = center.dx + limbSign * r * math.cos(theta);
      final y = center.dy + r * math.sin(theta);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    // Return along terminator from bottom (+π/2) back to top (-π/2).
    for (var i = steps; i >= 0; i--) {
      final theta = -math.pi / 2 + (math.pi * i / steps);
      final x = center.dx + limbSign * tx * math.cos(theta);
      final y = center.dy + r * math.sin(theta);
      path.lineTo(x, y);
    }
    path.close();
    return path;
  }

  void _drawPaperCraters(Canvas canvas, Offset center, double r) {
    final craterPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = palette.paperGold.withValues(alpha: 0.32);
    canvas.drawCircle(center + Offset(-r * 0.28, -r * 0.18), r * 0.16, craterPaint);
    canvas.drawCircle(center + Offset(r * 0.24, r * 0.14), r * 0.21, craterPaint);
    canvas.drawCircle(center + Offset(-r * 0.10, r * 0.34), r * 0.11, craterPaint);
  }

  @override
  bool shouldRepaint(covariant HijriMoonPhasePainter oldDelegate) =>
      oldDelegate.hijriDay != hijriDay ||
      oldDelegate.monthLength != monthLength ||
      oldDelegate.palette != palette;
}
