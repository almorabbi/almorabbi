/// «بدائل بلا شاشة» — the section the age gate points at («ورق مقصوص»).
///
/// The refusal shown to the parent of a child under two carried three
/// activities inside its own message text, with a comment in the policy file
/// saying that was a placeholder until this screen existed. A gate whose only
/// exit is a screen that does not exist reads as a dead end, and the whole
/// argument of the product is that there is something better to do — not that
/// there is nothing to do.
///
/// A bundled asset rather than an endpoint: this is the first screen the
/// parent of an infant sees, they may well open it with no connectivity, and
/// the content has no state to sync. The stories already work this way.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../api/tg_client.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/ui/loading_view.dart';
import 'offscreen_paper_widgets.dart';

/// Bands in the order a parent should see them, matching the policy file's
/// own band names so a link from a refusal lands on the right section.
const _kBandOrder = ['under-2', '2-3', '4-6', '7-9'];

String _bandLabel(AppLocalizations l10n, String band) => switch (band) {
      'under-2' => l10n.offscreenBandUnder2,
      '2-3' => l10n.offscreenBand2to3,
      '4-6' => l10n.offscreenBand4to6,
      '7-9' => l10n.offscreenBand7to9,
      _ => band,
    };

final offscreenActivitiesProvider =
    FutureProvider<Map<String, dynamic>>((ref) async {
  // Locale-aware, with the Arabic file as the fallback rather than an empty
  // state. This screen is where the under-2 age gate sends a parent it has
  // just refused — showing them nothing there would turn a redirect into a
  // dead end, which is the exact defect the section was built to fix.
  final lang = TgClient.uiLanguage;
  if (lang != null && lang.startsWith('en')) {
    try {
      final en = await rootBundle
          .loadString('assets/data/offscreen_activities_en.json');
      return (jsonDecode(en) as Map<String, dynamic>)['bands']
          as Map<String, dynamic>;
    } catch (_) {
      // Asset missing from the bundle — fall through to Arabic.
    }
  }
  final raw =
      await rootBundle.loadString('assets/data/offscreen_activities.json');
  return (jsonDecode(raw) as Map<String, dynamic>)['bands']
      as Map<String, dynamic>;
});

class OffscreenActivitiesScreen extends ConsumerStatefulWidget {
  const OffscreenActivitiesScreen({super.key, this.initialBand});

  /// Which band to open on — passed by the refusal that sent the parent here,
  /// so they land on their own child's age rather than on a list to scroll.
  final String? initialBand;

  @override
  ConsumerState<OffscreenActivitiesScreen> createState() =>
      _OffscreenActivitiesScreenState();
}

class _OffscreenActivitiesScreenState
    extends ConsumerState<OffscreenActivitiesScreen> {
  late String _band = _kBandOrder.contains(widget.initialBand)
      ? widget.initialBand!
      : _kBandOrder.first;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final async = ref.watch(offscreenActivitiesProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.offscreenTitle)),
      body: async.when(
        loading: () => const LoadingView(),
        error: (e, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text(
              l10n.offscreenUnavailable,
              textAlign: TextAlign.center,
            ),
          ),
        ),
        data: (bands) {
          final band = bands[_band] as Map<String, dynamic>?;
          final activities = (band?['activities'] as List<dynamic>? ?? const [])
              .whereType<Map<String, dynamic>>()
              .toList(growable: false);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final b in _kBandOrder)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(_bandLabel(l10n, b)),
                          selected: _band == b,
                          onSelected: (_) => setState(() => _band = b),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              TactileActivityEnvelope(
                band: _band,
                activities: activities,
              ),
              if (band?['note'] != null) ...[
                const SizedBox(height: 16),
                Text(
                  band!['note'] as String,
                  style: Theme.of(context)
                      .textTheme
                      .bodyMedium
                      ?.copyWith(height: 1.7),
                ),
              ],
              const SizedBox(height: 16),
              for (final activity in activities)
                OffscreenPaperActivityCard(
                  activity: activity,
                  band: _band,
                ),
            ],
          );
        },
      ),
    );
  }
}
