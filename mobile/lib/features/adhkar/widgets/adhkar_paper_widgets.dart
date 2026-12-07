/// «ورق مقصوص» ornaments and tactile reading flame-beads for [AdhkarScreen].
///
/// Replaces system Unicode emojis (`📖`, `🕌`, `💡`) with die-cut 8-point
/// Islamic seals ([AdhkarKindSealPainter]) and provides a quiet 3-flame lantern
/// reading counter ([AdhkarLanternCounter]) with solid offset paper shadows.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/haptics.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_palette.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/paper_engine/paper_spring.dart';

/// Drawn paper-cut 8-point star seal representing the item kind (`verse`,
/// `hadith`, or `tip`) without Unicode emojis.
class AdhkarKindSeal extends StatelessWidget {
  const AdhkarKindSeal({
    super.key,
    required this.kind,
    this.size = 30,
  });

  final String kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(size),
          painter: AdhkarKindSealPainter(
            kind: kind,
            palette: palette,
          ),
        ),
      ),
    );
  }
}

class AdhkarKindSealPainter extends CustomPainter {
  const AdhkarKindSealPainter({
    required this.kind,
    required this.palette,
  });

  final String kind;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = size.center(Offset.zero);
    final r = size.shortestSide * 0.44;

    final badgeFill = switch (kind) {
      'verse' => palette.paperEmerald,
      'hadith' => Color.lerp(palette.paperEmerald, palette.paperGold, 0.25)!,
      _ => palette.paperGold,
    };
    final glyphColor = switch (kind) {
      'verse' || 'hadith' => palette.paperIvory,
      _ => palette.corner.onGold,
    };

    // 1. Hard offset paper shadow.
    _drawOctagram(
      canvas,
      center + const Offset(2, 2.5),
      r,
      Paint()..color = palette.paperShadow,
    );

    // 2. Main 8-point star seal.
    _drawOctagram(canvas, center, r, Paint()..color = badgeFill);

    // 3. Inner motif: open book (verse), mihrab arch (hadith), or flame (tip).
    final motifPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = glyphColor;
    switch (kind) {
      case 'verse':
        final w = r * 0.85;
        final h = r * 0.62;
        final leftLeaf = Path()
          ..moveTo(center.dx - 0.8, center.dy - h * 0.45)
          ..lineTo(center.dx - w * 0.55, center.dy - h * 0.55)
          ..lineTo(center.dx - w * 0.55, center.dy + h * 0.45)
          ..lineTo(center.dx - 0.8, center.dy + h * 0.55)
          ..close();
        final rightLeaf = Path()
          ..moveTo(center.dx + 0.8, center.dy - h * 0.45)
          ..lineTo(center.dx + w * 0.55, center.dy - h * 0.55)
          ..lineTo(center.dx + w * 0.55, center.dy + h * 0.45)
          ..lineTo(center.dx + 0.8, center.dy + h * 0.55)
          ..close();
        canvas.drawPath(leftLeaf, motifPaint);
        canvas.drawPath(rightLeaf, motifPaint);
      case 'hadith':
        final archW = r * 0.66;
        final archH = r * 0.80;
        final arch = Path()
          ..moveTo(center.dx - archW / 2, center.dy + archH * 0.48)
          ..lineTo(center.dx - archW / 2, center.dy - archH * 0.05)
          ..quadraticBezierTo(
            center.dx - archW * 0.45,
            center.dy - archH * 0.50,
            center.dx,
            center.dy - archH * 0.58,
          )
          ..quadraticBezierTo(
            center.dx + archW * 0.45,
            center.dy - archH * 0.50,
            center.dx + archW / 2,
            center.dy - archH * 0.05,
          )
          ..lineTo(center.dx + archW / 2, center.dy + archH * 0.48)
          ..close();
        canvas.drawPath(arch, motifPaint);
      default:
        final flameH = r * 0.78;
        final flame = Path()
          ..moveTo(center.dx, center.dy - flameH * 0.58)
          ..quadraticBezierTo(
            center.dx + flameH * 0.46,
            center.dy,
            center.dx,
            center.dy + flameH * 0.52,
          )
          ..quadraticBezierTo(
            center.dx - flameH * 0.46,
            center.dy,
            center.dx,
            center.dy - flameH * 0.58,
          )
          ..close();
        canvas.drawPath(flame, motifPaint);
    }
  }

  static void _drawOctagram(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint,
  ) {
    final path = Path();
    for (var i = 0; i < 16; i++) {
      final angle = (math.pi / 8) * i - math.pi / 2;
      final r = i.isEven ? radius : radius * 0.68;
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
  bool shouldRepaint(covariant AdhkarKindSealPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.palette != palette;
}

/// Delicate 8-point corner star watermark painted inside each Adhkar paper card.
class AdhkarFiligreePainter extends CustomPainter {
  const AdhkarFiligreePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = color;
    final center = Offset(size.width - 24, 24);
    final path = Path();
    for (var i = 0; i < 16; i++) {
      final angle = (math.pi / 8) * i - math.pi / 2;
      final r = i.isEven ? 12.0 : 5.8;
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
  bool shouldRepaint(covariant AdhkarFiligreePainter oldDelegate) =>
      oldDelegate.color != color;
}

/// Tactile 3-flame paper lantern counter for quietly marking dhikr repetitions
/// without gamification, scores, or distracting sounds.
class AdhkarLanternCounter extends StatelessWidget {
  const AdhkarLanternCounter({
    super.key,
    required this.litCount,
    required this.onTap,
    this.totalFlames = 3,
  });

  final int litCount;
  final int totalFlames;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    final isEn = Localizations.localeOf(context).languageCode.startsWith('en');
    final label = isEn
        ? 'Reading flames: $litCount of $totalFlames'
        : 'شعلات القراءة: $litCount من $totalFlames';

    return PaperSpringPressable(
      minTouchDimension: Dt.minTouch,
      semanticLabel: label,
      onTapFeedback: () {
        final next = litCount >= totalFlames ? 0 : litCount + 1;
        if (next == totalFlames) {
          Haptics.lanternLit(sound: false);
        } else {
          Haptics.beadClick(sound: false);
        }
      },
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: RepaintBoundary(
          child: CustomPaint(
            size: Size(totalFlames * 20.0 + 8.0, 26.0),
            painter: AdhkarFlameBeadsPainter(
              litCount: litCount,
              totalFlames: totalFlames,
              palette: palette,
            ),
          ),
        ),
      ),
    );
  }
}

class AdhkarFlameBeadsPainter extends CustomPainter {
  const AdhkarFlameBeadsPainter({
    required this.litCount,
    required this.totalFlames,
    required this.palette,
  });

  final int litCount;
  final int totalFlames;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || totalFlames <= 0) return;
    final step = size.width / totalFlames;
    final cy = size.height * 0.54;

    // Connecting cord behind the lantern beads.
    if (totalFlames > 1) {
      final x0 = step * 0.5;
      final x1 = size.width - step * 0.5;
      canvas.drawLine(
        Offset(x0, cy + 2),
        Offset(x1, cy + 2),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = palette.track,
      );
    }

    for (var i = 0; i < totalFlames; i++) {
      final cx = step * (i + 0.5);
      final isLit = i < litCount;
      _drawLanternFlameBead(canvas, Offset(cx, cy), isLit: isLit);
    }
  }

  void _drawLanternFlameBead(
    Canvas canvas,
    Offset center, {
    required bool isLit,
  }) {
    final flamePath = Path()
      ..moveTo(center.dx, center.dy - 9.0)
      ..quadraticBezierTo(
        center.dx + 7.2,
        center.dy - 1.0,
        center.dx,
        center.dy + 7.5,
      )
      ..quadraticBezierTo(
        center.dx - 7.2,
        center.dy - 1.0,
        center.dx,
        center.dy - 9.0,
      )
      ..close();

    // Hard offset paper shadow.
    canvas.drawPath(
      flamePath.shift(const Offset(1.8, 2.4)),
      Paint()
        ..color = palette.paperShadow.withValues(alpha: isLit ? 0.85 : 0.30),
    );

    // Paper flame body.
    final fill = isLit
        ? palette.paperGold
        : (palette.isDark ? palette.surfaceAlt : palette.track);
    canvas.drawPath(flamePath, Paint()..color = fill);

    // Crisp rim & inner core when lit.
    canvas.drawPath(
      flamePath,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = isLit
            ? palette.paperEmerald.withValues(alpha: 0.65)
            : palette.inkSoft.withValues(alpha: 0.35),
    );

    if (isLit) {
      canvas.drawCircle(
        center + const Offset(0, 1.2),
        2.3,
        Paint()..color = palette.paperIvory,
      );
    }
  }

  @override
  bool shouldRepaint(covariant AdhkarFlameBeadsPainter oldDelegate) =>
      oldDelegate.litCount != litCount ||
      oldDelegate.totalFlames != totalFlames ||
      oldDelegate.palette != palette;
}
