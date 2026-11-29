// «روضة البيت» — the compact day («يوم مضغوط») and the per-segment ticks.
//
// What these pin: the compact day is three segments of the day's own card,
// offered as a way to keep the day; marking it tells the server it was
// compact and counts as the day done; a server that sends no compact plan
// shows the card exactly as before; and nothing here says a short day is a
// lesser one.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:almorabbi/api/tg_client.dart';
import 'package:almorabbi/features/kg_home/data/kg_home_models.dart';
import 'package:almorabbi/features/kg_home/screens/kg_day_screen.dart';

import 'kg_home_support.dart';

/// The fake server, plus the two calls this file is about.
class _Client extends FakeKgClient {
  _Client({Map<String, dynamic>? compact}) {
    if (compact != null) weeks[kKgWeekId]!['compact'] = compact;
  }

  Map<String, dynamic> get _progress => weeks[kKgWeekId]!['progress'] as Map<String, dynamic>;

  @override
  Future<Map<String, dynamic>> markKgHomeDayCompact(int childId, String weekId, int day) async {
    calls.add('kg:day_done_compact:$weekId:$day');
    if (dayError != null) throw dayError!;
    final days = {...(_progress['days_done'] as List).cast<int>(), day}.toList()..sort();
    final compact = {...((_progress['compact_days'] as List?) ?? const []).cast<int>(), day}.toList()..sort();
    _progress['days_done'] = days;
    _progress['compact_days'] = compact;
    return {'week_id': weekId, 'days_done': days, 'complete': days.length >= 5, 'compact_days': compact};
  }
}

/// Day 1 of the fixture week is quran, faith, arabic, math and one more.
const _plan = {
  '1': {'segments': [0, 1, 2], 'minutes': 16},
  '5': {'segments': [0, 1], 'minutes': 10},
};

class _Storage implements FlutterSecureStorage {
  final Map<String, String> store = {
    'tg_device_id': 'device-1',
    'tg_session_id': 'session-1',
    'tg_token': 'token-1',
  };

  @override
  Future<String?> read({required String key, Object? iOptions, Object? aOptions, Object? lOptions, Object? webOptions, Object? mOptions, Object? wOptions}) async =>
      store[key];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<String> _texts(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(find.byType(Text))) t.data ?? t.textSpan?.toPlainText() ?? '',
];

/// Words this programme never says about a child or a day.
final _verdicts = RegExp(
  r'%|٪|fail|missed|behind|score|grade\b|incomplete|راسب|رسب|فشل|ضعيف|درجة|علامتك|متأخر|فاتك|ناقص|لم تكمل',
  caseSensitive: false,
);

void _expectNoVerdicts(WidgetTester tester) {
  for (final text in _texts(tester)) {
    expect(_verdicts.hasMatch(text), isFalse, reason: 'on screen: "$text"');
  }
}

const _tall = Size(400, 6000);

int _cards(WidgetTester tester) => tester
    .widgetList(find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('kg_segment_')))
    .length;

void main() {
  final ar = kgL10n();
  final en = kgL10n('en');

  group('the compact day — wire and model', () {
    test('the week says which of the card\'s own segments make the compact day', () {
      final json = kgWeekJson();
      json['compact'] = _plan;
      (json['progress'] as Map)['compact_days'] = [1];
      final v = KgWeekView.fromJson(json);
      expect(v.compact.keys, [1, 5]);
      expect(v.compact[1]!.segments, [0, 1, 2]);
      expect(v.compact[1]!.minutes, 16);
      expect(v.compactDays, [1]);

      final card = v.week.dayOf(1)!;
      expect([for (final s in card.segments) s.index], [0, 1, 2, 3, 4]);
      final short = card.only(v.compact[1]!.segments, minutes: v.compact[1]!.minutes);
      expect(short.day, 1);
      expect(short.minutes, 16);
      expect([for (final s in short.segments) s.strand], [KgStrand.quran, KgStrand.faith, KgStrand.arabic]);
      // A segment keeps its place in the card when only some are shown.
      expect([for (final s in short.segments) s.index], [0, 1, 2]);
    });

    test('a server with no compact plan, or a broken one, means the full card', () {
      expect(KgWeekView.fromJson(kgWeekJson()).compact, isEmpty);
      expect(KgWeekView.fromJson(kgWeekJson()).compactDays, isEmpty);
      final json = kgWeekJson();
      json['compact'] = {'1': 'soon', 'x': {'segments': [0]}, '2': {'segments': <int>[]}, '3': {'segments': [0, 'two', 2]}};
      final v = KgWeekView.fromJson(json);
      expect(v.compact.keys, [3]);
      expect(v.compact[3]!.segments, [0, 2]);
      expect(KgDayResult.fromJson(const {'days_done': [1, 2], 'compact_days': [2]}).compactDays, [2]);
      expect(KgDayResult.fromJson(const {'days_done': [1]}).compactDays, isEmpty);
    });

    test('marking the compact day is the same call with mode: compact', () async {
      final sent = <http.Request>[];
      final client = TgClient.forTesting(
        baseUrl: 'http://api.test',
        httpClient: MockClient((req) async {
          sent.add(req);
          return http.Response(jsonEncode({'days_done': [3], 'compact_days': [3]}), 200,
              headers: {'content-type': 'application/json'});
        }),
        storage: _Storage(),
      );
      await client.markKgHomeDayCompact(7, 'kg1-w04', 3);
      await client.markKgHomeDay(7, 'kg1-w04', 4);
      expect([for (final r in sent) '${r.method} ${r.url.path}'], [
        'POST /api/children/7/kg-home/weeks/kg1-w04/days/3',
        'POST /api/children/7/kg-home/weeks/kg1-w04/days/4',
      ]);
      expect(jsonDecode(sent[0].body), {'mode': 'compact'});
      expect(sent[1].body, isEmpty); // the full day is what it always was
      expect(sent[0].headers['Authorization'], 'Bearer token-1');
    });
  });

  group('the compact day — the day card', () {
    testWidgets('a server that offers none: the card as before, no switch', (tester) async {
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1), client: _Client());
      await settle(tester);
      expect(find.byKey(const ValueKey('kg_day_mode_compact')), findsNothing);
      expect(find.text(ar.kgHomeDayCompact), findsNothing);
      expect(find.byKey(const ValueKey('kg_segment_0')), findsOneWidget);
    });

    testWidgets('a day the plan does not cover has no switch', (tester) async {
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 2), client: _Client(compact: _plan));
      await settle(tester);
      expect(find.byKey(const ValueKey('kg_day_mode_compact')), findsNothing);
    });

    testWidgets('full by default; compact shows three segments of the same card and its minutes', (tester) async {
      // A viewport tall enough to build the whole card: "not found" must mean
      // "not on the card", never "not scrolled to yet".
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
          client: _Client(compact: _plan), phone: _tall);
      await settle(tester);
      expect(_cards(tester), 5);
      final full = find.byKey(const ValueKey('kg_day_mode_full'));
      final compact = find.byKey(const ValueKey('kg_day_mode_compact'));
      expect(tester.widget<ChoiceChip>(full).selected, isTrue);
      expect(tester.widget<ChoiceChip>(compact).selected, isFalse);
      expect(find.byKey(const ValueKey('kg_day_compact_hint')), findsNothing);
      expect(find.text(ar.kgHomeStrandMath, skipOffstage: false), findsOneWidget);

      await tester.tap(compact);
      await settle(tester);
      expect(tester.widget<ChoiceChip>(compact).selected, isTrue);
      expect(find.text(ar.kgHomeCompactHint), findsOneWidget);
      expect(find.text(ar.kgHomeMinutes(16)), findsOneWidget);
      // Qur'an, the story, Arabic — and not maths or the fifth segment.
      expect(find.text(ar.kgHomeStrandQuran, skipOffstage: false), findsOneWidget);
      expect(find.text(ar.kgHomeStrandFaith, skipOffstage: false), findsOneWidget);
      expect(find.text(ar.kgHomeStrandArabic, skipOffstage: false), findsOneWidget);
      expect(find.text(ar.kgHomeStrandMath, skipOffstage: false), findsNothing);
      expect(_cards(tester), 3);
      _expectNoVerdicts(tester);

      // And back: nothing was lost.
      await tester.tap(full);
      await settle(tester);
      expect(find.text(ar.kgHomeStrandMath, skipOffstage: false), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_day_compact_hint')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('«أتممنا جلسة اليوم» on the compact day tells the server it was compact — and the day is done', (tester) async {
      final client = _Client(compact: _plan);
      (client.weeks[kKgWeekId]!['progress'] as Map)['days_done'] = <int>[];
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1), client: client);
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('kg_day_mode_compact')));
      await settle(tester);
      final done = find.byKey(const ValueKey('kg_day_done'));
      await scrollTo(tester, done);
      await tester.tap(done);
      await settle(tester);
      expect(client.kgCalls.where((c) => c.startsWith('kg:day_done')), ['kg:day_done_compact:$kKgWeekId:1']);
      await scrollTo(tester, find.byKey(const ValueKey('kg_day_done_line')));
      expect(find.text(ar.kgHomeDoneLine), findsOneWidget); // the same words as a full day
      _expectNoVerdicts(tester);
    });

    testWidgets('the full day still sends the plain call', (tester) async {
      final client = _Client(compact: _plan);
      (client.weeks[kKgWeekId]!['progress'] as Map)['days_done'] = <int>[];
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1), client: client);
      await settle(tester);
      final done = find.byKey(const ValueKey('kg_day_done'));
      await scrollTo(tester, done);
      await tester.tap(done);
      await settle(tester);
      expect(client.kgCalls.where((c) => c.startsWith('kg:day_done')), ['kg:day_done:$kKgWeekId:1']);
    });

    testWidgets('a day that was done compact opens compact', (tester) async {
      final client = _Client(compact: _plan);
      (client.weeks[kKgWeekId]!['progress'] as Map)['compact_days'] = [1];
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1), client: client, phone: _tall);
      await settle(tester);
      expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('kg_day_mode_compact'))).selected, isTrue);
      expect(_cards(tester), 3);
      expect(find.text(ar.kgHomeStrandMath, skipOffstage: false), findsNothing);
    });

    testWidgets('in English, at large text, the switch and its hint fit', (tester) async {
      await pumpKg(tester, const KgDayScreen(childId: kChildId, weekId: kKgWeekId, day: 1),
          client: _Client(compact: _plan), locale: const Locale('en'), textScale: 2.0, phone: const Size(320, 640));
      await settle(tester);
      expect(find.text(en.kgHomeDayFull), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kg_day_mode_compact')));
      await settle(tester);
      expect(find.text(en.kgHomeCompactHint), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
