// «روضة البيت» in «المزيد»: one tile, in the child's group, and only when it
// can lead somewhere.
//
// The server decides (`/api/app-config` → `kg_home_enabled`, MOBILE_API
// §13.0) and the default is off: a server that does not send the field — an
// older one, or one that has not switched the programme on — must not show a
// tile that opens onto "not available". The tile also needs an active child,
// because the programme is one child's; and it still obeys the server's
// `hub_hidden_items` list like every other tile.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:almorabbi/core/app_routes.dart';
import 'package:almorabbi/features/hub/data/hub_catalog.dart';
import 'package:almorabbi/features/hub/screens/hub_screen.dart';
import 'package:almorabbi/features/hub/widgets/hub_group_card.dart';
import 'package:almorabbi/features/kg_home/providers/kg_home_providers.dart';
import 'package:almorabbi/features/kg_home/screens/kg_home_screen.dart';
import 'package:almorabbi/features/program/providers/progress_providers.dart';
import 'package:almorabbi/l10n/app_localizations.dart';
import 'package:almorabbi/main.dart' show appConfigProvider;

import 'kg_home_support.dart';

void main() {
  final ar = kgL10n();

  Future<FakeKgClient> pumpHub(
    WidgetTester tester, {
    Map<String, dynamic>? config,
    Object? configError,
    bool activeChild = true,
  }) async {
    final client = FakeKgClient();
    await pumpKg(
      tester,
      const HubScreen(),
      client: client,
      activeChild: activeChild,
      overrides: [
        appConfigProvider.overrideWith((ref) async {
          if (configError != null) throw configError;
          return config ?? <String, dynamic>{};
        }),
      ],
    );
    await settle(tester);
    return client;
  }

  group('the catalog', () {
    test("the tile sits in the child's group and depends on the programme", () {
      final child = kHubGroups.firstWhere((g) => g.id == 'child');
      final tile = child.items.singleWhere((i) => i.id == 'kg_home');
      expect(tile.requires, HubRequirement.kgHome);
      expect(tile.route().settings.name, Screens.kgHome);
      expect(tile.label(ar, '4-6'), 'روضة البيت (الحضانة ٤–٦)');
      // Nowhere else.
      final everywhere = [
        for (final g in kHubGroups)
          for (final i in g.items)
            if (i.id == 'kg_home') g.id,
      ];
      expect(everywhere, ['child']);
    });
  });

  group('the flag', () {
    ProviderContainer containerWith(Object? config, {int? child = kChildId}) {
      final c = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWith((ref) async {
            if (config is Map<String, dynamic>) return config;
            throw StateError('config unavailable');
          }),
        ],
      );
      addTearDown(c.dispose);
      c.read(activeChildIdProvider.notifier).state = child;
      return c;
    }

    Future<bool> enabled(ProviderContainer c) async {
      try {
        await c.read(appConfigProvider.future);
      } catch (_) {}
      return c.read(kgHomeEnabledProvider);
    }

    test('is off when the field is absent, false, or not a boolean', () async {
      expect(await enabled(containerWith(<String, dynamic>{})), isFalse);
      expect(await enabled(containerWith({'kg_home_enabled': false})), isFalse);
      expect(await enabled(containerWith({'kg_home_enabled': null})), isFalse);
      expect(await enabled(containerWith({'kg_home_enabled': 'true'})), isFalse);
      expect(await enabled(containerWith({'kg_home_enabled': 1})), isFalse);
    });

    test('is off while the config is loading or failed', () async {
      final loading = containerWith({'kg_home_enabled': true});
      expect(loading.read(kgHomeEnabledProvider), isFalse); // not answered yet
      expect(await enabled(containerWith(null)), isFalse); // failed
    });

    test('is on only for an explicit true — and the entry needs a child too', () async {
      final on = containerWith({'kg_home_enabled': true});
      expect(await enabled(on), isTrue);
      expect(on.read(kgHomeEntryVisibleProvider), isTrue);

      final noChild = containerWith({'kg_home_enabled': true}, child: null);
      expect(await enabled(noChild), isTrue);
      expect(noChild.read(kgHomeEntryVisibleProvider), isFalse);

      final off = containerWith({'kg_home_enabled': false});
      await enabled(off);
      expect(off.read(kgHomeEntryVisibleProvider), isFalse);
    });
  });

  group('«المزيد»', () {
    testWidgets('no tile when the server does not mention the programme', (tester) async {
      await pumpHub(tester, config: {'minimum_build_number': 1});
      expect(find.text(ar.kgHomeTitle), findsNothing);
      expect(find.text(ar.hubMyChildren), findsOneWidget); // the group is there
    });

    testWidgets('no tile when the flag is false', (tester) async {
      await pumpHub(tester, config: {'kg_home_enabled': false});
      expect(find.text(ar.kgHomeTitle), findsNothing);
    });

    testWidgets('no tile when the config could not be read', (tester) async {
      await pumpHub(tester, configError: StateError('offline'));
      expect(find.text(ar.kgHomeTitle), findsNothing);
      expect(find.text(ar.hubMyChildren), findsOneWidget);
    });

    testWidgets('the tile appears when the flag is true, and opens the active child', (tester) async {
      final client = await pumpHub(tester, config: {'kg_home_enabled': true});
      final tile = find.text(ar.kgHomeTitle);
      expect(tile, findsOneWidget);
      // In the child's group: above the games heading.
      expect(
        tester.getTopLeft(tile).dy,
        lessThan(tester.getTopLeft(find.text(ar.hubGroupGames)).dy),
      );
      await tester.tap(tile);
      await settle(tester);
      expect(tester.widget<KgHomeScreen>(find.byType(KgHomeScreen)).childId, kChildId);
      expect(client.kgCalls, contains('kg:overview'));
    });

    testWidgets('no tile without an active child, even with the flag on', (tester) async {
      await pumpHub(tester, config: {'kg_home_enabled': true}, activeChild: false);
      expect(find.text(ar.kgHomeTitle), findsNothing);
      expect(find.text(ar.hubMyChildren), findsOneWidget);
    });

    testWidgets('the server can still hide it by id', (tester) async {
      await pumpHub(tester, config: {
        'kg_home_enabled': true,
        'hub_hidden_items': ['kg_home'],
      });
      expect(find.text(ar.kgHomeTitle), findsNothing);
      expect(find.text(ar.hubMyChildren), findsOneWidget);
    });
  });

  testWidgets('HubGroupCard shows the tile only with its requirement met', (tester) async {
    final child = kHubGroups.firstWhere((g) => g.id == 'child');
    Future<void> pump(Set<HubRequirement> available, {Set<String> hidden = const {}}) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: SingleChildScrollView(
              child: HubGroupCard(
                group: child,
                ageGroup: '4-6',
                available: available,
                hiddenIds: hidden,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await pump(const {});
    expect(find.text(ar.kgHomeTitle), findsNothing);
    await pump(const {HubRequirement.programs});
    expect(find.text(ar.kgHomeTitle), findsNothing);
    await pump(const {HubRequirement.kgHome});
    expect(find.text(ar.kgHomeTitle), findsOneWidget);
    await pump(const {HubRequirement.kgHome}, hidden: const {'kg_home'});
    expect(find.text(ar.kgHomeTitle), findsNothing);
  });
}
