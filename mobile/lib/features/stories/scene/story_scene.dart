/// A story page drawn as «ورق مقصوص» — paper pieces on a paper ground.
///
/// A scene is one backdrop (assets/svg/stories/bg_*.svg, 360×240) and a few
/// props (240×240 each) placed on it. They stay separate pieces on purpose:
/// that is what lets a page move like layered paper — near pieces slide
/// further than far ones while the page is being turned (parallax), a few of
/// them breathe, sway or twinkle while it rests, and touching any drawn prop
/// elicits a calm 380 ms Montessori spring pulse ([PropPaperRipplePainter] +
/// [Haptics.selection]) with zero evaluative text or extra pieces.
///
/// Motion follows the app's rule (core/motion.dart): with the system's
/// "remove animations" on, the idle loop does not run, nothing slides on a
/// turn, and prop touches stay visually still.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../core/haptics.dart';
import '../../../core/motion.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_palette.dart';

/// How a piece moves while the page rests.
enum SceneMotion {
  /// Does not move.
  still,

  /// Leans side to side from its base, like a plant or a child rocking.
  sway,

  /// Rises and settles, like breathing or a bird hopping.
  bob,

  /// Swells a little and back.
  breathe,

  /// Fades in and out, for stars.
  twinkle,

  /// Wanders a few points sideways, for clouds.
  drift,
}

/// One paper piece on a scene.
@immutable
class SceneLayer {
  const SceneLayer(
    this.piece, {
    required this.x,
    this.y = .97,
    this.size = .8,
    this.depth = .5,
    this.motion = SceneMotion.still,
    this.flip = false,
    this.phase = 0,
  });

  /// The file name under assets/svg/stories/, without `.svg`.
  final String piece;

  /// Centre of the piece across the frame, 0 (left) … 1 (right). Physical,
  /// not directional: a picture is not mirrored for Arabic.
  final double x;

  /// Where the bottom of the piece's 240-box sits, as a fraction of the frame
  /// height. People and furniture stand on .97, the floor line.
  final double y;

  /// The piece's 240-box edge as a fraction of the frame height. All people
  /// share .8, so a child stands about two-thirds as tall as a parent.
  final double size;

  /// 0 far … 1 near: how far the piece slides while the page turns.
  final double depth;

  final SceneMotion motion;

  /// Mirror the piece (to face the other way).
  final bool flip;

  /// Offset in the idle loop, 0 … 1, so two swaying pieces are not in step.
  final double phase;
}

@immutable
class StoryScene {
  const StoryScene(this.backdrop, this.layers);

  /// A bg_* file under assets/svg/stories/, without `.svg`.
  final String backdrop;
  final List<SceneLayer> layers;
}

String scenePieceAsset(String piece) => 'assets/svg/stories/$piece.svg';

/// The frame every scene is drawn in.
const kSceneAspect = 3 / 2;

/// Duration of the one-shot tactile prop response (`380 ms`, never looping).
const Duration kStoryPropPulseDuration = Duration(milliseconds: 380);

/// One scene, drawn to fill a 3:2 frame.
class StorySceneView extends StatefulWidget {
  const StorySceneView({
    super.key,
    required this.scene,
    this.parallax = 0,
    this.animate = true,
    this.semanticLabel,
  });

  final StoryScene scene;

  /// The page's distance from rest while turning, −1 … 1. Pieces shift by
  /// it times their depth.
  final double parallax;

  /// Whether the idle loop and tactile prop pulse may run (the shelf's small
  /// covers keep still; the open page breathes and responds to touch).
  final bool animate;

  /// What the picture shows, for a screen reader. Null → decorative.
  final String? semanticLabel;

  @override
  State<StorySceneView> createState() => StorySceneViewState();
}

class StorySceneViewState extends State<StorySceneView>
    with TickerProviderStateMixin {
  late final AnimationController _idle = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 6),
  );

  /// One-shot 380 ms physical rebound controller for On-Task Tactile Prop
  /// Response; stops immediately on completion.
  late final AnimationController _propPulse = AnimationController(
    vsync: this,
    duration: kStoryPropPulseDuration,
  );

  int? _touchedIndex;
  int _propTouchCount = 0;

  /// Visible for tests: the reduce-motion contract is pinned, not assumed.
  @visibleForTesting
  bool get idleLooping => _idle.isAnimating;

  /// Index of the most recently touched prop layer in [StoryScene.layers].
  @visibleForTesting
  int? get lastTouchedPropIndex => _touchedIndex;

  /// Total tactile prop touches handled by this scene view.
  @visibleForTesting
  int get propTouchCount => _propTouchCount;

  /// Whether the 380 ms prop rebound pulse is currently in flight.
  @visibleForTesting
  bool get propResponding => _propPulse.isAnimating;

  bool get _moves =>
      widget.animate &&
      widget.scene.layers.any((l) => l.motion != SceneMotion.still);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncIdle();
    if (reduceMotion(context) && _propPulse.isAnimating) {
      _propPulse
        ..stop()
        ..value = 0;
    }
  }

  @override
  void didUpdateWidget(StorySceneView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scene != widget.scene) {
      _touchedIndex = null;
      _propPulse
        ..stop()
        ..value = 0;
    }
    if (oldWidget.animate != widget.animate ||
        oldWidget.scene != widget.scene) {
      _syncIdle();
    }
  }

  void _syncIdle() {
    if (_moves) {
      syncLoop(context, _idle);
    } else {
      _idle
        ..stop()
        ..value = 0;
    }
  }

  void _handlePropTap(int index) {
    if (!mounted || !widget.animate) return;
    Haptics.selection();
    final still = reduceMotion(context);
    setState(() {
      _touchedIndex = index;
      _propTouchCount++;
    });
    if (still) {
      _propPulse
        ..stop()
        ..value = 0;
      return;
    }
    _propPulse.forward(from: 0);
  }

  @override
  void dispose() {
    _propPulse.dispose();
    _idle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still = reduceMotion(context);
    final palette = context.colors;
    final parallax = still ? 0.0 : widget.parallax.clamp(-1.0, 1.0);
    final layers = widget.scene.layers;
    final picture = AspectRatio(
      aspectRatio: kSceneAspect,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          final h = box.maxHeight;
          return ClipRect(
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned.fill(
                  child: SvgPicture.asset(
                    scenePieceAsset(widget.scene.backdrop),
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                  ),
                ),
                for (var i = 0; i < layers.length; i++)
                  _positioned(
                    index: i,
                    layer: layers[i],
                    w: w,
                    h: h,
                    parallax: parallax,
                    still: still,
                    palette: palette,
                  ),
              ],
            ),
          );
        },
      ),
    );
    final label = widget.semanticLabel;
    return label == null
        ? ExcludeSemantics(child: picture)
        : Semantics(image: true, label: label, child: picture);
  }

  Widget _positioned({
    required int index,
    required SceneLayer layer,
    required double w,
    required double h,
    required double parallax,
    required bool still,
    required AppPalette palette,
  }) {
    final side = h * layer.size;
    final left = layer.x * w - side / 2 + parallax * layer.depth * w * .12;
    final top = layer.y * h - side;
    Widget piece = SvgPicture.asset(
      scenePieceAsset(layer.piece),
      width: side,
      height: side,
      excludeFromSemantics: true,
    );
    if (layer.flip) {
      piece = Transform.flip(flipX: true, child: piece);
    }
    if (layer.motion != SceneMotion.still && widget.animate) {
      piece = AnimatedBuilder(
        animation: _idle,
        child: piece,
        builder: (context, child) =>
            _moved(layer, (_idle.value + layer.phase) % 1, side, child!),
      );
    }

    if (widget.animate) {
      piece = AnimatedBuilder(
        animation: _propPulse,
        child: piece,
        builder: (context, child) {
          final active =
              !still && _touchedIndex == index && _propPulse.isAnimating;
          if (!active) return child!;
          final u = _propPulse.value.clamp(0.0, 1.0);
          final envelope = math.sin(u * math.pi) * (1.0 - 0.30 * u);
          final scale = 1.0 + 0.085 * envelope;
          final tilt = 0.065 * math.sin(u * 2.0 * math.pi) * (1.0 - u);

          return Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: CustomPaint(
                  painter: PropPaperRipplePainter(
                    progress: u,
                    ringColor: palette.paperGold,
                    shadowColor: palette.paperShadow,
                  ),
                ),
              ),
              Transform.rotate(
                angle: tilt,
                alignment: Alignment.bottomCenter,
                child: Transform.scale(
                  scale: scale,
                  alignment: Alignment.bottomCenter,
                  child: child,
                ),
              ),
            ],
          );
        },
      );

      piece = GestureDetector(
        key: ValueKey('story_prop_${index}_${layer.piece}'),
        behavior: HitTestBehavior.translucent,
        excludeFromSemantics: true,
        onTap: () => _handlePropTap(index),
        child: piece,
      );
    }

    return Positioned(
      left: left,
      top: top,
      width: side,
      height: side,
      child: piece,
    );
  }

  /// One frame of a piece's idle motion. `t` runs 0 … 1 around the loop.
  static Widget _moved(SceneLayer layer, double t, double side, Widget child) {
    final wave = math.sin(t * 2 * math.pi);
    switch (layer.motion) {
      case SceneMotion.still:
        return child;
      case SceneMotion.sway:
        return Transform.rotate(
          angle: wave * .035,
          alignment: Alignment.bottomCenter,
          child: child,
        );
      case SceneMotion.bob:
        return Transform.translate(
          offset: Offset(0, -side * .018 * (wave + 1)),
          child: child,
        );
      case SceneMotion.breathe:
        return Transform.scale(
          scale: 1 + .025 * wave,
          alignment: Alignment.bottomCenter,
          child: child,
        );
      case SceneMotion.twinkle:
        return Opacity(opacity: .7 + .3 * (wave + 1) / 2, child: child);
      case SceneMotion.drift:
        return Transform.translate(
          offset: Offset(side * .05 * wave, 0),
          child: child,
        );
    }
  }
}

/// Thin expanding paper-cut ripple ring drawn behind a touched story prop for
/// 380 ms with a solid offset paper shadow — zero blur and zero `saveLayer`.
class PropPaperRipplePainter extends CustomPainter {
  const PropPaperRipplePainter({
    required this.progress,
    required this.ringColor,
    required this.shadowColor,
  });

  final double progress;
  final Color ringColor;
  final Color shadowColor;

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    if (size.isEmpty || p <= 0.0 || p >= 1.0) return;

    final center = Offset(size.width * 0.5, size.height * 0.56);
    final maxR = size.shortestSide * 0.46;
    final radius = maxR * (0.38 + 0.62 * Curves.easeOutCubic.transform(p));
    final fade = (1.0 - p).clamp(0.0, 1.0);
    final stroke = 1.8 * (0.55 + 0.45 * fade);

    // 1. Crisp solid offset paper shadow ring.
    canvas.drawCircle(
      center + const Offset(1.6, 2.0),
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = shadowColor.withValues(alpha: 0.34 * fade),
    );

    // 2. Golden paper-cut ripple ring.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = ringColor.withValues(alpha: 0.85 * fade),
    );
  }

  @override
  bool shouldRepaint(covariant PropPaperRipplePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.ringColor != ringColor ||
      oldDelegate.shadowColor != shadowColor;
}
