/// Montessori tactile spring physics («ورق مقصوص» Paper & Foley Engine).
///
/// Control of error in Montessori tools comes from physical weight and rest,
/// never from red banners or buzzers. These four calibrated [SpringDescription]
/// presets model real classroom materials — Canson cardstock settling on wood,
/// a pebble snapping into a carved recess, a creased card hinge, and a gentle
/// fingertip press — while honouring [reduceMotion] across every controller.
library;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../../core/motion.dart';
import '../../theme/design_tokens.dart';

/// Standard Montessori spring presets tuned for 60/120 fps on Impeller.
abstract final class PaperSprings {
  /// A cut Canson card settling flat onto the table (ζ ≈ 0.74).
  static const SpringDescription paperSettle = SpringDescription(
    mass: 1.0,
    stiffness: 260.0,
    damping: 24.0,
  );

  /// A wooden piece or counting pebble snapping into its recessed slot (ζ ≈ 0.70).
  static const SpringDescription pebbleSnap = SpringDescription(
    mass: 0.9,
    stiffness: 380.0,
    damping: 26.0,
  );

  /// A heavy cardstock hinge folding or unfolding along its crease (ζ ≈ 0.82).
  static const SpringDescription cardFold = SpringDescription(
    mass: 1.1,
    stiffness: 210.0,
    damping: 25.0,
  );

  /// A soft tactile rebound under a child's or parent's fingertip (ζ ≈ 0.62).
  static const SpringDescription gentleBounce = SpringDescription(
    mass: 1.0,
    stiffness: 300.0,
    damping: 21.5,
  );

  /// Resting tolerance so spring simulations terminate cleanly in tests and UI.
  static const Tolerance tolerance = Tolerance(
    distance: 1e-3,
    velocity: 1e-3,
  );

  /// Builds a [SpringSimulation] between [start] and [end] with [tolerance].
  static SpringSimulation simulation(
    SpringDescription spring, {
    required double start,
    required double end,
    double velocity = 0.0,
  }) =>
      SpringSimulation(
        spring,
        start,
        end,
        velocity,
        tolerance: tolerance,
      );
}

/// Interactive wrapper that responds to touch with physical spring compression
/// and settles cleanly, while collapsing motion completely when [reduceMotion]
/// is active.
class PaperSpringPressable extends StatefulWidget {
  const PaperSpringPressable({
    super.key,
    required this.child,
    this.onTap,
    this.onTapFeedback,
    this.semanticLabel,
    this.spring = PaperSprings.gentleBounce,
    this.pressedScale = 0.96,
    this.pressedOffset = const Offset(1.5, 2.0),
    this.minTouchDimension = Dt.minTouchChild,
  }) : assert(pressedScale > 0 && pressedScale <= 1.0);

  final Widget child;
  final VoidCallback? onTap;

  /// Optional material haptic/foley callback triggered once on activation.
  final VoidCallback? onTapFeedback;

  final String? semanticLabel;
  final SpringDescription spring;

  /// Target scale at full press (`1.0` = unpressed).
  final double pressedScale;

  /// Slight shift toward the hard paper offset shadow when pressed.
  final Offset pressedOffset;

  /// Minimum interactive size (`56 dp` child Montessori standard by default).
  final double minTouchDimension;

  @override
  State<PaperSpringPressable> createState() => _PaperSpringPressableState();
}

class _PaperSpringPressableState extends State<PaperSpringPressable>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController.unbounded(
    value: 0.0,
    vsync: this,
  );
  bool _reducedMotion = false;

  bool get _enabled => widget.onTap != null;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = reduceMotion(context);
    if (_reducedMotion && _controller.isAnimating) {
      _controller
        ..stop()
        ..value = 0.0;
    }
  }

  void _driveTo(double target) {
    if (!mounted) return;
    if (_reducedMotion) {
      _controller
        ..stop()
        ..value = 0.0;
      return;
    }
    final velocity = _controller.velocity;
    _controller.animateWith(
      PaperSprings.simulation(
        widget.spring,
        start: _controller.value,
        end: target,
        velocity: velocity,
      ),
    );
  }

  void _activate() {
    if (!_enabled) return;
    widget.onTapFeedback?.call();
    widget.onTap?.call();
  }

  void _handleTapDown(TapDownDetails _) {
    if (!_enabled) return;
    _driveTo(1.0);
  }

  void _handleTapUp(TapUpDetails _) {
    if (!_enabled) return;
    _driveTo(0.0);
    _activate();
  }

  void _handleTapCancel() {
    if (!_enabled) return;
    _driveTo(0.0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = reduceMotion(context);
    final constrained = widget.minTouchDimension > 0
        ? ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: widget.minTouchDimension,
              minHeight: widget.minTouchDimension,
            ),
            child: widget.child,
          )
        : widget.child;

    return FocusableActionDetector(
      enabled: _enabled,
      shortcuts: const <ShortcutActivator, Intent>{
        SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _activate();
            return null;
          },
        ),
      },
      child: Semantics(
        container: true,
        button: true,
        enabled: _enabled,
        label: widget.semanticLabel,
        excludeSemantics: widget.semanticLabel != null,
        onTap: _enabled ? _activate : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: _enabled ? _handleTapDown : null,
          onTapUp: _enabled ? _handleTapUp : null,
          onTapCancel: _enabled ? _handleTapCancel : null,
          child: AnimatedBuilder(
            animation: _controller,
            child: constrained,
            builder: (context, child) {
              final t = reduced ? 0.0 : _controller.value.clamp(-0.25, 1.35);
              final scale = 1.0 - (1.0 - widget.pressedScale) * t;
              final dx = widget.pressedOffset.dx * t;
              final dy = widget.pressedOffset.dy * t;
              return Transform.translate(
                offset: Offset(dx, dy),
                child: Transform.scale(
                  scale: scale,
                  child: child,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
