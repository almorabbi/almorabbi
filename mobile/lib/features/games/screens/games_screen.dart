/// «الألعاب التعليمية» — Montessori Paper-Cut Co-Play Toybox lobby.
///
/// Every card is rendered with «ورق مقصوص» `CustomPainter` layers and solid
/// offset shadows `(+3, +4)` from `context.colors` — zero raster hero images,
/// zero vendor emoji glyphs, and gentle budget resting when child time ends.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/ui/brand_glyph.dart';
import '../../../widgets/ui/directional_chevron.dart';
import '../../routine/providers/child_mode_providers.dart';
import '../games_catalog.dart';
import '../shared/paper_game_art.dart';

class GamesScreen extends ConsumerWidget {
  const GamesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final colors = context.colors;
    final childMode = ref.watch(childModeProvider);

    final remaining = childMode.remainingSeconds;
    final spent = childMode.active && remaining != null && remaining <= 0;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.paperEmerald,
        foregroundColor: colors.paperIvory,
        titleTextStyle: Theme.of(context).appBarTheme.titleTextStyle?.copyWith(
              color: colors.paperIvory,
              fontSize: 20,
              fontWeight: FontWeight.w800,
            ),
        iconTheme: IconThemeData(color: colors.paperIvory),
        title: Text(l10n.educationalGames),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          if (spent)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: _PaperNoticeBanner(text: l10n.gamesBudgetSpent),
            ),
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: _FamilyPuzzlesHeroCard(
              key: const ValueKey('games_family_puzzles_hero'),
              locked: spent,
            ),
          ),
          for (final game in kGames)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _PaperGameCard(
                key: ValueKey('games_card_${game.id}'),
                game: game,
                locked: spent,
              ),
            ),
        ],
      ),
    );
  }
}

class _PaperNoticeBanner extends StatelessWidget {
  const _PaperNoticeBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return CustomPaint(
      painter: _PaperCardFramePainter(
        fill: colors.surfaceAlt,
        shadow: colors.paperShadow,
        border: colors.track,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 19, 18),
        child: Row(
          children: [
            ExcludeSemantics(
              child: BrandGlyph(
                BrandIcon.crescent,
                size: 24,
                color: colors.isDark ? colors.paperGold : colors.primaryDeep,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                text,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.ink,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PaperGameCard extends StatelessWidget {
  const _PaperGameCard({
    super.key,
    required this.game,
    this.locked = false,
  });

  final GameEntry game;
  final bool locked;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.colors;

    return Opacity(
      opacity: locked ? .45 : 1,
      child: CustomPaint(
        painter: _PaperCardFramePainter(
          fill: colors.surface,
          shadow: colors.isDark ? colors.paperShadow : colors.corner.cardShadow,
          border: colors.track,
        ),
        child: Padding(
          padding: const EdgeInsets.only(right: 3, bottom: 4),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(Dt.rCard),
              onTap: locked
                  ? null
                  : () => Navigator.of(context).push(
                        game.route(source: GameSources.index),
                      ),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
                child: Row(
                  children: [
                    PaperGameArtBadge(kind: game.studioKind, size: 62),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            game.label(l10n),
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(
                                  color: colors.ink,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            game.theme.localizedDescription(context),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style:
                                Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: colors.textSecondary,
                                      height: 1.35,
                                    ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (locked)
                      Icon(
                        Icons.bedtime_outlined,
                        size: 20,
                        color: Theme.of(context).colorScheme.outline,
                      )
                    else
                      const DirectionalChevron(size: 22),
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

class _FamilyPuzzlesHeroCard extends StatelessWidget {
  const _FamilyPuzzlesHeroCard({super.key, required this.locked});

  final bool locked;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.colors;

    return Opacity(
      opacity: locked ? 0.45 : 1,
      child: CustomPaint(
        painter: _PaperCardFramePainter(
          fill: colors.surfaceAlt,
          shadow: colors.isDark ? colors.paperShadow : colors.corner.cardShadow,
          border: colors.track,
        ),
        child: Padding(
          padding: const EdgeInsets.only(right: 3, bottom: 4),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Dt.rCard),
            child: Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: locked
                    ? null
                    : () => Navigator.of(context).push(
                          AppRoutes.familyPuzzles(source: GameSources.index),
                        ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const FamilyPuzzlesPaperBanner(height: 132),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: colors.accent.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(Dt.rButton),
                            ),
                            child: ExcludeSemantics(
                              child: BrandGlyph(
                                BrandIcon.lantern,
                                size: 24,
                                color: colors.isDark
                                    ? colors.paperGold
                                    : colors.tipInk,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  l10n.familyPuzzlesCoPlayBadge,
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(
                                        color: colors.isDark
                                            ? colors.paperGold
                                            : colors.tipInk,
                                        fontWeight: FontWeight.w800,
                                      ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  l10n.familyPuzzlesTitle,
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleSmall
                                      ?.copyWith(
                                        color: colors.ink,
                                        fontWeight: FontWeight.w800,
                                      ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  l10n.familyPuzzlesSubtitle,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(
                                        color: colors.textSecondary,
                                      ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (locked)
                            Icon(
                              Icons.bedtime_outlined,
                              size: 20,
                              color: Theme.of(context).colorScheme.outline,
                            )
                          else
                            const DirectionalChevron(size: 22),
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

class _PaperCardFramePainter extends CustomPainter {
  const _PaperCardFramePainter({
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
      const Radius.circular(Dt.rCard),
    );
    drawPaperRRect(
      canvas,
      rrect,
      fill: fill,
      shadow: shadow,
      offset: const Offset(3, 4),
      stroke: border,
      strokeWidth: 1.2,
    );
  }

  @override
  bool shouldRepaint(covariant _PaperCardFramePainter oldDelegate) =>
      oldDelegate.fill != fill ||
      oldDelegate.shadow != shadow ||
      oldDelegate.border != border;
}
