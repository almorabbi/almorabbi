/// «رحلة الطفل» — Quran memorization checklist (Phase 4).
///
/// A per-child list of the 114 surahs the parent can mark as memorized.
/// Memorizing the FIRST surah auto-logs the «حفظ أول سورة» spiritual
/// milestone (celebrated + rewarded once via the coins ledger). Local-only.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/design_tokens.dart';
import '../../../theme/app_colors.dart';
import '../../../widgets/ui/celebration_overlay.dart';
import '../../coins/coins_providers.dart';
import '../../onboarding/providers/onboarding_providers.dart';
import '../../programs/widgets/program_widgets.dart';
import '../../quran/models/surah_names.dart';
import '../../share/share_service.dart';
import '../../share/shareable_moment_card.dart';
import '../data/journey_milestones.dart';
import '../data/tasmee_store.dart';
import '../providers/journey_providers.dart';
import '../../program/data/review_prompt.dart';
import 'tasmee_screen.dart';

/// Parameterless entry screen for Smart Recitation & Quran Memorization,
/// resolving the active child automatically (mirroring `KgHomeEntryScreen`).
class QuranMemorizationEntryScreen extends ConsumerWidget {
  const QuranMemorizationEntryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(activeChildProfileProvider);
    if (profile != null) {
      return QuranMemorizationScreen(
        childId: profile.id,
        childName: profile.name,
      );
    }
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.hubTasmeeMemorization)),
      body: ProgramNote(
        emoji: '🎙️',
        text: l10n.quranMemNoChild,
        action: l10n.addChild,
        onAction: () => Navigator.of(context).push(AppRoutes.addChild()),
      ),
    );
  }
}

class QuranMemorizationScreen extends ConsumerWidget {
  const QuranMemorizationScreen({
    super.key,
    required this.childId,
    required this.childName,
  });

  final int childId;
  final String childName;

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    int surah,
  ) async {
    final wasAlreadyMemorized =
        (ref.read(memorizedSurahsProvider(childId)).value ?? const <int>{})
            .contains(surah);
    final wasFirst =
        await ref.read(memorizedSurahsProvider(childId).notifier).toggle(surah);
    if (!wasFirst) {
      if (!wasAlreadyMemorized && context.mounted) {
        await ReviewPrompt.maybeAsk(context, source: 'quran_memorized');
      }
      return;
    }

    // First surah ever → log the spiritual milestone + celebrate once.
    // Null only if the milestone pack failed to load; the surah is already
    // recorded either way, so skip the badge rather than throw over it.
    final m = spiritualMilestone('first_surah');
    if (m == null) return;
    await ref.read(childJourneyProvider(childId).notifier).log(
          key: m.key,
          title: m.title,
          emoji: m.emoji,
          note: 'بدأ بسورة ${surahNames[surah - 1]}',
        );
    await ref
        .read(coinsProvider.notifier)
        .creditBadges([journeyRewardId(childId, m.key)]);
    if (context.mounted) {
      final l10n = AppLocalizations.of(context);
      await showCelebration(
        context,
        emoji: '📖',
        imageAsset: milestoneBadgeAsset('first_surah'),
        title: l10n.celebrationMashallah,
        message: l10n.quranMemFirstSurahMsg(childName, surahNames[surah - 1]),
        onShare: () {
          final share = firstSurahShare(l10n,
              childName: childName, surah: surahNames[surah - 1]);
          return ShareService.shareMomentCard(
            fileTag: 'quran_first_surah_$surah',
            message: share.message,
            card: share.card,
          );
        },
      );
      if (context.mounted) {
        await ReviewPrompt.maybeAsk(context, source: 'quran_first_surah');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final memorized = ref.watch(memorizedSurahsProvider(childId)).maybeWhen(
          data: (s) => s,
          orElse: () => const <int>{},
        );
    final tasmee = ref.watch(tasmeeProvider(childId)).maybeWhen(
          data: (s) => s,
          orElse: () => const <int, List<TasmeeSession>>{},
        );
    final now = DateTime.now();
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.quranMemTitle(childName))),
      body: Column(
        children: [
          Container(
            key: const ValueKey('quran_mem_guidance_card'),
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0F6B5C), Color(0xFF094A40)],
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
              ),
              borderRadius: BorderRadius.circular(Dt.rCard),
              boxShadow: Dt.softShadow(const Color(0xFF094A40)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: c.warningBg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: c.accent.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Text(
                    l10n.quranMemSmartBadge,
                    style: TextStyle(
                      color: c.warningFg,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text('📖', style: TextStyle(fontSize: 30)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            l10n.quranMemCount(memorized.length),
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            l10n.quranMemHint,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: .92),
                              fontSize: 12,
                              height: 1.35,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: surahNames.length,
              itemBuilder: (context, i) {
                final surah = i + 1;
                final done = memorized.contains(surah);
                return ListTile(
                  onTap: () => _toggle(context, ref, surah),
                  leading: Container(
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: done
                          ? c.success.withValues(alpha: 0.14)
                          : AppTheme.surfaceAlt,
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Text(
                      '$surah',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: done ? c.successText : AppTheme.textSecondary,
                      ),
                    ),
                  ),
                  title: Text(
                    l10n.quranMemSurahTile(surahNames[i]),
                    style: TextStyle(
                      fontWeight: done ? FontWeight.w700 : FontWeight.w600,
                      color: done ? c.ink : AppTheme.textPrimary,
                    ),
                  ),
                  subtitle: _tasmeeLine(context, tasmee[surah], now),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        key: ValueKey('tasmee-$surah'),
                        style: TextButton.styleFrom(
                          backgroundColor: c.primary.withValues(alpha: 0.12),
                          foregroundColor: c.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(999),
                            side: BorderSide(
                              color: c.primary.withValues(alpha: 0.28),
                            ),
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => startTasmee(
                          context,
                          ref,
                          childId: childId,
                          childName: childName,
                          surah: surah,
                        ),
                        child: Text(
                          l10n.tasmeeButton,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Icon(
                        done
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color: done ? c.successText : AppTheme.textMuted,
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Under a surah the child has recited: how many words are still open for
/// review, and «راجعوها اليوم» when the review day has come.
Widget? _tasmeeLine(BuildContext context, List<TasmeeSession>? sessions, DateTime now) {
  if (sessions == null || sessions.isEmpty) return null;
  final l10n = AppLocalizations.of(context);
  final open = openSlips(sessions).length;
  final due = isDue(sessions, now);
  final text = open == 0
      ? l10n.tasmeeNoSlips
      : due
          ? '${l10n.tasmeeOpenSlips(open)} · ${l10n.tasmeeDue}'
          : l10n.tasmeeOpenSlips(open);
  return Text(
    text,
    style: TextStyle(
      fontSize: 12.5,
      fontWeight: due ? FontWeight.w700 : FontWeight.w500,
      color: due ? AppTheme.primary : AppTheme.textSecondary,
    ),
  );
}

/// A child's first memorized surah, as the parent shares it. The du'a on the
/// card is Arabic only ([AppLocalizations.shareFirstSurahDua] is empty in
/// other languages); [surah] is the surah's name as the app lists it.
MomentShare firstSurahShare(
  AppLocalizations l10n, {
  required String childName,
  required String surah,
}) =>
    (
      message: l10n.shareFirstSurahMessage(childName, surah),
      card: ShareableMomentCard(
        emoji: '📖',
        eyebrow: l10n.shareFirstSurahEyebrow(childName),
        headline: l10n.shareFirstSurahHeadline(surah),
        body: l10n.shareFirstSurahDua,
      ),
    );
