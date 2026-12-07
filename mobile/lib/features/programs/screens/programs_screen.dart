/// «برامج الأسرة» — every family program, per child (`GET /api/programs`).
///
/// One family-wide Ramadan card (the calendar is the family's), then one card
/// per child: their part in Ramadan, their Prayer Journey, their milestones.
/// Every program entry is illustrated with a miniature «ورق مقصوص» diorama
/// vignette ([ProgramsPaperVignette]) rather than Unicode system emojis.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/analytics.dart';
import '../../../core/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_palette.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/paper_engine/paper_surface.dart';
import '../../../widgets/ui/loading_view.dart';
import '../../program/providers/progress_providers.dart';
import '../data/programs_models.dart';
import '../providers/programs_providers.dart';
import '../widgets/program_widgets.dart';
import '../widgets/programs_text.dart';

class ProgramsScreen extends ConsumerWidget {
  const ProgramsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final overview = ref.watch(programsOverviewProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.programsTitle)),
      body: overview.when(
        loading: () => const LoadingView(count: 3),
        error: (e, _) => ProgramErrorView(
          error: e,
          onRetry: () => ref.invalidate(programsOverviewProvider),
        ),
        data: (o) => o == null
            ? _PaperProgramEmptyNotice(
                vignette: ProgramVignetteKind.ramadanLanterns,
                text: l10n.programsUnavailable,
              )
            : RefreshIndicator(
                onRefresh: () => ref.refresh(programsOverviewProvider.future),
                child: _ProgramsList(overview: o),
              ),
      ),
    );
  }
}

class _ProgramsList extends ConsumerWidget {
  const _ProgramsList({required this.overview});
  final ProgramsOverview overview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final activeId = ref.watch(activeChildIdProvider);
    final children = [...overview.children]
      ..sort(
        (a, b) =>
            (a.childId == activeId ? 0 : 1) - (b.childId == activeId ? 0 : 1),
      );
    final ramadanChild = children.isEmpty ? null : children.first.childId;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        _ProgramsTheaterHeader(intro: l10n.programsIntro),
        const SizedBox(height: 16),
        if (overview.ramadan.isActive && ramadanChild != null)
          _RamadanFamilyCard(ramadan: overview.ramadan, childId: ramadanChild),
        if (children.isEmpty)
          _PaperProgramEmptyNotice(
            vignette: ProgramVignetteKind.childCrest,
            text: l10n.programsNoChildren,
            action: l10n.addChild,
            onAction: () => Navigator.of(context).push(AppRoutes.addChild()),
          ),
        for (final child in children)
          _ChildProgramsCard(child: child, ramadan: overview.ramadan),
      ],
    );
  }
}

/// Warm paper-cut showcase banner introducing the 4 family program worlds
/// (Ramadan lanterns, Prayer mihrab, Fasting crescent ladder, Growth milestones)
/// without a single Unicode emoji.
class _ProgramsTheaterHeader extends StatelessWidget {
  const _ProgramsTheaterHeader({required this.intro});

  final String intro;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final resolved = ResolvedPaperColors.resolve(c, PaperTone.adaptive);
    return PaperCutCard(
      key: const ValueKey('programs_paper_theater_header'),
      tone: PaperTone.adaptive,
      shadowOffset: const Offset(3, 4),
      padding: const EdgeInsets.all(Dt.s16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.start,
            children: const [
              ProgramsPaperVignette(
                kind: ProgramVignetteKind.ramadanLanterns,
                size: 42,
              ),
              ProgramsPaperVignette(
                kind: ProgramVignetteKind.prayerMihrab,
                size: 42,
              ),
              ProgramsPaperVignette(
                kind: ProgramVignetteKind.fastingLadder,
                size: 42,
              ),
              ProgramsPaperVignette(
                kind: ProgramVignetteKind.growthMilestones,
                size: 42,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            intro,
            style: TextStyle(
              color: resolved.ink.withValues(alpha: 0.88),
              fontSize: 14,
              height: 1.6,
            ),
          ),
        ],
      ),
    );
  }
}

/// Emoji-free empty/unavailable card rendered in «ورق مقصوص» style.
class _PaperProgramEmptyNotice extends StatelessWidget {
  const _PaperProgramEmptyNotice({
    required this.vignette,
    required this.text,
    this.action,
    this.onAction,
  });

  final ProgramVignetteKind vignette;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final resolved = ResolvedPaperColors.resolve(c, PaperTone.adaptive);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(Dt.s24),
        child: PaperCutCard(
          tone: PaperTone.adaptive,
          shadowOffset: const Offset(4, 5),
          padding: const EdgeInsets.all(Dt.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ProgramsPaperVignette(kind: vignette, size: 56),
              const SizedBox(height: Dt.s16),
              Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: resolved.ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  height: 1.55,
                ),
              ),
              if (action != null && onAction != null) ...[
                const SizedBox(height: Dt.s16),
                FilledButton(
                  onPressed: onAction,
                  child: Text(action!),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The family's calendar: one card, whoever's part you open.
class _RamadanFamilyCard extends StatelessWidget {
  const _RamadanFamilyCard({required this.ramadan, required this.childId});
  final RamadanOverview ramadan;
  final int childId;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final line = ramadanStatusLine(context, ramadan);
    final season = ramadan.season;
    return ProgramSection(
      title: l10n.programsRamadanTitle,
      tone: SectionTone.highlight,
      trailing: const ProgramsPaperVignette(
        kind: ProgramVignetteKind.ramadanLanterns,
        size: 38,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (line != null)
            ContentText(
              line,
              style: TextStyle(
                color: context.colors.ink,
                fontWeight: FontWeight.w700,
                height: 1.5,
              ),
            ),
          if (ramadan.state == RamadanState.upcoming && season != null) ...[
            const SizedBox(height: 4),
            Text(
              season.isEstimate
                  ? l10n.ramadanStartsOnEstimate(
                      programDate(context, season.startsOn),
                    )
                  : l10n.ramadanStartsOn(programDate(context, season.startsOn)),
              style: TextStyle(
                color: context.colors.textSecondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonal(
                onPressed: () {
                  unawaited(Analytics.programAction('ramadan', 'open'));
                  Navigator.of(context).push(AppRoutes.ramadan(childId));
                },
                child: Text(l10n.programsOpenRamadan),
              ),
              if (ramadan.recapAvailable)
                OutlinedButton(
                  onPressed: () {
                    unawaited(Analytics.programAction('ramadan', 'recap'));
                    Navigator.of(context).push(AppRoutes.ramadanRecap());
                  },
                  child: Text(l10n.ramadanRecapOpen),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChildProgramsCard extends ConsumerWidget {
  const _ChildProgramsCard({required this.child, required this.ramadan});
  final ChildPrograms child;
  final RamadanOverview ramadan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final profile = programChildProfile(ref, child.childId);
    final name = profile?.name ?? l10n.childFallbackName;
    final prayer = child.prayer;
    final showPrayer = prayer.eligibleTrack != null || prayer.enrolled;

    return ProgramSection(
      title: name,
      trailing: const ProgramsPaperVignette(
        kind: ProgramVignetteKind.childCrest,
        size: 34,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (ramadan.isActive)
            _VignetteProgramRow(
              vignette: ProgramVignetteKind.fastingLadder,
              label: l10n.programsRamadanRole(name),
              subtitle: ramadanStatusLine(context, ramadan),
              onTap: () {
                unawaited(Analytics.programAction('ramadan', 'open'));
                Navigator.of(context).push(AppRoutes.ramadan(child.childId));
              },
            ),
          if (showPrayer)
            _VignetteProgramRow(
              vignette: ProgramVignetteKind.prayerMihrab,
              label: l10n.programsPrayerTitle,
              subtitle: prayerStatusLine(l10n, prayer),
              badge: prayer.pendingConfirmations > 0
                  ? '${prayer.pendingConfirmations}'
                  : null,
              onTap: () {
                unawaited(Analytics.programAction('prayer', 'open'));
                Navigator.of(context).push(
                  AppRoutes.prayerJourney(child.childId),
                );
              },
            ),
          if (child.milestonesServed)
            _VignetteProgramRow(
              vignette: ProgramVignetteKind.growthMilestones,
              label: l10n.programsMilestonesTitle,
              subtitle: child.milestonesDue > 0
                  ? l10n.programsMilestonesDue(child.milestonesDue)
                  : (child.needsBirthMonth
                      ? l10n.programsMilestonesAddBirthMonth(name)
                      : l10n.programsMilestonesBrowse),
              badge: child.milestonesDue > 0 ? '${child.milestonesDue}' : null,
              onTap: () {
                unawaited(Analytics.programAction('milestones', 'open'));
                Navigator.of(context).push(AppRoutes.milestones(child.childId));
              },
            ),
          if (!showPrayer && !ramadan.isActive)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                l10n.programsRamadanOffSeason,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 12.5,
                  height: 1.5,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _VignetteProgramRow extends StatelessWidget {
  const _VignetteProgramRow({
    required this.vignette,
    required this.label,
    required this.onTap,
    this.subtitle,
    this.badge,
  });

  final ProgramVignetteKind vignette;
  final String label;
  final String? subtitle;
  final String? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: onTap,
          child: ProgramsPaperVignette(kind: vignette, size: 38),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: ProgramLinkRow(
            label: label,
            subtitle: subtitle,
            badge: badge,
            onTap: onTap,
          ),
        ),
      ],
    );
  }
}

/// Miniature «ورق مقصوص» scene types for the Family Programs theater.
enum ProgramVignetteKind {
  /// Ramadan lanterns & glowing crescent.
  ramadanLanterns,

  /// Pointed prayer mihrab & sky sun/crescent.
  prayerMihrab,

  /// Ascending crescent steps of the fasting ladder.
  fastingLadder,

  /// Paper sprout & arched milestone gate.
  growthMilestones,

  /// Child's octagonal paper star crest.
  childCrest,
}

/// Miniature paper-cut illustration tile (`CustomPainter` behind
/// [RepaintBoundary]) replacing Unicode emojis on [ProgramsScreen].
class ProgramsPaperVignette extends StatelessWidget {
  const ProgramsPaperVignette({
    super.key,
    required this.kind,
    this.size = 40,
  });

  final ProgramVignetteKind kind;
  final double size;

  @override
  Widget build(BuildContext context) {
    final palette = context.colors;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          key: ValueKey('program_vignette_${kind.name}'),
          size: Size.square(size),
          painter: ProgramsVignettePainter(
            kind: kind,
            palette: palette,
          ),
        ),
      ),
    );
  }
}

class ProgramsVignettePainter extends CustomPainter {
  const ProgramsVignettePainter({
    required this.kind,
    required this.palette,
  });

  final ProgramVignetteKind kind;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final tile = RRect.fromRectAndRadius(
      rect.deflate(2.0),
      Radius.circular(size.shortestSide * 0.28),
    );

    // 1. Hard paper offset shadow (`(+2.5, +3.2)`).
    canvas.drawRRect(
      tile.shift(const Offset(2.5, 3.2)),
      Paint()..color = palette.paperShadow,
    );

    final bg = switch (kind) {
      ProgramVignetteKind.ramadanLanterns => palette.paperEmerald,
      ProgramVignetteKind.prayerMihrab => palette.corner.hillNear,
      ProgramVignetteKind.fastingLadder =>
        Color.lerp(palette.paperEmerald, palette.paperShadow, 0.35)!,
      ProgramVignetteKind.growthMilestones => palette.corner.hillFar,
      ProgramVignetteKind.childCrest => palette.paperGold,
    };
    canvas.drawRRect(tile, Paint()..color = bg);

    final w = size.width;
    final h = size.height;
    final center = Offset(w / 2, h / 2);

    switch (kind) {
      case ProgramVignetteKind.ramadanLanterns:
        // Hanging fanous lantern + golden flame + tiny crescent.
        canvas.drawLine(
          Offset(w * 0.44, tile.top + 1),
          Offset(w * 0.44, h * 0.30),
          Paint()
            ..strokeWidth = 1.3
            ..color = palette.paperIvory,
        );
        final body = RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(w * 0.44, h * 0.54),
            width: w * 0.30,
            height: h * 0.38,
          ),
          const Radius.circular(4),
        );
        canvas.drawRRect(
          body.shift(const Offset(1.5, 2.0)),
          Paint()..color = palette.paperShadow,
        );
        canvas.drawRRect(body, Paint()..color = palette.paperIvory);
        canvas.drawCircle(
          Offset(w * 0.44, h * 0.54),
          w * 0.08,
          Paint()..color = palette.paperGold,
        );
        // Small golden crescent top-right.
        canvas.drawCircle(
          Offset(w * 0.73, h * 0.31),
          w * 0.10,
          Paint()..color = palette.paperGold,
        );
      case ProgramVignetteKind.prayerMihrab:
        final aw = w * 0.48;
        final ah = h * 0.56;
        final arch = Path()
          ..moveTo(center.dx - aw / 2, center.dy + ah * 0.48)
          ..lineTo(center.dx - aw / 2, center.dy - ah * 0.05)
          ..quadraticBezierTo(
            center.dx - aw * 0.42,
            center.dy - ah * 0.48,
            center.dx,
            center.dy - ah * 0.56,
          )
          ..quadraticBezierTo(
            center.dx + aw * 0.42,
            center.dy - ah * 0.48,
            center.dx + aw / 2,
            center.dy - ah * 0.05,
          )
          ..lineTo(center.dx + aw / 2, center.dy + ah * 0.48)
          ..close();
        canvas.drawPath(
          arch.shift(const Offset(1.6, 2.2)),
          Paint()..color = palette.paperShadow,
        );
        canvas.drawPath(arch, Paint()..color = palette.paperIvory);
        canvas.drawCircle(
          Offset(center.dx, center.dy - ah * 0.08),
          w * 0.09,
          Paint()..color = palette.paperGold,
        );
      case ProgramVignetteKind.fastingLadder:
        // Three ascending paper steps topped with a golden full moon.
        for (var i = 0; i < 3; i++) {
          final stepRect = RRect.fromRectAndRadius(
            Rect.fromLTWH(
              w * (0.20 + i * 0.18),
              h * (0.64 - i * 0.13),
              w * 0.24,
              h * 0.12,
            ),
            const Radius.circular(2.5),
          );
          canvas.drawRRect(
            stepRect.shift(const Offset(1.4, 1.8)),
            Paint()..color = palette.paperShadow,
          );
          canvas.drawRRect(stepRect, Paint()..color = palette.paperIvory);
        }
        canvas.drawCircle(
          Offset(w * 0.72, h * 0.26),
          w * 0.11,
          Paint()..color = palette.paperGold,
        );
      case ProgramVignetteKind.growthMilestones:
        // Sprout rising from a warm paper hill.
        final stem = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.round
          ..color = palette.paperIvory;
        canvas.drawLine(
          Offset(center.dx, h * 0.74),
          Offset(center.dx, h * 0.36),
          stem,
        );
        final leafL = Path()
          ..moveTo(center.dx, h * 0.56)
          ..quadraticBezierTo(w * 0.26, h * 0.38, center.dx - 2, h * 0.34)
          ..close();
        final leafR = Path()
          ..moveTo(center.dx, h * 0.50)
          ..quadraticBezierTo(w * 0.74, h * 0.34, center.dx + 2, h * 0.30)
          ..close();
        canvas.drawPath(leafL, Paint()..color = palette.paperIvory);
        canvas.drawPath(leafR, Paint()..color = palette.paperGold);
      case ProgramVignetteKind.childCrest:
        final starPath = Path();
        final rOuter = w * 0.28;
        for (var i = 0; i < 16; i++) {
          final a = (math.pi / 8) * i - math.pi / 2;
          final r = i.isEven ? rOuter : rOuter * 0.54;
          final pt = center + Offset(math.cos(a) * r, math.sin(a) * r);
          if (i == 0) {
            starPath.moveTo(pt.dx, pt.dy);
          } else {
            starPath.lineTo(pt.dx, pt.dy);
          }
        }
        starPath.close();
        canvas.drawPath(starPath, Paint()..color = palette.paperEmerald);
    }

    canvas.drawRRect(
      tile.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = palette.paperIvory.withValues(alpha: 0.28),
    );
  }

  @override
  bool shouldRepaint(covariant ProgramsVignettePainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.palette != palette;
}
