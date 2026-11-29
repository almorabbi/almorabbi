// «روضة البيت»: the §13 payloads through the models.
//
// What these pin: the shapes in MOBILE_API.md §13 parse into what the screens
// read; a strand a later server adds, an unknown field and a missing optional
// one never crash a parent's phone; a story's scripture and challenge reach
// the screen byte for byte; a Qur'an segment is a reference with no text to
// render; and a state the client does not know reads as "not rated yet",
// never as a guess.

import 'package:flutter_test/flutter_test.dart';

import 'package:almorabbi/features/kg_home/data/kg_home_models.dart';

import 'kg_home_support.dart';

void main() {
  group('the overview (§13.1)', () {
    test('a child in the programme: level, where they are, the weeks', () {
      final o = KgOverview.fromJson(kgOverviewJson());
      expect(o.program.title, 'روضة البيت');
      expect(o.program.disclaimer, kKgDisclaimer);
      expect(o.program.howTo, hasLength(2));
      expect(o.program.levels.map((l) => l.level), [1, 2]);
      expect(o.program.levelOf(2)?.dailyMinutes, 34);
      expect(o.program.levelOf(1)?.age, '٤–٥ سنوات');
      expect(o.childName, kChildName);
      expect(o.recommended, isTrue);
      expect(o.suggestedLevel, 1);
      expect(o.enrolled, isTrue);
      expect(o.enrolledLevel, 1);
      expect(o.current?.weekId, kKgWeekId);
      expect(o.current?.day, 2);
      expect(o.weeks, hasLength(5));

      final done = o.weekById('kg1-w03')!;
      expect(done.daysDone, [1, 2, 3, 4, 5]);
      expect(done.complete, isTrue);
      expect(done.assessed, isTrue);

      final now = o.weekById(kKgWeekId)!;
      expect(now.daysDone, [1]);
      expect(now.complete, isFalse);
      expect(now.unit, 1);

      expect(o.weekById('kg1-w06')!.isReview, isTrue);
      expect(o.weekById('kg2-w01')!.available, isFalse);
    });

    test('before a level is chosen: enrolment and current are null', () {
      final o = KgOverview.fromJson(kgOverviewJson(level: null, suggested: null));
      expect(o.enrolled, isFalse);
      expect(o.enrolledLevel, isNull);
      expect(o.current, isNull);
      expect(o.suggestedLevel, isNull); // no birth month: the parent picks
    });

    test('a bare or malformed answer degrades to "nothing to show"', () {
      final o = KgOverview.fromJson({
        'program': 'not a map',
        'weeks': [
          {'level': 1}, // no id: dropped
          'junk',
          {'id': 'kg1-w01'}, // nothing else: defaults
        ],
        'current': {'week_id': 'kg1-w01'}, // no day: not a place to open
        'unknown_field': [1, 2, 3],
      });
      expect(o.program.title, isNull);
      expect(o.program.disclaimer, isNull);
      expect(o.program.levels, isEmpty);
      expect(o.recommended, isTrue); // absent is not "not for this child"
      expect(o.current, isNull);
      expect(o.weeks, hasLength(1));
      // A week is only opened on an explicit `available: true`.
      expect(o.weeks.single.available, isFalse);
      expect(o.weeks.single.daysDone, isEmpty);
    });
  });

  group('a week (§13.4)', () {
    late KgWeekView view;
    setUp(() {
      view = KgWeekView.fromJson(
        kgWeekJson(done: const [1, 2], marks: {'kg1-w04-a1': 'mastered'}),
        weekId: kKgWeekId,
      );
    });

    test('the week, the progress and where the sheets are', () {
      expect(view.week.id, kKgWeekId);
      expect(view.week.level, 1);
      expect(view.week.week, 4);
      expect(view.week.isReview, isFalse);
      expect(view.week.parentNote, isNotNull);
      expect(view.week.prep, ['بطاقة حرف الباء', 'أزرار ملونة']);
      expect(view.week.days.map((d) => d.day), [1, 2, 3, 4, 5]);
      expect(view.week.assessment.map((a) => a.id), [
        'kg1-w04-a1',
        'kg1-w04-a2',
        'kg1-w04-a3',
      ]);
      expect(view.week.assessment.first.strand, KgStrand.quran);
      expect(view.week.assessment.first.outcome, 'Q1');
      expect(view.daysDone, [1, 2]);
      expect(view.complete, isFalse);
      expect(view.marks, {'kg1-w04-a1': KgMark.mastered});
      expect(view.worksheetsUrl, '/print/kg/kg1-w04');
    });

    test('a Quran segment is a reference — and carries no text', () {
      final quran = view.week.dayOf(1)!.segments.first;
      expect(quran.strand, KgStrand.quran);
      expect(quran.mode, 'listen_repeat');
      expect(quran.minutes, 5);
      expect(quran.reference?.surah, 1);
      expect(quran.reference?.name, 'الفاتحة');
      expect(quran.reference?.from, 1);
      expect(quran.reference?.to, 2);
      expect(quran.review.single.surah, 112);
      expect(quran.review.single.name, 'الإخلاص');
      expect(quran.isTasmee, isFalse);
      expect(quran.scripture, isNull);
      expect(quran.challenge, isNull);
    });

    test('a story keeps its scripture exactly as sent', () {
      final story = view.week.dayOf(1)!.segments[1];
      expect(story.strand, KgStrand.faith);
      expect(story.kind, 'story');
      expect(story.opensStory, isTrue);
      expect(story.storyId, 'abdullah_bismillah');
      expect(story.questions, hasLength(1));
      expect(story.scripture?.text, kKgScripture);
      expect(story.scripture?.source, contains('islamicValue'));
    });

    test('a challenge keeps its text, and does not open the story', () {
      final challenge = view.week.dayOf(2)!.segments.single;
      expect(challenge.kind, 'challenge');
      expect(challenge.challenge?.text, kKgChallenge);
      expect(challenge.opensStory, isFalse);
    });

    test('scripture is never trimmed or touched', () {
      const padded = '  «نصٌّ» بمسافاتٍ حوله \n';
      final seg = KgSegment.listFrom([
        {
          'strand': 'faith',
          'kind': 'story',
          'scripture': {'text': padded},
        },
      ]).single;
      expect(seg.scripture?.text, padded);
    });

    test('optional fields may be present…', () {
      final arabic = view.week.dayOf(1)!.segments[2];
      expect(arabic.strand, KgStrand.arabic);
      expect(arabic.materials, ['بطاقة حرف الباء', 'قلم تلوين']);
      expect(arabic.say, 'أحسنت، هذا حرف الباء.');
      expect(arabic.tip, isNotNull);
      expect(arabic.worksheet, 'kg1-w04-ar');
    });

    test('…or absent', () {
      final math = view.week.dayOf(1)!.segments[3];
      expect(math.strand, KgStrand.math);
      expect(math.materials, isEmpty);
      expect(math.say, isNull);
      expect(math.tip, isNull);
      expect(math.worksheet, isNull);
      expect(math.reference, isNull);
      expect(math.review, isEmpty);
      expect(math.questions, isEmpty);
    });

    test('an unknown strand is kept as a generic segment', () {
      final other = view.week.dayOf(1)!.segments[4];
      expect(other.strand, KgStrand.other);
      expect(other.strandId, 'cooking');
      expect(other.title, 'نخبز معًا');
      expect(other.steps, hasLength(1));
    });

    test('day five: tasmee, the check-list items, free play', () {
      final day5 = view.week.dayOf(5)!;
      expect(day5.segments.map((s) => s.strand), [
        KgStrand.quran,
        KgStrand.assessment,
        KgStrand.freePlay,
      ]);
      expect(day5.segments.first.isTasmee, isTrue);
      expect(day5.segments[1].items, hasLength(3));
      expect(day5.segments.last.minutes, 0);
      expect(view.week.dayOf(9), isNull);
    });

    test("«كلمات الأسبوع»: the week's words, harakat untouched", () {
      expect(view.week.words.words, ['بَابْ', 'بَيْتْ', 'بَطَّة', 'بَقَرَة']);
      expect(view.week.words.sentences, isEmpty);
      expect(view.week.words.text, isNull);
      expect(view.week.words.isEmpty, isFalse);
      // Optional media absent: all null/empty, displayCards falls back to plain words.
      expect(view.week.words.letterSoundAudio, isNull);
      expect(view.week.words.letterNameAudio, isNull);
      expect(view.week.words.wordCards, isEmpty);
      expect(view.week.words.letterVideo, isNull);
      expect(view.week.words.displayCards.map((c) => c.word), ['بَابْ', 'بَيْتْ', 'بَطَّة', 'بَقَرَة']);
      expect(view.week.words.displayCards.every((c) => !c.hasMedia), isTrue);
    });

    test('optional media fields parse cleanly and drop malformed entries', () {
      final withMedia = KgWeekView.fromJson(kgWeekWithMediaJson(), weekId: kKgWeekId);
      final w = withMedia.week.words;
      expect(w.stage, 'letter');
      expect(w.letter, 'ب');
      expect(w.letterName, 'الباء');
      expect(w.sound, 'بَ');
      expect(w.letterSoundAudio, 'docs/kg_home/audio/letters/ba_sound.m4a');
      expect(w.letterNameAudio, 'docs/kg_home/audio/letters/ba_name.m4a');
      expect(w.wordCards, hasLength(4));
      expect(w.wordCards[0].word, 'بَابْ');
      expect(w.wordCards[0].image, 'docs/kg_home/words/bab.webp');
      expect(w.wordCards[0].audio, 'docs/kg_home/audio/words/bab.m4a');
      expect(w.wordCards[1].image, 'docs/kg_home/words/bayt.webp');
      expect(w.wordCards[1].audio, isNull);
      expect(w.wordCards[2].hasMedia, isFalse);
      expect(w.letterVideo?.file, 'docs/kg_home/videos/ba_letter.mp4');
      expect(w.letterVideo?.poster, 'docs/kg_home/videos/ba_poster.webp');
      expect(w.letterVideo?.durationSeconds, 72);

      // Malformed / empty media fields are dropped leniently.
      final bad = KgWeekView.fromJson({
        'week': {
          'focus': {
            'arabic': {
              'letter_sound_audio': '   ',
              'word_cards': [{'word': ''}, 'junk', {'word': 'بَابْ', 'image': ''}],
              'letter_video': {'file': '', 'duration_s': -5},
            },
          },
        },
      });
      expect(bad.week.words.letterSoundAudio, isNull);
      expect(bad.week.words.letterVideo, isNull);
      expect(bad.week.words.wordCards.single.word, 'بَابْ');
      expect(bad.week.words.wordCards.single.image, isNull);
      expect(bad.week.words.wordCards.single.pointToBody, isFalse);

      // point_to_body words drop any stray image and set pointToBody=true; وَلَدْ & ضَيْفْ stay text-only.
      final bodyAndPerson = KgWeekView.fromJson({
        'week': {
          'focus': {
            'arabic': {
              'stage': 'letter',
              'letter': 'أ',
              'words': ['أَنْفْ', 'وَلَدْ', 'ضَيْفْ'],
              'word_cards': [
                {'word': 'أَنْفْ', 'point_to_body': true, 'image': 'docs/kg_home/words/ignored.webp'},
                {'word': 'وَلَدْ'},
                {'word': 'ضَيْفْ', 'point_to_body': false},
              ],
            },
          },
        },
      });
      final bpCards = bodyAndPerson.week.words.wordCards;
      expect(bpCards, hasLength(3));
      expect(bpCards[0].pointToBody, isTrue);
      expect(bpCards[0].image, isNull);
      expect(bpCards[0].hasMedia, isTrue);
      expect(bpCards[1].pointToBody, isFalse);
      expect(bpCards[1].hasMedia, isFalse);
      expect(bpCards[2].pointToBody, isFalse);
      expect(bpCards[2].hasMedia, isFalse);
    });

    test('level 2: sentences and a reading text with its questions', () {
      final reading = KgWeekView.fromJson(kgReadingWeekJson(), weekId: 'kg2-w35');
      final words = reading.week.words;
      expect(words.words.first, 'الْقِرَاءَةُ');
      expect(words.sentences, [
        'فَتَحَ الْوَلَدُ الْبَابَ.',
        'لَعِبَتِ الْبِنْتُ فِي الْحَدِيقَةِ.',
      ]);
      expect(words.text?.title, 'فِي الْمَكْتَبَةِ');
      expect(words.text?.sentences, hasLength(3));
      expect(words.text?.sentences.last, 'سَأَلَ أُمَّهُ: مَا هَذَا الْكِتَابُ؟');
      expect(words.text?.questions, ['من ذهب إلى المكتبة؟', 'ماذا رأى الولد؟']);
    });

    test('no reading focus (a review week, or an older server): nothing to show', () {
      expect(KgWeekView.fromJson(kgReviewWeekJson()).week.words.isEmpty, isTrue);
      final odd = KgWeekView.fromJson({
        'week': {
          'focus': {
            'arabic': {'words': 'not a list', 'sentences': [1, null, ''], 'text': {'questions': ['؟']}},
          },
        },
      });
      // A text with neither a title nor a sentence is not a text.
      expect(odd.week.words.isEmpty, isTrue);
      expect(KgWeekView.fromJson({'week': {'focus': 'x'}}).week.words.isEmpty, isTrue);
    });

    test('a review week: no reference, surahs to recite, nothing to print', () {
      final review = KgWeekView.fromJson(kgReviewWeekJson(), weekId: 'kg1-w06');
      expect(review.week.isReview, isTrue);
      expect(review.worksheetsUrl, isNull);
      expect(review.week.parentNote, isNull);
      expect(review.week.prep, isEmpty);
      final quran = review.week.dayOf(5)!.segments.first;
      expect(quran.isTasmeeAll, isTrue);
      expect(quran.reference, isNull);
      expect(quran.review.map((r) => r.surah), [1, 112]);
      expect(review.week.dayOf(5)!.segments[1].opensStory, isTrue); // retell
    });

    test('malformed pieces are dropped, not thrown', () {
      final v = KgWeekView.fromJson({
        'week': {
          'days': [
            {'minutes': 5}, // no day number
            {
              'day': '3', // a number as text
              'segments': [
                {'ref': {'surah': 200}}, // no strand, impossible surah
                'junk',
                {
                  'strand': 'quran',
                  'ref': {'surah': 2, 'from': 5, 'to': 1},
                  'review': [
                    {'surah': 0},
                    {'name': 'بلا رقم'},
                    {'surah': 114},
                  ],
                },
              ],
            },
          ],
          'assessment': [
            {'id': 'a1'}, // no text
            {'id': 'a2', 'text': 'بند', 'strand': 'new_strand'},
          ],
        },
        'progress': {
          'days_done': [1, 'x', 2.0],
          'assessment': {'a2': 'excellent', 'a3': 'trying', 'a4': null},
        },
      }, weekId: 'kg1-w09');
      expect(v.week.id, 'kg1-w09'); // falls back to the one asked for
      expect(v.week.days.single.day, 3);
      final segments = v.week.days.single.segments;
      expect(segments, hasLength(2));
      expect(segments.first.strand, KgStrand.other);
      expect(segments.first.reference, isNull);
      expect(segments.last.reference?.from, 5);
      expect(segments.last.reference?.to, 5); // never an inverted range
      expect(segments.last.review.single.surah, 114);
      expect(v.week.assessment.single.id, 'a2');
      expect(v.week.assessment.single.strand, KgStrand.other);
      expect(v.daysDone, [1, 2]);
      // An unknown status is "no mark" — not a fourth state.
      expect(v.marks, {'a3': KgMark.trying});
    });

    test('marking a day answers with the days done', () {
      final r = KgDayResult.fromJson({
        'week_id': kKgWeekId,
        'days_done': [1, 2],
        'complete': false,
      });
      expect(r.daysDone, [1, 2]);
      expect(r.complete, isFalse);
    });

    test('marks go out by their wire names', () {
      expect(KgMark.values.map((m) => m.wire), [
        'mastered',
        'trying',
        'not_yet',
      ]);
      expect(KgMark.fromWire('not_yet'), KgMark.notYet);
      expect(KgMark.fromWire(null), isNull);
    });
  });

  group('readiness (§13.8)', () {
    test('outcomes with their sources, counts and state, by strand', () {
      final r = KgReadiness.fromJson(kgReadinessJson());
      expect(r.disclaimer, kKgDisclaimer);
      expect(r.outcomes, hasLength(4));
      expect(r.levels, [1]);
      expect(r.summary.otherLevel, 1);
      expect(r.outcomes.last.state, KgOutcomeState.otherLevel);
      expect(r.outcomes.last.items.total, 0);
      // «عن المعايير»: published standards once each; the programme's own
      // goals are not a standard.
      expect(r.standards.map((s) => s.label), [
        'لغتي — الصف الأول',
        'Common Core — القراءة التأسيسية للروضة',
      ]);
      expect(r.summary.mostly, 1);
      expect(r.summary.inProgress, 1);
      expect(r.summary.unrated, 1);
      expect(r.summary.mastered, 0);

      final q1 = r.outcomes.first;
      expect(q1.state, KgOutcomeState.inProgress);
      expect(q1.items.mastered, 3);
      expect(q1.items.trying, 1);
      expect(q1.items.notYet, 0);
      expect(q1.items.unrated, 24);
      expect(q1.items.total, 28);
      expect(q1.benchmark, isNull); // an empty benchmark is not shown
      expect(q1.sources.single.label, 'منهج روضة البيت');

      final a1 = r.outcomes[1];
      expect(a1.state, KgOutcomeState.unrated);
      expect(a1.benchmark, isNotNull);
      expect(a1.sources.map((s) => s.status), ['verified', 'verified']);

      final groups = r.byStrand;
      expect(groups.map((g) => g.$1), ['quran', 'arabic']);
      expect(groups.last.$2.map((o) => o.id), ['A1', 'A2', 'A3']);
      expect(r.strandTitle('arabic'), 'العربية');
    });

    test('an unknown state is "not rated yet", never a guess', () {
      final r = KgReadiness.fromJson({
        'outcomes': [
          {'id': 'X1', 'strand': 'music', 'text': 'مهارة', 'state': 'excellent'},
          {'id': 'X2', 'strand': 'quran', 'text': 'مهارة أخرى'},
          {'id': 'X3', 'strand': 'quran'}, // no text: dropped
        ],
        'strands': [
          {'id': 'quran', 'title': 'القرآن'},
        ],
      });
      expect(r.outcomes.map((o) => o.state), [
        KgOutcomeState.unrated,
        KgOutcomeState.unrated,
      ]);
      expect(r.outcomes.first.items.total, 0);
      // The listed strand first, then the one the list does not name.
      expect(r.byStrand.map((g) => g.$1), ['quran', 'music']);
      expect(r.strandTitle('music'), isNull);
      expect(r.disclaimer, isNull);
    });
  });
}
