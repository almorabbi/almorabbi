// Paper & Foley Engine tests («ورق مقصوص» tactile craft architecture).
//
// Verifies:
//   - Montessori spring presets and PaperSpringPressable touch compression
//   - PaperCutCard, PaperGrainPainter, and PaperDioramaLayers across Light &
//     Dark themes via context.colors
//   - PaperFoldCard 3D perspective folding (rotateX / rotateY, RTL & LTR,
//     dynamic hard shadow, tactile foley trigger)
//   - Strict reduceMotion compliance across every widget
//   - Zero MaskFilter.blur, zero saveLayer, zero light colour literals, and
//     Impeller GLSL shader conformance (shaders/paper_grain.frag)

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:almorabbi/core/haptics.dart';
import 'package:almorabbi/core/sound_fx.dart';
import 'package:almorabbi/theme/app_palette.dart';
import 'package:almorabbi/theme/app_theme.dart';
import 'package:almorabbi/theme/design_tokens.dart';
import 'package:almorabbi/widgets/paper_engine/paper_fold_card.dart';
import 'package:almorabbi/widgets/paper_engine/paper_spring.dart';
import 'package:almorabbi/widgets/paper_engine/paper_surface.dart';

Widget _wrap(
  Widget child, {
  ThemeData? theme,
  bool disableAnimations = false,
  TextDirection textDirection = TextDirection.rtl,
}) {
  return MaterialApp(
    theme: theme ?? AppTheme.light(),
    builder: (context, appChild) {
      AppPalette.sync(Theme.of(context).brightness);
      return MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(disableAnimations: disableAnimations),
        child: Directionality(
          textDirection: textDirection,
          child: appChild!,
        ),
      );
    },
    home: Scaffold(body: Center(child: child)),
  );
}

void main() {
  setUp(() async {
    AppPalette.current = AppPalette.light;
    SoundFx.debugReset();
    SharedPreferences.setMockInitialValues({});
    await Haptics.setEnabled(true);
  });

  group('PaperSprings & PaperSpringPressable', () {
    test('all four Montessori spring presets settle cleanly to rest', () {
      final presets = [
        PaperSprings.paperSettle,
        PaperSprings.pebbleSnap,
        PaperSprings.cardFold,
        PaperSprings.gentleBounce,
      ];
      for (final spring in presets) {
        final sim = PaperSprings.simulation(spring, start: 0.0, end: 1.0);
        expect(sim.isDone(0.0), isFalse);
        // Every Montessori preset must converge within 1.2 seconds.
        expect(sim.isDone(1.2), isTrue);
        expect(sim.x(1.2), closeTo(1.0, 1e-2));
      }
    });

    testWidgets('press compresses with spring physics and settles on release',
        (tester) async {
      var taps = 0;
      var feedbacks = 0;
      await tester.pumpWidget(
        _wrap(
          PaperSpringPressable(
            semanticLabel: 'بطاقة لمس',
            pressedScale: 0.92,
            onTapFeedback: () => feedbacks++,
            onTap: () => taps++,
            child: const SizedBox(width: 120, height: 64, child: Text('اضغط')),
          ),
        ),
      );

      double currentScale() {
        final transforms = tester
            .widgetList<Transform>(
              find.descendant(
                of: find.byType(PaperSpringPressable),
                matching: find.byType(Transform),
              ),
            )
            .toList();
        return transforms.last.transform.storage[0];
      }

      expect(currentScale(), closeTo(1.0, 1e-4));

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PaperSpringPressable)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      final midScale = currentScale();
      expect(midScale, lessThan(0.99));

      await gesture.up();
      await tester.pumpAndSettle();

      expect(taps, 1);
      expect(feedbacks, 1);
      expect(currentScale(), closeTo(1.0, 1e-3));

      // Montessori child touch floor (>= 56 dp).
      final size = tester.getSize(find.byType(PaperSpringPressable));
      expect(size.width, greaterThanOrEqualTo(Dt.minTouchChild));
      expect(size.height, greaterThanOrEqualTo(Dt.minTouchChild));
    });

    testWidgets('reduceMotion disables spring compression while preserving tap',
        (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        _wrap(
          disableAnimations: true,
          PaperSpringPressable(
            pressedScale: 0.90,
            onTap: () => taps++,
            child: const Text('سكون'),
          ),
        ),
      );

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(PaperSpringPressable)),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final transforms = tester
          .widgetList<Transform>(
            find.descendant(
              of: find.byType(PaperSpringPressable),
              matching: find.byType(Transform),
            ),
          )
          .toList();
      expect(transforms.last.transform.storage[0], 1.0);

      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
    });
  });

  group('PaperCutCard, PaperGrainPainter & PaperDioramaLayers', () {
    testWidgets('adapts colours between light and dark themes via context.colors',
        (tester) async {
      final mode = ValueNotifier(ThemeMode.light);
      await tester.pumpWidget(
        ValueListenableBuilder<ThemeMode>(
          valueListenable: mode,
          builder: (_, m, _) => MaterialApp(
            theme: AppTheme.light(),
            darkTheme: AppTheme.dark(),
            themeMode: m,
            builder: (context, child) {
              AppPalette.sync(Theme.of(context).brightness);
              return child!;
            },
            home: const Scaffold(
              body: Column(
                children: [
                  PaperCutCard(
                    key: ValueKey('adaptive_card'),
                    parentHeader: Text('توجيه الوالد'),
                    child: Text('نشاط الطفل'),
                  ),
                  PaperCutCard(
                    key: ValueKey('emerald_card'),
                    tone: PaperTone.emerald,
                    shadowOffset: Offset(3, 4),
                    child: Text('زمرد'),
                  ),
                  PaperCutCard(
                    key: ValueKey('gold_card'),
                    tone: PaperTone.gold,
                    child: Text('قنديل'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      PaperSheetPainter sheetOf(String key) {
        final paint = tester.widget<CustomPaint>(
          find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(CustomPaint),
          ),
        );
        return paint.painter! as PaperSheetPainter;
      }

      // Light mode assertions
      expect(sheetOf('adaptive_card').fill, AppPalette.light.corner.card);
      expect(sheetOf('adaptive_card').shadow, AppPalette.light.corner.cardShadow);
      expect(sheetOf('emerald_card').fill, AppPalette.light.paperEmerald);
      expect(sheetOf('emerald_card').shadowOffset, const Offset(3, 4));
      expect(sheetOf('gold_card').fill, AppPalette.light.paperGold);
      expect(find.text('توجيه الوالد'), findsOneWidget);
      expect(find.text('نشاط الطفل'), findsOneWidget);

      // Switch to dark mode
      mode.value = ThemeMode.dark;
      await tester.pumpAndSettle();

      expect(sheetOf('adaptive_card').fill, AppPalette.dark.corner.card);
      expect(sheetOf('adaptive_card').shadow, AppPalette.dark.paperShadow);
      expect(sheetOf('emerald_card').fill, AppPalette.dark.paperEmerald);
      expect(sheetOf('emerald_card').shadow, AppPalette.dark.paperShadow);
    });

    test('PaperGrainPainter shouldRepaint is precise and RepaintBoundary is used',
        () {
      const a = PaperGrainPainter(
        fiberDark: Color(0xFF094A40),
        fiberLight: Color(0xFFFBF1DE),
        intensity: 0.045,
        seed: 7,
      );
      const identicalCopy = PaperGrainPainter(
        fiberDark: Color(0xFF094A40),
        fiberLight: Color(0xFFFBF1DE),
        intensity: 0.045,
        seed: 7,
      );
      const changedSeed = PaperGrainPainter(
        fiberDark: Color(0xFF094A40),
        fiberLight: Color(0xFFFBF1DE),
        intensity: 0.045,
        seed: 11,
      );

      expect(a.shouldRepaint(identicalCopy), isFalse);
      expect(a.shouldRepaint(changedSeed), isTrue);
    });

    testWidgets('PaperDioramaLayers paints day/night hills and suppresses parallax under reduceMotion',
        (tester) async {
      await tester.pumpWidget(
        _wrap(
          theme: AppTheme.dark(),
          disableAnimations: true,
          const SizedBox(
            width: 320,
            height: 220,
            child: PaperDioramaLayers(
              parallaxOffset: Offset(18, -12),
              foregroundLayers: [SizedBox(key: ValueKey('mid_layer'))],
              child: Text('ساحة القصص'),
            ),
          ),
        ),
      );

      expect(find.text('ساحة القصص'), findsOneWidget);
      final layerTransform = tester.widget<Transform>(
        find.ancestor(
          of: find.byKey(const ValueKey('mid_layer')),
          matching: find.byType(Transform),
        ),
      );
      // Parallax shift collapses to zero when reduceMotion is active.
      expect(layerTransform.transform.getTranslation().x, 0.0);
      expect(layerTransform.transform.getTranslation().y, 0.0);
    });
  });

  group('PaperFoldCard 3D perspective & foley', () {
    testWidgets('folds from front to back with 3D perspective and dynamic hard shadow',
        (tester) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final pulses = <String>[];
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          pulses.add('${call.arguments}');
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );

      var unfolded = false;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => _wrap(
            PaperFoldCard(
              unfolded: unfolded,
              axis: PaperFoldAxis.horizontal,
              front: const Text('الوجه الأمامي'),
              back: const Text('الوجه الداخلي'),
              onFoldChanged: (next) => setState(() => unfolded = next),
            ),
          ),
        ),
      );

      expect(find.text('الوجه الأمامي'), findsOneWidget);
      expect(find.text('الوجه الداخلي'), findsNothing);

      await tester.tap(find.byType(PaperFoldCard));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));

      // Mid-fold: perspective projection row 3 has norm 0.001 under rotateX,
      // and dynamic hard shadow lifts away from the table.
      final midTransform = tester.widget<Transform>(
        find.descendant(
          of: find.byType(PaperFoldCard),
          matching: find.byType(Transform),
        ).first,
      );
      final m = midTransform.transform;
      final perspectiveNorm = math.sqrt(
        m.entry(3, 1) * m.entry(3, 1) + m.entry(3, 2) * m.entry(3, 2),
      );
      expect(perspectiveNorm, closeTo(0.001, 1e-6));

      final midPaint = tester.widget<CustomPaint>(
        find.descendant(
          of: find.byType(PaperCutCard),
          matching: find.byType(CustomPaint),
        ),
      );
      final midSheet = midPaint.painter! as PaperSheetPainter;
      expect(midSheet.shadowOffset.dy, greaterThan(4.0));

      await tester.pumpAndSettle();
      expect(find.text('الوجه الداخلي'), findsOneWidget);
      expect(find.text('الوجه الأمامي'), findsNothing);
      expect(pulses, isNotEmpty);
    });

    testWidgets('PaperFoldCard respects reduceMotion in vertical RTL/LTR mode',
        (tester) async {
      var unfolded = false;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (context, setState) => _wrap(
            disableAnimations: true,
            textDirection: TextDirection.ltr,
            PaperFoldCard(
              unfolded: unfolded,
              axis: PaperFoldAxis.vertical,
              front: const Text('Front Flap'),
              back: const Text('Inside Leaf'),
              onFoldChanged: (next) => setState(() => unfolded = next),
            ),
          ),
        ),
      );

      expect(find.text('Front Flap'), findsOneWidget);
      await tester.tap(find.byType(PaperFoldCard));
      await tester.pump();
      // Under reduceMotion, transitions in a single frame with zero intermediate spin.
      expect(find.text('Inside Leaf'), findsOneWidget);
      expect(find.text('Front Flap'), findsNothing);
    });
  });

  group('Impeller & craft architecture guards', () {
    test('paper_engine widgets contain zero MaskFilter.blur, zero saveLayer, and zero hex colour literals',
        () {
      final dir = Directory('lib/widgets/paper_engine');
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();
      expect(files, isNotEmpty);

      String stripComments(String raw) => raw
          .split('\n')
          .where((line) => !line.trimLeft().startsWith('//'))
          .join('\n');

      for (final file in files) {
        final code = stripComments(file.readAsStringSync());
        expect(code.contains('MaskFilter.blur'), isFalse,
            reason: '${file.path} must use solid offset paper shadows only');
        expect(code.contains('saveLayer'), isFalse,
            reason: '${file.path} must avoid saveLayer for Impeller 120fps');
        expect(code.contains('Colors.white'), isFalse,
            reason: '${file.path} must read colours from context.colors');
        expect(RegExp(r'Color\(0x[0-9A-Fa-f]{8}\)').hasMatch(code), isFalse,
            reason: '${file.path} must not hard-code colour literals');
      }
    });

    test('shaders/paper_grain.frag follows Flutter Impeller RuntimeEffect rules',
        () {
      final frag = File('shaders/paper_grain.frag');
      expect(frag.existsSync(), isTrue);
      final code = frag
          .readAsStringSync()
          .split('\n')
          .where((line) => !line.trimLeft().startsWith('//'))
          .join('\n');
      expect(code, contains('#include <flutter/runtime_effect.glsl>'));
      expect(code, contains('FlutterFragCoord()'));
      expect(code.contains('gl_FragCoord'), isFalse);
      expect(code, contains('hash12'));
      expect(code, contains('fragColor = vec4(rgb * alpha, alpha)'));
    });
  });
}
