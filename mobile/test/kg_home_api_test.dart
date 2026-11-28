// The «روضة البيت» wire (MOBILE_API §13) through the real TgClient.
//
// What these pin: each of the eight calls goes to its path with its method
// and the parent's Bearer token; the reads carry the UI language; the
// check-list body is `{"items": {...}}` with `null` for a cleared mark;
// "switched off" (404 `kg_home_disabled`, or a server that predates the
// feature) arrives as the typed KgHomeDisabledError while every other refusal
// keeps its code; and the printable sheets are addressed on the API host —
// never anywhere else.

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:almorabbi/api/tg_client.dart';
import 'package:almorabbi/features/kg_home/providers/kg_home_providers.dart';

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
  Future<void> write({required String key, required String? value, Object? iOptions, Object? aOptions, Object? lOptions, Object? webOptions, Object? mOptions, Object? wOptions}) async {
    if (value == null) {
      store.remove(key);
    } else {
      store[key] = value;
    }
  }

  @override
  Future<void> delete({required String key, Object? iOptions, Object? aOptions, Object? lOptions, Object? webOptions, Object? mOptions, Object? wOptions}) async =>
      store.remove(key);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late List<http.Request> sent;

  TgClient clientAnswering(
    http.Response Function(http.Request req) answer, {
    String baseUrl = 'http://api.test',
  }) {
    sent = [];
    final mock = MockClient((req) async {
      sent.add(req);
      return answer(req);
    });
    return TgClient.forTesting(baseUrl: baseUrl, httpClient: mock, storage: _Storage());
  }

  http.Response ok(Object body) => http.Response.bytes(utf8.encode(jsonEncode(body)), 200,
      headers: {'content-type': 'application/json; charset=utf-8'});

  http.Response refused(int status, Object detail) =>
      http.Response(jsonEncode({'detail': detail}), status);

  Future<Object?> errorOf(Future<Object?> call) =>
      call.then<Object?>((_) => null, onError: (Object e) => e);

  tearDown(() => TgClient.uiLanguage = null);

  test('the eight calls: method, path and the Bearer token', () async {
    final client = clientAnswering((_) => ok({}));
    await client.fetchKgHome(7);
    await client.setKgHomeLevel(7, 2);
    await client.leaveKgHome(7);
    await client.fetchKgHomeWeek(7, 'kg1-w04');
    await client.markKgHomeDay(7, 'kg1-w04', 3);
    await client.unmarkKgHomeDay(7, 'kg1-w04', 3);
    await client.saveKgHomeAssessment(7, 'kg1-w04', {'kg1-w04-a1': 'mastered'});
    await client.fetchKgHomeReadiness(7);
    expect([for (final r in sent) '${r.method} ${r.url.path}'], [
      'GET /api/children/7/kg-home',
      'PUT /api/children/7/kg-home/level',
      'DELETE /api/children/7/kg-home',
      'GET /api/children/7/kg-home/weeks/kg1-w04',
      'POST /api/children/7/kg-home/weeks/kg1-w04/days/3',
      'DELETE /api/children/7/kg-home/weeks/kg1-w04/days/3',
      'PUT /api/children/7/kg-home/weeks/kg1-w04/assessment',
      'GET /api/children/7/kg-home/readiness',
    ]);
    for (final r in sent) {
      expect(r.headers['Authorization'], 'Bearer token-1', reason: r.url.path);
    }
    expect(jsonDecode(sent[1].body), {'level': 2});
  });

  test('the reads carry the UI language; Arabic is the default', () async {
    final client = clientAnswering((_) => ok({}));
    await client.fetchKgHome(7);
    expect(sent.single.url.queryParameters.containsKey('lang'), isFalse);

    TgClient.uiLanguage = 'en';
    final english = clientAnswering((_) => ok({}));
    await english.fetchKgHome(7);
    await english.fetchKgHomeWeek(7, 'kg1-w04');
    await english.fetchKgHomeReadiness(7);
    for (final r in sent) {
      expect(r.url.queryParameters['lang'], 'en', reason: r.url.path);
    }
  });

  test('the check-list body: only the items given, null clears a mark', () async {
    final client = clientAnswering((_) => ok({'week_id': 'kg1-w04', 'assessment': {}}));
    await client.saveKgHomeAssessment(
        7, 'kg1-w04', {'kg1-w04-a2': 'not_yet', 'kg1-w04-a1': null});
    expect(jsonDecode(sent.single.body), {
      'items': {'kg1-w04-a2': 'not_yet', 'kg1-w04-a1': null},
    });
  });

  group('switched off', () {
    test('404 kg_home_disabled is the typed "feature off" state', () async {
      final client = clientAnswering((_) => refused(404, {'error': 'kg_home_disabled'}));
      for (final call in <Future<Object?> Function()>[
        () => client.fetchKgHome(7),
        () => client.fetchKgHomeWeek(7, 'kg1-w04'),
        () => client.markKgHomeDay(7, 'kg1-w04', 1),
        () => client.fetchKgHomeReadiness(7),
      ]) {
        final e = await errorOf(call());
        expect(e, isA<KgHomeDisabledError>());
        expect((e as KgHomeDisabledError).statusCode, 404);
        expect(e.code, 'kg_home_disabled');
        expect(kgHomeUnavailable(e), isTrue);
      }
    });

    test('a server that predates the feature reads the same way', () async {
      final client = clientAnswering((_) => refused(404, 'Not Found'));
      final e = await errorOf(client.fetchKgHome(7));
      expect(e, isA<KgHomeDisabledError>());
      expect(kgHomeUnavailable(e!), isTrue);
    });

    test('an unpublished programme file (503) is "not available" too', () async {
      final client = clientAnswering((_) => refused(503, {'error': 'program_unavailable'}));
      final e = await errorOf(client.fetchKgHome(7));
      expect(e, isNot(isA<KgHomeDisabledError>()));
      expect(kgHomeUnavailable(e!), isTrue);
    });
  });

  group('other refusals keep their code', () {
    test('409 not_enrolled, 404 week_not_found, 404 child_not_found', () async {
      for (final (status, code) in const [
        (409, 'not_enrolled'),
        (404, 'week_not_found'),
        (404, 'child_not_found'),
        (422, 'unknown_item'),
      ]) {
        final client = clientAnswering((_) => refused(status, {'error': code}));
        final e = await errorOf(client.markKgHomeDay(7, 'kg1-w04', 1));
        expect(e, isA<TgApiError>(), reason: code);
        expect(e, isNot(isA<KgHomeDisabledError>()), reason: code);
        expect((e as TgApiError).code, code);
        expect(e.statusCode, status);
        expect(kgHomeUnavailable(e), isFalse, reason: code);
      }
    });
  });

  group('the printable sheets', () {
    test('are addressed on the API host', () {
      final client = clientAnswering((_) => ok({}));
      expect(client.kgHomeWorksheetsUri('/print/kg/kg1-w04').toString(),
          'http://api.test/print/kg/kg1-w04');
      final slashed = clientAnswering((_) => ok({}), baseUrl: 'https://api.test/');
      expect(slashed.kgHomeWorksheetsUri('/print/kg/kg2-w36').toString(),
          'https://api.test/print/kg/kg2-w36');
    });

    test('nothing to print, or an address that is not ours: no link', () {
      final client = clientAnswering((_) => ok({}));
      expect(client.kgHomeWorksheetsUri(null), isNull); // a review week
      expect(client.kgHomeWorksheetsUri(''), isNull);
      expect(client.kgHomeWorksheetsUri('https://elsewhere.example/x'), isNull);
      expect(client.kgHomeWorksheetsUri('//elsewhere.example/x'), isNull);
      expect(client.kgHomeWorksheetsUri('print/kg/kg1-w04'), isNull);
    });
  });
}
