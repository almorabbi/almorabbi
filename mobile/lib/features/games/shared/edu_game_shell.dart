/// Montessori Co-Play educational game shell and runner.
///
/// Loads bilingual situational packs (`assets/content/games/<game>.<lang>.json`),
/// enforces the server-driven child session time cap and exit ritual, and
/// renders each game inside its dedicated «ورق مقصوص» Montessori studio
/// (`MontessoriCoPlayStudio`) with zero casino coins, zero points HUD, and
/// zero red punishment banners.
library;

import 'dart:async';

import 'package:almorabbi/widgets/ui/loading_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/analytics.dart';
import '../../../core/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_palette.dart';
import '../../../widgets/ui/error_retry_view.dart';
import '../../routine/providers/child_mode_providers.dart';
import '../../routine/widgets/quiet_time_bar.dart';
import 'edu_game_models.dart';
import 'edu_game_ui.dart';
import 'montessori_studios.dart';
import 'paper_game_art.dart';

/// Shell that hosts the Montessori Co-Play level trail and runner for a domain.
class EduGameShell extends ConsumerStatefulWidget {
  final EduGameTheme theme;

  const EduGameShell({
    super.key,
    required this.theme,
  });

  @override
  ConsumerState<EduGameShell> createState() => _EduGameShellState();
}

class _EduGameShellState extends ConsumerState<EduGameShell> {
  EduGameProgress _progress = const EduGameProgress(gameId: '');
  EduQuestionPack _pack = EduQuestionPack.empty;
  Object? _packError;
  bool _loading = true;
  String? _loadedLocale;

  String _source = GameSources.unknown;
  bool _openLogged = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map && args['source'] is String) {
      _source = args['source'] as String;
    }
    if (!_openLogged) {
      _openLogged = true;
      unawaited(Analytics.gameOpened(widget.theme.id, _source));
    }
    final locale = Localizations.localeOf(context).languageCode;
    if (_loadedLocale != locale) {
      _loadedLocale = locale;
      unawaited(_load(locale: locale));
    }
  }

  Future<void> _load({String locale = 'ar'}) async {
    final progress =
        await EduGameProgressService.instance.load(widget.theme.id);
    EduQuestionPack pack = EduQuestionPack.empty;
    Object? error;
    try {
      pack = await EduGameContent.load(widget.theme.id, locale: locale);
      if (pack.isEmpty) {
        error = StateError('empty pack for ${widget.theme.id}');
      }
    } catch (e) {
      error = e;
    }
    if (mounted) {
      setState(() {
        _progress = progress;
        _pack = pack;
        _packError = error;
        _loading = false;
      });
    }
  }

  Future<void> _retryLoad() async {
    EduGameContent.resetCacheForTesting();
    setState(() {
      _loading = true;
      _packError = null;
    });
    await _load(locale: _loadedLocale ?? 'ar');
  }

  Future<void> _save(EduGameProgress progress) async {
    await EduGameProgressService.instance.save(progress);
    if (mounted) {
      setState(() => _progress = progress);
    }
  }

  void _play(int level) {
    unawaited(Analytics.gameLevelStarted(widget.theme.id, level, _source));
    final questions = _pack.forLevel(level);
    if (questions.isEmpty) return;
    Navigator.of(context).push(
      AppRoutes.gameRunner(
        theme: widget.theme,
        level: level,
        questions: questions,
        onComplete: (result) async {
          unawaited(
            Analytics.gameCompleted(
              gameId: widget.theme.id,
              level: level,
              completed: result.completed,
              stars: result.stars,
              score: result.score,
              entryPoint: _source,
            ),
          );
          final newProgress = _progress.recordGame(level, result);
          await _save(newProgress);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    if (_loading) {
      return Scaffold(
        backgroundColor: colors.background,
        body: const LoadingView.spinner(),
      );
    }

    if (_packError != null) {
      return Scaffold(
        backgroundColor: colors.background,
        appBar: AppBar(
          backgroundColor: colors.paperEmerald,
          foregroundColor: colors.paperIvory,
          iconTheme: IconThemeData(color: colors.paperIvory),
          titleTextStyle: Theme.of(context).appBarTheme.titleTextStyle?.copyWith(
                color: colors.paperIvory,
                fontSize: 20,
              ),
          title: Text(widget.theme.localizedName(context)),
        ),
        body: ErrorRetryView(error: _packError!, onRetry: _retryLoad),
      );
    }

    return EduLevelSelectionScreen(
      theme: widget.theme,
      progress: _progress,
      onPlay: _play,
      onBack: () => Navigator.of(context).pop(),
    );
  }
}

/// Tactile Montessori studio runner for a single level.
class EduGameRunner extends ConsumerStatefulWidget {
  final EduGameTheme theme;
  final int level;
  final List<EduQuestion> questions;
  final void Function(EduGameResult result) onComplete;

  /// «ركن الطفل»: quiet Montessori mode without dialogs or counters.
  final bool quiet;
  final ValueChanged<EduGameResult?>? onQuietLeave;

  /// Drawn where the session's time bar goes. Null → [QuietTimeBar].
  final Widget? clock;

  const EduGameRunner({
    super.key,
    required this.theme,
    required this.level,
    required this.questions,
    required this.onComplete,
    this.quiet = false,
    this.onQuietLeave,
    this.clock,
  });

  @override
  ConsumerState<EduGameRunner> createState() => _EduGameRunnerState();
}

class _EduGameRunnerState extends ConsumerState<EduGameRunner> {
  late int _patienceLanterns;
  late int _index;
  int _correctCount = 0;
  int _score = 0;
  bool _showFeedback = false;
  int? _selectedOptionIndex;
  bool _paused = false;
  bool _finished = false;

  final Stopwatch _elapsed = Stopwatch();
  Timer? _capTimer;
  Timer? _advanceTimer;
  bool _closedByBudget = false;

  @override
  void initState() {
    super.initState();
    _patienceLanterns = 3;
    _index = 0;
    _elapsed.start();
    _watchTheBudget();
  }

  void _watchTheBudget() {
    final remaining = ref.read(childModeProvider).remainingSeconds;
    if (remaining == null || remaining <= 0) return;
    _capTimer = Timer(Duration(seconds: remaining), () {
      if (mounted && !_finished) {
        setState(() => _closedByBudget = true);
        _finish();
      }
    });
  }

  @override
  void dispose() {
    _capTimer?.cancel();
    _advanceTimer?.cancel();
    _elapsed.stop();
    super.dispose();
  }

  EduQuestion get _currentQuestion => widget.questions[_index];

  int get _targetScore {
    final total = widget.questions.length;
    return (total * 0.7).ceil();
  }

  void _selectOption(int optionIndex) {
    if (_showFeedback || _paused || _finished) return;
    if (optionIndex < 0 || optionIndex >= _currentQuestion.options.length) {
      return;
    }

    setState(() {
      _selectedOptionIndex = optionIndex;
      _showFeedback = true;
    });

    final option = _currentQuestion.options[optionIndex];
    if (option.isCorrect) {
      _correctCount++;
      final points = 10 + (widget.level - 1);
      _score += points;
      lightHaptic();
    } else {
      _patienceLanterns--;
      errorHaptic();
    }

    _advanceTimer?.cancel();
    _advanceTimer = Timer(const Duration(milliseconds: 1800), _advance);
  }

  void _advance() {
    if (!mounted || _finished) return;

    if (_index < widget.questions.length - 1 && _patienceLanterns > 0) {
      setState(() {
        _index++;
        _selectedOptionIndex = null;
        _showFeedback = false;
      });
      return;
    }

    _finish();
  }

  void _finish() {
    _advanceTimer?.cancel();
    final correctNeeded = _targetScore;
    final completed = _correctCount >= correctNeeded && _patienceLanterns > 0;

    int stars = 0;
    if (completed) {
      if (_correctCount == widget.questions.length) {
        stars = 3;
      } else if (_patienceLanterns >= 2) {
        stars = 2;
      } else {
        stars = 1;
      }
    }

    if (completed) _score += 50;

    final result = EduGameResult(
      level: widget.level,
      score: _score,
      correctAnswers: _correctCount,
      totalQuestions: widget.questions.length,
      completed: completed,
      stars: stars,
    );

    widget.onComplete(result);

    if (!mounted) return;
    setState(() => _finished = true);
    _capTimer?.cancel();
    _elapsed.stop();

    if (widget.quiet) {
      widget.onQuietLeave?.call(result);
      return;
    }

    final inChildMode = ref.read(childModeProvider).active;
    final surfaceOver =
        _closedByBudget || ref.read(childModeProvider).exitRitual;

    if (inChildMode && surfaceOver) {
      unawaited(
        ref.read(childModeProvider.notifier).endSession(
              reason: _closedByBudget ? 'budget_exhausted' : 'completed',
            ),
      );
      showEduClosingScreen(
        context: context,
        theme: widget.theme,
        result: result,
        onLeave: () {
          Navigator.of(context).pop();
          Navigator.of(context).pop();
        },
      );
      return;
    }

    showEduResultDialog(
      context: context,
      theme: widget.theme,
      result: result,
      onNext: completed && widget.level < 10
          ? () {
              Navigator.of(context).pop();
              Navigator.of(context).pop();
            }
          : null,
      onReplay: () {
        Navigator.of(context).pop();
        _resetGame();
      },
      onExit: () {
        Navigator.of(context).pop();
        Navigator.of(context).pop();
      },
    );
  }

  void _resetGame() {
    _advanceTimer?.cancel();
    setState(() {
      _patienceLanterns = 3;
      _index = 0;
      _correctCount = 0;
      _score = 0;
      _showFeedback = false;
      _selectedOptionIndex = null;
      _finished = false;
    });
  }

  void _togglePause() => setState(() => _paused = !_paused);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final question = _currentQuestion;
    final progress =
        widget.questions.isEmpty ? 0.0 : _index / widget.questions.length;

    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        backgroundColor: colors.paperEmerald,
        foregroundColor: colors.paperIvory,
        iconTheme: IconThemeData(color: colors.paperIvory),
        titleTextStyle: Theme.of(context).appBarTheme.titleTextStyle?.copyWith(
              color: colors.paperIvory,
              fontSize: 19,
              fontWeight: FontWeight.w800,
            ),
        title: Text(
          AppLocalizations.of(context).eduGameLevelTitle(
            widget.level,
            widget.theme.localizedName(context),
          ),
        ),
        actions: [
          IconButton(
            icon: Icon(_paused ? Icons.play_arrow : Icons.pause),
            onPressed: _togglePause,
          ),
        ],
      ),
      body: PopScope(
        canPop: _finished,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop && !_finished) {
            _togglePause();
          }
        },
        child: SafeArea(
          child: Stack(
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final compact = constraints.maxHeight < 640;
                  return Padding(
                    padding: EdgeInsets.fromLTRB(
                      14,
                      compact ? 8 : 12,
                      14,
                      compact ? 8 : 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _PaperStudioHud(
                          patienceLanterns: _patienceLanterns,
                          progress: progress,
                          totalSteps: widget.questions.length,
                          currentStep: _index,
                        ),
                        const SizedBox(height: 6),
                        widget.clock ?? const QuietTimeBar(showCandle: false),
                        SizedBox(height: compact ? 8 : 12),
                        Expanded(
                          child: SingleChildScrollView(
                            key: const ValueKey('montessori_studio_scroll'),
                            child: MontessoriCoPlayStudio(
                              theme: widget.theme,
                              question: question,
                              stepIndex: _index,
                              totalSteps: widget.questions.length,
                              completedSteps: _correctCount,
                              showFeedback: _showFeedback,
                              selectedIndex: _selectedOptionIndex,
                              onSelect: _selectOption,
                              compactViewport: compact,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              if (_paused)
                EduPauseOverlay(
                  theme: widget.theme,
                  onResume: _togglePause,
                  onRestart: () {
                    _togglePause();
                    _resetGame();
                  },
                  onQuit: widget.quiet
                      ? () => widget.onQuietLeave?.call(null)
                      : () => Navigator.of(context).pop(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Calm paper-cut progress & patience bar (zero bare score digits, zero red hearts).
class _PaperStudioHud extends StatelessWidget {
  const _PaperStudioHud({
    required this.patienceLanterns,
    required this.progress,
    required this.totalSteps,
    required this.currentStep,
  });

  final int patienceLanterns;
  final double progress;
  final int totalSteps;
  final int currentStep;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return RepaintBoundary(
      child: CustomPaint(
        painter: _HudPaperBarPainter(palette: colors),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 15, 11),
          child: Row(
            children: [
              PaperLanternTrio(
                litCount: patienceLanterns,
                lanternHeight: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: progress,
                    backgroundColor: colors.track,
                    color: colors.paperEmerald,
                    minHeight: 8,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              _StepPebblesRow(
                total: totalSteps.clamp(1, 8),
                activeIndex: currentStep,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepPebblesRow extends StatelessWidget {
  const _StepPebblesRow({required this.total, required this.activeIndex});

  final int total;
  final int activeIndex;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < total; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i < activeIndex
                    ? colors.paperEmerald
                    : (i == activeIndex ? colors.paperGold : colors.track),
              ),
              child: const SizedBox.square(dimension: 8),
            ),
          ),
      ],
    );
  }
}

class _HudPaperBarPainter extends CustomPainter {
  const _HudPaperBarPainter({required this.palette});

  final AppPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width - 3, size.height - 4),
      const Radius.circular(18),
    );
    drawPaperRRect(
      canvas,
      rect,
      fill: palette.surface,
      shadow: palette.isDark ? palette.paperShadow : palette.corner.cardShadow,
      offset: const Offset(3, 4),
      stroke: palette.track,
    );
  }

  @override
  bool shouldRepaint(covariant _HudPaperBarPainter oldDelegate) =>
      oldDelegate.palette != palette;
}
