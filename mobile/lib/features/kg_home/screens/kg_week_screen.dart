/// «روضة البيت» — one week (`GET …/kg-home/weeks/{week_id}`, §13.4).
///
/// What the parent reads on the weekend before: a note, what to prepare from
/// the house, the week's words, the five days, the sheets to print and the
/// week's check-list.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/ui/directional_chevron.dart';
import '../../../widgets/ui/loading_view.dart';
import '../../programs/widgets/program_widgets.dart';
import '../data/kg_home_models.dart';
import '../providers/kg_home_providers.dart';
import '../widgets/kg_home_widgets.dart';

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
          ProgramSection(
            title: l10n.kgHomeParentNote,
            child: ContentText(week.parentNote!),
          ),
        if (week.prep.isNotEmpty)
          ProgramSection(
            title: l10n.kgHomePrep,
            child: ProgramBullets(week.prep),
          ),
        if (!week.words.isEmpty) _WeekWords(words: week.words),
        if (week.days.isNotEmpty)
          ProgramSection(
            title: l10n.kgHomeDaysTitle,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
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
        // A review week has nothing to print: no address, no button.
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
        ProgramSection(
          child: ProgramLinkRow(
            key: const ValueKey('kg_checklist'),
            emoji: '📝',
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

/// «كلمات الأسبوع» (`focus.arabic`, §13.4): the week's words and — in level 2
/// — its sentences and reading text, with the comprehension questions under
/// the text.
///
/// This is what the child will read, so it is drawn large and exactly as the
/// server sent it, fully vowelled, right-to-left whatever the interface
/// language. Nothing here is trimmed, re-spaced or translated.
class _WeekWords extends StatelessWidget {
  const _WeekWords({required this.words});
  final KgWeekWords words;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final english = Localizations.localeOf(context).languageCode != 'ar';
    final text = words.text;
    // Tall lines: the harakat need the room.
    TextStyle reading(double size, [FontWeight weight = FontWeight.w600]) =>
        TextStyle(color: c.ink, fontSize: size, fontWeight: weight, height: 1.9);
    Widget line(String s, TextStyle style) => Text(
      s,
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.start,
      style: style,
    );

    return ProgramSection(
      key: const ValueKey('kg_week_words'),
      title: l10n.kgHomeWeekWords,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (words.words.isNotEmpty)
            // Arabic words flow from the right in either interface language.
            Directionality(
              textDirection: TextDirection.rtl,
              child: Wrap(
                spacing: Dt.s8,
                runSpacing: Dt.s8,
                children: [
                  for (final word in words.words)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceAlt,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: line(word, reading(22, FontWeight.w700)),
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

/// One of the five days: its number, its minutes, and whether the parent
/// marked it. A day not marked is just a day — never "missed".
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
                    Icon(
                      done ? Icons.check_circle : Icons.circle_outlined,
                      size: 22,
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
