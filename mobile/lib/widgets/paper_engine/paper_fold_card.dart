/// 3D perspective folding paper card («ورق مقصوص» Paper & Foley Engine).
///
/// Models a physical creased Canson card that folds and unfolds in 3D space
/// using `Matrix4.identity()..setEntry(3, 2, perspective)` with `rotateX` or
/// `rotateY` around the crease hinge and a dynamic solid paper shadow that
/// lifts away from the table mid-fold without `MaskFilter.blur`.
///
/// When [reduceMotion] is active, 3D rotation is bypassed and the card snaps
/// cleanly to its target face.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/haptics.dart';
import '../../core/motion.dart';
import '../../theme/app_colors.dart';
import '../../theme/design_tokens.dart';
import 'paper_spring.dart';
import 'paper_surface.dart';

/// Hinge direction along which [PaperFoldCard] creases.
enum PaperFoldAxis {
  /// Horizontal crease (`rotateX`) — unfolds top-to-bottom like a flap card.
  horizontal,

  /// Vertical crease (`rotateY`) — unfolds like a book leaf (RTL/LTR aware).
  vertical,
}

/// A two-sided or hinged paper card that folds in 3D perspective.
///
/// - When [back] is provided: `unfolded == false` displays [front] (`0 rad`),
///   and `unfolded == true` rotates `180°` (`π rad`) around the crease to
///   reveal [back] right-side up (never mirror-reversed).
/// - When [back] is `null`: `unfolded == true` lays [front] flat (`0 rad`),
///   and `unfolded == false` folds [front] closed (`π / 2 rad`) along the
///   hinge edge.
class PaperFoldCard extends StatefulWidget {
  const PaperFoldCard({
    super.key,
    required this.front,
    this.back,
    this.unfolded = false,
    this.onFoldChanged,
    this.axis = PaperFoldAxis.vertical,
    this.tone = PaperTone.adaptive,
    this.backTone,
    this.padding = const EdgeInsets.all(Dt.s16),
    this.borderRadius = Dt.rCard,
    this.restShadowOffset = const Offset(3, 4),
    this.liftShadowOffset = const Offset(8, 10),
    this.perspective = 0.001,
    this.spring = PaperSprings.cardFold,
    this.enableFoley = true,
    this.semanticLabel,
  }) : assert(perspective > 0 && perspective <= 0.01);

  final Widget front;
  final Widget? back;

  /// Current fold state (`false` = folded/front, `true` = unfolded/back).
  final bool unfolded;

  /// Optional tap callback toggling the fold state.
  final ValueChanged<bool>? onFoldChanged;

  final PaperFoldAxis axis;
  final PaperTone tone;
  final PaperTone? backTone;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final Offset restShadowOffset;
  final Offset liftShadowOffset;
  final double perspective;
  final SpringDescription spring;

  /// Plays [Haptics.paperFold] on user-initiated tap when true.
  final bool enableFoley;

  final String? semanticLabel;

  @override
  State<PaperFoldCard> createState() => _PaperFoldCardState();
}

class _PaperFoldCardState extends State<PaperFoldCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController.unbounded(
    value: widget.unfolded ? 1.0 : 0.0,
    vsync: this,
  );
  bool _reducedMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = reduceMotion(context);
    if (_reducedMotion && _controller.isAnimating) {
      _controller
        ..stop()
        ..value = widget.unfolded ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant PaperFoldCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.unfolded != widget.unfolded) {
      _animateTo(widget.unfolded ? 1.0 : 0.0);
    }
  }

  void _animateTo(double target) {
    if (!mounted) return;
    if (_reducedMotion) {
      _controller
        ..stop()
        ..value = target;
      return;
    }
    _controller.animateWith(
      PaperSprings.simulation(
        widget.spring,
        start: _controller.value,
        end: target,
        velocity: _controller.velocity,
      ),
    );
  }

  void _handleTap() {
    final handler = widget.onFoldChanged;
    if (handler == null) return;
    if (widget.enableFoley) {
      Haptics.paperFold();
    }
    handler(!widget.unfolded);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Builds the 3D perspective transform matrix for the current fold angle.
  Matrix4 _buildTransform(double angle, {required bool isRtl}) {
    final matrix = Matrix4.identity()..setEntry(3, 2, widget.perspective);
    if (widget.axis == PaperFoldAxis.horizontal) {
      matrix.rotateX(angle);
    } else {
      final signed = isRtl ? -angle : angle;
      matrix.rotateY(signed);
    }
    return matrix;
  }

  @override
  Widget build(BuildContext context) {
    final reduced = reduceMotion(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final palette = context.colors;
    final interactive = widget.onFoldChanged != null;

    final alignment = widget.back != null
        ? Alignment.center
        : (widget.axis == PaperFoldAxis.horizontal
            ? Alignment.topCenter
            : (isRtl ? Alignment.centerRight : Alignment.centerLeft));

    Widget folded = AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final target = widget.unfolded ? 1.0 : 0.0;
        final raw = reduced ? target : _controller.value;
        final clamped = raw.clamp(0.0, 1.0);
        final lift = math.sin(clamped * math.pi).clamp(0.0, 1.0);
        final dynamicShadow = Offset.lerp(
          widget.restShadowOffset,
          widget.liftShadowOffset,
          lift,
        )!;

        if (widget.back != null) {
          final showBack = clamped >= 0.5;
          final faceTone = showBack ? (widget.backTone ?? widget.tone) : widget.tone;
          final faceChild = showBack ? widget.back! : widget.front;
          final resolved = ResolvedPaperColors.resolve(palette, faceTone);

          // Counter-rotate past 90 degrees so the back face is upright, never mirrored.
          final angle = reduced
              ? 0.0
              : (showBack ? (clamped - 1.0) * math.pi : clamped * math.pi);

          return Transform(
            alignment: alignment,
            transform: _buildTransform(angle, isRtl: isRtl),
            child: Stack(
              children: [
                PaperCutCard(
                  tone: faceTone,
                  padding: widget.padding,
                  borderRadius: widget.borderRadius,
                  shadowOffset: dynamicShadow,
                  child: faceChild,
                ),
                Positioned.fill(
                  child: ExcludeSemantics(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _PaperCreasePainter(
                          axis: widget.axis,
                          creaseColor: resolved.edge,
                          lift: lift,
                          shadowOffset: dynamicShadow,
                          borderRadius: widget.borderRadius,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        // Single-flap hinge mode (`back == null`): 0 = folded 86 deg, 1 = open flat.
        final flapAngle = reduced ? 0.0 : (1.0 - clamped) * (math.pi * 0.48);
        if (reduced && !widget.unfolded) {
          return const SizedBox.shrink();
        }
        return Transform(
          alignment: alignment,
          transform: _buildTransform(flapAngle, isRtl: isRtl),
          child: PaperCutCard(
            tone: widget.tone,
            padding: widget.padding,
            borderRadius: widget.borderRadius,
            shadowOffset: dynamicShadow,
            child: widget.front,
          ),
        );
      },
    );

    if (interactive) {
      folded = FocusableActionDetector(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
        },
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _handleTap();
              return null;
            },
          ),
        },
        child: Semantics(
          container: true,
          button: true,
          toggled: widget.unfolded,
          label: widget.semanticLabel,
          onTap: _handleTap,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: _handleTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minWidth: Dt.minTouchChild,
                minHeight: Dt.minTouchChild,
              ),
              child: folded,
            ),
          ),
        ),
      );
    }

    return folded;
  }
}

/// Draws a subtle tactile paper crease line along the card's fold hinge.
class _PaperCreasePainter extends CustomPainter {
  const _PaperCreasePainter({
    required this.axis,
    required this.creaseColor,
    required this.lift,
    required this.shadowOffset,
    required this.borderRadius,
  });

  final PaperFoldAxis axis;
  final Color creaseColor;
  final double lift;
  final Offset shadowOffset;
  final double borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final sheetWidth = size.width - math.max(0.0, shadowOffset.dx);
    final sheetHeight = size.height - math.max(0.0, shadowOffset.dy);
    if (sheetWidth <= 4 || sheetHeight <= 4) return;

    final paint = Paint()
      ..color = creaseColor.withValues(alpha: (0.22 + 0.35 * lift).clamp(0.0, 0.7))
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final inset = math.min(borderRadius * 0.6, 12.0);
    if (axis == PaperFoldAxis.horizontal) {
      final y = sheetHeight * 0.5;
      canvas.drawLine(Offset(inset, y), Offset(sheetWidth - inset, y), paint);
    } else {
      final x = sheetWidth * 0.5;
      canvas.drawLine(Offset(x, inset), Offset(x, sheetHeight - inset), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PaperCreasePainter oldDelegate) =>
      oldDelegate.axis != axis ||
      oldDelegate.creaseColor != creaseColor ||
      oldDelegate.lift != lift ||
      oldDelegate.shadowOffset != shadowOffset ||
      oldDelegate.borderRadius != borderRadius;
}
