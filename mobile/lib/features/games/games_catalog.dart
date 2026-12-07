/// The four Montessori Co-Play educational games, as data.
///
/// Every entry carries its paper-cut studio identity ([studioKind] and
/// [glyph]) instead of vendor emoji glyphs so cards render identically in the
/// «ورق مقصوص» craft style across devices.
library;

import 'package:flutter/widgets.dart';

import '../../core/app_routes.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/ui/brand_glyph.dart';
import 'shared/edu_game_models.dart';
import 'shared/paper_game_art.dart';

class GameEntry {
  const GameEntry({
    required this.id,
    required this.studioKind,
    required this.glyph,
    required this.theme,
    required this.label,
    required this.route,
  });

  /// Stable analytics id — never translated.
  final String id;

  /// Paper-cut Montessori studio identity drawn via [CustomPainter].
  final MontessoriStudioKind studioKind;

  /// Paper-cut SVG icon counterpart from [BrandIcon].
  final BrandIcon glyph;

  /// Canonical theme metadata for localized descriptions.
  final EduGameTheme theme;

  final String Function(AppLocalizations l10n) label;

  /// Takes the entry point so the route can carry it to the shell — see
  /// [GameSources].
  final Route<void> Function({String source}) route;
}

/// Not `const`: the callbacks are function literals.
final List<GameEntry> kGames = [
  GameEntry(
    id: 'data_defender',
    studioKind: MontessoriStudioKind.safetyGate,
    glyph: BrandIcon.door,
    theme: EduGameTheme.dataDefender,
    label: (l10n) => l10n.dataDefender,
    route: AppRoutes.gameDataDefender,
  ),
  GameEntry(
    id: 'healthy_hero',
    studioKind: MontessoriStudioKind.healthyScale,
    glyph: BrandIcon.sun,
    theme: EduGameTheme.healthyHero,
    label: (l10n) => l10n.healthyHero,
    route: AppRoutes.gameHealthyHero,
  ),
  GameEntry(
    id: 'tree_of_deeds',
    studioKind: MontessoriStudioKind.treeOfDeeds,
    glyph: BrandIcon.sprig,
    theme: EduGameTheme.treeOfDeeds,
    label: (l10n) => l10n.treeOfDeeds,
    route: AppRoutes.gameTreeOfDeeds,
  ),
  GameEntry(
    id: 'emotion_maze',
    studioKind: MontessoriStudioKind.emotionCompass,
    glyph: BrandIcon.crescent,
    theme: EduGameTheme.emotionMaze,
    label: (l10n) => l10n.emotionMaze,
    route: AppRoutes.gameEmotionMaze,
  ),
];
