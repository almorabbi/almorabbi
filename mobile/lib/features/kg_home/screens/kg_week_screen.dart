/// «روضة البيت» — one week (`GET …/kg-home/weeks/{week_id}`, §13.4).
///
/// Upgraded with «ورق مقصوص» tactile flash cards for the week's words,
/// interactive [KgSandTrayStudio] preview for letter/pre-stroke weeks,
/// [KgTactileMathStudio] preview when `week.mathFocus` is present, and
/// paper-lantern day rows.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/ui/brand_glyph.dart';
import '../../../widgets/ui/directional_chevron.dart';
import '../../../widgets/ui/loading_view.dart';
import '../../../widgets/ui/paper_lantern.dart';
import '../../programs/widgets/program_widgets.dart';
import '../data/kg_home_models.dart';
import '../providers/kg_home_providers.dart';
import '../widgets/kg_home_widgets.dart';
import '../widgets/kg_paper_diorama.dart';
import '../widgets/kg_sand_tray_studio.dart';
import '../widgets/kg_tactile_math_studio.dart';

class KgWeekScreen extends ConsumerWidget {
  const KgWeekScreen({super.key, required this.childId, required this.weekId});
  final int childId;
  final String weekId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final key = (childId, weekId);
    final view = ref.watch(kgHomeWeekProvider(key));
    final number = view.valueOrNull?.week.week;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          number == null ? l10n.kgHomeTitle : l10n.kgHomeWeekN(number),
        ),
      ),
      body: view.when(
        loading: () => const LoadingView(count: 3),
        error: (e, _) => KgErrorView(
          error: e,
          onRetry: () => ref.invalidate(kgHomeWeekProvider(key)),
        ),
        data: (v) => RefreshIndicator(
          onRefresh: () => ref.refresh(kgHomeWeekProvider(key).future),
          child: _WeekBody(childId: childId, weekId: weekId, view: v),
        ),
      ),
    );
  }
}

class _WeekBody extends ConsumerWidget {
  const _WeekBody({
    required this.childId,
    required this.weekId,
    required this.view,
  });

  final int childId;
  final String weekId;
  final KgWeekView view;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final week = view.week;
    final sheets = kgWorksheetsUri(ref, view.worksheetsUrl);
    final marked = week.assessment
        .where((item) => view.marks.containsKey(item.id))
        .length;
    final showSandTray = KgSandTrayStudio.supports(
      stage: week.words.stage,
      letter: week.words.letter,
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        Wrap(
          spacing: Dt.s8,
          runSpacing: 6,
          children: [
            if (week.level != null)
              KgPill(l10n.kgHomeLevelN(week.level!), strong: true),
            if (week.unit != null) KgPill(l10n.kgHomeUnitN(week.unit!)),
            if (week.isReview) KgPill(l10n.kgHomeReviewWeek),
          ],
        ),
        if (week.title != null)
          Padding(
            padding: const EdgeInsets.only(top: Dt.s8, bottom: Dt.s12),
            child: Semantics(
              header: true,
              child: ContentText(
                week.title!,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: c.ink,
                  height: 1.45,
                ),
              ),
            ),
          )
        else
          const SizedBox(height: Dt.s12),
        if (week.parentNote != null)
          KgPaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    l10n.kgHomeParentNote,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: c.ink,
                    ),
                  ),
                ),
                const SizedBox(height: Dt.s8),
                ContentText(week.parentNote!),
              ],
            ),
          ),
        if (week.prep.isNotEmpty)
          KgPaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    l10n.kgHomePrep,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: c.ink,
                    ),
                  ),
                ),
                const SizedBox(height: Dt.s8),
                ProgramBullets(week.prep),
              ],
            ),
          ),
        if (!week.words.isEmpty) _WeekWords(words: week.words),
        if (showSandTray)
          Padding(
            padding: const EdgeInsets.only(bottom: Dt.s12),
            child: KgSandTrayStudio(
              letter: week.words.letter,
              stage: week.words.stage,
              compact: true,
            ),
          ),
        if (week.mathFocus != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Dt.s12),
            child: KgTactileMathStudio(
              mathFocus: week.mathFocus,
              weekTitle: week.title,
              compact: true,
            ),
          ),
        if (week.days.isNotEmpty)
          KgPaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    l10n.kgHomeDaysTitle,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: c.ink,
                    ),
                  ),
                ),
                const SizedBox(height: Dt.s8),
                for (final day in week.days)
                  _DayRow(
                    key: ValueKey('kg_day_row_${day.day}'),
                    day: view.asDone(day),
                    done: view.daysDone.contains(day.day),
                    onTap: () => Navigator.of(
                      context,
                    ).push(AppRoutes.kgDay(childId, weekId, day.day)),
                  ),
              ],
            ),
          ),
        if (sheets != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Dt.s12),
            child: OutlinedButton.icon(
              key: const ValueKey('kg_worksheets'),
              onPressed: () => openKgWorksheets(context, ref, sheets),
              icon: const Icon(Icons.print_outlined, size: 18),
              label: Text(l10n.kgHomeWorksheets),
            ),
          ),
        KgPaperCard(
          child: ProgramLinkRow(
            key: const ValueKey('kg_checklist'),
            glyph: BrandIcon.openBook,
            label: l10n.kgHomeChecklist,
            subtitle: week.assessment.isEmpty
                ? null
                : l10n.kgHomeChecklistProgress(marked, week.assessment.length),
            onTap: () => Navigator.of(
              context,
            ).push(AppRoutes.kgAssessment(childId, weekId)),
          ),
        ),
      ],
    );
  }
}

/// «كلمات الأسبوع» (`focus.arabic`, §13.4): tactile cut-paper flash cards with
/// solid offset shadows, preserving exact vowelled Arabic text and RTL layout.
class _WeekWords extends StatelessWidget {
  const _WeekWords({required this.words});
  final KgWeekWords words;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final english = Localizations.localeOf(context).languageCode != 'ar';
    final text = words.text;

    TextStyle reading(
      double size, [
      FontWeight weight = FontWeight.w600,
      Color? inkOverride,
    ]) => TextStyle(
      color: inkOverride ?? c.ink,
      fontSize: size,
      fontWeight: weight,
      height: 1.9,
    );

    Widget line(String s, TextStyle style) => Text(
      s,
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.start,
      style: style,
    );

    return KgPaperCard(
      key: const ValueKey('kg_week_words'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const KgStrandPaperBadge(strand: KgStrand.arabic, size: 28),
              const SizedBox(width: 8),
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    l10n.kgHomeWeekWords,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: c.ink,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Dt.s12),
          if (words.words.isNotEmpty)
            Directionality(
              textDirection: TextDirection.rtl,
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final word in words.words)
                    KgPaperCard(
                      fill: c.isDark ? c.surfaceAlt : c.paperIvory,
                      borderColor: c.primary.withValues(alpha: .35),
                      radius: 14,
                      shadowOffset: const Offset(2.5, 3.5),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 4,
                      ),
                      margin: EdgeInsets.zero,
                      child: line(
                        word,
                        reading(
                          22,
                          FontWeight.w800,
                          c.isDark ? c.ink : kPaperInk,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (words.sentences.isNotEmpty) ...[
            KgLabel(l10n.kgHomeWeekSentences),
            for (final s in words.sentences) line(s, reading(20)),
          ],
          if (text != null) ...[
            KgLabel(l10n.kgHomeWeekText),
            Container(
              key: const ValueKey('kg_week_text'),
              padding: const EdgeInsets.all(Dt.s12),
              decoration: BoxDecoration(
                color: c.surfaceAlt,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: c.primary.withValues(alpha: .24)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (text.title != null)
                    Semantics(
                      header: true,
                      child: line(text.title!, reading(21, FontWeight.w800)),
                    ),
                  for (final s in text.sentences) line(s, reading(20)),
                ],
              ),
            ),
            if (text.questions.isNotEmpty) ...[
              KgLabel(l10n.kgHomeWeekTextQuestions),
              ProgramBullets(text.questions),
            ],
          ],
          if (english) ...[
            const SizedBox(height: Dt.s8),
            Text(
              l10n.kgHomeArabicAsIs,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 11.5,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One of the five days: its number, its minutes, a live paper lantern, and
/// whether the parent marked it. A day not marked is just a day — never "missed".
class _DayRow extends StatelessWidget {
  const _DayRow({
    super.key,
    required this.day,
    required this.done,
    required this.onTap,
  });

  final KgDay day;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final minutes = day.minutes ?? 0;
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Dt.minTouch),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  children: [
                    PaperLantern(lit: done, height: 24),
                    const SizedBox(width: 8),
                    Icon(
                      done ? Icons.check_circle : Icons.circle_outlined,
                      size: 20,
                      color: done ? c.success : c.track,
                      semanticLabel: done ? l10n.kgHomeDayDoneLabel : null,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.kgHomeDayN(day.day),
                            style: TextStyle(
                              color: c.ink,
                              fontWeight: FontWeight.w700,
                              fontSize: 14.5,
                              height: 1.4,
                            ),
                          ),
                          if (minutes > 0)
                            Text(
                              l10n.kgHomeMinutes(minutes),
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 12.5,
                                height: 1.45,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    const DirectionalChevron(),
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
