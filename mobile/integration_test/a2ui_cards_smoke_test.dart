import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:almorabbi/features/a2ui/a2ui_protocol.dart';
import 'package:almorabbi/l10n/app_localizations.dart';
import 'package:almorabbi/models/api_models.dart';
import 'package:almorabbi/state/chat_notifier.dart';
import 'package:almorabbi/theme/app_colors.dart';
import 'package:almorabbi/theme/app_palette.dart';
import 'package:almorabbi/widgets/message_bubble.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('A2UI 1.0 Noor Paper-Cut cards light & dark visual smoke', (
    WidgetTester tester,
  ) async {
    final planAndSurahMsg = ChatMessageUI(
      id: 'm1',
      role: 'assistant',
      content: 'إليك خطة عملية هادئة مع بطاقة تسميع مباشرة لسورة الإخلاص:',
      reply: AssistantReply.fromJson({
        'reply_text': 'إليك خطة عملية هادئة مع بطاقة تسميع مباشرة لسورة الإخلاص:',
        'domain': 'quran',
        'severity': 'خفيف',
        'needs_human_review': false,
        'escalation_target': null,
        'mode': 'llm_generated',
        'session_id': 's1',
      }),
      a2uiMessages: [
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
                'title': 'خطة مراجعة المساء',
                'subtitle': 'أشّر على ما أنجزتماه ثم شارك التقدّم',
                'steps': [
                  'الاستماع للآيات مرة واحدة بتأنٍّ',
                  'تسميع الآيات ٤ مرات بصوت هادئ',
                  'مكافأة لفظية دافئة على المحاولة',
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
                'tip': 'ابدأ التسميع الأوفلاين على الجهاز بدون رفع أي صوت.',
              },
            },
          },
        },
      ],
    );

    final comparisonAndKgMsg = ChatMessageUI(
      id: 'm2',
      role: 'assistant',
      content: 'بدلًا من الضغط، جرّب التحويل اللطيف ونشاط روضة البيت:',
      reply: AssistantReply.fromJson({
        'reply_text': 'بدلًا من الضغط، جرّب التحويل اللطيف ونشاط روضة البيت:',
        'domain': 'kg_home',
        'severity': 'خفيف',
        'needs_human_review': false,
        'escalation_target': null,
        'mode': 'llm_generated',
        'session_id': 's1',
      }),
      a2uiMessages: [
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
                'title': 'مقارنة سريعة: بدلًا من ← جرّب',
                'ageLabel': '٣–٥ سنوات',
                'rows': [
                  {
                    'avoid': 'الأمر المباشر بصوت مرتفع',
                    'tryInstead': 'النزول لمستوى العين والاختيار',
                  },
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
                'title': 'بطاقة نشاط عملي — روضة البيت',
                'ageLabel': '٣–٦ سنوات',
                'duration': '١٠ دقائق',
                'steps': [
                  'ترتيب الأشكال الخشبية من الأصغر للأكبر',
                  'ذكر اسم كل شكل ولون مع التشجيع الهادئ',
                ],
              },
            },
          },
        },
      ],
    );

    final boundary1 = GlobalKey();
    Widget buildHarness(ChatMessageUI msg, AppPalette palette, GlobalKey key) {
      AppPalette.current = palette;
      return MaterialApp(
        debugShowCheckedModeBanner: false,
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
        home: RepaintBoundary(
          key: key,
          child: Scaffold(
            backgroundColor: palette.background,
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: MessageBubble(
                  message: msg,
                  onA2uiAction: (_) {},
                  onOpenTasmee: (_, _, _, _) {},
                ),
              ),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(
      buildHarness(planAndSurahMsg, AppPalette.light, boundary1),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('a2ui-plan-step-0')));
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
    final planLightPng = await _capturePng(tester, boundary1);

    final boundary2 = GlobalKey();
    await tester.pumpWidget(
      buildHarness(planAndSurahMsg, AppPalette.dark, boundary2),
    );
    await tester.pumpAndSettle();
    final planDarkPng = await _capturePng(tester, boundary2);

    final boundary3 = GlobalKey();
    await tester.pumpWidget(
      buildHarness(comparisonAndKgMsg, AppPalette.light, boundary3),
    );
    await tester.pumpAndSettle();
    final compLightPng = await _capturePng(tester, boundary3);

    final boundary4 = GlobalKey();
    await tester.pumpWidget(
      buildHarness(comparisonAndKgMsg, AppPalette.dark, boundary4),
    );
    await tester.pumpAndSettle();
    final compDarkPng = await _capturePng(tester, boundary4);

    binding.reportData = {
      'screenshots': {
        'a2ui_plan_surah_light.png': base64Encode(planLightPng),
        'a2ui_plan_surah_dark.png': base64Encode(planDarkPng),
        'a2ui_comparison_kg_light.png': base64Encode(compLightPng),
        'a2ui_comparison_kg_dark.png': base64Encode(compDarkPng),
      },
    };
  });
}

Future<Uint8List> _capturePng(WidgetTester tester, GlobalKey key) async {
  await tester.pump();
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final bytes = await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final bd = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bd!.buffer.asUint8List();
  });
  expect(bytes, isNotNull);
  expect(bytes!.length, greaterThan(5000));
  return bytes;
}
