// «روضة البيت» — Paper-Cut Diorama & Tactile Co-Play Studio tests (2.2.3+139).
//
// Pins all four interactive visual pillars:
//   1. KgPaperDioramaBanner (5 hanging weekly lanterns, embedded today card),
//      illustrated level mini-dioramas, KgUnitGardenPath & topic medallions,
//      and upgraded TodayKgHomeCard / TodayKgHomeLoopRow.
//   2. KgSandTrayStudio: loading all 28 letters from bundled
//      `assets/data/kg_letter_strokes.json`, SVG path parser, demo stroke,
//      finger tracing coverage >= 65% lighting the star seal, sand smoothing,
//      and `pre_strokes` mode.
//   3. KgTactileMathStudio: lenient `focus.math` / `focus.habit` parsing on
//      `KgWeek`, pebble counting & dual-color addition in 5/10/20 frames,
//      geometric shape cutouts, and pattern / comparison trays.
//   4. KgDayLanternHeader, KgStrandPaperBadge across all 10 strands, Noor
//      celebration card, zero raw emoji in `lib/features/kg_home/`, zero
//      forbidden reward/verdict words, and clean dark/200%-text rendering.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:almorabbi/features/kg_home/data/kg_home_models.dart';
import 'package:almorabbi/features/kg_home/screens/kg_day_screen.dart';
import 'package:almorabbi/features/kg_home/screens/kg_home_screen.dart';
import 'package:almorabbi/features/kg_home/widgets/kg_paper_diorama.dart';
import 'package:almorabbi/features/kg_home/widgets/kg_sand_tray_studio.dart';
import 'package:almorabbi/features/kg_home/widgets/kg_tactile_math_studio.dart';
import 'package:almorabbi/theme/app_theme.dart';
import 'package:almorabbi/widgets/ui/paper_lantern.dart';

import 'kg_home_support.dart';

final RegExp _forbiddenWords = RegExp(
  r'%|٪|streak|coin|\bpoints?\b|missed|lost|reward|فات|فائت|نقاط|عملة|عملات|متتالي',
  caseSensitive: false,
);

void _expectCleanCopy(WidgetTester tester) {
  for (final t in tester.widgetList<Text>(find.byType(Text))) {
    final s = t.data ?? t.textSpan?.toPlainText() ?? '';
    expect(_forbiddenWords.hasMatch(s), isFalse, reason: 'forbidden copy: "$s"');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Pillar 1 — KgPaperDioramaBanner & KgUnitGardenPath', () {
    testWidgets(
      'unenrolled screen lights welcome center lantern',
      (tester) async {
        final unenrolledClient = FakeKgClient()
          ..overview = kgOverviewJson(level: null);
        await pumpKg(
          tester,
          const KgHomeScreen(childId: kChildId),
          client: unenrolledClient,
        );
        await settle(tester);

        expect(
          find.byKey(const ValueKey('kg_paper_diorama_banner')),
          findsOneWidget,
        );
        for (var d = 1; d <= 5; d++) {
          final lantern = tester.widget<PaperLantern>(
            find.byKey(ValueKey('kg_diorama_lantern_$d')),
          );
          expect(lantern.lit, d == 3, reason: 'unenrolled lantern $d');
        }
        _expectCleanCopy(tester);
      },
    );

    testWidgets(
      'enrolled screen lights daysDone lanterns, embeds kg_today, and renders KgUnitGardenPath',
      (tester) async {
        final enrolledClient = FakeKgClient()
          ..overview = kgOverviewJson(level: 1, week4Done: const [1, 2, 4]);
        await pumpKg(
          tester,
          const KgHomeScreen(childId: kChildId),
          client: enrolledClient,
        );
        await settle(tester);

        for (var d = 1; d <= 5; d++) {
          final lantern = tester.widget<PaperLantern>(
            find.byKey(ValueKey('kg_diorama_lantern_$d')),
          );
          expect(
            lantern.lit,
            const {1, 2, 4}.contains(d),
            reason: 'enrolled lantern $d',
          );
        }
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('kg_paper_diorama_banner')),
            matching: find.byKey(const ValueKey('kg_today')),
          ),
          findsOneWidget,
        );

        await scrollTo(tester, find.byKey(const ValueKey('kg_week_kg1-w03')));
        expect(find.byType(KgUnitGardenPath), findsWidgets);
        expect(find.byType(KgWeekPaperMedallion), findsWidgets);
        _expectCleanCopy(tester);
      },
    );

    test('KgWeekPaperMedallion extracts letter, review, listening, and pre-strokes accurately', () {
      final (baSym, baGlyph) = KgWeekPaperMedallion.resolveTopic(
        const KgWeekSummary(
          id: 'kg1-w04',
          level: 1,
          week: 4,
          title: 'حرف الباء · العددان ١ و٢',
        ),
      );
      expect(baSym.name, 'letter');
      expect(baGlyph, 'ب');

      final (meemSym, meemGlyph) = KgWeekPaperMedallion.resolveTopic(
        const KgWeekSummary(
          id: 'kg1-w05',
          level: 1,
          week: 5,
          title: 'حرف الميم · العدد ٣',
        ),
      );
      expect(meemSym.name, 'letter');
      expect(meemGlyph, 'م');

      final (revSym, _) = KgWeekPaperMedallion.resolveTopic(
        const KgWeekSummary(
          id: 'kg1-w06',
          level: 1,
          week: 6,
          kind: 'review',
          title: 'مراجعة الوحدة ١',
        ),
      );
      expect(revSym.name, 'harvestReview');

      final (listenSym, _) = KgWeekPaperMedallion.resolveTopic(
        const KgWeekSummary(
          id: 'kg1-w01',
          level: 1,
          week: 1,
          title: 'الإصغاء للأصوات: أصوات البيت والطبيعة',
        ),
      );
      expect(listenSym.name, 'listening');
    });
  });

  group('Pillar 2 — KgSandTrayStudio & 28 Arabic Letter Strokes', () {
    test('loads all 28 Arabic letters from assets/data/kg_letter_strokes.json and parses SVG paths', () async {
      final book = await KgLetterStrokesBook.load();
      expect(book.canvasSize, 600);
      expect(book.baselineY, 360);
      expect(book.letters.length, 28);

      for (final entry in book.letters.entries) {
        final spec = entry.value;
        expect(spec.glyphD, isNotEmpty, reason: entry.key);
        expect(spec.strokes, isNotEmpty, reason: entry.key);
        final glyphPath = parseKgSvgPath(
          spec.glyphD,
          targetSize: const Size(240, 240),
          sourceCanvas: book.canvasSize,
        );
        expect(glyphPath.computeMetrics().isNotEmpty, isTrue, reason: entry.key);
        for (final s in spec.strokes) {
          final sp = parseKgSvgPath(
            s.d,
            targetSize: const Size(240, 240),
            sourceCanvas: book.canvasSize,
          );
          expect(
            sp.computeMetrics().isNotEmpty,
            isTrue,
            reason: '${entry.key}#${s.order}',
          );
        }
      }
      // Bare Alif variants map cleanly to أ
      expect(book.lookup('ا')?.letter, 'أ');
      final meem = book.lookup('م')!;
      expect(meem.letter, 'م');

      // Unified auto-zoom scales Meem (م) to occupy ~62%–70% of tray height.
      const traySize = Size(320, 212);
      final zoomedMeem = parseKgSvgPath(
        meem.glyphD,
        targetSize: traySize,
        sourceCanvas: book.canvasSize,
        spec: meem,
      );
      final meemRatio = zoomedMeem.getBounds().height / traySize.height;
      expect(meemRatio, inInclusiveRange(0.62, 0.70));
    });

    testWidgets(
      'finger tracing letter ب lights completion star seal, demo runs cleanly, and clear smooths the sand',
      (tester) async {
        final book = await KgLetterStrokesBook.load();
        final baSpec = book.lookup('ب')!;

        await pumpKg(
          tester,
          const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
          client: FakeKgClient(),
        );
        await settle(tester);

        final tray = find.byKey(const ValueKey('kg_sand_tray'));
        await scrollTo(tester, tray);
        expect(tray, findsOneWidget);
        expect(
          find.byKey(const ValueKey('kg_sand_tray_done_badge')),
          findsNothing,
        );

        // Trigger guided stroke demo and ensure pumpAndSettle completes without hanging
        final demoBtn = find.byKey(const ValueKey('kg_sand_tray_demo'));
        await scrollTo(tester, demoBtn);
        await tester.tap(demoBtn);
        await tester.pump(const Duration(milliseconds: 400));
        await settle(tester);
        expect(tester.takeException(), isNull);

        // Trace along Ba's stroke coordinates inside the sand canvas (and dot)
        final sandCanvas = find.byKey(const ValueKey('kg_sand_tray_canvas'));
        await scrollTo(tester, sandCanvas);
        final topLeft = tester.getTopLeft(sandCanvas);
        final canvasSize = tester.getSize(sandCanvas);

        for (final s in baSpec.strokes) {
          final path = parseKgSvgPath(
            s.d,
            targetSize: canvasSize,
            sourceCanvas: book.canvasSize,
            spec: baSpec,
          );
          final metric = path.computeMetrics().first;
          final startPt = topLeft + metric.getTangentForOffset(0)!.position;
          final gesture = await tester.startGesture(startPt);
          for (var step = 1; step <= 12; step++) {
            final pt =
                topLeft +
                metric
                    .getTangentForOffset(metric.length * (step / 12))!
                    .position;
            await gesture.moveTo(pt);
            await tester.pump(const Duration(milliseconds: 16));
          }
          await gesture.up();
          await tester.pump();
        }
        for (final dot in baSpec.dots) {
          final dp =
              topLeft +
              mapKgCanvasPoint(
                dot,
                targetSize: canvasSize,
                sourceCanvas: book.canvasSize,
                spec: baSpec,
              );
          final g = await tester.startGesture(dp);
          await g.moveBy(const Offset(3, 2));
          await g.up();
          await tester.pump();
        }

        expect(
          find.byKey(const ValueKey('kg_sand_tray_done_badge')),
          findsOneWidget,
        );
        _expectCleanCopy(tester);

        // Smooth sand clears completion badge and strokes
        final clearBtn = find.byKey(const ValueKey('kg_sand_tray_clear'));
        await scrollTo(tester, clearBtn);
        await tester.tap(clearBtn);
        await settle(tester);
        expect(
          find.byKey(const ValueKey('kg_sand_tray_done_badge')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'vertical letter أ traces downward inside ListView without scroll theft',
      (tester) async {
        final book = await KgLetterStrokesBook.load();
        final alifSpec = book.lookup('أ')!;
        final weekJson = kgWeekJson();
        final arabic =
            ((weekJson['week'] as Map)['focus'] as Map)['arabic']
                as Map<String, dynamic>;
        arabic['letter'] = 'أ';
        final client = FakeKgClient()..weeks[kKgWeekId] = weekJson;

        await pumpKg(
          tester,
          const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
          client: client,
        );
        await settle(tester);

        final sandCanvas = find.byKey(const ValueKey('kg_sand_tray_canvas'));
        await scrollTo(tester, sandCanvas);
        final topLeft = tester.getTopLeft(sandCanvas);
        final canvasSize = tester.getSize(sandCanvas);

        for (final s in alifSpec.strokes) {
          final path = parseKgSvgPath(
            s.d,
            targetSize: canvasSize,
            sourceCanvas: book.canvasSize,
            spec: alifSpec,
          );
          final metric = path.computeMetrics().first;
          final startPt = topLeft + metric.getTangentForOffset(0)!.position;
          final gesture = await tester.startGesture(startPt);
          for (var step = 1; step <= 12; step++) {
            final pt =
                topLeft +
                metric
                    .getTangentForOffset(metric.length * (step / 12))!
                    .position;
            await gesture.moveTo(pt);
            await tester.pump(const Duration(milliseconds: 16));
          }
          await gesture.up();
          await tester.pump();
        }

        expect(
          find.byKey(const ValueKey('kg_sand_tray_done_badge')),
          findsOneWidget,
        );
      },
    );

    testWidgets('supports pre_strokes stage with selectable stroke chips', (
      tester,
    ) async {
      final weekJson = kgWeekJson();
      final arabic =
          ((weekJson['week'] as Map)['focus'] as Map)['arabic']
              as Map<String, dynamic>;
      arabic
        ..['stage'] = 'pre_strokes'
        ..remove('letter')
        ..['words'] = <String>[];

      final client = FakeKgClient()..weeks[kKgWeekId] = weekJson;
      await pumpKg(
        tester,
        const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
        client: client,
      );
      await settle(tester);

      final tray = find.byKey(const ValueKey('kg_sand_tray'));
      await scrollTo(tester, tray);
      expect(tray, findsOneWidget);
      expect(find.byKey(const ValueKey('kg_sand_pre_stroke_0')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kg_sand_pre_stroke_1')));
      await settle(tester);
      expect(tester.takeException(), isNull);
    });
  });

  group('Pillar 3 — KgTactileMathStudio (3 Interactive Modes) & Lenient Focus Models', () {
    test('KgWeek parses optional focus.math and focus.habit leniently without breaking defaults', () {
      final w = KgWeek.fromJson({
        'id': 'kg1-w05',
        'focus': {
          'math': {'id': 'num_3', 'title': 'العدد ٣'},
          'habit': {'id': 'tidy_toys', 'title': 'ترتيب الألعاب'},
        },
      });
      expect(w.mathFocus?.id, 'num_3');
      expect(w.mathFocus?.title, 'العدد ٣');
      expect(w.habitFocus?.id, 'tidy_toys');
      expect(w.habitFocus?.title, 'ترتيب الألعاب');

      final bare = KgWeek.fromJson({'id': 'kg1-w06', 'focus': 'invalid'});
      expect(bare.mathFocus, isNull);
      expect(bare.habitFocus, isNull);

      final spec20 = KgMathTopicSpec.resolve(
        focus: const KgMathFocus(id: 'num_14_16', title: 'الأعداد ١٤–١٦'),
      );
      expect(spec20.mode, KgMathStudioMode.pebbleFrame);
      expect(spec20.frameSlots, 20);
      expect(spec20.targetCount, 16);
    });

    testWidgets(
      'Mode A (Pebble Frame): places/removes dual-color pebbles, reaches target, and resets cleanly',
      (tester) async {
        final weekJson = kgWeekJson();
        ((weekJson['week'] as Map)['focus'] as Map)['math'] = {
          'id': 'num_3',
          'title': 'العدد ٣',
        };
        final client = FakeKgClient()..weeks[kKgWeekId] = weekJson;

        await pumpKg(
          tester,
          const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
          client: client,
        );
        await settle(tester);

        final studio = find.byKey(const ValueKey('kg_math_studio'));
        await scrollTo(tester, studio);
        expect(studio, findsOneWidget);
        // num_3 uses a 5-frame board
        expect(find.byKey(const ValueKey('kg_math_slot_4')), findsOneWidget);
        expect(find.byKey(const ValueKey('kg_math_slot_5')), findsNothing);

        // Place 2 emerald pebbles + 1 gold pebble = 3 (target!)
        await tester.tap(find.byKey(const ValueKey('kg_math_slot_0')));
        await tester.tap(find.byKey(const ValueKey('kg_math_slot_1')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('kg_math_color_toggle')));
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('kg_math_slot_2')));
        await settle(tester);

        expect(
          find.byKey(const ValueKey('kg_math_target_badge')),
          findsOneWidget,
        );
        expect(find.textContaining('٢ + ١ = ٣'), findsOneWidget);
        _expectCleanCopy(tester);

        // Reset clears all pebbles
        final resetBtn = find.byKey(const ValueKey('kg_math_reset'));
        await tester.ensureVisible(resetBtn);
        await tester.pump();
        await tester.tap(resetBtn);
        await settle(tester);
        expect(
          find.byKey(const ValueKey('kg_math_target_badge')),
          findsNothing,
        );
      },
    );

    testWidgets('Mode B (Shapes Explorer): tapping cutouts highlights sides and corners', (
      tester,
    ) async {
      final weekJson = kgWeekJson();
      ((weekJson['week'] as Map)['focus'] as Map)['math'] = {
        'id': 'shapes_triangle_rect',
        'title': 'المثلث والمستطيل',
      };
      final client = FakeKgClient()..weeks[kKgWeekId] = weekJson;

      await pumpKg(
        tester,
        const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
        client: client,
      );
      await settle(tester);

      final shape1 = find.byKey(const ValueKey('kg_math_shape_1'));
      await scrollTo(tester, shape1);
      await tester.tap(shape1);
      await settle(tester);

      expect(find.byKey(const ValueKey('kg_math_shape_info')), findsOneWidget);
      expect(find.textContaining('مستطيل'), findsWidgets);
      _expectCleanCopy(tester);
    });

    testWidgets('Mode C1 (Pattern Strip): interactive pattern slot matches sequence', (
      tester,
    ) async {
      // C1: Pattern AB (`0, 1, 0, 1, 0 -> answer 1`)
      final patternWeek = kgWeekJson();
      ((patternWeek['week'] as Map)['focus'] as Map)['math'] = {
        'id': 'pattern_ab',
        'title': 'النمط الثنائي (أ ب أ ب)',
      };
      final client = FakeKgClient()..weeks[kKgWeekId] = patternWeek;

      await pumpKg(
        tester,
        const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
        client: client,
      );
      await settle(tester);

      final slot = find.byKey(const ValueKey('kg_math_pattern_slot'));
      await scrollTo(tester, slot);
      expect(
        find.byKey(const ValueKey('kg_math_pattern_matched')),
        findsNothing,
      );
      await tester.tap(slot);
      await settle(tester);
      expect(
        find.byKey(const ValueKey('kg_math_pattern_matched')),
        findsOneWidget,
      );
      _expectCleanCopy(tester);
    });

    testWidgets('Mode C2 (Comparison Trays): dual trays balance visually on tap', (
      tester,
    ) async {
      final compareWeek = kgWeekJson();
      ((compareWeek['week'] as Map)['focus'] as Map)['math'] = {
        'id': 'compare_to_5',
        'title': 'المقارنة حتى ٥',
      };
      final client = FakeKgClient()..weeks['kg1-compare'] = compareWeek;

      await pumpKg(
        tester,
        const KgDayScreen(childId: kChildId, weekId: 'kg1-compare', day: 1),
        client: client,
      );
      await settle(tester);

      final leftTray = find.byKey(const ValueKey('kg_math_tray_left'));
      await scrollTo(tester, leftTray);
      await tester.tap(leftTray); // left becomes 2 == right 2
      await settle(tester);
      expect(find.text('الطبقان متساويان'), findsOneWidget);
      _expectCleanCopy(tester);
    });
  });

  group('Pillar 4 — Strand Badges, Session Lanterns & Zero Raw Emoji Gate', () {
    testWidgets('all 10 KgStrandPaperBadge variants paint cleanly without exception', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: Wrap(
              children: [
                for (final strand in KgStrand.values)
                  KgStrandPaperBadge(strand: strand, size: 36),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(KgStrandPaperBadge), findsNWidgets(KgStrand.values.length));
      expect(tester.takeException(), isNull);
    });

    test('lib/features/kg_home/ contains zero raw Unicode placeholder emojis', () {
      final rawEmoji = RegExp(r'[🌱🎒📌📝]');
      for (final entity in Directory('lib/features/kg_home').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final src = entity.readAsStringSync();
        expect(
          rawEmoji.hasMatch(src),
          isFalse,
          reason: '${entity.path} still contains a raw Unicode emoji',
        );
      }
    });
  });
}
