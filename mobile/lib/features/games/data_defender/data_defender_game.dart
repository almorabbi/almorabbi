/// Digital Safety Gate Montessori Co-Play game («حصن الأمان الرقمي»).
library;

import '../shared/edu_game_models.dart';
import '../shared/edu_game_shell.dart';

/// Entry point for the Data Defender game.
class DataDefenderGame extends EduGameShell {
  const DataDefenderGame({super.key})
      : super(theme: EduGameTheme.dataDefender);
}
