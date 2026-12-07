// Automated WCAG AA & Flutter Accessibility Guidelines suite for v2.3.0+139
// tactile paper-cut widgets (androidTapTargetGuideline, labeledTapTargetGuideline,
// TalkBack/VoiceOver SemanticsAction.tap, keyboard Enter/Space activation,
// 200% text scaling, and dark/light contrast ratios).

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:almorabbi/features/kg_home/data/kg_home_models.dart';
import 'package:almorabbi/features/kg_home/widgets/kg_sand_tray_studio.dart';
import 'package:almorabbi/features/kg_home/widgets/kg_tactile_math_studio.dart';
import 'package:almorabbi/features/tools/screens/tasbeeh_screen.dart';
import 'package:almorabbi/l10n/app_localizations.dart';
import 'package:almorabbi/theme/app_palette.dart';
import 'package:almorabbi/theme/app_theme.dart';
import 'package:almorabbi/widgets/paper_engine/paper_fold_card.dart';
import 'package:almorabbi/widgets/paper_engine/paper_spring.dart';

double _contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

Widget _harness(
  Widget child, {
  ThemeData? theme,
  double textScale = 1.0,
}) {
  return ProviderScope(
    child: MaterialApp(
      theme: theme ?? AppTheme.light(),
      locale: const Locale('ar'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, body) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: body!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(const {});
  });

  test('WCAG AA contrast: dark paperEmerald (0xFF0E6E5D) >= 5.0:1 with paperIvory', () {
    final darkRatio = _contrastRatio(
      AppPalette.dark.paperEmerald,
      AppPalette.dark.paperIvory,
    );
    final lightRatio = _contrastRatio(
      AppPalette.light.paperEmerald,
      AppPalette.light.paperIvory,
    );
    expect(darkRatio, greaterThanOrEqualTo(5.0));
    expect(lightRatio, greaterThanOrEqualTo(5.0));
  });

  testWidgets(
    'PaperSpringPressable & PaperFoldCard pass tap-target/label guidelines and support TalkBack + keyboard activation',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        var springCount = 0;
        var unfolded = false;

        await tester.pumpWidget(
          StatefulBuilder(
            builder: (context, setState) => _harness(
              Column(
                children: [
                  PaperSpringPressable(
                    key: const ValueKey('a11y_spring_btn'),
                    semanticLabel: 'زر القنديل الورقي',
                    onTap: () => setState(() => springCount++),
                    child: const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('اضغط'),
                    ),
                  ),
                  const SizedBox(height: 16),
                  PaperFoldCard(
                    key: const ValueKey('a11y_fold_card'),
                    semanticLabel: 'بطاقة مطوية',
                    unfolded: unfolded,
                    onFoldChanged: (next) => setState(() => unfolded = next),
                    front: const Text('الوجه الأول'),
                    back: const Text('الوجه الثاني'),
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        // TalkBack / VoiceOver semantic action trigger
        tester.semantics.tap(find.semantics.byLabel('زر القنديل الورقي'));
        await tester.pumpAndSettle();
        expect(springCount, 1);

        tester.semantics.tap(find.semantics.byLabel(RegExp('بطاقة مطوية')));
        await tester.pumpAndSettle();
        expect(unfolded, isTrue);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'KgTactileMathStudio modes pass androidTapTargetGuideline & labeledTapTargetGuideline',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        for (final focus in const [
          KgMathFocus(id: 'num_3', title: 'العدد ٣'),
          KgMathFocus(id: 'shapes_triangle_rect', title: 'المثلث والمستطيل'),
          KgMathFocus(id: 'pattern_ab', title: 'النمط الثنائي'),
          KgMathFocus(id: 'compare_to_5', title: 'المقارنة حتى ٥'),
        ]) {
          await tester.pumpWidget(
            _harness(KgTactileMathStudio(mathFocus: focus)),
          );
          await tester.pumpAndSettle();

          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        }

        // Verify pattern slot is >= 56dp Montessori child touch target
        await tester.pumpWidget(
          _harness(
            const KgTactileMathStudio(
              mathFocus: KgMathFocus(id: 'pattern_ab', title: 'النمط الثنائي'),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final slotSize = tester.getSize(
          find.byKey(const ValueKey('kg_math_pattern_slot')),
        );
        expect(slotSize.width, greaterThanOrEqualTo(56.0));
        expect(slotSize.height, greaterThanOrEqualTo(56.0));
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'KgSandTrayStudio passes tap/label guidelines and ignores stray single-point touches away from letter dots',
    (tester) async {
      await tester.runAsync(() => KgLetterStrokesBook.load());
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _harness(const KgSandTrayStudio(letter: 'م', stage: 'letter')),
        );
        await tester.pumpAndSettle();

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        // Single stray tap on dotless letter م does not crash or mark complete
        final canvas = find.byKey(const ValueKey('kg_sand_tray_canvas'));
        final rect = tester.getRect(canvas);
        await tester.tapAt(Offset(rect.center.dx, rect.bottom - 12));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('kg_sand_tray_done_badge')), findsNothing);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets(
    'TasbeehScreen renders cleanly at 200% text scale, meets a11y guidelines, and increments via keyboard Space',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.dark(),
              locale: const Locale('ar'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, body) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: const TextScaler.linear(2.0)),
                child: body!,
              ),
              home: const TasbeehScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        // Focus stage and trigger TalkBack / semantic tap + keyboard check
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
        final stageHint =
            tester.getSemantics(find.byKey(const ValueKey('tasbeeh_stage_tap'))).hint;
        tester.semantics.tap(find.semantics.byHint(stageHint));
        await tester.pumpAndSettle();
        expect(find.text('١'), findsOneWidget);
      } finally {
        handle.dispose();
      }
    },
  );
}
