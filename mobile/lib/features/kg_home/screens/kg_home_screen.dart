/// «روضة البيت» — the programme's first screen
/// (`GET /api/children/{id}/kg-home`, MOBILE_API §13.1).
///
/// Upgraded with the «ورق مقصوص» (STYLE.md) panoramic diorama banner, five
/// hanging weekly lanterns, illustrated level-picker mini-dioramas, and the
/// winding garden trail (`KgUnitGardenPath`) with custom topic medallions.
/// Zero human faces, zero reward loops, and 100% contract preservation.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/analytics.dart';
import '../../../core/app_routes.dart';
import '../../../core/kg_home_shortcut.dart';
import '../../../core/motion.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/chat_notifier.dart' show tgClientProvider;
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/ui/brand_glyph.dart';
import '../../../widgets/ui/loading_view.dart';
import '../../program/providers/progress_providers.dart'
    show activeChildIdProvider;
import '../../programs/providers/programs_providers.dart'
    show programChildProfile;
import '../../programs/widgets/program_widgets.dart';
import '../data/kg_home_models.dart';
import '../providers/kg_home_providers.dart';
import '../widgets/kg_home_widgets.dart';
import '../widgets/kg_paper_diorama.dart';

/// Days in a programme week.
const int kKgDaysPerWeek = 5;

/// The programme for whoever is the active child — what the «المزيد» tile
/// opens. The tile is only shown while a child is active; if that stops being
/// true under an open screen, this says what to do instead of failing.
class KgHomeEntryScreen extends ConsumerWidget {
  const KgHomeEntryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final childId = ref.watch(activeChildIdProvider);
    if (childId != null) return KgHomeScreen(childId: childId);
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.kgHomeTitle)),
      body: KgPaperEmptyNote(
        glyph: BrandIcon.sprig,
        text: l10n.kgHomeNoChild,
        action: l10n.addChild,
        onAction: () => Navigator.of(context).push(AppRoutes.addChild()),
      ),
    );
  }
}

class KgHomeScreen extends ConsumerWidget {
  const KgHomeScreen({super.key, required this.childId});
  final int childId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final overview = ref.watch(kgHomeOverviewProvider(childId));
    final title = overview.valueOrNull?.program.title ?? l10n.kgHomeTitle;
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        leading: canPop
            ? Tooltip(
                message: l10n.kgHomeBackToAlmorabbi,
                child: const BackButton(key: ValueKey('kg_back_to_almorabbi')),
              )
            : null,
        title: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title),
              const SizedBox(height: 2),
              Text(
                l10n.kgHomeBrandTag,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: c.isDark ? c.primary : c.primaryDeep,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
      body: overview.when(
        loading: () => const LoadingView(count: 3),
        error: (e, _) => KgErrorView(
          error: e,
          onRetry: () => ref.invalidate(kgHomeOverviewProvider(childId)),
        ),
        data: (o) => _HomeBody(childId: childId, overview: o),
      ),
    );
  }
}

class _HomeBody extends ConsumerStatefulWidget {
  const _HomeBody({required this.childId, required this.overview});
  final int childId;
  final KgOverview overview;

  @override
  ConsumerState<_HomeBody> createState() => _HomeBodyState();
}

class _HomeBodyState extends ConsumerState<_HomeBody> {
  bool _busy = false;
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  /// The level chosen in the picker, before it is sent. Starts on the
  /// server's suggestion when it has one (it has none without a birth month:
  /// the parent picks).
  late int? _picked = _validLevel(widget.overview.suggestedLevel);

  KgOverview get o => widget.overview;
  int get _childId => widget.childId;

  /// The levels to offer: the programme's own list, or — should a server
  /// ever leave it out — the levels its weeks belong to.
  List<KgLevel> get _levels {
    if (o.program.levels.isNotEmpty) return o.program.levels;
    final seen = <int>{};
    return [
      for (final w in o.weeks)
        if (seen.add(w.level)) KgLevel(level: w.level),
    ];
  }

  int? _validLevel(int? level) =>
      level != null && _levels.any((l) => l.level == level) ? level : null;

  String _levelTitle(AppLocalizations l10n, int level) =>
      o.program.levelOf(level)?.title ?? l10n.kgHomeLevelN(level);

  /// Active week's completed days for lighting the 5 diorama lanterns.
  Set<int> get _dioramaLitDays {
    if (!o.enrolled) return const {};
    final cur = o.current;
    if (cur == null) return const {1, 2, 3, 4, 5};
    final week = o.weekById(cur.weekId);
    return {...?week?.daysDone};
  }

  /// Runs a change, says a refusal in words, and refreshes what shows it.
  Future<bool> _change(
    Future<Map<String, dynamic>> Function() send,
    String action,
  ) async {
    if (_busy) return false;
    final l10n = AppLocalizations.of(context);
    final container = kgHomeContainerOf(context);
    final childId = _childId;
    setState(() => _busy = true);
    try {
      await send();
      unawaited(Analytics.programAction('kg_home', action));
      refreshKgHome(container, childId);
      return true;
    } catch (e) {
      if (mounted) showProgramSnack(context, kgChangeError(l10n, e));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setLevel(int level, String action) async {
    final ok = await _change(
      () => ref.read(tgClientProvider).setKgHomeLevel(_childId, level),
      action,
    );
    if (ok && mounted && _scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  Future<void> _changeLevel() async {
    final l10n = AppLocalizations.of(context);
    final level = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(l10n.kgHomeChangeLevel),
        children: [
          for (final l in _levels)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(l.level),
              child: Text(
                [
                  l.title ?? l10n.kgHomeLevelN(l.level),
                  if (l.age != null) l.age!,
                ].join(' · '),
              ),
            ),
        ],
      ),
    );
    if (level == null || level == o.enrolledLevel) return;
    await _setLevel(level, 'level_change');
  }

  Future<void> _leave() async {
    final l10n = AppLocalizations.of(context);
    final name =
        programChildProfile(ref, _childId)?.name ??
        o.childName ??
        l10n.childFallbackName;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: Text(l10n.kgHomeLeaveConfirm(name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('kg_leave_confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.kgHomeLeave),
          ),
        ],
      ),
    );
    if (ok == true) {
      await _change(
        () => ref.read(tgClientProvider).leaveKgHome(_childId),
        'leave',
      );
    }
  }

  void _openWeek(KgWeekSummary week) {
    if (!week.available) return;
    Navigator.of(context).push(AppRoutes.kgWeek(_childId, week.id));
  }

  Future<void> _pinShortcut() async {
    final l10n = AppLocalizations.of(context);
    final accepted = await requestPinKgHomeShortcut(
      shortLabel: o.program.title ?? l10n.kgHomeTodayCardTitle,
      longLabel: l10n.kgHomeTitle,
    );
    if (!mounted) return;
    unawaited(
      Analytics.programAction(
        'kg_home',
        accepted ? 'pin_shortcut' : 'pin_shortcut_unsupported',
      ),
    );
    showProgramSnack(
      context,
      accepted ? l10n.kgHomePinShortcutSent : l10n.kgHomePinShortcutUnsupported,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final p = o.program;

    return RefreshIndicator(
      onRefresh: () => ref.refresh(kgHomeOverviewProvider(_childId).future),
      child: ListView(
        controller: _scrollController,
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          KgPaperDioramaBanner(
            enrolled: o.enrolled,
            litDays: _dioramaLitDays,
            subtitle: p.subtitle,
            todayCard: o.enrolled ? _todayCardEmbedded(context) : null,
          ),
          if (p.disclaimer != null) KgDisclaimer(p.disclaimer!),
          if (!o.recommended)
            Padding(
              padding: const EdgeInsets.only(bottom: Dt.s12),
              child: Text(
                l10n.kgHomeAgeNote,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
            ),
          if (!o.enrolled) _levelPicker(context),
          if (p.howTo.isNotEmpty || p.description != null) _howTo(context),
          ..._weeks(context),
          KgPaperCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ProgramLinkRow(
                  key: const ValueKey('kg_readiness'),
                  glyph: BrandIcon.medal,
                  label: l10n.kgHomeReadinessTitle,
                  subtitle: l10n.kgHomeReadinessSubtitle,
                  onTap: () => Navigator.of(
                    context,
                  ).push(AppRoutes.kgReadiness(_childId)),
                ),
                if (o.enrolled) ...[
                  const Divider(height: 16),
                  SwitchListTile(
                    key: const ValueKey('kg_auto_open_toggle'),
                    contentPadding: EdgeInsets.zero,
                    value: ref.watch(kgHomeAutoOpenProvider(_childId)),
                    onChanged: _busy
                        ? null
                        : (v) => setKgHomeAutoOpen(ref, _childId, v),
                    title: Text(
                      l10n.kgHomeAutoOpenTitle,
                      style: TextStyle(
                        color: c.ink,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    subtitle: Text(
                      l10n.kgHomeAutoOpenSubtitle,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 12.5,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
                if (Platform.isAndroid) ...[
                  const Divider(height: 16),
                  ProgramLinkRow(
                    key: const ValueKey('kg_pin_shortcut'),
                    glyph: BrandIcon.lantern,
                    label: l10n.kgHomePinShortcutTitle,
                    subtitle: l10n.kgHomePinShortcutSubtitle,
                    onTap: _pinShortcut,
                  ),
                ],
              ],
            ),
          ),
          if (o.enrolled)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                key: const ValueKey('kg_leave'),
                onPressed: _busy ? null : _leave,
                child: Text(l10n.kgHomeLeave),
              ),
            ),
        ],
      ),
    );
  }

  // ── How to use it ────────────────────────────────────────────────────────

  Widget _howTo(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final p = o.program;
    return KgPaperCard(
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: const ValueKey('kg_how_to'),
          initiallyExpanded: !o.enrolled,
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: Dt.s8),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: Text(
            l10n.kgHomeHowTo,
            style: TextStyle(color: c.ink, fontWeight: FontWeight.w800),
          ),
          children: [
            if (p.description != null)
              Padding(
                padding: const EdgeInsets.only(bottom: Dt.s12),
                child: ContentText(p.description!),
              ),
            if (p.howTo.isNotEmpty) KgPaperNumberedSteps(p.howTo),
          ],
        ),
      ),
    );
  }

  // ── Not started: choose a level ──────────────────────────────────────────

  final GlobalKey _startKey = GlobalKey();

  void _pick(int level) {
    setState(() => _picked = level);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _startKey.currentContext;
      if (target != null && mounted) {
        Scrollable.ensureVisible(
          target,
          alignment: 0.9,
          duration: reduceMotion(context)
              ? Duration.zero
              : const Duration(milliseconds: 250),
        );
      }
    });
  }

  Widget _levelPicker(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final picked = _picked;
    return KgPaperCard(
      key: const ValueKey('kg_level_picker'),
      fill: c.surface,
      borderColor: c.primary.withValues(alpha: .42),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.kgHomeChooseLevel,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: c.ink,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: Dt.s12),
          for (final level in _levels)
            _LevelOption(
              key: ValueKey('kg_level_option_${level.level}'),
              level: level,
              selected: picked == level.level,
              suggested: o.suggestedLevel == level.level,
              onTap: _busy ? null : () => _pick(level.level),
            ),
          const SizedBox(height: Dt.s4),
          KeyedSubtree(
            key: _startKey,
            child: FilledButton(
              key: const ValueKey('kg_start'),
              onPressed: _busy || picked == null
                  ? null
                  : () => _setLevel(picked, 'level_$picked'),
              child: Text(l10n.kgHomeStart),
            ),
          ),
          const SizedBox(height: Dt.s8),
          Text(
            l10n.kgHomeChooseLevelHint,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 12.5,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  // ── Started: today's card nestled inside the paper diorama ───────────────

  Widget _todayCardEmbedded(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final current = o.current;
    final week = current == null ? null : o.weekById(current.weekId);
    final level = o.enrolledLevel!;

    return KgPaperCard(
      key: const ValueKey('kg_today'),
      fill: c.surface,
      borderColor: kPaperGold,
      borderWidth: 1.8,
      shadowColor: kPaperHillNear,
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              l10n.kgHomeTodayCard,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: c.ink,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (current == null)
            ContentText(l10n.kgHomeAllDone)
          else ...[
            if (week != null)
              Text(
                l10n.kgHomeWeekDay(week.week, current.day),
                style: TextStyle(
                  color: c.primary,
                  fontWeight: FontWeight.w800,
                  height: 1.5,
                ),
              )
            else
              Text(
                l10n.kgHomeDayN(current.day),
                style: TextStyle(
                  color: c.primary,
                  fontWeight: FontWeight.w800,
                  height: 1.5,
                ),
              ),
            if (week?.title != null) ...[
              const SizedBox(height: 2),
              ContentText(week!.title!),
            ],
            const SizedBox(height: Dt.s12),
            FilledButton(
              key: const ValueKey('kg_open_today'),
              onPressed: () => Navigator.of(context).push(
                AppRoutes.kgDay(_childId, current.weekId, current.day),
              ),
              child: Text(l10n.kgHomeOpenToday),
            ),
          ],
          const SizedBox(height: Dt.s8),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: Dt.s8,
            children: [
              Text(
                l10n.kgHomeCurrentLevel(_levelTitle(l10n, level)),
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 12.5,
                  height: 1.5,
                ),
              ),
              TextButton(
                key: const ValueKey('kg_change_level'),
                onPressed: _busy ? null : _changeLevel,
                child: Text(l10n.kgHomeChangeLevel),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── The weeks, by level and unit along the garden path ───────────────────

  List<Widget> _weeks(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    if (o.weeks.isEmpty) return const [];
    final levels = <int>[];
    for (final w in o.weeks) {
      if (!levels.contains(w.level)) levels.add(w.level);
    }
    final open = o.enrolledLevel ?? _picked ?? levels.first;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, Dt.s8, 4, Dt.s8),
        child: Semantics(
          header: true,
          child: Text(
            l10n.kgHomeWeeksTitle,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: c.textSecondary,
            ),
          ),
        ),
      ),
      for (final level in levels)
        _LevelWeeks(
          key: ValueKey('kg_level_${level}_${level == open}'),
          title: _levelTitle(l10n, level),
          weeks: [
            for (final w in o.weeks)
              if (w.level == level) w,
          ],
          expanded: level == open,
          currentWeekId: o.current?.weekId,
          onOpen: _openWeek,
        ),
    ];
  }
}

/// One level in the picker: illustrated paper-cut mini-diorama, name, age,
/// summary, and solid paper offset shadow when selected.
class _LevelOption extends StatelessWidget {
  const _LevelOption({
    super.key,
    required this.level,
    required this.selected,
    required this.suggested,
    required this.onTap,
  });

  final KgLevel level;
  final bool selected;
  final bool suggested;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final title = [
      level.title ?? l10n.kgHomeLevelN(level.level),
      if (level.age != null) level.age!,
    ].join(' · ');
    final weeks = level.weeks;
    final minutes = level.dailyMinutes;

    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: KgPaperCard(
          fill: selected
              ? (c.isDark
                    ? c.primary.withValues(alpha: .16)
                    : kPaperGold.withValues(alpha: .10))
              : c.surfaceAlt,
          borderColor: selected ? kPaperGold : c.track,
          borderWidth: selected ? 2.2 : 1.1,
          shadowColor: selected
              ? (c.isDark ? c.paperShadow : kPaperGold.withValues(alpha: .55))
              : (c.isDark ? c.paperShadow : kPaperSandDark.withValues(alpha: .5)),
          radius: 16,
          padding: EdgeInsets.zero,
          margin: const EdgeInsets.only(bottom: 10),
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Dt.minTouch),
              child: Padding(
                padding: const EdgeInsets.all(Dt.s12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    KgLevelMiniDiorama(
                      level: level.level,
                      selected: selected,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: ContentText(
                                  title,
                                  style: TextStyle(
                                    color: c.ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 14.5,
                                    height: 1.4,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              KgPaperSelectionSeal(selected: selected),
                            ],
                          ),
                          if (level.summary != null) ...[
                            const SizedBox(height: 4),
                            ContentText(
                              level.summary!,
                              style: TextStyle(
                                color: c.ink,
                                fontSize: 13,
                                height: 1.5,
                              ),
                            ),
                          ],
                          if (weeks != null && minutes != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              l10n.kgHomeLevelMeta(weeks, minutes),
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 12.5,
                                height: 1.45,
                              ),
                            ),
                          ],
                          if (suggested) ...[
                            const SizedBox(height: 6),
                            KgPill(l10n.kgHomeSuggested, strong: true),
                          ],
                        ],
                      ),
                    ),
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

/// A level's weeks, grouped by unit along a winding paper garden trail.
class _LevelWeeks extends StatelessWidget {
  const _LevelWeeks({
    super.key,
    required this.title,
    required this.weeks,
    required this.expanded,
    required this.onOpen,
    this.currentWeekId,
  });

  final String title;
  final List<KgWeekSummary> weeks;
  final bool expanded;
  final String? currentWeekId;
  final void Function(KgWeekSummary week) onOpen;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final units = <int?>[];
    for (final w in weeks) {
      if (!units.contains(w.unit)) units.add(w.unit);
    }
    return KgPaperCard(
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: expanded,
          tilePadding: EdgeInsets.zero,
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          title: ContentText(
            title,
            style: TextStyle(color: c.ink, fontWeight: FontWeight.w800),
          ),
          children: [
            for (final unit in units) ...[
              if (unit != null)
                Padding(
                  padding: const EdgeInsets.only(top: Dt.s8, bottom: Dt.s8),
                  child: Row(
                    children: [
                      const BrandGlyph(BrandIcon.path, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            l10n.kgHomeUnitN(unit),
                            style: TextStyle(
                              color: c.primary,
                              fontWeight: FontWeight.w800,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              KgUnitGardenPath(
                weeks: [
                  for (final w in weeks)
                    if (w.unit == unit) w,
                ],
                currentWeekId: currentWeekId,
                onOpen: onOpen,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
