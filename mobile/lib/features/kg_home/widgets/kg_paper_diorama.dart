/// «ورق مقصوص» (STYLE.md) — procedural paper-cut scenes, garden path, strand
/// badges, and tactile cards for «روضة البيت».
///
/// Zero human faces/eyes (only Noor's closed-arc crescent smile from STYLE.md),
/// zero reward loops, solid paper-cut offset shadows (+3, +4) without blur,
/// and full dark/light palette harmony via `context.colors`.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_palette.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/ui/directional_chevron.dart';
import '../../../widgets/ui/noor_mascot.dart';
import '../../../widgets/ui/paper_lantern.dart';
import '../../programs/widgets/program_widgets.dart';
import '../data/kg_home_models.dart';

// ── Reference STYLE.md Paper-Cut Palette Constants (for CustomPainters) ─────

const Color kPaperEmerald = Color(0xFF0F6B5C);
const Color kPaperHillFar = Color(0xFF12806D);
const Color kPaperHillMid = Color(0xFF0D6A5A);
const Color kPaperHillNear = Color(0xFF094A40);
const Color kPaperStarTeal = Color(0xFF13806C);
const Color kPaperIvory = Color(0xFFFBF1DE);
const Color kPaperSandMid = Color(0xFFEADBC0);
const Color kPaperSandDark = Color(0xFFD9C7A7);
const Color kPaperCoral = Color(0xFFF4A492);
const Color kPaperGold = Color(0xFFF7C548);
const Color kPaperSprout = Color(0xFF7ED3A6);
const Color kPaperSproutLight = Color(0xFFA8E6C4);
const Color kPaperInk = Color(0xFF0F3D36);

// ── Solid Paper-Cut Card Frame ──────────────────────────────────────────────

/// A tactile card cut from layered paper with a solid offset shadow `(dx, dy)`
/// — never a blurred drop shadow.
class KgPaperCard extends StatelessWidget {
  const KgPaperCard({
    super.key,
    required this.child,
    this.fill,
    this.borderColor,
    this.shadowColor,
    this.borderWidth = 1.4,
    this.radius = 18,
    this.shadowOffset = const Offset(3, 4),
    this.padding = const EdgeInsets.all(Dt.s16),
    this.margin = const EdgeInsets.only(bottom: Dt.s12),
    this.clipContent = true,
  });

  final Widget child;
  final Color? fill;
  final Color? borderColor;
  final Color? shadowColor;
  final double borderWidth;
  final double radius;
  final Offset shadowOffset;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final bool clipContent;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final cardFill = fill ?? c.surface;
    final stroke = borderColor ?? c.track;
    final shadow =
        shadowColor ??
        (c.isDark ? c.paperShadow : kPaperSandDark.withValues(alpha: .75));

    return Padding(
      padding: margin,
      child: CustomPaint(
        painter: _SolidPaperShadowPainter(
          shadowColor: shadow,
          radius: radius,
          offset: shadowOffset,
        ),
        child: Material(
          color: cardFill,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
            side: BorderSide(color: stroke, width: borderWidth),
          ),
          clipBehavior: clipContent ? Clip.antiAlias : Clip.none,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class _SolidPaperShadowPainter extends CustomPainter {
  const _SolidPaperShadowPainter({
    required this.shadowColor,
    required this.radius,
    required this.offset,
  });

  final Color shadowColor;
  final double radius;
  final Offset offset;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rrect = RRect.fromRectAndRadius(
      offset & size,
      Radius.circular(radius),
    );
    canvas.drawRRect(rrect, Paint()..color = shadowColor);
  }

  @override
  bool shouldRepaint(_SolidPaperShadowPainter old) =>
      old.shadowColor != shadowColor ||
      old.radius != radius ||
      old.offset != offset;
}

// ── Shared Paper Geometry Helpers ───────────────────────────────────────────

void drawEightPointStar(
  Canvas canvas,
  Offset center,
  double outerRadius,
  Color color, {
  Color? shadow,
  Offset shadowOffset = const Offset(1.5, 2),
}) {
  Path buildStar(Offset c) {
    final path = Path();
    final inner = outerRadius * 0.45;
    for (var i = 0; i < 16; i++) {
      final angle = (i * math.pi / 8) - math.pi / 2;
      final r = i.isEven ? outerRadius : inner;
      final pt = Offset(c.dx + math.cos(angle) * r, c.dy + math.sin(angle) * r);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    return path;
  }

  if (shadow != null) {
    canvas.drawPath(buildStar(center + shadowOffset), Paint()..color = shadow);
  }
  canvas.drawPath(buildStar(center), Paint()..color = color);
}

void drawNoorCrescent(
  Canvas canvas,
  Offset origin,
  double boxSize, {
  Color ivory = kPaperIvory,
  Color shadow = kPaperHillNear,
}) {
  final scale = boxSize / 240.0;
  canvas.save();
  canvas.translate(origin.dx, origin.dy);
  canvas.scale(scale);

  Path crescentPath() {
    return Path()
      ..moveTo(119.7, 69.6)
      ..arcToPoint(
        const Offset(177.5, 156.2),
        radius: const Radius.circular(62.4),
        largeArc: true,
        clockwise: false,
      )
      ..arcToPoint(
        const Offset(119.7, 69.6),
        radius: const Radius.circular(52.8),
        largeArc: false,
        clockwise: true,
      )
      ..close();
  }

  final crescent = crescentPath();
  canvas.save();
  canvas.translate(5, 6);
  canvas.drawPath(crescent, Paint()..color = shadow);
  canvas.restore();
  canvas.drawPath(crescent, Paint()..color = ivory);

  // Closed happy arc eyes, coral cheeks, gentle smile (STYLE.md §53-57).
  final stroke = Paint()
    ..color = kPaperInk
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = 3.4;

  final leftEye = Path()
    ..moveTo(67, 135)
    ..quadraticBezierTo(74, 127, 81, 135);
  final rightEye = Path()
    ..moveTo(89, 135)
    ..quadraticBezierTo(96, 127, 103, 135);
  canvas.drawPath(leftEye, stroke);
  canvas.drawPath(rightEye, stroke);

  final cheekPaint = Paint()..color = kPaperCoral;
  canvas.drawCircle(const Offset(67, 148), 5.4, cheekPaint);
  canvas.drawCircle(const Offset(104, 148), 5.4, cheekPaint);

  final smile = Path()
    ..moveTo(77, 151)
    ..quadraticBezierTo(85, 159, 93, 151);
  canvas.drawPath(smile, stroke..strokeWidth = 3.2);

  canvas.restore();
}

void drawPaperSprout(
  Canvas canvas,
  Offset base,
  double height, {
  Color leafColor = kPaperSprout,
  Color shadowColor = kPaperHillNear,
}) {
  final s = height / 28.0;
  void paintAt(Offset b, Color col) {
    final stem = Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4 * s;
    canvas.drawLine(b, Offset(b.dx, b.dy - 17 * s), stem);

    final leftLeaf = Path()
      ..moveTo(b.dx, b.dy - 10 * s)
      ..quadraticBezierTo(
        b.dx - 11 * s,
        b.dy - 18 * s,
        b.dx - 2 * s,
        b.dy - 22 * s,
      )
      ..quadraticBezierTo(b.dx + 2 * s, b.dy - 15 * s, b.dx, b.dy - 10 * s)
      ..close();
    final rightLeaf = Path()
      ..moveTo(b.dx, b.dy - 13 * s)
      ..quadraticBezierTo(
        b.dx + 11 * s,
        b.dy - 21 * s,
        b.dx + 2 * s,
        b.dy - 26 * s,
      )
      ..quadraticBezierTo(b.dx - 2 * s, b.dy - 18 * s, b.dx, b.dy - 13 * s)
      ..close();
    final fill = Paint()..color = col;
    canvas.drawPath(leftLeaf, fill);
    canvas.drawPath(rightLeaf, fill);
  }

  paintAt(base + Offset(1.5 * s, 2 * s), shadowColor);
  paintAt(base, leafColor);
}

// ── Pillar 1.1: KgPaperDioramaBanner ────────────────────────────────────────

/// Panoramic paper-cut diorama at the top of `KgHomeScreen`: emerald sky with
/// eight-point paper stars, Noor crescent, three overlapping emerald hills with
/// solid offset shadows, and a hanging cord with 5 live [PaperLantern]s.
///
/// When [todayCard] is provided (enrolled state), it sits nestled in the
/// diorama's foreground valley as one cohesive paper stage.
class KgPaperDioramaBanner extends StatelessWidget {
  const KgPaperDioramaBanner({
    super.key,
    required this.enrolled,
    required this.litDays,
    this.subtitle,
    this.todayCard,
  });

  final bool enrolled;

  /// Days `1..5` lit on the five hanging lanterns (for the active week).
  final Set<int> litDays;

  final String? subtitle;
  final Widget? todayCard;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final skyColor = c.isDark ? const Color(0xFF0B3B33) : kPaperEmerald;

    return Padding(
      padding: const EdgeInsets.only(bottom: Dt.s12),
      child: CustomPaint(
        key: const ValueKey('kg_paper_diorama_banner'),
        painter: _SolidPaperShadowPainter(
          shadowColor: c.paperShadow,
          radius: 22,
          offset: const Offset(3, 4),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: ColoredBox(
            color: skyColor,
            child: CustomPaint(
              painter: _KgDioramaSkyHillsPainter(isDark: c.isDark),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Hanging 5-lantern garland across the sky
                    SizedBox(
                      height: 62,
                      child: Stack(
                        alignment: Alignment.topCenter,
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              painter: _LanternGarlandCordPainter(
                                cordColor: kPaperIvory.withValues(alpha: .55),
                                shadowColor: kPaperHillNear,
                              ),
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (var day = 1; day <= 5; day++)
                                  Padding(
                                    padding: EdgeInsets.only(
                                      top: _garlandDropForDay(day),
                                    ),
                                    child: PaperLantern(
                                      key: ValueKey('kg_diorama_lantern_$day'),
                                      lit: enrolled
                                          ? litDays.contains(day)
                                          : day == 3,
                                      height: day == 3 ? 42 : 36,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 6),
                    if (subtitle != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: kPaperHillNear.withValues(alpha: .58),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: kPaperIvory.withValues(alpha: .22),
                            ),
                          ),
                          child: ContentText(
                            subtitle!,
                            style: TextStyle(
                              color: c.paperIvory,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              height: 1.5,
                            ),
                          ),
                        ),
                      )
                    else if (!enrolled)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Text(
                          l10n.kgAtelierDioramaWelcome,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: c.paperIvory,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            height: 1.45,
                          ),
                        ),
                      ),
                    if (todayCard != null) ...[
                      const SizedBox(height: 10),
                      todayCard!,
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static double _garlandDropForDay(int day) => switch (day) {
    1 || 5 => 6,
    2 || 4 => 13,
    _ => 17,
  };
}

class _LanternGarlandCordPainter extends CustomPainter {
  const _LanternGarlandCordPainter({
    required this.cordColor,
    required this.shadowColor,
  });

  final Color cordColor;
  final Color shadowColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final path = Path()
      ..moveTo(4, 2)
      ..quadraticBezierTo(size.width * 0.5, 24, size.width - 4, 2);
    final shadowPaint = Paint()
      ..color = shadowColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.translate(1.5, 2);
    canvas.drawPath(path, shadowPaint);
    canvas.restore();

    final cordPaint = Paint()
      ..color = cordColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, cordPaint);
  }

  @override
  bool shouldRepaint(_LanternGarlandCordPainter old) =>
      old.cordColor != cordColor || old.shadowColor != shadowColor;
}

class _KgDioramaSkyHillsPainter extends CustomPainter {
  const _KgDioramaSkyHillsPainter({required this.isDark});
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;

    // Paper-cut stars in the emerald sky
    drawEightPointStar(
      canvas,
      Offset(w * 0.12, 22),
      6.5,
      kPaperStarTeal,
      shadow: kPaperHillNear,
    );
    drawEightPointStar(
      canvas,
      Offset(w * 0.84, 52),
      5.5,
      kPaperGold.withValues(alpha: .85),
      shadow: kPaperHillNear,
    );
    drawEightPointStar(
      canvas,
      Offset(w * 0.26, 56),
      4.5,
      kPaperStarTeal,
      shadow: kPaperHillNear,
    );

    // Noor crescent tucked warmly in the upper corner
    drawNoorCrescent(canvas, Offset(w - 74, -4), 68);

    // Three layered curved paper hills from STYLE.md (#12806D, #0D6A5A, #094A40)
    final hillTop = math.max(58.0, h - 92.0);

    Path farHill(double dy) => Path()
      ..moveTo(0, hillTop + 26 + dy)
      ..quadraticBezierTo(w * 0.28, hillTop - 8 + dy, w * 0.62, hillTop + 18 + dy)
      ..quadraticBezierTo(w * 0.85, hillTop + 34 + dy, w, hillTop + 10 + dy)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    Path midHill(double dy) => Path()
      ..moveTo(0, hillTop + 42 + dy)
      ..quadraticBezierTo(w * 0.35, hillTop + 28 + dy, w * 0.68, hillTop + 8 + dy)
      ..quadraticBezierTo(w * 0.88, hillTop - 2 + dy, w, hillTop + 22 + dy)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    Path nearHill(double dy) => Path()
      ..moveTo(0, hillTop + 52 + dy)
      ..quadraticBezierTo(w * 0.45, hillTop + 28 + dy, w, hillTop + 48 + dy)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();

    canvas.drawPath(farHill(-3), Paint()..color = kPaperHillNear.withValues(alpha: .45));
    canvas.drawPath(
      farHill(0),
      Paint()..color = isDark ? const Color(0xFF0E6858) : kPaperHillFar,
    );

    canvas.drawPath(midHill(-3), Paint()..color = kPaperHillNear.withValues(alpha: .55));
    canvas.drawPath(
      midHill(0),
      Paint()..color = isDark ? const Color(0xFF0A5246) : kPaperHillMid,
    );

    // Tiny paper sprouts tucked toward the outer hill edges away from subtitle copy
    drawPaperSprout(canvas, Offset(12, hillTop + 50), 17);
    drawPaperSprout(
      canvas,
      Offset(w - 12, hillTop + 46),
      16,
      leafColor: kPaperSproutLight,
    );

    canvas.drawPath(
      nearHill(0),
      Paint()..color = isDark ? const Color(0xFF06362E) : kPaperHillNear,
    );
  }

  @override
  bool shouldRepaint(_KgDioramaSkyHillsPainter old) => old.isDark != isDark;
}

// ── Pillar 1.2: Illustrated Level Mini-Diorama & Paper Seal ─────────────────

/// Miniature paper-cut illustration for Level 1 (4–5: sprout + 2 blocks +
/// paper letter tile) and Level 2 (5–6: open book + lit lantern + 3 blocks).
class KgLevelMiniDiorama extends StatelessWidget {
  const KgLevelMiniDiorama({
    super.key,
    required this.level,
    required this.selected,
  });

  final int level;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: SizedBox(
        width: 66,
        height: 66,
        child: CustomPaint(
          painter: _KgLevelMiniDioramaPainter(
            level: level,
            selected: selected,
            shadow: c.paperShadow,
          ),
        ),
      ),
    );
  }
}

class _KgLevelMiniDioramaPainter extends CustomPainter {
  const _KgLevelMiniDioramaPainter({
    required this.level,
    required this.selected,
    required this.shadow,
  });

  final int level;
  final bool selected;
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(14));

    // Solid offset paper shadow
    canvas.drawRRect(
      rrect.shift(const Offset(2.5, 3)),
      Paint()..color = shadow,
    );
    canvas.drawRRect(rrect, Paint()..color = kPaperEmerald);

    canvas.save();
    canvas.clipRRect(rrect);

    // Curved paper hill base inside miniature frame
    final hill = Path()
      ..moveTo(0, 46)
      ..quadraticBezierTo(33, 36, 66, 45)
      ..lineTo(66, 66)
      ..lineTo(0, 66)
      ..close();
    canvas.drawPath(hill, Paint()..color = kPaperHillFar);

    final valley = Path()
      ..moveTo(0, 54)
      ..quadraticBezierTo(33, 47, 66, 55)
      ..lineTo(66, 66)
      ..lineTo(0, 66)
      ..close();
    canvas.drawPath(valley, Paint()..color = kPaperHillNear);

    if (level <= 1) {
      // Level 1 (4–5): Sprout + 2 wooden paper blocks + cut-paper letter card
      drawPaperSprout(canvas, const Offset(16, 51), 24);

      _drawBlock(canvas, const Rect.fromLTWH(28, 36, 14, 14), kPaperCoral);
      _drawBlock(canvas, const Rect.fromLTWH(44, 32, 15, 18), kPaperIvory);

      // Small letter stroke mark on the ivory block (pure geometry, no text)
      final ink = Paint()
        ..color = kPaperInk
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.2;
      canvas.drawLine(const Offset(51.5, 36), const Offset(51.5, 46), ink);
      canvas.drawCircle(const Offset(51.5, 33.8), 1.3, Paint()..color = kPaperGold);

      drawEightPointStar(
        canvas,
        const Offset(49, 16),
        selected ? 5.5 : 4.2,
        selected ? kPaperGold : kPaperStarTeal,
      );
    } else {
      // Level 2 (5–6): Open paper book + glowing lantern flame + 3 stepped blocks
      // Open book
      final bookShadow = Path()
        ..moveTo(9, 38)
        ..quadraticBezierTo(18, 35, 25, 39)
        ..quadraticBezierTo(32, 35, 41, 38)
        ..lineTo(41, 51)
        ..quadraticBezierTo(32, 48, 25, 52)
        ..quadraticBezierTo(18, 48, 9, 51)
        ..close();
      canvas.drawPath(
        bookShadow.shift(const Offset(1.5, 2)),
        Paint()..color = kPaperHillNear,
      );
      canvas.drawPath(bookShadow, Paint()..color = kPaperIvory);
      canvas.drawLine(
        const Offset(25, 39),
        const Offset(25, 52),
        Paint()
          ..color = kPaperSandDark
          ..strokeWidth = 1.6,
      );

      // Glowing mini lantern top-left
      canvas.drawCircle(
        const Offset(20, 19),
        8,
        Paint()..color = kPaperGold.withValues(alpha: .28),
      );
      final lanternPane = RRect.fromRectAndRadius(
        const Rect.fromLTWH(15.5, 13.5, 9, 11),
        const Radius.circular(3),
      );
      canvas.drawRRect(
        lanternPane.shift(const Offset(1.2, 1.6)),
        Paint()..color = kPaperHillNear,
      );
      canvas.drawRRect(lanternPane, Paint()..color = kPaperIvory);
      canvas.drawCircle(const Offset(20, 19.5), 2.5, Paint()..color = kPaperGold);

      // 3 stepped blocks on the right
      _drawBlock(canvas, const Rect.fromLTWH(44, 42, 8, 9), kPaperCoral);
      _drawBlock(canvas, const Rect.fromLTWH(53, 37, 8, 14), kPaperGold);
      _drawBlock(canvas, const Rect.fromLTWH(47, 30, 8, 7), kPaperSprout);
    }

    canvas.restore();

    if (selected) {
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = kPaperGold
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2,
      );
    }
  }

  void _drawBlock(Canvas canvas, Rect rect, Color color) {
    final rr = RRect.fromRectAndRadius(rect, const Radius.circular(3.5));
    canvas.drawRRect(
      rr.shift(const Offset(1.5, 2)),
      Paint()..color = kPaperHillNear,
    );
    canvas.drawRRect(rr, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_KgLevelMiniDioramaPainter old) =>
      old.level != level || old.selected != selected || old.shadow != shadow;
}

/// Paper-cut selection seal replacing a plain grey Material radio icon.
class KgPaperSelectionSeal extends StatelessWidget {
  const KgPaperSelectionSeal({super.key, required this.selected});
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: SizedBox(
        width: 24,
        height: 24,
        child: CustomPaint(
          painter: _KgPaperSelectionSealPainter(
            selected: selected,
            primary: c.primary,
            track: c.track,
            surface: c.surface,
            shadow: c.paperShadow,
          ),
        ),
      ),
    );
  }
}

class _KgPaperSelectionSealPainter extends CustomPainter {
  const _KgPaperSelectionSealPainter({
    required this.selected,
    required this.primary,
    required this.track,
    required this.surface,
    required this.shadow,
  });

  final bool selected;
  final Color primary;
  final Color track;
  final Color surface;
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    if (selected) {
      canvas.drawCircle(center + const Offset(1.2, 1.8), 10.5, Paint()..color = shadow);
      canvas.drawCircle(center, 10.5, Paint()..color = primary);
      drawEightPointStar(canvas, center, 5.8, kPaperGold);
    } else {
      canvas.drawCircle(center, 10, Paint()..color = surface);
      canvas.drawCircle(
        center,
        10,
        Paint()
          ..color = track
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8,
      );
    }
  }

  @override
  bool shouldRepaint(_KgPaperSelectionSealPainter old) =>
      old.selected != selected || old.primary != primary || old.track != track;
}

// ── Pillar 1.3: Winding Garden Path & Week Station Medallions ───────────────

/// Renders a unit's weeks (typically 6 weeks) as paper stations along a
/// winding dotted garden trail drawn with [CustomPainter].
class KgUnitGardenPath extends StatelessWidget {
  const KgUnitGardenPath({
    super.key,
    required this.weeks,
    required this.currentWeekId,
    required this.onOpen,
  });

  final List<KgWeekSummary> weeks;
  final String? currentWeekId;
  final void Function(KgWeekSummary week) onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return CustomPaint(
      painter: _GardenTrailPainter(
        stationCount: weeks.length,
        trailColor: c.primary.withValues(alpha: .32),
        leafColor: kPaperSprout.withValues(alpha: c.isDark ? .55 : .85),
        shadowColor: c.paperShadow.withValues(alpha: .28),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < weeks.length; i++)
              Padding(
                padding: EdgeInsetsDirectional.only(
                  start: i.isEven ? 0 : 12,
                  end: i.isEven ? 12 : 0,
                  bottom: 10,
                ),
                child: KgWeekStationCard(
                  key: ValueKey('kg_week_${weeks[i].id}'),
                  week: weeks[i],
                  current: weeks[i].id == currentWeekId,
                  onTap: weeks[i].available ? () => onOpen(weeks[i]) : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _GardenTrailPainter extends CustomPainter {
  const _GardenTrailPainter({
    required this.stationCount,
    required this.trailColor,
    required this.leafColor,
    required this.shadowColor,
  });

  final int stationCount;
  final Color trailColor;
  final Color leafColor;
  final Color shadowColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (stationCount <= 1 || size.height < 40) return;
    final path = Path();
    final step = size.height / stationCount;
    final leftX = size.width * 0.22;
    final rightX = size.width * 0.78;

    path.moveTo(leftX, step * 0.5);
    for (var i = 0; i < stationCount - 1; i++) {
      final y0 = step * (i + 0.5);
      final y1 = step * (i + 1.5);
      final x0 = i.isEven ? leftX : rightX;
      final x1 = i.isEven ? rightX : leftX;
      final midY = (y0 + y1) / 2;
      path.cubicTo(x0, midY, x1, midY, x1, y1);
    }

    // Draw dotted paper stepping stones along the curve
    final shadowPaint = Paint()..color = shadowColor;
    final dotPaint = Paint()..color = trailColor;
    for (final metric in path.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 11.0) {
        final tangent = metric.getTangentForOffset(d);
        if (tangent == null) continue;
        canvas.drawCircle(
          tangent.position + const Offset(1.2, 1.6),
          2.4,
          shadowPaint,
        );
        canvas.drawCircle(tangent.position, 2.4, dotPaint);
      }
    }
  }

  @override
  bool shouldRepaint(_GardenTrailPainter old) =>
      old.stationCount != stationCount || old.trailColor != trailColor;
}

/// One station along the garden path: paper-cut card with solid offset shadow,
/// custom paper medallion extracted from the week's topic, 5 miniature lanterns
/// showing days done, and a warm gold frame for the current week.
class KgWeekStationCard extends StatelessWidget {
  const KgWeekStationCard({
    super.key,
    required this.week,
    required this.current,
    required this.onTap,
  });

  final KgWeekSummary week;
  final bool current;
  final VoidCallback? onTap;

  static const int _daysPerWeek = 5;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final enabled = onTap != null;
    final heading = [
      l10n.kgHomeWeekN(week.week),
      if (week.isReview) l10n.kgHomeReviewWeek,
    ].join(' · ');

    final borderColor = current
        ? kPaperGold
        : (week.complete ? c.primary.withValues(alpha: .45) : c.track);
    final cardFill = current
        ? Color.alphaBlend(
            c.isDark
                ? c.primary.withValues(alpha: .16)
                : kPaperGold.withValues(alpha: .12),
            c.surface,
          )
        : c.surface;
    final shadowColor = current
        ? (c.isDark ? c.paperShadow : kPaperGold.withValues(alpha: .55))
        : (c.isDark ? c.paperShadow : kPaperSandDark.withValues(alpha: .7));

    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        KgWeekPaperMedallion(week: week, current: current, enabled: enabled),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                heading,
                style: TextStyle(
                  color: current
                      ? (c.isDark ? c.primary : c.primaryDeep)
                      : c.ink,
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
              if (week.title != null)
                ContentText(
                  week.title!,
                  style: TextStyle(color: c.ink, fontSize: 13.5, height: 1.45),
                ),
              if (enabled) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var d = 1; d <= _daysPerWeek; d++)
                          Padding(
                            padding: const EdgeInsetsDirectional.only(end: 3),
                            child: PaperLantern(
                              lit: week.daysDone.contains(d),
                              height: 19,
                            ),
                          ),
                      ],
                    ),
                    Text(
                      l10n.kgHomeDaysProgress(
                        week.daysDone.length.clamp(0, _daysPerWeek),
                        _daysPerWeek,
                      ),
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(width: Dt.s8),
        if (!enabled)
          CountBadge(l10n.kgHomeSoon)
        else ...[
          if (week.complete)
            Icon(
              Icons.check_circle,
              size: 20,
              color: c.success,
              semanticLabel: l10n.kgHomeWeekComplete,
            ),
          const SizedBox(width: 4),
          const DirectionalChevron(),
        ],
      ],
    );

    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: enabled,
        child: CustomPaint(
          painter: _SolidPaperShadowPainter(
            shadowColor: shadowColor,
            radius: 16,
            offset: const Offset(3, 4),
          ),
          child: Material(
            color: cardFill,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: borderColor, width: current ? 2.2 : 1.2),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Dt.minTouch),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 10,
                    horizontal: 12,
                  ),
                  child: enabled ? row : Opacity(opacity: .6, child: row),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _MedallionSymbol { letter, listening, preStrokes, harvestReview, reading }

/// Paper-cut medallion beside each week station: automatically extracts the
/// week's Arabic letter (e.g. `م`, `ب`), listening wave, pre-writing stroke,
/// reading book, or harvest crown/lantern for review weeks.
class KgWeekPaperMedallion extends StatelessWidget {
  const KgWeekPaperMedallion({
    super.key,
    required this.week,
    required this.current,
    required this.enabled,
  });

  final KgWeekSummary week;
  final bool current;
  final bool enabled;

  static const List<(String, String)> _arabicLetterNames = [
    ('الألف', 'أ'),
    ('الباء', 'ب'),
    ('التاء', 'ت'),
    ('الثاء', 'ث'),
    ('الجيم', 'ج'),
    ('الحاء', 'ح'),
    ('الخاء', 'خ'),
    ('الدال', 'د'),
    ('الذال', 'ذ'),
    ('الراء', 'ر'),
    ('الزاي', 'ز'),
    ('السين', 'س'),
    ('الشين', 'ش'),
    ('الصاد', 'ص'),
    ('الضاد', 'ض'),
    ('الطاء', 'ط'),
    ('الظاء', 'ظ'),
    ('العين', 'ع'),
    ('الغين', 'غ'),
    ('الفاء', 'ف'),
    ('القاف', 'ق'),
    ('الكاف', 'ك'),
    ('اللام', 'ل'),
    ('الميم', 'م'),
    ('النون', 'ن'),
    ('الهاء', 'ه'),
    ('الواو', 'و'),
    ('الياء', 'ي'),
  ];

  static (_MedallionSymbol, String?) resolveTopic(KgWeekSummary week) {
    if (week.isReview) return (_MedallionSymbol.harvestReview, null);
    final title = week.title ?? '';
    for (final (name, glyph) in _arabicLetterNames) {
      if (title.contains('حرف $name') || title.contains('($name)')) {
        return (_MedallionSymbol.letter, glyph);
      }
    }
    if (title.contains('الإصغاء') ||
        title.contains('أصوات') ||
        title.toLowerCase().contains('listen')) {
      return (_MedallionSymbol.listening, null);
    }
    if (title.contains('خطوط') || title.toLowerCase().contains('stroke')) {
      return (_MedallionSymbol.preStrokes, null);
    }
    return (_MedallionSymbol.reading, null);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (symbol, letter) = resolveTopic(week);
    return ExcludeSemantics(
      child: SizedBox(
        width: 46,
        height: 46,
        child: CustomPaint(
          painter: _KgWeekMedallionPainter(
            symbol: symbol,
            letter: letter,
            current: current,
            complete: week.complete,
            shadow: c.paperShadow,
          ),
        ),
      ),
    );
  }
}

class _KgWeekMedallionPainter extends CustomPainter {
  const _KgWeekMedallionPainter({
    required this.symbol,
    required this.letter,
    required this.current,
    required this.complete,
    required this.shadow,
  });

  final _MedallionSymbol symbol;
  final String? letter;
  final bool current;
  final bool complete;
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const radius = 20.0;

    // Solid offset disc shadow
    canvas.drawCircle(center + const Offset(2, 3), radius, Paint()..color = shadow);

    final discColor = switch (symbol) {
      _MedallionSymbol.harvestReview => kPaperGold,
      _ => current ? kPaperEmerald : kPaperIvory,
    };
    final ringColor = current
        ? kPaperGold
        : (complete ? kPaperHillFar : kPaperEmerald);

    canvas.drawCircle(center, radius, Paint()..color = discColor);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = ringColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    final fg = switch (symbol) {
      _MedallionSymbol.harvestReview => kPaperInk,
      _ => current ? kPaperIvory : kPaperEmerald,
    };

    switch (symbol) {
      case _MedallionSymbol.letter:
        // Paint the extracted Arabic letter inside the paper medallion
        final tp = TextPainter(
          text: TextSpan(
            text: letter ?? 'أ',
            style: TextStyle(
              color: fg,
              fontSize: 21,
              fontWeight: FontWeight.w900,
              height: 1.0,
            ),
          ),
          textDirection: TextDirection.rtl,
        )..layout();
        tp.paint(
          canvas,
          Offset(center.dx - tp.width / 2, center.dy - tp.height / 2 - 1),
        );
        drawEightPointStar(
          canvas,
          Offset(center.dx + 12, center.dy - 12),
          3.4,
          kPaperGold,
        );

      case _MedallionSymbol.listening:
        // Sound waves & paper chime dot
        canvas.drawCircle(
          Offset(center.dx - 5, center.dy),
          3.2,
          Paint()..color = kPaperCoral,
        );
        final wavePaint = Paint()
          ..color = fg
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 2.2;
        for (final r in [7.0, 12.0]) {
          canvas.drawArc(
            Rect.fromCircle(center: Offset(center.dx - 5, center.dy), radius: r),
            -0.75,
            1.5,
            false,
            wavePaint,
          );
        }

      case _MedallionSymbol.preStrokes:
        // Wavy tracing trail & starting gold dot
        final strokePath = Path()
          ..moveTo(center.dx - 10, center.dy + 6)
          ..quadraticBezierTo(center.dx - 3, center.dy - 10, center.dx + 3, center.dy)
          ..quadraticBezierTo(center.dx + 8, center.dy + 8, center.dx + 11, center.dy - 5);
        canvas.drawPath(
          strokePath,
          Paint()
            ..color = fg
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 2.5,
        );
        canvas.drawCircle(
          Offset(center.dx - 10, center.dy + 6),
          3.0,
          Paint()..color = kPaperCoral,
        );

      case _MedallionSymbol.harvestReview:
        // Paper harvest crown / star medallion
        final crown = Path()
          ..moveTo(center.dx - 10, center.dy + 7)
          ..lineTo(center.dx - 11, center.dy - 4)
          ..lineTo(center.dx - 4, center.dy + 1)
          ..lineTo(center.dx, center.dy - 8)
          ..lineTo(center.dx + 4, center.dy + 1)
          ..lineTo(center.dx + 11, center.dy - 4)
          ..lineTo(center.dx + 10, center.dy + 7)
          ..close();
        canvas.drawPath(
          crown.shift(const Offset(1.2, 1.5)),
          Paint()..color = kPaperSandDark,
        );
        canvas.drawPath(crown, Paint()..color = kPaperEmerald);
        drawEightPointStar(canvas, Offset(center.dx, center.dy - 10), 3.2, kPaperIvory);

      case _MedallionSymbol.reading:
        // Open paper book + star
        final book = Path()
          ..moveTo(center.dx - 11, center.dy - 5)
          ..quadraticBezierTo(center.dx - 5, center.dy - 7, center.dx, center.dy - 4)
          ..quadraticBezierTo(center.dx + 5, center.dy - 7, center.dx + 11, center.dy - 5)
          ..lineTo(center.dx + 11, center.dy + 7)
          ..quadraticBezierTo(center.dx + 5, center.dy + 5, center.dx, center.dy + 8)
          ..quadraticBezierTo(center.dx - 5, center.dy + 5, center.dx - 11, center.dy + 7)
          ..close();
        canvas.drawPath(book, Paint()..color = fg);
        canvas.drawLine(
          Offset(center.dx, center.dy - 4),
          Offset(center.dx, center.dy + 8),
          Paint()
            ..color = discColor
            ..strokeWidth = 1.6,
        );
        drawEightPointStar(
          canvas,
          Offset(center.dx, center.dy - 11),
          3.4,
          kPaperGold,
        );
    }
  }

  @override
  bool shouldRepaint(_KgWeekMedallionPainter old) =>
      old.symbol != symbol ||
      old.letter != letter ||
      old.current != current ||
      old.complete != complete;
}

// ── Pillar 4.2: Ten Paper-Cut Strand Seals (KgStrandPaperBadge) ─────────────

/// Hand-coded paper-cut badge for each of the 10 learning strands in `KgStrand`,
/// drawn on a 48×48 reference grid with solid paper offset shadows.
class KgStrandPaperBadge extends StatelessWidget {
  const KgStrandPaperBadge({
    super.key,
    required this.strand,
    this.size = 34,
  });

  final KgStrand strand;
  final double size;

  /// Soft paper header tint per strand family, keeping contrast ≥ 4.5:1.
  static Color accentFor(KgStrand strand, AppPalette c) => switch (strand) {
    KgStrand.quran => kPaperEmerald,
    KgStrand.faith => kPaperHillFar,
    KgStrand.habit => const Color(0xFF15803D),
    KgStrand.arabic => const Color(0xFF0F766E),
    KgStrand.math => const Color(0xFFB45309),
    KgStrand.science => const Color(0xFF0D9488),
    KgStrand.english => const Color(0xFF1D6F63),
    KgStrand.art => const Color(0xFFC25E46),
    KgStrand.assessment => const Color(0xFF92400E),
    KgStrand.freePlay => const Color(0xFF12806D),
    KgStrand.other => c.primary,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _KgStrandBadgePainter(
            strand: strand,
            shadow: c.paperShadow,
          ),
        ),
      ),
    );
  }
}

class _KgStrandBadgePainter extends CustomPainter {
  const _KgStrandBadgePainter({
    required this.strand,
    required this.shadow,
  });

  final KgStrand strand;
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 48.0;
    if (scale <= 0) return;
    canvas.save();
    canvas.scale(scale);

    // Rounded paper tile base + solid offset shadow
    final base = RRect.fromRectAndRadius(
      const Rect.fromLTWH(3, 3, 40, 40),
      const Radius.circular(12),
    );
    canvas.drawRRect(base.shift(const Offset(2, 2.5)), Paint()..color = shadow);
    canvas.drawRRect(base, Paint()..color = kPaperEmerald);

    void shadowedPath(Path p, Color fill) {
      canvas.drawPath(
        p.shift(const Offset(1.5, 2)),
        Paint()..color = kPaperHillNear,
      );
      canvas.drawPath(p, Paint()..color = fill);
    }

    switch (strand) {
      case KgStrand.quran:
        // Open mushaf + golden crescent above
        final book = Path()
          ..moveTo(10, 22)
          ..quadraticBezierTo(17, 19, 23, 23)
          ..quadraticBezierTo(29, 19, 36, 22)
          ..lineTo(36, 35)
          ..quadraticBezierTo(29, 32, 23, 36)
          ..quadraticBezierTo(17, 32, 10, 35)
          ..close();
        shadowedPath(book, kPaperIvory);
        canvas.drawLine(
          const Offset(23, 23),
          const Offset(23, 36),
          Paint()
            ..color = kPaperSandDark
            ..strokeWidth = 2,
        );
        final crescent = Path()
          ..addOval(Rect.fromCircle(center: const Offset(23, 13), radius: 5))
          ..fillType = PathFillType.evenOdd
          ..addOval(Rect.fromCircle(center: const Offset(25.2, 11.6), radius: 4));
        shadowedPath(crescent, kPaperGold);

      case KgStrand.faith:
        // Mihrab pointed arch + warm lantern flame
        final arch = Path()
          ..moveTo(13, 36)
          ..lineTo(13, 21)
          ..quadraticBezierTo(13, 12, 23, 9)
          ..quadraticBezierTo(33, 12, 33, 21)
          ..lineTo(33, 36)
          ..close();
        shadowedPath(arch, kPaperIvory);
        final inner = Path()
          ..moveTo(17, 36)
          ..lineTo(17, 22)
          ..quadraticBezierTo(17, 16, 23, 13.5)
          ..quadraticBezierTo(29, 16, 29, 22)
          ..lineTo(29, 36)
          ..close();
        canvas.drawPath(inner, Paint()..color = kPaperHillFar);
        canvas.drawCircle(const Offset(23, 25), 3.8, Paint()..color = kPaperGold);

      case KgStrand.habit:
        // Green leaf + water droplet
        final leaf = Path()
          ..moveTo(13, 33)
          ..quadraticBezierTo(12, 17, 26, 12)
          ..quadraticBezierTo(29, 27, 13, 33)
          ..close();
        shadowedPath(leaf, kPaperSprout);
        final drop = Path()
          ..moveTo(32, 19)
          ..quadraticBezierTo(37, 26, 37, 29.5)
          ..arcToPoint(
            const Offset(27, 29.5),
            radius: const Radius.circular(5),
          )
          ..quadraticBezierTo(27, 26, 32, 19)
          ..close();
        shadowedPath(drop, kPaperIvory);

      case KgStrand.arabic:
        // Ivory writing tablet + coral reed pen + gold dot
        final tablet = Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(11, 11, 20, 25),
              const Radius.circular(4),
            ),
          );
        shadowedPath(tablet, kPaperIvory);
        final curve = Path()
          ..moveTo(15, 25)
          ..quadraticBezierTo(21, 31, 27, 24);
        canvas.drawPath(
          curve,
          Paint()
            ..color = kPaperEmerald
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 2.6,
        );
        canvas.drawCircle(const Offset(21, 19), 2.2, Paint()..color = kPaperGold);
        final pen = Path()
          ..moveTo(35, 11)
          ..lineTo(38, 14)
          ..lineTo(29, 34)
          ..lineTo(26, 35)
          ..lineTo(26, 31)
          ..close();
        shadowedPath(pen, kPaperCoral);

      case KgStrand.math:
        // Three geometric counting blocks (ivory, coral, gold)
        shadowedPath(
          Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(11, 24, 11, 11), const Radius.circular(3))),
          kPaperIvory,
        );
        shadowedPath(
          Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(24, 24, 11, 11), const Radius.circular(3))),
          kPaperCoral,
        );
        shadowedPath(
          Path()..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(17.5, 11.5, 11, 11), const Radius.circular(3))),
          kPaperGold,
        );

      case KgStrand.science:
        // Magnifying lens + tiny sprout inside
        canvas.drawCircle(
          const Offset(22.5, 21.5),
          9.5,
          Paint()..color = kPaperHillNear,
        );
        canvas.drawCircle(
          const Offset(21, 20),
          9.5,
          Paint()..color = kPaperIvory,
        );
        drawPaperSprout(canvas, const Offset(21, 26), 13);
        canvas.drawLine(
          const Offset(28, 27),
          const Offset(35, 34),
          Paint()
            ..color = kPaperGold
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 4,
        );

      case KgStrand.english:
        // Two overlapping dialogue cards
        final backCard = Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(10, 12, 18, 14),
              const Radius.circular(4),
            ),
          );
        shadowedPath(backCard, kPaperCoral);
        final frontCard = Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(19, 20, 18, 14),
              const Radius.circular(4),
            ),
          );
        shadowedPath(frontCard, kPaperIvory);
        canvas.drawLine(
          const Offset(23, 27),
          const Offset(33, 27),
          Paint()
            ..color = kPaperEmerald
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 2.4,
        );

      case KgStrand.art:
        // Paper palette + colorful paper cutouts
        final palette = Path()
          ..addOval(const Rect.fromLTWH(10, 13, 26, 21));
        shadowedPath(palette, kPaperIvory);
        canvas.drawCircle(const Offset(17, 21), 2.8, Paint()..color = kPaperCoral);
        canvas.drawCircle(const Offset(24, 18), 2.8, Paint()..color = kPaperGold);
        canvas.drawCircle(const Offset(29, 24), 2.8, Paint()..color = kPaperSprout);
        canvas.drawCircle(const Offset(20, 28), 2.5, Paint()..color = kPaperEmerald);

      case KgStrand.assessment:
        // Clipboard sheet + golden eight-point star
        final board = Path()
          ..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(12, 12, 22, 25),
              const Radius.circular(4),
            ),
          );
        shadowedPath(board, kPaperIvory);
        drawEightPointStar(canvas, const Offset(23, 24), 6.2, kPaperGold);

      case KgStrand.freePlay:
        // Paper kite + ribbon tail
        final kite = Path()
          ..moveTo(24, 9)
          ..lineTo(34, 20)
          ..lineTo(24, 31)
          ..lineTo(14, 20)
          ..close();
        shadowedPath(kite, kPaperGold);
        final half = Path()
          ..moveTo(24, 9)
          ..lineTo(34, 20)
          ..lineTo(24, 31)
          ..close();
        canvas.drawPath(half, Paint()..color = kPaperCoral);
        final tail = Path()
          ..moveTo(24, 31)
          ..quadraticBezierTo(19, 35, 14, 37);
        canvas.drawPath(
          tail,
          Paint()
            ..color = kPaperIvory
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = 2.2,
        );

      case KgStrand.other:
        drawEightPointStar(
          canvas,
          const Offset(23, 23),
          10,
          kPaperGold,
          shadow: kPaperHillNear,
        );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_KgStrandBadgePainter old) =>
      old.strand != strand || old.shadow != shadow;
}

// ── Pillar 4.1: KgDayLanternHeader & Celebration Card ───────────────────────

/// Session header at the top of `KgDayScreen`: paper hills backdrop, week
/// title, session duration pill, and a row of live [PaperLantern]s — one per
/// visible segment — lighting up with golden flame as segments are ticked or
/// when the day is marked complete.
class KgDayLanternHeader extends StatelessWidget {
  const KgDayLanternHeader({
    super.key,
    required this.weekTitle,
    required this.minutes,
    required this.segments,
    required this.ticked,
    required this.dayDone,
  });

  final String? weekTitle;
  final int minutes;
  final List<KgSegment> segments;
  final Set<int> ticked;
  final bool dayDone;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final bg = c.isDark ? const Color(0xFF0E3E36) : kPaperEmerald;

    return Padding(
      padding: const EdgeInsets.only(bottom: Dt.s12),
      child: CustomPaint(
        key: const ValueKey('kg_day_lantern_header'),
        painter: _SolidPaperShadowPainter(
          shadowColor: c.paperShadow,
          radius: 20,
          offset: const Offset(3, 4),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: ColoredBox(
            color: bg,
            child: CustomPaint(
              painter: const KgMiniHillsStripPainter(),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (weekTitle != null)
                      ContentText(
                        weekTitle!,
                        style: TextStyle(
                          color: c.paperIvory,
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                          height: 1.45,
                        ),
                      ),
                    if (minutes > 0) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: c.paperIvory,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const ExcludeSemantics(
                                child: Icon(
                                  Icons.schedule,
                                  size: 15,
                                  color: kPaperInk,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  l10n.kgHomeMinutes(minutes),
                                  style: const TextStyle(
                                    color: kPaperInk,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w800,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (segments.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 10,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          for (final seg in segments)
                            PaperLantern(
                              key: ValueKey('kg_day_lantern_${seg.index}'),
                              lit: dayDone || ticked.contains(seg.index),
                              height: 30,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Warm paper-cut celebration card shown at the bottom of `KgDayScreen` when
/// the day is marked done: Noor mascot + lit lantern + `kg_day_done_line` +
/// `kg_day_undo` button.
class KgDayCelebrationCard extends StatelessWidget {
  const KgDayCelebrationCard({
    super.key,
    required this.doneText,
    required this.undoLabel,
    required this.onUndo,
  });

  final String doneText;
  final String undoLabel;
  final VoidCallback? onUndo;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return KgPaperCard(
      fill: Color.alphaBlend(
        c.isDark
            ? c.primary.withValues(alpha: .14)
            : kPaperGold.withValues(alpha: .14),
        c.surface,
      ),
      borderColor: kPaperGold,
      borderWidth: 1.8,
      shadowColor: c.isDark ? c.paperShadow : kPaperGold.withValues(alpha: .48),
      margin: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              const ExcludeSemantics(child: NoorMascot(size: 46)),
              const SizedBox(width: 8),
              const PaperLantern(lit: true, height: 38),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  doneText,
                  key: const ValueKey('kg_day_done_line'),
                  style: TextStyle(
                    color: c.ink,
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Dt.s12),
          OutlinedButton(
            key: const ValueKey('kg_day_undo'),
            onPressed: onUndo,
            child: Text(undoLabel),
          ),
        ],
      ),
    );
  }
}

/// Subtle layered paper hills along the bottom edge of a banner or Today card.
class KgMiniHillsStripPainter extends CustomPainter {
  const KgMiniHillsStripPainter({this.opacity = 1.0});
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;

    // Keep eight-point stars in the lower-left half away from the Arabic title
    // in the upper-right region.
    drawEightPointStar(
      canvas,
      Offset(w * 0.11, math.max(22.0, h - 28.0)),
      4.5,
      kPaperGold.withValues(alpha: .45 * opacity),
    );
    drawEightPointStar(
      canvas,
      Offset(w * 0.23, math.max(28.0, h - 18.0)),
      3.4,
      kPaperStarTeal.withValues(alpha: .55 * opacity),
    );

    final far = Path()
      ..moveTo(0, h - 18)
      ..quadraticBezierTo(w * 0.32, h - 30, w * 0.68, h - 14)
      ..quadraticBezierTo(w * 0.86, h - 8, w, h - 20)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      far,
      Paint()..color = kPaperHillFar.withValues(alpha: .55 * opacity),
    );

    final near = Path()
      ..moveTo(0, h - 10)
      ..quadraticBezierTo(w * 0.5, h - 22, w, h - 8)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      near,
      Paint()..color = kPaperHillNear.withValues(alpha: .65 * opacity),
    );
  }

  @override
  bool shouldRepaint(KgMiniHillsStripPainter old) => old.opacity != opacity;
}

/// Numbered parent steps drawn inside crisp cut-paper discs, preserving the
/// exact `'${i + 1}.'` text node that existing tests pin (`find.text('2.')`).
class KgPaperNumberedSteps extends StatelessWidget {
  const KgPaperNumberedSteps(this.steps, {super.key, this.accentColor});
  final List<String> steps;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final accent = accentColor ?? (c.isDark ? c.primary : c.primaryDeep);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CustomPaint(
                  painter: _SolidPaperShadowPainter(
                    shadowColor: c.paperShadow.withValues(alpha: .35),
                    radius: 13,
                    offset: const Offset(1.5, 2),
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 26,
                      minHeight: 26,
                    ),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 3,
                      ),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: .15),
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: accent.withValues(alpha: .45)),
                      ),
                      child: Text(
                        '${i + 1}.',
                        style: TextStyle(
                          color: accent,
                          fontWeight: FontWeight.w900,
                          fontSize: 12.5,
                          height: 1.1,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: ContentText(steps[i])),
              ],
            ),
          ),
      ],
    );
  }
}
