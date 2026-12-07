/// «سلّم الصيام» — one child's fasting ladder, with the safety guidance always
/// on screen (`GET /api/children/{id}/ramadan/fasting`).
///
/// Order is safety first: the urgent signs and what to do come before any
/// step, then when to stop, then who sees a doctor before starting. Above the
/// ladder steps sits «سُلّم الأهلة الورقي المتدرّج» ([FastingCrescentLadderBanner]),
/// depicting the ascending paper steps rising gently toward the full Badr moon
/// with zero pressure or shortfall language.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/analytics.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/chat_notifier.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_palette.dart';
import '../../../widgets/paper_engine/paper_surface.dart';
import '../../../widgets/ui/loading_view.dart';
import '../data/programs_models.dart';
import '../providers/programs_providers.dart';
import '../widgets/program_widgets.dart';
import '../widgets/ramadan_widgets.dart';

class FastingLadderScreen extends ConsumerWidget {
  const FastingLadderScreen({super.key, required this.childId});
  final int childId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final ladder = ref.watch(fastingLadderProvider(childId));
    return Scaffold(
      appBar: AppBar(
        title: Text(
          ladder.valueOrNull?.guidance?.title ?? l10n.ramadanFastingTitle,
        ),
      ),
      body: ladder.when(
        loading: () => const LoadingView(count: 3),
        error: (e, _) => ProgramErrorView(
          error: e,
          onRetry: () => ref.invalidate(fastingLadderProvider(childId)),
        ),
        data: (l) => _LadderBody(childId: childId, ladder: l),
      ),
    );
  }
}

class _LadderBody extends ConsumerStatefulWidget {
  const _LadderBody({required this.childId, required this.ladder});
  final int childId;
  final FastingLadder ladder;

  @override
  ConsumerState<_LadderBody> createState() => _LadderBodyState();
}

class _LadderBodyState extends ConsumerState<_LadderBody> {
  String? _busyStep;
  bool _busy = false;

  String get _name =>
      programChildProfile(ref, widget.childId)?.name ??
      AppLocalizations.of(context).childFallbackName;

  Future<void> _setStep(FastingStep step) async {
    final l10n = AppLocalizations.of(context);
    final container = programsContainerOf(context);
    setState(() => _busyStep = step.key);
    try {
      final json = await ref
          .read(tgClientProvider)
          .updateFasting(widget.childId, stepKey: step.key);
      _refresh(container);
      if (!mounted) return;
      final climbed = json['climbed'] == true;
      unawaited(
        Analytics.programAction('ramadan', climbed ? 'step_up' : 'step_set'),
      );
      showProgramSnack(
        context,
        climbed ? l10n.fastingClimbed : l10n.fastingStepSaved,
      );
    } catch (e) {
      if (mounted) showProgramSnack(context, programChangeError(l10n, e));
    } finally {
      if (mounted) setState(() => _busyStep = null);
    }
  }

  Future<void> _setPuberty(bool value) async {
    final l10n = AppLocalizations.of(context);
    final container = programsContainerOf(context);
    setState(() => _busy = true);
    try {
      await ref
          .read(tgClientProvider)
          .updateFasting(widget.childId, reachedPuberty: value);
      _refresh(container);
      if (!mounted) return;
      unawaited(
        Analytics.programAction(
          'ramadan',
          value ? 'puberty_on' : 'puberty_off',
        ),
      );
      showProgramSnack(context, l10n.programsSaved);
    } catch (e) {
      if (mounted) showProgramSnack(context, programChangeError(l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _refresh(ProviderContainer container) {
    container.invalidate(fastingLadderProvider(widget.childId));
    container.invalidate(ramadanTodayProvider(widget.childId));
    refreshProgramsSummary(container);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final ladder = widget.ladder;
    final g = ladder.guidance;
    final current = ladder.currentStep?.key;
    final currentIdx = current == null
        ? -1
        : ladder.steps.indexWhere((s) => s.key == current);
    final canSet =
        ladder.state != RamadanState.offSeason && ladder.season != null;

    return RefreshIndicator(
      onRefresh: () =>
          ref.refresh(fastingLadderProvider(widget.childId).future),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          // ── Safety first ──
          if (g != null && (g.urgentSigns.isNotEmpty || g.urgentAction != null))
            ProgramSection(
              key: const ValueKey('fasting_urgent'),
              tone: SectionTone.danger,
              title: l10n.fastingUrgentTitle,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ProgramBullets(g.urgentSigns),
                  if (g.urgentAction != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      l10n.fastingUrgentWhatToDo,
                      style: TextStyle(
                        color: c.dangerFg,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    ContentText(
                      g.urgentAction!,
                      style: TextStyle(
                        color: c.ink,
                        fontWeight: FontWeight.w700,
                        height: 1.6,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (g != null && (g.stopSigns.isNotEmpty || g.stopAction != null))
            ProgramSection(
              tone: SectionTone.warning,
              title: l10n.fastingStopTitle,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ProgramBullets(g.stopSigns),
                  if (g.stopAction != null) ...[
                    const SizedBox(height: 6),
                    ContentText(
                      g.stopAction!,
                      style: TextStyle(
                        color: c.ink,
                        fontWeight: FontWeight.w700,
                        height: 1.6,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          if (g != null && g.doctorFirst.isNotEmpty)
            ProgramSection(
              title: l10n.fastingDoctorFirst,
              child: ProgramBullets(g.doctorFirst),
            ),

          // ── The ladder + paper-cut crescent steps ──
          ProgramSection(
            title: l10n.fastingSteps(_name),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FastingCrescentLadderBanner(
                  stepsCount: ladder.steps.length,
                  currentStepIndex: currentIdx,
                ),
                const SizedBox(height: 12),
                if (ladder.summary != null) ...[
                  ContentText(ladder.summary!),
                  const SizedBox(height: 10),
                ],
                for (final step in ladder.steps)
                  _StepTile(
                    step: step,
                    current: step.key == current,
                    busy: _busyStep == step.key,
                    onSet: canSet &&
                            step.eligible &&
                            step.key != current &&
                            _busyStep == null
                        ? () => _setStep(step)
                        : null,
                  ),
                if (!canSet)
                  Text(
                    l10n.programsErrorNotInSeason,
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 12.5,
                      height: 1.5,
                    ),
                  ),
              ],
            ),
          ),
          if (ladder.canPractise)
            FastingSummaryCard(
              childId: widget.childId,
              childName: _name,
              inMonth: true,
              fasting: FastingSummary(
                ladderBand: ladder.ladderBand,
                fasts: ladder.fasts,
                reachedPuberty: ladder.reachedPuberty,
                currentStep: ladder.currentStep,
                practisedToday: ladder.practisedToday,
                practisedThisWeek: ladder.practisedThisWeek,
                restSuggested: ladder.restSuggested,
              ),
            ),

          if (g != null && g.principles.isNotEmpty)
            ProgramSection(
              title: l10n.fastingPrinciples,
              child: ProgramBullets(g.principles),
            ),
          if (g != null && g.tips.isNotEmpty)
            ProgramSection(
              title: l10n.fastingTips,
              child: ProgramBullets(g.tips),
            ),
          if (g != null && g.evidence.isNotEmpty)
            ProgramSection(
              title: l10n.programsEvidenceTitle,
              child: EvidenceCards(g.evidence),
            ),

          // ── Puberty: quiet, at the bottom ──
          if (canSet)
            ProgramSection(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile.adaptive(
                    key: const ValueKey('fasting_puberty'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(l10n.fastingPuberty(_name)),
                    value: ladder.reachedPuberty,
                    onChanged: _busy ? null : _setPuberty,
                  ),
                  Text(
                    l10n.fastingPubertyHint,
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 12.5,
                      height: 1.55,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _StepTile extends StatelessWidget {
  const _StepTile({
    required this.step,
    required this.current,
    required this.busy,
    this.onSet,
  });
  final FastingStep step;
  final bool current;
  final bool busy;
  final VoidCallback? onSet;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    return Container(
      key: ValueKey('fasting_step_${step.key}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: current ? c.primary.withValues(alpha: .10) : c.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: current ? c.primary : c.track),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ContentText(
                  step.label,
                  style: TextStyle(
                    color: c.ink,
                    fontWeight: FontWeight.w800,
                    height: 1.4,
                  ),
                ),
              ),
              if (current) CountBadge(l10n.fastingCurrent),
            ],
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              if (step.approxHours != null)
                CountBadge(l10n.fastingHours(step.approxHours!)),
              if (step.maxDaysPerWeek != null)
                CountBadge(l10n.fastingMaxDays(step.maxDaysPerWeek!)),
              if (step.minAgeYears != null && step.minAgeYears! > 0)
                CountBadge(l10n.fastingFromAge(step.minAgeYears!)),
            ],
          ),
          if (step.text != null) ...[
            const SizedBox(height: 8),
            ContentText(step.text!),
          ],
          if (step.advanceWhen != null) ...[
            const SizedBox(height: 6),
            Text(
              l10n.fastingAdvanceWhen,
              style: TextStyle(
                color: c.textSecondary,
                fontWeight: FontWeight.w700,
                fontSize: 12.5,
              ),
            ),
            ContentText(
              step.advanceWhen!,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 13,
                height: 1.5,
              ),
            ),
          ],
          if (!step.eligible) ...[
            const SizedBox(height: 6),
            Text(
              l10n.fastingNotYetForAge,
              style: TextStyle(color: c.textSecondary, fontSize: 12.5),
            ),
          ] else if ((!current && onSet != null) || busy) ...[
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonal(
                onPressed: busy ? null : onSet,
                child: Text(l10n.fastingSetStep),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// «سُلّم الأهلة الورقي المتدرّج» — ascending paper-cut terraces where each step
/// grows from a thin hilal crescent up to the radiant full Badr moon.
class FastingCrescentLadderBanner extends StatelessWidget {
  const FastingCrescentLadderBanner({
    super.key,
    required this.stepsCount,
    required this.currentStepIndex,
  });

  final int stepsCount;
  final int currentStepIndex;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final rtl = Directionality.of(context) == TextDirection.rtl;

    return PaperCutCard(
      key: const ValueKey('fasting_crescent_ladder'),
      tone: PaperTone.emerald,
      shadowOffset: const Offset(3, 4),
      padding: const EdgeInsets.all(10),
      child: SizedBox(
        width: double.infinity,
        height: 112,
        child: ExcludeSemantics(
          child: RepaintBoundary(
            child: CustomPaint(
              key: const ValueKey('fasting_crescent_ladder_paint'),
              painter: FastingCrescentLadderPainter(
                stepsCount: math.max(3, stepsCount),
                currentStepIndex: currentStepIndex,
                rtl: rtl,
                palette: c,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FastingCrescentLadderPainter extends CustomPainter {
  const FastingCrescentLadderPainter({
    required this.stepsCount,
    required this.currentStepIndex,
    required this.rtl,
    required this.palette,
  });

  final int stepsCount;
  final int currentStepIndex;
  final bool rtl;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final w = size.width;
    final h = size.height;
    final n = stepsCount.clamp(3, 6);

    final skyRect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(14),
    );
    canvas.drawRRect(
      skyRect,
      Paint()
        ..color = Color.lerp(palette.paperEmerald, palette.paperShadow, 0.48)!,
    );

    canvas.save();
    canvas.clipRRect(skyRect);

    // 3 subtle eight-point paper stars in the upper sky.
    final starPaint = Paint()..color = palette.paperGold.withValues(alpha: 0.85);
    for (final (sx, sy, r) in [
      (0.16, 0.22, 4.4),
      (0.48, 0.16, 3.8),
      (0.84, 0.20, 4.8),
    ]) {
      _drawStar(canvas, Offset(w * sx, h * sy), r, starPaint);
    }

    final padX = w * 0.08;
    final colW = (w - padX * 2) / n;
    final baseBottom = h - 8.0;

    for (var i = 0; i < n; i++) {
      final slot = rtl ? (n - 1 - i) : i;
      final stepFrac = (i + 1) / n;
      final stepHeight = (h * 0.20) + stepFrac * (h * 0.36);
      final left = padX + slot * colW + 3.0;
      final width = math.max(12.0, colW - 6.0);
      final top = baseBottom - stepHeight;

      final isCurrent = i == currentStepIndex;
      final isClimbed = currentStepIndex >= 0 && i <= currentStepIndex;

      final stepRRect = RRect.fromRectAndCorners(
        Rect.fromLTWH(left, top, width, stepHeight),
        topLeft: const Radius.circular(8),
        topRight: const Radius.circular(8),
        bottomLeft: const Radius.circular(3),
        bottomRight: const Radius.circular(3),
      );

      // Solid offset paper shadow.
      canvas.drawRRect(
        stepRRect.shift(const Offset(2.5, 3.2)),
        Paint()..color = palette.paperShadow,
      );

      final stepColor = isCurrent
          ? palette.paperGold
          : (isClimbed
              ? palette.paperIvory
              : Color.lerp(palette.corner.hillFar, palette.paperIvory, 0.18)!);
      canvas.drawRRect(stepRRect, Paint()..color = stepColor);

      // Progressive lunar phase floating above each terrace:
      // i = 0 -> thin hilal crescent ... i = n - 1 -> full radiant Badr disc.
      final moonCenter = Offset(left + width * 0.5, top - 13.5);
      final moonR = math.min(9.5, width * 0.26);
      final phase = n == 1 ? 1.0 : i / (n - 1);
      _drawStepMoon(
        canvas,
        moonCenter,
        moonR,
        phase: phase,
        highlighted: isCurrent || i == n - 1,
      );
    }

    canvas.restore();
  }

  void _drawStepMoon(
    Canvas canvas,
    Offset center,
    double r, {
    required double phase,
    required bool highlighted,
  }) {
    canvas.drawCircle(
      center + const Offset(1.8, 2.2),
      r,
      Paint()..color = palette.paperShadow,
    );

    final litColor = highlighted ? palette.paperGold : palette.paperIvory;
    if (phase >= 0.92) {
      // Full Badr at the summit.
      canvas.drawCircle(center, r, Paint()..color = litColor);
      return;
    }

    // Dark moon disc + crescent cutout.
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..color = Color.lerp(palette.paperEmerald, palette.paperShadow, 0.30)!,
    );
    final shift = r * (0.38 + phase * 0.95);
    final crescent = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: center, radius: r)),
      Path()
        ..addOval(
          Rect.fromCircle(
            center: center + Offset(-shift, -r * 0.10),
            radius: r * 0.92,
          ),
        ),
    );
    canvas.drawPath(crescent, Paint()..color = litColor);
  }

  static void _drawStar(Canvas canvas, Offset center, double r, Paint paint) {
    final path = Path();
    for (var i = 0; i < 16; i++) {
      final a = (math.pi / 8) * i - math.pi / 2;
      final rad = i.isEven ? r : r * 0.45;
      final pt = center + Offset(math.cos(a) * rad, math.sin(a) * rad);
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
  bool shouldRepaint(covariant FastingCrescentLadderPainter oldDelegate) =>
      oldDelegate.stepsCount != stepsCount ||
      oldDelegate.currentStepIndex != currentStepIndex ||
      oldDelegate.rtl != rtl ||
      oldDelegate.palette != palette;
}
