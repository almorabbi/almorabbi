/// «لوحة المكعبات والحصى الورقية التفاعلية» (Pillar 3) — zero-asset procedural
/// tactile math co-play studio for «روضة البيت».
///
/// Adapts automatically to `week.mathFocus?.id` (or the segment/week title when
/// `focus.math` is omitted) across three paper-cut interactive modes:
///   Mode A (`pebbleFrame`): 5-frame, 10-frame, or 20-frame wooden paper board
///     with dual-color pebbles (emerald & gold for number bonds/addition),
///     spring bounce respecting `reduceMotion`, large numeral card, and a warm
///     gold star seal when reaching the week's target count.
///   Mode B (`shapes`): Cut-paper 2D & 3D geometric shapes that highlight their
///     sides and golden vertices on tap.
///   Mode C (`pattern` / `trays`): Interactive paper pattern strip (`AB`,
///     `AAB`, `ABC`) or dual sorting/comparison trays (`Tray A` vs `Tray B`).
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/haptics.dart';
import '../../../core/motion.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../../tools/data/hijri_date.dart' show arabicDigits;
import '../data/kg_home_models.dart';
import 'kg_paper_diorama.dart';

enum KgMathStudioMode { pebbleFrame, shapes, pattern, trays }

enum KgPaperShapeKind {
  circle,
  square,
  triangle,
  rectangle,
  cube,
  sphere,
  cylinder,
  cone,
}

class KgMathTopicSpec {
  const KgMathTopicSpec({
    required this.mode,
    this.frameSlots = 10,
    this.targetCount,
    this.shapes = const [],
    this.patternSequence = const [],
    this.patternAnswer = 0,
  });

  final KgMathStudioMode mode;
  final int frameSlots;
  final int? targetCount;
  final List<KgPaperShapeKind> shapes;
  final List<int> patternSequence;
  final int patternAnswer;

  static KgMathTopicSpec resolve({
    KgMathFocus? focus,
    String? segmentTitle,
    String? weekTitle,
  }) {
    final id = (focus?.id ?? '').trim().toLowerCase();
    final combinedTitle = [
      focus?.title ?? '',
      segmentTitle ?? '',
      weekTitle ?? '',
    ].join(' ');

    // 1. Mode B: Paper Shapes Explorer (`shapes_*`)
    if (id.startsWith('shapes_') ||
        combinedTitle.contains('الدائرة') ||
        combinedTitle.contains('المثلث') ||
        combinedTitle.contains('المجسّمات') ||
        combinedTitle.contains('صفات الأشكال')) {
      if (id == 'shapes_circle_square' ||
          (combinedTitle.contains('الدائرة') &&
              !combinedTitle.contains('المثلث'))) {
        return const KgMathTopicSpec(
          mode: KgMathStudioMode.shapes,
          shapes: [KgPaperShapeKind.circle, KgPaperShapeKind.square],
        );
      }
      if (id == 'shapes_triangle_rect' ||
          (combinedTitle.contains('المثلث') &&
              !combinedTitle.contains('الدائرة'))) {
        return const KgMathTopicSpec(
          mode: KgMathStudioMode.shapes,
          shapes: [KgPaperShapeKind.triangle, KgPaperShapeKind.rectangle],
        );
      }
      if (id == 'shapes_3d' || combinedTitle.contains('المجسّمات')) {
        return const KgMathTopicSpec(
          mode: KgMathStudioMode.shapes,
          shapes: [
            KgPaperShapeKind.cube,
            KgPaperShapeKind.sphere,
            KgPaperShapeKind.cylinder,
            KgPaperShapeKind.cone,
          ],
        );
      }
      return const KgMathTopicSpec(
        mode: KgMathStudioMode.shapes,
        shapes: [
          KgPaperShapeKind.circle,
          KgPaperShapeKind.triangle,
          KgPaperShapeKind.square,
          KgPaperShapeKind.rectangle,
        ],
      );
    }

    // 2. Mode C1: Pattern Trays (`pattern_*`)
    if (id.startsWith('pattern_') ||
        combinedTitle.contains('النمط') ||
        combinedTitle.contains('أنماط')) {
      if (id == 'pattern_aab' || combinedTitle.contains('أ أ ب')) {
        return const KgMathTopicSpec(
          mode: KgMathStudioMode.pattern,
          patternSequence: [0, 0, 1, 0, 0],
          patternAnswer: 1,
        );
      }
      if (id == 'pattern_abc' || combinedTitle.contains('ثلاثية')) {
        return const KgMathTopicSpec(
          mode: KgMathStudioMode.pattern,
          patternSequence: [0, 1, 2, 0, 1],
          patternAnswer: 2,
        );
      }
      return const KgMathTopicSpec(
        mode: KgMathStudioMode.pattern,
        patternSequence: [0, 1, 0, 1, 0],
        patternAnswer: 1,
      );
    }

    // 3. Mode C2: Sorting & Comparison Trays
    if (id.startsWith('sort_') ||
        id.startsWith('compare_') ||
        id.startsWith('more_less_') ||
        id.startsWith('weight_') ||
        id == 'length' ||
        id == 'halves' ||
        id.startsWith('data_') ||
        id.startsWith('measure_') ||
        combinedTitle.contains('التصنيف') ||
        combinedTitle.contains('المقارنة') ||
        combinedTitle.contains('أكثر وأقل') ||
        combinedTitle.contains('ثقيل وخفيف') ||
        combinedTitle.contains('النصف')) {
      return const KgMathTopicSpec(mode: KgMathStudioMode.trays);
    }

    // 4. Mode A: 5 / 10 / 20-Frame Pebble Board
    final target = _extractTargetNumber(id, combinedTitle);
    final slots = switch (target) {
      null => 10,
      <= 5 => 5,
      <= 10 => 10,
      _ => 20,
    };
    return KgMathTopicSpec(
      mode: KgMathStudioMode.pebbleFrame,
      frameSlots: slots,
      targetCount: target,
    );
  }

  static int? _extractTargetNumber(String id, String title) {
    // Explicit curriculum IDs first
    const exactById = <String, int>{
      'num_0': 0,
      'num_1_2': 2,
      'num_3': 3,
      'num_4': 4,
      'num_5': 5,
      'bonds_5': 5,
      'compose_5': 5,
      'add_within_5': 5,
      'sub_within_5': 5,
      'fluency_5': 5,
      'match_one_to_one': 5,
      'num_6': 6,
      'num_7': 7,
      'bonds_6_7': 7,
      'num_8': 8,
      'num_9': 9,
      'bonds_8_9': 9,
      'num_10': 10,
      'bonds_10': 10,
      'count_match_10': 10,
      'add_within_10': 10,
      'sub_within_10': 10,
      'doubles': 10,
      'one_more_less': 10,
      'order_1_10': 10,
      'review_0_10': 10,
      'missing_addend': 10,
      'word_problems': 10,
      'problem_solving': 10,
      'num_11_13': 13,
      'num_14_16': 16,
      'num_17_20': 20,
      'count_to_20': 20,
      'number_line_20': 20,
      'skip_count': 20,
      'count_to_50': 20,
      'count_to_100': 20,
    };
    if (exactById.containsKey(id)) return exactById[id];

    // Fallback parsing from Arabic/ASCII numerals in the title (e.g. 'العددان ١ و٢')
    final normalized = _normalizeArabicDigits(title);
    final matches = RegExp(r'\d+')
        .allMatches(normalized)
        .map((m) => int.tryParse(m.group(0)!))
        .whereType<int>()
        .where((n) => n >= 0 && n <= 20)
        .toList();
    if (matches.isNotEmpty) {
      return matches.reduce(math.max);
    }
    return 5;
  }

  static String _normalizeArabicDigits(String input) {
    final buf = StringBuffer();
    for (final code in input.runes) {
      if (code >= 0x0660 && code <= 0x0669) {
        buf.write(code - 0x0660);
      } else {
        buf.writeCharCode(code);
      }
    }
    return buf.toString();
  }
}

// ── Main Widget: KgTactileMathStudio ────────────────────────────────────────

class KgTactileMathStudio extends StatefulWidget {
  const KgTactileMathStudio({
    super.key,
    this.mathFocus,
    this.segmentTitle,
    this.weekTitle,
    this.compact = false,
  });

  final KgMathFocus? mathFocus;
  final String? segmentTitle;
  final String? weekTitle;
  final bool compact;

  @override
  State<KgTactileMathStudio> createState() => _KgTactileMathStudioState();
}

class _KgTactileMathStudioState extends State<KgTactileMathStudio> {
  /// Slot index -> pebble color group (`1` = emerald, `2` = gold). Absent = empty.
  final Map<int, int> _pebbles = {};
  int _activePebbleTone = 1;

  int _selectedShape = 0;
  int _patternChoice = 0;

  int _trayRightCount = 2;
  int _trayLeftCount = 1;

  late KgMathTopicSpec _spec = _resolveSpec();

  KgMathTopicSpec _resolveSpec() => KgMathTopicSpec.resolve(
    focus: widget.mathFocus,
    segmentTitle: widget.segmentTitle,
    weekTitle: widget.weekTitle,
  );

  @override
  void didUpdateWidget(covariant KgTactileMathStudio oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mathFocus?.id != widget.mathFocus?.id ||
        oldWidget.segmentTitle != widget.segmentTitle ||
        oldWidget.weekTitle != widget.weekTitle) {
      setState(() {
        _spec = _resolveSpec();
        _resetState(silent: true);
      });
    }
  }

  void _resetState({bool silent = false}) {
    if (!silent) unawaited(Haptics.selection());
    setState(() {
      _pebbles.clear();
      _activePebbleTone = 1;
      _selectedShape = 0;
      _patternChoice = 0;
      _trayRightCount = 0;
      _trayLeftCount = 0;
    });
  }

  String _fmtNum(BuildContext context, int n) =>
      Localizations.localeOf(context).languageCode == 'ar'
      ? arabicDigits(n)
      : '$n';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;

    final (String heading, String hint) = switch (_spec.mode) {
      KgMathStudioMode.pebbleFrame => (
        l10n.kgAtelierMathBoardTitle,
        l10n.kgAtelierMathPebbleHint,
      ),
      KgMathStudioMode.shapes => (
        l10n.kgAtelierMathShapesTitle,
        l10n.kgAtelierMathShapesHint,
      ),
      KgMathStudioMode.pattern => (
        l10n.kgAtelierMathPatternTitle,
        l10n.kgAtelierMathPatternHint,
      ),
      KgMathStudioMode.trays => (
        l10n.kgAtelierMathTraysTitle,
        l10n.kgAtelierMathTraysHint,
      ),
    };

    return Padding(
      padding: const EdgeInsets.only(top: Dt.s12),
      child: KgPaperCard(
        key: const ValueKey('kg_math_studio'),
        fill: c.surfaceAlt,
        borderColor: kPaperGold.withValues(alpha: .65),
        padding: const EdgeInsets.all(Dt.s12),
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const KgStrandPaperBadge(strand: KgStrand.math, size: 28),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    heading,
                    style: TextStyle(
                      color: c.ink,
                      fontWeight: FontWeight.w800,
                      fontSize: 14.5,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              hint,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 10),
            switch (_spec.mode) {
              KgMathStudioMode.pebbleFrame => _buildPebbleFrame(context),
              KgMathStudioMode.shapes => _buildShapesExplorer(context),
              KgMathStudioMode.pattern => _buildPatternStrip(context),
              KgMathStudioMode.trays => _buildComparisonTrays(context),
            },
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_spec.mode == KgMathStudioMode.pebbleFrame)
                  FilledButton.tonalIcon(
                    key: const ValueKey('kg_math_color_toggle'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(Dt.minTouch, Dt.minTouch),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    onPressed: () {
                      unawaited(Haptics.selection());
                      setState(
                        () => _activePebbleTone = _activePebbleTone == 1 ? 2 : 1,
                      );
                    },
                    icon: Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: _activePebbleTone == 1
                            ? kPaperHillFar
                            : kPaperGold,
                        border: Border.all(color: kPaperInk, width: 1.2),
                      ),
                    ),
                    label: Text(l10n.kgAtelierMathColorToggle),
                  ),
                OutlinedButton.icon(
                  key: const ValueKey('kg_math_reset'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(Dt.minTouch, Dt.minTouch),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  onPressed: _resetState,
                  icon: const Icon(Icons.refresh_rounded, size: 17),
                  label: Text(l10n.kgAtelierMathReset),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Mode A: 5 / 10 / 20-Frame Pebble Board ────────────────────────────────

  Widget _buildPebbleFrame(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final slots = _spec.frameSlots;
    final total = _pebbles.length;
    final emeraldCount = _pebbles.values.where((v) => v == 1).length;
    final goldCount = _pebbles.values.where((v) => v == 2).length;
    final reachedTarget =
        _spec.targetCount != null && total == _spec.targetCount;

    final woodBg = c.isDark
        ? const Color(0xFF3E2D1C)
        : const Color(0xFFDAB486);
    final woodBorder = c.isDark
        ? const Color(0xFF5D442B)
        : const Color(0xFF9E703F);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Live numeral display + visual part-whole equation when both colors sit on the board
        Container(
          key: const ValueKey('kg_math_number_card'),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: reachedTarget
                ? kPaperGold.withValues(alpha: c.isDark ? .20 : .26)
                : c.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: reachedTarget ? kPaperGold : c.track,
              width: reachedTarget ? 2.0 : 1.2,
            ),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _fmtNum(context, total),
                    style: TextStyle(
                      color: c.primary,
                      fontSize: 30,
                      fontWeight: FontWeight.w900,
                      height: 1.15,
                    ),
                  ),
                  if (emeraldCount > 0 && goldCount > 0) ...[
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: c.surfaceAlt,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${_fmtNum(context, emeraldCount)} + ${_fmtNum(context, goldCount)} = ${_fmtNum(context, total)}',
                        style: TextStyle(
                          color: c.ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 13.5,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (reachedTarget)
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Row(
                    key: const ValueKey('kg_math_target_badge'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ExcludeSemantics(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CustomPaint(
                            painter: _MiniStarPainter(shadow: c.paperShadow),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          l10n.kgAtelierMathTargetReached,
                          style: TextStyle(
                            color: c.ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // Wooden 5-column ten/twenty-frame board (pure Row/Column, zero nested Scrollable)
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: woodBg,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: woodBorder, width: 1.8),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var row = 0; row < (slots / 5).ceil(); row++) ...[
                if (row > 0) const SizedBox(height: 6),
                Row(
                  children: [
                    for (var col = 0; col < 5; col++) ...[
                      if (col > 0) const SizedBox(width: 6),
                      Expanded(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minHeight: Dt.minTouchChild,
                          ),
                          child: _buildPebbleCell(
                            context,
                            row * 5 + col,
                            slots,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPebbleCell(BuildContext context, int index, int slots) {
    if (index >= slots) return const SizedBox.shrink();
    final c = context.colors;
    final tone = _pebbles[index];
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final cellLabel = isAr
        ? 'خانة الحصى ${_fmtNum(context, index + 1)}'
        : 'Pebble slot ${index + 1}';

    void togglePebble() {
      unawaited(Haptics.woodSettle());
      setState(() {
        if (_pebbles.containsKey(index)) {
          _pebbles.remove(index);
        } else {
          _pebbles[index] = _activePebbleTone;
        }
      });
    }

    return FocusableActionDetector(
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            togglePebble();
            return null;
          },
        ),
      },
      child: Semantics(
        container: true,
        button: true,
        selected: tone != null,
        label: cellLabel,
        onTap: togglePebble,
        child: GestureDetector(
          key: ValueKey('kg_math_slot_$index'),
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: togglePebble,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: Dt.minTouch,
              minHeight: Dt.minTouchChild,
            ),
            child: ExcludeSemantics(
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(end: tone != null ? 1.0 : 0.0),
                duration: reduceMotion(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 240),
                curve: Curves.easeOutBack,
                builder: (context, scale, _) => CustomPaint(
                  painter: _PebbleSlotPainter(
                    pebbleScale: scale.clamp(0.0, 1.18),
                    tone: tone ?? _activePebbleTone,
                    isDark: c.isDark,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ── Mode B: Paper Shapes Explorer ─────────────────────────────────────────

  Widget _buildShapesExplorer(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final shapes = _spec.shapes;
    final activeIdx = _selectedShape.clamp(0, shapes.length - 1);
    final activeShape = shapes[activeIdx];

    String shapeName(KgPaperShapeKind k) => switch (k) {
      KgPaperShapeKind.circle => l10n.kgAtelierMathShapeCircle,
      KgPaperShapeKind.square => l10n.kgAtelierMathShapeSquare,
      KgPaperShapeKind.triangle => l10n.kgAtelierMathShapeTriangle,
      KgPaperShapeKind.rectangle => l10n.kgAtelierMathShapeRect,
      KgPaperShapeKind.cube => l10n.kgAtelierMathShapeCube,
      KgPaperShapeKind.sphere => l10n.kgAtelierMathShapeSphere,
      KgPaperShapeKind.cylinder => l10n.kgAtelierMathShapeCylinder,
      KgPaperShapeKind.cone => l10n.kgAtelierMathShapeCone,
    };

    String shapeMeta(KgPaperShapeKind k) => switch (k) {
      KgPaperShapeKind.circle => l10n.kgAtelierMathSmoothRound,
      KgPaperShapeKind.triangle => l10n.kgAtelierMathSidesCorners(
        _fmtNum(context, 3),
        _fmtNum(context, 3),
      ),
      KgPaperShapeKind.square || KgPaperShapeKind.rectangle =>
        l10n.kgAtelierMathSidesCorners(
          _fmtNum(context, 4),
          _fmtNum(context, 4),
        ),
      _ => l10n.kgAtelierMathSolid3d,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < shapes.length; i++)
              FocusableActionDetector(
                shortcuts: const <ShortcutActivator, Intent>{
                  SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
                  SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
                },
                actions: <Type, Action<Intent>>{
                  ActivateIntent: CallbackAction<ActivateIntent>(
                    onInvoke: (_) {
                      unawaited(Haptics.woodSettle());
                      setState(() => _selectedShape = i);
                      return null;
                    },
                  ),
                },
                child: Semantics(
                  container: true,
                  button: true,
                  selected: activeIdx == i,
                  label: '${shapeName(shapes[i])} — ${shapeMeta(shapes[i])}',
                  excludeSemantics: true,
                  onTap: () {
                    unawaited(Haptics.woodSettle());
                    setState(() => _selectedShape = i);
                  },
                  child: GestureDetector(
                    key: ValueKey('kg_math_shape_$i'),
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: () {
                      unawaited(Haptics.woodSettle());
                      setState(() => _selectedShape = i);
                    },
                    child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: activeIdx == i ? 1.0 : 0.92),
                      duration: reduceMotion(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      curve: Curves.easeOutBack,
                      builder: (context, s, _) => Transform.scale(
                        scale: s,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(
                            minWidth: 112,
                            minHeight: Dt.minTouchChild,
                          ),
                          child: Container(
                            width: 112,
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: c.surface,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: activeIdx == i ? kPaperGold : c.track,
                                width: activeIdx == i ? 2.2 : 1.2,
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ExcludeSemantics(
                                  child: SizedBox(
                                    width: 72,
                                    height: 72,
                                    child: CustomPaint(
                                      painter: _PaperShapeCutoutPainter(
                                        kind: shapes[i],
                                        active: activeIdx == i,
                                        shadow: c.paperShadow,
                                        arabicNumbers:
                                            Localizations.localeOf(
                                              context,
                                            ).languageCode ==
                                            'ar',
                                      ),
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  shapeName(shapes[i]),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: c.ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          key: const ValueKey('kg_math_shape_info'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: c.primary.withValues(alpha: .10),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            '${shapeName(activeShape)} — ${shapeMeta(activeShape)}',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.ink,
              fontWeight: FontWeight.w700,
              fontSize: 13,
              height: 1.4,
            ),
          ),
        ),
      ],
    );
  }

  // ── Mode C1: Pattern Strip (`AB`, `AAB`, `ABC`) ───────────────────────────

  Widget _buildPatternStrip(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final matched = _patternChoice == _spec.patternAnswer;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: matched ? kPaperGold : c.track,
              width: matched ? 2.0 : 1.2,
            ),
          ),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final token in _spec.patternSequence)
                Semantics(
                  label: _patternPieceLabel(context, token),
                  child: ExcludeSemantics(
                    child: SizedBox(
                      width: 38,
                      height: 38,
                      child: CustomPaint(
                        painter: _PatternPiecePainter(
                          token: token,
                          shadow: c.paperShadow,
                          interactive: false,
                        ),
                      ),
                    ),
                  ),
                ),
              FocusableActionDetector(
                shortcuts: const <ShortcutActivator, Intent>{
                  SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
                  SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
                },
                actions: <Type, Action<Intent>>{
                  ActivateIntent: CallbackAction<ActivateIntent>(
                    onInvoke: (_) {
                      unawaited(Haptics.woodSettle());
                      setState(() => _patternChoice = (_patternChoice + 1) % 3);
                      return null;
                    },
                  ),
                },
                child: Semantics(
                  container: true,
                  button: true,
                  label: _patternSlotLabel(context),
                  value: _patternPieceLabel(context, _patternChoice),
                  onTap: () {
                    unawaited(Haptics.woodSettle());
                    setState(() => _patternChoice = (_patternChoice + 1) % 3);
                  },
                  child: GestureDetector(
                    key: const ValueKey('kg_math_pattern_slot'),
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTap: () {
                      unawaited(Haptics.woodSettle());
                      setState(() => _patternChoice = (_patternChoice + 1) % 3);
                    },
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minWidth: Dt.minTouchChild,
                        minHeight: Dt.minTouchChild,
                      ),
                      child: Container(
                        width: Dt.minTouchChild,
                        height: Dt.minTouchChild,
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: kPaperGold.withValues(alpha: .18),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: kPaperGold, width: 2),
                        ),
                        child: ExcludeSemantics(
                          child: CustomPaint(
                            painter: _PatternPiecePainter(
                              token: _patternChoice,
                              shadow: c.paperShadow,
                              interactive: true,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (matched) ...[
          const SizedBox(height: 8),
          Semantics(
            container: true,
            liveRegion: true,
            child: Row(
              key: const ValueKey('kg_math_pattern_matched'),
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ExcludeSemantics(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CustomPaint(
                      painter: _MiniStarPainter(shadow: c.paperShadow),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    l10n.kgAtelierMathPatternMatched,
                    style: TextStyle(
                      color: c.ink,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  String _patternPieceLabel(BuildContext context, int token) {
    final l10n = AppLocalizations.of(context);
    return switch (token % 3) {
      0 => l10n.kgAtelierMathShapeCircle,
      1 => l10n.kgAtelierMathShapeSquare,
      _ => l10n.kgAtelierMathShapeTriangle,
    };
  }

  String _patternSlotLabel(BuildContext context) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return isAr ? 'خانة إكمال النمط' : 'Pattern completion slot';
  }

  // ── Mode C2: Sorting & Comparison Trays ───────────────────────────────────

  Widget _buildComparisonTrays(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;

    final compareStatus = _trayRightCount == _trayLeftCount
        ? l10n.kgAtelierMathCompareEqual
        : (_trayRightCount > _trayLeftCount
              ? l10n.kgAtelierMathCompareMoreRight
              : l10n.kgAtelierMathCompareMoreLeft);

    Widget buildTray({
      required Key key,
      required String label,
      required int count,
      required int tone,
      required VoidCallback onTap,
    }) {
      return Expanded(
        child: FocusableActionDetector(
          shortcuts: const <ShortcutActivator, Intent>{
            SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
            SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          },
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                onTap();
                return null;
              },
            ),
          },
          child: Semantics(
            container: true,
            button: true,
            label: '$label: ${_fmtNum(context, count)}',
            excludeSemantics: true,
            onTap: onTap,
            child: GestureDetector(
              key: key,
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Dt.minTouchChild),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: c.surface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: c.primary.withValues(alpha: .35)),
                  ),
                  child: Column(
                    children: [
                      Text(
                        label,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontWeight: FontWeight.w700,
                          fontSize: 12.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _fmtNum(context, count),
                        style: TextStyle(
                          color: c.primary,
                          fontWeight: FontWeight.w900,
                          fontSize: 22,
                        ),
                      ),
                      const SizedBox(height: 6),
                      ExcludeSemantics(
                        child: SizedBox(
                          height: 76,
                          width: double.infinity,
                          child: CustomPaint(
                            painter: _SortingTrayBowlPainter(
                              count: count,
                              tone: tone,
                              isDark: c.isDark,
                            ),
                          ),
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

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            buildTray(
              key: const ValueKey('kg_math_tray_right'),
              label: l10n.kgAtelierMathTrayRight,
              count: _trayRightCount,
              tone: 1,
              onTap: () {
                unawaited(Haptics.woodSettle());
                setState(() => _trayRightCount = (_trayRightCount + 1) % 11);
              },
            ),
            const SizedBox(width: 10),
            buildTray(
              key: const ValueKey('kg_math_tray_left'),
              label: l10n.kgAtelierMathTrayLeft,
              count: _trayLeftCount,
              tone: 2,
              onTap: () {
                unawaited(Haptics.woodSettle());
                setState(() => _trayLeftCount = (_trayLeftCount + 1) % 11);
              },
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          key: const ValueKey('kg_math_compare_status'),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: kPaperGold.withValues(alpha: c.isDark ? .16 : .22),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            compareStatus,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.ink,
              fontWeight: FontWeight.w800,
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }
}

// ── CustomPainters for Math Modes ───────────────────────────────────────────

class _MiniStarPainter extends CustomPainter {
  const _MiniStarPainter({required this.shadow});
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    drawEightPointStar(
      canvas,
      Offset(size.width / 2, size.height / 2),
      size.width * 0.44,
      kPaperGold,
      shadow: shadow,
      shadowOffset: const Offset(1.2, 1.5),
    );
  }

  @override
  bool shouldRepaint(_MiniStarPainter old) => old.shadow != shadow;
}

class _PebbleSlotPainter extends CustomPainter {
  const _PebbleSlotPainter({
    required this.pebbleScale,
    required this.tone,
    required this.isDark,
  });

  final double pebbleScale;
  final int tone;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final slotRRect = RRect.fromRectAndRadius(rect, const Radius.circular(10));
    final recessed = isDark ? const Color(0xFF281D12) : kPaperIvory;
    final rim = isDark ? const Color(0xFF5A4028) : kPaperSandDark;

    canvas.drawRRect(slotRRect, Paint()..color = recessed);
    canvas.drawRRect(
      slotRRect,
      Paint()
        ..color = rim
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    if (pebbleScale <= 0.02) return;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) * 0.34) * pebbleScale;
    final fill = tone == 1 ? kPaperHillFar : kPaperGold;
    final highlight = tone == 1 ? kPaperSprout : kPaperIvory;

    // Solid offset paper pebble shadow
    canvas.drawCircle(
      center + const Offset(1.8, 2.4),
      radius,
      Paint()..color = kPaperHillNear,
    );
    canvas.drawCircle(center, radius, Paint()..color = fill);
    canvas.drawCircle(
      center - Offset(radius * 0.28, radius * 0.28),
      radius * 0.24,
      Paint()..color = highlight.withValues(alpha: .75),
    );
  }

  @override
  bool shouldRepaint(_PebbleSlotPainter old) =>
      old.pebbleScale != pebbleScale ||
      old.tone != tone ||
      old.isDark != isDark;
}

class _PaperShapeCutoutPainter extends CustomPainter {
  const _PaperShapeCutoutPainter({
    required this.kind,
    required this.active,
    required this.shadow,
    required this.arabicNumbers,
  });

  final KgPaperShapeKind kind;
  final bool active;
  final Color shadow;
  final bool arabicNumbers;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height / 2;

    void drawPolygon(List<Offset> pts, Color fill) {
      final path = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (var i = 1; i < pts.length; i++) {
        path.lineTo(pts[i].dx, pts[i].dy);
      }
      path.close();
      canvas.drawPath(path.shift(const Offset(2.2, 3.0)), Paint()..color = shadow);
      canvas.drawPath(path, Paint()..color = fill);

      if (active) {
        // Highlight golden vertices and number the sides!
        for (var i = 0; i < pts.length; i++) {
          final a = pts[i];
          final b = pts[(i + 1) % pts.length];
          final mid = Offset((a.dx + b.dx) / 2, (a.dy + b.dy) / 2);
          final numStr = arabicNumbers ? arabicDigits(i + 1) : '${i + 1}';
          final tp = TextPainter(
            text: TextSpan(
              text: numStr,
              style: const TextStyle(
                color: kPaperInk,
                fontSize: 10.5,
                fontWeight: FontWeight.w900,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          canvas.drawCircle(mid, 6.5, Paint()..color = kPaperIvory);
          tp.paint(canvas, Offset(mid.dx - tp.width / 2, mid.dy - tp.height / 2));
        }
        for (final pt in pts) {
          canvas.drawCircle(pt, 4.2, Paint()..color = kPaperGold);
        }
      }
    }

    switch (kind) {
      case KgPaperShapeKind.circle:
        canvas.drawCircle(
          Offset(cx + 2.2, cy + 3),
          24,
          Paint()..color = shadow,
        );
        canvas.drawCircle(Offset(cx, cy), 24, Paint()..color = kPaperCoral);
        if (active) {
          canvas.drawCircle(
            Offset(cx, cy),
            24,
            Paint()
              ..color = kPaperGold
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.4,
          );
        }

      case KgPaperShapeKind.square:
        drawPolygon([
          Offset(cx - 21, cy - 21),
          Offset(cx + 21, cy - 21),
          Offset(cx + 21, cy + 21),
          Offset(cx - 21, cy + 21),
        ], kPaperHillFar);

      case KgPaperShapeKind.triangle:
        drawPolygon([
          Offset(cx, cy - 23),
          Offset(cx + 23, cy + 20),
          Offset(cx - 23, cy + 20),
        ], kPaperGold);

      case KgPaperShapeKind.rectangle:
        drawPolygon([
          Offset(cx - 26, cy - 16),
          Offset(cx + 26, cy - 16),
          Offset(cx + 26, cy + 16),
          Offset(cx - 26, cy + 16),
        ], kPaperSprout);

      case KgPaperShapeKind.cube:
        // Isometric paper cube (3 faces)
        final front = Rect.fromLTWH(cx - 20, cy - 10, 26, 26);
        canvas.drawRect(front.shift(const Offset(2.5, 3)), Paint()..color = shadow);
        final top = Path()
          ..moveTo(cx - 20, cy - 10)
          ..lineTo(cx - 8, cy - 20)
          ..lineTo(cx + 18, cy - 20)
          ..lineTo(cx + 6, cy - 10)
          ..close();
        final side = Path()
          ..moveTo(cx + 6, cy - 10)
          ..lineTo(cx + 18, cy - 20)
          ..lineTo(cx + 18, cy + 6)
          ..lineTo(cx + 6, cy + 16)
          ..close();
        canvas.drawPath(top, Paint()..color = kPaperGold);
        canvas.drawPath(side, Paint()..color = kPaperHillMid);
        canvas.drawRect(front, Paint()..color = kPaperHillFar);

      case KgPaperShapeKind.sphere:
        canvas.drawCircle(Offset(cx + 2, cy + 3), 23, Paint()..color = shadow);
        canvas.drawCircle(Offset(cx, cy), 23, Paint()..color = kPaperCoral);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(cx, cy), width: 44, height: 14),
          Paint()
            ..color = kPaperIvory.withValues(alpha: .55)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );

      case KgPaperShapeKind.cylinder:
        final body = RRect.fromRectAndRadius(
          Rect.fromLTWH(cx - 18, cy - 16, 36, 34),
          const Radius.circular(8),
        );
        canvas.drawRRect(body.shift(const Offset(2, 3)), Paint()..color = shadow);
        canvas.drawRRect(body, Paint()..color = kPaperHillFar);
        canvas.drawOval(
          Rect.fromCenter(center: Offset(cx, cy - 14), width: 36, height: 11),
          Paint()..color = kPaperSprout,
        );

      case KgPaperShapeKind.cone:
        final cone = Path()
          ..moveTo(cx, cy - 23)
          ..lineTo(cx + 21, cy + 16)
          ..quadraticBezierTo(cx, cy + 24, cx - 21, cy + 16)
          ..close();
        canvas.drawPath(cone.shift(const Offset(2, 3)), Paint()..color = shadow);
        canvas.drawPath(cone, Paint()..color = kPaperGold);
    }
  }

  @override
  bool shouldRepaint(_PaperShapeCutoutPainter old) =>
      old.kind != kind || old.active != active;
}

class _PatternPiecePainter extends CustomPainter {
  const _PatternPiecePainter({
    required this.token,
    required this.shadow,
    required this.interactive,
  });

  final int token;
  final Color shadow;
  final bool interactive;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) * 0.38;
    switch (token % 3) {
      case 0:
        // Emerald circle
        canvas.drawCircle(c + const Offset(1.5, 2), r, Paint()..color = shadow);
        canvas.drawCircle(c, r, Paint()..color = kPaperHillFar);
      case 1:
        // Coral diamond
        final diamond = Path()
          ..moveTo(c.dx, c.dy - r)
          ..lineTo(c.dx + r, c.dy)
          ..lineTo(c.dx, c.dy + r)
          ..lineTo(c.dx - r, c.dy)
          ..close();
        canvas.drawPath(
          diamond.shift(const Offset(1.5, 2)),
          Paint()..color = shadow,
        );
        canvas.drawPath(diamond, Paint()..color = kPaperCoral);
      default:
        // Eight-point gold star
        drawEightPointStar(canvas, c, r * 1.05, kPaperGold, shadow: shadow);
    }
  }

  @override
  bool shouldRepaint(_PatternPiecePainter old) =>
      old.token != token || old.interactive != interactive;
}

class _SortingTrayBowlPainter extends CustomPainter {
  const _SortingTrayBowlPainter({
    required this.count,
    required this.tone,
    required this.isDark,
  });

  final int count;
  final int tone;
  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final trayRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(4, 6, size.width - 8, size.height - 12),
      const Radius.circular(14),
    );
    final wood = isDark ? const Color(0xFF332517) : kPaperIvory;
    final rim = isDark ? const Color(0xFF5D442B) : kPaperSandDark;

    canvas.drawRRect(trayRect, Paint()..color = wood);
    canvas.drawRRect(
      trayRect,
      Paint()
        ..color = rim
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    if (count <= 0) return;

    final cols = 5;
    final cellW = (size.width - 24) / cols;
    final cellH = (size.height - 22) / 2;
    final color = tone == 1 ? kPaperHillFar : kPaperCoral;

    for (var i = 0; i < count && i < 10; i++) {
      final col = i % cols;
      final row = i ~/ cols;
      final center = Offset(
        12 + cellW * (col + 0.5),
        12 + cellH * (row + 0.5),
      );
      final r = math.min(cellW, cellH) * 0.34;
      canvas.drawCircle(
        center + const Offset(1.2, 1.6),
        r,
        Paint()..color = kPaperHillNear,
      );
      canvas.drawCircle(center, r, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_SortingTrayBowlPainter old) =>
      old.count != count || old.tone != tone || old.isDark != isDark;
}
