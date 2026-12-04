/// «روضة البيت» — a day's card (§13.4, one of `week.days`).
///
/// What the parent holds while leading the session: the segments in order,
/// each with what to gather, the steps, a line to say and a hint. Three kinds
/// of segment lead out to screens the app already has — the mushaf's reader
/// (with its reciter), «تسميع مع الوالد» and the story reader — and none of
/// them is rebuilt here.
///
/// Two rules of the contract show on this screen (§13.0): Qur'an is a
/// reference, never text (the payload has none); and a story's scripture and
/// its challenge are drawn exactly as stored, in Arabic, whatever the
/// interface language.
///
/// A day is done when the parent says so, and saying so can be taken back.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/analytics.dart';
import '../../../core/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/chat_notifier.dart' show tgClientProvider;
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/ui/loading_view.dart';
import '../../programs/widgets/program_widgets.dart';
import '../data/kg_home_models.dart';
import '../providers/kg_home_providers.dart';
import '../widgets/kg_home_media_widgets.dart';
import '../widgets/kg_home_widgets.dart';

class KgDayScreen extends ConsumerWidget {
  const KgDayScreen({
    super.key,
    required this.childId,
    required this.weekId,
    required this.day,
  });

  final int childId;
  final String weekId;
  final int day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final key = (childId, weekId);
    final view = ref.watch(kgHomeWeekProvider(key));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.kgHomeDayN(day))),
      body: view.when(
        loading: () => const LoadingView(count: 3),
        error: (e, _) => KgErrorView(
          error: e,
          onRetry: () => ref.invalidate(kgHomeWeekProvider(key)),
        ),
        data: (v) {
          final card = v.week.dayOf(day);
          if (card == null) {
            return ProgramNote(emoji: '🌱', text: l10n.kgHomeDayNotFound);
          }
          return _DayBody(childId: childId, weekId: weekId, view: v, day: card);
        },
      ),
    );
  }
}

class _DayBody extends ConsumerStatefulWidget {
  const _DayBody({
    required this.childId,
    required this.weekId,
    required this.view,
    required this.day,
  });

  final int childId;
  final String weekId;
  final KgWeekView view;
  final KgDay day;

  @override
  ConsumerState<_DayBody> createState() => _DayBodyState();
}

class _DayBodyState extends ConsumerState<_DayBody> {
  bool _busy = false;

  /// The server's answer to the last mark, shown at once; dropped when the
  /// week itself comes back refreshed.
  List<int>? _daysDone;

  bool get _done =>
      (_daysDone ?? widget.view.daysDone).contains(widget.day.day);

  @override
  void didUpdateWidget(covariant _DayBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.view, widget.view)) _daysDone = null;
    if (!identical(oldWidget.view, widget.view)) _ticked = null;
  }

  /// The segments ticked on this screen, shown at once; dropped when the week
  /// comes back refreshed with the server's own list.
  Set<int>? _ticked;

  Set<int> get _ticks =>
      _ticked ?? {...?widget.view.segmentsDone[widget.day.day]};

  /// A tick is where the parent stopped — it never marks the day done.
  Future<void> _setTick(int segment, bool ticked) async {
    final l10n = AppLocalizations.of(context);
    final container = kgHomeContainerOf(context);
    final client = ref.read(tgClientProvider);
    final childId = widget.childId;
    final weekId = widget.weekId;
    final day = widget.day.day;
    final before = _ticks;
    setState(() {
      _ticked = {...before};
      ticked ? _ticked!.add(segment) : _ticked!.remove(segment);
    });
    try {
      final json = ticked
          ? await client.tickKgHomeSegment(childId, weekId, day, segment)
          : await client.untickKgHomeSegment(childId, weekId, day, segment);
      final answered = json['segments_done'];
      if (mounted && answered is List) {
        setState(() => _ticked = {...answered.whereType<int>()});
      }
      // The week screen keeps this week alive: let it re-read the ticks.
      container.invalidate(kgHomeWeekProvider((childId, weekId)));
    } catch (e) {
      if (!mounted) return;
      setState(() => _ticked = before);
      showProgramSnack(context, kgChangeError(l10n, e));
    }
  }

  /// «يوم مضغوط»: null until the parent picks a mode on this screen.
  bool? _compactChoice;

  /// The day's compact version, when the server sent one that is shorter
  /// than the card itself.
  KgCompactDay? get _compactPlan {
    final plan = widget.view.compact[widget.day.day];
    if (plan == null || plan.segments.length >= widget.day.segments.length) {
      return null;
    }
    return plan;
  }

  /// A day that was done compact opens compact; otherwise the full card.
  bool get _compact =>
      _compactPlan != null &&
      (_compactChoice ?? widget.view.compactDays.contains(widget.day.day));

  Future<void> _setDone(bool done) async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    // Captured before the request: the week list and the overview must
    // refresh even if the parent has already gone back.
    final container = kgHomeContainerOf(context);
    final client = ref.read(tgClientProvider);
    final childId = widget.childId;
    final weekId = widget.weekId;
    final day = widget.day.day;
    setState(() => _busy = true);
    try {
      final compact = _compact;
      final json = !done
          ? await client.unmarkKgHomeDay(childId, weekId, day)
          : compact
          ? await client.markKgHomeDayCompact(childId, weekId, day)
          : await client.markKgHomeDay(childId, weekId, day);
      unawaited(
        Analytics.programAction(
          'kg_home',
          !done
              ? 'day_undone'
              : compact
              ? 'day_done_compact'
              : 'day_done',
        ),
      );
      final answered = json['days_done'] is List
          ? KgDayResult.fromJson(json).daysDone
          : [
              for (final d in widget.view.daysDone)
                if (d != day) d,
              if (done) day,
            ];
      refreshKgHome(container, childId, weekId: weekId);
      if (mounted) setState(() => _daysDone = answered);
    } catch (e) {
      // `409 not_enrolled`: no level chosen yet — said in words.
      if (mounted) showProgramSnack(context, kgChangeError(l10n, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => _DayTicks(
    ticked: _ticks,
    onChanged: _setTick,
    child: Builder(builder: _card),
  );

  Widget _card(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final week = widget.view.week;
    final plan = _compactPlan;
    final day = _compact
        ? widget.day.only(plan!.segments, minutes: plan.minutes)
        : widget.day;
    final minutes = day.minutes ?? 0;
    final sheets = kgWorksheetsUri(ref, widget.view.worksheetsUrl);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (week.title != null)
          Padding(
            padding: const EdgeInsets.only(bottom: Dt.s8),
            child: ContentText(
              week.title!,
              style: TextStyle(color: c.textSecondary, height: 1.5),
            ),
          ),
        if (minutes > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: Dt.s12),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: KgPill(l10n.kgHomeMinutes(minutes), icon: Icons.schedule),
            ),
          ),
        if (plan != null)
          _DayModeSwitch(
            compact: _compact,
            onChanged: _busy
                ? null
                : (v) => setState(() => _compactChoice = v),
          ),
        for (var i = 0; i < day.segments.length; i++)
          _SegmentCard(
            key: ValueKey('kg_segment_$i'),
            segment: day.segments[i],
            childId: widget.childId,
            weekId: widget.weekId,
            dayNumber: day.day,
            weekWords: week.words,
            worksheets: sheets,
          ),
        const SizedBox(height: Dt.s4),
        if (_done) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(Icons.check_circle, size: 20, color: c.success),
              ),
              const SizedBox(width: Dt.s8),
              Expanded(
                child: Text(
                  l10n.kgHomeDoneLine,
                  key: const ValueKey('kg_day_done_line'),
                  style: TextStyle(
                    color: c.ink,
                    fontWeight: FontWeight.w700,
                    height: 1.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: Dt.s8),
          OutlinedButton(
            key: const ValueKey('kg_day_undo'),
            onPressed: _busy ? null : () => _setDone(false),
            child: Text(l10n.kgHomeUndo),
          ),
        ] else
          FilledButton(
            key: const ValueKey('kg_day_done'),
            onPressed: _busy ? null : () => _setDone(true),
            child: Text(l10n.kgHomeMarkDone),
          ),
      ],
    );
  }
}

/// One segment of the day. Every strand shares the same frame — strand and
/// minutes, title, materials, steps, the line to say, the hint — so a strand
/// this build has never heard of still gets a usable card.
class _SegmentCard extends ConsumerWidget {
  const _SegmentCard({
    super.key,
    required this.segment,
    required this.childId,
    required this.weekId,
    required this.dayNumber,
    required this.weekWords,
    required this.worksheets,
  });

  final KgSegment segment;
  final int childId;
  final String weekId;
  final int dayNumber;
  final KgWeekWords weekWords;

  /// Where the week's sheets are, or null when it has none.
  final Uri? worksheets;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final s = segment;
    final minutes = s.minutes ?? 0;
    final english = Localizations.localeOf(context).languageCode != 'ar';
    final sheets = worksheets;
    final strandLabel = kgStrandLabel(l10n, s.strand);
    // «لعب حر» under a «لعب حر» pill says the same thing twice.
    final title = s.title == strandLabel ? null : s.title;

    return ProgramSection(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: Dt.s8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              KgPill(strandLabel, strong: true),
              if (minutes > 0)
                KgPill(l10n.kgHomeMinutes(minutes), icon: Icons.schedule),
            ],
          ),
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Semantics(
                header: true,
                child: ContentText(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: c.ink,
                    height: 1.4,
                  ),
                ),
              ),
            ),
          if (s.reference != null || s.review.isNotEmpty)
            _QuranLinks(segment: s, childId: childId),
          if (s.strand == KgStrand.arabic && weekWords.hasDayContent)
            KgArabicMediaSection(
              words: weekWords,
              dayNumber: dayNumber,
              videoTitle: title,
            ),
          if (s.materials.isNotEmpty) ...[
            KgLabel(l10n.kgHomeMaterials),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final m in s.materials) KgPill(m)],
            ),
          ],
          if (s.steps.isNotEmpty) ...[
            const SizedBox(height: Dt.s12),
            ProgramBullets(s.steps, numbered: true),
          ],
          if (s.opensStory)
            Align(
              alignment: AlignmentDirectional.centerStart,
              // Announced with the story's name: "open the story" alone says
              // nothing to someone who cannot see the card around it.
              child: Semantics(
                button: true,
                excludeSemantics: true,
                label: s.storyTitle == null
                    ? l10n.kgHomeOpenStory
                    : l10n.kgHomeOpenStoryNamed(s.storyTitle!),
                onTap: () => openKgStory(context, ref, s.storyId!),
                child: FilledButton.tonalIcon(
                  key: const ValueKey('kg_open_story'),
                  onPressed: () => openKgStory(context, ref, s.storyId!),
                  icon: const Icon(Icons.auto_stories_outlined, size: 18),
                  label: Text(l10n.kgHomeOpenStory),
                ),
              ),
            ),
          if (s.questions.isNotEmpty) ...[
            KgLabel(l10n.kgHomeQuestions),
            ProgramBullets(s.questions),
          ],
          if (s.scripture != null)
            KgQuoteBlock(
              key: const ValueKey('kg_scripture'),
              label: l10n.kgHomeScripture,
              text: s.scripture!.text,
              verbatim: true,
              note: english ? l10n.kgHomeArabicAsIs : null,
            ),
          if (s.challenge != null)
            KgQuoteBlock(
              key: const ValueKey('kg_challenge'),
              label: l10n.kgHomeChallenge,
              text: s.challenge!.text,
              verbatim: true,
              note: english ? l10n.kgHomeArabicAsIs : null,
            ),
          if (s.say != null) KgQuoteBlock(label: l10n.kgHomeSay, text: s.say!),
          if (s.strand == KgStrand.assessment)
            Padding(
              padding: const EdgeInsets.only(top: Dt.s8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonalIcon(
                  key: const ValueKey('kg_open_checklist'),
                  onPressed: () => Navigator.of(
                    context,
                  ).push(AppRoutes.kgAssessment(childId, weekId)),
                  icon: const Icon(Icons.checklist_outlined, size: 18),
                  label: Text(l10n.kgHomeOpenChecklist),
                ),
              ),
            ),
          if (s.worksheet != null && sheets != null)
            Padding(
              padding: const EdgeInsets.only(top: Dt.s8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton.icon(
                  key: ValueKey('kg_worksheet_${s.worksheet}'),
                  onPressed: () => openKgWorksheets(context, ref, sheets),
                  icon: const Icon(Icons.print_outlined, size: 18),
                  label: Text(l10n.kgHomeWorksheet),
                ),
              ),
            ),
          if (s.tip != null) KgTip(s.tip!),
          _SegmentTick(segment: s),
        ],
      ),
    );
  }
}

/// A Qur'an segment's way into the mushaf: the passage by name and ayah
/// numbers, a button to the reader at that ayah, «تسميع مع الوالد» on the
/// tasmee days, and the surahs to review. Never the text of an ayah — the
/// reader shows the mushaf and plays the reciter.
class _QuranLinks extends ConsumerWidget {
  const _QuranLinks({required this.segment, required this.childId});
  final KgSegment segment;
  final int childId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final reference = segment.reference;
    // `tasmee_all` (a review week) recites every surah memorised so far.
    final tasmeeEach =
        segment.isTasmeeAll || (segment.isTasmee && reference == null);

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (reference != null) ...[
            Text(
              kgQuranRefLabel(context, reference),
              key: const ValueKey('kg_quran_ref'),
              style: TextStyle(
                color: c.primary,
                fontWeight: FontWeight.w800,
                fontSize: 14.5,
                height: 1.5,
              ),
            ),
            const SizedBox(height: Dt.s4),
            Wrap(
              spacing: Dt.s8,
              runSpacing: Dt.s4,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('kg_open_quran'),
                  onPressed: () => openKgSurah(
                    context,
                    ref,
                    surah: reference.surah,
                    ayah: reference.from,
                  ),
                  icon: const Icon(Icons.menu_book_outlined, size: 18),
                  label: Text(l10n.programsOpenInQuran),
                ),
                if (segment.isTasmee)
                  FilledButton.tonalIcon(
                    key: const ValueKey('kg_open_tasmee'),
                    onPressed: () => openKgTasmee(
                      context,
                      ref,
                      childId: childId,
                      surah: reference.surah,
                      from: reference.from,
                      to: reference.to,
                    ),
                    icon: const Icon(Icons.hearing_outlined, size: 18),
                    label: Text(l10n.kgHomeTasmee),
                  ),
              ],
            ),
          ],
          if (segment.review.isNotEmpty) ...[
            KgLabel(l10n.kgHomeReview),
            Wrap(
              spacing: Dt.s8,
              runSpacing: Dt.s4,
              children: [
                for (final r in segment.review) ...[
                  // The button shows only the surah's name; a screen reader
                  // is told what tapping it does.
                  Semantics(
                    button: true,
                    excludeSemantics: true,
                    label: l10n.kgHomeOpenSurah(kgSurahName(r.surah, r.name)),
                    onTap: () => openKgSurah(context, ref, surah: r.surah),
                    child: OutlinedButton.icon(
                      key: ValueKey('kg_review_${r.surah}'),
                      onPressed: () =>
                          openKgSurah(context, ref, surah: r.surah),
                      icon: const Icon(Icons.menu_book_outlined, size: 18),
                      label: Text(kgSurahName(r.surah, r.name)),
                    ),
                  ),
                  if (tasmeeEach)
                    FilledButton.tonalIcon(
                      key: ValueKey('kg_tasmee_${r.surah}'),
                      onPressed: () => openKgTasmee(
                        context,
                        ref,
                        childId: childId,
                        surah: r.surah,
                      ),
                      icon: const Icon(Icons.hearing_outlined, size: 18),
                      label: Text(
                        l10n.tasmeeTitle(kgSurahName(r.surah, r.name)),
                      ),
                    ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// «اليوم كاملًا» or «يوم مضغوط». The compact day is three segments of this
/// same card — it is offered as a way to keep the day, never as a lesser one.
class _DayModeSwitch extends StatelessWidget {
  const _DayModeSwitch({required this.compact, required this.onChanged});
  final bool compact;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: Dt.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: Dt.s8,
            runSpacing: Dt.s4,
            children: [
              ChoiceChip(
                key: const ValueKey('kg_day_mode_full'),
                label: Text(l10n.kgHomeDayFull),
                selected: !compact,
                onSelected: onChanged == null ? null : (_) => onChanged!(false),
              ),
              ChoiceChip(
                key: const ValueKey('kg_day_mode_compact'),
                label: Text(l10n.kgHomeDayCompact),
                selected: compact,
                onSelected: onChanged == null ? null : (_) => onChanged!(true),
              ),
            ],
          ),
          if (compact)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                l10n.kgHomeCompactHint,
                key: const ValueKey('kg_day_compact_hint'),
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 13,
                  height: 1.55,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The day's ticks, handed down to each segment card: which positions are
/// ticked and how to change one. Cards outside a day (none today) get nothing.
class _DayTicks extends InheritedWidget {
  const _DayTicks({
    required this.ticked,
    required this.onChanged,
    required super.child,
  });

  final Set<int> ticked;
  final Future<void> Function(int segment, bool ticked) onChanged;

  static _DayTicks? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DayTicks>();

  @override
  bool updateShouldNotify(_DayTicks old) =>
      old.ticked.length != ticked.length || !old.ticked.containsAll(ticked);
}

/// «أنهينا هذه الفقرة» — a place-marker under each segment, so a parent who
/// stops after two finds them where they left off. It grades nothing.
class _SegmentTick extends StatelessWidget {
  const _SegmentTick({required this.segment});
  final KgSegment segment;

  @override
  Widget build(BuildContext context) {
    final ticks = _DayTicks.maybeOf(context);
    if (ticks == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final done = ticks.ticked.contains(segment.index);
    return Padding(
      padding: const EdgeInsets.only(top: Dt.s4),
      child: CheckboxListTile(
        key: ValueKey('kg_tick_${segment.index}'),
        value: done,
        onChanged: (v) => ticks.onChanged(segment.index, v ?? false),
        dense: true,
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(
          l10n.kgHomeSegmentDone,
          style: TextStyle(
            color: done ? c.ink : c.textSecondary,
            fontWeight: done ? FontWeight.w700 : FontWeight.w500,
            fontSize: 13.5,
          ),
        ),
      ),
    );
  }
}

