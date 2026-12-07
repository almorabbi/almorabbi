/// «روضة البيت» — the week's check-list (`PUT …/weeks/{week_id}/assessment`,
/// §13.7).
///
/// For each item the parent picks one of three: أتقن · يحاول · لم يبدأ — or
/// clears it. That is the whole vocabulary: no scores, no percentages, no
/// verdict on the child. "Not started" is a place on the way, and whatever is
/// not mastered yet comes back in the review week.
///
/// Saving sends only the items the parent changed (`null` clears one).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/analytics.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/chat_notifier.dart' show tgClientProvider;
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/ui/brand_glyph.dart';
import '../../../widgets/ui/loading_view.dart';
import '../../programs/widgets/program_widgets.dart';
import '../data/kg_home_models.dart';
import '../providers/kg_home_providers.dart';
import '../widgets/kg_home_widgets.dart';
import '../widgets/kg_paper_diorama.dart';

String kgMarkLabel(AppLocalizations l10n, KgMark mark) => switch (mark) {
  KgMark.mastered => l10n.kgHomeMarkMastered,
  KgMark.trying => l10n.kgHomeMarkTrying,
  KgMark.notYet => l10n.kgHomeMarkNotYet,
};

class KgAssessmentScreen extends ConsumerWidget {
  const KgAssessmentScreen({
    super.key,
    required this.childId,
    required this.weekId,
  });

  final int childId;
  final String weekId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final key = (childId, weekId);
    final view = ref.watch(kgHomeWeekProvider(key));
    final loaded = view.valueOrNull;
    if (loaded != null) {
      return _AssessmentBody(childId: childId, weekId: weekId, view: loaded);
    }
    return Scaffold(
      appBar: AppBar(title: Text(l10n.kgHomeChecklist)),
      body: view.when(
        loading: () => const LoadingView(count: 3),
        error: (e, _) => KgErrorView(
          error: e,
          onRetry: () => ref.invalidate(kgHomeWeekProvider(key)),
        ),
        // Unreachable: a loaded week is handled above.
        data: (_) => const SizedBox.shrink(),
      ),
    );
  }
}

class _AssessmentBody extends ConsumerStatefulWidget {
  const _AssessmentBody({
    required this.childId,
    required this.weekId,
    required this.view,
  });

  final int childId;
  final String weekId;
  final KgWeekView view;

  @override
  ConsumerState<_AssessmentBody> createState() => _AssessmentBodyState();
}

class _AssessmentBodyState extends ConsumerState<_AssessmentBody> {
  bool _busy = false;

  /// What the server holds, and what the parent has chosen on this screen.
  late Map<String, KgMark> _saved = Map.of(widget.view.marks);
  late Map<String, KgMark> _chosen = Map.of(_saved);

  List<KgAssessmentItem> get _items => widget.view.week.assessment;

  /// Only what differs from the server: `{id: status}` or `{id: null}` to
  /// clear a mark.
  Map<String, String?> get _changes => {
    for (final item in _items)
      if (_chosen[item.id] != _saved[item.id]) item.id: _chosen[item.id]?.wire,
  };

  @override
  void didUpdateWidget(covariant _AssessmentBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The week came back refreshed (after a save, or a pull). Take it as the
    // new ground — unless the parent has choices not saved yet.
    if (!identical(oldWidget.view, widget.view) && _changes.isEmpty) {
      _saved = Map.of(widget.view.marks);
      _chosen = Map.of(_saved);
    }
  }

  void _choose(String id, KgMark? mark) {
    if (_busy) return;
    setState(() {
      if (mark == null) {
        _chosen.remove(id);
      } else {
        _chosen[id] = mark;
      }
    });
  }

  Future<bool> _save() async {
    final changes = _changes;
    if (_busy || changes.isEmpty) return changes.isEmpty;
    final l10n = AppLocalizations.of(context);
    final container = kgHomeContainerOf(context);
    final client = ref.read(tgClientProvider);
    final childId = widget.childId;
    final weekId = widget.weekId;
    setState(() => _busy = true);
    try {
      final json = await client.saveKgHomeAssessment(childId, weekId, changes);
      unawaited(Analytics.programAction('kg_home', 'checklist_saved'));
      final answered = json['assessment'] is Map
          ? kgMarksFrom(json['assessment'])
          : Map.of(_chosen);
      if (mounted) {
        setState(() {
          _saved = answered;
          _chosen = Map.of(answered);
        });
        showProgramSnack(context, l10n.kgHomeAssessSaved);
      }
      refreshKgHome(container, childId, weekId: weekId);
      return true;
    } catch (e) {
      if (mounted) showProgramSnack(context, kgChangeError(l10n, e));
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Leaving with choices not saved: ask once, never lose them silently.
  Future<void> _leaveWithChanges() async {
    final l10n = AppLocalizations.of(context);
    final navigator = Navigator.of(context);
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.kgHomeUnsavedTitle),
        content: Text(l10n.kgHomeUnsavedBody),
        actions: [
          TextButton(
            key: const ValueKey('kg_assess_discard'),
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(l10n.kgHomeDiscard),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.kgHomeAssessSave),
          ),
        ],
      ),
    );
    if (save == null || !mounted) return;
    if (save && !await _save()) return;
    if (!save) setState(() => _chosen = Map.of(_saved));
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final dirty = _changes.isNotEmpty;
    final week = widget.view.week;

    return PopScope(
      canPop: !dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leaveWithChanges());
      },
      child: Scaffold(
        appBar: AppBar(title: Text(l10n.kgHomeChecklist)),
        body: _items.isEmpty
            ? KgPaperEmptyNote(
                glyph: BrandIcon.openBook,
                text: l10n.kgHomeAssessEmpty,
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  if (week.title != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: Dt.s8),
                      child: ContentText(
                        week.title!,
                        style: TextStyle(color: c.textSecondary, height: 1.5),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: Dt.s12),
                    child: Text(
                      l10n.kgHomeAssessIntro,
                      style: TextStyle(
                        color: c.ink,
                        fontSize: 13.5,
                        height: 1.6,
                      ),
                    ),
                  ),
                  for (final item in _items)
                    _ItemCard(
                      key: ValueKey('kg_item_${item.id}'),
                      item: item,
                      mark: _chosen[item.id],
                      onChoose: (mark) => _choose(item.id, mark),
                    ),
                ],
              ),
        bottomNavigationBar: _items.isEmpty
            ? null
            : SafeArea(
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
                  key: const ValueKey('kg_assess_save'),
                  onPressed: dirty && !_busy ? _save : null,
                  child: Text(l10n.kgHomeAssessSave),
                ),
              ),
      ),
    );
  }
}

/// One line of the check-list with its three-way choice.
class _ItemCard extends StatelessWidget {
  const _ItemCard({
    super.key,
    required this.item,
    required this.mark,
    required this.onChoose,
  });

  final KgAssessmentItem item;
  final KgMark? mark;
  final void Function(KgMark? mark) onChoose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KgPaperCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              KgStrandPaperBadge(strand: item.strand, size: 28),
              KgPill(kgStrandLabel(l10n, item.strand), strong: true),
            ],
          ),
          const SizedBox(height: Dt.s8),
          ContentText(item.text),
          const SizedBox(height: Dt.s8),
          // Chips, not a segmented bar: three words side by side do not fit
          // at 200% text, and chips wrap. The tick on the chosen one means
          // the choice never rests on colour alone.
          Wrap(
            spacing: Dt.s8,
            runSpacing: Dt.s4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final m in KgMark.values)
                ChoiceChip(
                  key: ValueKey('kg_mark_${item.id}_${m.wire}'),
                  label: Text(kgMarkLabel(l10n, m)),
                  selected: mark == m,
                  onSelected: (_) => onChoose(m),
                ),
              if (mark != null)
                TextButton(
                  key: ValueKey('kg_mark_${item.id}_clear'),
                  onPressed: () => onChoose(null),
                  child: Text(l10n.kgHomeMarkClear),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
