/// Browsing surface for the parenting-content pack («ورق مقصوص» cards).
///
/// 281 attributed items — 142 ayahs, 124 tips, 15 hadiths — have shipped in
/// `family_adhkar.ar.json` since the reminder feature was built, and the only
/// way to see any of them was to wait for the daily notification. One item a
/// day is a 281-day tour of content the user already has on disk.
///
/// **Grouping is by kind, not by topic.** The pack carries a `topic` per item,
/// but 160-odd distinct topics across 281 items means almost every group would
/// hold exactly one thing. Topic is shown on the card, where it reads as a
/// label; kind and free-text search are what actually narrow 281 items down.
///
/// **`source` is always rendered.** Four pre-commit guards exist to keep every
/// item's citation honest — book and number for a hadith, surah and ayah for a
/// verse. Dropping it at the last step, in the widget, would waste all of that.
library;

import 'package:flutter/material.dart';

import '../../../core/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/content_direction.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/paper_engine/paper_surface.dart';
import '../data/family_adhkar.dart';
import '../widgets/adhkar_paper_widgets.dart';

class AdhkarScreen extends StatefulWidget {
  const AdhkarScreen({super.key});

  @override
  State<AdhkarScreen> createState() => _AdhkarScreenState();
}

class _AdhkarScreenState extends State<AdhkarScreen> {
  /// `null` = every kind.
  String? _kind;
  String _query = '';

  /// Per-card tactile lantern-flame reading counter (`0..3`).
  final Map<String, int> _flameCounts = <String, int>{};

  List<ParentingContent> get _filtered {
    final q = _query.trim();
    final qLower = q.toLowerCase();
    return FamilyAdhkar.items.where((c) {
      if (_kind != null && c.kind != _kind) return false;
      if (q.isEmpty) return true;
      return c.text.toLowerCase().contains(qLower) ||
          c.topic.toLowerCase().contains(qLower) ||
          c.source.toLowerCase().contains(qLower) ||
          (c.meaning?.toLowerCase().contains(qLower) ?? false) ||
          (c.sourceEn?.toLowerCase().contains(qLower) ?? false);
    }).toList(growable: false);
  }

  void _advanceFlame(String id) {
    setState(() {
      final current = _flameCounts[id] ?? 0;
      _flameCounts[id] = current >= 3 ? 0 : current + 1;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final items = _filtered;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.adhkarTitle),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: l10n.tasbeehTitle,
            icon: const Icon(Icons.adjust_outlined),
            onPressed: () {
              Navigator.of(context).push(AppRoutes.tasbeeh());
            },
          ),
          IconButton(
            tooltip: l10n.hijriTitle,
            icon: const Icon(Icons.calendar_today_outlined),
            onPressed: () {
              Navigator.of(context).push(AppRoutes.hijriConverter());
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: InputDecoration(
                hintText: l10n.adhkarSearchHint,
                prefixIcon: const Icon(Icons.search_rounded),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(Dt.rButton),
                ),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _kindChip(null, l10n.adhkarKindAll),
                const SizedBox(width: 8),
                _kindChip('verse', l10n.adhkarKindVerse),
                const SizedBox(width: 8),
                _kindChip('hadith', l10n.adhkarKindHadith),
                const SizedBox(width: 8),
                _kindChip('tip', l10n.adhkarKindTip),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                l10n.adhkarCount('${items.length}'),
                style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
              ),
            ),
          ),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      l10n.adhkarNoResults,
                      style: TextStyle(color: AppTheme.textSecondary),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final item = items[i];
                      return _AdhkarCard(
                        item: item,
                        litFlames: _flameCounts[item.id] ?? 0,
                        onFlameTap: () => _advanceFlame(item.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _kindChip(String? kind, String label) => ChoiceChip(
        materialTapTargetSize: MaterialTapTargetSize.padded,
        label: Text(label),
        selected: _kind == kind,
        onSelected: (_) => setState(() => _kind = kind),
      );
}

class _AdhkarCard extends StatelessWidget {
  const _AdhkarCard({
    required this.item,
    required this.litFlames,
    required this.onFlameTap,
  });

  final ParentingContent item;
  final int litFlames;
  final VoidCallback onFlameTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final resolved = ResolvedPaperColors.resolve(c, PaperTone.adaptive);

    // Off the item, not off a hard-coded 'ar': English tips keep LTR while
    // Arabic verses and hadiths keep RTL.
    return ContentDirectionality(
      text: item.text,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: PaperCutCard(
          key: ValueKey('adhkar_paper_card_${item.id}'),
          tone: PaperTone.adaptive,
          shadowOffset: const Offset(3, 4),
          grainSeed: item.id.hashCode & 0x7FFF,
          padding: const EdgeInsets.all(14),
          child: Stack(
            children: [
              Positioned.fill(
                child: ExcludeSemantics(
                  child: IgnorePointer(
                    child: CustomPaint(
                      painter: AdhkarFiligreePainter(
                        color: c.paperEmerald.withValues(alpha: 0.14),
                      ),
                    ),
                  ),
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      ExcludeSemantics(
                        child: AdhkarKindSeal(kind: item.kind, size: 28),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          item.topic,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w800,
                            color: c.isDark ? c.paperGold : c.primaryDeep,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    item.text,
                    style: TextStyle(
                      fontSize: 16,
                      height: 1.9,
                      color: resolved.ink,
                    ),
                  ),
                  if (item.meaning != null && item.meaning!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    ContentDirectionality(
                      text: item.meaning!,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          item.meaning!,
                          style: TextStyle(
                            fontSize: 14,
                            height: 1.55,
                            color: resolved.ink.withValues(alpha: 0.88),
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  // Citation, not a caption — never hidden behind a tap, paired
                  // with the quiet 3-flame reading counter.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: ContentDirectionality(
                          text: item.displaySource,
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              item.displaySource,
                              style: TextStyle(
                                fontSize: 12,
                                color: resolved.ink.withValues(alpha: 0.94),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      AdhkarLanternCounter(
                        key: ValueKey('adhkar_counter_${item.id}'),
                        litCount: litFlames,
                        onTap: onFlameTap,
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
