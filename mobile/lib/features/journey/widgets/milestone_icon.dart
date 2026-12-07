/// Milestone badge & «ورق مقصوص» paper stamp fallback.
///
/// Shows a milestone's custom SVG badge illustration when one exists
/// ([milestoneBadgeAsset]); otherwise renders a hand-cut vector paper stamp
/// ([MilestonePaperStamp]) via [CustomPainter] — never falling back to raw
/// system Unicode emojis.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_palette.dart';
import '../../../widgets/ui/art_image.dart';
import '../data/journey_milestones.dart';

class MilestoneIcon extends StatelessWidget {
  const MilestoneIcon({
    super.key,
    required this.milestoneKey,
    required this.emoji,
    this.size = 40,
  });

  final String milestoneKey;
  final String emoji;
  final double size;

  @override
  Widget build(BuildContext context) {
    final asset = milestoneBadgeAsset(milestoneKey);
    if (asset == null) {
      return MilestonePaperStamp(
        milestoneKey: milestoneKey,
        size: size,
      );
    }
    return ArtImage(
      asset,
      width: size,
      height: size,
      fallback: (_) => MilestonePaperStamp(
        milestoneKey: milestoneKey,
        size: size,
      ),
    );
  }
}

/// Motif categories for [MilestonePaperStampPainter].
enum MilestoneStampMotif {
  /// Sprout / developmental growth (`dev_*`, motor & early years).
  sprout,

  /// Open book / speech / learning (`read`, `word`, `school`, `quran`).
  book,

  /// Pointed Islamic arch / worship (`prayer`, `masjid`, `fast`).
  arch,

  /// Eight-point star & crescent crest (custom & general milestones).
  crest,
}

MilestoneStampMotif stampMotifForKey(String key) {
  final k = key.toLowerCase();
  if (k.contains('pray') || k.contains('fast') || k.contains('ramadan')) {
    return MilestoneStampMotif.arch;
  }
  if (k.contains('school') ||
      k.contains('read') ||
      k.contains('word') ||
      k.contains('speak') ||
      k.contains('surah') ||
      k.contains('book')) {
    return MilestoneStampMotif.book;
  }
  if (k.startsWith('dev_') ||
      k.contains('grow') ||
      k.contains('walk') ||
      k.contains('sit') ||
      k.contains('age')) {
    return MilestoneStampMotif.sprout;
  }
  return MilestoneStampMotif.crest;
}

/// Die-cut «ورق مقصوص» octagonal paper stamp drawn with solid offset shadows.
class MilestonePaperStamp extends StatelessWidget {
  const MilestonePaperStamp({
    super.key,
    required this.milestoneKey,
    this.size = 40,
    this.highlighted = false,
  });

  final String milestoneKey;
  final double size;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          key: ValueKey('milestone_paper_stamp_$milestoneKey'),
          size: Size.square(size),
          painter: MilestonePaperStampPainter(
            motif: stampMotifForKey(milestoneKey),
            palette: palette,
            highlighted: highlighted,
          ),
        ),
      ),
    );
  }
}

class MilestonePaperStampPainter extends CustomPainter {
  const MilestonePaperStampPainter({
    required this.motif,
    required this.palette,
    this.highlighted = false,
  });

  final MilestoneStampMotif motif;
  final AppPalette palette;
  final bool highlighted;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = size.center(Offset.zero);
    final r = size.shortestSide * 0.44;

    final baseFill = highlighted
        ? palette.paperGold
        : (motif == MilestoneStampMotif.sprout
            ? palette.corner.hillFar
            : palette.paperEmerald);
    final innerColor =
        highlighted ? palette.corner.onGold : palette.paperIvory;
    final accentColor =
        highlighted ? palette.paperEmerald : palette.paperGold;

    // 1. Solid paper offset shadow (`(+2.5, +3.2)`), never blurred.
    _drawScallopedSeal(
      canvas,
      center + const Offset(2.5, 3.2),
      r,
      Paint()..color = palette.paperShadow,
    );

    // 2. Cut paper seal body + inner stitched ring.
    _drawScallopedSeal(canvas, center, r, Paint()..color = baseFill);
    canvas.drawCircle(
      center,
      r * 0.74,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = innerColor.withValues(alpha: 0.36),
    );

    // 3. Central paper-cut emblem.
    final fg = Paint()
      ..style = PaintingStyle.fill
      ..color = innerColor;

    switch (motif) {
      case MilestoneStampMotif.sprout:
        final stem = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.9
          ..strokeCap = StrokeCap.round
          ..color = innerColor;
        canvas.drawLine(
          center + Offset(0, r * 0.42),
          center - Offset(0, r * 0.22),
          stem,
        );
        final leftLeaf = Path()
          ..moveTo(center.dx, center.dy + r * 0.06)
          ..quadraticBezierTo(
            center.dx - r * 0.48,
            center.dy - r * 0.34,
            center.dx - r * 0.06,
            center.dy - r * 0.40,
          )
          ..close();
        final rightLeaf = Path()
          ..moveTo(center.dx, center.dy - r * 0.02)
          ..quadraticBezierTo(
            center.dx + r * 0.48,
            center.dy - r * 0.40,
            center.dx + r * 0.06,
            center.dy - r * 0.44,
          )
          ..close();
        canvas.drawPath(leftLeaf, fg);
        canvas.drawPath(rightLeaf, fg);
        canvas.drawCircle(
          center - Offset(0, r * 0.44),
          r * 0.10,
          Paint()..color = accentColor,
        );
      case MilestoneStampMotif.book:
        final bw = r * 0.86;
        final bh = r * 0.58;
        final leftPage = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: center - Offset(bw * 0.25, 0),
            width: bw * 0.44,
            height: bh,
          ),
          const Radius.circular(2),
        );
        final rightPage = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: center + Offset(bw * 0.25, 0),
            width: bw * 0.44,
            height: bh,
          ),
          const Radius.circular(2),
        );
        canvas.drawRRect(leftPage, fg);
        canvas.drawRRect(rightPage, fg);
        canvas.drawCircle(
          center - Offset(0, bh * 0.68),
          r * 0.11,
          Paint()..color = accentColor,
        );
      case MilestoneStampMotif.arch:
        final aw = r * 0.68;
        final ah = r * 0.80;
        final arch = Path()
          ..moveTo(center.dx - aw / 2, center.dy + ah * 0.46)
          ..lineTo(center.dx - aw / 2, center.dy - ah * 0.04)
          ..quadraticBezierTo(
            center.dx - aw * 0.42,
            center.dy - ah * 0.46,
            center.dx,
            center.dy - ah * 0.54,
          )
          ..quadraticBezierTo(
            center.dx + aw * 0.42,
            center.dy - ah * 0.46,
            center.dx + aw / 2,
            center.dy - ah * 0.04,
          )
          ..lineTo(center.dx + aw / 2, center.dy + ah * 0.46)
          ..close();
        canvas.drawPath(arch, fg);
        canvas.drawCircle(
          center,
          r * 0.13,
          Paint()..color = accentColor,
        );
      case MilestoneStampMotif.crest:
        // Paper crescent + small 8-point star.
        final outerR = r * 0.42;
        final crescent = Path.combine(
          PathOperation.difference,
          Path()..addOval(Rect.fromCircle(center: center, radius: outerR)),
          Path()
            ..addOval(
              Rect.fromCircle(
                center: center + Offset(outerR * 0.36, -outerR * 0.18),
                radius: outerR * 0.82,
              ),
            ),
        );
        canvas.drawPath(crescent, fg);
        canvas.drawCircle(
          center + Offset(outerR * 0.38, -outerR * 0.20),
          r * 0.12,
          Paint()..color = accentColor,
        );
    }
  }

  static void _drawScallopedSeal(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint,
  ) {
    final path = Path();
    const points = 16;
    for (var i = 0; i < points; i++) {
      final angle = (2 * math.pi * i / points) - math.pi / 2;
      final rad = i.isEven ? radius : radius * 0.86;
      final pt = center + Offset(math.cos(angle) * rad, math.sin(angle) * rad);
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
  bool shouldRepaint(covariant MilestonePaperStampPainter oldDelegate) =>
      oldDelegate.motif != motif ||
      oldDelegate.palette != palette ||
      oldDelegate.highlighted != highlighted;
}
