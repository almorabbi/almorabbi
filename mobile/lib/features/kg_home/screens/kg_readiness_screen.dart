/// «جاهزية الصف الأول» (`GET …/kg-home/readiness`, §13.8).
///
/// The end-of-kindergarten outcomes, by strand, and where the child stands on
/// each — as the parent's own check-list marks add up, and nothing more. An
/// outcome nobody has rated says «لم يُقيَّم بعد» rather than guessing; counts
/// are counts of marked items, never a percentage of "school readiness".
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/ui/brand_glyph.dart';
import '../../../widgets/ui/loading_view.dart';
import '../../programs/widgets/program_widgets.dart';
import '../data/kg_home_models.dart';
import '../providers/kg_home_providers.dart';
import '../widgets/kg_home_widgets.dart';
import '../widgets/kg_paper_diorama.dart';

String kgOutcomeStateLabel(AppLocalizations l10n, KgOutcomeState state) =>
    switch (state) {
      KgOutcomeState.unrated => l10n.kgHomeStateUnrated,
      KgOutcomeState.inProgress => l10n.kgHomeStateInProgress,
      KgOutcomeState.mostly => l10n.kgHomeStateMostly,
      KgOutcomeState.mastered => l10n.kgHomeStateMastered,
      KgOutcomeState.otherLevel => l10n.kgHomeStateOtherLevel,
    };

class KgReadinessScreen extends ConsumerWidget {
  const KgReadinessScreen({super.key, required this.childId});
  final int childId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final readiness = ref.watch(kgHomeReadinessProvider(childId));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.kgHomeReadinessTitle)),
      body: readiness.when(
        loading: () => const LoadingView(count: 3),
        error: (e, _) => KgErrorView(
          error: e,
          onRetry: () => ref.invalidate(kgHomeReadinessProvider(childId)),
        ),
        data: (r) => RefreshIndicator(
          onRefresh: () => ref.refresh(kgHomeReadinessProvider(childId).future),
          child: _ReadinessBody(readiness: r),
        ),
      ),
    );
  }
}

class _ReadinessBody extends StatelessWidget {
  const _ReadinessBody({required this.readiness});
  final KgReadiness readiness;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final r = readiness;
    final summary = r.summary;
    final groups = r.byStrand;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        if (r.disclaimer != null) KgDisclaimer(r.disclaimer!),
        Padding(
          padding: const EdgeInsets.only(bottom: Dt.s12),
          child: Text(
            l10n.kgHomeReadinessIntro,
            style: TextStyle(color: c.textSecondary, fontSize: 13.5, height: 1.6),
          ),
        ),
        if (r.outcomes.isEmpty)
          KgPaperEmptyNote(
            glyph: BrandIcon.medal,
            text: l10n.kgHomeReadinessEmpty,
          )
        else ...[
          // How many outcomes sit in each state — counts, as marked.
          Padding(
            padding: const EdgeInsets.only(bottom: Dt.s12),
            child: Wrap(
              key: const ValueKey('kg_readiness_summary'),
              spacing: Dt.s8,
              runSpacing: 6,
              children: [
                for (final (state, count) in [
                  (KgOutcomeState.mastered, summary.mastered),
                  (KgOutcomeState.mostly, summary.mostly),
                  (KgOutcomeState.inProgress, summary.inProgress),
                  (KgOutcomeState.unrated, summary.unrated),
                  if (summary.otherLevel > 0)
                    (KgOutcomeState.otherLevel, summary.otherLevel),
                ])
                  KgPill(
                    l10n.kgHomeCountLabel(
                      kgOutcomeStateLabel(l10n, state),
                      count,
                    ),
                  ),
              ],
            ),
          ),
          for (final (strandId, outcomes) in groups)
            KgPaperCard(
              key: ValueKey('kg_readiness_strand_$strandId'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      KgStrandPaperBadge(
                        strand: KgStrand.fromWire(strandId),
                        size: 30,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            r.strandTitle(strandId) ??
                                kgStrandLabel(
                                  l10n,
                                  KgStrand.fromWire(strandId),
                                ),
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: c.ink,
                                ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Dt.s12),
                  for (var i = 0; i < outcomes.length; i++) ...[
                    if (i > 0) Divider(height: Dt.s24, color: c.track),
                    _OutcomeTile(outcome: outcomes[i]),
                  ],
                ],
              ),
            ),
          if (r.standards.isNotEmpty) _AboutStandards(sources: r.standards),
        ],
      ],
    );
  }
}

/// «عن المعايير»: the published standards behind the outcomes, folded away.
/// They are for the parent who asks where the outcomes came from — an
/// outcome's own tile carries what the child does, not a citation.
class _AboutStandards extends StatelessWidget {
  const _AboutStandards({required this.sources});
  final List<KgSource> sources;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final small = TextStyle(color: c.textSecondary, fontSize: 12.5, height: 1.55);
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const ValueKey('kg_readiness_standards'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: Dt.s12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        title: Text(
          l10n.kgHomeAboutStandards,
          style: TextStyle(color: c.ink, fontSize: 14, fontWeight: FontWeight.w800),
        ),
        children: [
          Text(l10n.kgHomeAboutStandardsBody, style: small),
          const SizedBox(height: 6),
          for (final s in sources) ContentText('• ${s.label}', style: small),
        ],
      ),
    );
  }
}

class _OutcomeTile extends StatelessWidget {
  const _OutcomeTile({required this.outcome});
  final KgOutcome outcome;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final o = outcome;
    final small = TextStyle(color: c.textSecondary, fontSize: 12.5, height: 1.55);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ContentText(o.text),
        const SizedBox(height: 6),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _StateChip(state: o.state),
        ),
        if (o.items.total > 0) ...[
          const SizedBox(height: 6),
          Text(
            l10n.kgHomeItemCounts(
              o.items.mastered,
              o.items.trying,
              o.items.notYet,
              o.items.unrated,
            ),
            style: small,
          ),
        ],
      ],
    );
  }
}

/// The outcome's state in words, with a mark beside it — never colour alone.
class _StateChip extends StatelessWidget {
  const _StateChip({required this.state});
  final KgOutcomeState state;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final icon = switch (state) {
      KgOutcomeState.unrated => Icons.radio_button_unchecked,
      KgOutcomeState.inProgress => Icons.timelapse,
      KgOutcomeState.mostly => Icons.check_circle_outline,
      KgOutcomeState.mastered => Icons.check_circle,
      KgOutcomeState.otherLevel => Icons.skip_next_outlined,
    };
    return KgPill(
      kgOutcomeStateLabel(l10n, state),
      icon: icon,
      strong: state != KgOutcomeState.unrated && state != KgOutcomeState.otherLevel,
    );
  }
}
