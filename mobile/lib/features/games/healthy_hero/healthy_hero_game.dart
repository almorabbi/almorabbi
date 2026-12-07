/// Smart Habits Montessori Balance Scale game («طبق العافية وميزان النشاط»).
library;

import '../shared/edu_game_models.dart';
import '../shared/edu_game_shell.dart';

/// Entry point for the Smart Habits game.
class HealthyHeroGame extends EduGameShell {
  const HealthyHeroGame({super.key})
      : super(theme: EduGameTheme.healthyHero);
}
