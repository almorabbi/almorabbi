/// «روضة البيت» cards on «اليوم» — one compact 1-tap row inside ① for enrolled
/// families, and one calm dismissible invitation above «برامج الأسرة» for
/// non-enrolled 4–6 children.
///
/// Upgraded with «ورق مقصوص» (STYLE.md) solid paper offset shadows, layered
/// emerald hills backdrop, and a live lit [PaperLantern] while preserving every
/// contract key, 200% text layout, and zero-Arabic-in-English-mode guarantee.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/analytics.dart';
import '../../../core/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/ui/directional_chevron.dart';
import '../../../widgets/ui/paper_lantern.dart';
import '../../kg_home/providers/kg_home_providers.dart';
import '../../kg_home/widgets/kg_paper_diorama.dart';
import '../../onboarding/providers/onboarding_providers.dart';

/// Compact 1-tap entry placed under `TodayWeeklyPlanCard` when the active child
/// is already enrolled in «روضة البيت».
class TodayKgHomeLoopRow extends ConsumerWidget {
  const TodayKgHomeLoopRow({super.key, required this.childId});
  final int childId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(kgHomeEntryVisibleProvider)) return const SizedBox.shrink();
    final overview = ref.watch(kgHomeOverviewProvider(childId)).valueOrNull;
    if (overview == null || !overview.enrolled) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final current = overview.current;
    final week = current == null ? null : overview.weekById(current.weekId);
    final subtitle = current == null
        ? l10n.kgHomeAllDone
        : [
            if (week != null)
              l10n.kgHomeWeekDay(week.week, current.day)
            else
              l10n.kgHomeDayN(current.day),
            if (week?.title != null) week!.title!,
          ].join(' · ');

    final shadow = c.isDark
        ? c.paperShadow
        : kPaperSandDark.withValues(alpha: .72);

    return Padding(
      padding: const EdgeInsets.only(top: Dt.s8),
      child: CustomPaint(
        painter: _TodayPaperShadowPainter(
          color: shadow,
          radius: Dt.rCard,
        ),
        child: Material(
          key: const ValueKey('today_kg_home_enrolled_card'),
          color: c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Dt.rCard),
            side: BorderSide(
              color: c.primary.withValues(alpha: .42),
              width: 1.4,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: CustomPaint(
            painter: KgMiniHillsStripPainter(opacity: c.isDark ? 0.38 : 0.16),
            child: InkWell(
              key: const ValueKey('today_kg_home_open_day'),
              onTap: () {
                unawaited(Analytics.todayBlockTapped('kg_home', 'open_day'));
                Navigator.of(context).push(
                  current != null
                      ? AppRoutes.kgDay(childId, current.weekId, current.day)
                      : AppRoutes.kgHome(),
                );
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Dt.minTouch),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Dt.s12,
                    vertical: Dt.s12,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      const PaperLantern(lit: true, height: 32),
                      const SizedBox(width: Dt.s12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l10n.kgHomeTodayCardTitle,
                              style: TextStyle(
                                color: c.primary,
                                fontWeight: FontWeight.w800,
                                fontSize: 14,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 13,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: Dt.s8),
                      const DirectionalChevron(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Calm dismissible invitation shown right above «برامج الأسرة» when the
/// family has an active child and is not yet enrolled in «روضة البيت».
/// When the active child's age band is outside 4–6, a gentle note clarifies
/// that the activities target ages 4–6 while keeping the card dismissible.
class TodayKgHomeCard extends ConsumerWidget {
  const TodayKgHomeCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(kgHomeEntryVisibleProvider)) return const SizedBox.shrink();
    final profile = ref.watch(activeChildProfileProvider);
    if (profile == null) {
      return const SizedBox.shrink();
    }
    if (ref.watch(kgHomeInviteDismissedProvider(profile.id))) {
      return const SizedBox.shrink();
    }
    final overviewAsync = ref.watch(kgHomeOverviewProvider(profile.id));
    final overview = overviewAsync.valueOrNull;
    if (overview != null && overview.enrolled) {
      return const SizedBox.shrink();
    }
    if (overviewAsync.isLoading) {
      return const SizedBox.shrink();
    }
    if (overviewAsync.hasError && kgHomeUnavailable(overviewAsync.error!)) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final outOfBand = profile.ageGroup != '4-6';
    final shadow = c.isDark
        ? c.paperShadow
        : kPaperSandDark.withValues(alpha: .72);

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: CustomPaint(
        painter: _TodayPaperShadowPainter(
          color: shadow,
          radius: Dt.rCard,
        ),
        child: Material(
          key: const ValueKey('today_kg_home_invite'),
          color: c.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(Dt.rCard),
            side: BorderSide(
              color: c.primary.withValues(alpha: .38),
              width: 1.4,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: CustomPaint(
            painter: KgMiniHillsStripPainter(opacity: c.isDark ? 0.42 : 0.18),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const PaperLantern(lit: true, height: 34),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          l10n.kgHomeTodayInviteTitle,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(
                                color: c.ink,
                                fontWeight: FontWeight.w800,
                                height: 1.35,
                              ),
                        ),
                      ),
                      IconButton(
                        key: const ValueKey('kg_home_invite_dismiss'),
                        tooltip: l10n.cancel,
                        icon: Icon(
                          Icons.close,
                          size: 18,
                          color: c.textSecondary,
                        ),
                        onPressed: () {
                          unawaited(dismissKgHomeInvite(ref, profile.id));
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    l10n.kgHomeTodayInviteSubtitle,
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 13.5,
                      height: 1.5,
                    ),
                  ),
                  if (outOfBand) ...[
                    const SizedBox(height: 8),
                    Container(
                      key: const ValueKey('kg_home_invite_age_note'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: c.primary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        l10n.kgHomeTodayOutOfBandNote,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.tonalIcon(
                      key: const ValueKey('kg_home_invite_open'),
                      onPressed: () {
                        unawaited(
                          Analytics.todayBlockTapped('kg_home', 'invite'),
                        );
                        Navigator.of(context).push(AppRoutes.kgHome());
                      },
                      icon: const Icon(Icons.menu_book_outlined, size: 18),
                      label: Text(l10n.kgHomeTodayExplore),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TodayPaperShadowPainter extends CustomPainter {
  const _TodayPaperShadowPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Offset(3, 4) & size,
        Radius.circular(radius),
      ),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_TodayPaperShadowPainter old) =>
      old.color != color || old.radius != radius;
}
