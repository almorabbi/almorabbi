/// Comprehensive tests for the Montessori Paper-Cut Co-Play Games Studio
/// transformation («ورق مقصوص»):
///
///  1. Source guardrails across `lib/features/games/**`: zero emoji glyphs,
///     zero legacy neon palettes, zero raster hero image in `GamesScreen`,
///     zero gambling coin minting, zero harsh red error icons, and zero human
///     face icons.
///  2. `GamesScreen` paper-cut cards & Family Puzzles `CustomPainter` banner
///     in AR RTL, EN LTR, Light/Dark modes, 360x800 @ 2.0x text scale, and
///     Child Mode spent-budget gentle lock.
///  3. 10-station `EduLevelSelectionScreen` winding paper trail map, station
///     unlocking, and localized tier badges.
///  4. All 4 interactive Montessori Co-Play Tactile Studios (`tree_of_deeds`,
///     `healthy_hero`, `emotion_maze`, `data_defender`):
///       - JME Parent-Child strip (`jme_parent_strip`)
///       - Minimum child touch target ≥ 56 dp (`Dt.minTouchChild`)
///       - Direct tap AND physical drag-and-drop onto the studio `DragTarget`
///       - Montessori physics control-of-error whisper (stripped of `✅`/`❌`)
///       - Optional 4-second «نَفَس السكينة» (`calm_breath_tool`) in normal
///         and `reduceMotion` modes.
library;

import 'dart:io';

import 'package:almorabbi/api/tg_client.dart';
import 'package:almorabbi/features/games/data_defender/data_defender_game.dart';
import 'package:almorabbi/features/games/emotion_maze/emotion_maze_game.dart';
import 'package:almorabbi/features/games/healthy_hero/healthy_hero_game.dart';
import 'package:almorabbi/features/games/screens/games_screen.dart';
import 'package:almorabbi/features/games/shared/edu_game_models.dart';
import 'package:almorabbi/features/games/shared/edu_game_shell.dart';
import 'package:almorabbi/features/games/shared/edu_game_ui.dart';
import 'package:almorabbi/features/games/shared/paper_game_art.dart';
import 'package:almorabbi/features/games/tree_of_deeds/tree_of_deeds_game.dart';
import 'package:almorabbi/features/routine/providers/child_mode_providers.dart';
import 'package:almorabbi/l10n/app_localizations.dart';
import 'package:almorabbi/theme/app_theme.dart';
import 'package:almorabbi/theme/design_tokens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NullClient implements TgClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _StubChildMode extends ChildModeNotifier {
  _StubChildMode([ChildModeState initial = const ChildModeState()])
      : super(_NullClient()) {
    state = initial;
  }
}

final RegExp _emojiCodeRe = RegExp(
  '[\u{1F000}-\u{1FAFF}\u{2600}-\u{27BF}\u{2B00}-\u{2BFF}\u{FE0F}]',
  unicode: true,
);

String _stripComments(String source) {
  final out = StringBuffer();
  var inLine = false;
  var inBlock = false;
  var quote = '';
  var escape = false;
  for (var i = 0; i < source.length; i++) {
    final c = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    if (inLine) {
      if (c == '\n') {
        inLine = false;
        out.write(c);
      }
      continue;
    }
    if (inBlock) {
      if (c == '*' && next == '/') {
        inBlock = false;
        i++;
      }
      continue;
    }
    if (quote.isNotEmpty) {
      out.write(c);
      if (escape) {
        escape = false;
      } else if (c == r'\') {
        escape = true;
      } else if (c == quote) {
        quote = '';
      }
      continue;
    }
    if (c == '/' && next == '/') {
      inLine = true;
      i++;
      continue;
    }
    if (c == '/' && next == '*') {
      inBlock = true;
      i++;
      continue;
    }
    if (c == "'" || c == '"') {
      quote = c;
    }
    out.write(c);
  }
  return out.toString();
}

Widget _wrap({
  required Widget home,
  Locale locale = const Locale('ar'),
  ThemeMode themeMode = ThemeMode.light,
  double textScale = 1.0,
  bool disableAnimations = false,
  ChildModeState childMode = const ChildModeState(),
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      childModeProvider.overrideWith((_) => _StubChildMode(childMode)),
    ],
    child: MaterialApp(
      locale: locale,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: child!,
        );
      },
      home: home,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    EduGameContent.resetCacheForTesting();
  });

  group('Paper-Cut Montessori Craft & Sharia Guardrails', () {
    test(
        'features/games/** has zero emoji literals, zero neon backgrounds, '
        'zero raster hero PNG, zero coins minting, and zero human face icons',
        () {
      const bannedLegacyNeonHex = <String>[
        '0xFF0B1120',
        '0xFF2E1065',
        '0xFF4C1D95',
        '0xFF422006',
        '0xFF713F12',
        '0xFF0F3D4A',
        '0xFF164E63',
      ];
      const bannedFaceOrHarshTokens = <String>[
        'family_puzzles_hero.png',
        'creditGameEarnings',
        'coinsProvider',
        'Icons.cancel',
        'Icons.face',
        'Icons.person',
        'Icons.sentiment_',
      ];

      final dir = Directory('lib/features/games');
      final dartFiles = dir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();
      expect(dartFiles.length, greaterThanOrEqualTo(14));

      for (final file in dartFiles) {
        final code = _stripComments(file.readAsStringSync());
        expect(
          _emojiCodeRe.hasMatch(code),
          isFalse,
          reason: '${file.path} contains an emoji literal in code',
        );
        for (final neon in bannedLegacyNeonHex) {
          expect(
            code.contains(neon),
            isFalse,
            reason: '${file.path} still contains legacy neon color $neon',
          );
        }
        for (final token in bannedFaceOrHarshTokens) {
          expect(
            code.contains(token),
            isFalse,
            reason: '${file.path} contains forbidden token "$token"',
          );
        }
      }
    });

    test('cleanPaperCopy strips verdict emoji prefixes cleanly', () {
      expect(
        cleanPaperCopy('✅ الأمانة واجب، وردّ المفقودات صفة محمودة.'),
        'الأمانة واجب، وردّ المفقودات صفة محمودة.',
      );
      expect(
        cleanPaperCopy('❌ الضغط يخلق نفورًا من الأكل.'),
        'الضغط يخلق نفورًا من الأكل.',
      );
    });
  });

  group('GamesScreen & 10-Station Paper Trail Map', () {
    testWidgets(
        'GamesScreen renders paper-cut banners and 4 studio cards in AR/EN, '
        'Dark Mode, 360x800 @ 2.0x text scale, and spent-budget gentle lock',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          home: const GamesScreen(),
          locale: const Locale('ar'),
          textScale: 2.0,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(FamilyPuzzlesPaperBanner), findsOneWidget);
      expect(find.byType(Image), findsNothing);
      expect(
        find.byKey(const ValueKey('games_card_data_defender')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('games_card_healthy_hero')),
        findsOneWidget,
      );

      // Dark mode + English + spent child budget lock
      final enL10n = lookupAppLocalizations(const Locale('en'));
      await tester.pumpWidget(
        _wrap(
          home: const GamesScreen(),
          locale: const Locale('en'),
          themeMode: ThemeMode.dark,
          childMode: const ChildModeState(active: true, remainingSeconds: 0),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text(enL10n.gamesBudgetSpent), findsOneWidget);
      expect(find.byIcon(Icons.bedtime_outlined), findsWidgets);
    });

    testWidgets(
        'EduLevelSelectionScreen renders 10 winding paper trail stations '
        'and gates locked stations until unlocked', (tester) async {
      int? tappedLevel;
      const progress = EduGameProgress(
        gameId: 'tree_of_deeds',
        levels: {
          1: GameLevelProgress(bestStars: 3, unlocked: true, attempts: 1),
          2: GameLevelProgress(bestStars: 0, unlocked: true, attempts: 0),
        },
      );

      await tester.pumpWidget(
        _wrap(
          home: EduLevelSelectionScreen(
            theme: const TreeOfDeedsGame().theme,
            progress: progress,
            onPlay: (lvl) => tappedLevel = lvl,
            onBack: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('paper_trail_map')), findsOneWidget);
      for (var i = 1; i <= 10; i++) {
        expect(
          find.byKey(ValueKey('paper_trail_station_$i')),
          findsOneWidget,
        );
      }

      // Locked station 3 does not trigger onPlay
      final station3 = find.byKey(const ValueKey('paper_trail_station_3'));
      await tester.ensureVisible(station3);
      await tester.pumpAndSettle();
      await tester.tap(station3);
      await tester.pumpAndSettle();
      expect(tappedLevel, isNull);

      // Unlocked station 2 triggers onPlay(2)
      final station2 = find.byKey(const ValueKey('paper_trail_station_2'));
      await tester.ensureVisible(station2);
      await tester.pumpAndSettle();
      await tester.tap(station2);
      await tester.pumpAndSettle();
      expect(tappedLevel, 2);
    });
  });

  group('4 Montessori Co-Play Tactile Studios (Tap + Drag + Physics)', () {
    final studios = <(String, EduGameTheme)>[
      ('tree_of_deeds', const TreeOfDeedsGame().theme),
      ('healthy_hero', const HealthyHeroGame().theme),
      ('emotion_maze', const EmotionMazeGame().theme),
      ('data_defender', const DataDefenderGame().theme),
    ];

    for (final (gameId, theme) in studios) {
      testWidgets(
          '$gameId studio supports JME strip, >=56dp pieces, direct tap, '
          'physical drag-and-drop, and gentle control-of-error whisper',
          (tester) async {
        await tester.binding.setSurfaceSize(const Size(412, 915));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final arPack = (await tester.runAsync(
          () => EduGameContent.load(gameId, locale: 'ar'),
        ))!;
        final questions = arPack.forLevel(1).take(2).toList();
        EduGameResult? completedResult;

        await tester.pumpWidget(
          _wrap(
            home: EduGameRunner(
              theme: theme,
              level: 1,
              questions: questions,
              onComplete: (res) => completedResult = res,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // JME strip + dedicated paper studio canvas exist
        expect(find.byKey(const ValueKey('jme_parent_strip')), findsOneWidget);
        final studioFinder = find.byKey(ValueKey('studio_$gameId'));
        expect(studioFinder, findsOneWidget);

        // Child touch target >= 56 dp on every Montessori piece
        for (var i = 0; i < 4; i++) {
          final pieceSize = tester.getSize(
            find.byKey(ValueKey('montessori_piece_$i')),
          );
          expect(
            pieceSize.height,
            greaterThanOrEqualTo(Dt.minTouchChild),
            reason: '$gameId piece $i must satisfy Dt.minTouchChild (56dp)',
          );
        }

        // Question 1: Drag-and-drop the correct tactile piece onto the studio!
        final q0 = questions[0];
        final right0 = q0.options.indexWhere((o) => o.isCorrect);
        final piece0Finder = find.byKey(ValueKey('montessori_piece_$right0'));
        await tester.ensureVisible(piece0Finder);
        final fromCenter = tester.getCenter(piece0Finder);
        final toCenter = tester.getCenter(studioFinder);
        await tester.timedDragFrom(
          fromCenter,
          toCenter - fromCenter,
          const Duration(milliseconds: 250),
        );
        await tester.pump(const Duration(milliseconds: 200));

        // Calm whisper card appears without emoji symbols
        final whisperFinder =
            find.byKey(const ValueKey('montessori_whisper_feedback'));
        expect(whisperFinder, findsOneWidget);
        final whisperTexts = tester
            .widgetList<Text>(
              find.descendant(of: whisperFinder, matching: find.byType(Text)),
            )
            .map((t) => t.data ?? '')
            .join(' ');
        expect(_emojiCodeRe.hasMatch(whisperTexts), isFalse);

        // Advance after 1.8s feedback window to Question 2
        await tester.pump(const Duration(milliseconds: 1900));
        await tester.pumpAndSettle();
        expect(find.text(cleanPaperCopy(questions[1].question)), findsOneWidget);

        // Question 2: Direct tap on a wrong option shows calm whisper (no red X)
        final q1 = questions[1];
        final wrong1 = q1.options.indexWhere((o) => !o.isCorrect);
        final wrongPieceFinder =
            find.byKey(ValueKey('montessori_piece_$wrong1'));
        await tester.ensureVisible(wrongPieceFinder);
        await tester.tap(wrongPieceFinder);
        await tester.pump(const Duration(milliseconds: 200));
        expect(
          find.byKey(const ValueKey('montessori_whisper_feedback')),
          findsOneWidget,
        );
        expect(find.byIcon(Icons.cancel), findsNothing);

        await tester.pump(const Duration(milliseconds: 1900));
        await tester.pumpAndSettle();
        expect(completedResult, isNotNull);
        expect(completedResult!.correctAnswers, 1);
      });
    }

    testWidgets(
        'Emotion Compass «نَفَس السكينة» breathing tool works cleanly in '
        'English Dark Mode and under reduceMotion', (tester) async {
      final enPack = (await tester.runAsync(
        () => EduGameContent.load('emotion_maze', locale: 'en'),
      ))!;
      final questions = enPack.forLevel(1).take(1).toList();

      // Normal motion (4s breath cycle settles cleanly)
      await tester.pumpWidget(
        _wrap(
          home: EduGameRunner(
            theme: const EmotionMazeGame().theme,
            level: 1,
            questions: questions,
            onComplete: (_) {},
          ),
          locale: const Locale('en'),
          themeMode: ThemeMode.dark,
        ),
      );
      await tester.pumpAndSettle();

      final breathBtn = find.byKey(const ValueKey('calm_breath_tool'));
      expect(breathBtn, findsOneWidget);
      expect(find.text('Calm Breath'), findsOneWidget);

      await tester.tap(breathBtn);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('Breathe gently...'), findsOneWidget);

      // Settles after 4s cycle without hanging pumpAndSettle
      await tester.pumpAndSettle();
      expect(find.text('Calm Breath'), findsOneWidget);

      // Reduced motion mode toggles serenely without spinning tickers
      await tester.pumpWidget(
        _wrap(
          home: EduGameRunner(
            theme: const EmotionMazeGame().theme,
            level: 1,
            questions: questions,
            onComplete: (_) {},
          ),
          locale: const Locale('en'),
          themeMode: ThemeMode.dark,
          disableAnimations: true,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('calm_breath_tool')));
      await tester.pumpAndSettle();
      expect(find.text('Breathe gently...'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
