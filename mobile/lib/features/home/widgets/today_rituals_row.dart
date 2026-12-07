/// The two daily rituals — Qur'an and the routine/habit tracker — that used to
/// be bottom-nav tabs. They sit directly under the primary action because they
/// are recurring habits, not one-off destinations like the shortcuts grid.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/analytics.dart';
import '../../../core/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../../routine/screens/daily_routine_screen.dart' show habitTabLabel;

class TodayRitualsRow extends StatelessWidget {
  const TodayRitualsRow({super.key, required this.ageGroup});

  /// The active child's age group — decides whether the second tile reads
  /// "routine" (babies) or "habit balance" (older children).
  final String ageGroup;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _RitualTile(
          key: const ValueKey('ritual_tasmee_tile'),
          emoji: '🎙️',
          label: l10n.hubTasmeeMemorization,
          analyticsId: 'ritual_tasmee',
          route: AppRoutes.activeChildTasmeeHub,
          accented: true,
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _RitualTile(
                emoji: '📗',
                label: l10n.holyQuran,
                analyticsId: 'ritual_quran',
                route: AppRoutes.quran,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _RitualTile(
                emoji: '📊',
                label: habitTabLabel(ageGroup, l10n),
                analyticsId: 'ritual_routine',
                route: AppRoutes.dailyRoutine,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RitualTile extends StatelessWidget {
  const _RitualTile({
    super.key,
    required this.emoji,
    required this.label,
    required this.analyticsId,
    required this.route,
    this.accented = false,
  });

  final String emoji;
  final String label;
  final String analyticsId;
  final Route<void> Function() route;
  final bool accented;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(Dt.rCard),
        side: accented
            ? BorderSide(color: c.primary.withValues(alpha: 0.28))
            : BorderSide.none,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(Dt.rCard),
        onTap: () {
          unawaited(Analytics.homeCardTapped(analyticsId));
          Navigator.of(context).push(route());
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: accented ? FontWeight.w800 : FontWeight.w600,
                    color: c.ink,
                  ),
                ),
              ),
              if (accented)
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: c.primary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
