/// Tactile «ورق مقصوص» widgets for [OffscreenActivitiesScreen]:
///   1. [TactileActivityEnvelope] — interactive Canson paper envelope at the
///      top of the screen that unfolds with [PaperSprings.cardFold] and
///      [Haptics.paperFold] to draw a suggested home activity card.
///   2. [ActivityCategoryMedallion] — drawn paper-cut category stamp replacing
///      plain text lists with tactile cutout slips.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/haptics.dart';
import '../../core/motion.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_palette.dart';
import '../../theme/design_tokens.dart';
import '../../widgets/paper_engine/paper_spring.dart';
import '../../widgets/paper_engine/paper_surface.dart';

/// Semantic home-activity motif inferred from the activity id / age band so
/// every paper card carries a distinct hand-cut stamp without Unicode emojis.
enum OffscreenMotif {
  /// Picture books, reading, naming words.
  book,

  /// Pouring water, sensory play, kitchen vessels.
  water,

  /// Household care, sorting, setting the table, building blocks.
  craft,

  /// Nature, movement, hide-and-seek, outdoor observation.
  sprout,
}

OffscreenMotif motifForActivity(Map<String, dynamic> activity, String band) {
  final id = (activity['id'] as String? ?? '').toLowerCase();
  if (id.contains('book') ||
      id.contains('read') ||
      id.contains('story') ||
      id.contains('name') ||
      id.contains('letter')) {
    return OffscreenMotif.book;
  }
  if (id.contains('water') ||
      id.contains('pour') ||
      id.contains('wash') ||
      id.contains('cook') ||
      id.contains('dough')) {
    return OffscreenMotif.water;
  }
  if (id.contains('table') ||
      id.contains('sort') ||
      id.contains('build') ||
      id.contains('draw') ||
      id.contains('fold')) {
    return OffscreenMotif.craft;
  }
  if (id.isNotEmpty) {
    return OffscreenMotif.values[id.hashCode.abs() % OffscreenMotif.values.length];
  }
  return switch (band) {
    'under-2' => OffscreenMotif.sprout,
    '2-3' => OffscreenMotif.water,
    '4-6' => OffscreenMotif.craft,
    _ => OffscreenMotif.book,
  };
}

/// Interactive paper-cut envelope («جراب أنشطة البيت الورقي») that opens on tap
/// with a gentle spring crease and draws a home activity card for the family.
class TactileActivityEnvelope extends StatefulWidget {
  const TactileActivityEnvelope({
    super.key,
    required this.band,
    required this.activities,
  });

  final String band;
  final List<Map<String, dynamic>> activities;

  @override
  State<TactileActivityEnvelope> createState() =>
      _TactileActivityEnvelopeState();
}

class _TactileActivityEnvelopeState extends State<TactileActivityEnvelope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flapController =
      AnimationController.unbounded(value: 0.0, vsync: this);

  bool _isOpen = false;
  int _drawnIndex = -1;
  bool _reducedMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = reduceMotion(context);
    if (_reducedMotion && _flapController.isAnimating) {
      _flapController
        ..stop()
        ..value = _isOpen ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant TactileActivityEnvelope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.band != widget.band) {
      _isOpen = false;
      _drawnIndex = -1;
      _animateFlap(0.0);
    } else if (_drawnIndex >= widget.activities.length) {
      _drawnIndex = widget.activities.isEmpty ? -1 : 0;
    }
  }

  void _animateFlap(double target) {
    if (!mounted) return;
    if (_reducedMotion) {
      _flapController
        ..stop()
        ..value = target;
      return;
    }
    _flapController.animateWith(
      PaperSprings.simulation(
        PaperSprings.cardFold,
        start: _flapController.value,
        end: target,
        velocity: _flapController.velocity,
      ),
    );
  }

  void _drawCard() {
    if (widget.activities.isEmpty) return;
    Haptics.paperFold();
    setState(() {
      _isOpen = true;
      _drawnIndex = (_drawnIndex + 1) % widget.activities.length;
    });
    _animateFlap(1.0);
  }

  @override
  void dispose() {
    _flapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l10n = AppLocalizations.of(context);
    final isEn = Localizations.localeOf(context).languageCode.startsWith('en');
    final hasActivities = widget.activities.isNotEmpty;
    final drawn = (_isOpen &&
            _drawnIndex >= 0 &&
            _drawnIndex < widget.activities.length)
        ? widget.activities[_drawnIndex]
        : null;

    final title = isEn ? 'Home Activity Envelope' : 'جراب أنشطة البيت';
    final subtitle = !hasActivities
        ? (isEn
            ? 'Choose an age band above to browse activities'
            : 'اختر الفئة العمرية من الشريط أعلاه لاستعراض الأنشطة')
        : (_isOpen
            ? (isEn
                ? 'Tap the envelope to draw another home card'
                : 'المس الجراب الورقي لسحب بطاقة نشاط أخرى')
            : (isEn
                ? 'Tap the paper envelope to draw a family activity'
                : 'المس الجراب الورقي لفتحه وسحب نشاط منزلي للأسرة'));

    return Column(
      key: const ValueKey('offscreen_activity_envelope'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaperSpringPressable(
          key: const ValueKey('offscreen_envelope_tap'),
          onTap: hasActivities ? _drawCard : null,
          semanticLabel: '$title — $subtitle',
          spring: PaperSprings.cardFold,
          child: PaperCutCard(
            tone: PaperTone.emerald,
            shadowOffset: const Offset(4, 5),
            padding: const EdgeInsets.all(Dt.s16),
            child: Row(
              children: [
                SizedBox(
                  width: 84,
                  height: 68,
                  child: RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _flapController,
                      builder: (context, _) {
                        final progress = reduceMotion(context)
                            ? (_isOpen ? 1.0 : 0.0)
                            : _flapController.value.clamp(0.0, 1.15);
                        return CustomPaint(
                          painter: PaperEnvelopePainter(
                            openProgress: progress,
                            palette: c,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(width: Dt.s16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: c.paperIvory,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.45,
                          color: c.paperIvory.withValues(alpha: 0.95),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (drawn != null) ...[
          const SizedBox(height: Dt.s12),
          OffscreenPaperActivityCard(
            key: const ValueKey('offscreen_drawn_card'),
            activity: drawn,
            band: widget.band,
            tone: PaperTone.gold,
            headerBadge: isEn
                ? 'Suggested from the envelope · ${l10n.offscreenTitle}'
                : 'اقتراح الجراب الورقي · ${l10n.offscreenTitle}',
          ),
        ],
      ],
    );
  }
}

/// Paints a tactile folded Canson paper envelope with a gold wax/paper octagram
/// seal and an ivory activity slip rising out as [openProgress] approaches `1`.
class PaperEnvelopePainter extends CustomPainter {
  const PaperEnvelopePainter({
    required this.openProgress,
    required this.palette,
  });

  final double openProgress;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final p = openProgress.clamp(0.0, 1.15);
    final w = size.width;
    final h = size.height;

    final pocketTop = h * 0.28;
    final pocketRect = Rect.fromLTWH(4, pocketTop, w - 8, h - pocketTop - 4);
    final pocketRRect = RRect.fromRectAndRadius(
      pocketRect,
      const Radius.circular(10),
    );

    // 1. Solid paper shadow behind envelope pocket.
    canvas.drawRRect(
      pocketRRect.shift(const Offset(3, 4)),
      Paint()..color = palette.paperShadow,
    );

    // 2. Envelope back wall (dark interior).
    canvas.drawRRect(
      pocketRRect,
      Paint()
        ..color = Color.lerp(palette.paperEmerald, palette.paperShadow, 0.42)!,
    );

    // 3. Open top flap (hinged upward when p > 0.35).
    final flapLift = (p * 1.1).clamp(0.0, 1.0);
    if (flapLift > 0.45) {
      final upY = pocketTop - (flapLift - 0.45) * (pocketTop * 1.45);
      final openFlap = Path()
        ..moveTo(pocketRect.left + 2, pocketTop + 1)
        ..lineTo(w * 0.5, upY)
        ..lineTo(pocketRect.right - 2, pocketTop + 1)
        ..close();
      canvas.drawPath(
        openFlap.shift(const Offset(2, 2.5)),
        Paint()..color = palette.paperShadow,
      );
      canvas.drawPath(
        openFlap,
        Paint()
          ..color = Color.lerp(palette.paperIvory, palette.paperGold, 0.28)!,
      );
    }

    // 4. Rising ivory activity card slip inside the pocket.
    final slipRise = (p * 16.0).clamp(2.0, 19.0);
    final slipRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        pocketRect.left + 9,
        pocketTop - slipRise + 4,
        pocketRect.width - 18,
        pocketRect.height * 0.72,
      ),
      const Radius.circular(6),
    );
    canvas.drawRRect(
      slipRect.shift(const Offset(2, 2)),
      Paint()..color = palette.paperShadow.withValues(alpha: 0.55),
    );
    canvas.drawRRect(slipRect, Paint()..color = palette.paperIvory);
    // Two miniature ruled ink lines on the peeking slip.
    final linePaint = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round
      ..color = palette.paperEmerald.withValues(alpha: 0.55);
    canvas.drawLine(
      Offset(slipRect.left + 8, slipRect.top + 8),
      Offset(slipRect.right - 12, slipRect.top + 8),
      linePaint,
    );
    canvas.drawLine(
      Offset(slipRect.left + 8, slipRect.top + 14),
      Offset(slipRect.right - 22, slipRect.top + 14),
      linePaint,
    );

    // 5. Front folded pocket flaps (left, right, bottom).
    canvas.save();
    canvas.clipRRect(pocketRRect);

    final sideColor =
        Color.lerp(palette.paperIvory, palette.corner.cardShadow, 0.25)!;
    final bottomColor = palette.paperIvory;

    final leftWing = Path()
      ..moveTo(pocketRect.left, pocketRect.top)
      ..lineTo(w * 0.54, pocketRect.center.dy + 3)
      ..lineTo(pocketRect.left, pocketRect.bottom)
      ..close();
    final rightWing = Path()
      ..moveTo(pocketRect.right, pocketRect.top)
      ..lineTo(w * 0.46, pocketRect.center.dy + 3)
      ..lineTo(pocketRect.right, pocketRect.bottom)
      ..close();
    final bottomFlap = Path()
      ..moveTo(pocketRect.left, pocketRect.bottom)
      ..lineTo(w * 0.5, pocketRect.center.dy - 2)
      ..lineTo(pocketRect.right, pocketRect.bottom)
      ..close();

    canvas.drawPath(leftWing, Paint()..color = sideColor);
    canvas.drawPath(rightWing, Paint()..color = sideColor);
    canvas.drawPath(
      bottomFlap.shift(const Offset(0, -1.5)),
      Paint()..color = palette.paperShadow.withValues(alpha: 0.18),
    );
    canvas.drawPath(bottomFlap, Paint()..color = bottomColor);
    canvas.restore();

    // 6. Closed/folding top triangular flap when p <= 0.45.
    if (flapLift <= 0.45) {
      final tipY = pocketTop + (1.0 - flapLift / 0.45) * (pocketRect.height * 0.54);
      final closedFlap = Path()
        ..moveTo(pocketRect.left + 1, pocketTop)
        ..lineTo(w * 0.5, tipY)
        ..lineTo(pocketRect.right - 1, pocketTop)
        ..close();
      canvas.drawPath(
        closedFlap.shift(const Offset(0, 2.2)),
        Paint()..color = palette.paperShadow.withValues(alpha: 0.32),
      );
      canvas.drawPath(
        closedFlap,
        Paint()
          ..color = Color.lerp(palette.paperIvory, palette.paperGold, 0.16)!,
      );
    }

    // 7. Golden paper octagram wax seal on the pocket clasp.
    final sealCenter = Offset(w * 0.5, pocketRect.center.dy + 3);
    _drawSealStar(
      canvas,
      sealCenter + const Offset(1.5, 2.0),
      7.2,
      Paint()..color = palette.paperShadow,
    );
    _drawSealStar(
      canvas,
      sealCenter,
      7.2,
      Paint()..color = palette.paperGold,
    );
  }

  static void _drawSealStar(
    Canvas canvas,
    Offset center,
    double radius,
    Paint paint,
  ) {
    final path = Path();
    for (var i = 0; i < 16; i++) {
      final angle = (math.pi / 8) * i - math.pi / 2;
      final r = i.isEven ? radius : radius * 0.65;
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
  bool shouldRepaint(covariant PaperEnvelopePainter oldDelegate) =>
      oldDelegate.openProgress != openProgress ||
      oldDelegate.palette != palette;
}

/// Paper-cut activity slip card with solid offset shadow and drawn category
/// medallion ([ActivityCategoryMedallion]).
class OffscreenPaperActivityCard extends StatelessWidget {
  const OffscreenPaperActivityCard({
    super.key,
    required this.activity,
    required this.band,
    this.tone = PaperTone.adaptive,
    this.headerBadge,
  });

  final Map<String, dynamic> activity;
  final String band;
  final PaperTone tone;
  final String? headerBadge;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final resolved = ResolvedPaperColors.resolve(c, tone);
    final materials =
        (activity['materials'] as List<dynamic>? ?? const []).cast<String>();
    final motif = motifForActivity(activity, band);
    final id = activity['id'] as String? ?? '';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: PaperCutCard(
        tone: tone,
        shadowOffset: const Offset(3, 4),
        grainSeed: id.hashCode & 0x7FFF,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (headerBadge != null) ...[
              Text(
                headerBadge!,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: resolved.ink.withValues(alpha: 0.95),
                ),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                ExcludeSemantics(
                  child: ActivityCategoryMedallion(motif: motif, size: 38),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    activity['title_ar'] as String? ?? '',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: resolved.ink,
                        ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: c.paperShadow.withValues(
                      alpha: tone == PaperTone.gold ? 0.14 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(Dt.rChip),
                  ),
                  child: Text(
                    '${activity['minutes'] ?? 0} ${l10n.missionMinutesShort}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: resolved.ink,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              activity['instruction_ar'] as String? ?? '',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    height: 1.7,
                    color: resolved.ink,
                  ),
            ),
            if (materials.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                '${l10n.offscreenMaterials}: ${materials.join('، ')}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: resolved.ink.withValues(alpha: 0.95),
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Drawn paper-cut category medallion for an off-screen home activity.
class ActivityCategoryMedallion extends StatelessWidget {
  const ActivityCategoryMedallion({
    super.key,
    required this.motif,
    this.size = 36,
  });

  final OffscreenMotif motif;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(size),
          painter: ActivityCategorySealPainter(
            motif: motif,
            palette: palette,
          ),
        ),
      ),
    );
  }
}

class ActivityCategorySealPainter extends CustomPainter {
  const ActivityCategorySealPainter({
    required this.motif,
    required this.palette,
  });

  final OffscreenMotif motif;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final center = size.center(Offset.zero);
    final r = size.shortestSide * 0.44;

    final badgeColor = switch (motif) {
      OffscreenMotif.book => palette.paperEmerald,
      OffscreenMotif.water => palette.corner.hillFar,
      OffscreenMotif.craft => palette.paperGold,
      OffscreenMotif.sprout => palette.corner.hillNear,
    };
    final iconColor = motif == OffscreenMotif.craft
        ? palette.corner.onGold
        : palette.paperIvory;

    // 1. Hard offset paper shadow.
    final badgeRect = RRect.fromRectAndRadius(
      Rect.fromCircle(center: center, radius: r),
      Radius.circular(r * 0.58),
    );
    canvas.drawRRect(
      badgeRect.shift(const Offset(2.2, 2.8)),
      Paint()..color = palette.paperShadow,
    );
    canvas.drawRRect(badgeRect, Paint()..color = badgeColor);
    canvas.drawRRect(
      badgeRect.deflate(2.2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = iconColor.withValues(alpha: 0.35),
    );

    final fg = Paint()
      ..style = PaintingStyle.fill
      ..color = iconColor;

    switch (motif) {
      case OffscreenMotif.book:
        final bw = r * 0.95;
        final bh = r * 0.68;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: center - Offset(bw * 0.26, 0),
              width: bw * 0.46,
              height: bh,
            ),
            const Radius.circular(2),
          ),
          fg,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: center + Offset(bw * 0.26, 0),
              width: bw * 0.46,
              height: bh,
            ),
            const Radius.circular(2),
          ),
          fg,
        );
      case OffscreenMotif.water:
        final drop = Path()
          ..moveTo(center.dx, center.dy - r * 0.52)
          ..quadraticBezierTo(
            center.dx + r * 0.46,
            center.dy + r * 0.08,
            center.dx,
            center.dy + r * 0.50,
          )
          ..quadraticBezierTo(
            center.dx - r * 0.46,
            center.dy + r * 0.08,
            center.dx,
            center.dy - r * 0.52,
          )
          ..close();
        canvas.drawPath(drop, fg);
      case OffscreenMotif.craft:
        // Three stacked Montessori paper blocks.
        final s = r * 0.44;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: center + Offset(-s * 0.55, s * 0.42),
              width: s,
              height: s * 0.85,
            ),
            const Radius.circular(2),
          ),
          fg,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: center + Offset(s * 0.55, s * 0.42),
              width: s,
              height: s * 0.85,
            ),
            const Radius.circular(2),
          ),
          fg,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: center - Offset(0, s * 0.44),
              width: s * 1.1,
              height: s * 0.85,
            ),
            const Radius.circular(2),
          ),
          fg,
        );
      case OffscreenMotif.sprout:
        final stem = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..color = iconColor;
        canvas.drawLine(
          center + Offset(0, r * 0.50),
          center - Offset(0, r * 0.25),
          stem,
        );
        final leftLeaf = Path()
          ..moveTo(center.dx, center.dy + r * 0.05)
          ..quadraticBezierTo(
            center.dx - r * 0.55,
            center.dy - r * 0.42,
            center.dx - r * 0.08,
            center.dy - r * 0.48,
          )
          ..close();
        final rightLeaf = Path()
          ..moveTo(center.dx, center.dy - r * 0.02)
          ..quadraticBezierTo(
            center.dx + r * 0.55,
            center.dy - r * 0.48,
            center.dx + r * 0.08,
            center.dy - r * 0.52,
          )
          ..close();
        canvas.drawPath(leftLeaf, fg);
        canvas.drawPath(rightLeaf, fg);
    }
  }

  @override
  bool shouldRepaint(covariant ActivityCategorySealPainter oldDelegate) =>
      oldDelegate.motif != motif || oldDelegate.palette != palette;
}
