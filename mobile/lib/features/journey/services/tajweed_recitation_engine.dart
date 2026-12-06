/// Bridge to Quran Lab's offline TajweedFormer V4 SDK (`quranlab_tajweedformer`).
///
/// Key handling:
/// - Read-only compile-time `--dart-define=QURANLAB_KEY=qlk_v1_...`; never hardcoded.
/// - Client initialization & model download happen strictly on-demand when the
///   user opens Smart Tasmee — never during app launch, and 0 MB of weights are
///   bundled in the `.aab` / `.apk`.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quranlab_tajweedformer/quranlab_tajweedformer.dart';

/// Supplied at build/run time via `--dart-define=QURANLAB_KEY=...`.
const String kQuranLabKey = String.fromEnvironment('QURANLAB_KEY');

enum RecitationEnginePhase {
  unconfigured,
  notDownloaded,
  downloading,
  ready,
  listening,
  needsConnection,
  error,
}

@immutable
class RecitationEngineState {
  const RecitationEngineState({
    required this.phase,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.storedBytes = 0,
    this.errorCode,
    this.errorMessage,
  });

  final RecitationEnginePhase phase;
  final int downloadedBytes;
  final int totalBytes;
  final int storedBytes;
  final String? errorCode;
  final String? errorMessage;

  int get downloadPercent {
    if (totalBytes <= 0) return 0;
    return ((downloadedBytes * 100) / totalBytes).round().clamp(0, 100);
  }

  RecitationEngineState copyWith({
    RecitationEnginePhase? phase,
    int? downloadedBytes,
    int? totalBytes,
    int? storedBytes,
    String? errorCode,
    String? errorMessage,
    bool clearError = false,
  }) =>
      RecitationEngineState(
        phase: phase ?? this.phase,
        downloadedBytes: downloadedBytes ?? this.downloadedBytes,
        totalBytes: totalBytes ?? this.totalBytes,
        storedBytes: storedBytes ?? this.storedBytes,
        errorCode: clearError ? null : (errorCode ?? this.errorCode),
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      );
}

@immutable
class RecitationToken {
  const RecitationToken({
    required this.name,
    required this.firstMs,
    required this.lastMs,
    this.confidence,
  });

  final String name;
  final int firstMs;
  final int lastMs;
  final double? confidence;

  int get durationMs => math.max(0, lastMs - firstMs);
}

@immutable
class TimedAttributeFrame {
  const TimedAttributeFrame({
    required this.atMs,
    this.ghunnaProb,
    this.qalqalahProb,
  });

  final int atMs;
  final double? ghunnaProb;
  final double? qalqalahProb;
}

/// Summary of the validated / experimental Tajweed attribute heads in a chunk.
/// Gemination (`gem` / shadda) is intentionally excluded per Quran Lab V4
/// calibration (`status: off`, 2.1–2.8% false-flag rate on unseen speakers).
@immutable
class TajweedHeadScores {
  const TajweedHeadScores({
    this.ghunnaConfidence = 1.0,
    this.qalqalahConfidence = 1.0,
    this.maddTimingRatio = 1.0,
    this.timelineFrames = const [],
  });

  /// Probability that active ghunna classes appeared in this chunk (0..1).
  final double ghunnaConfidence;

  /// Probability that qalqalah classes appeared in this chunk (0..1; experimental).
  final double qalqalahConfidence;

  /// Relative held duration vs cumulative speech baseline (1.0 = expected hold).
  final double maddTimingRatio;

  /// Cumulative per-frame attribute scores indexed by `atMs` across the take.
  final List<TimedAttributeFrame> timelineFrames;
}

@immutable
class RecitationChunk {
  const RecitationChunk({
    required this.tokens,
    required this.isFinal,
    required this.speechDetected,
    this.heads = const TajweedHeadScores(),
  });

  final List<RecitationToken> tokens;
  final bool isFinal;
  final bool speechDetected;
  final TajweedHeadScores heads;
}

enum RecitationStopReason {
  userStopped,
  silence,
  background,
  interrupted,
  sourceEnd,
  error,
}

abstract class RecitationSessionHandle {
  Stream<RecitationChunk> get chunks;
  Stream<RecitationStopReason> get ended;
  Future<void> finish();
  Future<void> cancel();
}

abstract class RecitationEngine {
  ValueListenable<RecitationEngineState> get state;
  bool get isConfigured;

  /// Checks whether encrypted model weights already live in app storage.
  Future<void> checkAvailability();

  /// Downloads encrypted model weights on demand (56.5 MB download / 73.8 MB on disk).
  Future<void> ensureModel();

  /// Starts live microphone recognition on the device.
  Future<RecitationSessionHandle> startListening({int endOnSilenceMs = 1800});

  /// Feeds pre-loaded 16 kHz mono float samples in `-1..1` for verification.
  Future<RecitationSessionHandle> startFromSamples(
    Float32List samples, {
    int sampleRate = 16000,
  });

  /// Deletes locally cached model files (does not remove consent settings).
  Future<void> removeModel();

  /// Opens Quran Lab's built-in consent management sheet when available.
  Future<void> openSharingSettings();

  /// Returns SDK self-diagnostics JSON (no user audio, text, or identifiers).
  Future<Map<String, Object?>> diagnose();

  void dispose();
}

class QuranLabTajweedEngine implements RecitationEngine {
  QuranLabTajweedEngine({String? apiKey}) : _apiKey = apiKey ?? kQuranLabKey {
    _state = ValueNotifier<RecitationEngineState>(
      RecitationEngineState(
        phase: _apiKey.trim().isEmpty
            ? RecitationEnginePhase.unconfigured
            : RecitationEnginePhase.notDownloaded,
      ),
    );
  }

  final String _apiKey;
  late final ValueNotifier<RecitationEngineState> _state;
  TajweedClient? _client;
  TajweedModel? _model;

  @override
  ValueListenable<RecitationEngineState> get state => _state;

  @override
  bool get isConfigured => _apiKey.trim().isNotEmpty;

  Future<TajweedClient> _getClient() async {
    if (!isConfigured) {
      throw const TajweedError(
        TajweedErrorCode.invalidKey,
        'Quran Lab key is not configured for this build.',
      );
    }
    return _client ??= await TajweedClient.create(_apiKey.trim());
  }

  void _applyError(Object err) {
    if (err is TajweedError) {
      debugPrint('TajweedEngine error [${err.code}]');
      final isNet = err.code == TajweedErrorCode.needsConnection;
      _state.value = RecitationEngineState(
        phase: isNet
            ? RecitationEnginePhase.needsConnection
            : RecitationEnginePhase.error,
        downloadedBytes: _state.value.downloadedBytes,
        totalBytes: _state.value.totalBytes,
        storedBytes: _state.value.storedBytes,
        errorCode: err.code,
      );
    } else {
      debugPrint('TajweedEngine unexpected error: ${err.runtimeType}');
      _state.value = RecitationEngineState(
        phase: RecitationEnginePhase.error,
        downloadedBytes: _state.value.downloadedBytes,
        totalBytes: _state.value.totalBytes,
        storedBytes: _state.value.storedBytes,
        errorCode: 'unknown',
      );
    }
  }

  @override
  Future<void> checkAvailability() async {
    if (!isConfigured) {
      _state.value = const RecitationEngineState(
        phase: RecitationEnginePhase.unconfigured,
      );
      return;
    }
    try {
      final client = await _getClient();
      final storage = await client.storage();
      final totalBytes = storage.models.fold<int>(0, (s, m) => s + m.bytes);
      if (totalBytes > 0) {
        _state.value = _state.value.copyWith(
          phase: RecitationEnginePhase.ready,
          storedBytes: totalBytes,
          clearError: true,
        );
      } else {
        _state.value = _state.value.copyWith(
          phase: RecitationEnginePhase.notDownloaded,
          storedBytes: 0,
          clearError: true,
        );
      }
    } catch (e) {
      _applyError(e);
    }
  }

  @override
  Future<void> ensureModel() async {
    if (!isConfigured) return;
    try {
      final client = await _getClient();
      _state.value = _state.value.copyWith(
        phase: RecitationEnginePhase.downloading,
        downloadedBytes: 0,
        totalBytes: 0,
        clearError: true,
      );
      _model = await client.model(
        onProgress: (done, total) {
          _state.value = _state.value.copyWith(
            phase: RecitationEnginePhase.downloading,
            downloadedBytes: done,
            totalBytes: total,
          );
        },
      );
      final storage = await client.storage();
      final bytes = storage.models.fold<int>(0, (s, m) => s + m.bytes);
      _state.value = _state.value.copyWith(
        phase: RecitationEnginePhase.ready,
        storedBytes: bytes,
        clearError: true,
      );
    } catch (e) {
      _applyError(e);
      rethrow;
    }
  }

  Future<TajweedModel> _requireModel() async {
    if (_model != null) return _model!;
    await ensureModel();
    return _model!;
  }

  /// Requested network heads (explicitly excludes `gem`/shadda per V4 calibration).
  static const List<String> requestedHeads = <String>[
    'log_probs',
    'inter1_log_probs',
    'timing_log_probs',
    'attr_ghunna',
    'attr_qalqalah',
    'conf',
  ];

  @override
  Future<RecitationSessionHandle> startListening({
    int endOnSilenceMs = 1800,
  }) async {
    try {
      final model = await _requireModel();
      final session = await model.listen(
        options: TajweedSessionOptions(
          endOnSilenceMs: endOnSilenceMs,
          heads: requestedHeads,
        ),
      );
      _state.value = _state.value.copyWith(
        phase: RecitationEnginePhase.listening,
        clearError: true,
      );
      return _QuranLabSessionHandle(
        session,
        onClosed: () {
          if (_state.value.phase == RecitationEnginePhase.listening) {
            _state.value = _state.value.copyWith(
              phase: RecitationEnginePhase.ready,
            );
          }
        },
      );
    } catch (e) {
      _applyError(e);
      rethrow;
    }
  }

  @override
  Future<RecitationSessionHandle> startFromSamples(
    Float32List samples, {
    int sampleRate = 16000,
  }) async {
    try {
      final model = await _requireModel();
      final session = await model.listenFromSamples(
        samples,
        sampleRate,
        options: const TajweedSessionOptions(
          heads: requestedHeads,
          pace: TajweedPace.fast,
        ),
      );
      _state.value = _state.value.copyWith(
        phase: RecitationEnginePhase.listening,
        clearError: true,
      );
      return _QuranLabSessionHandle(
        session,
        onClosed: () {
          if (_state.value.phase == RecitationEnginePhase.listening) {
            _state.value = _state.value.copyWith(
              phase: RecitationEnginePhase.ready,
            );
          }
        },
      );
    } catch (e) {
      _applyError(e);
      rethrow;
    }
  }

  @override
  Future<void> removeModel() async {
    if (!isConfigured) return;
    try {
      final client = await _getClient();
      await client.removeModels();
      _model = null;
      _state.value = const RecitationEngineState(
        phase: RecitationEnginePhase.notDownloaded,
      );
    } catch (e) {
      _applyError(e);
    }
  }

  @override
  Future<void> openSharingSettings() async {
    if (!isConfigured) return;
    try {
      final client = await _getClient();
      await client.sharing.openSettings();
    } catch (e) {
      final tag = e is TajweedError ? e.code : e.runtimeType.toString();
      debugPrint('[TajweedRecitationEngine] openSharingSettings failed: $tag');
    }
  }

  @override
  Future<Map<String, Object?>> diagnose() async {
    if (!isConfigured) {
      return {'configured': false, 'phase': _state.value.phase.name};
    }
    try {
      final client = await _getClient();
      final d = await client.diagnose();
      return Map<String, Object?>.from(jsonDecode(d.json) as Map);
    } catch (e) {
      final code = e is TajweedError ? e.code : e.runtimeType.toString();
      return {
        'configured': true,
        'phase': _state.value.phase.name,
        'error': code,
      };
    }
  }

  @override
  void dispose() {
    _model = null;
    final c = _client;
    _client = null;
    if (c != null) {
      unawaited(c.close().catchError((Object _) {}));
    }
    _state.dispose();
  }
}

class _QuranLabSessionHandle implements RecitationSessionHandle {
  _QuranLabSessionHandle(this._session, {required this.onClosed}) {
    _chunkController = StreamController<RecitationChunk>.broadcast();
    _endController = StreamController<RecitationStopReason>.broadcast();

    _chunksSub = _session.chunks.listen(
      (c) => _chunkController.add(_mapChunk(c)),
      onError: _chunkController.addError,
      onDone: () {
        onClosed();
        unawaited(_chunkController.close());
      },
    );

    _eventsSub = _session.events.listen(
      (e) {
        if (e is TajweedEnded) {
          final reason = switch (e.reason) {
            TajweedEndReason.silence => RecitationStopReason.silence,
            TajweedEndReason.background => RecitationStopReason.background,
            TajweedEndReason.interrupted => RecitationStopReason.interrupted,
            TajweedEndReason.sourceEnd => RecitationStopReason.sourceEnd,
            TajweedEndReason.hidden ||
            TajweedEndReason.limit ||
            TajweedEndReason.error =>
              RecitationStopReason.error,
          };
          if (!_endController.isClosed) {
            _endController.add(reason);
          }
        }
      },
      onDone: () {
        if (!_endController.isClosed) {
          unawaited(_endController.close());
        }
      },
    );
  }

  final TajweedSession _session;
  final VoidCallback onClosed;
  late final StreamController<RecitationChunk> _chunkController;
  late final StreamController<RecitationStopReason> _endController;
  StreamSubscription<TajweedChunk>? _chunksSub;
  StreamSubscription<TajweedEvent>? _eventsSub;
  final Map<int, TimedAttributeFrame> _framesByMs = {};

  RecitationChunk _mapChunk(TajweedChunk c) {
    final tokens = [
      for (final t in c.decoded.tokens)
        RecitationToken(
          name: t.name,
          firstMs: t.firstMs,
          lastMs: t.lastMs,
          confidence: t.confidence,
        ),
    ];
    return RecitationChunk(
      tokens: tokens,
      isFinal: c.decoded.isFinal,
      speechDetected: c.speech,
      heads: _extractHeadScores(c, tokens),
    );
  }

  TajweedHeadScores _extractHeadScores(
    TajweedChunk chunk,
    List<RecitationToken> tokens,
  ) {
    // Discard any replaced frames if a backend switch re-emitted earlier chunks.
    _framesByMs.removeWhere((ms, _) => ms >= chunk.startMs);

    final ghunnaHead = chunk.heads['attr_ghunna'];
    final qalqalahHead = chunk.heads['attr_qalqalah'];
    final ghunnaFrames = ghunnaHead?.frames ?? 0;
    final qalqalahFrames = qalqalahHead?.frames ?? 0;
    final frameCount = math.max(ghunnaFrames, qalqalahFrames);
    final frameMs = ghunnaHead?.frameMs ?? qalqalahHead?.frameMs ?? 20;

    for (var f = 0; f < frameCount; f++) {
      final atMs = chunk.startMs + f * frameMs;
      _framesByMs[atMs] = TimedAttributeFrame(
        atMs: atMs,
        ghunnaProb: f < ghunnaFrames ? _frameActiveProb(ghunnaHead!, f) : null,
        qalqalahProb:
            f < qalqalahFrames ? _frameActiveProb(qalqalahHead!, f) : null,
      );
    }

    final sortedKeys = _framesByMs.keys.toList()..sort();
    final timeline = List<TimedAttributeFrame>.unmodifiable([
      for (final k in sortedKeys) _framesByMs[k]!,
    ]);
    double? maxTimeline(double? Function(TimedAttributeFrame f) pick) {
      double? best;
      for (final frame in timeline) {
        final v = pick(frame);
        if (v != null && (best == null || v > best)) {
          best = v;
        }
      }
      return best;
    }

    final ghunna = maxTimeline((f) => f.ghunnaProb) ?? _maxNonZeroProb(ghunnaHead);
    final qalqalah =
        maxTimeline((f) => f.qalqalahProb) ?? _maxNonZeroProb(qalqalahHead);
    final ratio = _estimateLongVowelRatio(tokens);
    return TajweedHeadScores(
      ghunnaConfidence: ghunna ?? 1.0,
      qalqalahConfidence: qalqalah ?? 1.0,
      maddTimingRatio: ratio,
      timelineFrames: timeline,
    );
  }

  static double _frameActiveProb(TajweedHead head, int frame) {
    if (head.classes < 2) return 1.0;
    var activeSum = 0.0;
    for (var c = 1; c < head.classes; c++) {
      activeSum += head.at(frame, c);
    }
    return activeSum.clamp(0.0, 1.0);
  }

  static double? _maxNonZeroProb(TajweedHead? head) {
    if (head == null || head.frames == 0 || head.classes < 2) return null;
    var best = 0.0;
    for (var f = 0; f < head.frames; f++) {
      final p = _frameActiveProb(head, f);
      if (p > best) best = p;
    }
    return best;
  }

  static double _estimateLongVowelRatio(List<RecitationToken> tokens) {
    final clean = <RecitationToken>[
      for (final t in tokens)
        if (t.name != '|' && t.name != '<blk>' && t.name != '<foreign>') t,
    ];
    final shorts = <int>[];
    final longs = <int>[];
    for (var i = 0; i < clean.length; i++) {
      final t = clean[i];
      final d = i + 1 < clean.length
          ? math.max(t.durationMs, clean[i + 1].firstMs - t.firstMs).clamp(0, 1800)
          : t.durationMs;
      if (d <= 0) continue;
      if (t.name == 'a' || t.name == 'i' || t.name == 'u') {
        shorts.add(d);
      } else if (t.name == 'aa' || t.name == 'ii' || t.name == 'uu') {
        longs.add(d);
      }
    }
    if (shorts.isEmpty || longs.isEmpty) return 1.0;
    shorts.sort();
    final medianShort = shorts[shorts.length ~/ 2].toDouble().clamp(20.0, 400.0);
    final avgLong = longs.reduce((a, b) => a + b) / longs.length;
    // A 2-count natural madd should roughly exceed ~1.7x median short vowel.
    return (avgLong / (medianShort * 2.0)).clamp(0.0, 2.0);
  }

  @override
  Stream<RecitationChunk> get chunks => _chunkController.stream;

  @override
  Stream<RecitationStopReason> get ended => _endController.stream;

  @override
  Future<void> finish() async {
    try {
      await _session.finish();
    } finally {
      await _chunksSub?.cancel();
      await _eventsSub?.cancel();
      onClosed();
    }
  }

  @override
  Future<void> cancel() async {
    try {
      await _session.cancel();
    } finally {
      await _chunksSub?.cancel();
      await _eventsSub?.cancel();
      onClosed();
    }
  }
}

final recitationEngineProvider = Provider<RecitationEngine>((ref) {
  final engine = QuranLabTajweedEngine();
  ref.onDispose(engine.dispose);
  return engine;
});
