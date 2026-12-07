/// Paper-cut («ورق مقصوص») artwork, primitives, and banners for the four
/// Montessori Co-Play educational games and the Games lobby.
///
/// Every shape here renders on Flutter Impeller without `MaskFilter.blur` and
/// without nested `canvas.saveLayer`: each paper layer paints a solid offset
/// shadow `(+3, +4)` first, then its crisp paper fill on top, reading all
/// ground/ink tokens from `context.colors` (`AppPalette`) for seamless light
/// and dark mode support.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_palette.dart';

/// Canonical paper-cut craft accent tokens from the «نور والقناديل» world.
abstract final class PaperCraftTokens {
  static const Color coral = Color(0xFFF4A492);
  static const Color coralDeep = Color(0xFFD9826F);
  static const Color sprout = Color(0xFF7ED3A6);
  static const Color sproutLight = Color(0xFFA8E6C4);
  static const Color hillFar = Color(0xFF12806D);
  static const Color hillMid = Color(0xFF0D6A5A);
  static const Color hillNear = Color(0xFF094A40);
  static const Color starTeal = Color(0xFF13806C);
  static const Color paperInk = Color(0xFF0F3D36);
  static const Color ivoryMid = Color(0xFFEADBC0);
  static const Color ivoryShadow = Color(0xFFD9C7A7);
  static const Color woodWarm = Color(0xFFC48F5A);
  static const Color woodShadow = Color(0xFF8C5E32);
}

/// Identifies each of the four Montessori Co-Play studios.
enum MontessoriStudioKind {
  treeOfDeeds,
  healthyScale,
  emotionCompass,
  safetyGate;

  static MontessoriStudioKind fromGameId(String id) {
    return switch (id) {
      'tree_of_deeds' => MontessoriStudioKind.treeOfDeeds,
      'healthy_hero' => MontessoriStudioKind.healthyScale,
      'emotion_maze' => MontessoriStudioKind.emotionCompass,
      'data_defender' => MontessoriStudioKind.safetyGate,
      _ => MontessoriStudioKind.treeOfDeeds,
    };
  }
}

/// Strips leading emoji / verdict symbols (such as `✅` or `❌`) from pack copy
/// so Montessori whisper cards stay calm and free of vendor emoji glyphs.
String cleanPaperCopy(String raw) {
  final stripped = raw
      .replaceAll(
        RegExp(
          '[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}]',
          unicode: true,
        ),
        '',
      )
      .trim();
  return stripped.replaceFirst(RegExp(r'^[-–—•:]+\s*'), '').trim();
}

// ── Core Impeller-friendly Paper-Cut Drawing Primitives ───────────────────

void drawPaperPath(
  Canvas canvas,
  Path path, {
  required Color fill,
  required Color shadow,
  Offset offset = const Offset(3, 4),
  Color? stroke,
  double strokeWidth = 1.2,
}) {
  if (offset != Offset.zero) {
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.drawPath(path, Paint()..color = shadow);
    canvas.restore();
  }
  canvas.drawPath(path, Paint()..color = fill);
  if (stroke != null) {
    canvas.drawPath(
      path,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeJoin = StrokeJoin.round,
    );
  }
}

void drawPaperRRect(
  Canvas canvas,
  RRect rrect, {
  required Color fill,
  required Color shadow,
  Offset offset = const Offset(3, 4),
  Color? stroke,
  double strokeWidth = 1.2,
}) {
  if (offset != Offset.zero) {
    canvas.drawRRect(rrect.shift(offset), Paint()..color = shadow);
  }
  canvas.drawRRect(rrect, Paint()..color = fill);
  if (stroke != null) {
    canvas.drawRRect(
      rrect,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
  }
}

void drawPaperCircle(
  Canvas canvas,
  Offset center,
  double radius, {
  required Color fill,
  required Color shadow,
  Offset offset = const Offset(3, 4),
  Color? stroke,
  double strokeWidth = 1.2,
}) {
  if (offset != Offset.zero) {
    canvas.drawCircle(center + offset, radius, Paint()..color = shadow);
  }
  canvas.drawCircle(center, radius, Paint()..color = fill);
  if (stroke != null) {
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = stroke
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );
  }
}

/// Draws an 8-point Islamic geometric star cut from paper.
void drawEightPointStar(
  Canvas canvas,
  Offset center,
  double radius,
  Color color, {
  Color? shadow,
}) {
  final path = Path();
  const points = 16;
  for (var i = 0; i < points; i++) {
    final r = i.isEven ? radius : radius * 0.46;
    final angle = (i * math.pi / 8) - math.pi / 2;
    final pt = Offset(
      center.dx + math.cos(angle) * r,
      center.dy + math.sin(angle) * r,
    );
    if (i == 0) {
      path.moveTo(pt.dx, pt.dy);
    } else {
      path.lineTo(pt.dx, pt.dy);
    }
  }
  path.close();
  if (shadow != null) {
    drawPaperPath(
      canvas,
      path,
      fill: color,
      shadow: shadow,
      offset: const Offset(2, 2.5),
    );
  } else {
    canvas.drawPath(path, Paint()..color = color);
  }
}

/// Draws the «نور» crescent moon with closed smiling arcs (never a human face).
void drawNoorCrescent(
  Canvas canvas,
  Offset center,
  double radius, {
  required Color fill,
  required Color shadow,
  Color? arcInk,
}) {
  final outer = Path()
    ..addOval(Rect.fromCircle(center: center, radius: radius));
  final cutout = Path()
    ..addOval(
      Rect.fromCircle(
        center: center + Offset(radius * 0.36, -radius * 0.16),
        radius: radius * 0.80,
      ),
    );
  final crescent = Path.combine(PathOperation.difference, outer, cutout);
  drawPaperPath(
    canvas,
    crescent,
    fill: fill,
    shadow: shadow,
    offset: const Offset(2.5, 3.5),
  );
  if (arcInk != null && radius >= 13) {
    final eyePaint = Paint()
      ..color = arcInk
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.2, radius * 0.08)
      ..strokeCap = StrokeCap.round;
    final eyeRect = Rect.fromCenter(
      center: center + Offset(-radius * 0.30, radius * 0.05),
      width: radius * 0.28,
      height: radius * 0.20,
    );
    canvas.drawArc(eyeRect, 0.15 * math.pi, 0.7 * math.pi, false, eyePaint);
  }
}

/// Draws a paper-cut Ramadan/home lantern (`قنديل ورقي`).
void drawPaperLantern(
  Canvas canvas,
  Offset topCenter,
  double height, {
  required bool lit,
  required AppPalette palette,
}) {
  final w = height * 0.54;
  final shadow = palette.paperShadow;
  final frameColor = lit ? palette.paperEmerald : palette.track;
  final paneColor = lit
      ? palette.paperGold
      : palette.paperIvory.withValues(alpha: palette.isDark ? 0.22 : 0.65);

  // Hanging ring
  canvas.drawCircle(
    topCenter + Offset(0, height * 0.08),
    height * 0.07,
    Paint()
      ..color = frameColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, height * 0.06),
  );

  // Dome cap
  final cap = Path()
    ..moveTo(topCenter.dx - w * 0.34, topCenter.dy + height * 0.25)
    ..quadraticBezierTo(
      topCenter.dx,
      topCenter.dy + height * 0.10,
      topCenter.dx + w * 0.34,
      topCenter.dy + height * 0.25,
    )
    ..close();
  drawPaperPath(
    canvas,
    cap,
    fill: frameColor,
    shadow: shadow,
    offset: const Offset(2, 2.5),
  );

  // Trapezoid body
  final body = Path()
    ..moveTo(topCenter.dx - w * 0.42, topCenter.dy + height * 0.27)
    ..lineTo(topCenter.dx + w * 0.42, topCenter.dy + height * 0.27)
    ..lineTo(topCenter.dx + w * 0.32, topCenter.dy + height * 0.80)
    ..lineTo(topCenter.dx - w * 0.32, topCenter.dy + height * 0.80)
    ..close();
  drawPaperPath(
    canvas,
    body,
    fill: frameColor,
    shadow: shadow,
    offset: const Offset(2.5, 3.5),
  );

  // Inner glowing paper pane
  final pane = RRect.fromRectAndRadius(
    Rect.fromCenter(
      center: topCenter + Offset(0, height * 0.53),
      width: w * 0.46,
      height: height * 0.38,
    ),
    Radius.circular(w * 0.16),
  );
  canvas.drawRRect(pane, Paint()..color = paneColor);

  if (lit) {
    // Inner warm flame drop
    final flame = Path()
      ..moveTo(topCenter.dx, topCenter.dy + height * 0.40)
      ..quadraticBezierTo(
        topCenter.dx + w * 0.14,
        topCenter.dy + height * 0.55,
        topCenter.dx,
        topCenter.dy + height * 0.64,
      )
      ..quadraticBezierTo(
        topCenter.dx - w * 0.14,
        topCenter.dy + height * 0.55,
        topCenter.dx,
        topCenter.dy + height * 0.40,
      )
      ..close();
    canvas.drawPath(flame, Paint()..color = palette.paperIvory);
  }

  // Foot base
  final foot = RRect.fromRectAndRadius(
    Rect.fromCenter(
      center: topCenter + Offset(0, height * 0.86),
      width: w * 0.52,
      height: height * 0.10,
    ),
    Radius.circular(height * 0.04),
  );
  drawPaperRRect(
    canvas,
    foot,
    fill: frameColor,
    shadow: shadow,
    offset: const Offset(2, 2.5),
  );
}

/// Draws the three layered emerald hills along the bottom of a paper scene.
void drawPaperHillsBackdrop(
  Canvas canvas,
  Size size,
  AppPalette palette, {
  Color? skyOverride,
}) {
  final rect = Offset.zero & size;
  canvas.drawRect(rect, Paint()..color = skyOverride ?? palette.corner.sky);

  // 3 subtle eight-point stars
  final starColor = palette.isDark
      ? PaperCraftTokens.starTeal
      : palette.paperIvory.withValues(alpha: 0.72);
  drawEightPointStar(
    canvas,
    Offset(size.width * 0.14, size.height * 0.22),
    6,
    starColor,
  );
  drawEightPointStar(
    canvas,
    Offset(size.width * 0.84, size.height * 0.18),
    5,
    starColor,
  );
  drawEightPointStar(
    canvas,
    Offset(size.width * 0.52, size.height * 0.14),
    4.5,
    starColor,
  );

  // Far hill
  final far = Path()
    ..moveTo(0, size.height * 0.72)
    ..quadraticBezierTo(
      size.width * 0.28,
      size.height * 0.48,
      size.width * 0.62,
      size.height * 0.66,
    )
    ..quadraticBezierTo(
      size.width * 0.84,
      size.height * 0.76,
      size.width,
      size.height * 0.60,
    )
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();
  drawPaperPath(
    canvas,
    far,
    fill: PaperCraftTokens.hillFar,
    shadow: palette.paperShadow,
    offset: const Offset(0, -3),
  );

  // Mid hill
  final mid = Path()
    ..moveTo(0, size.height * 0.80)
    ..quadraticBezierTo(
      size.width * 0.46,
      size.height * 0.60,
      size.width,
      size.height * 0.76,
    )
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();
  drawPaperPath(
    canvas,
    mid,
    fill: PaperCraftTokens.hillMid,
    shadow: palette.paperShadow,
    offset: const Offset(0, -3),
  );

  // Near valley hill
  final near = Path()
    ..moveTo(0, size.height * 0.88)
    ..quadraticBezierTo(
      size.width * 0.68,
      size.height * 0.75,
      size.width,
      size.height * 0.88,
    )
    ..lineTo(size.width, size.height)
    ..lineTo(0, size.height)
    ..close();
  canvas.drawPath(near, Paint()..color = PaperCraftTokens.hillNear);
}

// ── 1. Family Puzzles Paper-Cut Hero Banner (replaces raster PNG) ──────────

class FamilyPuzzlesPaperBanner extends StatelessWidget {
  const FamilyPuzzlesPaperBanner({super.key, this.height = 132});

  final double height;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    return RepaintBoundary(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _FamilyPuzzlesBannerPainter(palette: palette),
        ),
      ),
    );
  }
}

class _FamilyPuzzlesBannerPainter extends CustomPainter {
  const _FamilyPuzzlesBannerPainter({required this.palette});

  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    drawPaperHillsBackdrop(canvas, size, palette);

    // Noor crescent in the upper corner
    drawNoorCrescent(
      canvas,
      Offset(size.width * 0.16, size.height * 0.34),
      20,
      fill: palette.paperIvory,
      shadow: palette.paperShadow,
      arcInk: PaperCraftTokens.paperInk,
    );

    // Two interlocking paper puzzle tiles in the center
    final tileA = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width * 0.45, size.height * 0.50),
        width: 44,
        height: 44,
      ),
      const Radius.circular(11),
    );
    drawPaperRRect(
      canvas,
      tileA,
      fill: palette.paperIvory,
      shadow: palette.paperShadow,
      offset: const Offset(3, 4),
    );
    drawEightPointStar(
      canvas,
      Offset(size.width * 0.45, size.height * 0.50),
      10,
      palette.paperEmerald,
    );

    final tileB = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width * 0.57, size.height * 0.54),
        width: 42,
        height: 42,
      ),
      const Radius.circular(11),
    );
    drawPaperRRect(
      canvas,
      tileB,
      fill: PaperCraftTokens.coral,
      shadow: palette.paperShadow,
      offset: const Offset(3, 4),
    );
    // Connector knob
    drawPaperCircle(
      canvas,
      Offset(size.width * 0.51, size.height * 0.52),
      7,
      fill: palette.paperIvory,
      shadow: palette.paperShadow,
      offset: const Offset(2, 2.5),
    );

    // Sprout on the hill
    final leafLeft = Path()
      ..moveTo(size.width * 0.58, size.height * 0.74)
      ..quadraticBezierTo(
        size.width * 0.53,
        size.height * 0.63,
        size.width * 0.57,
        size.height * 0.60,
      )
      ..quadraticBezierTo(
        size.width * 0.60,
        size.height * 0.65,
        size.width * 0.58,
        size.height * 0.74,
      );
    drawPaperPath(
      canvas,
      leafLeft,
      fill: PaperCraftTokens.sprout,
      shadow: palette.paperShadow,
      offset: const Offset(2, 3),
    );

    // Hanging paper lanterns on the right
    drawPaperLantern(
      canvas,
      Offset(size.width * 0.80, size.height * 0.14),
      46,
      lit: true,
      palette: palette,
    );
    drawPaperLantern(
      canvas,
      Offset(size.width * 0.90, size.height * 0.24),
      36,
      lit: true,
      palette: palette,
    );
  }

  @override
  bool shouldRepaint(covariant _FamilyPuzzlesBannerPainter oldDelegate) =>
      oldDelegate.palette != palette;
}

// ── 2. Per-Game Paper-Cut Badge & Hero Illustration ────────────────────────

class PaperGameArtBadge extends StatelessWidget {
  const PaperGameArtBadge({
    super.key,
    required this.kind,
    this.size = 60,
  });

  final MontessoriStudioKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _PaperGameBadgePainter(kind: kind, palette: palette),
        ),
      ),
    );
  }
}

class _PaperGameBadgePainter extends CustomPainter {
  const _PaperGameBadgePainter({required this.kind, required this.palette});

  final MontessoriStudioKind kind;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final bgRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width - 3, size.height - 4),
      Radius.circular(size.width * 0.28),
    );
    drawPaperRRect(
      canvas,
      bgRect,
      fill: palette.paperEmerald,
      shadow: palette.paperShadow,
      offset: const Offset(3, 4),
    );

    final c = Offset((size.width - 3) / 2, (size.height - 4) / 2);
    final s = size.width;

    switch (kind) {
      case MontessoriStudioKind.treeOfDeeds:
        // Trunk
        final trunk = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: c + Offset(0, s * 0.18),
            width: s * 0.13,
            height: s * 0.30,
          ),
          const Radius.circular(3),
        );
        drawPaperRRect(
          canvas,
          trunk,
          fill: PaperCraftTokens.woodWarm,
          shadow: palette.paperShadow,
          offset: const Offset(2, 2.5),
        );
        // Layered paper crown
        drawPaperCircle(
          canvas,
          c + Offset(-s * 0.11, -s * 0.02),
          s * 0.16,
          fill: PaperCraftTokens.sprout,
          shadow: palette.paperShadow,
          offset: const Offset(2, 3),
        );
        drawPaperCircle(
          canvas,
          c + Offset(s * 0.11, -s * 0.02),
          s * 0.16,
          fill: PaperCraftTokens.sprout,
          shadow: palette.paperShadow,
          offset: const Offset(2, 3),
        );
        drawPaperCircle(
          canvas,
          c + Offset(0, -s * 0.12),
          s * 0.18,
          fill: PaperCraftTokens.sproutLight,
          shadow: palette.paperShadow,
          offset: const Offset(2, 3),
        );
        // Glowing gold fruit
        drawPaperCircle(
          canvas,
          c + Offset(s * 0.08, -s * 0.06),
          s * 0.055,
          fill: palette.paperGold,
          shadow: palette.paperShadow,
          offset: const Offset(1.5, 2),
        );
        drawPaperCircle(
          canvas,
          c + Offset(-s * 0.08, -s * 0.12),
          s * 0.05,
          fill: PaperCraftTokens.coral,
          shadow: palette.paperShadow,
          offset: const Offset(1.5, 2),
        );

      case MontessoriStudioKind.healthyScale:
        // Balance base & pillar
        final base = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: c + Offset(0, s * 0.25),
            width: s * 0.44,
            height: s * 0.09,
          ),
          const Radius.circular(4),
        );
        drawPaperRRect(
          canvas,
          base,
          fill: palette.paperIvory,
          shadow: palette.paperShadow,
          offset: const Offset(2, 2.5),
        );
        final pillar = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: c + Offset(0, s * 0.03),
            width: s * 0.09,
            height: s * 0.42,
          ),
          const Radius.circular(3),
        );
        drawPaperRRect(
          canvas,
          pillar,
          fill: palette.paperIvory,
          shadow: palette.paperShadow,
          offset: const Offset(2, 2.5),
        );
        // Beam
        final beam = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: c + Offset(0, -s * 0.14),
            width: s * 0.58,
            height: s * 0.07,
          ),
          const Radius.circular(3),
        );
        drawPaperRRect(
          canvas,
          beam,
          fill: palette.paperGold,
          shadow: palette.paperShadow,
          offset: const Offset(2, 2.5),
        );
        // Two pans
        for (final sign in [-1.0, 1.0]) {
          final panCenter = c + Offset(sign * s * 0.21, s * 0.06);
          final pan = Path()
            ..addArc(
              Rect.fromCenter(
                center: panCenter,
                width: s * 0.24,
                height: s * 0.16,
              ),
              0,
              math.pi,
            )
            ..close();
          drawPaperPath(
            canvas,
            pan,
            fill: sign < 0 ? PaperCraftTokens.sprout : PaperCraftTokens.coral,
            shadow: palette.paperShadow,
            offset: const Offset(2, 2.5),
          );
        }

      case MontessoriStudioKind.emotionCompass:
        // Paper compass dial
        drawPaperCircle(
          canvas,
          c,
          s * 0.29,
          fill: palette.paperIvory,
          shadow: palette.paperShadow,
          offset: const Offset(2.5, 3.5),
        );
        drawPaperCircle(
          canvas,
          c,
          s * 0.21,
          fill: PaperCraftTokens.hillFar,
          shadow: PaperCraftTokens.ivoryShadow,
          offset: const Offset(1.5, 2),
        );
        // Diamond compass needle (gold + coral, no human face)
        final north = Path()
          ..moveTo(c.dx, c.dy - s * 0.18)
          ..lineTo(c.dx + s * 0.06, c.dy)
          ..lineTo(c.dx - s * 0.06, c.dy)
          ..close();
        canvas.drawPath(north, Paint()..color = palette.paperGold);
        final south = Path()
          ..moveTo(c.dx, c.dy + s * 0.18)
          ..lineTo(c.dx + s * 0.06, c.dy)
          ..lineTo(c.dx - s * 0.06, c.dy)
          ..close();
        canvas.drawPath(south, Paint()..color = PaperCraftTokens.coral);
        canvas.drawCircle(c, s * 0.04, Paint()..color = palette.paperIvory);

      case MontessoriStudioKind.safetyGate:
        // Pointed Islamic arch gate
        final archW = s * 0.50;
        final archH = s * 0.56;
        final left = c.dx - archW / 2;
        final right = c.dx + archW / 2;
        final bottom = c.dy + archH / 2;
        final top = c.dy - archH / 2;
        final arch = Path()
          ..moveTo(left, bottom)
          ..lineTo(left, c.dy - archH * 0.05)
          ..quadraticBezierTo(left, top + archH * 0.08, c.dx, top)
          ..quadraticBezierTo(
            right,
            top + archH * 0.08,
            right,
            c.dy - archH * 0.05,
          )
          ..lineTo(right, bottom)
          ..close();
        drawPaperPath(
          canvas,
          arch,
          fill: palette.paperIvory,
          shadow: palette.paperShadow,
          offset: const Offset(2.5, 3.5),
        );
        // Mashrabiya horizontal bolt
        final bolt = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: c + Offset(0, s * 0.04),
            width: s * 0.36,
            height: s * 0.10,
          ),
          const Radius.circular(3),
        );
        drawPaperRRect(
          canvas,
          bolt,
          fill: PaperCraftTokens.woodWarm,
          shadow: PaperCraftTokens.ivoryShadow,
          offset: const Offset(2, 2),
        );
        // Lit lantern dot at arch apex
        drawEightPointStar(
          canvas,
          Offset(c.dx, top + archH * 0.24),
          s * 0.08,
          palette.paperGold,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _PaperGameBadgePainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.palette != palette;
}

/// Small row of 3 paper-cut lanterns used in level stations and result dialogs.
class PaperLanternTrio extends StatelessWidget {
  const PaperLanternTrio({
    super.key,
    required this.litCount,
    this.lanternHeight = 24,
  });

  final int litCount;
  final double lanternHeight;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    return RepaintBoundary(
      child: SizedBox(
        width: lanternHeight * 2.3,
        height: lanternHeight,
        child: CustomPaint(
          painter: _LanternTrioPainter(
            litCount: litCount,
            palette: palette,
          ),
        ),
      ),
    );
  }
}

class _LanternTrioPainter extends CustomPainter {
  const _LanternTrioPainter({
    required this.litCount,
    required this.palette,
  });

  final int litCount;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / 3;
    for (var i = 0; i < 3; i++) {
      drawPaperLantern(
        canvas,
        Offset(step * (i + 0.5), 0),
        size.height,
        lit: i < litCount,
        palette: palette,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LanternTrioPainter oldDelegate) =>
      oldDelegate.litCount != litCount || oldDelegate.palette != palette;
}
