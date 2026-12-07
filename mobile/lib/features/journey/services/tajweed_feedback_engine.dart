/// Dual-mode pedagogical Quran recitation evaluator on top of TajweedFormer
/// `tj3` phoneme streams and `quran-g2p` reference data.
///
/// Modes:
/// - [RecitationMode.baraemKg]: Child-tolerant word & sequence tracker for
///   ages 4–6 (`روضة البيت`). Tolerates developmental articulation shifts and
///   never grades madd lengths or tajweed heads.
/// - [RecitationMode.itqanTajweed]: Stricter letter/harakat comparison plus
///   gentle advisory cues for madd, ghunna, and qalqalah (`gem`/shadda stays
///   disabled per V4 calibration).
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tajweed_recitation_engine.dart';

enum RecitationMode { baraemKg, itqanTajweed }

enum WordMatchStatus { pending, current, matched, tryAgainGently }

enum TajweedHintKind { madd, ghunna, qalqalah }

@immutable
class TajweedHintRef {
  const TajweedHintRef({
    required this.kind,
    required this.labelAr,
    required this.labelEn,
    this.expectedCounts,
    this.allowedCounts = const [],
  });

  final TajweedHintKind kind;
  final String labelAr;
  final String labelEn;
  final int? expectedCounts;
  final List<int> allowedCounts;

  static TajweedHintRef? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final kindStr = raw['kind'];
    final kind = switch (kindStr) {
      'madd' => TajweedHintKind.madd,
      'ghunna' => TajweedHintKind.ghunna,
      'qalqalah' => TajweedHintKind.qalqalah,
      _ => null,
    };
    if (kind == null) return null;
    final allowedRaw = raw['allowedCounts'];
    return TajweedHintRef(
      kind: kind,
      labelAr: '${raw['labelAr'] ?? ''}',
      labelEn: '${raw['labelEn'] ?? ''}',
      expectedCounts: (raw['expectedCounts'] as num?)?.toInt(),
      allowedCounts: allowedRaw is List
          ? [for (final x in allowedRaw) (x as num).toInt()]
          : const [],
    );
  }
}

@immutable
class TasmeeWordRef {
  const TasmeeWordRef({
    required this.surah,
    required this.ayah,
    required this.wordIndex,
    required this.text,
    required this.expectedPhones,
    required this.tajweedHints,
  });

  final int surah;
  final int ayah;
  final int wordIndex;
  final String text;
  final List<String> expectedPhones;
  final List<TajweedHintRef> tajweedHints;

  String get key => '$ayah:$wordIndex';
}

@immutable
class TajweedCue {
  const TajweedCue({
    required this.ayah,
    required this.wordIndex,
    required this.wordText,
    required this.kind,
    required this.labelAr,
    required this.labelEn,
  });

  final int ayah;
  final int wordIndex;
  final String wordText;
  final TajweedHintKind kind;
  final String labelAr;
  final String labelEn;

  /// Always advisory only; never a religious ruling (`NPL-1.3`).
  bool get isAdvisoryOnly => true;
}

@immutable
class TasmeeFeedbackResult {
  const TasmeeFeedbackResult({
    required this.mode,
    required this.wordStates,
    required this.currentWordKey,
    required this.cues,
    required this.matchedCount,
    required this.totalWords,
    required this.hasGentleRetry,
  });

  final RecitationMode mode;
  final Map<String, WordMatchStatus> wordStates;
  final String? currentWordKey;
  final List<TajweedCue> cues;
  final int matchedCount;
  final int totalWords;
  final bool hasGentleRetry;

  bool get isAdvisoryOnly => true;
}

class TasmeeRefRepository {
  TasmeeRefRepository._(this._bySurah);

  static const String assetPath = 'assets/data/tasmee_juz_amma_ref.json';

  final Map<int, Map<int, List<TasmeeWordRef>>> _bySurah;

  bool supportsSurah(int surah) => _bySurah.containsKey(surah);

  List<TasmeeWordRef> wordsForRange(int surah, int fromAyah, int toAyah) {
    final surahMap = _bySurah[surah];
    if (surahMap == null) return const [];
    final out = <TasmeeWordRef>[];
    for (var a = fromAyah; a <= toAyah; a++) {
      final list = surahMap[a];
      if (list != null) out.addAll(list);
    }
    return out;
  }

  static TasmeeRefRepository fromJsonString(String raw) {
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final surahsRaw = decoded['surahs'] as Map<String, dynamic>? ?? const {};
    final parsed = <int, Map<int, List<TasmeeWordRef>>>{};

    for (final entry in surahsRaw.entries) {
      final surah = int.tryParse(entry.key);
      if (surah == null || entry.value is! List) continue;
      final ayahMap = <int, List<TasmeeWordRef>>{};
      for (final ayahObj in entry.value as List) {
        if (ayahObj is! Map) continue;
        final ayah = (ayahObj['ayah'] as num?)?.toInt();
        final wordsRaw = ayahObj['words'];
        if (ayah == null || wordsRaw is! List) continue;
        final wordList = <TasmeeWordRef>[];
        for (final wObj in wordsRaw) {
          if (wObj is! Map) continue;
          final wi = (wObj['wordIndex'] as num?)?.toInt();
          final text = wObj['text'] as String?;
          final phonesRaw = wObj['expectedPhones'];
          final hintsRaw = wObj['tajweedHints'];
          if (wi == null || text == null || phonesRaw is! List) continue;
          wordList.add(
            TasmeeWordRef(
              surah: surah,
              ayah: ayah,
              wordIndex: wi,
              text: text,
              expectedPhones: [for (final p in phonesRaw) '$p'],
              tajweedHints: hintsRaw is List
                  ? [for (final h in hintsRaw) ?TajweedHintRef.fromJson(h)]
                  : const [],
            ),
          );
        }
        ayahMap[ayah] = wordList;
      }
      parsed[surah] = ayahMap;
    }

    return TasmeeRefRepository._(parsed);
  }

  static Future<TasmeeRefRepository> loadFromBundle([
    AssetBundle? bundle,
  ]) async {
    final raw = await (bundle ?? rootBundle).loadString(assetPath);
    return fromJsonString(raw);
  }
}

class TasmeeFeedbackEvaluator {
  const TasmeeFeedbackEvaluator._();

  // Child speech commonly substitutes nearby places/manners of articulation
  // (e.g. ر↔ل، س↔ث↔ص، ذ↔ز↔ظ، ق↔ك). In Sprouts mode these carry reduced cost.
  static const List<Set<String>> _childArticulationGroups = [
    {'س', 'ث', 'ص'},
    {'ذ', 'ز', 'ظ'},
    {'ر', 'ل'},
    {'ق', 'ك'},
    {'ح', 'ه'},
    {'ع', 'ء'},
    {'ت', 'ط'},
    {'د', 'ض'},
    {'ن', 'ں'},
  ];

  static const Set<String> _shortVowels = {'a', 'i', 'u'};
  static const Set<String> _longVowels = {'aa', 'ii', 'uu'};

  static String _collapseLength(String p) => switch (p) {
        'aa' => 'a',
        'ii' => 'i',
        'uu' => 'u',
        _ => p,
      };

  static bool _isVowel(String p) =>
      _shortVowels.contains(p) || _longVowels.contains(p);

  static bool _sameChildGroup(String a, String b) {
    for (final g in _childArticulationGroups) {
      if (g.contains(a) && g.contains(b)) return true;
    }
    return false;
  }

  static double _phoneSubCost(String expected, String heard, RecitationMode m) {
    if (expected == heard) return 0.0;
    if (m == RecitationMode.baraemKg) {
      if (_collapseLength(expected) == _collapseLength(heard)) return 0.15;
      if (_sameChildGroup(expected, heard)) return 0.25;
      if (_isVowel(expected) && _isVowel(heard)) return 0.35;
      return 1.0;
    }
    // In Mastery mode, short-vs-long vowel jitter carries gentle cost (`0.45`,
    // while advisory madd timing cues still surface via `_collectItqanCues`),
    // vowel quality shift costs `0.85`, and true consonant substitution is
    // penalized strictly (`1.8`) so changing an Arabic letter is caught.
    if (_collapseLength(expected) == _collapseLength(heard)) return 0.45;
    if (_isVowel(expected) && _isVowel(heard)) return 0.85;
    if (!_isVowel(expected) && !_isVowel(heard)) return 1.8;
    return 1.0;
  }

  /// Normalized weighted edit distance in `0.0..1.0` (`0.0` = exact match).
  static double normalizedPhoneDistance(
    List<String> expected,
    List<String> heard,
    RecitationMode mode,
  ) {
    if (expected.isEmpty && heard.isEmpty) return 0.0;
    if (expected.isEmpty || heard.isEmpty) return 1.0;

    final n = expected.length;
    final m = heard.length;
    var prev = List<double>.generate(m + 1, (j) => j.toDouble());
    var curr = List<double>.filled(m + 1, 0.0);

    for (var i = 1; i <= n; i++) {
      curr[0] = i.toDouble();
      for (var j = 1; j <= m; j++) {
        final del = prev[j] + 1.0;
        final ins = curr[j - 1] + 1.0;
        final sub =
            prev[j - 1] + _phoneSubCost(expected[i - 1], heard[j - 1], mode);
        curr[j] = math.min(del, math.min(ins, sub));
      }
      final tmp = prev;
      prev = curr;
      curr = tmp;
    }
    return (prev[m] / math.max(n, m)).clamp(0.0, 1.0);
  }

  /// Splits flat decoded tokens into phone groups separated by word bar `|`.
  /// Ignores blank (`<blk>`) or `<foreign>` padding.
  static List<List<RecitationToken>> splitHeardWords(
    List<RecitationToken> tokens,
  ) {
    final words = <List<RecitationToken>>[];
    var cur = <RecitationToken>[];
    for (final t in tokens) {
      if (t.name == '|') {
        if (cur.isNotEmpty) words.add(cur);
        cur = <RecitationToken>[];
      } else if (t.name != '<blk>' && t.name != '<foreign>' && t.name.isNotEmpty) {
        cur.add(t);
      }
    }
    if (cur.isNotEmpty) words.add(cur);
    return words;
  }

  static TasmeeFeedbackResult evaluate({
    required RecitationMode mode,
    required List<TasmeeWordRef> expectedWords,
    required List<RecitationToken> decodedTokens,
    TajweedHeadScores heads = const TajweedHeadScores(),
    bool isFinal = false,
  }) {
    if (expectedWords.isEmpty) {
      return TasmeeFeedbackResult(
        mode: mode,
        wordStates: const {},
        currentWordKey: null,
        cues: const [],
        matchedCount: 0,
        totalWords: 0,
        hasGentleRetry: false,
      );
    }

    final hasWordBar = decodedTokens.any((t) => t.name == '|');
    if (!hasWordBar) {
      return _evaluateContinuous(
        mode: mode,
        expectedWords: expectedWords,
        decodedTokens: decodedTokens,
        heads: heads,
        isFinal: isFinal,
      );
    }

    final heardWordTokens = splitHeardWords(decodedTokens);
    final states = <String, WordMatchStatus>{
      for (final w in expectedWords) w.key: WordMatchStatus.pending,
    };
    final cues = <TajweedCue>[];

    final matchThreshold = mode == RecitationMode.baraemKg ? 0.45 : 0.22;
    final retryThreshold = mode == RecitationMode.baraemKg ? 0.62 : 0.35;

    var ei = 0;
    var hi = 0;
    while (ei < expectedWords.length && hi < heardWordTokens.length) {
      final exp = expectedWords[ei];
      final heardGroup = heardWordTokens[hi];
      final heardNames = [for (final t in heardGroup) t.name];
      final dist = normalizedPhoneDistance(exp.expectedPhones, heardNames, mode);

      if (dist <= matchThreshold) {
        states[exp.key] = WordMatchStatus.matched;
        if (mode == RecitationMode.itqanTajweed) {
          _collectItqanCues(exp, heardGroup, decodedTokens, heads, cues);
        }
        ei++;
        hi++;
        continue;
      }

      // Check lookahead: did the child skip one word and say the next cleanly?
      if (ei + 1 < expectedWords.length) {
        final nextDist = normalizedPhoneDistance(
          expectedWords[ei + 1].expectedPhones,
          heardNames,
          mode,
        );
        if (nextDist <= matchThreshold) {
          states[exp.key] = WordMatchStatus.tryAgainGently;
          states[expectedWords[ei + 1].key] = WordMatchStatus.matched;
          if (mode == RecitationMode.itqanTajweed) {
            _collectItqanCues(
              expectedWords[ei + 1],
              heardGroup,
              decodedTokens,
              heads,
              cues,
            );
          }
          ei += 2;
          hi++;
          continue;
        }
      }

      // Still speaking or mispronounced current word: only flag once another
      // heard word follows or the take has ended.
      final hasMoreHeard = hi + 1 < heardWordTokens.length || isFinal;
      if (hasMoreHeard) {
        final threshold = isFinal ? matchThreshold : retryThreshold;
        states[exp.key] = dist <= threshold
            ? WordMatchStatus.matched
            : WordMatchStatus.tryAgainGently;
        if (states[exp.key] == WordMatchStatus.matched &&
            mode == RecitationMode.itqanTajweed) {
          _collectItqanCues(exp, heardGroup, decodedTokens, heads, cues);
        }
        ei++;
        hi++;
      } else {
        states[exp.key] = WordMatchStatus.current;
        hi++;
      }
    }

    String? currentKey;
    for (final w in expectedWords) {
      if (states[w.key] == WordMatchStatus.current) {
        currentKey = w.key;
        break;
      }
    }
    if (currentKey == null && ei < expectedWords.length) {
      currentKey = expectedWords[ei].key;
      if (heardWordTokens.isNotEmpty &&
          states[currentKey] == WordMatchStatus.pending &&
          !isFinal) {
        states[currentKey] = WordMatchStatus.current;
      }
    }

    final matchedCount = states.values
        .where((s) => s == WordMatchStatus.matched)
        .length;
    final hasGentleRetry = states.values
        .any((s) => s == WordMatchStatus.tryAgainGently);

    return TasmeeFeedbackResult(
      mode: mode,
      wordStates: states,
      currentWordKey: currentKey,
      cues: cues,
      matchedCount: matchedCount,
      totalWords: expectedWords.length,
      hasGentleRetry: hasGentleRetry,
    );
  }

  static TasmeeFeedbackResult _evaluateContinuous({
    required RecitationMode mode,
    required List<TasmeeWordRef> expectedWords,
    required List<RecitationToken> decodedTokens,
    required TajweedHeadScores heads,
    required bool isFinal,
  }) {
    final cleanTokens = <RecitationToken>[
      for (final t in decodedTokens)
        if (t.name != '|' &&
            t.name != '<blk>' &&
            t.name != '<foreign>' &&
            t.name.isNotEmpty)
          t,
    ];
    final states = <String, WordMatchStatus>{
      for (final w in expectedWords) w.key: WordMatchStatus.pending,
    };
    final cues = <TajweedCue>[];

    if (cleanTokens.isEmpty) {
      final firstKey = expectedWords.first.key;
      if (isFinal) {
        for (final w in expectedWords) {
          states[w.key] = WordMatchStatus.tryAgainGently;
        }
      }
      return TasmeeFeedbackResult(
        mode: mode,
        wordStates: states,
        currentWordKey: firstKey,
        cues: cues,
        matchedCount: 0,
        totalWords: expectedWords.length,
        hasGentleRetry: isFinal,
      );
    }

    final expPhones = <String>[];
    final wordOfExp = <int>[];
    final wordEndIndices = <int>[];
    for (var w = 0; w < expectedWords.length; w++) {
      for (final p in expectedWords[w].expectedPhones) {
        expPhones.add(p);
        wordOfExp.add(w);
      }
      wordEndIndices.add(expPhones.length);
    }

    final n = expPhones.length;
    final m = cleanTokens.length;
    final dp = List<List<double>>.generate(
      n + 1,
      (_) => List<double>.filled(m + 1, 0.0),
    );
    final op = List<List<int>>.generate(
      n + 1,
      (_) => List<int>.filled(m + 1, 0),
    );
    for (var i = 1; i <= n; i++) {
      dp[i][0] = i.toDouble();
      op[i][0] = 1;
    }
    for (var j = 1; j <= m; j++) {
      dp[0][j] = j.toDouble();
      op[0][j] = 2;
    }

    for (var i = 1; i <= n; i++) {
      for (var j = 1; j <= m; j++) {
        final diag = dp[i - 1][j - 1] +
            _phoneSubCost(expPhones[i - 1], cleanTokens[j - 1].name, mode);
        final up = dp[i - 1][j] + 1.0;
        final left = dp[i][j - 1] + 1.0;
        if (diag <= up && diag <= left) {
          dp[i][j] = diag;
          op[i][j] = 0;
        } else if (up <= left) {
          dp[i][j] = up;
          op[i][j] = 1;
        } else {
          dp[i][j] = left;
          op[i][j] = 2;
        }
      }
    }

    // Select the best actual reached word boundary even when `isFinal == true`
    // so stopping mid-surah evaluates only the recited prefix (`0..lastReachedWord`)
    // and leaves unrecited verses neutral (`WordMatchStatus.pending`).
    // If >= 2 spoken phones remain unconsumed after `cand` (`m - jBest >= 2`),
    // the reader clearly continued speaking into subsequent word(s), so we
    // penalize truncating the alignment early while keeping unread words (`+1.0`
    // deletion cost per phone) untouched when `trailingSpoken <= 1`.
    var endI = wordEndIndices.first;
    var bestScore = double.infinity;
    for (final cand in wordEndIndices) {
      var minPrefixDp = dp[cand][0];
      var jBest = 0;
      for (var j = 1; j <= m; j++) {
        if (dp[cand][j] <= minPrefixDp) {
          minPrefixDp = dp[cand][j];
          jBest = j;
        }
      }
      final trailingSpoken = cand < n ? (m - jBest) : 0;
      final unconsumedPenalty =
          trailingSpoken >= 2 ? trailingSpoken * 1.6 : 0.0;
      final score = dp[cand][m] + unconsumedPenalty - (0.15 * cand);
      if (score <= bestScore + 1e-9) {
        bestScore = score;
        endI = cand;
      }
    }

    final wCount = expectedWords.length;
    final wordCost = List<double>.filled(wCount, 0.0);
    final alignedTokens = List<List<RecitationToken>>.generate(
      wCount,
      (_) => <RecitationToken>[],
    );

    var i = endI;
    var j = m;
    while (i > 0 || j > 0) {
      final step = op[i][j];
      if (step == 0 && i > 0 && j > 0) {
        final w = wordOfExp[i - 1];
        wordCost[w] +=
            _phoneSubCost(expPhones[i - 1], cleanTokens[j - 1].name, mode);
        alignedTokens[w].add(cleanTokens[j - 1]);
        i--;
        j--;
      } else if (step == 1 && i > 0) {
        final w = wordOfExp[i - 1];
        wordCost[w] += 1.0;
        i--;
      } else if (j > 0) {
        final w = i > 0 ? wordOfExp[i - 1] : 0;
        wordCost[w] += 1.0;
        alignedTokens[w].add(cleanTokens[j - 1]);
        j--;
      } else {
        break;
      }
    }

    final matchThreshold = mode == RecitationMode.baraemKg ? 0.45 : 0.22;
    final retryThreshold = mode == RecitationMode.baraemKg ? 0.62 : 0.35;
    final lastReachedWord = endI > 0 ? wordOfExp[endI - 1] : -1;

    for (var w = 0; w <= lastReachedWord; w++) {
      final exp = expectedWords[w];
      final heard = alignedTokens[w].reversed.toList(growable: false);
      final denom = math.max(exp.expectedPhones.length, heard.length);
      final dist = denom == 0 ? 1.0 : (wordCost[w] / denom).clamp(0.0, 1.0);
      if (dist <= matchThreshold) {
        states[exp.key] = WordMatchStatus.matched;
        if (mode == RecitationMode.itqanTajweed && heard.isNotEmpty) {
          _collectItqanCues(exp, heard, cleanTokens, heads, cues);
        }
      } else if (isFinal || (w < lastReachedWord && dist > retryThreshold)) {
        states[exp.key] = WordMatchStatus.tryAgainGently;
      } else {
        states[exp.key] = WordMatchStatus.current;
      }
    }

    String? currentKey;
    for (final w in expectedWords) {
      if (states[w.key] == WordMatchStatus.current) {
        currentKey = w.key;
        break;
      }
    }
    if (currentKey == null) {
      final nextIdx = lastReachedWord + 1;
      if (nextIdx < expectedWords.length) {
        currentKey = expectedWords[nextIdx].key;
        if (!isFinal &&
            states[currentKey] == WordMatchStatus.pending &&
            cleanTokens.isNotEmpty) {
          states[currentKey] = WordMatchStatus.current;
        }
      }
    }

    final matchedCount = states.values
        .where((s) => s == WordMatchStatus.matched)
        .length;
    final hasGentleRetry = states.values
        .any((s) => s == WordMatchStatus.tryAgainGently);

    return TasmeeFeedbackResult(
      mode: mode,
      wordStates: states,
      currentWordKey: currentKey,
      cues: cues,
      matchedCount: matchedCount,
      totalWords: expectedWords.length,
      hasGentleRetry: hasGentleRetry,
    );
  }

  static double? _windowMaxProb(
    TajweedHeadScores heads,
    int firstMs,
    int lastMs,
    double? Function(TimedAttributeFrame frame) selector, {
    int padBeforeMs = 40,
    int padAfterMs = 80,
  }) {
    if (heads.timelineFrames.isEmpty) return null;
    final lo = firstMs - padBeforeMs;
    final hi = lastMs + padAfterMs;
    double? best;
    for (final f in heads.timelineFrames) {
      if (f.atMs < lo || f.atMs > hi) continue;
      final p = selector(f);
      if (p != null && (best == null || p > best)) {
        best = p;
      }
    }
    return best;
  }

  static int _acousticDurationMs(List<RecitationToken> allTokens, int idx) {
    final t = allTokens[idx];
    if (idx + 1 < allTokens.length) {
      final span = allTokens[idx + 1].firstMs - t.firstMs;
      return math.max(t.durationMs, span).clamp(0, 1800);
    }
    return t.durationMs;
  }

  static double? _medianShortVowelMs(List<RecitationToken> tokens) {
    final clean = <RecitationToken>[
      for (final t in tokens)
        if (t.name != '|' && t.name != '<blk>' && t.name != '<foreign>') t,
    ];
    final shorts = <int>[];
    for (var i = 0; i < clean.length; i++) {
      if (_shortVowels.contains(clean[i].name)) {
        final d = _acousticDurationMs(clean, i);
        if (d > 0) shorts.add(d);
      }
    }
    if (shorts.isEmpty) return null;
    shorts.sort();
    return shorts[shorts.length ~/ 2].toDouble().clamp(20.0, 400.0);
  }

  static void _collectItqanCues(
    TasmeeWordRef word,
    List<RecitationToken> heardTokens,
    List<RecitationToken> allTokens,
    TajweedHeadScores heads,
    List<TajweedCue> out,
  ) {
    final cleanAll = <RecitationToken>[
      for (final t in allTokens)
        if (t.name != '|' && t.name != '<blk>' && t.name != '<foreign>') t,
    ];
    final wordFirstMs = heardTokens.first.firstMs;
    final wordLastMs = heardTokens.last.lastMs;
    final lastIdx = cleanAll.indexWhere((c) => identical(c, heardTokens.last));
    final hasNextToken = lastIdx >= 0 && lastIdx + 1 < cleanAll.length;
    final wordAcousticEndMs = hasNextToken
        ? math.max(wordLastMs, cleanAll[lastIdx + 1].firstMs)
        : wordLastMs;
    var longDur = 0;
    for (final t in heardTokens) {
      if (!_longVowels.contains(t.name)) continue;
      final idx = cleanAll.indexWhere((c) => identical(c, t));
      final dur = idx >= 0 ? _acousticDurationMs(cleanAll, idx) : t.durationMs;
      if (dur > longDur) longDur = dur;
    }
    final baselineShort = _medianShortVowelMs(cleanAll);
    final wordMaddRatio = (longDur > 0 && baselineShort != null)
        ? (longDur / (baselineShort * 2.0)).clamp(0.0, 2.0)
        : heads.maddTimingRatio;

    // When per-frame timeline data exists, restrict evaluation to this word's
    // acoustic span so subsequent plain chunks never corrupt prior words, while
    // allowing post-release qalqalah tail frames after a verse stop.
    final ghunnaScore = heads.timelineFrames.isEmpty
        ? heads.ghunnaConfidence
        : (_windowMaxProb(
                heads,
                wordFirstMs,
                wordAcousticEndMs,
                (f) => f.ghunnaProb,
                padBeforeMs: 60,
                padAfterMs: hasNextToken ? 80 : 180,
              ) ??
              1.0);
    final qalqalahScore = heads.timelineFrames.isEmpty
        ? heads.qalqalahConfidence
        : (_windowMaxProb(
                heads,
                wordFirstMs,
                hasNextToken ? wordAcousticEndMs : wordLastMs,
                (f) => f.qalqalahProb,
                padBeforeMs: 60,
                padAfterMs: hasNextToken ? 120 : 360,
              ) ??
              1.0);

    for (final h in word.tajweedHints) {
      var shouldRemind = false;
      switch (h.kind) {
        case TajweedHintKind.madd:
          final maddCut = (h.expectedCounts ?? 2) >= 4 ? 0.70 : 0.55;
          final shortNecessary =
              (h.expectedCounts ?? 0) >= 6 && longDur > 0 && longDur < 420;
          if (wordMaddRatio < maddCut || shortNecessary) {
            shouldRemind = true;
          }
        case TajweedHintKind.ghunna:
          if (ghunnaScore < 0.78) {
            shouldRemind = true;
          }
        case TajweedHintKind.qalqalah:
          if (qalqalahScore < 0.78) {
            shouldRemind = true;
          }
      }
      if (shouldRemind) {
        out.add(
          TajweedCue(
            ayah: word.ayah,
            wordIndex: word.wordIndex,
            wordText: word.text,
            kind: h.kind,
            labelAr: h.labelAr,
            labelEn: h.labelEn,
          ),
        );
      }
    }
  }
}

final tasmeeRefRepositoryProvider = FutureProvider<TasmeeRefRepository>(
  (ref) => TasmeeRefRepository.loadFromBundle(),
);
