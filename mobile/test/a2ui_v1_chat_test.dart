import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:almorabbi/api/tg_client.dart';
import 'package:almorabbi/features/a2ui/a2ui_protocol.dart';
import 'package:almorabbi/features/a2ui/a2ui_surface_store.dart';
import 'package:almorabbi/features/a2ui/a2ui_surface_view.dart';
import 'package:almorabbi/l10n/app_localizations.dart';
import 'package:almorabbi/models/api_models.dart';
import 'package:almorabbi/state/chat_notifier.dart';
import 'package:almorabbi/theme/app_colors.dart';
import 'package:almorabbi/theme/app_palette.dart';
import 'package:almorabbi/widgets/message_bubble.dart';

class _MemStorage implements FlutterSecureStorage {
  final Map<String, String> _store = {};
  @override
  Future<String?> read({
    required String key,
    Object? aOptions,
    Object? iOptions,
    Object? lOptions,
    Object? webOptions,
    Object? mOptions,
    Object? wOptions,
  }) async => _store[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    Object? aOptions,
    Object? iOptions,
    Object? lOptions,
    Object? webOptions,
    Object? mOptions,
    Object? wOptions,
  }) async {
    if (value == null) {
      _store.remove(key);
    } else {
      _store[key] = value;
    }
  }

  @override
  Future<void> delete({
    required String key,
    Object? aOptions,
    Object? iOptions,
    Object? lOptions,
    Object? webOptions,
    Object? mOptions,
    Object? wOptions,
  }) async => _store.remove(key);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _A2uiMockHttpClient extends http.BaseClient {
  final List<Map<String, dynamic>> capturedBodies = [];
  final List<Map<String, String>> capturedHeaders = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path == '/api/chat/sessions') {
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(jsonEncode({'session_id': 's-a2ui', 'token': 'tok-1'})),
        ),
        201,
        headers: {'content-type': 'application/json'},
      );
    }

    if (request is http.Request) {
      capturedHeaders.add(Map<String, String>.from(request.headers));
      capturedBodies.add(
        Map<String, dynamic>.from(jsonDecode(request.body) as Map),
      );
    }

    final a2uiSurface = {
      'version': '1.0',
      'createSurface': {
        'surfaceId': 'plan_surface',
        'catalogId': kAlmorabbiA2uiCatalogId,
        'components': [
          {
            'id': 'plan_card_root',
            'component': 'ActionablePlanCard',
            'props': {
              'title': {'@path': '/plan/title'},
              'subtitle': {'@path': '/plan/subtitle'},
              'steps': {'@path': '/plan/steps'},
              'checked': {'@path': '/plan/checked'},
            },
          },
        ],
        'dataModel': {
          'plan': {
            'title': 'خطة روتين النوم',
            'subtitle': 'أشّر على الخطوات المنجزة',
            'steps': ['إطفاء الشاشات قبل النوم', 'قراءة قصة قصيرة هادئة'],
            'checked': [false, false],
          },
        },
        'sendDataModel': true,
      },
    };

    final replyJson = {
      'reply_text': 'هذه خطة هادئة قبل النوم.',
      'domain': 'sleep',
      'severity': 'خفيف',
      'needs_human_review': false,
      'escalation_target': null,
      'mode': 'llm_generated',
      'session_id': 's-a2ui',
      'metadata': {
        'a2ui': [a2uiSurface],
      },
    };

    final sse = StringBuffer()
      ..writeln('event: token')
      ..writeln('data: ${jsonEncode({'delta': 'هذه خطة هادئة قبل النوم.'})}')
      ..writeln()
      ..writeln('event: a2ui')
      ..writeln('data: ${jsonEncode(a2uiSurface)}')
      ..writeln()
      ..writeln('event: done')
      ..writeln('data: ${jsonEncode(replyJson)}')
      ..writeln();

    return http.StreamedResponse(
      Stream.value(utf8.encode(sse.toString())),
      200,
      headers: {'content-type': 'text/event-stream; charset=utf-8'},
    );
  }
}

Widget _host(Widget child, {AppPalette palette = AppPalette.light}) {
  return MaterialApp(
    locale: const Locale('ar'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: ThemeData(
      brightness: palette.brightness,
      extensions: [AppColors(palette)],
    ),
    home: Scaffold(
      backgroundColor: palette.background,
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: child,
      ),
    ),
  );
}

List<Map<String, dynamic>> _sampleAllCards() => [
  {
    'version': '1.0',
    'createSurface': {
      'surfaceId': 'plan_surface',
      'catalogId': kAlmorabbiA2uiCatalogId,
      'components': [
        {
          'id': 'plan_card_root',
          'component': 'ActionablePlanCard',
          'props': {
            'title': {'@path': '/plan/title'},
            'subtitle': {'@path': '/plan/subtitle'},
            'steps': {'@path': '/plan/steps'},
            'checked': {'@path': '/plan/checked'},
          },
        },
      ],
      'dataModel': {
        'plan': {
          'title': 'خطة تهدئة نوبة الغضب',
          'subtitle': 'خطوات عملية لطيفة',
          'steps': [
            'النزول لمستوى نظر الطفل بهدوء',
            'تسمية الشعور بجملة قصيرة',
            'عرض خيارين آمنين فقط',
          ],
          'checked': [false, false, false],
        },
      },
    },
  },
  {
    'version': '1.0',
    'createSurface': {
      'surfaceId': 'surah_practice_112',
      'catalogId': kAlmorabbiA2uiCatalogId,
      'components': [
        {
          'id': 'surah_card_root',
          'component': 'SurahPracticeCard',
          'props': {
            'surah': {'@path': '/practice/surah'},
            'surahNameAr': {'@path': '/practice/surahNameAr'},
            'surahNameEn': {'@path': '/practice/surahNameEn'},
            'fromAyah': {'@path': '/practice/fromAyah'},
            'toAyah': {'@path': '/practice/toAyah'},
            'mode': {'@path': '/practice/mode'},
            'tip': {'@path': '/practice/tip'},
          },
        },
      ],
      'dataModel': {
        'practice': {
          'surah': 112,
          'surahNameAr': 'الإخلاص',
          'surahNameEn': 'Al-Ikhlas',
          'fromAyah': 1,
          'toAyah': 4,
          'mode': 'baraemKg',
          'tip': 'تلاوة هادئة أوفلاين بدون رفع أي صوت.',
        },
      },
    },
  },
  {
    'version': '1.0',
    'createSurface': {
      'surfaceId': 'comparison_surface',
      'catalogId': kAlmorabbiA2uiCatalogId,
      'components': [
        {
          'id': 'comparison_card_root',
          'component': 'ComparisonActivityCard',
          'props': {
            'variant': {'@path': '/card/variant'},
            'title': {'@path': '/card/title'},
            'ageLabel': {'@path': '/card/ageLabel'},
            'rows': {'@path': '/card/rows'},
          },
        },
      ],
      'dataModel': {
        'card': {
          'variant': 'comparison',
          'title': 'بدلًا من ← جرّب',
          'ageLabel': '٣–٥ سنوات',
          'rows': [
            {'avoid': 'الصراخ وقت العناد', 'tryInstead': 'خفض الصوت والاقتراب'},
          ],
        },
      },
    },
  },
  {
    'version': '1.0',
    'createSurface': {
      'surfaceId': 'kg_surface',
      'catalogId': kAlmorabbiA2uiCatalogId,
      'components': [
        {
          'id': 'kg_activity_card_root',
          'component': 'ComparisonActivityCard',
          'props': {
            'variant': {'@path': '/card/variant'},
            'title': {'@path': '/card/title'},
            'ageLabel': {'@path': '/card/ageLabel'},
            'duration': {'@path': '/card/duration'},
            'steps': {'@path': '/card/steps'},
          },
        },
      ],
      'dataModel': {
        'card': {
          'variant': 'kg_activity',
          'title': 'نشاط فرز الألوان — روضة البيت',
          'ageLabel': '٣–٤ سنوات',
          'duration': '١٠ دقائق',
          'steps': ['فرز المكعبات حسب اللون', 'عدّ القطع مع الطفل بصوت لطيف'],
        },
      },
    },
  },
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppPalette.current = AppPalette.light;
  });

  tearDown(() => AppPalette.current = AppPalette.light);

  group('A2UI 1.0 protocol & store', () {
    test('rejects invalid version, catalogId, bad cast types, and non-allowlisted components', () {
      expect(
        A2uiMessage.tryParse({
          'version': '0.9',
          'createSurface': {'surfaceId': 's1', 'components': []},
        }),
        isNull,
      );

      expect(
        A2uiMessage.tryParse({
          'version': '1.0',
          'createSurface': {
            'surfaceId': 's1',
            'catalogId': 'https://evil.example/catalog',
            'components': [],
          },
        }),
        isNull,
      );

      expect(
        A2uiMessage.tryParse({
          'version': '1.0',
          'createSurface': {
            'surfaceId': 's1',
            'catalogId': 123,
            'sendDataModel': 'yes',
            'components': [],
          },
        }),
        isNull,
      );

      final nonBoolSend = A2uiMessage.tryParse({
        'version': '1.0',
        'createSurface': {
          'surfaceId': 's2',
          'catalogId': kAlmorabbiA2uiCatalogId,
          'sendDataModel': 'not_a_bool',
          'components': [
            {'id': 'evil', 'component': 'ScriptRunner', 'props': {}},
            {'id': 'ok', 'component': 'SurahPracticeCard', 'props': {}},
          ],
          'dataModel': {},
        },
      });
      expect(nonBoolSend, isA<A2uiCreateSurface>());
      final cs = nonBoolSend! as A2uiCreateSurface;
      expect(cs.sendDataModel, isTrue);
      expect(cs.components.map((c) => c.id).toList(), ['ok']);
    });

    test('distinguishes RFC 6901 empty-string root from slash key', () {
      final doc = <String, dynamic>{'': 'slashVal', 'a': 1};
      expect(resolveJsonPointer(doc, ''), doc);
      expect(resolveJsonPointer(doc, '/'), 'slashVal');
      final updated = setJsonPointer(doc, '/', 'newSlash');
      expect(updated[''], 'newSlash');
      expect(updated['a'], 1);
    });

    test('updates dataModel via JSON Pointer and deletes surface', () {
      final store = A2uiSurfaceStore();
      store.applyRawMessages(_sampleAllCards());
      expect(store.surfaces.length, 4);

      store.apply(
        const A2uiUpdateDataModel(
          surfaceId: 'plan_surface',
          path: '/plan/checked/1',
          value: true,
        ),
      );
      final updated = store.surface('plan_surface')!;
      expect(
        resolveJsonPointer(updated.dataModel, '/plan/checked/1'),
        isTrue,
      );

      store.apply(const A2uiDeleteSurface(surfaceId: 'kg_surface'));
      expect(store.surface('kg_surface'), isNull);
    });
  });

  group('Noor A2UI catalog widgets (light & dark)', () {
    testWidgets(
      'renders all 3 cards, toggles plan steps, dispatches action & launches Tasmee',
      (tester) async {
        A2uiActionEnvelope? sentAction;
        (int, int, int, String)? openedTasmee;

        await tester.pumpWidget(
          _host(
            A2uiSurfaceView(
              rawMessages: _sampleAllCards(),
              onAction: (env) => sentAction = env,
              onOpenTasmee: (s, f, t, m) => openedTasmee = (s, f, t, m),
            ),
            palette: AppPalette.light,
          ),
        );

        expect(find.text('0 / 3'), findsOneWidget);
        expect(find.text('الإخلاص'), findsOneWidget);
        expect(find.text('بدلًا من ← جرّب'), findsOneWidget);
        expect(find.text('نشاط فرز الألوان — روضة البيت'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('a2ui-plan-step-1')));
        await tester.pump();
        expect(find.text('1 / 3'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('a2ui-plan-submit')));
        await tester.pump();
        expect(sentAction, isNotNull);
        expect(sentAction!.name, 'plan_progress_submit');
        expect(sentAction!.context['checked'], [false, true, false]);

        await tester.tap(find.byKey(const ValueKey('a2ui-surah-start-112')));
        await tester.pump();
        expect(openedTasmee, (112, 1, 4, 'baraemKg'));
      },
    );

    testWidgets('renders cleanly in dark palette with WCAG AA tokens', (
      tester,
    ) async {
      AppPalette.current = AppPalette.dark;
      await tester.pumpWidget(
        _host(
          A2uiSurfaceView(
            rawMessages: _sampleAllCards(),
            onAction: (_) {},
            onOpenTasmee: (_, _, _, _) {},
          ),
          palette: AppPalette.dark,
        ),
      );
      expect(find.byKey(const ValueKey('a2ui-plan-plan_surface')), findsOneWidget);
      expect(find.byKey(const ValueKey('a2ui-surah-112')), findsOneWidget);
    });
  });

  group('ChatNotifier + MessageBubble A2UI round-trip', () {
    testWidgets('receives SSE a2ui event and sends action back with headers', (
      tester,
    ) async {
      final client = _A2uiMockHttpClient();
      final tg = TgClient.forTesting(
        baseUrl: 'http://localhost',
        httpClient: client,
        storage: _MemStorage(),
      );
      final notifier = ChatNotifier(tg);

      await tester.runAsync(notifier.bootstrap);
      await tester.runAsync(() => notifier.sendMessage('ابني لا ينام بسهولة'));

      expect(client.capturedHeaders.first['X-A2UI-Version'], '1.0');
      expect(client.capturedBodies.first['supports_a2ui'], isTrue);
      final assistantMsg = notifier.state.messages.last;
      expect(assistantMsg.a2uiMessages.length, 1);

      await tester.pumpWidget(
        _host(
          MessageBubble(
            message: assistantMsg,
            onA2uiAction: notifier.sendA2uiAction,
          ),
        ),
      );

      expect(find.byKey(const ValueKey('a2ui-plan-plan_surface')), findsOneWidget);

      await tester.runAsync(() async {
        await notifier.sendA2uiAction(
          A2uiActionEnvelope(
            name: 'plan_progress_submit',
            surfaceId: 'plan_surface',
            sourceComponentId: 'plan_card_root',
            timestamp: DateTime.utc(2026, 12, 6),
            context: const {
              'steps': ['أ', 'ب'],
              'checked': [true, false],
            },
            userMessage: 'أتممت الخطوة الأولى',
          ),
        );
      });

      expect(client.capturedBodies.length, 2);
      expect(
        client.capturedBodies.last['a2ui_action']['action']['name'],
        'plan_progress_submit',
      );
    });
  });

  group('Mobile safety suppression for A2UI surfaces', () {
    testWidgets(
      'suppresses A2UI cards on emergency, banned, human-review, unsafe wire modes, and message errors',
      (tester) async {
        final cards = _sampleAllCards().take(1).toList();
        final unsafeReplies = [
          AssistantReply.fromJson({
            'reply_text': 'حالة طارئة',
            'domain': 'medical',
            'severity': 'طارئ',
            'needs_human_review': false,
            'escalation_target': 'emergency_services',
            'mode': 'emergency',
            'session_id': 's1',
          }),
          AssistantReply.fromJson({
            'reply_text': 'طوارئ بالشدة فقط',
            'domain': 'medical',
            'severity': 'طارئ',
            'needs_human_review': false,
            'escalation_target': null,
            'mode': 'llm_generated',
            'session_id': 's1',
          }),
          AssistantReply.fromJson({
            'reply_text': 'موضوع محظور',
            'domain': 'general',
            'severity': 'خفيف',
            'needs_human_review': false,
            'escalation_target': null,
            'mode': 'banned',
            'session_id': 's1',
          }),
          AssistantReply.fromJson({
            'reply_text': 'مراجعة بشرية',
            'domain': 'fiqh',
            'severity': 'خفيف',
            'needs_human_review': true,
            'escalation_target': null,
            'mode': 'llm_generated',
            'session_id': 's1',
          }),
          for (final unsafeMode in [
            'fiqh_guard',
            'refusal',
            'error',
            'conversational',
          ])
            AssistantReply.fromJson({
              'reply_text': 'رد محجوب',
              'domain': 'fiqh',
              'severity': 'خفيف',
              'needs_human_review': false,
              'escalation_target': null,
              'mode': unsafeMode,
              'session_id': 's1',
            }),
        ];

        for (final r in unsafeReplies) {
          expect(r.allowsA2ui, isFalse, reason: 'mode=${r.modeWire}');
          await tester.pumpWidget(
            _host(
              MessageBubble(
                message: ChatMessageUI(
                  id: 'u-${r.modeWire}',
                  role: 'assistant',
                  content: r.replyText,
                  reply: r,
                  a2uiMessages: cards,
                ),
              ),
            ),
          );
          expect(
            find.byKey(const ValueKey('a2ui-plan-plan_surface')),
            findsNothing,
            reason: 'Expected suppression for mode=${r.modeWire}',
          );
        }

        // Message error must suppress cards even without a terminal reply.
        await tester.pumpWidget(
          _host(
            MessageBubble(
              message: ChatMessageUI(
                id: 'err-turn',
                role: 'assistant',
                content: 'رد مقطوع',
                error: 'انقطع الاتصال',
                a2uiMessages: cards,
              ),
            ),
          ),
        );
        expect(find.byKey(const ValueKey('a2ui-plan-plan_surface')), findsNothing);
      },
    );

    testWidgets('ChatNotifier drops buffered SSE A2UI when terminal reply is unsafe', (
      tester,
    ) async {
      final sseClient = _UnsafeTerminalSseClient();
      final tg = TgClient.forTesting(
        baseUrl: 'http://localhost',
        httpClient: sseClient,
        storage: _MemStorage(),
      );
      final notifier = ChatNotifier(tg);
      await tester.runAsync(notifier.bootstrap);
      await tester.runAsync(() => notifier.sendMessage('سؤال فقهي دقيق'));

      final last = notifier.state.messages.last;
      expect(last.reply?.allowsA2ui, isFalse);
      expect(last.a2uiMessages, isEmpty);
    });
  });
}

class _UnsafeTerminalSseClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path == '/api/chat/sessions') {
      return http.StreamedResponse(
        Stream.value(
          utf8.encode(jsonEncode({'session_id': 's-safe', 'token': 'tok-safe'})),
        ),
        201,
        headers: {'content-type': 'application/json'},
      );
    }
    final sse = StringBuffer()
      ..writeln('event: a2ui')
      ..writeln(
        'data: ${jsonEncode({'version': '1.0', 'createSurface': {'surfaceId': 's1', 'catalogId': kAlmorabbiA2uiCatalogId, 'components': [], 'dataModel': {}}})}',
      )
      ..writeln()
      ..writeln('event: done')
      ..writeln(
        'data: ${jsonEncode({'reply_text': 'يُرجى الرجوع لأهل العلم.', 'domain': 'fiqh', 'severity': 'خفيف', 'needs_human_review': false, 'escalation_target': null, 'mode': 'fiqh_guard', 'session_id': 's-safe'})}',
      )
      ..writeln();
    return http.StreamedResponse(
      Stream.value(utf8.encode(sse.toString())),
      200,
      headers: {'content-type': 'text/event-stream; charset=utf-8'},
    );
  }
}
