/// Tree of Deeds Montessori Co-Play game («شجرة الطيبات»).
library;

import '../shared/edu_game_models.dart';
import '../shared/edu_game_shell.dart';

/// Entry point for the Tree of Deeds game.
class TreeOfDeedsGame extends EduGameShell {
  const TreeOfDeedsGame({super.key})
      : super(theme: EduGameTheme.treeOfDeeds);
}
