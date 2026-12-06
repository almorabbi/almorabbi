import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:almorabbi/features/child_memory/screens/privacy_screen.dart';
import 'package:almorabbi/features/journey/screens/tasmee_screen.dart';
import 'package:almorabbi/features/journey/services/tajweed_feedback_engine.dart';
import 'package:almorabbi/features/journey/services/tajweed_recitation_engine.dart';
import 'package:almorabbi/features/onboarding/providers/onboarding_providers.dart';
import 'package:almorabbi/l10n/app_localizations.dart';
import 'package:almorabbi/theme/app_theme.dart';

const String _benchDir = '/data/user/0/com.alsaba.almorabbi/files/tf_bench';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('TajweedFormer V4 live audio, latency, and RAM benchmark',
      (WidgetTester tester) async {
    final keyFile = File('$_benchDir/key');
    final manifestFile = File('$_benchDir/manifest.json');
    final outFile = File('$_benchDir/v4_live_results.json');

    expect(
      keyFile.existsSync(),
      isTrue,
      reason: 'Missing runtime key file in $_benchDir/key',
    );
    expect(
      manifestFile.existsSync(),
      isTrue,
      reason: 'Missing audio manifest in $_benchDir/manifest.json',
    );

    final key = keyFile.readAsStringSync().trim();
    expect(key.isNotEmpty, isTrue, reason: 'Runtime key file must not be empty');

    QuranLabTajweedEngine? engine;
    try {
      final repo = await TasmeeRefRepository.loadFromBundle();
      final rawManifest =
          jsonDecode(manifestFile.readAsStringSync()) as List<dynamic>;
      final manifest = rawManifest
          .map((e) => Map<String, Object?>.from(e as Map))
          .toList(growable: false);

      debugPrint('V4BENCH_PHASE=BASELINE');
      final baselineRssBytes = ProcessInfo.currentRss;
      await Future<void>.delayed(const Duration(seconds: 3));

      engine = QuranLabTajweedEngine(apiKey: key);
      await engine.checkAvailability();

      final downloadSw = Stopwatch()..start();
      await engine.ensureModel();
      downloadSw.stop();

      final stateAfterEnsure = engine.state.value;
      expect(
        stateAfterEnsure.phase,
        RecitationEnginePhase.ready,
        reason:
            'ensureModel failed: ${stateAfterEnsure.errorCode} ${stateAfterEnsure.errorMessage}',
      );

      final diagnose = await engine.diagnose();
      debugPrint('V4BENCH_PHASE=MODEL_LOADED');
      final afterLoadRssBytes = ProcessInfo.currentRss;
      await Future<void>.delayed(const Duration(seconds: 3));

      var peakRssBytes = math.max(baselineRssBytes, afterLoadRssBytes);
      final clipResults = <Map<String, Object?>>[];

      for (var i = 0; i < manifest.length; i++) {
        final item = manifest[i];
        final id = item['id']! as String;
        final category = item['category']! as String;
        final errorKind = item['errorKind'] as String?;
        final surah = (item['surah']! as num).toInt();
        final ayah = (item['ayah']! as num).toInt();
        final fromAyah = (item['fromAyah']! as num).toInt();
        final toAyah = (item['toAyah']! as num).toInt();
        final fileName = item['file']! as String;

        final audioFile = File('$_benchDir/$fileName');
        if (!audioFile.existsSync()) {
          throw StateError('Missing bench audio file: ${audioFile.path}');
        }

        final rawBytes = audioFile.readAsBytesSync();
        final aligned = Uint8List.fromList(rawBytes);
        final samples =
            aligned.buffer.asFloat32List(0, aligned.lengthInBytes ~/ 4);
        final audioMs = (samples.length * 1000.0) / 16000.0;

        if (i == 0 || i == 15 || i == 30) {
          debugPrint('V4BENCH_PHASE=INFER_ACTIVE idx=$i id=$id');
        }

        final wallSw = Stopwatch()..start();
        final handle = await engine.startFromSamples(samples, sampleRate: 16000);

        final chunkTimesMs = <double>[];
        var lastChunkMs = 0.0;
        RecitationChunk? latestChunk;
        RecitationChunk? finalChunk;
        var anySpeechDetected = false;
        Object? streamError;
        final doneCompleter = Completer<void>();

        late final StreamSubscription<RecitationChunk> chunkSub;
        late final StreamSubscription<RecitationStopReason> endSub;

        chunkSub = handle.chunks.listen(
          (chunk) {
            final nowMs = wallSw.elapsedMicroseconds / 1000.0;
            if (chunkTimesMs.isNotEmpty) {
              chunkTimesMs.add(nowMs - lastChunkMs);
            } else {
              chunkTimesMs.add(nowMs);
            }
            lastChunkMs = nowMs;
            latestChunk = chunk;
            if (chunk.speechDetected) {
              anySpeechDetected = true;
            }
            if (chunk.isFinal) {
              finalChunk = chunk;
            }
          },
          onError: (Object err) {
            streamError ??= err;
            if (!doneCompleter.isCompleted) {
              doneCompleter.complete();
            }
          },
          onDone: () {
            if (!doneCompleter.isCompleted) {
              doneCompleter.complete();
            }
          },
        );

        endSub = handle.ended.listen((_) {
          if (!doneCompleter.isCompleted) {
            doneCompleter.complete();
          }
        });

        try {
          await doneCompleter.future.timeout(const Duration(seconds: 90));
        } on TimeoutException {
          await handle.cancel();
        } finally {
          wallSw.stop();
          await chunkSub.cancel();
          await endSub.cancel();
        }

        try {
          await handle.finish();
        } catch (_) {}

        if (streamError != null) {
          throw StateError('Stream error on $id: $streamError');
        }

        final curRss = ProcessInfo.currentRss;
        if (curRss > peakRssBytes) {
          peakRssBytes = curRss;
        }

        final wallMs = wallSw.elapsedMicroseconds / 1000.0;
        final usedChunk = finalChunk ?? latestChunk;
        final tokens = usedChunk?.tokens ?? const <RecitationToken>[];
        final heads = usedChunk?.heads ?? const TajweedHeadScores();
        final speechDetected = usedChunk?.speechDetected ?? false;

        final expectedWords = repo.wordsForRange(surah, fromAyah, toAyah);
        final kgEval = TasmeeFeedbackEvaluator.evaluate(
          mode: RecitationMode.baraemKg,
          expectedWords: expectedWords,
          decodedTokens: tokens,
          heads: heads,
          isFinal: true,
        );
        final itqanEval = TasmeeFeedbackEvaluator.evaluate(
          mode: RecitationMode.itqanTajweed,
          expectedWords: expectedWords,
          decodedTokens: tokens,
          heads: heads,
          isFinal: true,
        );

        final sortedDeltas = List<double>.from(chunkTimesMs)..sort();
        final chunkCount = chunkTimesMs.length;
        final p50 = _percentile(sortedDeltas, 0.50);
        final p95 = _percentile(sortedDeltas, 0.95);
        final num320Chunks = audioMs / 320.0;
        final msPer320 = num320Chunks > 0 ? wallMs / num320Chunks : 0.0;
        final rtf = audioMs > 0 ? wallMs / audioMs : 0.0;

        clipResults.add({
          'id': id,
          'category': category,
          'errorKind': errorKind,
          'surah': surah,
          'ayah': ayah,
          'audioMs': double.parse(audioMs.toStringAsFixed(2)),
          'wallMs': double.parse(wallMs.toStringAsFixed(2)),
          'rtf': double.parse(rtf.toStringAsFixed(4)),
          'msPer320msChunk': double.parse(msPer320.toStringAsFixed(2)),
          'chunkCount': chunkCount,
          'chunkDeltaP50Ms': double.parse(p50.toStringAsFixed(2)),
          'chunkDeltaP95Ms': double.parse(p95.toStringAsFixed(2)),
          'tokenCount': tokens.length,
          'speechDetected': speechDetected,
          'anySpeechDetected': anySpeechDetected,
          'decodedPhones': tokens.map((t) => t.name).toList(),
          'heads': {
            'ghunnaConfidence':
                double.parse(heads.ghunnaConfidence.toStringAsFixed(4)),
            'qalqalahConfidence':
                double.parse(heads.qalqalahConfidence.toStringAsFixed(4)),
            'maddTimingRatio':
                double.parse(heads.maddTimingRatio.toStringAsFixed(4)),
            'timelineFrames': heads.timelineFrames.length,
          },
          'baraemKg': _evalToJson(kgEval),
          'itqanTajweed': _evalToJson(itqanEval),
        });
      }

      debugPrint('V4BENCH_PHASE=INFER_DONE');
      final afterInferRssBytes = ProcessInfo.currentRss;
      await Future<void>.delayed(const Duration(seconds: 3));

      // Live emulator UI checks & light/dark PNG capture on the ready model.
      final prefs = await SharedPreferences.getInstance();
      final tasmeeLightKey = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWith((_) async => prefs),
            recitationEngineProvider.overrideWith((_) => engine!),
          ],
          child: RepaintBoundary(
            key: tasmeeLightKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: const Locale('ar'),
              theme: AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const TasmeeScreen(
                childId: 7,
                childName: 'سارة',
                surah: 78,
                from: 1,
                to: 5,
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 150));
        if (find.byKey(const ValueKey('tasmee-smart-toggle')).evaluate().isNotEmpty &&
            find.byKey(const ValueKey('w-1-0')).evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.byKey(const ValueKey('tasmee-smart-toggle')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('tasmee-smart-listen')), findsOneWidget);
      final tasmeeLightPng = await _capturePng(
        tester,
        tasmeeLightKey,
        '$_benchDir/tasmee_light.png',
      );

      final tasmeeDarkKey = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWith((_) async => prefs),
            recitationEngineProvider.overrideWith((_) => engine!),
          ],
          child: RepaintBoundary(
            key: tasmeeDarkKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: const Locale('ar'),
              theme: AppTheme.dark(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const TasmeeScreen(
                childId: 7,
                childName: 'سارة',
                surah: 78,
                from: 1,
                to: 5,
                initialMode: RecitationMode.baraemKg,
                lockBaraemMode: true,
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 150));
        if (find.byKey(const ValueKey('tasmee-smart-toggle')).evaluate().isNotEmpty &&
            find.byKey(const ValueKey('w-1-0')).evaluate().isNotEmpty) {
          break;
        }
      }
      await tester.tap(find.byKey(const ValueKey('tasmee-smart-toggle')));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const ValueKey('tasmee-mode-baraem')), findsOneWidget);
      expect(find.byKey(const ValueKey('tasmee-smart-listen')), findsOneWidget);
      final tasmeeDarkPng = await _capturePng(
        tester,
        tasmeeDarkKey,
        '$_benchDir/tasmee_dark.png',
      );

      final privacyDarkKey = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWith((_) async => prefs),
            recitationEngineProvider.overrideWith((_) => engine!),
          ],
          child: RepaintBoundary(
            key: privacyDarkKey,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: const Locale('ar'),
              theme: AppTheme.dark(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const PrivacyScreen(),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      final privacySharingFinder = find.byKey(const ValueKey('tasmee-privacy-sharing'));
      expect(privacySharingFinder, findsOneWidget);
      final privacyDarkPng = await _capturePng(
        tester,
        privacyDarkKey,
        '$_benchDir/privacy_dark.png',
      );
      await tester.ensureVisible(privacySharingFinder);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(privacySharingFinder);
      await tester.pump(const Duration(milliseconds: 500));
      debugPrint('V4BENCH_PHASE=UI_DONE');

      await engine.removeModel();
      await Future<void>.delayed(const Duration(seconds: 3));
      debugPrint('V4BENCH_PHASE=MODEL_REMOVED');
      final afterRemoveRssBytes = ProcessInfo.currentRss;

      final payload = <String, Object?>{
        'deviceInfo': {
          'os': Platform.operatingSystem,
          'osVersion': Platform.operatingSystemVersion,
          'processors': Platform.numberOfProcessors,
          'corePluginPackage': 'quranlab_tajweedformer',
        },
        'model': {
          'downloadMs': downloadSw.elapsedMilliseconds,
          'downloadedBytes': stateAfterEnsure.downloadedBytes,
          'totalBytes': stateAfterEnsure.totalBytes,
          'storedBytes': stateAfterEnsure.storedBytes,
          'phaseAfterEnsure': stateAfterEnsure.phase.name,
          'diagnose': _sanitizeDiagnose(diagnose),
        },
        'memoryBytes': {
          'baselineRss': baselineRssBytes,
          'afterLoadRss': afterLoadRssBytes,
          'peakInferRss': peakRssBytes,
          'afterInferRss': afterInferRssBytes,
          'afterRemoveRss': afterRemoveRssBytes,
        },
        'uiChecks': {
          'tasmeeLightBytes': tasmeeLightPng.length,
          'tasmeeDarkBytes': tasmeeDarkPng.length,
          'privacyDarkBytes': privacyDarkPng.length,
          'privacySharingRowFound': true,
        },
        'clipCount': clipResults.length,
        'clips': clipResults,
      };

      outFile.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(payload));
      binding.reportData = <String, dynamic>{
        'bench': payload,
        'screenshots': <String, String>{
          'tasmee_light.png': base64Encode(tasmeeLightPng),
          'tasmee_dark.png': base64Encode(tasmeeDarkPng),
          'privacy_dark.png': base64Encode(privacyDarkPng),
        },
      };
    } finally {
      engine?.dispose();
      try {
        if (keyFile.existsSync()) {
          keyFile.deleteSync();
        }
      } catch (_) {}
    }
  });
}

Future<Uint8List> _capturePng(
  WidgetTester tester,
  GlobalKey boundaryKey,
  String path,
) async {
  await tester.pump();
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return byteData!.buffer.asUint8List();
  });
  expect(bytes, isNotNull);
  expect(bytes!.length, greaterThan(5000), reason: 'Screenshot too small: $path');
  File(path).writeAsBytesSync(bytes);
  return bytes;
}

Map<String, Object?> _evalToJson(TasmeeFeedbackResult res) {
  final tryAgainCount = res.wordStates.values
      .where((s) => s == WordMatchStatus.tryAgainGently)
      .length;
  return {
    'matchedCount': res.matchedCount,
    'totalWords': res.totalWords,
    'matchRatio': res.totalWords > 0
        ? double.parse((res.matchedCount / res.totalWords).toStringAsFixed(4))
        : 0.0,
    'hasGentleRetry': res.hasGentleRetry,
    'tryAgainCount': tryAgainCount,
    'cuesCount': res.cues.length,
    'cueKinds': res.cues.map((c) => c.kind.name).toList(),
    'cueDetails': [
      for (final c in res.cues)
        {
          'ayah': c.ayah,
          'wordIndex': c.wordIndex,
          'kind': c.kind.name,
        },
    ],
    'wordStates': {
      for (final e in res.wordStates.entries) e.key: e.value.name,
    },
  };
}

double _percentile(List<double> sorted, double p) {
  if (sorted.isEmpty) return 0.0;
  final idx = ((sorted.length - 1) * p).round().clamp(0, sorted.length - 1);
  return sorted[idx];
}

Map<String, Object?> _sanitizeDiagnose(Map<String, Object?> raw) {
  final out = <String, Object?>{};
  for (final entry in raw.entries) {
    final k = entry.key.toLowerCase();
    if (k.contains('key') || k.contains('token') || k.contains('secret')) {
      continue;
    }
    final v = entry.value;
    if (v is String && v.contains('qlk_')) {
      out[entry.key] = '[REDACTED]';
    } else if (v is Map) {
      out[entry.key] = _sanitizeDiagnose(Map<String, Object?>.from(v));
    } else {
      out[entry.key] = v;
    }
  }
  return out;
}
