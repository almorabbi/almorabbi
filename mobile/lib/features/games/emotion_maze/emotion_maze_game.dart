/// Emotion Compass Montessori Co-Play game («بوصلة المشاعر»).
library;

import '../shared/edu_game_models.dart';
import '../shared/edu_game_shell.dart';

/// Entry point for the Emotion Maze / Compass game.
class EmotionMazeGame extends EduGameShell {
  const EmotionMazeGame({super.key})
      : super(theme: EduGameTheme.emotionMaze);
}
