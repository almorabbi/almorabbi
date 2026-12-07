import 'dart:convert';
import 'dart:io';

import 'package:almorabbi/features/journey/data/tasmee_store.dart';
import 'package:almorabbi/features/journey/services/tajweed_feedback_engine.dart';
import 'package:almorabbi/features/journey/services/tajweed_recitation_engine.dart';
import 'package:flutter_test/flutter_test.dart';

List<RecitationToken> _tokensFromWordStrings(
  List<List<String>> words, {
  int longDurationMs = 240,
}) {
  final out = <RecitationToken>[];
  var tMs = 0;
  for (var wi = 0; wi < words.length; wi++) {
    if (wi > 0) {
      out.add(RecitationToken(name: '|', firstMs: tMs, lastMs: tMs));
    }
    for (final p in words[wi]) {
      final dur = (p == 'aa' || p == 'ii' || p == 'uu') ? longDurationMs : 60;
      out.add(
        RecitationToken(
          name: p,
          firstMs: tMs,
          lastMs: tMs + dur,
          confidence: 0.99,
        ),
      );
      tMs += dur + 10;
    }
  }
  return out;
}

void main() {
  late TasmeeRefRepository repo;
  late Map<String, dynamic> quranJson;

  setUpAll(() {
    final refRaw =
        File('assets/data/tasmee_juz_amma_ref.json').readAsStringSync();
    repo = TasmeeRefRepository.fromJsonString(refRaw);
    quranJson =
        jsonDecode(File('assets/data/quran.json').readAsStringSync())
            as Map<String, dynamic>;
  });

  group('tasmee_juz_amma_ref.json parity & rules', () {
    test('aligns 1-to-1 with assets/data/quran.json across Al-Fatiha and full Juz Amma (37 surahs)', () {
      final expectedSurahs = [1, for (var s = 78; s <= 114; s++) s];
      var totalAyat = 0;
      var totalWords = 0;
      for (final surah in expectedSurahs) {
        expect(repo.supportsSurah(surah), isTrue);
        final ayat = quranJson['$surah'] as List<dynamic>;
        totalAyat += ayat.length;
        final refWords = repo.wordsForRange(surah, 1, ayat.length);
        final expectedWordList = [
          for (final a in ayat) ...ayahWords('${(a as Map)['text']}'),
        ];
        expect(refWords.length, expectedWordList.length);
        for (var i = 0; i < refWords.length; i++) {
          expect(refWords[i].text, expectedWordList[i]);
          expect(refWords[i].expectedPhones, isNotEmpty);
        }
        totalWords += refWords.length;
      }
      expect(expectedSurahs.length, 38);
      expect(totalAyat, 571);
      expect(totalWords, 2337);
      expect(repo.supportsSurah(2), isFalse);
    });

    test('distinguishes izhar from real ghunna and omits disabled shadda', () {
      final fatiha7 = repo.wordsForRange(1, 7, 7);
      // Word 2 in 1:7 is أنعمت (izhar = no active ghunna hint)
      expect(
        fatiha7[2].tajweedHints.where((h) => h.kind == TajweedHintKind.ghunna),
        isEmpty,
      );

      final nas4 = repo.wordsForRange(114, 4, 4);
      expect(
        nas4[0].tajweedHints.any((h) => h.kind == TajweedHintKind.ghunna),
        isTrue,
      );
      expect(
        nas4[3].tajweedHints.any((h) => h.kind == TajweedHintKind.ghunna),
        isTrue,
      );
    });
  });

  group('RecitationMode.baraemKg (Sprouts / KG Home)', () {
    test('matches clean Al-Fatiha 1:1 sequentially with zero Tajweed cues', () {
      final expected = repo.wordsForRange(1, 1, 1);
      final heard = _tokensFromWordStrings([
        for (final w in expected) w.expectedPhones,
      ]);

      final res = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.baraemKg,
        expectedWords: expected,
        decodedTokens: heard,
        heads: const TajweedHeadScores(
          ghunnaConfidence: 0.1,
          qalqalahConfidence: 0.1,
          maddTimingRatio: 0.2,
        ),
        isFinal: true,
      );

      expect(res.matchedCount, 4);
      expect(res.hasGentleRetry, isFalse);
      expect(res.cues, isEmpty);
      expect(res.isAdvisoryOnly, isTrue);
    });

    test('tolerates toddler developmental articulation shifts without false errors', () {
      final expected = repo.wordsForRange(1, 1, 1);
      // Toddler slips: بسم with ث instead of س, الرحمن with ل instead of ر and short vowel a
      final heard = _tokensFromWordStrings([
        ['ب', 'i', 'ث', 'م', 'i'],
        ['ل', 'aa', 'ه', 'i'],
        ['ل', 'a', 'ح', 'م', 'a', 'ن', 'i'],
        ['ل', 'a', 'ح', 'ii', 'م'],
      ]);

      final res = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.baraemKg,
        expectedWords: expected,
        decodedTokens: heard,
        isFinal: true,
      );

      expect(res.matchedCount, 4);
      expect(res.hasGentleRetry, isFalse);
    });

    test('detects skipped word gently and keeps following subsequent words', () {
      final expected = repo.wordsForRange(1, 1, 1);
      // Skipped ٱللَّهِ (1:1 word 1)
      final heard = _tokensFromWordStrings([
        expected[0].expectedPhones,
        expected[2].expectedPhones,
        expected[3].expectedPhones,
      ]);

      final res = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.baraemKg,
        expectedWords: expected,
        decodedTokens: heard,
        isFinal: true,
      );

      expect(res.wordStates['1:0'], WordMatchStatus.matched);
      expect(res.wordStates['1:1'], WordMatchStatus.tryAgainGently);
      expect(res.wordStates['1:2'], WordMatchStatus.matched);
      expect(res.wordStates['1:3'], WordMatchStatus.matched);
      expect(res.hasGentleRetry, isTrue);
    });
  });

  group('RecitationMode.itqanTajweed (Mastery)', () {
    test('flags consonant substitution that Sprouts tolerates', () {
      final expected = repo.wordsForRange(1, 1, 1);
      final heard = _tokensFromWordStrings([
        ['ب', 'i', 'ث', 'م', 'i'],
        expected[1].expectedPhones,
        expected[2].expectedPhones,
        expected[3].expectedPhones,
      ]);

      final res = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.itqanTajweed,
        expectedWords: expected,
        decodedTokens: heard,
        isFinal: true,
      );

      expect(res.wordStates['1:0'], WordMatchStatus.tryAgainGently);
      expect(res.hasGentleRetry, isTrue);
    });

    test('surfaces madd, ghunna, and qalqalah advisory cues when heads fall below cut', () {
      // Al-Ikhlas 112:1 (أَحَدٌ ends with qalqalah kubra) & An-Nas 114:4 (مِن ghunna)
      final ikhlas1 = repo.wordsForRange(112, 1, 1);
      final heardIkhlas = _tokensFromWordStrings([
        for (final w in ikhlas1) w.expectedPhones,
      ]);
      final qalqalahRes = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.itqanTajweed,
        expectedWords: ikhlas1,
        decodedTokens: heardIkhlas,
        heads: const TajweedHeadScores(
          qalqalahConfidence: 0.40,
          ghunnaConfidence: 0.95,
          maddTimingRatio: 0.95,
        ),
        isFinal: true,
      );
      expect(
        qalqalahRes.cues.any((c) => c.kind == TajweedHintKind.qalqalah),
        isTrue,
      );

      final nas4 = repo.wordsForRange(114, 4, 4);
      final heardNasShortMadd = _tokensFromWordStrings(
        [for (final w in nas4) w.expectedPhones],
        longDurationMs: 65,
      );
      final lowHeads = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.itqanTajweed,
        expectedWords: nas4,
        decodedTokens: heardNasShortMadd,
        heads: const TajweedHeadScores(
          ghunnaConfidence: 0.45,
          maddTimingRatio: 0.50,
          qalqalahConfidence: 0.95,
        ),
        isFinal: true,
      );
      expect(
        lowHeads.cues.any((c) => c.kind == TajweedHintKind.ghunna),
        isTrue,
      );
      expect(
        lowHeads.cues.any((c) => c.kind == TajweedHintKind.madd),
        isTrue,
      );
      expect(lowHeads.cues.every((c) => c.isAdvisoryOnly), isTrue);

      final heardNasStrong = _tokensFromWordStrings([
        for (final w in nas4) w.expectedPhones,
      ]);
      final strongHeads = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.itqanTajweed,
        expectedWords: nas4,
        decodedTokens: heardNasStrong,
        heads: const TajweedHeadScores(
          ghunnaConfidence: 0.96,
          maddTimingRatio: 1.05,
          qalqalahConfidence: 0.96,
        ),
        isFinal: true,
      );
      expect(strongHeads.cues, isEmpty);
    });

    test(
      'streaming timeline window prevents later plain chunk from corrupting earlier ghunna word',
      () {
        final nas4 = repo.wordsForRange(114, 4, 4);
        final tokens = _tokensFromWordStrings([
          for (final w in nas4) w.expectedPhones,
        ]);
        // Find exact span of word 0 (مِن) and word 3 (ٱلۡخَنَّاسِ) in cumulative tokens.
        final wordGroups = TasmeeFeedbackEvaluator.splitHeardWords(tokens);
        final w0Start = wordGroups[0].first.firstMs;
        final w0End = wordGroups[0].last.lastMs;
        final w3Start = wordGroups[3].first.firstMs;
        final w3End = wordGroups[3].last.lastMs;

        final frames = <TimedAttributeFrame>[
          for (var ms = w0Start; ms <= w0End; ms += 20)
            TimedAttributeFrame(atMs: ms, ghunnaProb: 0.92),
          for (var ms = w3Start; ms <= w3End; ms += 20)
            TimedAttributeFrame(atMs: ms, ghunnaProb: 0.05),
        ];

        final res = TasmeeFeedbackEvaluator.evaluate(
          mode: RecitationMode.itqanTajweed,
          expectedWords: nas4,
          decodedTokens: tokens,
          heads: TajweedHeadScores(
            // Latest chunk's scalar low ghunnaConfidence must NOT trigger false cue on word 0.
            ghunnaConfidence: 0.05,
            maddTimingRatio: 1.0,
            timelineFrames: frames,
          ),
          isFinal: false,
        );

        expect(
          res.cues.where((c) => c.wordIndex == 0 && c.kind == TajweedHintKind.ghunna),
          isEmpty,
        );
        expect(
          res.cues.where((c) => c.wordIndex == 3 && c.kind == TajweedHintKind.ghunna),
          hasLength(1),
        );
      },
    );
  });

  group('Continuous TajweedFormer V4 stream (without | word delimiter)', () {
    List<RecitationToken> continuousTokens(List<String> phones) {
      final out = <RecitationToken>[];
      var tMs = 0;
      for (final p in phones) {
        final isLong = p == 'aa' || p == 'ii' || p == 'uu';
        final dur = isLong ? 220 : 70;
        out.add(
          RecitationToken(
            name: p,
            firstMs: tMs,
            lastMs: tMs + 10, // CTC spike width matches live V4 output
            confidence: 0.99,
          ),
        );
        tMs += dur;
      }
      return out;
    }

    test('matches continuous Al-Fatiha 1:1 stream across both modes with zero retry', () {
      final fatiha1 = repo.wordsForRange(1, 1, 1);
      final flatPhones = [for (final w in fatiha1) ...w.expectedPhones];
      final heard = continuousTokens(flatPhones);

      for (final mode in RecitationMode.values) {
        final res = TasmeeFeedbackEvaluator.evaluate(
          mode: mode,
          expectedWords: fatiha1,
          decodedTokens: heard,
          heads: const TajweedHeadScores(
            ghunnaConfidence: 0.95,
            qalqalahConfidence: 0.95,
            maddTimingRatio: 1.0,
          ),
          isFinal: true,
        );
        expect(res.matchedCount, fatiha1.length);
        expect(res.hasGentleRetry, isFalse);
      }
    });

    test('tolerates initial dropped phone in baraemKg while catching swap/omission errors', () {
      final ikhlas1 = repo.wordsForRange(112, 1, 1);
      final flatPhones = [for (final w in ikhlas1) ...w.expectedPhones];
      // Simulate child clip starting slightly late (dropping initial ق of قُلۡ)
      final slightlyClipped = continuousTokens(flatPhones.sublist(1));

      final kgRes = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.baraemKg,
        expectedWords: ikhlas1,
        decodedTokens: slightlyClipped,
        isFinal: true,
      );
      expect(kgRes.matchedCount, ikhlas1.length);
      expect(kgRes.hasGentleRetry, isFalse);

      // True mid-passage omission: skipping رَبِّ inside 1:2 while reciting ٱلۡعَٰلَمِينَ
      final fatiha2 = repo.wordsForRange(1, 2, 2);
      final skippedMiddleWord = [
        ...fatiha2[0].expectedPhones,
        ...fatiha2[1].expectedPhones,
        ...fatiha2[3].expectedPhones,
      ];
      final omitRes = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.baraemKg,
        expectedWords: fatiha2,
        decodedTokens: continuousTokens(skippedMiddleWord),
        isFinal: true,
      );
      expect(omitRes.wordStates['2:0'], WordMatchStatus.matched);
      expect(omitRes.wordStates['2:1'], WordMatchStatus.matched);
      expect(omitRes.wordStates['2:2'], WordMatchStatus.tryAgainGently);
      expect(omitRes.wordStates['2:3'], WordMatchStatus.matched);
      expect(omitRes.matchedCount, 3);
      expect(omitRes.hasGentleRetry, isTrue);

      // Stopping mid-surah (e.g. reciting Al-Fatiha 1:1..1:4 out of 1:1..1:7, isFinal=true)
      // must keep Ayat 1..4 matched and Ayat 5..7 pending with zero false errors.
      final fatihaAll = repo.wordsForRange(1, 1, 7);
      final fatiha1To4 = repo.wordsForRange(1, 1, 4);
      final midSurahPhones = [
        for (final w in fatiha1To4) ...w.expectedPhones,
      ];
      for (final mode in RecitationMode.values) {
        final midStopRes = TasmeeFeedbackEvaluator.evaluate(
          mode: mode,
          expectedWords: fatihaAll,
          decodedTokens: continuousTokens(midSurahPhones),
          isFinal: true,
        );
        expect(midStopRes.matchedCount, fatiha1To4.length);
        expect(midStopRes.hasGentleRetry, isFalse);
        for (final w in fatiha1To4) {
          expect(midStopRes.wordStates[w.key], WordMatchStatus.matched);
        }
        for (final w in repo.wordsForRange(1, 5, 7)) {
          expect(midStopRes.wordStates[w.key], WordMatchStatus.pending);
        }
      }

      // Mastery mode (itqanTajweed) tolerates minor vowel-length jitter (0.22)
      // while surfacing advisory madd cue rather than failing the whole word.
      final fatiha4 = repo.wordsForRange(1, 4, 4); // مَٰلِكِ يَوۡمِ ٱلدِّينِ
      final jitteredMadd = [
        ['م', 'a', 'ل', 'i', 'ك', 'i'], // 'a' instead of 'aa'
        fatiha4[1].expectedPhones,
        fatiha4[2].expectedPhones,
      ];
      final jitterRes = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.itqanTajweed,
        expectedWords: fatiha4,
        decodedTokens: continuousTokens([for (final g in jitteredMadd) ...g]),
        heads: const TajweedHeadScores(maddTimingRatio: 0.45),
        isFinal: true,
      );
      expect(jitterRes.wordStates['4:0'], WordMatchStatus.matched);
      expect(jitterRes.hasGentleRetry, isFalse);
      expect(
        jitterRes.cues.any((c) => c.kind == TajweedHintKind.madd),
        isTrue,
      );

      // Word swap: 113:1 ending replaced by 114:1 ending (ل ف ل ق -> ن ا س)
      final falaq1 = repo.wordsForRange(113, 1, 1);
      final nas1 = repo.wordsForRange(114, 1, 1);
      final swappedRes = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.baraemKg,
        expectedWords: falaq1,
        decodedTokens: continuousTokens([
          for (final w in nas1) ...w.expectedPhones,
        ]),
        isFinal: true,
      );
      expect(swappedRes.hasGentleRetry, isTrue);
    });

    test('supports partial streaming (isFinal=false) without premature failure on remaining words', () {
      final ikhlas1 = repo.wordsForRange(112, 1, 1);
      final firstTwoWords = [
        ...ikhlas1[0].expectedPhones,
        ...ikhlas1[1].expectedPhones,
      ];
      final partialRes = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.baraemKg,
        expectedWords: ikhlas1,
        decodedTokens: continuousTokens(firstTwoWords),
        isFinal: false,
      );
      expect(partialRes.matchedCount, 2);
      expect(partialRes.wordStates['1:2'], WordMatchStatus.current);
      expect(partialRes.wordStates['1:3'], WordMatchStatus.pending);
      expect(partialRes.hasGentleRetry, isFalse);
    });

    test('captures verse-stop qalqalah release tail without false-flagging', () {
      final ikhlas1 = repo.wordsForRange(112, 1, 1);
      final tokens = continuousTokens([
        for (final w in ikhlas1) ...w.expectedPhones,
      ]);
      // Place qalqalah bounce 220 ms after the final CTC token's lastMs.
      final lastEnd = tokens.last.lastMs;
      final frames = <TimedAttributeFrame>[
        for (var ms = 0; ms <= lastEnd + 160; ms += 20)
          TimedAttributeFrame(atMs: ms, qalqalahProb: 0.05),
        TimedAttributeFrame(atMs: lastEnd + 220, qalqalahProb: 0.96),
      ];

      final res = TasmeeFeedbackEvaluator.evaluate(
        mode: RecitationMode.itqanTajweed,
        expectedWords: ikhlas1,
        decodedTokens: tokens,
        heads: TajweedHeadScores(
          qalqalahConfidence: 0.96,
          maddTimingRatio: 1.0,
          timelineFrames: frames,
        ),
        isFinal: true,
      );

      expect(res.matchedCount, ikhlas1.length);
      expect(
        res.cues.where((c) => c.kind == TajweedHintKind.qalqalah),
        isEmpty,
      );
    });
  });
}
