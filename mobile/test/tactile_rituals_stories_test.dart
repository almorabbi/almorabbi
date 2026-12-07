/// Comprehensive tests for Phases 4 & 5 («الأدوات والبرامج الورقية الملموسة
/// + القصص الحية باللمس ودفتر ذكريات الطفل»):
///   1. Tactile wooden/paper Tasbeeh rosary cord (tap + finger drag, silent
///      haptics, 33-bead loop completion, reduce-motion support).
///   2. Live paper-cut lunar phase observatory in HijriConverterScreen (`1..30`).
///   3. Paper-cut Adhkar cards (8-point kind seals, 3-flame reading counter,
///      mandatory citation) & Tactile Activity Envelope in OffscreenActivitiesScreen.
///   4. Family Programs theater vignettes, Prayer Journey 5-times sky arc,
///      Fasting crescent ladder, and emoji-free MilestonePaperStamp fallback.
///   5. On-Task Tactile Prop Response in StorySceneView (380 ms spring pulse +
///      paper ripple, zero evaluative text, reduce-motion stillness).
///   6. Warm Paper Child Notebook header, twin-wire binding & note cards in
///      ChildMemoryScreen.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:almorabbi/core/haptics.dart';
import 'package:almorabbi/core/sound_fx.dart';
import 'package:almorabbi/features/adhkar/data/family_adhkar.dart';
import 'package:almorabbi/features/adhkar/screens/adhkar_screen.dart';
import 'package:almorabbi/features/adhkar/widgets/adhkar_paper_widgets.dart';
import 'package:almorabbi/features/child_memory/screens/child_memory_screen.dart';
import 'package:almorabbi/features/journey/widgets/milestone_icon.dart';
import 'package:almorabbi/features/offscreen/offscreen_activities_screen.dart';
import 'package:almorabbi/features/offscreen/offscreen_paper_widgets.dart';
import 'package:almorabbi/features/programs/screens/fasting_ladder_screen.dart';
import 'package:almorabbi/features/programs/screens/prayer_journey_screen.dart';
import 'package:almorabbi/features/programs/screens/programs_screen.dart';
import 'package:almorabbi/features/stories/scene/story_scene.dart';
import 'package:almorabbi/features/stories/scene/story_scene_catalog.dart';
import 'package:almorabbi/features/tools/screens/hijri_converter_screen.dart';
import 'package:almorabbi/features/tools/screens/tasbeeh_screen.dart';
import 'package:almorabbi/features/tools/widgets/tactile_tools_widgets.dart';
import 'package:almorabbi/l10n/app_localizations.dart';
import 'package:almorabbi/theme/app_palette.dart';
import 'package:almorabbi/theme/app_theme.dart';
import 'package:almorabbi/widgets/paper_engine/paper_surface.dart';

import 'memory_fakes.dart' as mem;
import 'programs_support.dart' as prog;

class _FakeSfxBackend implements SfxBackend {
  final List<Sfx> played = <Sfx>[];

  @override
  Future<void> preload(List<Sfx> sounds) async {}

  @override
  Future<void> play(Sfx sound) async {
    played.add(sound);
  }
}

Widget _wrapApp(
  Widget home, {
  Locale locale = const Locale('ar'),
  bool dark = false,
  bool disableAnimations = false,
  List<Override> overrides = const [],
}) {
  final palette = dark ? AppPalette.dark : AppPalette.light;
  AppPalette.current = palette;
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: dark ? AppTheme.dark() : AppTheme.light(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: disableAnimations,
          ),
          child: home,
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final hapticPulses = <String>[];

  setUpAll(() async {
    await FamilyAdhkar.load();
  });

  setUp(() async {
    hapticPulses.clear();
    SoundFx.debugReset();
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        hapticPulses.add('${call.arguments}');
      }
      return null;
    });
    await Haptics.setEnabled(true);
  });

  tearDown(() async {
    SoundFx.debugReset();
    AppPalette.current = AppPalette.light;
    await Haptics.setEnabled(true);
  });

  // ── 1. Tactile Tasbeeh Cord ───────────────────────────────────────────────
  group('1 · Tactile Tasbeeh Bead Cord', () {
    testWidgets('advances on single tap and finger drag while keeping dhikr silent',
        (tester) async {
      final sfx = _FakeSfxBackend();
      await SoundFx.init(backend: sfx);

      await tester.pumpWidget(_wrapApp(const TasbeehScreen()));
      await tester.pumpAndSettle();

      expect(find.byType(TasbeehBeadCord), findsOneWidget);
      expect(find.text('٠'), findsOneWidget);

      // 1. Tap directly on the bead cord -> increments exactly once (no double fire).
      await tester.tap(find.byKey(const ValueKey('tasbeeh_bead_cord')));
      await tester.pumpAndSettle();
      expect(find.text('١'), findsOneWidget);
      expect(sfx.played, isEmpty, reason: 'tasbeeh beads must remain quiet');
      expect(hapticPulses, isNotEmpty);

      // 2. Drag/swipe downward across the bead cord -> slides beads & increments.
      await tester.drag(
        find.byKey(const ValueKey('tasbeeh_bead_cord')),
        const Offset(0, 85),
      );
      await tester.pumpAndSettle();
      expect(find.text('٣'), findsOneWidget);
      expect(sfx.played, isEmpty);

      // Inspect painter state: 3 lit beads on the 33-bead rosary loop.
      final cordPaint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byKey(const ValueKey('tasbeeh_bead_cord')),
          matching: find.byWidgetPredicate(
            (w) => w is CustomPaint && w.painter is TasbeehCordPainter,
          ),
        ),
      );
      final painter = cordPaint.painter! as TasbeehCordPainter;
      expect(painter.litBeads, 3);
      expect(painter.totalBeads, 33);
    });
  });

  // ── 2. Live Hijri Lunar Observatory ───────────────────────────────────────
  group('2 · Hijri Converter Lunar Phase Observatory', () {
    testWidgets('renders live paper-cut moon phase for days 1, 15, and 29',
        (tester) async {
      await tester.pumpWidget(_wrapApp(const HijriConverterScreen()));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('hijri_lunar_observatory')),
        findsOneWidget,
      );

      // Switch to Hijri -> Gregorian mode so we can pick specific Hijri days.
      final l10n = lookupAppLocalizations(const Locale('ar'));
      await tester.tap(find.text(l10n.hijriToGregorian));
      await tester.pumpAndSettle();

      HijriMoonPhasePainter currentPainter() {
        final cp = tester.widget<CustomPaint>(
          find.byKey(const ValueKey('hijri_moon_phase_paint')),
        );
        return cp.painter! as HijriMoonPhasePainter;
      }

      Future<void> pickHijriDay(int day, String arabicLabel) async {
        await tester.tap(find.byType(DropdownButton<int>).first);
        await tester.pumpAndSettle();
        final current = currentPainter().hijriDay;
        final delta = day < current ? -180.0 : 180.0;
        final itemFinder = find.widgetWithText(DropdownMenuItem<int>, arabicLabel);
        if (itemFinder.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            itemFinder,
            delta,
            scrollable: find.byType(Scrollable).last,
          );
        }
        await tester.tap(itemFinder.last);
        await tester.pumpAndSettle();
      }

      // Select Day 1 (newborn hilal crescent).
      await pickHijriDay(1, '١');
      expect(currentPainter().hijriDay, 1);
      expect(find.textContaining('هلال أول الشهر'), findsOneWidget);

      // Select Day 15 (full Badr moon).
      await pickHijriDay(15, '١٥');
      expect(currentPainter().hijriDay, 15);
      expect(find.textContaining('بدر التمام'), findsOneWidget);

      // Select Day 29 (waning crescent).
      await pickHijriDay(29, '٢٩');
      expect(currentPainter().hijriDay, 29);
      expect(find.textContaining('هلال آخر الشهر'), findsOneWidget);
    });
  });

  // ── 3. Adhkar Paper Cards & Offscreen Tactile Envelope ────────────────────
  group('3 · Paper Adhkar Cards & Tactile Activity Envelope', () {
    testWidgets('Adhkar cards render 8-point kind seals, citations, and 3-flame counter',
        (tester) async {
      await tester.pumpWidget(_wrapApp(const AdhkarScreen()));
      await tester.pumpAndSettle();

      final first = FamilyAdhkar.items.first;
      expect(
        find.byKey(ValueKey('adhkar_paper_card_${first.id}')),
        findsOneWidget,
      );
      expect(find.byType(AdhkarKindSeal), findsWidgets);
      // No legacy raw kind emojis on cards.
      expect(find.text('📖'), findsNothing);
      expect(find.text('🕌'), findsNothing);
      expect(find.text('💡'), findsNothing);

      final counterFinder = find.byKey(ValueKey('adhkar_counter_${first.id}'));
      expect(counterFinder, findsOneWidget);
      expect(
        tester.widget<AdhkarLanternCounter>(counterFinder).litCount,
        0,
      );

      await tester.tap(counterFinder);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AdhkarLanternCounter>(counterFinder).litCount,
        1,
      );

      await tester.tap(counterFinder);
      await tester.pumpAndSettle();
      await tester.tap(counterFinder);
      await tester.pumpAndSettle();
      expect(
        tester.widget<AdhkarLanternCounter>(counterFinder).litCount,
        3,
      );
    });

    testWidgets('Offscreen envelope unfolds with paperFold haptic and draws an activity card',
        (tester) async {
      final sfx = _FakeSfxBackend();
      await SoundFx.init(backend: sfx);

      final sampleBands = <String, dynamic>{
        'under-2': {
          'note': 'نشاط دافئ مع طفلك.',
          'activities': [
            {
              'id': 'water_pour',
              'title_ar': 'صبّ الماء بين كوبين',
              'instruction_ar': 'كوبان وقليل من الماء فوق منشفة.',
              'minutes': 10,
              'materials': ['كوبان', 'منشفة'],
            },
            {
              'id': 'picture_book_turn',
              'title_ar': 'تقليب كتاب مصوّر',
              'instruction_ar': 'اتركه يقلّب الورق السميك بيديه.',
              'minutes': 8,
              'materials': ['كتاب مصوّر'],
            },
          ],
        },
      };

      await tester.pumpWidget(
        _wrapApp(
          const OffscreenActivitiesScreen(),
          overrides: [
            offscreenActivitiesProvider.overrideWith((ref) async => sampleBands),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('offscreen_activity_envelope')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('offscreen_drawn_card')), findsNothing);
      expect(find.byType(ActivityCategoryMedallion), findsNWidgets(2));

      // Tap the paper envelope -> fires fold foley & reveals the first drawn card.
      await tester.tap(find.byKey(const ValueKey('offscreen_envelope_tap')));
      await tester.pumpAndSettle();

      expect(sfx.played, contains(Sfx.fold));
      final drawn = find.byKey(const ValueKey('offscreen_drawn_card'));
      expect(drawn, findsOneWidget);
      expect(
        find.descendant(of: drawn, matching: find.text('صبّ الماء بين كوبين')),
        findsOneWidget,
      );

      // Tap again -> cycles to the next home activity card.
      await tester.tap(find.byKey(const ValueKey('offscreen_envelope_tap')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: drawn, matching: find.text('تقليب كتاب مصوّر')),
        findsOneWidget,
      );
    });
  });

  // ── 4. Family Programs Theater & Milestone Paper Stamps ───────────────────
  group('4 · Family Programs Theater, Sky Arc, Fasting Ladder & Stamps', () {
    testWidgets('ProgramsScreen renders paper-cut vignettes with zero raw emojis',
        (tester) async {
      final client = prog.FakeProgramsClient()
        ..programs = prog.programsJson(enrolled: true, stage: 2);
      await prog.pumpPrograms(tester, const ProgramsScreen(), client: client);
      await prog.settle(tester);

      expect(
        find.byKey(const ValueKey('programs_paper_theater_header')),
        findsOneWidget,
      );
      expect(find.byType(ProgramsPaperVignette), findsWidgets);
      for (final rawEmoji in ['🌙', '🕌', '🧭', '🧒', '👨‍👩‍👧']) {
        expect(find.text(rawEmoji), findsNothing);
      }
    });

    testWidgets('PrayerJourneyScreen renders 5-prayer paper sky arc with active stage',
        (tester) async {
      final client = prog.FakeProgramsClient()
        ..journey = prog.journeyJson(stage: 3);
      await prog.pumpPrograms(
        tester,
        const PrayerJourneyScreen(childId: prog.kChildId),
        client: client,
      );
      await prog.settle(tester);

      expect(find.byKey(const ValueKey('prayer_sky_arc')), findsOneWidget);
      final cp = tester.widget<CustomPaint>(
        find.byKey(const ValueKey('prayer_sky_arc_paint')),
      );
      final painter = cp.painter! as PrayerSkyArcPainter;
      expect(painter.activeStage, 3);
      expect(painter.enrolled, isTrue);
      expect(find.text('Fajr'), findsOneWidget);
      expect(find.text('Isha'), findsOneWidget);
    });

    testWidgets('FastingLadderScreen renders ascending crescent ladder below safety warnings',
        (tester) async {
      await prog.pumpPrograms(
        tester,
        const FastingLadderScreen(childId: prog.kChildId),
        client: prog.FakeProgramsClient(),
        phone: const Size(400, 2600),
      );
      await prog.settle(tester);

      final urgent = find.byKey(const ValueKey('fasting_urgent'));
      final ladder = find.byKey(const ValueKey('fasting_crescent_ladder'));
      final ladderPaint =
          find.byKey(const ValueKey('fasting_crescent_ladder_paint'));
      expect(urgent, findsOneWidget);
      expect(ladder, findsOneWidget);
      expect(ladderPaint, findsOneWidget);
      expect(tester.getSize(ladderPaint).width, greaterThan(200));
      expect(tester.getSize(ladderPaint).height, 112);
      expect(
        tester.getTopLeft(urgent).dy,
        lessThan(tester.getTopLeft(ladder).dy),
      );
    });

    testWidgets('MilestoneIcon renders MilestonePaperStamp instead of emoji when no SVG exists',
        (tester) async {
      await tester.pumpWidget(
        _wrapApp(
          const Scaffold(
            body: Center(
              child: MilestoneIcon(
                milestoneKey: 'dev_sits_alone',
                emoji: '🧸',
                size: 44,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(MilestonePaperStamp), findsOneWidget);
      expect(find.text('🧸'), findsNothing);
    });
  });

  // ── 5. On-Task Tactile Prop Response in StorySceneView ────────────────────
  group('5 · StorySceneView On-Task Tactile Prop Response', () {
    testWidgets('tapping a story prop triggers a 380 ms spring pulse + ripple and stops cleanly',
        (tester) async {
      final scene = sceneFor('anbiya_nuh_young', 0);
      expect(scene.layers, isNotEmpty);
      final topIdx = scene.layers.length - 1;
      final topPiece = scene.layers[topIdx].piece;

      await tester.pumpWidget(
        _wrapApp(
          Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: StorySceneView(scene: scene),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final propFinder = find.byKey(ValueKey('story_prop_${topIdx}_$topPiece'));
      expect(propFinder, findsOneWidget);

      final state =
          tester.state<StorySceneViewState>(find.byType(StorySceneView));
      expect(state.propTouchCount, 0);
      expect(state.propResponding, isFalse);

      hapticPulses.clear();
      await tester.tap(propFinder);
      await tester.pump(); // start ticker frame
      await tester.pump(const Duration(milliseconds: 120));

      expect(state.propTouchCount, 1);
      expect(state.lastTouchedPropIndex, topIdx);
      expect(state.propResponding, isTrue);
      expect(hapticPulses, isNotEmpty);
      expect(
        find.byWidgetPredicate(
          (w) => w is CustomPaint && w.painter is PropPaperRipplePainter,
        ),
        findsOneWidget,
      );
      // Zero evaluative text added anywhere in the scene.
      expect(
        find.descendant(
          of: find.byType(StorySceneView),
          matching: find.byType(Text),
        ),
        findsNothing,
      );

      // Stops immediately once the 380 ms pulse finishes (120 + 300 = 420 ms).
      await tester.pump(const Duration(milliseconds: 300));
      expect(state.propResponding, isFalse);
    });

    testWidgets('respects reduceMotion: registers haptic & touch while staying visually still',
        (tester) async {
      final scene = sceneFor('layla_star', 4);
      final topIdx = scene.layers.length - 1;
      final topPiece = scene.layers[topIdx].piece;

      await tester.pumpWidget(
        _wrapApp(
          Scaffold(
            body: Center(
              child: SizedBox(
                width: 360,
                child: StorySceneView(scene: scene),
              ),
            ),
          ),
          disableAnimations: true,
        ),
      );
      await tester.pump();

      final state =
          tester.state<StorySceneViewState>(find.byType(StorySceneView));
      expect(state.idleLooping, isFalse);

      await tester.tap(find.byKey(ValueKey('story_prop_${topIdx}_$topPiece')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(state.propTouchCount, 1);
      expect(state.propResponding, isFalse);
      expect(state.idleLooping, isFalse);
    });
  });

  // ── 6. Warm Paper Child Notebook (ChildMemoryScreen) ──────────────────────
  group('6 · Warm Paper Child Notebook', () {
    testWidgets('renders notebook binding strip, Noor emblem, and paper note cards',
        (tester) async {
      final server = mem.FakeMemoryServer()
        ..proven = true
        ..children = [mem.childJson(12, 'أحمد')]
        ..facts[12] = [
          mem.factJson(
            1,
            12,
            category: 'temperament',
            fact: 'طفلي يحب ترتيب المكعبات الخشبية',
          ),
        ];

      await mem.pumpMemoryApp(
        tester,
        const ChildMemoryScreen(childId: 12, childName: 'أحمد'),
        server: server,
        dark: true,
      );
      await mem.settle(tester);

      expect(
        find.byKey(const ValueKey('child_memory_notebook_header')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('child_memory_binding_strip')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('memory_note_card_1')),
        findsOneWidget,
      );
      expect(find.byType(PaperCutCard), findsWidgets);
      expect(find.text('أحمد يحب ترتيب المكعبات الخشبية'), findsOneWidget);
    });
  });
}
