/// Paper-Cut 10-station trail map (`EduLevelSelectionScreen`), pause sheet,
/// calm completion dialog, and session-closing ritual for the four Montessori
/// Co-Play educational games.
library;

import 'dart:math' as math;

import 'package:almorabbi/core/haptics.dart';
import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_palette.dart';
import '../../../theme/design_tokens.dart';
import 'edu_game_models.dart';
import 'paper_game_art.dart';

/// 10-station warm paper-cut trail map replacing the legacy neon grid.
class EduLevelSelectionScreen extends StatelessWidget {
  final EduGameTheme theme;
  final EduGameProgress progress;
  final void Function(int level) onPlay;
  final VoidCallback onBack;

  const EduLevelSelectionScreen({
    super.key,
    required this.theme,
    required this.progress,
    required this.onPlay,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final highest = progress.highestUnlockedLevel;
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.paperEmerald,
        foregroundColor: colors.paperIvory,
        iconTheme: IconThemeData(color: colors.paperIvory),
        titleTextStyle: Theme.of(context).appBarTheme.titleTextStyle?.copyWith(
              color: colors.paperIvory,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
        title: Text(theme.localizedName(context)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: onBack,
        ),
      ),
      body: SafeArea(
        child: ListView(
          key: const ValueKey('paper_trail_scroll'),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
          children: [
            _StudioHeroCard(theme: theme, highestUnlocked: highest),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                l10n.eduGameChooseLevel,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: colors.ink,
                      fontWeight: FontWeight.w800,
                    ),
              ),
            ),
            const SizedBox(height: 12),
            _PaperTrailMap(
              key: const ValueKey('paper_trail_map'),
              theme: theme,
              progress: progress,
              highestUnlocked: highest,
              onPlay: onPlay,
            ),
          ],
        ),
      ),
    );
  }
}

class _StudioHeroCard extends StatelessWidget {
  const _StudioHeroCard({
    required this.theme,
    required this.highestUnlocked,
  });

  final EduGameTheme theme;
  final int highestUnlocked;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isAr = Localizations.localeOf(context).languageCode != 'en';
    final badgeText = isAr
        ? 'طاولة مونتيسوري مشتركة • محطة $highestUnlocked من ١٠'
        : 'Co-Play Montessori Studio • Station $highestUnlocked of 10';

    return RepaintBoundary(
      child: CustomPaint(
        painter: _HeroPaperPainter(palette: colors),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 18, 21, 22),
          child: Row(
            children: [
              PaperGameArtBadge(kind: theme.studioKind, size: 70),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      badgeText,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: colors.isDark
                                ? colors.paperGold
                                : colors.primaryDeep,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      theme.localizedName(context),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            color: colors.ink,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      theme.localizedDescription(context),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                            height: 1.45,
                          ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroPaperPainter extends CustomPainter {
  const _HeroPaperPainter({required this.palette});

  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width - 3, size.height - 4),
      const Radius.circular(Dt.rCard),
    );
    drawPaperRRect(
      canvas,
      rect,
      fill: palette.surfaceAlt,
      shadow: palette.isDark ? palette.paperShadow : palette.corner.cardShadow,
      offset: const Offset(3, 4),
      stroke: palette.track,
    );
    drawEightPointStar(
      canvas,
      Offset(size.width - 26, 22),
      6,
      palette.paperGold,
    );
  }

  @override
  bool shouldRepaint(covariant _HeroPaperPainter oldDelegate) =>
      oldDelegate.palette != palette;
}

/// Winding 10-station paper path drawn over soft emerald paper hills.
class _PaperTrailMap extends StatelessWidget {
  const _PaperTrailMap({
    super.key,
    required this.theme,
    required this.progress,
    required this.highestUnlocked,
    required this.onPlay,
  });

  final EduGameTheme theme;
  final EduGameProgress progress;
  final int highestUnlocked;
  final void Function(int level) onPlay;

  // Normalized alignments (-1..1) giving the winding paper trail rhythm while
  // letting each station expand freely under large accessibility text scales.
  static const List<double> _stationAlignments = <double>[
    -0.76,
    0.64,
    -0.52,
    0.76,
    -0.68,
    0.62,
    -0.56,
    0.72,
    -0.44,
    0.04,
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final stationWidth = math.min(232.0, math.max(172.0, width * 0.58));

        return RepaintBoundary(
          child: Stack(
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _PaperTrailBackdropPainter(
                    palette: colors,
                    alignments: _stationAlignments,
                    stationWidth: stationWidth,
                    highestUnlocked: highestUnlocked,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 18, 15, 22),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < 10; i++)
                      Padding(
                        padding: EdgeInsets.only(bottom: i == 9 ? 0 : 12),
                        child: Align(
                          alignment: Alignment(_stationAlignments[i], 0),
                          child: SizedBox(
                            width: stationWidth,
                            child: _PaperStationNode(
                              key: ValueKey('paper_trail_station_${i + 1}'),
                              level: i + 1,
                              unlocked: (i + 1) <= highestUnlocked,
                              isCurrent: (i + 1) == highestUnlocked,
                              litLanterns: progress.levels[i + 1]?.bestStars ?? 0,
                              onTap: (i + 1) <= highestUnlocked
                                  ? () => onPlay(i + 1)
                                  : null,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _PaperTrailBackdropPainter extends CustomPainter {
  const _PaperTrailBackdropPainter({
    required this.palette,
    required this.alignments,
    required this.stationWidth,
    required this.highestUnlocked,
  });

  final AppPalette palette;
  final List<double> alignments;
  final double stationWidth;
  final int highestUnlocked;

  @override
  void paint(Canvas canvas, Size size) {
    final board = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width - 3, size.height - 4),
      const Radius.circular(Dt.rCard),
    );
    drawPaperRRect(
      canvas,
      board,
      fill: palette.isDark ? palette.surface : palette.corner.card,
      shadow: palette.isDark ? palette.paperShadow : palette.corner.cardShadow,
      offset: const Offset(3, 4),
      stroke: palette.track,
    );

    canvas.save();
    canvas.clipRRect(board);

    // Soft decorative paper hills along edges
    final hillA = Path()
      ..moveTo(0, size.height * 0.34)
      ..quadraticBezierTo(
        size.width * 0.45,
        size.height * 0.28,
        size.width,
        size.height * 0.38,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      hillA,
      Paint()
        ..color = palette.paperEmerald.withValues(
          alpha: palette.isDark ? 0.14 : 0.07,
        ),
    );

    final hillB = Path()
      ..moveTo(0, size.height * 0.72)
      ..quadraticBezierTo(
        size.width * 0.55,
        size.height * 0.65,
        size.width,
        size.height * 0.76,
      )
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      hillB,
      Paint()
        ..color = palette.paperEmerald.withValues(
          alpha: palette.isDark ? 0.22 : 0.11,
        ),
    );

    final innerWidth = math.max(1.0, size.width - 27 - stationWidth);
    final innerHeight = math.max(1.0, size.height - 40);
    final stepY = innerHeight / alignments.length;
    final centers = <Offset>[
      for (var i = 0; i < alignments.length; i++)
        Offset(
          12 + ((alignments[i] + 1) / 2) * innerWidth + stationWidth / 2,
          18 + stepY * (i + 0.5),
        ),
    ];

    // Winding paper ribbon connecting stations 1 -> 10
    if (centers.length >= 2) {
      for (var i = 0; i < centers.length - 1; i++) {
        final a = centers[i];
        final b = centers[i + 1];
        final midY = (a.dy + b.dy) / 2;
        final seg = Path()
          ..moveTo(a.dx, a.dy)
          ..cubicTo(a.dx, midY, b.dx, midY, b.dx, b.dy);

        final activeSegment = (i + 2) <= highestUnlocked;
        canvas.save();
        canvas.translate(2, 3);
        canvas.drawPath(
          seg,
          Paint()
            ..color = palette.paperShadow.withValues(alpha: 0.35)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 12
            ..strokeCap = StrokeCap.round,
        );
        canvas.restore();

        canvas.drawPath(
          seg,
          Paint()
            ..color = activeSegment ? palette.paperGold : palette.track
            ..style = PaintingStyle.stroke
            ..strokeWidth = 10
            ..strokeCap = StrokeCap.round,
        );
      }
    }

    // Sparse paper-cut eight-point stars & sprouts
    drawEightPointStar(
      canvas,
      Offset(size.width * 0.86, 48),
      7,
      PaperCraftTokens.starTeal.withValues(alpha: 0.55),
    );
    drawEightPointStar(
      canvas,
      Offset(size.width * 0.14, size.height * 0.48),
      6,
      palette.paperGold.withValues(alpha: 0.75),
    );
    drawEightPointStar(
      canvas,
      Offset(size.width * 0.84, size.height * 0.84),
      7,
      PaperCraftTokens.coral.withValues(alpha: 0.75),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PaperTrailBackdropPainter oldDelegate) =>
      oldDelegate.palette != palette ||
      oldDelegate.stationWidth != stationWidth ||
      oldDelegate.highestUnlocked != highestUnlocked;
}

class _PaperStationNode extends StatelessWidget {
  const _PaperStationNode({
    super.key,
    required this.level,
    required this.unlocked,
    required this.isCurrent,
    required this.litLanterns,
    this.onTap,
  });

  final int level;
  final bool unlocked;
  final bool isCurrent;
  final int litLanterns;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tier =
        GameTier.values[math.min((level - 1) ~/ 2, GameTier.values.length - 1)];

    final cardFill = unlocked
        ? (isCurrent ? colors.paperEmerald : colors.surfaceAlt)
        : colors.surfaceAlt.withValues(alpha: 0.72);
    final inkColor = unlocked
        ? (isCurrent ? colors.paperIvory : colors.ink)
        : colors.textSecondary;

    return Opacity(
      opacity: unlocked ? 1.0 : 0.62,
      child: CustomPaint(
        painter: _StationCardPainter(
          fill: cardFill,
          shadow: colors.paperShadow,
          border: isCurrent ? colors.paperGold : colors.track,
        ),
        child: Padding(
          padding: const EdgeInsets.only(right: 3, bottom: 4),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: Dt.minTouchChild,
                ),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  child: Row(
                    children: [
                      _StationMedallion(
                        level: level,
                        unlocked: unlocked,
                        isCurrent: isCurrent,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              tier.localizedLabel(context),
                              maxLines: 3,
                              style: Theme.of(context)
                                  .textTheme
                                  .labelMedium
                                  ?.copyWith(
                                    color: inkColor,
                                    fontWeight: FontWeight.w800,
                                  ),
                            ),
                            const SizedBox(height: 4),
                            if (unlocked)
                              PaperLanternTrio(
                                litCount: litLanterns,
                                lanternHeight: 20,
                              )
                            else
                              Icon(
                                Icons.lock_outline_rounded,
                                size: 17,
                                color: colors.textSecondary,
                              ),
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
      ),
    );
  }
}

class _StationMedallion extends StatelessWidget {
  const _StationMedallion({
    required this.level,
    required this.unlocked,
    required this.isCurrent,
  });

  final int level;
  final bool unlocked;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bg = isCurrent
        ? colors.paperGold
        : (unlocked ? colors.paperEmerald : colors.track);
    final fg = isCurrent
        ? PaperCraftTokens.paperInk
        : (unlocked ? colors.paperIvory : colors.textSecondary);

    return CustomPaint(
      painter: _CircleTokenPainter(
        fill: bg,
        shadow: colors.paperShadow,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 46, minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Center(
            child: Text(
              '$level',
              style: TextStyle(
                color: fg,
                fontSize: 19,
                fontWeight: FontWeight.w900,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CircleTokenPainter extends CustomPainter {
  const _CircleTokenPainter({required this.fill, required this.shadow});

  final Color fill;
  final Color shadow;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (math.min(size.width, size.height) - 3) / 2;
    drawPaperCircle(
      canvas,
      Offset(r, r),
      r,
      fill: fill,
      shadow: shadow,
      offset: const Offset(2, 2.5),
    );
  }

  @override
  bool shouldRepaint(covariant _CircleTokenPainter oldDelegate) =>
      oldDelegate.fill != fill || oldDelegate.shadow != shadow;
}

class _StationCardPainter extends CustomPainter {
  const _StationCardPainter({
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
      strokeWidth: 1.4,
    );
  }

  @override
  bool shouldRepaint(covariant _StationCardPainter oldDelegate) =>
      oldDelegate.fill != fill ||
      oldDelegate.shadow != shadow ||
      oldDelegate.border != border;
}

/// Pause overlay with resume / restart / quit actions styled in «ورق مقصوص».
class EduPauseOverlay extends StatelessWidget {
  final EduGameTheme theme;
  final VoidCallback onResume;
  final VoidCallback onRestart;
  final VoidCallback onQuit;

  const EduPauseOverlay({
    super.key,
    required this.theme,
    required this.onResume,
    required this.onRestart,
    required this.onQuit,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.colors;

    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.45),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: CustomPaint(
            painter: _StationCardPainter(
              fill: colors.surface,
              shadow: colors.paperShadow,
              border: colors.track,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 27, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    cleanPaperCopy(l10n.eduGamePaused),
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: colors.ink,
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  const SizedBox(height: 20),
                  _PauseButton(
                    icon: Icons.play_arrow_rounded,
                    label: l10n.eduGameResume,
                    primary: true,
                    onTap: onResume,
                  ),
                  const SizedBox(height: 10),
                  _PauseButton(
                    icon: Icons.replay_rounded,
                    label: l10n.eduGameRestartLevel,
                    onTap: onRestart,
                  ),
                  const SizedBox(height: 10),
                  _PauseButton(
                    icon: Icons.exit_to_app_rounded,
                    label: l10n.eduGameQuit,
                    onTap: onQuit,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PauseButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool primary;

  const _PauseButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.primary = false,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minWidth: double.infinity,
        minHeight: Dt.minTouchChild,
      ),
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size.fromHeight(Dt.minTouchChild),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          backgroundColor: primary ? colors.paperEmerald : colors.surfaceAlt,
          foregroundColor: primary ? colors.paperIvory : colors.ink,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Dt.rButton),
            side: BorderSide(color: colors.track),
          ),
        ),
        icon: Icon(icon),
        label: Text(
          label,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        onPressed: onTap,
      ),
    );
  }
}

/// Calm paper-cut result dialog shown after a level completes (no casino points).
class EduResultDialog extends StatelessWidget {
  final EduGameTheme theme;
  final EduGameResult result;
  final VoidCallback? onNext;
  final VoidCallback onReplay;
  final VoidCallback onExit;

  const EduResultDialog({
    super.key,
    required this.theme,
    required this.result,
    this.onNext,
    required this.onReplay,
    required this.onExit,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.colors;
    final hasNext = onNext != null && result.completed;

    return PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Dt.rCard),
          side: BorderSide(color: colors.track),
        ),
        title: Row(
          children: [
            PaperGameArtBadge(kind: theme.studioKind, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                cleanPaperCopy(
                  result.completed
                      ? l10n.eduGameLevelComplete
                      : l10n.eduGameOver,
                ),
                style: TextStyle(
                  color: colors.ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            PaperLanternTrio(
              litCount: result.stars,
              lanternHeight: 40,
            ),
            const SizedBox(height: 16),
            Text(
              l10n.eduGameCorrectAnswers(
                result.correctAnswers,
                result.totalQuestions,
              ),
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.ink,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (!result.completed) ...[
              const SizedBox(height: 12),
              Text(
                l10n.eduGameTryAgain,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textSecondary,
                  height: 1.45,
                ),
              ),
            ],
          ],
        ),
        actions: [
          if (hasNext)
            TextButton(
              onPressed: onNext,
              child: Text(
                l10n.eduGameNextLevel,
                style: TextStyle(
                  color: colors.isDark ? colors.paperGold : colors.primaryDeep,
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          TextButton(
            onPressed: onReplay,
            child: Text(
              l10n.eduGameReplay,
              style: TextStyle(color: colors.ink, fontSize: 16),
            ),
          ),
          TextButton(
            onPressed: onExit,
            child: Text(
              l10n.eduGameQuit,
              style: TextStyle(color: colors.textSecondary, fontSize: 16),
            ),
          ),
        ],
      ),
    );
  }
}

/// Helper to show the result dialog from a game runner.
Future<void> showEduResultDialog({
  required BuildContext context,
  required EduGameTheme theme,
  required EduGameResult result,
  VoidCallback? onNext,
  required VoidCallback onReplay,
  required VoidCallback onExit,
}) {
  return showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => EduResultDialog(
      theme: theme,
      result: result,
      onNext: onNext,
      onReplay: onReplay,
      onExit: onExit,
    ),
  );
}

/// Tactile Foley haptic helpers.
void lightHaptic() => Haptics.success();
void mediumHaptic() => Haptics.selection(sound: false);
void errorHaptic() => Haptics.selection(sound: false);

/// The low-persuasive disengagement exit ritual when the child time cap ends.
Future<void> showEduClosingScreen({
  required BuildContext context,
  required EduGameTheme theme,
  required EduGameResult result,
  required VoidCallback onLeave,
}) {
  final l10n = AppLocalizations.of(context);
  final colors = context.colors;
  return showDialog(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: colors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: colors.track),
        ),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const PaperLanternTrio(litCount: 1, lanternHeight: 34),
            const SizedBox(height: 10),
            Text(
              l10n.gameClosingTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.ink,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              l10n.gameClosingMission,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: colors.ink,
                fontWeight: FontWeight.w700,
                height: 1.7,
              ),
            ),
          ],
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: onLeave,
            child: Text(
              l10n.gameClosingLeave,
              style: TextStyle(
                color: colors.isDark ? colors.paperGold : colors.primaryDeep,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
