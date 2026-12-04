// «روضة البيت»: the five parent screens, over a fake client.
//
// A parent surface for a parent-led programme: the parent reads a day card
// and leads a session at home. What these pin is the contract's rules as a
// parent meets them (MOBILE_API §13.0): the disclaimer is always on the first
// screen; a week that is not built yet says «قريبًا» and does not open; Qur'an
// is a reference into the app's own mushaf, never text; a story's scripture
// is drawn exactly as stored, in Arabic, whatever the interface language; a
// day is done when the parent says so and can be un-said; the check-list
// sends only what changed and speaks in three plain words — no scores, no
// percentages, no verdicts; and none of it breaks at 200% text.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:almorabbi/api/tg_client.dart';
import 'package:almorabbi/core/app_routes.dart';
import 'package:almorabbi/features/journey/screens/tasmee_screen.dart';
import 'package:almorabbi/features/kg_home/screens/kg_assessment_screen.dart';
import 'package:almorabbi/features/kg_home/screens/kg_day_screen.dart';
import 'package:almorabbi/features/kg_home/screens/kg_home_screen.dart';
import 'package:almorabbi/features/kg_home/screens/kg_readiness_screen.dart';
import 'package:almorabbi/features/kg_home/screens/kg_week_screen.dart';
import 'package:almorabbi/features/program/screens/story_reader_screen.dart';
import 'package:almorabbi/features/program/screens/video_player_screen.dart';
import 'package:almorabbi/features/quran/screens/surah_reading_screen.dart';

import 'kg_home_support.dart';

/// Every string a parent can read on the screen right now.
List<String> _texts(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(find.byType(Text)))
    t.data ?? t.textSpan?.toPlainText() ?? '',
];

/// Words this programme never says about a child or a day.
final _verdicts = RegExp(
  r'%|٪|fail|missed|behind|score|grade\b|راسب|رسب|فشل|ضعيف|درجة|علامتك|متأخر|فاتك',
  caseSensitive: false,
);

void expectNoVerdicts(WidgetTester tester) {
  for (final text in _texts(tester)) {
    expect(_verdicts.hasMatch(text), isFalse, reason: 'on screen: "$text"');
  }
}

/// A reward loop would show up as one of these.
void expectNoRewardLoop(WidgetTester tester) {
  for (final text in _texts(tester)) {
    expect(
      RegExp(r'🪙|🔥|coin|streak|عملة|عملات|متتالي').hasMatch(text),
      isFalse,
      reason: 'on screen: "$text"',
    );
  }
}

void main() {
  final ar = kgL10n();
  final en = kgL10n('en');

  group('the first screen', () {
    testWidgets('not started: the disclaimer, how to use it, then a level to choose', (tester) async {
      final client = FakeKgClient()..overview = kgOverviewJson(level: null, suggested: 1);
      await pumpKg(tester, const KgHomeScreen(childId: kChildId), client: client);
      await settle(tester);

      expect(find.text('روضة البيت'), findsOneWidget); // the title
      expect(find.text('روضة منزلية يقودها الوالدان: جلسة قصيرة كل يوم'), findsOneWidget);
      expect(find.text(kKgDisclaimer), findsOneWidget);
      // How-to is open until a level is chosen.
      expect(find.text(ar.kgHomeHowTo), findsOneWidget);
      expect(find.textContaining('اقرؤوا بطاقة اليوم قبل الجلسة'), findsOneWidget);

      final picker = find.byKey(const ValueKey('kg_level_picker'));
      await scrollTo(tester, picker);
      expect(picker, findsOneWidget);
      expect(find.byKey(const ValueKey('kg_today')), findsNothing);
      await scrollTo(tester, find.byKey(const ValueKey('kg_start')));
      expect(find.text(ar.kgHomeSuggested), findsOneWidget);

      // The suggested level is already selected: one tap starts.
      await tester.tap(find.byKey(const ValueKey('kg_start')));
      await settle(tester);
      expect(client.kgCalls, contains('kg:level:1'));
      // The overview was re-read, and now shows today's card.
      expect(find.byKey(const ValueKey('kg_level_picker')), findsNothing);
      expect(find.byKey(const ValueKey('kg_today')), findsOneWidget);
    });

    testWidgets('no suggestion (no birth month): the parent picks before starting', (tester) async {
      final client = FakeKgClient()..overview = kgOverviewJson(level: null, suggested: null);
      await pumpKg(tester, const KgHomeScreen(childId: kChildId), client: client);
      await settle(tester);
      final start = find.byKey(const ValueKey('kg_start'));
      await scrollTo(tester, start);
      expect(tester.widget<FilledButton>(start).onPressed, isNull);
      expect(find.text(ar.kgHomeSuggested), findsNothing);

      final second = find.byKey(const ValueKey('kg_level_option_2'));
      await tester.ensureVisible(second);
      await tester.pump();
      await tester.tap(second);
      await tester.pump();
      expect(tester.widget<FilledButton>(start).onPressed, isNotNull);
      await tester.ensureVisible(start);
      await tester.pump();
      await tester.tap(start);
      await settle(tester);
      expect(client.kgCalls, contains('kg:level:2'));
    });

    testWidgets("started: today's card opens the day the server points at", (tester) async {
      final client = FakeKgClient();
      await pumpKg(tester, const KgHomeScreen(childId: kChildId), client: client);
      await settle(tester);
      expect(find.text(kKgDisclaimer), findsOneWidget); // still there
      expect(find.byKey(const ValueKey('kg_level_picker')), findsNothing);
      final open = find.byKey(const ValueKey('kg_open_today'));
      await scrollTo(tester, open);
      expect(find.text(ar.kgHomeWeekDay(4, 2)), findsOneWidget);

      await tester.tap(open);
      await settle(tester);
      final day = tester.widget<KgDayScreen>(find.byType(KgDayScreen));
      expect(day.childId, kChildId);
      expect(day.weekId, kKgWeekId);
      expect(day.day, 2);
    });

    testWidgets('the weeks: days marked out of five, a check when all are', (tester) async {
      await pumpKg(tester, const KgHomeScreen(childId: kChildId), client: FakeKgClient());
      await settle(tester);
      await scrollTo(tester, find.byKey(const ValueKey('kg_week_kg1-w03')));
      expect(find.text(ar.kgHomeDaysProgress(5, 5)), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('kg_week_kg1-w03')),
          matching: find.byIcon(Icons.check_circle),
        ),
        findsOneWidget,
      );
      await scrollTo(tester, find.byKey(const ValueKey('kg_week_$kKgWeekId')));
      expect(find.text(ar.kgHomeDaysProgress(1, 5)), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('kg_week_$kKgWeekId')),
          matching: find.byIcon(Icons.check_circle),
        ),
        findsNothing,
      );
      // Grouped by unit, and the review week says what it is.
      await scrollTo(tester, find.byKey(const ValueKey('kg_week_kg1-w07')));
      expect(find.text(ar.kgHomeUnitN(1)), findsOneWidget);
      expect(find.text(ar.kgHomeUnitN(2)), findsOneWidget);
      expect(find.textContaining(ar.kgHomeReviewWeek), findsOneWidget);
      expectNoVerdicts(tester);
      expectNoRewardLoop(tester);

      await tester.tap(find.byKey(const ValueKey('kg_week_$kKgWeekId')));
      await settle(tester);
      expect(tester.widget<KgWeekScreen>(find.byType(KgWeekScreen)).weekId, kKgWeekId);
    });

    testWidgets('a week not built yet is «قريبًا» and does not open', (tester) async {
      final client = FakeKgClient();
      await pumpKg(tester, const KgHomeScreen(childId: kChildId), client: client);
      await settle(tester);
      // The family is on level 1; level 2 is folded until asked for.
      await scrollTo(tester, find.text('المستوى الثاني'));
      await tester.tap(find.text('المستوى الثاني'));
      await settle(tester);
      final soon = find.byKey(const ValueKey('kg_week_kg2-w01'));
      await scrollTo(tester, soon);
      expect(find.descendant(of: soon, matching: find.text(ar.kgHomeSoon)), findsOneWidget);
      final ink = tester.widget<InkWell>(find.descendant(of: soon, matching: find.byType(InkWell)));
      expect(ink.onTap, isNull);
      // No count of days for a week nobody can open.
      expect(find.descendant(of: soon, matching: find.text(ar.kgHomeDaysProgress(0, 5))), findsNothing);

      await tester.tap(soon, warnIfMissed: false);
      await settle(tester);
      expect(find.byType(KgWeekScreen), findsNothing);
      expect(client.kgCalls.where((c) => c.startsWith('kg:week')), isEmpty);
    });

    testWidgets('readiness is one tap away', (tester) async {
      await pumpKg(tester, const KgHomeScreen(childId: kChildId), client: FakeKgClient());
      await settle(tester);
      final entry = find.byKey(const ValueKey('kg_readiness'));
      await scrollTo(tester, entry);
      await tester.tap(entry);
      await settle(tester);
      expect(find.byType(KgReadinessScreen), findsOneWidget);
    });

    testWidgets('leaving asks first, then forgets', (tester) async {
      final client = FakeKgClient();
      await pumpKg(tester, const KgHomeScreen(childId: kChildId), client: client);
      await settle(tester);
      final leave = find.byKey(const ValueKey('kg_leave'));
      await scrollTo(tester, leave);
      await tester.tap(leave);
      await settle(tester);
      expect(find.text(ar.kgHomeLeaveConfirm(kChildName)), findsOneWidget);
      expect(client.kgCalls, isNot(contains('kg:leave'))); // nothing yet

      await tester.tap(find.text(ar.cancel));
      await settle(tester);
      expect(client.kgCalls, isNot(contains('kg:leave')));

      await tester.tap(leave);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('kg_leave_confirm')));
      await settle(tester);
      expect(client.kgCalls, contains('kg:leave'));
      // Back to choosing a level; no leave button for a family not in it.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 4000));
      await settle(tester);
      await scrollTo(tester, find.byKey(const ValueKey('kg_level_picker')));
      expect(find.byKey(const ValueKey('kg_leave')), findsNothing);
    });

    testWidgets('a child outside 4–6 is told who the programme is for', (tester) async {
      final client = FakeKgClient()..overview = kgOverviewJson(recommended: false);
      await pumpKg(tester, const KgHomeScreen(childId: kChildId), client: client);
      await settle(tester);
      expect(find.text(ar.kgHomeAgeNote), findsOneWidget);
    });

    testWidgets('switched off on the server: said calmly, with nothing to retry', (tester) async {
      final client = FakeKgClient()
        ..readError = KgHomeDisabledError(const TgApiError(404, 'x', code: 'kg_home_disabled'));
      await pumpKg(tester, const KgHomeScreen(childId: kChildId), client: client);
      await settle(tester);
      expect(find.text(ar.kgHomeUnavailable), findsOneWidget);
      expect(find.text(ar.retry), findsNothing);
    });

    testWidgets('the tile route follows the active child; with none, it says so', (tester) async {
      await pumpKg(tester, const KgHomeEntryScreen(), client: FakeKgClient());
      await settle(tester);
      expect(tester.widget<KgHomeScreen>(find.byType(KgHomeScreen)).childId, kChildId);

      final client = FakeKgClient();
      await pumpKg(tester, const KgHomeEntryScreen(), client: client, activeChild: false);
      await settle(tester);
      expect(find.byType(KgHomeScreen), findsNothing);
      expect(find.text(ar.kgHomeNoChild), findsOneWidget);
      expect(client.kgCalls, isEmpty);
    });
  });

  group('a week', () {
    testWidgets('the note, what to prepare, five days and the check-list', (tester) async {
      final client = FakeKgClient()
        ..weeks[kKgWeekId] = kgWeekJson(done: const [1, 3], marks: {'kg1-w04-a1': 'mastered'});
      await pumpKg(tester, const KgWeekScreen(childId: kChildId, weekId: kKgWeekId), client: client);
      await settle(tester);
      expect(find.text(ar.kgHomeWeekN(4)), findsOneWidget);
      expect(find.text('حرف الباء · العددان ١ و٢'), findsOneWidget);
      expect(find.text('هذا الأسبوع نتعرّف حرف الباء ونعدّ إلى اثنين.'), findsOneWidget);
      expect(find.text('أزرار ملونة'), findsOneWidget);

      for (var d = 1; d <= 5; d++) {
        final row = find.byKey(ValueKey('kg_day_row_$d'));
        await scrollTo(tester, row);
        expect(find.descendant(of: row, matching: find.text(ar.kgHomeDayN(d))), findsOneWidget);
        expect(
          find.descendant(of: row, matching: find.byIcon(Icons.check_circle)),
          const [1, 3].contains(d) ? findsOneWidget : findsNothing,
          reason: 'day $d',
        );
      }
      final checklist = find.byKey(const ValueKey('kg_checklist'));
      await scrollTo(tester, checklist);
      expect(find.text(ar.kgHomeChecklistProgress(1, 3)), findsOneWidget);
      expectNoVerdicts(tester);

      await tester.tap(checklist);
      await settle(tester);
      expect(find.byType(KgAssessmentScreen), findsOneWidget);
    });

    testWidgets("«كلمات الأسبوع»: the week's words, large and exactly as written", (tester) async {
      await pumpKg(tester, const KgWeekScreen(childId: kChildId, weekId: kKgWeekId), client: FakeKgClient());
      await settle(tester);
      final section = find.byKey(const ValueKey('kg_week_words'));
      await scrollTo(tester, section);
      expect(find.descendant(of: section, matching: find.text(ar.kgHomeWeekWords)), findsOneWidget);
      for (final word in const ['بَابْ', 'بَيْتْ', 'بَطَّة', 'بَقَرَة']) {
        final shown = tester.widget<Text>(find.descendant(of: section, matching: find.text(word)));
        expect(shown.textDirection, TextDirection.rtl, reason: word);
        expect(shown.style!.fontSize, greaterThanOrEqualTo(20), reason: word);
      }
      // A letter week has no sentences and no text: no empty headings.
      expect(find.text(ar.kgHomeWeekSentences), findsNothing);
      expect(find.byKey(const ValueKey('kg_week_text')), findsNothing);
    });

    testWidgets('level 2: sentences, then the reading text with its questions under it', (tester) async {
      await pumpKg(tester, const KgWeekScreen(childId: kChildId, weekId: 'kg2-w35'), client: FakeKgClient());
      await settle(tester);
      final section = find.byKey(const ValueKey('kg_week_words'));
      await scrollTo(tester, section);
      expect(find.text('الْمَكْتَبَةُ'), findsOneWidget);
      await scrollTo(tester, find.text('لَعِبَتِ الْبِنْتُ فِي الْحَدِيقَةِ.'));
      expect(find.text(ar.kgHomeWeekSentences), findsOneWidget);

      final text = find.byKey(const ValueKey('kg_week_text'));
      await scrollTo(tester, find.text('سَأَلَ أُمَّهُ: مَا هَذَا الْكِتَابُ؟'));
      expect(find.descendant(of: text, matching: find.text('فِي الْمَكْتَبَةِ')), findsOneWidget);
      final sentence = tester.widget<Text>(find.text('رَأَى كِتَابًا كَبِيرًا.'));
      expect(sentence.textDirection, TextDirection.rtl);
      expect(sentence.style!.fontSize, greaterThanOrEqualTo(20));

      await scrollTo(tester, find.text('ماذا رأى الولد؟'));
      expect(find.text(ar.kgHomeWeekTextQuestions), findsOneWidget);
      // The questions come after the text, not inside it.
      expect(find.descendant(of: text, matching: find.text('ماذا رأى الولد؟')), findsNothing);
      expect(
        tester.getTopLeft(find.text('ماذا رأى الولد؟')).dy,
        greaterThan(tester.getBottomLeft(text).dy),
      );
    });

    testWidgets('English interface: the words stay Arabic, right-to-left, as written', (tester) async {
      await pumpKg(tester, const KgWeekScreen(childId: kChildId, weekId: 'kg2-w35'),
          client: FakeKgClient(), locale: const Locale('en'));
      await settle(tester);
      final section = find.byKey(const ValueKey('kg_week_words'));
      await scrollTo(tester, section);
      expect(find.descendant(of: section, matching: find.text(en.kgHomeWeekWords)), findsOneWidget);
      final word = tester.widget<Text>(find.text('الْقِرَاءَةُ'));
      expect(word.textDirection, TextDirection.rtl);
      await scrollTo(tester, find.descendant(of: section, matching: find.text(en.kgHomeArabicAsIs)));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a day row opens that day', (tester) async {
      await pumpKg(tester, const KgWeekScreen(childId: kChildId, weekId: kKgWeekId), client: FakeKgClient());
      await settle(tester);
      final row = find.byKey(const ValueKey('kg_day_row_5'));
      await scrollTo(tester, row);
      await tester.tap(row);
      await settle(tester);
      expect(tester.widget<KgDayScreen>(find.byType(KgDayScreen)).day, 5);
    });

    testWidgets('the sheets open in the browser, on the API host', (tester) async {
      final opened = <Uri>[];
      await pumpKg(tester, const KgWeekScreen(childId: kChildId, weekId: kKgWeekId),
          client: FakeKgClient(), opened: opened);
      await settle(tester);
      final sheets = find.byKey(const ValueKey('kg_worksheets'));
      await scrollTo(tester, sheets);
      await tester.tap(sheets);
      await settle(tester);
      expect(opened.single.toString(), '$kKgBaseUrl/print/kg/kg1-w04');
    });

    testWidgets('a review week has nothing to print: no button', (tester) async {
      await pumpKg(tester, const KgWeekScreen(childId: kChildId, weekId: 'kg1-w06'), client: FakeKgClient());
      await settle(tester);
      expect(find.text(ar.kgHomeReviewWeek), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_checklist')), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_worksheets')), findsNothing);
      expect(find.byKey(const ValueKey('kg_week_words')), findsNothing); // no reading focus
    });

    for (final weekId in const [kKgWeekId, 'kg2-w35']) {
      testWidgets('at 200% text nothing overflows ($weekId)', (tester) async {
        await pumpKg(tester, KgWeekScreen(childId: kChildId, weekId: weekId),
            client: FakeKgClient(), textScale: 2.0, phone: const Size(360, 740));
        await settle(tester);
        final list = find.byType(Scrollable).first;
        for (var i = 0; i < 14; i++) {
          expect(tester.takeException(), isNull, reason: 'before scroll $i');
          await tester.drag(list, const Offset(0, -400));
          await tester.pump();
        }
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('kg_checklist')), findsOneWidget);
      });
    }

    testWidgets('a week the server does not have yet is said plainly', (tester) async {
      await pumpKg(tester, const KgWeekScreen(childId: kChildId, weekId: 'kg2-w30'), client: FakeKgClient());
      await settle(tester);
      expect(find.text(ar.kgHomeWeekNotFound), findsOneWidget);
    });
  });

  group('a day card', () {
    testWidgets('the segments in order: reference, steps, story and scripture, materials, a line to say, a hint', (tester) async {
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1), client: FakeKgClient());
      await settle(tester);
      expect(find.text(ar.kgHomeDayN(1)), findsOneWidget);

      // Quran: the passage by name and ayah numbers (Arabic-Indic in Arabic),
      // a way into the mushaf — and no ayah text anywhere.
      expect(find.text(ar.kgHomeStrandQuran), findsOneWidget);
      expect(find.text('استماع وترديد'), findsOneWidget);
      expect(find.text('سورة الفاتحة (١–٢)'), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_open_quran')), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_open_tasmee')), findsNothing); // not a tasmee day
      expect(find.text('يردّد طفلكم بعد القارئ آيةً آية.'), findsOneWidget);
      expect(find.text('2.'), findsWidgets); // numbered steps
      await scrollTo(tester, find.byKey(const ValueKey('kg_review_112')));
      expect(find.text('الإخلاص'), findsOneWidget); // to review, by name
      expect(_texts(tester).where((t) => t.contains(kKgMushafMarker)), isEmpty,
          reason: 'the mushaf fixture text must never be drawn on a day card');

      // Faith: the story, its questions, and the scripture exactly as stored.
      await scrollTo(tester, find.byKey(const ValueKey('kg_open_story')));
      expect(find.text('قصة الأسبوع: عبد الله وباسم الله'), findsOneWidget);
      await scrollTo(tester, find.byKey(const ValueKey('kg_scripture')));
      expect(find.text('ماذا يحدث لطعامنا حين نبدؤه باسم الله؟'), findsOneWidget);
      final scripture = tester.widget<Text>(find.text(kKgScripture));
      expect(scripture.data, kKgScripture);
      expect(scripture.textDirection, TextDirection.rtl);

      // Arabic: materials as chips, a line to say, a hint, its worksheet.
      await scrollTo(tester, find.text('حرف الباء'));
      await scrollTo(tester, find.text('قلم تلوين'));
      expect(find.text('بطاقة حرف الباء'), findsOneWidget);
      await scrollTo(tester, find.text('أحسنت، هذا حرف الباء.'));
      expect(find.text(ar.kgHomeSay), findsOneWidget);
      await scrollTo(tester, find.text('إن صعب عليه النطق، أعيدوا الصوت ببطء ثلاث مرات.'));
      expect(find.byKey(const ValueKey('kg_worksheet_kg1-w04-ar')), findsOneWidget);

      // Math: nothing optional, and nothing invented in its place.
      await scrollTo(tester, find.text('عدّوا مع طفلكم زرًّا ثم زرّين.'));
      expect(find.text(ar.kgHomeStrandMath), findsOneWidget);

      // A strand this build does not know: a plain card, not a crash.
      await scrollTo(tester, find.text('نخبز معًا'));
      expect(find.text(ar.kgHomeStrandOther), findsOneWidget);
      expect(find.text('اعجنوا العجين مع طفلكم.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expectNoRewardLoop(tester);
    });

    testWidgets('day card with NO media: plain text words only, zero listen buttons, zero images, zero video tile', (tester) async {
      final audio = FakeKgAudioBackend();
      final routes = RouteLog();
      await pumpKg(
        tester,
        const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
        client: FakeKgClient(),
        audio: audio,
        routes: routes,
      );
      await settle(tester);

      await scrollTo(tester, find.byKey(const ValueKey('kg_letter_audio_row')));
      expect(find.byKey(const ValueKey('kg_listen_letter_sound')), findsNothing);
      expect(find.byKey(const ValueKey('kg_listen_letter_name')), findsNothing);
      expect(find.byKey(const ValueKey('kg_letter_video_tile')), findsNothing);

      await scrollTo(tester, find.byKey(const ValueKey('kg_day_word_cards')));
      for (var i = 0; i < 4; i++) {
        expect(find.byKey(ValueKey('kg_word_card_$i')), findsOneWidget);
        expect(find.byKey(ValueKey('kg_word_image_$i')), findsNothing);
        expect(find.byKey(ValueKey('kg_listen_word_$i')), findsNothing);
      }
      expect(find.text('بَابْ'), findsOneWidget);
      expect(find.text('بَقَرَة'), findsOneWidget);
      expect(audio.played, isEmpty); // never autoplays
      expect(routes.pushed, hasLength(1)); // initial route only
      expect(tester.takeException(), isNull);
    });

    testWidgets('day 1 with media: listen buttons only where audio exists, images only where present, video plays only on tap', (tester) async {
      final client = FakeKgClient()..weeks[kKgWeekId] = kgWeekWithMediaJson();
      final audio = FakeKgAudioBackend();
      final routes = RouteLog();
      await pumpKg(
        tester,
        const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
        client: client,
        audio: audio,
        routes: routes,
      );
      await settle(tester);

      // Nothing autoplayed and no video route auto-pushed.
      expect(audio.played, isEmpty);
      expect(routes.pushed, hasLength(1));

      // Letter video tile («شاهدوا معًا») present ONLY on Day 1.
      final videoTile = find.byKey(const ValueKey('kg_letter_video_tile'));
      await scrollTo(tester, videoTile);
      expect(videoTile, findsOneWidget);
      expect(find.descendant(of: videoTile, matching: find.text(ar.kgHomeWatchTogether)), findsOneWidget);
      expect(find.descendant(of: videoTile, matching: find.text('١:١٢')), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_letter_video_poster')), findsOneWidget);

      // Tapping «شاهدوا معًا» opens existing VideoPlayerScreen with exact URL and poster.
      await tester.tap(videoTile);
      await tester.idle();
      final pushedRoute = routes.pushed.last;
      final player =
          routes.pageOf(pushedRoute, tester.element(find.byType(KgDayScreen)))
              as VideoPlayerScreen;
      expect(player.url, '$kKgBaseUrl/docs/kg_home/videos/ba_letter.mp4');
      expect(player.thumbnailUrl, '$kKgBaseUrl/docs/kg_home/videos/ba_poster.webp');
      routes.discard(pushedRoute);
      await tester.pump();

      // Letter audio buttons: sound + name both present and play on tap, stop on 2nd tap & on completion.
      final soundBtn = find.byKey(const ValueKey('kg_listen_letter_sound'));
      await scrollTo(tester, soundBtn);
      expect(soundBtn, findsOneWidget);
      expect(find.byKey(const ValueKey('kg_listen_letter_name')), findsOneWidget);

      await tester.tap(soundBtn);
      await tester.pump();
      expect(audio.played.last.toString(), '$kKgBaseUrl/docs/kg_home/audio/letters/ba_sound.m4a');
      expect(find.descendant(of: soundBtn, matching: find.text(ar.kgHomeStopAudio)), findsOneWidget);

      // Clip finishes on its own -> button returns to «اسمع» (no auto-loop).
      audio.completeCurrent();
      await tester.pump();
      expect(find.descendant(of: soundBtn, matching: find.text(ar.kgHomeListen)), findsOneWidget);

      // Letter name audio plays on tap, stops on second tap.
      final nameBtn = find.byKey(const ValueKey('kg_listen_letter_name'));
      await tester.tap(nameBtn);
      await tester.pump();
      expect(audio.played.last.toString(), '$kKgBaseUrl/docs/kg_home/audio/letters/ba_name.m4a');
      await tester.tap(nameBtn);
      await tester.pump();
      expect(audio.stopCount, greaterThanOrEqualTo(1));

      // Word cards: card 0 has image + audio; card 1 has image only; cards 2 & 3 are plain text only.
      await scrollTo(tester, find.byKey(const ValueKey('kg_word_card_0')));
      expect(find.byKey(const ValueKey('kg_word_image_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_listen_word_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_word_image_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_listen_word_1')), findsNothing);
      expect(find.byKey(const ValueKey('kg_word_image_2')), findsNothing);
      expect(find.byKey(const ValueKey('kg_listen_word_2')), findsNothing);
      expect(find.byKey(const ValueKey('kg_word_image_3')), findsNothing);
      expect(find.byKey(const ValueKey('kg_listen_word_3')), findsNothing);

      final word0Btn = find.byKey(const ValueKey('kg_listen_word_0'));
      await scrollTo(tester, word0Btn);
      await tester.tap(word0Btn);
      await tester.pump();
      expect(audio.played.last.toString(), '$kKgBaseUrl/docs/kg_home/audio/words/bab.m4a');

      expectNoVerdicts(tester);
      expectNoRewardLoop(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('day 2 with media: video tile is hidden (Day 1 only), audio & word cards still render', (tester) async {
      final client = FakeKgClient()..weeks[kKgWeekId] = kgWeekWithMediaJson();
      final audio = FakeKgAudioBackend();
      await pumpKg(
        tester,
        const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 2),
        client: client,
        audio: audio,
      );
      await settle(tester);

      await scrollTo(tester, find.byKey(const ValueKey('kg_letter_audio_row')));
      expect(find.byKey(const ValueKey('kg_letter_video_tile')), findsNothing);
      expect(find.byKey(const ValueKey('kg_listen_letter_sound')), findsOneWidget);
      await scrollTo(tester, find.byKey(const ValueKey('kg_listen_word_0')));
      expect(find.byKey(const ValueKey('kg_word_image_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_word_image_2')), findsNothing);
      expect(audio.played, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('audio playback error shows a calm notice without crashing', (tester) async {
      final client = FakeKgClient()..weeks[kKgWeekId] = kgWeekWithMediaJson();
      final audio = FakeKgAudioBackend()..playError = Exception('offline');
      await pumpKg(
        tester,
        const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
        client: client,
        audio: audio,
      );
      await settle(tester);
      final soundBtn = find.byKey(const ValueKey('kg_listen_letter_sound'));
      await scrollTo(tester, soundBtn);
      await tester.tap(soundBtn);
      await settle(tester);
      expect(find.text(ar.kgHomeAudioError), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('point_to_body words show body cue without image; وَلَدْ & ضَيْفْ stay text-only', (tester) async {
      final weekJson = kgWeekJson();
      final arabic = ((weekJson['week'] as Map)['focus'] as Map)['arabic'] as Map;
      arabic['words'] = ['أَنْفْ', 'وَلَدْ', 'ضَيْفْ'];
      arabic['word_cards'] = [
        {'word': 'أَنْفْ', 'point_to_body': true},
        {'word': 'وَلَدْ'},
        {'word': 'ضَيْفْ'},
      ];
      final client = FakeKgClient()..weeks[kKgWeekId] = weekJson;
      await pumpKg(
        tester,
        const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
        client: client,
      );
      await settle(tester);

      await scrollTo(tester, find.byKey(const ValueKey('kg_word_card_0')));
      // Body-part word: shows «أشِرْ إلى أَنْفْ في جِسْمِك» and NO image widget.
      expect(find.byKey(const ValueKey('kg_word_point_to_body_0')), findsOneWidget);
      expect(find.text(ar.kgHomePointToBody('أَنْفْ')), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_word_image_0')), findsNothing);

      // Person words (وَلَدْ & ضَيْفْ): text-only, NO image and NO point_to_body cue.
      expect(find.text('وَلَدْ'), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_word_image_1')), findsNothing);
      expect(find.byKey(const ValueKey('kg_word_point_to_body_1')), findsNothing);
      expect(find.text('ضَيْفْ'), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_word_image_2')), findsNothing);
      expect(find.byKey(const ValueKey('kg_word_point_to_body_2')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('day 1 with full media at 200% text lays out without overflow', (tester) async {
      final client = FakeKgClient()..weeks[kKgWeekId] = kgWeekWithMediaJson();
      await pumpKg(
        tester,
        const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
        client: client,
        textScale: 2.0,
        phone: const Size(360, 740),
      );
      await settle(tester);
      final list = find.byType(Scrollable).first;
      for (var i = 0; i < 18; i++) {
        expect(tester.takeException(), isNull, reason: 'before scroll $i');
        await tester.drag(list, const Offset(0, -350));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Quran button opens the existing reader at that surah and ayah', (tester) async {
      final routes = RouteLog();
      final client = FakeKgClient();
      (((client.weeks[kKgWeekId]!['week'] as Map)['days'] as List)[0]['segments'] as List)[0]['ref'] =
          {'surah': 1, 'name': 'الفاتحة', 'from': 3, 'to': 4};
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
          client: client, routes: routes);
      await settle(tester);
      expect(find.text('سورة الفاتحة (٣–٤)'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('kg_open_quran')));
      await tester.idle();
      final route = routes.pushed.last;
      expect(route.settings.name, Screens.surahReading);
      final reader = routes.pageOf(route, tester.element(find.byType(KgDayScreen))) as SurahReadingScreen;
      expect(reader.chapterNumber, 1);
      expect(reader.initialVerse, 3);
      expect(reader.initialReciter?.id, 'Husary_Muallim_128kbps');
      routes.discard(route);
      await tester.pump();

      // A surah to review opens the same reader, from its first ayah, on Muallim.
      final review = find.byKey(const ValueKey('kg_review_112'));
      await scrollTo(tester, review);
      await tester.tap(review);
      await tester.idle();
      final second = routes.pushed.last;
      expect(second.settings.name, Screens.surahReading);
      final again = routes.pageOf(second, tester.element(find.byType(KgDayScreen))) as SurahReadingScreen;
      expect(again.chapterNumber, 112);
      expect(again.initialVerse, 1);
      expect(again.initialReciter?.id, 'Husary_Muallim_128kbps');
      routes.discard(second);
      await tester.pump();
    });

    testWidgets('the story button opens the existing story reader by id', (tester) async {
      final routes = RouteLog();
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
          client: FakeKgClient(), routes: routes);
      await settle(tester);
      final story = find.byKey(const ValueKey('kg_open_story'));
      await scrollTo(tester, story);
      await tester.tap(story);
      await tester.idle();
      final route = routes.pushed.last;
      expect(route.settings.name, Screens.storyReader);
      final reader = routes.pageOf(route, tester.element(find.byType(KgDayScreen))) as StoryReaderScreen;
      expect(reader.story.id, 'abdullah_bismillah');
      routes.discard(route);
      await tester.pump();
    });

    testWidgets('a story this phone does not have opens the shelf instead', (tester) async {
      final routes = RouteLog();
      final client = FakeKgClient();
      (((client.weeks[kKgWeekId]!['week'] as Map)['days'] as List)[0]['segments'] as List)[1]['story_id'] =
          'not_on_this_phone';
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
          client: client, routes: routes);
      await settle(tester);
      final story = find.byKey(const ValueKey('kg_open_story'));
      await scrollTo(tester, story);
      await tester.tap(story);
      await tester.idle();
      expect(routes.pushed.last.settings.name, Screens.storyBookshelf);
      routes.discard(routes.pushed.last);
      await tester.pump();
    });

    testWidgets('day five: «تسميع مع الوالد» on the ayat so far, and the check-list', (tester) async {
      final routes = RouteLog();
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 5),
          client: FakeKgClient(), routes: routes);
      await settle(tester);
      final tasmee = find.byKey(const ValueKey('kg_open_tasmee'));
      expect(find.descendant(of: tasmee, matching: find.text(ar.kgHomeTasmee)), findsOneWidget);
      await tester.tap(tasmee);
      await tester.idle();
      final route = routes.pushed.last;
      final screen = routes.pageOf(route, tester.element(find.byType(KgDayScreen))) as TasmeeScreen;
      expect(screen.childId, kChildId);
      expect(screen.childName, kChildName);
      expect(screen.surah, 1);
      expect(screen.from, 1);
      expect(screen.to, 2);
      routes.discard(route);
      await tester.pump();

      final checklist = find.byKey(const ValueKey('kg_open_checklist'));
      await scrollTo(tester, checklist);
      expect(find.text(ar.kgHomeStrandAssessment), findsOneWidget);
      // «لعب حر» titled «لعب حر»: said once, not twice.
      await scrollTo(tester, find.text('لعبة يختارها هو.'));
      expect(find.text(ar.kgHomeStrandFreePlay), findsOneWidget);
      await scrollTo(tester, checklist);
      await tester.tap(checklist);
      await settle(tester);
      expect(tester.widget<KgAssessmentScreen>(find.byType(KgAssessmentScreen)).weekId, kKgWeekId);
    });

    testWidgets('a review week recites every surah so far, each from the existing screen', (tester) async {
      final routes = RouteLog();
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: 'kg1-w06', day: 5),
          client: FakeKgClient(), routes: routes);
      await settle(tester);
      expect(find.byKey(const ValueKey('kg_quran_ref')), findsNothing); // no new passage
      expect(find.byKey(const ValueKey('kg_tasmee_1')), findsOneWidget);
      final ikhlas = find.byKey(const ValueKey('kg_tasmee_112'));
      await scrollTo(tester, ikhlas);
      await tester.tap(ikhlas);
      await tester.idle();
      final screen = routes.pageOf(routes.pushed.last, tester.element(find.byType(KgDayScreen))) as TasmeeScreen;
      expect(screen.surah, 112);
      expect((screen.from, screen.to), (1, 4)); // a short surah, whole
      routes.discard(routes.pushed.last);
      await tester.pump();
      // «أحكي قصة»: the retold story opens too.
      await scrollTo(tester, find.byKey(const ValueKey('kg_open_story')));
      expect(find.byKey(const ValueKey('kg_open_story')), findsOneWidget);
    });

    testWidgets("a challenge is the story's own words", (tester) async {
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 2), client: FakeKgClient());
      await settle(tester);
      final text = tester.widget<Text>(find.text(kKgChallenge));
      expect(text.textDirection, TextDirection.rtl);
      expect(find.text('تحدّي القصة'), findsOneWidget); // the segment's own title
      expect(find.text(ar.kgHomeChallenge), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_open_story')), findsNothing);
    });

    testWidgets('done is the parent saying so — and can be taken back', (tester) async {
      final client = FakeKgClient();
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 2), client: client);
      await settle(tester);
      final done = find.byKey(const ValueKey('kg_day_done'));
      await scrollTo(tester, done);
      expect(find.byKey(const ValueKey('kg_day_undo')), findsNothing);
      await tester.tap(done);
      await settle(tester);
      expect(client.kgCalls, contains('kg:day_done:$kKgWeekId:2'));
      expect(find.byKey(const ValueKey('kg_day_done')), findsNothing);
      expect(find.text(ar.kgHomeDoneLine), findsOneWidget);
      expectNoRewardLoop(tester);

      final undo = find.byKey(const ValueKey('kg_day_undo'));
      await scrollTo(tester, undo);
      await tester.tap(undo);
      await settle(tester);
      expect(client.kgCalls, contains('kg:day_undone:$kKgWeekId:2'));
      expect(find.byKey(const ValueKey('kg_day_done')), findsOneWidget);
      expect(find.text(ar.kgHomeDoneLine), findsNothing);
    });

    testWidgets('a day already done opens on "undo"', (tester) async {
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1), client: FakeKgClient());
      await settle(tester);
      await scrollTo(tester, find.byKey(const ValueKey('kg_day_undo')));
      expect(find.byKey(const ValueKey('kg_day_done')), findsNothing);
    });

    testWidgets('no level chosen yet (409 not_enrolled): asked to choose one', (tester) async {
      final client = FakeKgClient()..dayError = const TgApiError(409, 'x', code: 'not_enrolled');
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 2), client: client);
      await settle(tester);
      final done = find.byKey(const ValueKey('kg_day_done'));
      await scrollTo(tester, done);
      await tester.tap(done);
      await settle(tester);
      expect(find.text(ar.kgHomeErrorNotEnrolled), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_day_done')), findsOneWidget); // still not done
      expect(tester.takeException(), isNull);
    });

    testWidgets('English interface: the scripture stays Arabic, as written', (tester) async {
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
          client: FakeKgClient(), locale: const Locale('en'));
      await settle(tester);
      expect(find.text('Day 1'), findsOneWidget);
      // The Arabic name is isolated, so the range still reads 1–2 in an
      // English line (a bare "الفاتحة (1–2)" is drawn "(2–1)").
      final reference = tester.widget<Text>(find.byKey(const ValueKey('kg_quran_ref'))).data!;
      expect(reference, 'Surah \u2068الفاتحة\u2069 (1–2)');
      await scrollTo(tester, find.byKey(const ValueKey('kg_scripture')));
      final scripture = tester.widget<Text>(find.text(kKgScripture));
      expect(scripture.textDirection, TextDirection.rtl);
      expect(find.text(en.kgHomeScripture), findsOneWidget);
      expect(find.text(en.kgHomeArabicAsIs), findsOneWidget);
    });

    for (final locale in const [Locale('ar'), Locale('en')]) {
      for (final day in const [1, 5]) {
        testWidgets('at 200% text, day $day lays out without overflow (${locale.languageCode})', (tester) async {
          await pumpKg(tester, KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: day),
              client: FakeKgClient(), locale: locale, textScale: 2.0, phone: const Size(360, 740));
          await settle(tester);
          expect(tester.takeException(), isNull);
          // Walk the whole card: an overflow further down is still one.
          final list = find.byType(Scrollable).first;
          for (var i = 0; i < 40; i++) {
            await tester.drag(list, const Offset(0, -400));
            await tester.pump();
            expect(tester.takeException(), isNull, reason: 'after scroll $i');
          }
          // …down to the button at the end.
          expect(
            find.byKey(ValueKey(day == 1 ? 'kg_day_undo' : 'kg_day_done')),
            findsOneWidget,
          );
        });
      }
    }
  });

  group('the check-list', () {
    testWidgets('three plain choices and a clear; saving sends only what changed', (tester) async {
      final client = FakeKgClient()
        ..weeks[kKgWeekId] = kgWeekJson(marks: {'kg1-w04-a1': 'mastered', 'kg1-w04-a3': 'trying'});
      await pumpKg(tester, const KgAssessmentScreen(childId: kChildId, weekId: kKgWeekId), client: client);
      await settle(tester);
      expect(find.text(ar.kgHomeAssessIntro), findsOneWidget);
      expect(find.text('يقرأ من حفظه سورة الفاتحة من أولها إلى الآية ٢.'), findsOneWidget);

      ChoiceChip chip(String id, String mark) =>
          tester.widget<ChoiceChip>(find.byKey(ValueKey('kg_mark_${id}_$mark')));
      expect(chip('kg1-w04-a1', 'mastered').selected, isTrue);
      expect(chip('kg1-w04-a1', 'trying').selected, isFalse);
      expect(chip('kg1-w04-a2', 'mastered').selected, isFalse);
      // The three words, once per item — and nothing that grades.
      expect(find.text(ar.kgHomeMarkMastered), findsWidgets);
      expect(find.text(ar.kgHomeMarkTrying), findsWidgets);
      expect(find.text(ar.kgHomeMarkNotYet), findsWidgets);
      expectNoVerdicts(tester);

      // Nothing changed yet: nothing to save.
      final save = find.byKey(const ValueKey('kg_assess_save'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      // "Clear" exists only where there is a mark.
      expect(find.byKey(const ValueKey('kg_mark_kg1-w04-a2_clear')), findsNothing);

      // a1: cleared. a2: set. a3: left alone.
      await tester.tap(find.byKey(const ValueKey('kg_mark_kg1-w04-a1_clear')));
      await tester.pump();
      final a2 = find.byKey(const ValueKey('kg_mark_kg1-w04-a2_not_yet'));
      await scrollTo(tester, a2);
      await tester.tap(a2);
      await tester.pump();
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);

      await tester.tap(save);
      await settle(tester);
      expect(client.assessmentBodies.single, {'kg1-w04-a1': null, 'kg1-w04-a2': 'not_yet'});
      expect(find.text(ar.kgHomeAssessSaved), findsOneWidget);
      // Saved: the button rests again, and the choices are what was saved.
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(chip('kg1-w04-a2', 'not_yet').selected, isTrue);
    });

    testWidgets('choosing then un-choosing leaves nothing to send', (tester) async {
      final client = FakeKgClient();
      await pumpKg(tester, const KgAssessmentScreen(childId: kChildId, weekId: kKgWeekId), client: client);
      await settle(tester);
      final save = find.byKey(const ValueKey('kg_assess_save'));
      await tester.tap(find.byKey(const ValueKey('kg_mark_kg1-w04-a1_trying')));
      await tester.pump();
      expect(tester.widget<FilledButton>(save).onPressed, isNotNull);
      await tester.tap(find.byKey(const ValueKey('kg_mark_kg1-w04-a1_clear')));
      await tester.pump();
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      expect(client.assessmentBodies, isEmpty);
    });

    testWidgets('a refused save keeps the choices and says why', (tester) async {
      final client = FakeKgClient()..assessmentError = const TgApiError(409, 'x', code: 'not_enrolled');
      await pumpKg(tester, const KgAssessmentScreen(childId: kChildId, weekId: kKgWeekId), client: client);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('kg_mark_kg1-w04-a1_mastered')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('kg_assess_save')));
      await settle(tester);
      expect(find.text(ar.kgHomeErrorNotEnrolled), findsOneWidget);
      expect(
        tester.widget<ChoiceChip>(find.byKey(const ValueKey('kg_mark_kg1-w04-a1_mastered'))).selected,
        isTrue,
      );
      expect(tester.widget<FilledButton>(find.byKey(const ValueKey('kg_assess_save'))).onPressed, isNotNull);
    });

    testWidgets('leaving with choices not saved asks first', (tester) async {
      final client = FakeKgClient();
      await pumpKg(tester, const KgWeekScreen(childId: kChildId, weekId: kKgWeekId), client: client);
      await settle(tester);
      final entry = find.byKey(const ValueKey('kg_checklist'));
      await scrollTo(tester, entry);
      await tester.tap(entry);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('kg_mark_kg1-w04-a1_mastered')));
      await tester.pump();

      await tester.tap(find.byType(BackButton));
      await settle(tester);
      expect(find.text(ar.kgHomeUnsavedTitle), findsOneWidget);
      expect(find.byType(KgAssessmentScreen), findsOneWidget); // still here
      await tester.tap(find.byKey(const ValueKey('kg_assess_discard')));
      await settle(tester, 10);
      expect(find.byType(KgAssessmentScreen), findsNothing);
      expect(client.assessmentBodies, isEmpty);
    });

    testWidgets('at 200% text the choices wrap instead of overflowing', (tester) async {
      await pumpKg(tester, const KgAssessmentScreen(childId: kChildId, weekId: kKgWeekId),
          client: FakeKgClient()..weeks[kKgWeekId] = kgWeekJson(marks: {'kg1-w04-a1': 'mastered'}),
          textScale: 2.0, phone: const Size(360, 740));
      await settle(tester);
      expect(tester.takeException(), isNull);
      final list = find.byType(Scrollable).first;
      for (var i = 0; i < 10; i++) {
        await tester.drag(list, const Offset(0, -400));
        await tester.pump();
        expect(tester.takeException(), isNull, reason: 'after scroll $i');
      }
    });
  });

  group('readiness', () {
    testWidgets('outcomes by strand with state and counts; citations only behind «عن المعايير»', (tester) async {
      await pumpKg(tester, const KgReadinessScreen(childId: kChildId), client: FakeKgClient());
      await settle(tester);
      expect(find.text(ar.kgHomeReadinessTitle), findsOneWidget);
      expect(find.text(kKgDisclaimer), findsOneWidget);
      expect(find.text(ar.kgHomeReadinessIntro), findsOneWidget);
      // How many outcomes sit in each state.
      expect(find.text(ar.kgHomeCountLabel(ar.kgHomeStateUnrated, 1)), findsOneWidget);
      expect(find.text(ar.kgHomeCountLabel(ar.kgHomeStateMostly, 1)), findsOneWidget);
      expect(find.text(ar.kgHomeCountLabel(ar.kgHomeStateMastered, 0)), findsOneWidget);
      expect(find.text(ar.kgHomeCountLabel(ar.kgHomeStateOtherLevel, 1)), findsOneWidget);

      final quran = find.byKey(const ValueKey('kg_readiness_strand_quran'));
      await scrollTo(tester, quran);
      expect(find.descendant(of: quran, matching: find.text('القرآن')), findsOneWidget);
      expect(find.descendant(of: quran, matching: find.text(ar.kgHomeStateInProgress)), findsOneWidget);
      await scrollTo(tester, find.text(ar.kgHomeItemCounts(3, 1, 0, 24)));
      // The parent sees what the child does — not a research note on the tile.
      expect(find.text('منهج روضة البيت'), findsNothing);

      final arabic = find.byKey(const ValueKey('kg_readiness_strand_arabic'));
      await scrollTo(tester, find.text('يسمّي الحروف الثمانية والعشرين وينطق أصواتها.'));
      // Nobody rated it: it says so, in words.
      expect(find.descendant(of: arabic, matching: find.text(ar.kgHomeStateUnrated)), findsOneWidget);
      expect(find.text('يطابق مؤشر نهاية الروضة في القراءة التأسيسية.'), findsNothing);
      await scrollTo(tester, find.text('يذكر أول صوت في كلمة يسمعها.'));
      expect(find.descendant(of: arabic, matching: find.text(ar.kgHomeStateMostly)), findsOneWidget);
      // An outcome taught in a level this family has not worked in: said so,
      // with no «لم يُقيَّم بعد» count of items nobody asked them to rate.
      await scrollTo(tester, find.text('يقرأ كلمات مشكولة فيها مدّ وسكون.'));
      expect(find.descendant(of: arabic, matching: find.text(ar.kgHomeStateOtherLevel)), findsOneWidget);
      expect(find.text(ar.kgHomeItemCounts(0, 0, 0, 0)), findsNothing);

      // Where the outcomes came from sits folded at the end.
      final about = find.byKey(const ValueKey('kg_readiness_standards'));
      await scrollTo(tester, about);
      expect(find.text('• لغتي — الصف الأول'), findsNothing);
      await tester.tap(find.text(ar.kgHomeAboutStandards));
      await settle(tester);
      expect(find.text('• لغتي — الصف الأول'), findsOneWidget);
      expect(find.text('• Common Core — القراءة التأسيسية للروضة'), findsOneWidget);
      expect(find.text('• منهج روضة البيت'), findsNothing);
      expectNoVerdicts(tester);
      expect(tester.takeException(), isNull);
    });

    testWidgets('at 200% text nothing overflows', (tester) async {
      await pumpKg(tester, const KgReadinessScreen(childId: kChildId),
          client: FakeKgClient(), textScale: 2.0, phone: const Size(360, 740));
      await settle(tester);
      final list = find.byType(Scrollable).first;
      for (var i = 0; i < 12; i++) {
        expect(tester.takeException(), isNull, reason: 'before scroll $i');
        await tester.drag(list, const Offset(0, -400));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('the first screen at 200% text', () {
    for (final enrolled in const [true, false]) {
      testWidgets('nothing overflows (${enrolled ? 'started' : 'choosing a level'})', (tester) async {
        final client = FakeKgClient()..overview = kgOverviewJson(level: enrolled ? 1 : null);
        await pumpKg(tester, const KgHomeScreen(childId: kChildId),
            client: client, textScale: 2.0, phone: const Size(360, 740));
        await settle(tester);
        final list = find.byType(Scrollable).first;
        for (var i = 0; i < 16; i++) {
          expect(tester.takeException(), isNull, reason: 'before scroll $i');
          await tester.drag(list, const Offset(0, -400));
          await tester.pump();
        }
        expect(tester.takeException(), isNull);
      });
    }
  });
}
