import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:almorabbi/features/journey/screens/tasmee_screen.dart';
import 'package:almorabbi/features/journey/services/tajweed_feedback_engine.dart';
import 'package:almorabbi/features/journey/services/tajweed_recitation_engine.dart';
import 'package:almorabbi/features/kg_home/widgets/kg_home_widgets.dart';
import 'package:almorabbi/features/onboarding/providers/onboarding_providers.dart';
import 'package:almorabbi/features/quran/providers/quran_providers.dart';
import 'package:almorabbi/features/routine/providers/child_mode_providers.dart';
import 'package:almorabbi/l10n/app_localizations.dart';
import 'package:almorabbi/state/chat_notifier.dart' show tgClientProvider;
import 'package:almorabbi/theme/app_palette.dart';
import 'package:almorabbi/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSession implements RecitationSessionHandle {
  final chunksCtrl = StreamController<RecitationChunk>.broadcast();
  final endedCtrl = StreamController<RecitationStopReason>.broadcast();
  bool finished = false;

  @override
  Stream<RecitationChunk> get chunks => chunksCtrl.stream;

  @override
  Stream<RecitationStopReason> get ended => endedCtrl.stream;

  @override
  Future<void> finish() async {
    finished = true;
    await chunksCtrl.close();
    endedCtrl.add(RecitationStopReason.userStopped);
    await endedCtrl.close();
  }

  @override
  Future<void> cancel() async {
    await chunksCtrl.close();
    await endedCtrl.close();
  }
}

class _FakeEngine implements RecitationEngine {
  _FakeEngine({required this.configured})
      : _state = ValueNotifier(
          RecitationEngineState(
            phase: configured
                ? RecitationEnginePhase.notDownloaded
                : RecitationEnginePhase.unconfigured,
          ),
        );

  final bool configured;
  final ValueNotifier<RecitationEngineState> _state;
  int downloadCalls = 0;
  int sharingSettingsCalls = 0;
  _FakeSession? activeSession;

  @override
  ValueListenable<RecitationEngineState> get state => _state;

  @override
  bool get isConfigured => configured;

  @override
  Future<void> checkAvailability() async {}

  @override
  Future<void> ensureModel() async {
    downloadCalls++;
    _state.value = const RecitationEngineState(
      phase: RecitationEnginePhase.downloading,
      downloadedBytes: 28 * 1024 * 1024,
      totalBytes: 56 * 1024 * 1024,
    );
    await Future<void>.delayed(Duration.zero);
    _state.value = const RecitationEngineState(
      phase: RecitationEnginePhase.ready,
      storedBytes: 74 * 1024 * 1024,
    );
  }

  @override
  Future<RecitationSessionHandle> startListening({
    int endOnSilenceMs = 1800,
  }) async {
    _state.value = _state.value.copyWith(phase: RecitationEnginePhase.listening);
    return activeSession = _FakeSession();
  }

  @override
  Future<RecitationSessionHandle> startFromSamples(
    Float32List samples, {
    int sampleRate = 16000,
  }) =>
      startListening();

  @override
  Future<void> removeModel() async {
    _state.value = const RecitationEngineState(
      phase: RecitationEnginePhase.notDownloaded,
      storedBytes: 0,
    );
  }

  @override
  Future<void> openSharingSettings() async {
    sharingSettingsCalls++;
  }

  @override
  Future<Map<String, Object?>> diagnose() async => {
        'configured': configured,
        'phase': _state.value.phase.name,
      };

  @override
  void dispose() => _state.dispose();
}

class _LockedChildModeNotifier extends ChildModeNotifier {
  _LockedChildModeNotifier(super.client) {
    state = const ChildModeState(active: true, childId: 7);
  }
}

Future<ProviderContainer> _pumpTasmee(
  WidgetTester tester, {
  required _FakeEngine engine,
  RecitationMode initialMode = RecitationMode.baraemKg,
  bool lockBaraemMode = false,
  bool activeChildMode = false,
  int surah = 112,
  int from = 1,
  int to = 4,
  ThemeData? theme,
}) async {
  await tester.runAsync(() async {
    GoogleFonts.amiriQuran();
    await GoogleFonts.pendingFonts();
  });
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final quranRaw =
      (jsonDecode(File('assets/data/quran.json').readAsStringSync())
              as Map<String, dynamic>)
          .map((k, v) => MapEntry(k, v as List<dynamic>));
  final refRepo = TasmeeRefRepository.fromJsonString(
    File('assets/data/tasmee_juz_amma_ref.json').readAsStringSync(),
  );

  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWith((_) async => prefs),
      quranDataProvider.overrideWith((_) async => quranRaw),
      recitationEngineProvider.overrideWith((ref) {
        ref.onDispose(engine.dispose);
        return engine;
      }),
      tasmeeRefRepositoryProvider.overrideWith((_) async => refRepo),
      if (activeChildMode)
        childModeProvider.overrideWith(
          (ref) => _LockedChildModeNotifier(ref.read(tgClientProvider)),
        ),
    ],
  );
  addTearDown(container.dispose);
  await container.read(sharedPreferencesProvider.future);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('ar'),
        theme: theme ?? AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: TasmeeScreen(
          childId: 7,
          childName: 'سارة',
          surah: surah,
          from: from,
          to: to,
          initialMode: initialMode,
          lockBaraemMode: lockBaraemMode,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

void main() {
  testWidgets(
    'unconfigured key renders cleanly, keeps disclaimer, and downloads nothing',
    (tester) async {
      final engine = _FakeEngine(configured: false);
      await _pumpTasmee(tester, engine: engine);

      expect(engine.downloadCalls, 0);
      await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('tasmee-smart-unconfigured')), findsOneWidget);
      expect(find.byKey(const ValueKey('tasmee-smart-disclaimer')), findsOneWidget);
      expect(engine.downloadCalls, 0);

      // Manual parent tapping continues working normally alongside smart panel.
      await tester.tap(find.byKey(const ValueKey('w-1-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('slip-omit')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.remove_circle_outline), findsOneWidget);
    },
  );

  testWidgets(
    'configured on-demand download + dual-mode live chunk evaluation + stop',
    (tester) async {
      final engine = _FakeEngine(configured: true);
      await _pumpTasmee(
        tester,
        engine: engine,
        initialMode: RecitationMode.baraemKg,
      );

      // Never downloads automatically on screen open.
      expect(engine.downloadCalls, 0);

      await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<ChoiceChip>(find.byKey(const ValueKey('tasmee-mode-baraem'))).selected,
        isTrue,
      );

      await tester.tap(find.byKey(const ValueKey('tasmee-smart-download')));
      await tester.pumpAndSettle();
      expect(engine.downloadCalls, 1);

      await tester.ensureVisible(find.byKey(const ValueKey('tasmee-smart-sharing')));
      await tester.tap(find.byKey(const ValueKey('tasmee-smart-sharing')));
      await tester.pumpAndSettle();
      expect(engine.sharingSettingsCalls, 1);

      await tester.tap(find.byKey(const ValueKey('tasmee-smart-listen')));
      await tester.pumpAndSettle();
      expect(engine.activeSession, isNotNull);

      // Emit Al-Ikhlas 112:1 tokens ("قل هو الله أحد")
      engine.activeSession!.chunksCtrl.add(
        const RecitationChunk(
          tokens: [
            RecitationToken(name: 'ق', firstMs: 0, lastMs: 60),
            RecitationToken(name: 'u', firstMs: 60, lastMs: 120),
            RecitationToken(name: 'ل', firstMs: 120, lastMs: 180),
            RecitationToken(name: '|', firstMs: 190, lastMs: 190),
            RecitationToken(name: 'ه', firstMs: 200, lastMs: 260),
            RecitationToken(name: 'u', firstMs: 260, lastMs: 320),
            RecitationToken(name: 'و', firstMs: 320, lastMs: 380),
            RecitationToken(name: 'a', firstMs: 380, lastMs: 440),
          ],
          isFinal: false,
          speechDetected: true,
          heads: TajweedHeadScores(qalqalahConfidence: 0.4),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('tasmee-smart-feedback')), findsOneWidget);
      // Sprouts mode suppresses tajweed cue chips
      expect(find.byType(Chip), findsNothing);

      // Switch to Mastery mode and emit weak qalqalah chunk at verse end ("أحد")
      await tester.tap(find.byKey(const ValueKey('tasmee-mode-itqan')));
      await tester.pumpAndSettle();
      engine.activeSession!.chunksCtrl.add(
        const RecitationChunk(
          tokens: [
            RecitationToken(name: 'ق', firstMs: 0, lastMs: 60),
            RecitationToken(name: 'u', firstMs: 60, lastMs: 120),
            RecitationToken(name: 'ل', firstMs: 120, lastMs: 180),
            RecitationToken(name: '|', firstMs: 190, lastMs: 190),
            RecitationToken(name: 'ه', firstMs: 200, lastMs: 260),
            RecitationToken(name: 'u', firstMs: 260, lastMs: 320),
            RecitationToken(name: 'و', firstMs: 320, lastMs: 380),
            RecitationToken(name: 'a', firstMs: 380, lastMs: 440),
            RecitationToken(name: '|', firstMs: 450, lastMs: 450),
            RecitationToken(name: 'ل', firstMs: 460, lastMs: 520),
            RecitationToken(name: 'aa', firstMs: 520, lastMs: 740),
            RecitationToken(name: 'ه', firstMs: 740, lastMs: 800),
            RecitationToken(name: 'u', firstMs: 800, lastMs: 860),
            RecitationToken(name: '|', firstMs: 870, lastMs: 870),
            RecitationToken(name: 'ء', firstMs: 880, lastMs: 940),
            RecitationToken(name: 'a', firstMs: 940, lastMs: 1000),
            RecitationToken(name: 'ح', firstMs: 1000, lastMs: 1060),
            RecitationToken(name: 'a', firstMs: 1060, lastMs: 1120),
            RecitationToken(name: 'د', firstMs: 1120, lastMs: 1180),
          ],
          isFinal: true,
          speechDetected: true,
          heads: TajweedHeadScores(qalqalahConfidence: 0.4),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Chip), findsAtLeastNWidgets(1));

      await tester.ensureVisible(find.byKey(const ValueKey('tasmee-smart-stop')));
      await tester.tap(find.byKey(const ValueKey('tasmee-smart-stop')));
      await tester.pumpAndSettle();
      expect(engine.activeSession!.finished, isTrue);
    },
  );

  testWidgets('openKgTasmee routes into TasmeeScreen in baraemKg mode', (tester) async {
    await tester.runAsync(() async {
      GoogleFonts.amiriQuran();
      await GoogleFonts.pendingFonts();
    });
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final quranRaw =
        (jsonDecode(File('assets/data/quran.json').readAsStringSync())
                as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, v as List<dynamic>));
    final engine = _FakeEngine(configured: false);
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWith((_) async => prefs),
        quranDataProvider.overrideWith((_) async => quranRaw),
        recitationEngineProvider.overrideWith((_) => engine),
      ],
    );
    addTearDown(container.dispose);
    await container.read(sharedPreferencesProvider.future);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Consumer(
            builder: (context, ref, _) => Scaffold(
              body: ElevatedButton(
                onPressed: () => openKgTasmee(
                  context,
                  ref,
                  childId: 1,
                  surah: 1,
                  from: 1,
                  to: 2,
                ),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();

    final screen = tester.widget<TasmeeScreen>(find.byType(TasmeeScreen));
    expect(screen.initialMode, RecitationMode.baraemKg);
    expect(screen.lockBaraemMode, isTrue);

    await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tasmee-mode-baraem')), findsOneWidget);
    expect(find.byKey(const ValueKey('tasmee-mode-itqan')), findsNothing);
  });

  testWidgets('child mode locks TasmeeScreen exclusively to baraemKg and supports Juz Amma (78)', (tester) async {
    final engine = _FakeEngine(configured: true);
    await _pumpTasmee(
      tester,
      engine: engine,
      initialMode: RecitationMode.itqanTajweed,
      activeChildMode: true,
      surah: 78,
      from: 1,
      to: 5,
    );

    await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('tasmee-mode-baraem')), findsOneWidget);
    expect(find.byKey(const ValueKey('tasmee-mode-itqan')), findsNothing);
    expect(find.byKey(const ValueKey('tasmee-smart-unsupported')), findsNothing);
    expect(find.byKey(const ValueKey('tasmee-smart-download')), findsOneWidget);
  });

  testWidgets('dark mode card uses theme dark surfaceAlt and WCAG AA contrast controls', (tester) async {
    final engine = _FakeEngine(configured: true);
    await _pumpTasmee(
      tester,
      engine: engine,
      theme: AppTheme.dark(),
      initialMode: RecitationMode.baraemKg,
      lockBaraemMode: true,
    );

    // Manual Tasmee header & ayah markers also read context.colors dark tokens.
    final hintIcon = tester.widget<Icon>(find.byIcon(Icons.hearing_outlined));
    expect(hintIcon.color, AppPalette.dark.textSecondary);
    final hintText = tester.widget<Text>(find.textContaining('اسمع من طفلك'));
    expect(hintText.style?.color, AppPalette.dark.textSecondary);
    final ayahMarker = tester.widget<Text>(find.textContaining('﴿١﴾'));
    expect(ayahMarker.style?.color, AppPalette.dark.primary);

    await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
    await tester.pumpAndSettle();

    final cardContainer = tester.widget<Container>(
      find.byKey(const ValueKey('tasmee-smart-card')),
    );
    final cardBox = cardContainer.decoration! as BoxDecoration;
    expect(cardBox.color, AppPalette.dark.surfaceAlt);

    // Mode badge uses dark warningBg/warningFg.
    final badgeFinder = find.descendant(
      of: find.byKey(const ValueKey('tasmee-smart-toggle')),
      matching: find.textContaining('وضع البراعم'),
    );
    final badgeText = tester.widget<Text>(badgeFinder);
    expect(badgeText.style?.color, AppPalette.dark.warningFg);
    final badgeContainer = tester.widget<Container>(
      find.ancestor(
        of: badgeFinder,
        matching: find.byType(Container),
      ).first,
    );
    expect((badgeContainer.decoration! as BoxDecoration).color, AppPalette.dark.warningBg);

    expect(find.byType(ChoiceChip), findsNothing);
    final baraemPill = tester.widget<Container>(
      find.byKey(const ValueKey('tasmee-mode-baraem')),
    );
    expect((baraemPill.decoration! as BoxDecoration).color, AppPalette.dark.primary);
    final pillIcon = tester.widget<Icon>(
      find.descendant(
        of: find.byKey(const ValueKey('tasmee-mode-baraem')),
        matching: find.byIcon(Icons.check_rounded),
      ),
    );
    expect(pillIcon.color, AppPalette.dark.onPrimary);
    final pillText = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('tasmee-mode-baraem')),
        matching: find.byType(Text),
      ),
    );
    expect(pillText.style?.color, AppPalette.dark.onPrimary);

    final dlBtn = tester.widget<FilledButton>(
      find.byKey(const ValueKey('tasmee-smart-download')),
    );
    expect(
      dlBtn.style?.backgroundColor?.resolve({}),
      AppPalette.dark.primary,
    );
    expect(
      dlBtn.style?.foregroundColor?.resolve({}),
      AppPalette.dark.onPrimary,
    );
  });

  testWidgets('dark mode unlocked shows both chips with theme surface and ink', (tester) async {
    final engine = _FakeEngine(configured: true);
    await _pumpTasmee(
      tester,
      engine: engine,
      theme: AppTheme.dark(),
      initialMode: RecitationMode.baraemKg,
    );

    await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
    await tester.pumpAndSettle();

    final baraemChip = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('tasmee-mode-baraem')),
    );
    expect(baraemChip.selected, isTrue);
    expect(baraemChip.selectedColor, AppPalette.dark.primary);
    expect(baraemChip.labelStyle?.color, AppPalette.dark.onPrimary);

    final itqanChip = tester.widget<ChoiceChip>(
      find.byKey(const ValueKey('tasmee-mode-itqan')),
    );
    expect(itqanChip.backgroundColor, AppPalette.dark.surface);
    expect(itqanChip.labelStyle?.color, AppPalette.dark.ink);
  });

  testWidgets('error branches distinguish invalid_key, download_failed, sdk/server/unknown, and mic', (tester) async {
    for (final code in ['sdk_too_old', 'server_rejected', 'unknown']) {
      await tester.pumpWidget(const SizedBox.shrink());
      final engine = _FakeEngine(configured: true);
      engine._state.value = RecitationEngineState(
        phase: RecitationEnginePhase.error,
        errorCode: code,
      );
      await _pumpTasmee(tester, engine: engine, theme: AppTheme.dark());
      await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
      await tester.pumpAndSettle();

      final errText = tester.widget<Text>(
        find.byKey(const ValueKey('tasmee-smart-error-text')),
      );
      expect(errText.data, isNot(contains('مفتاح')));
      expect(errText.data, contains('تعذّر تشغيل التسميع'));
      final actionText = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('tasmee-smart-error-action')),
          matching: find.byType(Text),
        ),
      );
      expect(actionText.data, contains('إعادة المحاولة'));
      expect(actionText.data, isNot(contains('تحميل')));
    }

    // download_failed shows download prompt
    await tester.pumpWidget(const SizedBox.shrink());
    final dlEngine = _FakeEngine(configured: true);
    dlEngine._state.value = const RecitationEngineState(
      phase: RecitationEnginePhase.error,
      errorCode: 'download_failed',
    );
    await _pumpTasmee(tester, engine: dlEngine, theme: AppTheme.dark());
    await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
    await tester.pumpAndSettle();
    final dlActionText = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('tasmee-smart-error-action')),
        matching: find.byType(Text),
      ),
    );
    expect(dlActionText.data, contains('تحميل'));

    // invalid_key shows key-missing with no retry/download action button
    await tester.pumpWidget(const SizedBox.shrink());
    final keyEngine = _FakeEngine(configured: true);
    keyEngine._state.value = const RecitationEngineState(
      phase: RecitationEnginePhase.error,
      errorCode: 'invalid_key',
    );
    await _pumpTasmee(tester, engine: keyEngine, theme: AppTheme.dark());
    await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
    await tester.pumpAndSettle();
    final keyErrText = tester.widget<Text>(
      find.byKey(const ValueKey('tasmee-smart-error-text')),
    );
    expect(keyErrText.data, contains('مفتاح'));
    expect(find.byKey(const ValueKey('tasmee-smart-error-action')), findsNothing);
  });

  testWidgets('QuranLabTajweedEngine.openSharingSettings handles plugin failures without throwing or mutating state', (tester) async {
    final engine = QuranLabTajweedEngine(apiKey: 'dummy_non_secret_test_key');
    addTearDown(engine.dispose);

    expect(engine.state.value.phase, RecitationEnginePhase.notDownloaded);
    await tester.runAsync(() => engine.openSharingSettings());
    expect(engine.state.value.phase, RecitationEnginePhase.notDownloaded);
    expect(engine.state.value.errorCode, isNull);
  });

  testWidgets('non-network microphone error shows mic guidance without download prompt', (tester) async {
    final engine = _FakeEngine(configured: true);
    engine._state.value = const RecitationEngineState(
      phase: RecitationEnginePhase.error,
      errorCode: 'microphone_denied',
    );
    await _pumpTasmee(tester, engine: engine, theme: AppTheme.dark());

    await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
    await tester.pumpAndSettle();

    final errText = tester.widget<Text>(
      find.byKey(const ValueKey('tasmee-smart-error-text')),
    );
    expect(errText.data, contains('الميكروفون'));
    final actionText = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('tasmee-smart-error-action')),
        matching: find.byType(Text),
      ),
    );
    expect(actionText.data, isNot(contains('تحميل')));
  });

  testWidgets(
    'unsupported surah renders clear notice instead of silent voice start',
    (tester) async {
      await tester.runAsync(() async {
        GoogleFonts.amiriQuran();
        await GoogleFonts.pendingFonts();
      });
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final quranRaw =
          (jsonDecode(File('assets/data/quran.json').readAsStringSync())
                  as Map<String, dynamic>)
              .map((k, v) => MapEntry(k, v as List<dynamic>));
      final refRepo = TasmeeRefRepository.fromJsonString(
        File('assets/data/tasmee_juz_amma_ref.json').readAsStringSync(),
      );
      final engine = _FakeEngine(configured: true);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWith((_) async => prefs),
          quranDataProvider.overrideWith((_) async => quranRaw),
          recitationEngineProvider.overrideWith((ref) {
            ref.onDispose(engine.dispose);
            return engine;
          }),
          tasmeeRefRepositoryProvider.overrideWith((_) async => refRepo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('ar'),
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const TasmeeScreen(
              childId: 7,
              childName: 'سارة',
              surah: 2,
              from: 1,
              to: 3,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('tasmee-smart-unsupported')), findsOneWidget);
      expect(find.byKey(const ValueKey('tasmee-smart-download')), findsNothing);
      expect(find.byKey(const ValueKey('tasmee-smart-listen')), findsNothing);
    },
  );

  testWidgets(
    'Al-Fatiha live feedback hides raw Latin phonemes, keeps >65% screen for verses, and encourages mid-surah clean stop',
    (tester) async {
      tester.view.physicalSize = const Size(411, 891) * 2.75;
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);

      final engine = _FakeEngine(configured: true);
      await _pumpTasmee(
        tester,
        engine: engine,
        initialMode: RecitationMode.itqanTajweed,
        surah: 1,
        from: 1,
        to: 7,
      );

      await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
      await tester.pumpAndSettle();

      // Even in the expanded pre-download idle state, verses occupy > 65% of screen!
      final idleListRect = tester.getRect(find.byType(ListView));
      expect(idleListRect.height / 891.0, greaterThan(0.65));

      await tester.tap(find.byKey(const ValueKey('tasmee-smart-download')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tasmee-smart-listen')));
      await tester.pumpAndSettle();

      final refRepo = TasmeeRefRepository.fromJsonString(
        File('assets/data/tasmee_juz_amma_ref.json').readAsStringSync(),
      );
      final fatiha1To4 = refRepo.wordsForRange(1, 1, 4);
      var tMs = 0;
      final continuousChunkTokens = <RecitationToken>[
        for (final w in fatiha1To4)
          for (final p in w.expectedPhones)
            () {
              final dur = (p == 'aa' || p == 'ii' || p == 'uu') ? 220 : 70;
              final tok = RecitationToken(
                name: p,
                firstMs: tMs,
                lastMs: tMs + 10,
                confidence: 0.99,
              );
              tMs += dur;
              return tok;
            }(),
      ];

      engine.activeSession!.chunksCtrl.add(
        RecitationChunk(
          tokens: continuousChunkTokens,
          isFinal: true,
          speechDetected: true,
          heads: const TajweedHeadScores(
            ghunnaConfidence: 0.95,
            qalqalahConfidence: 0.95,
            maddTimingRatio: 1.0,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tasmee-smart-stop')));
      await tester.pumpAndSettle();

      // Bug 1: Zero raw phoneme tokens ('aa', 'ii', 'uu') rendered in any Text widget.
      final latinPhoneme = RegExp(r'\b(aa|ii|uu)\b');
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        final s = t.data ?? t.textSpan?.toPlainText() ?? '';
        expect(
          latinPhoneme.hasMatch(s),
          isFalse,
          reason: 'Raw Latin phoneme leaked to UI: "$s"',
        );
      }

      // Bug 2: Mid-surah stop shows encouraging partial summary, not false retry error.
      expect(find.textContaining('أحسنت! أتممت'), findsOneWidget);
      expect(find.textContaining('تمت تلاوة'), findsOneWidget);
      expect(find.textContaining('أعد قراءة الكلمة المحددة'), findsNothing);

      // Bug 3: Quran verse list occupies > 65% of screen height and Ayah 1 word 0 is visible.
      final listRect = tester.getRect(find.byType(ListView));
      expect(listRect.height / 891.0, greaterThan(0.65));
      expect(find.byKey(const ValueKey('w-1-0')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
