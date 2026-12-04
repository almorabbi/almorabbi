/// Riverpod wiring for «روضة البيت» (MOBILE_API §13).
///
///   kgHomeEnabledProvider      `/api/app-config` → `kg_home_enabled`. False
///                              while loading, on a failure, and on a server
///                              that does not send the field.
///   kgHomeEntryVisibleProvider the flag **and** an active child — what the
///                              «المزيد» tile keys off.
///   kgHomeOverviewProvider     GET /api/children/{id}/kg-home
///   kgHomeWeekProvider         GET /api/children/{id}/kg-home/weeks/{week}
///   kgHomeReadinessProvider    GET /api/children/{id}/kg-home/readiness
///
/// The flag only decides whether the entry is offered. A screen that is
/// already open when the server switches the programme off gets
/// [KgHomeDisabledError] from its next call and says "not available" — see
/// `KgErrorView`.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../api/tg_client.dart';
import '../../../main.dart' show appConfigProvider;
import '../../../state/chat_notifier.dart' show tgClientProvider;
import '../../onboarding/providers/onboarding_providers.dart'
    show sharedPreferencesProvider;
import '../../program/providers/progress_providers.dart'
    show activeChildIdProvider;
import '../data/kg_home_models.dart';

const String kKgHomePendingOpenKey = 'tg.kg_home.pending_open';
String kgHomeAutoOpenKey(int childId) => 'tg.kg_home.auto_open.$childId';
String kgHomeInviteDismissedKey(int childId) =>
    'tg.kg_home.invite_dismissed.$childId';

bool isKgHomeReferrerRaw(String raw) {
  final upper = raw.toUpperCase();
  return RegExp(r'REF_(?:KG|KE)\d{2}\b').hasMatch(upper) ||
      upper.contains('UTM_CONTENT=KG_HOME') ||
      upper.contains('UTM_CONTENT=KG%5FHOME');
}

/// Deferred flag set by `/kg`, `/go?dest=kg_home`, or Play Install Referrer so
/// «روضة البيت» opens as soon as onboarding completes and `app-config` enables it.
final pendingKgHomeOpenProvider = StateProvider<bool>((ref) {
  final prefs = ref.watch(sharedPreferencesProvider).valueOrNull;
  return prefs?.getBool(kKgHomePendingOpenKey) ?? false;
});

Future<void> setPendingKgHomeOpen(
  ProviderContainer? container,
  bool value,
) async {
  try {
    container?.read(pendingKgHomeOpenProvider.notifier).state = value;
  } catch (_) {}
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kKgHomePendingOpenKey, value);
  } catch (_) {}
}

/// Per-child dedicated mode: when true, cold launch opens «روضة البيت» directly.
final kgHomeAutoOpenProvider = StateProvider.family<bool, int>((ref, childId) {
  final prefs = ref.watch(sharedPreferencesProvider).valueOrNull;
  return prefs?.getBool(kgHomeAutoOpenKey(childId)) ?? false;
});

Future<void> setKgHomeAutoOpen(
  WidgetRef ref,
  int childId,
  bool enabled,
) async {
  ref.read(kgHomeAutoOpenProvider(childId).notifier).state = enabled;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kgHomeAutoOpenKey(childId), enabled);
  } catch (_) {}
}

/// Dismissible invitation state for eligible 4-6 children not yet enrolled.
final kgHomeInviteDismissedProvider = StateProvider.family<bool, int>((
  ref,
  childId,
) {
  final prefs = ref.watch(sharedPreferencesProvider).valueOrNull;
  return prefs?.getBool(kgHomeInviteDismissedKey(childId)) ?? false;
});

Future<void> dismissKgHomeInvite(WidgetRef ref, int childId) async {
  ref.read(kgHomeInviteDismissedProvider(childId).notifier).state = true;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kgHomeInviteDismissedKey(childId), true);
  } catch (_) {}
}

/// The server's switch for the programme. Absent means off: an older server,
/// or one that has not turned the programme on, must not show the entry.
final kgHomeEnabledProvider = Provider<bool>((ref) {
  final cfg = ref.watch(appConfigProvider).valueOrNull;
  return cfg?['kg_home_enabled'] == true;
});

/// Whether to offer the entry: the programme is on and there is a child to
/// open it for.
final kgHomeEntryVisibleProvider = Provider<bool>((ref) {
  return ref.watch(kgHomeEnabledProvider) &&
      ref.watch(activeChildIdProvider) != null;
});

final kgHomeOverviewProvider = FutureProvider.autoDispose
    .family<KgOverview, int>((ref, childId) async {
      final client = ref.watch(tgClientProvider);
      return KgOverview.fromJson(await client.fetchKgHome(childId));
    });

/// Keyed by `(childId, weekId)`.
final kgHomeWeekProvider = FutureProvider.autoDispose
    .family<KgWeekView, (int, String)>((ref, key) async {
      final client = ref.watch(tgClientProvider);
      return KgWeekView.fromJson(
        await client.fetchKgHomeWeek(key.$1, key.$2),
        weekId: key.$2,
      );
    });

final kgHomeReadinessProvider = FutureProvider.autoDispose
    .family<KgReadiness, int>((ref, childId) async {
      final client = ref.watch(tgClientProvider);
      return KgReadiness.fromJson(await client.fetchKgHomeReadiness(childId));
    });

/// True when [error] means "this server does not offer the programme" — the
/// flag is off, the server is older, or the programme file is unpublished
/// (`program_unavailable`, 503). Shown as a calm note with no retry.
bool kgHomeUnavailable(Object error) =>
    error is KgHomeDisabledError ||
    (error is TgApiError && error.code == 'program_unavailable');

/// The container to capture before the first await of a change: a screen the
/// parent left mid-request has no usable `ref` when the answer comes back,
/// and the screens underneath must refresh all the same.
ProviderContainer kgHomeContainerOf(BuildContext context) =>
    ProviderScope.containerOf(context, listen: false);

/// After a change to [weekId] (a day marked, the check-list saved): the week,
/// the overview that lists it and the readiness view that adds it up.
void refreshKgHome(ProviderContainer container, int childId, {String? weekId}) {
  if (weekId != null) container.invalidate(kgHomeWeekProvider((childId, weekId)));
  container.invalidate(kgHomeOverviewProvider(childId));
  container.invalidate(kgHomeReadinessProvider(childId));
}
