/// «نور والقناديل» native declarative A2UI 1.0 component catalog.
///
/// Renders strictly allowlisted interactive parenting and Quran-practice cards
/// (`ActionablePlanCard`, `SurahPracticeCard`, `ComparisonActivityCard`) using
/// solid offset paper-cut shadows and WCAG AA-compliant tokens from
/// [AppPalette], with zero faces or personified artwork and zero dynamic code.
library;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_palette.dart';
import 'a2ui_protocol.dart';

typedef A2uiActionCallback = void Function(A2uiActionEnvelope envelope);
typedef A2uiDataUpdateCallback =
    void Function(String surfaceId, String path, Object? value);
typedef A2uiOpenTasmeeCallback =
    void Function(int surah, int fromAyah, int toAyah, String mode);

/// Renders an allowlisted [A2uiComponentDef] inside a surface.
class NoorA2uiComponentWidget extends StatelessWidget {
  final String surfaceId;
  final A2uiComponentDef def;
  final Map<String, dynamic> dataModel;
  final A2uiDataUpdateCallback onUpdatePath;
  final A2uiActionCallback? onAction;
  final A2uiOpenTasmeeCallback? onOpenTasmee;

  const NoorA2uiComponentWidget({
    super.key,
    required this.surfaceId,
    required this.def,
    required this.dataModel,
    required this.onUpdatePath,
    this.onAction,
    this.onOpenTasmee,
  });

  @override
  Widget build(BuildContext context) {
    final resolved =
        resolveA2uiBinding(def.props, dataModel) as Map<String, dynamic>? ??
        const <String, dynamic>{};

    return switch (def.component) {
      'ActionablePlanCard' => ActionablePlanCard(
        surfaceId: surfaceId,
        componentId: def.id,
        props: resolved,
        onToggleStep: (index, nextVal) =>
            onUpdatePath(surfaceId, '/plan/checked/$index', nextVal),
        onAction: onAction,
      ),
      'SurahPracticeCard' => SurahPracticeCard(
        surfaceId: surfaceId,
        componentId: def.id,
        props: resolved,
        onOpenTasmee: onOpenTasmee,
      ),
      'ComparisonActivityCard' => ComparisonActivityCard(
        surfaceId: surfaceId,
        componentId: def.id,
        props: resolved,
        onAction: onAction,
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

/// Interactive step-by-step parenting plan card with persistent check state.
class ActionablePlanCard extends StatefulWidget {
  final String surfaceId;
  final String componentId;
  final Map<String, dynamic> props;
  final void Function(int index, bool value) onToggleStep;
  final A2uiActionCallback? onAction;

  const ActionablePlanCard({
    super.key,
    required this.surfaceId,
    required this.componentId,
    required this.props,
    required this.onToggleStep,
    this.onAction,
  });

  @override
  State<ActionablePlanCard> createState() => _ActionablePlanCardState();
}

class _ActionablePlanCardState extends State<ActionablePlanCard> {
  bool _submitted = false;

  @override
  Widget build(BuildContext context) {
    final p = context.colors;
    final l10n = AppLocalizations.of(context);
    final isDark = p.isDark;

    final title = _asText(widget.props['title'], l10n.appTitle);
    final subtitle = _asText(widget.props['subtitle'], '');
    final steps = _asStringList(widget.props['steps']);
    final rawChecked = widget.props['checked'];
    final checked = <bool>[
      for (var i = 0; i < steps.length; i++)
        rawChecked is List && i < rawChecked.length && rawChecked[i] == true,
    ];
    final doneCount = checked.where((c) => c).length;
    final total = steps.length;

    final cardBg = isDark ? p.surfaceAlt : p.paperIvory;
    final border = isDark ? const Color(0xFF28473F) : const Color(0xFFD9C7A7);
    final shadowColor = isDark ? p.paperShadow : p.corner.cardShadow;
    final ink = isDark ? p.paperIvory : p.corner.ink;
    final subInk = isDark ? p.textSecondary : const Color(0xFF365951);
    final rowBg = isDark ? const Color(0xFF132420) : const Color(0xFFFFFBF2);

    return Container(
      key: ValueKey('a2ui-plan-${widget.surfaceId}'),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: shadowColor,
            offset: const Offset(0, 3),
            blurRadius: 0,
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: p.paperGold,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.checklist_rounded,
                  size: 18,
                  color: p.corner.onGold,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        height: 1.35,
                      ),
                    ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: subInk,
                          fontSize: 12.5,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: p.paperGold,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  l10n.a2uiPlanProgress(doneCount, total),
                  style: TextStyle(
                    color: p.corner.onGold,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : doneCount / total,
              minHeight: 6,
              backgroundColor: isDark
                  ? const Color(0xFF0E1B18)
                  : const Color(0xFFE7DBC3),
              valueColor: AlwaysStoppedAnimation<Color>(
                doneCount == total && total > 0 ? p.success : p.paperGold,
              ),
            ),
          ),
          const SizedBox(height: 10),
          for (var i = 0; i < steps.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Material(
              color: rowBg,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                key: ValueKey('a2ui-plan-step-$i'),
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  if (_submitted) setState(() => _submitted = false);
                  widget.onToggleStep(i, !checked[i]);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 9,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        checked[i]
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 20,
                        color: checked[i] ? p.successText : subInk,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          steps[i],
                          style: TextStyle(
                            color: ink,
                            fontSize: 13.5,
                            height: 1.45,
                            decoration: checked[i]
                                ? TextDecoration.lineThrough
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (widget.onAction != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const ValueKey('a2ui-plan-submit'),
                onPressed: _submitted
                    ? null
                    : () {
                        setState(() => _submitted = true);
                        final isAr =
                            Localizations.localeOf(context).languageCode ==
                            'ar';
                        final completedSteps = [
                          for (var i = 0; i < steps.length; i++)
                            if (checked[i]) steps[i],
                        ];
                        final userMsg = isAr
                            ? 'أتممت $doneCount من $total خطوات من «$title»${completedSteps.isNotEmpty ? ': ${completedSteps.join("، ")}' : ''}. ما الخطوة التالية؟'
                            : 'I completed $doneCount of $total steps in "$title". What should we focus on next?';
                        widget.onAction!(
                          A2uiActionEnvelope(
                            name: 'plan_progress_submit',
                            surfaceId: widget.surfaceId,
                            sourceComponentId: widget.componentId,
                            timestamp: DateTime.now(),
                            context: {
                              'title': title,
                              'steps': steps,
                              'checked': checked,
                            },
                            userMessage: userMsg,
                          ),
                        );
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: p.primary,
                  foregroundColor: p.onPrimary,
                  disabledBackgroundColor: p.track,
                  disabledForegroundColor: p.textSecondary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: Icon(
                  _submitted ? Icons.done_all_rounded : Icons.send_rounded,
                  size: 17,
                ),
                label: Text(
                  _submitted ? l10n.a2uiPlanSubmitted : l10n.a2uiPlanSubmit,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Paper-cut emerald & lantern-gold card linking 1-tap into offline Tasmee.
class SurahPracticeCard extends StatelessWidget {
  final String surfaceId;
  final String componentId;
  final Map<String, dynamic> props;
  final A2uiOpenTasmeeCallback? onOpenTasmee;

  const SurahPracticeCard({
    super.key,
    required this.surfaceId,
    required this.componentId,
    required this.props,
    this.onOpenTasmee,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.colors;
    final l10n = AppLocalizations.of(context);
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    final surah = (props['surah'] as num?)?.toInt() ?? 1;
    final fromAyah = (props['fromAyah'] as num?)?.toInt() ?? 1;
    final toAyah = (props['toAyah'] as num?)?.toInt() ?? 7;
    final arName = _asText(props['surahNameAr'], '');
    final enName = _asText(props['surahNameEn'], '');
    final displaySurah = isAr
        ? (arName.isNotEmpty ? arName : enName)
        : (enName.isNotEmpty ? enName : arName);
    final mode = _asText(props['mode'], 'baraemKg');
    final tip = _asText(props['tip'], '');
    final modeLabel = mode == 'baraemKg'
        ? l10n.a2uiSurahModeBaraem
        : l10n.a2uiSurahModeItqan;

    // Deep paper-cut emerald surface keeps high WCAG AA contrast with ivory in both modes.
    final cardBg = p.isDark ? p.paperShadow : const Color(0xFF0D5E51);
    final shadowColor = p.isDark
        ? const Color(0xFF021410)
        : const Color(0xFF073B33);
    final ivory = p.paperIvory;

    return Container(
      key: ValueKey('a2ui-surah-$surah'),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: p.paperGold.withValues(alpha: 0.55),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: shadowColor,
            offset: const Offset(0, 3),
            blurRadius: 0,
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: p.paperGold,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.menu_book_rounded,
                  size: 18,
                  color: p.corner.onGold,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displaySurah,
                      style: TextStyle(
                        color: ivory,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      l10n.a2uiSurahAyatRange(fromAyah, toAyah),
                      style: TextStyle(
                        color: ivory.withValues(alpha: 0.9),
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF06372F),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: p.paperGold.withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.offline_pin_outlined,
                      size: 13,
                      color: p.paperGold,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      l10n.a2uiSurahOfflineBadge,
                      style: TextStyle(
                        color: ivory,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF06372F),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                modeLabel,
                style: TextStyle(
                  color: p.paperGold,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          if (tip.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              tip,
              style: TextStyle(
                color: ivory.withValues(alpha: 0.94),
                fontSize: 13,
                height: 1.45,
              ),
            ),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: ValueKey('a2ui-surah-start-$surah'),
              onPressed: onOpenTasmee == null
                  ? null
                  : () => onOpenTasmee!(surah, fromAyah, toAyah, mode),
              style: FilledButton.styleFrom(
                backgroundColor: p.paperGold,
                foregroundColor: p.corner.onGold,
                disabledBackgroundColor: p.paperGold.withValues(alpha: 0.55),
                disabledForegroundColor: p.corner.onGold,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              icon: const Icon(Icons.mic_rounded, size: 18),
              label: Text(
                l10n.a2uiSurahStartBtn,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dual-mode card rendering either Avoid/Try comparisons or a KG Home activity.
class ComparisonActivityCard extends StatefulWidget {
  final String surfaceId;
  final String componentId;
  final Map<String, dynamic> props;
  final A2uiActionCallback? onAction;

  const ComparisonActivityCard({
    super.key,
    required this.surfaceId,
    required this.componentId,
    required this.props,
    this.onAction,
  });

  @override
  State<ComparisonActivityCard> createState() => _ComparisonActivityCardState();
}

class _ComparisonActivityCardState extends State<ComparisonActivityCard> {
  bool _actionSent = false;

  @override
  Widget build(BuildContext context) {
    final p = context.colors;
    final l10n = AppLocalizations.of(context);
    final isDark = p.isDark;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';

    final variant = _asText(widget.props['variant'], 'comparison');
    final title = _asText(widget.props['title'], '');
    final ageLabel = _asText(widget.props['ageLabel'], '');
    final duration = _asText(widget.props['duration'], '');

    final cardBg = isDark ? p.surfaceAlt : p.paperIvory;
    final border = isDark ? const Color(0xFF28473F) : const Color(0xFFD9C7A7);
    final shadowColor = isDark ? p.paperShadow : p.corner.cardShadow;
    final ink = isDark ? p.paperIvory : p.corner.ink;

    return Container(
      key: ValueKey('a2ui-comp-${widget.surfaceId}'),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: border, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: shadowColor,
            offset: const Offset(0, 3),
            blurRadius: 0,
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: variant == 'kg_activity'
                      ? p.paperGold
                      : (isDark ? p.dangerBg : p.corner.sky),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  variant == 'kg_activity'
                      ? Icons.extension_rounded
                      : Icons.compare_arrows_rounded,
                  size: 18,
                  color: variant == 'kg_activity'
                      ? p.corner.onGold
                      : (isDark ? p.dangerFg : const Color(0xFF5D1D14)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          if (ageLabel.isNotEmpty || duration.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (ageLabel.isNotEmpty) _chip(p, ageLabel),
                if (duration.isNotEmpty) _chip(p, duration),
              ],
            ),
          ],
          const SizedBox(height: 10),
          if (variant == 'kg_activity')
            ..._buildKgSteps(p, ink)
          else
            ..._buildComparisonRows(p, l10n),
          if (widget.onAction != null) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: ValueKey('a2ui-comp-action-$variant'),
                onPressed: _actionSent
                    ? null
                    : () {
                        setState(() => _actionSent = true);
                        final isKg = variant == 'kg_activity';
                        final actionName = isKg
                            ? 'activity_completed'
                            : 'ask_variant';
                        final userMsg = isKg
                            ? (isAr
                                  ? 'جرّبنا نشاط «$title» مع طفلنا، اقترح لنا الخطوة التالية.'
                                  : 'We finished the activity "$title". Suggest our next step.')
                            : (isAr
                                  ? 'اقترح بديلًا عمليًا آخر مناسبًا لعمر طفلنا حول «$title».'
                                  : 'Suggest another practical alternative suited to our child for "$title".');
                        widget.onAction!(
                          A2uiActionEnvelope(
                            name: actionName,
                            surfaceId: widget.surfaceId,
                            sourceComponentId: widget.componentId,
                            timestamp: DateTime.now(),
                            context: {'variant': variant, 'title': title},
                            userMessage: userMsg,
                          ),
                        );
                      },
                style: FilledButton.styleFrom(
                  backgroundColor: variant == 'kg_activity'
                      ? p.paperGold
                      : p.primary,
                  foregroundColor: variant == 'kg_activity'
                      ? p.corner.onGold
                      : p.onPrimary,
                  disabledBackgroundColor: p.track,
                  disabledForegroundColor: p.textSecondary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: Icon(
                  variant == 'kg_activity'
                      ? Icons.check_rounded
                      : Icons.auto_awesome_rounded,
                  size: 17,
                ),
                label: Text(
                  variant == 'kg_activity'
                      ? l10n.a2uiActivityDoneBtn
                      : l10n.a2uiCompareAltBtn,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(AppPalette p, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: p.paperGold,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: p.corner.onGold,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  List<Widget> _buildKgSteps(AppPalette p, Color ink) {
    final steps = _asStringList(widget.props['steps']);
    final stepBg = p.isDark
        ? const Color(0xFF132420)
        : const Color(0xFFFFFBF2);
    return [
      for (var i = 0; i < steps.length; i++) ...[
        if (i > 0) const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: stepBg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: p.paperGold,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${i + 1}',
                  style: TextStyle(
                    color: p.corner.onGold,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  steps[i],
                  style: TextStyle(color: ink, fontSize: 13.5, height: 1.45),
                ),
              ),
            ],
          ),
        ),
      ],
    ];
  }

  List<Widget> _buildComparisonRows(AppPalette p, AppLocalizations l10n) {
    final rawRows = widget.props['rows'];
    if (rawRows is! List) return const [];
    final tryBg = p.isDark ? const Color(0xFF0B2D25) : const Color(0xFFE7F5F1);
    final widgets = <Widget>[];
    for (var i = 0; i < rawRows.length; i++) {
      final item = rawRows[i];
      if (item is! Map) continue;
      final avoid = _asText(item['avoid'], '');
      final tryInstead = _asText(item['tryInstead'], '');
      if (avoid.isEmpty && tryInstead.isEmpty) continue;
      if (widgets.isNotEmpty) widgets.add(const SizedBox(height: 8));
      widgets.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.dangerBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: p.isDark ? const Color(0xFF7F1D1D) : p.corner.sky,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.close_rounded,
                          size: 14,
                          color: p.dangerFg,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            l10n.a2uiCompareAvoid,
                            style: TextStyle(
                              color: p.dangerFg,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      avoid,
                      style: TextStyle(
                        color: p.dangerFg,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: tryBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: p.successText.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: p.successText,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            l10n.a2uiCompareTry,
                            style: TextStyle(
                              color: p.successText,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tryInstead,
                      style: TextStyle(
                        color: p.successText,
                        fontSize: 12.5,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        ),
      );
    }
    return widgets;
  }
}

String _asText(Object? raw, String fallback) {
  if (raw is String && raw.trim().isNotEmpty) return raw.trim();
  return fallback;
}

List<String> _asStringList(Object? raw) {
  if (raw is! List) return const [];
  return [
    for (final item in raw)
      if (item != null && '$item'.trim().isNotEmpty) '$item'.trim(),
  ];
}
