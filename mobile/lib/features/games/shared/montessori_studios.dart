/// The four Montessori Co-Play Tactile Studios («طاولات مونتيسوري الورقية»)
/// replacing the legacy multiple-choice quiz card:
///
///  1. `tree_of_deeds` — «شجرة الطيبات»: living multi-branch paper tree whose
///     crown grows across level steps; deeds hang via spring physics and light
///     paper lanterns, while unfitting choices gently sway the branch and glide
///     back without harsh red error banners.
///  2. `healthy_hero` — «طبق العافية وميزان النشاط»: wooden/paper two-pan
///     balance scale with a divided wellness plate; balanced habits level the
///     beam via spring physics and light the wellness lantern, while unbalanced
///     choices visibly tip the beam.
///  3. `emotion_maze` — «بوصلة المشاعر»: foldable paper response cards, a
///     nature-only paper serenity compass (raincloud, breeze, sprout, Noor
///     crescent & warm sun — zero human faces), and an optional 4-second
///     «نَفَس السكينة» breathing halo tool.
///  4. `data_defender` — «حصن الأمان الرقمي»: pointed Islamic arch home gate
///     with a paper mashrabiya lattice, sliding wooden bolt, knocking message
///     envelope, and safety lantern overhead.
///
/// Every piece supports BOTH direct tap and drag-and-drop onto the studio
/// board (`Dt.minTouchChild` ≥ 56 dp), and every animation settles cleanly and
/// honours `reduceMotion(context)`.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../core/haptics.dart';
import '../../../core/motion.dart';
import '../../../l10n/content_direction.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_palette.dart';
import '../../../theme/design_tokens.dart';
import 'edu_game_models.dart';
import 'paper_game_art.dart';

enum StudioVerdict { idle, correct, gentleNudge }

class MontessoriCoPlayStudio extends StatefulWidget {
  const MontessoriCoPlayStudio({
    super.key,
    required this.theme,
    required this.question,
    required this.stepIndex,
    required this.totalSteps,
    required this.completedSteps,
    required this.showFeedback,
    required this.selectedIndex,
    required this.onSelect,
    this.compactViewport = false,
  });

  final EduGameTheme theme;
  final EduQuestion question;
  final int stepIndex;
  final int totalSteps;
  final int completedSteps;
  final bool showFeedback;
  final int? selectedIndex;
  final ValueChanged<int> onSelect;
  final bool compactViewport;

  @override
  State<MontessoriCoPlayStudio> createState() => _MontessoriCoPlayStudioState();
}

class _MontessoriCoPlayStudioState extends State<MontessoriCoPlayStudio>
    with TickerProviderStateMixin {
  late final AnimationController _springController;
  late final AnimationController _breathController;
  bool _dragHovering = false;
  bool _reducedBreathRest = false;

  StudioVerdict get _verdict {
    if (!widget.showFeedback || widget.selectedIndex == null) {
      return StudioVerdict.idle;
    }
    final idx = widget.selectedIndex!;
    if (idx < 0 || idx >= widget.question.options.length) {
      return StudioVerdict.idle;
    }
    return widget.question.options[idx].isCorrect
        ? StudioVerdict.correct
        : StudioVerdict.gentleNudge;
  }

  @override
  void initState() {
    super.initState();
    _springController = AnimationController.unbounded(
      vsync: this,
      value: 0.0,
    );
    _breathController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 4),
    );
  }

  @override
  void didUpdateWidget(covariant MontessoriCoPlayStudio oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.question.id != oldWidget.question.id ||
        (!widget.showFeedback && oldWidget.showFeedback)) {
      _springController.stop();
      _springController.value = 0.0;
      _dragHovering = false;
    } else if (widget.showFeedback &&
        (!oldWidget.showFeedback ||
            widget.selectedIndex != oldWidget.selectedIndex)) {
      _triggerSpring();
    }
  }

  void _triggerSpring() {
    if (!mounted) return;
    if (reduceMotion(context)) {
      _springController.value = 1.0;
      return;
    }
    const spring = SpringDescription(
      mass: 1.0,
      stiffness: 210.0,
      damping: 17.0,
    );
    unawaited(
      _springController.animateWith(
        SpringSimulation(spring, 0.0, 1.0, 2.4),
      ),
    );
  }

  void _triggerCalmBreath() {
    unawaited(Haptics.selection(sound: false));
    if (reduceMotion(context)) {
      setState(() => _reducedBreathRest = !_reducedBreathRest);
      return;
    }
    if (_breathController.isAnimating) {
      _breathController.stop();
      _breathController.value = 0.0;
    } else {
      unawaited(_breathController.forward(from: 0.0));
    }
  }

  @override
  void dispose() {
    _springController.dispose();
    _breathController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final kind = widget.theme.studioKind;
    final isAr = Localizations.localeOf(context).languageCode != 'en';
    final fallbackDir = Directionality.of(context);
    final questionDir = ContentDirectionality.resolve(
      text: widget.question.question,
      fallback: fallbackDir,
    );

    final selectedOption = (widget.showFeedback &&
            widget.selectedIndex != null &&
            widget.selectedIndex! >= 0 &&
            widget.selectedIndex! < widget.question.options.length)
        ? widget.question.options[widget.selectedIndex!]
        : null;
    final whisperRationale = selectedOption != null
        ? cleanPaperCopy(selectedOption.rationale)
        : '';

    final boardHeight = widget.compactViewport ? 140.0 : 192.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Joint Media Engagement (JME) Calm Parent-Child Strip
        _ParentCoPlayStrip(
          key: const ValueKey('jme_parent_strip'),
          question: widget.question,
          questionDir: questionDir,
          isAr: isAr,
          compact: widget.compactViewport,
        ),
        SizedBox(height: widget.compactViewport ? 8 : 12),

        // 2. Interactive Paper-Cut Montessori Studio Board (DragTarget + Spring)
        DragTarget<int>(
          key: ValueKey('studio_${widget.theme.id}'),
          onWillAcceptWithDetails: (details) => !widget.showFeedback,
          onMove: (_) {
            if (!_dragHovering && !widget.showFeedback) {
              setState(() => _dragHovering = true);
            }
          },
          onLeave: (_) {
            if (_dragHovering) {
              setState(() => _dragHovering = false);
            }
          },
          onAcceptWithDetails: (details) {
            setState(() => _dragHovering = false);
            widget.onSelect(details.data);
          },
          builder: (context, candidateData, rejectedData) {
            final hovering = _dragHovering || candidateData.isNotEmpty;
            return RepaintBoundary(
              child: SizedBox(
                height: boardHeight,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: AnimatedBuilder(
                        animation: Listenable.merge([
                          _springController,
                          _breathController,
                        ]),
                        builder: (context, _) {
                          final breathPhase = reduceMotion(context)
                              ? (_reducedBreathRest ? 0.65 : 0.0)
                              : math.sin(_breathController.value * math.pi);
                          return CustomPaint(
                            painter: _buildStudioPainter(
                              kind: kind,
                              palette: colors,
                              verdict: _verdict,
                              springValue: _springController.value,
                              completedSteps: widget.completedSteps,
                              totalSteps: widget.totalSteps,
                              hovering: hovering,
                              breathPhase: breathPhase,
                            ),
                          );
                        },
                      ),
                    ),
                    // Subtle tactile affordance caption inside the board corner
                    PositionedDirectional(
                      top: 8,
                      start: 12,
                      child: IgnorePointer(
                        child: _StudioHintPill(
                          label: _boardHintLabel(kind, isAr),
                        ),
                      ),
                    ),
                    // Optional 4-second «نَفَس السكينة» breathing tool in Emotion Compass
                    if (kind == MontessoriStudioKind.emotionCompass)
                      PositionedDirectional(
                        bottom: 8,
                        end: 10,
                        child: _CalmBreathButton(
                          key: const ValueKey('calm_breath_tool'),
                          isAr: isAr,
                          controller: _breathController,
                          reducedActive: _reducedBreathRest,
                          onTap: _triggerCalmBreath,
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),

        // 3. Calm Montessori Control-of-Error Whisper (zero red banners!)
        if (widget.showFeedback && whisperRationale.isNotEmpty) ...[
          const SizedBox(height: 10),
          _CalmWhisperFeedbackCard(
            key: const ValueKey('montessori_whisper_feedback'),
            text: whisperRationale,
            isHarmony: _verdict == StudioVerdict.correct,
            fallbackDir: questionDir,
          ),
        ],

        SizedBox(height: widget.compactViewport ? 8 : 12),

        // 4. Tactile Paper-Cut Pieces (both Draggable AND direct Tap!)
        LayoutBuilder(
          builder: (context, constraints) {
            final useTwoColumns =
                widget.compactViewport || constraints.maxWidth >= 540;
            final entries = widget.question.options.asMap().entries.toList();
            if (useTwoColumns && entries.length >= 2) {
              final rows = <Widget>[];
              for (var i = 0; i < entries.length; i += 2) {
                final first = entries[i];
                final second =
                    (i + 1 < entries.length) ? entries[i + 1] : null;
                rows.add(
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: _buildPiece(first.key, first.value, kind),
                        ),
                        const SizedBox(width: 8),
                        if (second != null)
                          Expanded(
                            child: _buildPiece(second.key, second.value, kind),
                          )
                        else
                          const Expanded(child: SizedBox.shrink()),
                      ],
                    ),
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: rows,
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final entry in entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 9),
                    child: _buildPiece(entry.key, entry.value, kind),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildPiece(
    int idx,
    EduOption option,
    MontessoriStudioKind kind,
  ) {
    final selected = widget.selectedIndex == idx;
    final _PieceVisualState visualState;
    if (!widget.showFeedback) {
      visualState = _PieceVisualState.ready;
    } else if (selected && option.isCorrect) {
      visualState = _PieceVisualState.placedHarmony;
    } else if (selected && !option.isCorrect) {
      visualState = _PieceVisualState.gentleReturn;
    } else if (option.isCorrect) {
      visualState = _PieceVisualState.harmonyGuide;
    } else {
      visualState = _PieceVisualState.resting;
    }

    return _MontessoriTactilePiece(
      key: ValueKey('montessori_piece_$idx'),
      index: idx,
      kind: kind,
      text: option.text,
      visualState: visualState,
      enabled: !widget.showFeedback,
      onTap: () => widget.onSelect(idx),
    );
  }

  static String _boardHintLabel(MontessoriStudioKind kind, bool isAr) {
    return switch (kind) {
      MontessoriStudioKind.treeOfDeeds =>
        isAr ? 'علّق الثمرة الطيبة على الغصن' : 'Hang the good deed on a branch',
      MontessoriStudioKind.healthyScale =>
        isAr ? 'ضع العادة على كفّة الميزان' : 'Place the habit on the scale pan',
      MontessoriStudioKind.emotionCompass =>
        isAr ? 'وجّه بوصلة السكينة' : 'Guide the serenity compass',
      MontessoriStudioKind.safetyGate =>
        isAr ? 'أحكِم مزلاج المشربية الآمن' : 'Latch the home mashrabiya gate',
    };
  }

  static CustomPainter _buildStudioPainter({
    required MontessoriStudioKind kind,
    required AppPalette palette,
    required StudioVerdict verdict,
    required double springValue,
    required int completedSteps,
    required int totalSteps,
    required bool hovering,
    required double breathPhase,
  }) {
    return switch (kind) {
      MontessoriStudioKind.treeOfDeeds => TreeOfDeedsTablePainter(
          palette: palette,
          verdict: verdict,
          springValue: springValue,
          completedSteps: completedSteps,
          totalSteps: totalSteps,
          hovering: hovering,
        ),
      MontessoriStudioKind.healthyScale => HealthyScaleTablePainter(
          palette: palette,
          verdict: verdict,
          springValue: springValue,
          completedSteps: completedSteps,
          totalSteps: totalSteps,
          hovering: hovering,
        ),
      MontessoriStudioKind.emotionCompass => EmotionCompassTablePainter(
          palette: palette,
          verdict: verdict,
          springValue: springValue,
          completedSteps: completedSteps,
          totalSteps: totalSteps,
          hovering: hovering,
          breathPhase: breathPhase,
        ),
      MontessoriStudioKind.safetyGate => SafetyGateTablePainter(
          palette: palette,
          verdict: verdict,
          springValue: springValue,
          completedSteps: completedSteps,
          totalSteps: totalSteps,
          hovering: hovering,
        ),
    };
  }
}

// ── JME Parent-Child Strip & Feedback Widgets ──────────────────────────────

class _ParentCoPlayStrip extends StatelessWidget {
  const _ParentCoPlayStrip({
    super.key,
    required this.question,
    required this.questionDir,
    required this.isAr,
    required this.compact,
  });

  final EduQuestion question;
  final TextDirection questionDir;
  final bool isAr;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final category = question.category?.trim();
    final contextNote = question.context?.trim();
    final headerBadge = (category != null && category.isNotEmpty)
        ? category
        : (isAr ? 'طاولة حوار مشترك' : 'Co-Play Table');

    return CustomPaint(
      painter: _PaperPanelPainter(
        fill: colors.surface,
        shadow: colors.isDark ? colors.paperShadow : colors.corner.cardShadow,
        border: colors.track,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          14,
          compact ? 8 : 12,
          17,
          compact ? 11 : 15,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(
                    color: colors.paperEmerald.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(Dt.rChip),
                  ),
                  child: Text(
                    headerBadge,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.isDark
                              ? colors.paperGold
                              : colors.primaryDeep,
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ),
                if (!compact &&
                    contextNote != null &&
                    contextNote.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      cleanPaperCopy(contextNote),
                      maxLines: 3,
                      textDirection: ContentDirectionality.resolve(
                        text: contextNote,
                        fallback: questionDir,
                      ),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                    ),
                  ),
                ],
              ],
            ),
            SizedBox(height: compact ? 4 : 8),
            Text(
              cleanPaperCopy(question.question),
              textAlign: TextAlign.start,
              textDirection: questionDir,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: colors.ink,
                    fontWeight: FontWeight.w800,
                    height: 1.4,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StudioHintPill extends StatelessWidget {
  const _StudioHintPill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.paperShadow.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(Dt.rChip),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(
          label,
          style: TextStyle(
            color: colors.paperIvory,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

class _CalmBreathButton extends StatelessWidget {
  const _CalmBreathButton({
    super.key,
    required this.isAr,
    required this.controller,
    required this.reducedActive,
    required this.onTap,
  });

  final bool isAr;
  final AnimationController controller;
  final bool reducedActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final active = controller.isAnimating || reducedActive;
        final label = isAr
            ? (active ? 'شهيق وزفير هادئ...' : 'نَفَس السكينة')
            : (active ? 'Breathe gently...' : 'Calm Breath');
        return Material(
          color: active ? colors.paperGold : colors.paperEmerald,
          borderRadius: BorderRadius.circular(Dt.rChip),
          child: InkWell(
            borderRadius: BorderRadius.circular(Dt.rChip),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: Dt.minTouchChild,
                minWidth: Dt.minTouchChild,
              ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.air_rounded,
                      size: 16,
                      color: active
                          ? PaperCraftTokens.paperInk
                          : colors.paperIvory,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      label,
                      style: TextStyle(
                        color: active
                            ? PaperCraftTokens.paperInk
                            : colors.paperIvory,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CalmWhisperFeedbackCard extends StatelessWidget {
  const _CalmWhisperFeedbackCard({
    super.key,
    required this.text,
    required this.isHarmony,
    required this.fallbackDir,
  });

  final String text;
  final bool isHarmony;
  final TextDirection fallbackDir;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dir = ContentDirectionality.resolve(
      text: text,
      fallback: fallbackDir,
    );
    return CustomPaint(
      painter: _PaperPanelPainter(
        fill: colors.surfaceAlt,
        shadow: colors.paperShadow,
        border: isHarmony ? colors.paperEmerald : colors.paperGold,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 17, 14),
        child: Row(
          textDirection: dir,
          children: [
            PaperLanternTrio(
              litCount: isHarmony ? 3 : 1,
              lanternHeight: 22,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                textDirection: dir,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.ink,
                      fontWeight: FontWeight.w700,
                      height: 1.45,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Tactile Paper Piece (Dual Tap + Drag-and-Drop) ─────────────────────────

enum _PieceVisualState {
  ready,
  placedHarmony,
  gentleReturn,
  harmonyGuide,
  resting,
}

class _MontessoriTactilePiece extends StatelessWidget {
  const _MontessoriTactilePiece({
    super.key,
    required this.index,
    required this.kind,
    required this.text,
    required this.visualState,
    required this.enabled,
    required this.onTap,
  });

  final int index;
  final MontessoriStudioKind kind;
  final String text;
  final _PieceVisualState visualState;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final dir = ContentDirectionality.resolve(
      text: text,
      fallback: Directionality.of(context),
    );

    final (Color fill, Color border, Color ink, double opacity) =
        switch (visualState) {
      _PieceVisualState.ready => (
          colors.surface,
          colors.track,
          colors.ink,
          1.0,
        ),
      _PieceVisualState.placedHarmony => (
          colors.paperEmerald,
          colors.paperGold,
          colors.paperIvory,
          1.0,
        ),
      _PieceVisualState.harmonyGuide => (
          colors.surfaceAlt,
          colors.paperEmerald,
          colors.ink,
          1.0,
        ),
      _PieceVisualState.gentleReturn => (
          colors.surfaceAlt,
          colors.paperGold,
          colors.ink,
          0.92,
        ),
      _PieceVisualState.resting => (
          colors.surface,
          colors.track,
          colors.textSecondary,
          0.58,
        ),
    };

    final tile = Opacity(
      opacity: opacity,
      child: CustomPaint(
        painter: _TactilePiecePainter(
          kind: kind,
          fill: fill,
          shadow: colors.isDark ? colors.paperShadow : colors.corner.cardShadow,
          border: border,
        ),
        child: Padding(
          padding: const EdgeInsets.only(right: 3, bottom: 4),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(Dt.rButton),
              onTap: enabled ? onTap : null,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: Dt.minTouchChild,
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    textDirection: dir,
                    children: [
                      _PieceTokenGlyph(
                        kind: kind,
                        index: index,
                        highlighted:
                            visualState == _PieceVisualState.placedHarmony ||
                                visualState == _PieceVisualState.harmonyGuide,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          cleanPaperCopy(text),
                          textDirection: dir,
                          textAlign: TextAlign.start,
                          style: TextStyle(
                            color: ink,
                            fontSize: 14.5,
                            height: 1.35,
                            fontWeight: FontWeight.w700,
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
      ),
    );

    if (!enabled) return tile;

    return Draggable<int>(
      data: index,
      maxSimultaneousDrags: 1,
      feedback: Material(
        type: MaterialType.transparency,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 280),
          child: Opacity(opacity: 0.94, child: tile),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.35, child: tile),
      child: tile,
    );
  }
}

class _PieceTokenGlyph extends StatelessWidget {
  const _PieceTokenGlyph({
    required this.kind,
    required this.index,
    required this.highlighted,
  });

  final MontessoriStudioKind kind;
  final int index;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: 32,
        child: CustomPaint(
          painter: _PieceTokenGlyphPainter(
            kind: kind,
            index: index,
            highlighted: highlighted,
            palette: colors,
          ),
        ),
      ),
    );
  }
}

class _PieceTokenGlyphPainter extends CustomPainter {
  const _PieceTokenGlyphPainter({
    required this.kind,
    required this.index,
    required this.highlighted,
    required this.palette,
  });

  final MontessoriStudioKind kind;
  final int index;
  final bool highlighted;
  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2 - 1, size.height / 2 - 1);
    final accent = highlighted
        ? palette.paperGold
        : const <Color>[
            PaperCraftTokens.sprout,
            PaperCraftTokens.coral,
            Color(0xFFF7C548),
            PaperCraftTokens.hillFar,
          ][index % 4];

    switch (kind) {
      case MontessoriStudioKind.treeOfDeeds:
        // Paper leaf / fruit tag with hanging eyelet
        final leaf = Path()
          ..moveTo(c.dx, c.dy - 11)
          ..quadraticBezierTo(c.dx + 12, c.dy - 4, c.dx, c.dy + 11)
          ..quadraticBezierTo(c.dx - 12, c.dy - 4, c.dx, c.dy - 11)
          ..close();
        drawPaperPath(
          canvas,
          leaf,
          fill: accent,
          shadow: palette.paperShadow,
          offset: const Offset(1.5, 2),
        );
        canvas.drawCircle(
          Offset(c.dx, c.dy - 6),
          2.2,
          Paint()..color = palette.paperIvory,
        );

      case MontessoriStudioKind.healthyScale:
        // Wooden/paper balance weight pebble
        drawPaperCircle(
          canvas,
          c,
          11,
          fill: accent,
          shadow: palette.paperShadow,
          offset: const Offset(1.5, 2),
        );
        canvas.drawCircle(c, 4.5, Paint()..color = palette.paperIvory);

      case MontessoriStudioKind.emotionCompass:
        // Folded-corner paper response card emblem
        final card = RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: 20, height: 20),
          const Radius.circular(5),
        );
        drawPaperRRect(
          canvas,
          card,
          fill: accent,
          shadow: palette.paperShadow,
          offset: const Offset(1.5, 2),
        );
        final fold = Path()
          ..moveTo(c.dx + 3, c.dy - 10)
          ..lineTo(c.dx + 10, c.dy - 3)
          ..lineTo(c.dx + 3, c.dy - 3)
          ..close();
        canvas.drawPath(fold, Paint()..color = palette.paperIvory);

      case MontessoriStudioKind.safetyGate:
        // Paper mashrabiya key / seal token
        final seal = RRect.fromRectAndRadius(
          Rect.fromCenter(center: c, width: 21, height: 17),
          const Radius.circular(5),
        );
        drawPaperRRect(
          canvas,
          seal,
          fill: accent,
          shadow: palette.paperShadow,
          offset: const Offset(1.5, 2),
        );
        drawEightPointStar(canvas, c, 5, palette.paperIvory);
    }
  }

  @override
  bool shouldRepaint(covariant _PieceTokenGlyphPainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.index != index ||
      oldDelegate.highlighted != highlighted ||
      oldDelegate.palette != palette;
}

class _TactilePiecePainter extends CustomPainter {
  const _TactilePiecePainter({
    required this.kind,
    required this.fill,
    required this.shadow,
    required this.border,
  });

  final MontessoriStudioKind kind;
  final Color fill;
  final Color shadow;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(0, 0, size.width - 3, size.height - 4);
    if (kind == MontessoriStudioKind.emotionCompass) {
      // Foldable corner paper card silhouette
      const fold = 13.0;
      final path = Path()
        ..moveTo(14, 0)
        ..lineTo(rect.right - fold, 0)
        ..lineTo(rect.right, fold)
        ..lineTo(rect.right, rect.bottom - 14)
        ..quadraticBezierTo(rect.right, rect.bottom, rect.right - 14, rect.bottom)
        ..lineTo(14, rect.bottom)
        ..quadraticBezierTo(0, rect.bottom, 0, rect.bottom - 14)
        ..lineTo(0, 14)
        ..quadraticBezierTo(0, 0, 14, 0)
        ..close();
      drawPaperPath(
        canvas,
        path,
        fill: fill,
        shadow: shadow,
        offset: const Offset(3, 4),
        stroke: border,
        strokeWidth: 1.4,
      );
      final ear = Path()
        ..moveTo(rect.right - fold, 0)
        ..lineTo(rect.right, fold)
        ..lineTo(rect.right - fold, fold)
        ..close();
      canvas.drawPath(ear, Paint()..color = border.withValues(alpha: 0.45));
      return;
    }

    final rrect = RRect.fromRectAndRadius(
      rect,
      const Radius.circular(Dt.rButton),
    );
    drawPaperRRect(
      canvas,
      rrect,
      fill: fill,
      shadow: shadow,
      offset: const Offset(3, 4),
      stroke: border,
      strokeWidth: 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant _TactilePiecePainter oldDelegate) =>
      oldDelegate.kind != kind ||
      oldDelegate.fill != fill ||
      oldDelegate.shadow != shadow ||
      oldDelegate.border != border;
}

class _PaperPanelPainter extends CustomPainter {
  const _PaperPanelPainter({
    required this.fill,
    required this.shadow,
    required this.border,
  });

  final Color fill;
  final Color shadow;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final rrect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width - 3, size.height - 4),
      const Radius.circular(20),
    );
    drawPaperRRect(
      canvas,
      rrect,
      fill: fill,
      shadow: shadow,
      offset: const Offset(3, 4),
      stroke: border,
      strokeWidth: 1.3,
    );
  }

  @override
  bool shouldRepaint(covariant _PaperPanelPainter oldDelegate) =>
      oldDelegate.fill != fill ||
      oldDelegate.shadow != shadow ||
      oldDelegate.border != border;
}

// ═══════════════════════════════════════════════════════════════════════════
// STUDIO 1 — «شجرة الطيبات» (TreeOfDeedsTablePainter)
// ═══════════════════════════════════════════════════════════════════════════

class TreeOfDeedsTablePainter extends CustomPainter {
  const TreeOfDeedsTablePainter({
    required this.palette,
    required this.verdict,
    required this.springValue,
    required this.completedSteps,
    required this.totalSteps,
    required this.hovering,
  });

  final AppPalette palette;
  final StudioVerdict verdict;
  final double springValue;
  final int completedSteps;
  final int totalSteps;
  final bool hovering;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width - 3, size.height - 4),
      const Radius.circular(Dt.rCard),
    );
    drawPaperRRect(
      canvas,
      frame,
      fill: palette.corner.sky,
      shadow: palette.paperShadow,
      offset: const Offset(3, 4),
      stroke: palette.track,
    );

    canvas.save();
    canvas.clipRRect(frame);
    final inner = Size(size.width - 3, size.height - 4);
    drawPaperHillsBackdrop(canvas, inner, palette);

    final cx = inner.width * 0.5;
    final baseY = inner.height * 0.84;
    final growth = totalSteps <= 0
        ? 0.4
        : (completedSteps / totalSteps).clamp(0.0, 1.0);
    final crownScale = 0.82 + growth * 0.28 +
        (verdict == StudioVerdict.correct ? 0.08 * springValue : 0.0);

    // Gentle sway when an unfitting deed touches the branch
    final swayAngle = verdict == StudioVerdict.gentleNudge
        ? math.sin(springValue.clamp(0.0, 1.2) * math.pi) * 0.14
        : (hovering ? -0.04 : 0.0);

    canvas.save();
    canvas.translate(cx, baseY);
    canvas.rotate(swayAngle);

    // Trunk & multi-branch structure
    final trunk = Path()
      ..moveTo(-inner.height * 0.06, 0)
      ..quadraticBezierTo(
        -inner.height * 0.04,
        -inner.height * 0.28,
        -inner.height * 0.03,
        -inner.height * 0.42,
      )
      ..lineTo(inner.height * 0.03, -inner.height * 0.42)
      ..quadraticBezierTo(
        inner.height * 0.04,
        -inner.height * 0.28,
        inner.height * 0.06,
        0,
      )
      ..close();
    drawPaperPath(
      canvas,
      trunk,
      fill: PaperCraftTokens.woodWarm,
      shadow: PaperCraftTokens.woodShadow,
      offset: const Offset(3, 3),
    );

    final branchPaint = Paint()
      ..color = PaperCraftTokens.woodWarm
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(0, -inner.height * 0.30),
      Offset(-inner.width * 0.15, -inner.height * 0.44),
      branchPaint,
    );
    canvas.drawLine(
      Offset(0, -inner.height * 0.32),
      Offset(inner.width * 0.16, -inner.height * 0.45),
      branchPaint,
    );

    // Multi-layered paper foliage crown growing with completedSteps
    final rBase = inner.height * 0.18 * crownScale;
    final crownNodes = <(Offset, double, Color)>[
      (
        Offset(-inner.width * 0.13, -inner.height * 0.46),
        rBase * 0.88,
        PaperCraftTokens.hillFar,
      ),
      (
        Offset(inner.width * 0.13, -inner.height * 0.46),
        rBase * 0.88,
        PaperCraftTokens.hillFar,
      ),
      (
        Offset(-inner.width * 0.07, -inner.height * 0.56),
        rBase * 0.94,
        PaperCraftTokens.sprout,
      ),
      (
        Offset(inner.width * 0.07, -inner.height * 0.56),
        rBase * 0.94,
        PaperCraftTokens.sprout,
      ),
      (
        Offset(0, -inner.height * 0.60),
        rBase,
        PaperCraftTokens.sproutLight,
      ),
    ];
    for (final (pos, radius, color) in crownNodes) {
      drawPaperCircle(
        canvas,
        pos,
        radius,
        fill: color,
        shadow: palette.paperShadow,
        offset: const Offset(3, 4),
      );
    }

    // Earned fruits & glowing lanterns across completed steps
    final fruitSpots = <Offset>[
      Offset(-inner.width * 0.14, -inner.height * 0.43),
      Offset(inner.width * 0.10, -inner.height * 0.56),
      Offset(-inner.width * 0.06, -inner.height * 0.58),
      Offset(inner.width * 0.15, -inner.height * 0.42),
      Offset(0, -inner.height * 0.65),
    ];
    final litFruits = completedSteps.clamp(0, fruitSpots.length);
    for (var i = 0; i < litFruits; i++) {
      final pt = fruitSpots[i];
      if (i.isEven) {
        drawPaperLantern(
          canvas,
          pt,
          inner.height * 0.17,
          lit: true,
          palette: palette,
        );
      } else {
        drawPaperCircle(
          canvas,
          pt,
          inner.height * 0.048,
          fill: PaperCraftTokens.coral,
          shadow: palette.paperShadow,
          offset: const Offset(2, 2.5),
        );
      }
    }

    // Active target branch hook + spring-attracted deed ornament
    final hookSpot = Offset(inner.width * 0.16, -inner.height * 0.44);
    drawPaperCircle(
      canvas,
      hookSpot,
      hovering ? 11 : 8.5,
      fill: hovering || verdict == StudioVerdict.correct
          ? palette.paperGold
          : palette.paperIvory,
      shadow: palette.paperShadow,
      offset: const Offset(2, 2.5),
    );

    if (verdict == StudioVerdict.correct) {
      final dropT = springValue.clamp(0.0, 1.15);
      final ornamentTop = Offset.lerp(
        hookSpot + const Offset(22, 34),
        hookSpot + const Offset(0, 4),
        dropT,
      )!;
      drawPaperLantern(
        canvas,
        ornamentTop,
        inner.height * 0.20,
        lit: true,
        palette: palette,
      );
    }

    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant TreeOfDeedsTablePainter oldDelegate) =>
      oldDelegate.palette != palette ||
      oldDelegate.verdict != verdict ||
      oldDelegate.springValue != springValue ||
      oldDelegate.completedSteps != completedSteps ||
      oldDelegate.hovering != hovering;
}

// ═══════════════════════════════════════════════════════════════════════════
// STUDIO 2 — «طبق العافية وميزان النشاط» (HealthyScaleTablePainter)
// ═══════════════════════════════════════════════════════════════════════════

class HealthyScaleTablePainter extends CustomPainter {
  const HealthyScaleTablePainter({
    required this.palette,
    required this.verdict,
    required this.springValue,
    required this.completedSteps,
    required this.totalSteps,
    required this.hovering,
  });

  final AppPalette palette;
  final StudioVerdict verdict;
  final double springValue;
  final int completedSteps;
  final int totalSteps;
  final bool hovering;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width - 3, size.height - 4),
      const Radius.circular(Dt.rCard),
    );
    drawPaperRRect(
      canvas,
      frame,
      fill: palette.isDark ? palette.surfaceAlt : palette.corner.card,
      shadow: palette.paperShadow,
      offset: const Offset(3, 4),
      stroke: palette.track,
    );

    canvas.save();
    canvas.clipRRect(frame);
    final inner = Size(size.width - 3, size.height - 4);

    // Subtle paper table runner along the bottom
    canvas.drawRect(
      Rect.fromLTWH(0, inner.height * 0.78, inner.width, inner.height * 0.22),
      Paint()..color = palette.paperEmerald.withValues(alpha: 0.16),
    );

    // Divided Wellness Plate on the left side of the Montessori table
    final plateCenter = Offset(inner.width * 0.22, inner.height * 0.56);
    final plateR = math.min(inner.height * 0.24, inner.width * 0.13);
    drawPaperCircle(
      canvas,
      plateCenter,
      plateR,
      fill: palette.paperIvory,
      shadow: palette.paperShadow,
      offset: const Offset(3, 4),
      stroke: palette.paperEmerald,
      strokeWidth: 1.5,
    );
    // 3 divided sections (sprouts, grains, fruit/movement)
    final secColors = <Color>[
      PaperCraftTokens.sprout,
      palette.paperGold,
      PaperCraftTokens.coral,
    ];
    final filledSectors = (completedSteps +
            (verdict == StudioVerdict.correct ? 1 : 0))
        .clamp(1, 3);
    for (var s = 0; s < 3; s++) {
      final startAngle = -math.pi / 2 + s * (2 * math.pi / 3);
      final sector = Path()
        ..moveTo(plateCenter.dx, plateCenter.dy)
        ..arcTo(
          Rect.fromCircle(center: plateCenter, radius: plateR * 0.76),
          startAngle + 0.08,
          (2 * math.pi / 3) - 0.16,
          false,
        )
        ..close();
      canvas.drawPath(
        sector,
        Paint()
          ..color = secColors[s].withValues(
            alpha: s < filledSectors ? 0.92 : 0.24,
          ),
      );
    }

    // Two-pan wooden paper balance scale on the right/center
    final pivot = Offset(inner.width * 0.62, inner.height * 0.34);
    final baseCenter = Offset(pivot.dx, inner.height * 0.80);

    // Pillar
    final pillar = RRect.fromRectAndRadius(
      Rect.fromPoints(
        Offset(pivot.dx - 7, pivot.dy),
        Offset(pivot.dx + 7, baseCenter.dy),
      ),
      const Radius.circular(4),
    );
    drawPaperRRect(
      canvas,
      pillar,
      fill: PaperCraftTokens.woodWarm,
      shadow: PaperCraftTokens.woodShadow,
      offset: const Offset(2.5, 3.5),
    );

    // Base pedestal
    final pedestal = RRect.fromRectAndRadius(
      Rect.fromCenter(center: baseCenter, width: 96, height: 15),
      const Radius.circular(7),
    );
    drawPaperRRect(
      canvas,
      pedestal,
      fill: PaperCraftTokens.woodWarm,
      shadow: PaperCraftTokens.woodShadow,
      offset: const Offset(3, 4),
    );

    // Physical beam tilt angle
    final double targetAngle = switch (verdict) {
      StudioVerdict.idle => hovering ? -0.04 : -0.14,
      StudioVerdict.correct => 0.0,
      StudioVerdict.gentleNudge => 0.25,
    };
    final double startAngle = verdict == StudioVerdict.idle ? targetAngle : -0.14;
    final beamAngle = startAngle +
        (targetAngle - startAngle) * springValue.clamp(0.0, 1.18);

    final halfSpan = math.min(inner.width * 0.21, 92.0);
    final leftTip = pivot +
        Offset(-math.cos(beamAngle) * halfSpan, -math.sin(beamAngle) * halfSpan);
    final rightTip = pivot +
        Offset(math.cos(beamAngle) * halfSpan, math.sin(beamAngle) * halfSpan);

    // Rotating beam
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(beamAngle);
    final beamRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset.zero,
        width: halfSpan * 2 + 12,
        height: 10,
      ),
      const Radius.circular(5),
    );
    drawPaperRRect(
      canvas,
      beamRect,
      fill: PaperCraftTokens.woodWarm,
      shadow: PaperCraftTokens.woodShadow,
      offset: const Offset(2, 3),
    );
    canvas.restore();

    // Wellness equilibrium indicator dial at pivot
    final balanced = verdict == StudioVerdict.correct;
    drawPaperCircle(
      canvas,
      pivot,
      13,
      fill: balanced ? palette.paperGold : palette.paperIvory,
      shadow: palette.paperShadow,
      offset: const Offset(2, 2.5),
      stroke: palette.paperEmerald,
    );
    if (balanced) {
      drawEightPointStar(canvas, pivot, 7, palette.paperEmerald);
    }

    // Left & Right hanging pans (stays vertical under gravity!)
    final cordLen = inner.height * 0.24;
    final cordPaint = Paint()
      ..color = palette.paperEmerald
      ..strokeWidth = 1.8;

    for (final (tip, isHabitPan) in [(leftTip, false), (rightTip, true)]) {
      final panCenter = tip + Offset(0, cordLen);
      canvas.drawLine(tip, panCenter + const Offset(-18, 0), cordPaint);
      canvas.drawLine(tip, panCenter + const Offset(18, 0), cordPaint);

      // Weight sitting on pan
      if (!isHabitPan) {
        drawPaperCircle(
          canvas,
          panCenter + const Offset(0, -6),
          10,
          fill: PaperCraftTokens.sprout,
          shadow: palette.paperShadow,
          offset: const Offset(2, 2),
        );
      } else if (verdict != StudioVerdict.idle || hovering) {
        drawPaperCircle(
          canvas,
          panCenter + const Offset(0, -7),
          11,
          fill: balanced ? palette.paperGold : PaperCraftTokens.coral,
          shadow: palette.paperShadow,
          offset: const Offset(2, 2),
        );
      }

      final bowl = Path()
        ..addArc(
          Rect.fromCenter(center: panCenter, width: 44, height: 22),
          0,
          math.pi,
        )
        ..close();
      drawPaperPath(
        canvas,
        bowl,
        fill: isHabitPan && hovering ? palette.paperGold : palette.paperEmerald,
        shadow: palette.paperShadow,
        offset: const Offset(2.5, 3),
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant HealthyScaleTablePainter oldDelegate) =>
      oldDelegate.palette != palette ||
      oldDelegate.verdict != verdict ||
      oldDelegate.springValue != springValue ||
      oldDelegate.completedSteps != completedSteps ||
      oldDelegate.hovering != hovering;
}

// ═══════════════════════════════════════════════════════════════════════════
// STUDIO 3 — «بوصلة المشاعر» (EmotionCompassTablePainter — zero human faces!)
// ═══════════════════════════════════════════════════════════════════════════

class EmotionCompassTablePainter extends CustomPainter {
  const EmotionCompassTablePainter({
    required this.palette,
    required this.verdict,
    required this.springValue,
    required this.completedSteps,
    required this.totalSteps,
    required this.hovering,
    required this.breathPhase,
  });

  final AppPalette palette;
  final StudioVerdict verdict;
  final double springValue;
  final int completedSteps;
  final int totalSteps;
  final bool hovering;
  final double breathPhase;

  @override
  void paint(Canvas canvas, Size size) {
    final clearT = verdict == StudioVerdict.correct
        ? springValue.clamp(0.0, 1.0)
        : 0.0;
    final skyColor = Color.lerp(
      palette.isDark ? const Color(0xFF132A26) : const Color(0xFFDCE6E2),
      palette.corner.sky,
      0.35 + clearT * 0.65,
    )!;

    final frame = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width - 3, size.height - 4),
      const Radius.circular(Dt.rCard),
    );
    drawPaperRRect(
      canvas,
      frame,
      fill: skyColor,
      shadow: palette.paperShadow,
      offset: const Offset(3, 4),
      stroke: palette.track,
    );

    canvas.save();
    canvas.clipRRect(frame);
    final inner = Size(size.width - 3, size.height - 4);

    // Calm breathing wave ribbon across the bottom
    final wave = Path()
      ..moveTo(0, inner.height * 0.78)
      ..quadraticBezierTo(
        inner.width * 0.25,
        inner.height * (0.70 - breathPhase * 0.05),
        inner.width * 0.50,
        inner.height * 0.78,
      )
      ..quadraticBezierTo(
        inner.width * 0.75,
        inner.height * (0.86 + breathPhase * 0.05),
        inner.width,
        inner.height * 0.76,
      )
      ..lineTo(inner.width, inner.height)
      ..lineTo(0, inner.height)
      ..close();
    drawPaperPath(
      canvas,
      wave,
      fill: PaperCraftTokens.hillFar,
      shadow: palette.paperShadow,
      offset: const Offset(0, -3),
    );

    // Left nature symbol: storm/worry paper raincloud that parts as clearT -> 1
    final cloudShift = -clearT * inner.width * 0.18;
    final cloudCenter =
        Offset(inner.width * 0.20 + cloudShift, inner.height * 0.42);
    final cloudColor = Color.lerp(
      const Color(0xFF7D9893),
      palette.paperIvory,
      clearT,
    )!;
    _drawPaperCloud(canvas, cloudCenter, 22, cloudColor, palette.paperShadow);

    // Right nature symbols: Noor crescent, warm sun & sprout of serenity
    final sunCenter = Offset(
      inner.width * 0.80,
      inner.height * (0.36 - clearT * 0.05),
    );
    drawPaperCircle(
      canvas,
      sunCenter,
      16 + clearT * 4,
      fill: palette.paperGold,
      shadow: palette.paperShadow,
      offset: const Offset(2.5, 3),
    );
    drawNoorCrescent(
      canvas,
      sunCenter + const Offset(-26, -8),
      13,
      fill: palette.paperIvory,
      shadow: palette.paperShadow,
    );
    // Growing green sprout on the wave
    final sproutBase = Offset(inner.width * 0.78, inner.height * 0.78);
    final leafScale = 0.8 + clearT * 0.35 + (completedSteps * 0.05);
    final sproutLeaf = Path()
      ..moveTo(sproutBase.dx, sproutBase.dy)
      ..quadraticBezierTo(
        sproutBase.dx - 14 * leafScale,
        sproutBase.dy - 18 * leafScale,
        sproutBase.dx - 4 * leafScale,
        sproutBase.dy - 26 * leafScale,
      )
      ..quadraticBezierTo(
        sproutBase.dx + 6 * leafScale,
        sproutBase.dy - 14 * leafScale,
        sproutBase.dx,
        sproutBase.dy,
      );
    drawPaperPath(
      canvas,
      sproutLeaf,
      fill: PaperCraftTokens.sprout,
      shadow: palette.paperShadow,
      offset: const Offset(2, 2.5),
    );

    // Center: Serenity Paper Compass + Breathing Halo
    final center = Offset(inner.width * 0.50, inner.height * 0.52);
    final dialR = math.min(inner.height * 0.29, 46.0);

    if (breathPhase > 0.01) {
      for (final mult in [1.65, 1.35]) {
        canvas.drawCircle(
          center,
          dialR * (1.0 + breathPhase * (mult - 1.0)),
          Paint()
            ..color = palette.paperIvory.withValues(alpha: 0.24 * breathPhase),
        );
      }
    }

    drawPaperCircle(
      canvas,
      center,
      dialR,
      fill: palette.paperIvory,
      shadow: palette.paperShadow,
      offset: const Offset(3, 4),
      stroke: hovering ? palette.paperGold : palette.paperEmerald,
      strokeWidth: 2,
    );
    drawPaperCircle(
      canvas,
      center,
      dialR * 0.74,
      fill: palette.paperEmerald,
      shadow: PaperCraftTokens.ivoryShadow,
      offset: const Offset(1.5, 2),
    );

    // Compass needle angle: points left toward cloud while unsettled, swings via
    // spring to point right-up toward warm sun/crescent on calm response!
    final double needleAngle = switch (verdict) {
      StudioVerdict.idle => hovering ? -0.25 : -0.75,
      StudioVerdict.correct =>
        -0.75 + (0.65 - (-0.75)) * springValue.clamp(0.0, 1.15),
      StudioVerdict.gentleNudge =>
        -0.75 - math.sin(springValue.clamp(0.0, 1.0) * math.pi) * 0.35,
    };

    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(needleAngle);
    final needleNorth = Path()
      ..moveTo(0, -dialR * 0.62)
      ..lineTo(7, 0)
      ..lineTo(-7, 0)
      ..close();
    canvas.drawPath(needleNorth, Paint()..color = palette.paperGold);
    final needleSouth = Path()
      ..moveTo(0, dialR * 0.52)
      ..lineTo(6, 0)
      ..lineTo(-6, 0)
      ..close();
    canvas.drawPath(needleSouth, Paint()..color = PaperCraftTokens.coral);
    canvas.drawCircle(Offset.zero, 4.5, Paint()..color = palette.paperIvory);
    canvas.restore();

    canvas.restore();
  }

  static void _drawPaperCloud(
    Canvas canvas,
    Offset center,
    double r,
    Color fill,
    Color shadow,
  ) {
    final p1 = Path()..addOval(Rect.fromCircle(center: center, radius: r));
    final p2 = Path()
      ..addOval(
        Rect.fromCircle(
          center: center + Offset(-r * 0.75, r * 0.2),
          radius: r * 0.72,
        ),
      );
    final p3 = Path()
      ..addOval(
        Rect.fromCircle(
          center: center + Offset(r * 0.75, r * 0.22),
          radius: r * 0.68,
        ),
      );
    final cloud = Path.combine(
      PathOperation.union,
      Path.combine(PathOperation.union, p1, p2),
      p3,
    );
    drawPaperPath(
      canvas,
      cloud,
      fill: fill,
      shadow: shadow,
      offset: const Offset(2.5, 3.5),
    );
  }

  @override
  bool shouldRepaint(covariant EmotionCompassTablePainter oldDelegate) =>
      oldDelegate.palette != palette ||
      oldDelegate.verdict != verdict ||
      oldDelegate.springValue != springValue ||
      oldDelegate.hovering != hovering ||
      oldDelegate.breathPhase != breathPhase;
}

// ═══════════════════════════════════════════════════════════════════════════
// STUDIO 4 — «حصن الأمان الرقمي» (SafetyGateTablePainter)
// ═══════════════════════════════════════════════════════════════════════════

class SafetyGateTablePainter extends CustomPainter {
  const SafetyGateTablePainter({
    required this.palette,
    required this.verdict,
    required this.springValue,
    required this.completedSteps,
    required this.totalSteps,
    required this.hovering,
  });

  final AppPalette palette;
  final StudioVerdict verdict;
  final double springValue;
  final int completedSteps;
  final int totalSteps;
  final bool hovering;

  @override
  void paint(Canvas canvas, Size size) {
    final frame = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width - 3, size.height - 4),
      const Radius.circular(Dt.rCard),
    );
    drawPaperRRect(
      canvas,
      frame,
      fill: palette.isDark ? palette.surfaceAlt : palette.corner.card,
      shadow: palette.paperShadow,
      offset: const Offset(3, 4),
      stroke: palette.track,
    );

    canvas.save();
    canvas.clipRRect(frame);
    final inner = Size(size.width - 3, size.height - 4);

    // Courtyard ground strip
    canvas.drawRect(
      Rect.fromLTWH(0, inner.height * 0.82, inner.width, inner.height * 0.18),
      Paint()..color = PaperCraftTokens.hillNear.withValues(alpha: 0.20),
    );

    final cx = inner.width * 0.50;
    final gateW = math.min(inner.width * 0.38, 138.0);
    final gateH = inner.height * 0.72;
    final gateBottom = inner.height * 0.86;
    final gateTop = gateBottom - gateH;

    // Pointed Islamic Arch Home Gate
    final left = cx - gateW / 2;
    final right = cx + gateW / 2;
    final arch = Path()
      ..moveTo(left, gateBottom)
      ..lineTo(left, gateTop + gateH * 0.36)
      ..quadraticBezierTo(left, gateTop + gateH * 0.08, cx, gateTop)
      ..quadraticBezierTo(
        right,
        gateTop + gateH * 0.08,
        right,
        gateTop + gateH * 0.36,
      )
      ..lineTo(right, gateBottom)
      ..close();
    drawPaperPath(
      canvas,
      arch,
      fill: palette.paperEmerald,
      shadow: palette.paperShadow,
      offset: const Offset(3, 4),
      stroke: hovering ? palette.paperGold : PaperCraftTokens.woodWarm,
      strokeWidth: 2,
    );

    // Center door seam
    canvas.drawLine(
      Offset(cx, gateTop + gateH * 0.22),
      Offset(cx, gateBottom),
      Paint()
        ..color = palette.paperShadow
        ..strokeWidth = 2,
    );

    // Paper Mashrabiya lattice window inside the upper arch
    final latticeRect = Rect.fromCenter(
      center: Offset(cx, gateTop + gateH * 0.38),
      width: gateW * 0.62,
      height: gateH * 0.24,
    );
    drawPaperRRect(
      canvas,
      RRect.fromRectAndRadius(latticeRect, const Radius.circular(8)),
      fill: palette.paperIvory,
      shadow: palette.paperShadow,
      offset: const Offset(2, 2.5),
    );
    final gridPaint = Paint()
      ..color = palette.paperEmerald.withValues(alpha: 0.55)
      ..strokeWidth = 1.3;
    for (var i = 1; i <= 3; i++) {
      final gx = latticeRect.left + (latticeRect.width / 4) * i;
      canvas.drawLine(
        Offset(gx, latticeRect.top + 3),
        Offset(gx, latticeRect.bottom - 3),
        gridPaint,
      );
    }
    canvas.drawLine(
      Offset(latticeRect.left + 3, latticeRect.center.dy),
      Offset(latticeRect.right - 3, latticeRect.center.dy),
      gridPaint,
    );

    // Sliding Wooden Bolt across the double doors!
    final double boltSlide = switch (verdict) {
      StudioVerdict.idle => hovering ? 0.35 : 0.0,
      StudioVerdict.correct => springValue.clamp(0.0, 1.0),
      StudioVerdict.gentleNudge =>
        math.sin(springValue.clamp(0.0, 1.0) * math.pi) * 0.22,
    };
    final boltY = gateTop + gateH * 0.64;
    // Brass keeper loop on right door leaf
    final keeperRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(cx + gateW * 0.20, boltY),
        width: 16,
        height: 20,
      ),
      const Radius.circular(4),
    );
    drawPaperRRect(
      canvas,
      keeperRect,
      fill: verdict == StudioVerdict.correct
          ? palette.paperGold
          : PaperCraftTokens.ivoryMid,
      shadow: palette.paperShadow,
      offset: const Offset(2, 2),
    );

    final boltX =
        (cx - gateW * 0.24) + boltSlide * (gateW * 0.34);
    final bolt = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(boltX, boltY),
        width: gateW * 0.44,
        height: 12,
      ),
      const Radius.circular(5),
    );
    drawPaperRRect(
      canvas,
      bolt,
      fill: PaperCraftTokens.woodWarm,
      shadow: palette.paperShadow,
      offset: const Offset(2.5, 3),
    );

    // Safety Lantern suspended above the gate arch
    final lanternLit =
        verdict == StudioVerdict.correct || completedSteps >= totalSteps;
    drawPaperLantern(
      canvas,
      Offset(cx, gateTop + 4),
      inner.height * 0.19,
      lit: lanternLit,
      palette: palette,
    );

    // Knocking paper envelope outside the gate (left) & safe home chest (right)
    final envCenter = Offset(
      left - math.min(inner.width * 0.16, 44.0),
      gateBottom - 24,
    );
    final envRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: envCenter, width: 42, height: 28),
      const Radius.circular(6),
    );
    drawPaperRRect(
      canvas,
      envRect,
      fill: palette.paperIvory,
      shadow: palette.paperShadow,
      offset: const Offset(2.5, 3),
    );
    final flap = Path()
      ..moveTo(envRect.left, envRect.top)
      ..lineTo(envCenter.dx, envCenter.dy + 2)
      ..lineTo(envRect.right, envRect.top);
    canvas.drawPath(
      flap,
      Paint()
        ..color = PaperCraftTokens.coralDeep
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    drawPaperCircle(
      canvas,
      envCenter + const Offset(0, 2),
      4.5,
      fill: PaperCraftTokens.coral,
      shadow: PaperCraftTokens.ivoryShadow,
      offset: const Offset(1, 1.5),
    );

    // Home safe lantern row on the right showing secured steps
    final safeCenter = Offset(
      right + math.min(inner.width * 0.16, 44.0),
      gateBottom - 26,
    );
    final chest = RRect.fromRectAndRadius(
      Rect.fromCenter(center: safeCenter, width: 42, height: 32),
      const Radius.circular(7),
    );
    drawPaperRRect(
      canvas,
      chest,
      fill: PaperCraftTokens.woodWarm,
      shadow: palette.paperShadow,
      offset: const Offset(2.5, 3),
    );
    drawEightPointStar(
      canvas,
      safeCenter,
      7,
      verdict == StudioVerdict.correct ? palette.paperGold : palette.paperIvory,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant SafetyGateTablePainter oldDelegate) =>
      oldDelegate.palette != palette ||
      oldDelegate.verdict != verdict ||
      oldDelegate.springValue != springValue ||
      oldDelegate.completedSteps != completedSteps ||
      oldDelegate.hovering != hovering;
}
