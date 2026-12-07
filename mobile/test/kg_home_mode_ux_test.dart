import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:almorabbi/api/tg_client.dart';
import 'package:almorabbi/core/app_closer.dart' show appChannel;
import 'package:almorabbi/core/app_routes.dart';
import 'package:almorabbi/core/kg_home_shortcut.dart';
import 'package:almorabbi/features/deeplink/deep_link_handler.dart';
import 'package:almorabbi/features/home/widgets/today_kg_home_card.dart';
import 'package:almorabbi/features/kg_home/providers/kg_home_providers.dart';
import 'package:almorabbi/features/kg_home/screens/kg_home_screen.dart';
import 'package:almorabbi/features/onboarding/data/onboarding_storage.dart';
import 'package:almorabbi/features/onboarding/providers/onboarding_providers.dart';
import 'package:almorabbi/features/program/providers/progress_providers.dart';
import 'package:almorabbi/features/routine/providers/child_mode_providers.dart';
import 'package:almorabbi/l10n/app_localizations.dart';
import 'package:almorabbi/main.dart' show appConfigProvider;
import 'package:almorabbi/models/api_models.dart';
import 'package:almorabbi/state/chat_notifier.dart';
import 'package:almorabbi/theme/app_theme.dart';

import 'kg_home_support.dart';

class _TestChildModeNotifier extends ChildModeNotifier {
  _TestChildModeNotifier(super.client);
  void activate() => state = state.copyWith(active: true, childId: kChildId);
  void deactivate() => state = state.copyWith(active: false);
}

class _ReferralRecorderClient extends FakeKgClient {
  final List<String> claimed = [];
  bool failSession = false;
  @override
  Future<SessionResponse> ensureSession() async {
    if (failSession) throw const TgApiError(null, 'offline');
    return const SessionResponse(sessionId: 's', token: 't');
  }
  @override
  Future<Map<String, dynamic>> claimReferral(String code) async {
    claimed.add(code);
    return {'ok': true};
  }
}

void main() {
  group('KG Home referrer & shortcut helpers', () {
    test('isKgHomeReferrerRaw detects KG/KE campaign codes and utm_content', () {
      expect(isKgHomeReferrerRaw('REF_KG01&UTM_SOURCE=KG_HOME'), isTrue);
      expect(isKgHomeReferrerRaw('ref_ke02&utm_content=kg_home'), isTrue);
      expect(isKgHomeReferrerRaw('UTM_CONTENT=KG%5FHOME'), isTrue);
      expect(isKgHomeReferrerRaw('REF_DA01&UTM_SOURCE=PREACHER_AR'), isFalse);
      expect(isKgHomeReferrerRaw(''), isFalse);
    });

    testWidgets('requestPinKgHomeShortcut forwards labels on almorabbi/app', (
      tester,
    ) async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(appChannel, (call) async {
            calls.add(call);
            if (call.method == 'pinKgHomeShortcut') return true;
            if (call.method == 'canPinKgHomeShortcut') return true;
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(appChannel, null),
      );

      expect(await canPinKgHomeShortcut(), isTrue);
      final pinned = await requestPinKgHomeShortcut(
        shortLabel: 'روضة البيت',
        longLabel: 'روضة البيت — من المربّي',
      );
      expect(pinned, isTrue);
      expect(calls.last.method, 'pinKgHomeShortcut');
      expect(calls.last.arguments, {
        'shortLabel': 'روضة البيت',
        'longLabel': 'روضة البيت — من المربّي',
      });
    });

    testWidgets('requestPinKgHomeShortcut returns false safely without plugin', (
      tester,
    ) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            appChannel,
            (_) => Future<Object?>.error(MissingPluginException()),
          );
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(appChannel, null),
      );
      final pinned = await requestPinKgHomeShortcut(shortLabel: 'روضة البيت');
      expect(pinned, isFalse);
    });
  });

  group('DeepLinkHandler KG Home routes', () {
    testWidgets('/kg?ref=KG01 claims code and opens KgHomeEntryScreen when ready', (
      tester,
    ) async {
      final navKey = GlobalKey<NavigatorState>();
      final client = _ReferralRecorderClient()..overview = kgOverviewJson();
      TgClient.shared = client;
      addTearDown(() => TgClient.shared = null);

      SharedPreferences.setMockInitialValues({
        OnboardingStorage.keyActiveChildId: kChildId,
        OnboardingStorage.keyActiveChildName: kChildName,
        OnboardingStorage.keyActiveChildAgeGroup: '4-6',
        OnboardingStorage.keyOnboardingCompleted: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          tgClientProvider.overrideWithValue(client),
          sharedPreferencesProvider.overrideWith((_) async => prefs),
          appConfigProvider.overrideWith((_) async => {'kg_home_enabled': true}),
        ],
      );
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);
      await container.read(appConfigProvider.future);
      container.read(activeChildIdProvider.notifier).state = kChildId;

      final routes = RouteLog();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navKey,
            navigatorObservers: [routes],
            locale: const Locale('ar'),
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: Text('root')),
          ),
        ),
      );
      await tester.pump();

      DeepLinkHandler.instance.handleForTest(
        Uri.parse('https://tg-api.alsaba.cloud/kg?ref=KG01'),
        navKey,
      );
      await settle(tester);

      expect(client.claimed, ['KG01']);
      expect(
        routes.pushed.any((r) => r.settings.name == Screens.kgHome),
        isTrue,
      );
    });

    testWidgets('/go?dest=kg_home arms pending open while config/onboarding not ready', (
      tester,
    ) async {
      final navKey = GlobalKey<NavigatorState>();
      final client = _ReferralRecorderClient();
      TgClient.shared = client;
      addTearDown(() => TgClient.shared = null);

      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          tgClientProvider.overrideWithValue(client),
          sharedPreferencesProvider.overrideWith((_) async => prefs),
          appConfigProvider.overrideWith((_) async => {'kg_home_enabled': false}),
        ],
      );
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);
      await container.read(appConfigProvider.future);

      final routes = RouteLog();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navKey,
            navigatorObservers: [routes],
            home: const Scaffold(body: Text('onboarding')),
          ),
        ),
      );
      await tester.pump();

      DeepLinkHandler.instance.handleForTest(
        Uri.parse('https://tg-api.alsaba.cloud/go?ref=KG02&dest=kg_home'),
        navKey,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(client.claimed, ['KG02']);
      expect(prefs.getBool(kKgHomePendingOpenKey), isTrue);
      expect(
        routes.pushed.any((r) => r.settings.name == Screens.kgHome),
        isFalse,
      );
    });

    testWidgets('/kg offline ensureSession error never leaks unhandled exception', (
      tester,
    ) async {
      final navKey = GlobalKey<NavigatorState>();
      final client = _ReferralRecorderClient()
        ..failSession = true
        ..overview = kgOverviewJson();
      TgClient.shared = client;
      addTearDown(() => TgClient.shared = null);

      SharedPreferences.setMockInitialValues({
        OnboardingStorage.keyActiveChildId: kChildId,
        OnboardingStorage.keyActiveChildName: kChildName,
        OnboardingStorage.keyActiveChildAgeGroup: '4-6',
        OnboardingStorage.keyOnboardingCompleted: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          tgClientProvider.overrideWithValue(client),
          sharedPreferencesProvider.overrideWith((_) async => prefs),
          appConfigProvider.overrideWith((_) async => {'kg_home_enabled': true}),
        ],
      );
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);
      await container.read(appConfigProvider.future);
      container.read(activeChildIdProvider.notifier).state = kChildId;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navKey,
            locale: const Locale('ar'),
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: Text('root')),
          ),
        ),
      );
      await tester.pump();

      DeepLinkHandler.instance.handleForTest(
        Uri.parse('https://tg-api.alsaba.cloud/kg?ref=KG01'),
        navKey,
      );
      await settle(tester);

      expect(client.claimed, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('/kg is held during child mode and opens when child mode exits', (
      tester,
    ) async {
      final navKey = GlobalKey<NavigatorState>();
      final client = _ReferralRecorderClient()..overview = kgOverviewJson();
      TgClient.shared = client;
      addTearDown(() => TgClient.shared = null);

      SharedPreferences.setMockInitialValues({
        OnboardingStorage.keyActiveChildId: kChildId,
        OnboardingStorage.keyActiveChildName: kChildName,
        OnboardingStorage.keyActiveChildAgeGroup: '4-6',
        OnboardingStorage.keyOnboardingCompleted: true,
      });
      final prefs = await SharedPreferences.getInstance();
      late _TestChildModeNotifier mode;
      final container = ProviderContainer(
        overrides: [
          tgClientProvider.overrideWithValue(client),
          sharedPreferencesProvider.overrideWith((_) async => prefs),
          appConfigProvider.overrideWith((_) async => {'kg_home_enabled': true}),
          childModeProvider.overrideWith(
            (ref) => mode = _TestChildModeNotifier(client)..activate(),
          ),
        ],
      );
      addTearDown(container.dispose);
      await container.read(sharedPreferencesProvider.future);
      await container.read(appConfigProvider.future);
      container.read(activeChildIdProvider.notifier).state = kChildId;

      final routes = RouteLog();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            navigatorKey: navKey,
            navigatorObservers: [routes],
            locale: const Locale('ar'),
            theme: AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: Text('child surface')),
          ),
        ),
      );
      await tester.pump();

      DeepLinkHandler.instance.handleForTest(
        Uri.parse('https://tg-api.alsaba.cloud/kg'),
        navKey,
      );
      await tester.pump();
      expect(
        routes.pushed.any((r) => r.settings.name == Screens.kgHome),
        isFalse,
      );

      mode.deactivate();
      await settle(tester);
      expect(
        routes.pushed.any((r) => r.settings.name == Screens.kgHome),
        isTrue,
      );
    });
  });

  group('Today KG Home cards & KgHomeScreen mode controls', () {
    testWidgets('enrolled child sees compact loop card even at 200% text without overflow', (
      tester,
    ) async {
      final client = FakeKgClient()..overview = kgOverviewJson(level: 1);
      final routes = RouteLog();
      await pumpKg(
        tester,
        const Scaffold(body: SingleChildScrollView(child: TodayKgHomeLoopRow(childId: kChildId))),
        client: client,
        textScale: 2.0,
        routes: routes,
        overrides: [
          appConfigProvider.overrideWith((_) async => {'kg_home_enabled': true}),
        ],
      );
      await settle(tester);

      expect(
        find.byKey(const ValueKey('today_kg_home_enrolled_card')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('unenrolled 4-6 child sees dismissible invite card at 200% text', (
      tester,
    ) async {
      final client = FakeKgClient()..overview = kgOverviewJson(level: null);
      await pumpKg(
        tester,
        const Scaffold(body: SingleChildScrollView(child: TodayKgHomeCard())),
        client: client,
        textScale: 2.0,
        overrides: [
          appConfigProvider.overrideWith((_) async => {'kg_home_enabled': true}),
        ],
      );
      await settle(tester);

      expect(find.byKey(const ValueKey('today_kg_home_invite')), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_home_invite_age_note')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('kg_home_invite_dismiss')));
      await settle(tester);
      expect(find.byKey(const ValueKey('today_kg_home_invite')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('unenrolled out-of-band child (e.g. 7-9) sees invite card with gentle 4-6 note and can dismiss', (
      tester,
    ) async {
      final client = FakeKgClient()..overview = kgOverviewJson(level: null);
      await pumpKg(
        tester,
        const Scaffold(body: SingleChildScrollView(child: TodayKgHomeCard())),
        client: client,
        ageGroup: '7-9',
        overrides: [
          appConfigProvider.overrideWith((_) async => {'kg_home_enabled': true}),
        ],
      );
      await settle(tester);

      expect(find.byKey(const ValueKey('today_kg_home_invite')), findsOneWidget);
      expect(find.byKey(const ValueKey('kg_home_invite_age_note')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('kg_home_invite_dismiss')));
      await settle(tester);
      expect(find.byKey(const ValueKey('today_kg_home_invite')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('KgHomeScreen toggles auto-open mode per child and persists preference', (
      tester,
    ) async {
      final client = FakeKgClient()..overview = kgOverviewJson(level: 1);
      final container = await pumpKg(
        tester,
        const KgHomeScreen(childId: kChildId),
        client: client,
      );
      await settle(tester);

      final toggle = find.byKey(const ValueKey('kg_auto_open_toggle'));
      await scrollTo(tester, toggle);
      expect(toggle, findsOneWidget);
      expect(container.read(kgHomeAutoOpenProvider(kChildId)), isFalse);

      await tester.tap(toggle);
      await settle(tester);
      expect(container.read(kgHomeAutoOpenProvider(kChildId)), isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(kgHomeAutoOpenKey(kChildId)), isTrue);
    });
  });
}
