/// Building blocks shared by the «روضة البيت» screens.
///
/// The cards, colours and text come from the family-programs widgets
/// (`program_widgets.dart`) so the two families of screens read as one; what
/// lives here is only what this programme adds: strand names, the disclaimer,
/// pills that wrap, the quote blocks, and the three ways out to screens that
/// already exist — the mushaf, «تسميع مع الوالد» and the story reader.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart' show LaunchMode, launchUrl;

import '../../../api/tg_client.dart';
import '../../../core/app_routes.dart';
import '../../../l10n/app_localizations.dart';
import '../../../state/chat_notifier.dart' show tgClientProvider;
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/ui/brand_glyph.dart';
import '../../../widgets/ui/empty_state.dart';
import '../../../widgets/ui/error_retry_view.dart';
import '../../journey/screens/tasmee_screen.dart' show startTasmee;
import '../../journey/services/tajweed_feedback_engine.dart'
    show RecitationMode;
import '../../program/data/story_models.dart';
import '../../programs/providers/programs_providers.dart'
    show programChildProfile;
import '../../programs/widgets/program_widgets.dart';
import '../../quran/models/reciters.dart';
import '../../quran/models/surah_names.dart';
import '../../quran/providers/quran_providers.dart';
import '../../tools/data/hijri_date.dart' show arabicDigits;
import '../data/kg_home_models.dart';
import '../providers/kg_home_providers.dart';

// ── Words ───────────────────────────────────────────────────────────────────

/// The strand's name in the reader's language. A strand this build does not
/// know takes the server's [fallback] title when there is one, then a plain
/// «نشاط».
String kgStrandLabel(
  AppLocalizations l10n,
  KgStrand strand, {
  String? fallback,
}) => switch (strand) {
  KgStrand.quran => l10n.kgHomeStrandQuran,
  KgStrand.faith => l10n.kgHomeStrandFaith,
  KgStrand.habit => l10n.kgHomeStrandHabit,
  KgStrand.arabic => l10n.kgHomeStrandArabic,
  KgStrand.math => l10n.kgHomeStrandMath,
  KgStrand.science => l10n.kgHomeStrandScience,
  KgStrand.english => l10n.kgHomeStrandEnglish,
  KgStrand.art => l10n.kgHomeStrandArt,
  KgStrand.assessment => l10n.kgHomeStrandAssessment,
  KgStrand.freePlay => l10n.kgHomeStrandFreePlay,
  KgStrand.other => fallback ?? l10n.kgHomeStrandOther,
};

bool _arabic(BuildContext context) =>
    Localizations.localeOf(context).languageCode == 'ar';

/// The surah's name: the server's, or the mushaf's own list.
String kgSurahName(int surah, String? name) =>
    name ??
    (surah >= 1 && surah <= surahNames.length ? surahNames[surah - 1] : '');

/// «سورة الفاتحة (١–٢)» — Arabic-Indic digits in Arabic, as the mushaf
/// numbers its ayat.
///
/// In a left-to-right sentence the surah's Arabic name is set apart with
/// bidi isolates. Without them the numbers that follow join the name's
/// right-to-left run, and "Surah الفاتحة (1–2)" is drawn with the range
/// reversed: "(2–1)".
String kgQuranRefLabel(BuildContext context, KgQuranRef reference) {
  final l10n = AppLocalizations.of(context);
  final arabic = _arabic(context);
  String n(int v) => arabic ? arabicDigits(v) : '$v';
  final range = reference.from == reference.to
      ? n(reference.from)
      : '${n(reference.from)}–${n(reference.to)}';
  final name = kgSurahName(reference.surah, reference.name);
  return l10n.programsSurahRange(arabic ? name : '\u2068$name\u2069', range);
}

/// One sentence for a refused change.
String kgChangeError(AppLocalizations l10n, Object error) {
  if (error is TgApiError) {
    switch (error.code) {
      case 'not_enrolled':
        return l10n.kgHomeErrorNotEnrolled;
      case 'week_not_found':
        return l10n.kgHomeWeekNotFound;
    }
  }
  if (kgHomeUnavailable(error)) return l10n.kgHomeUnavailable;
  return describeFailure(l10n, error);
}

/// The child's name for the screens this programme opens (the tasmee screen
/// titles its summary with it).
String kgChildName(BuildContext context, WidgetRef ref, int childId) =>
    programChildProfile(ref, childId)?.name ??
    AppLocalizations.of(context).childFallbackName;

// ── States ──────────────────────────────────────────────────────────────────

/// Paper-cut empty/status note replacing raw Unicode emoji in «روضة البيت».
class KgPaperEmptyNote extends StatelessWidget {
  const KgPaperEmptyNote({
    super.key,
    required this.text,
    this.glyph = BrandIcon.sprig,
    this.action,
    this.onAction,
  });

  final String text;
  final BrandIcon glyph;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => EmptyState(
    icon: BrandGlyph(glyph, size: 64),
    title: text,
    actionLabel: action,
    onAction: onAction,
  );
}

/// The error view for a «روضة البيت» screen. "The server does not offer the
/// programme" and "this week is not built yet" are said plainly, with no
/// retry to hammer; anything else goes through the app's usual wording.
class KgErrorView extends StatelessWidget {
  const KgErrorView({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (kgHomeUnavailable(error)) {
      return KgPaperEmptyNote(
        key: const ValueKey('kg_unavailable'),
        text: l10n.kgHomeUnavailable,
      );
    }
    final e = error;
    if (e is TgApiError && e.code == 'week_not_found') {
      return KgPaperEmptyNote(text: l10n.kgHomeWeekNotFound);
    }
    return ErrorRetryView(error: error, onRetry: onRetry);
  }
}

/// The programme's positioning: unofficial, no accreditation, does not
/// replace school. Server text, shown as given.
class KgDisclaimer extends StatelessWidget {
  const KgDisclaimer(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: Dt.s12),
      child: Material(
        key: const ValueKey('kg_disclaimer'),
        color: c.warningBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(Dt.rCard - 6),
          side: BorderSide(color: c.warningFg.withValues(alpha: .45)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Dt.s12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(
                child: Icon(Icons.info_outline, size: 20, color: c.warningFg),
              ),
              const SizedBox(width: Dt.s8),
              Expanded(
                child: ContentText(
                  text,
                  style: TextStyle(
                    color: c.warningFg,
                    fontSize: 13.5,
                    height: 1.6,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Small pieces ────────────────────────────────────────────────────────────

/// A pill whose text wraps — a Material chip keeps its label on one line,
/// which clips a long material name at 200% text.
class KgPill extends StatelessWidget {
  const KgPill(this.text, {super.key, this.strong = false, this.icon});
  final String text;
  final bool strong;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = strong ? c.primary : c.ink;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: strong ? c.primary.withValues(alpha: .12) : c.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            ExcludeSemantics(child: Icon(icon, size: 15, color: fg)),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: fg,
                fontSize: 12.5,
                height: 1.4,
                fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A small heading inside a card.
class KgLabel extends StatelessWidget {
  const KgLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Dt.s12, bottom: Dt.s4),
    child: Text(
      text,
      style: TextStyle(
        color: context.colors.textSecondary,
        fontWeight: FontWeight.w800,
        fontSize: 12.5,
        height: 1.4,
      ),
    ),
  );
}

/// A block set apart from the card by a coloured edge: what to say to the
/// child, or a text quoted from a story.
///
/// [verbatim] is for scripture and story challenges: the text is drawn
/// exactly as the server sent it, right-to-left whatever the interface
/// language, because it is Arabic and is never translated or edited.
class KgQuoteBlock extends StatelessWidget {
  const KgQuoteBlock({
    super.key,
    required this.text,
    this.label,
    this.verbatim = false,
    this.note,
  });

  final String text;
  final String? label;
  final bool verbatim;

  /// A line under the text (e.g. "shown in Arabic, as written").
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      margin: const EdgeInsets.only(top: Dt.s12),
      decoration: BoxDecoration(
        color: c.surfaceAlt,
        borderRadius: BorderRadius.circular(14),
        border: BorderDirectional(
          start: BorderSide(color: verbatim ? c.accent : c.primary, width: 4),
        ),
      ),
      padding: const EdgeInsets.all(Dt.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (label != null) ...[
            Text(
              label!,
              style: TextStyle(
                color: c.textSecondary,
                fontWeight: FontWeight.w800,
                fontSize: 12.5,
                height: 1.4,
              ),
            ),
            const SizedBox(height: Dt.s4),
          ],
          if (verbatim)
            Text(
              text,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.start,
              style: TextStyle(
                color: c.ink,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                height: 1.8,
              ),
            )
          else
            ContentText(
              text,
              style: TextStyle(
                color: c.ink,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1.7,
              ),
            ),
          if (note != null) ...[
            const SizedBox(height: Dt.s4),
            Text(
              note!,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 11.5,
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A subdued hint for the parent.
class KgTip extends StatelessWidget {
  const KgTip(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l10n = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: Dt.s12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              Icons.lightbulb_outline,
              size: 16,
              color: c.textSecondary,
              semanticLabel: l10n.kgHomeTip,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: ContentText(
              text,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 13,
                height: 1.6,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Ways out to screens that already exist ──────────────────────────────────

/// Opens the mushaf's reader at [surah]:[ayah] — the reader plays the
/// reciter. The bundled mushaf is loaded on the tap, not on every day card.
Future<void> openKgSurah(
  BuildContext context,
  WidgetRef ref, {
  required int surah,
  int ayah = 1,
}) async {
  final navigator = Navigator.of(context);
  final Map<String, List<dynamic>> data;
  try {
    data = await ref.read(quranDataProvider.future);
  } catch (_) {
    // The mushaf could not be read: its index says so in its own words.
    navigator.push(AppRoutes.quran());
    return;
  }
  navigator.push(
    AppRoutes.surahReading(
      chapterNumber: surah,
      initialVerse: ayah,
      quranData: data,
      initialReciter: kDefaultMuallimReciter,
    ),
  );
}

/// Opens «تسميع مع الوالد» for [surah] locked exclusively to gentle Sprouts mode.
Future<void> openKgTasmee(
  BuildContext context,
  WidgetRef ref, {
  required int childId,
  required int surah,
  int? from,
  int? to,
}) => startTasmee(
  context,
  ref,
  childId: childId,
  childName: kgChildName(context, ref, childId),
  surah: surah,
  fromAyah: from,
  toAyah: to,
  initialMode: RecitationMode.baraemKg,
  lockBaraemMode: true,
);

/// Opens the story [storyId] in the story reader; the shelf when the story
/// is not on this phone.
Future<void> openKgStory(
  BuildContext context,
  WidgetRef ref,
  String storyId,
) async {
  final navigator = Navigator.of(context);
  List<Story> stories;
  try {
    stories = await ref.read(storiesProvider.future);
  } catch (_) {
    stories = const [];
  }
  for (final s in stories) {
    if (s.id == storyId) {
      navigator.push(AppRoutes.storyReader(s));
      return;
    }
  }
  navigator.push(AppRoutes.storyBookshelf());
}

/// How a link leaves the app. A provider so a test can see the address
/// instead of opening a browser.
final kgHomeOpenUrlProvider = Provider<Future<bool> Function(Uri)>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);

/// The address of a week's printable sheets, or null when there are none
/// (a review week) — callers hide the button then.
Uri? kgWorksheetsUri(WidgetRef ref, String? worksheetsUrl) =>
    ref.watch(tgClientProvider).kgHomeWorksheetsUri(worksheetsUrl);

/// Resolves a repo-relative `docs/kg_home/…` media path against the API host
/// (same static `/docs` mount as `lesson-assets`). Returns null for anything
/// outside `docs/kg_home/` so no dead or external URL is ever constructed.
Uri? kgMediaUri(WidgetRef ref, String? relPath) {
  final path = relPath?.trim() ?? '';
  if (!path.startsWith('docs/kg_home/') ||
      path.contains('..') ||
      path.contains('//') ||
      path.contains('\\') ||
      path.contains(' ')) {
    return null;
  }
  return ref.watch(tgClientProvider).kgHomeWorksheetsUri('/$path');
}

/// Formats a duration in seconds as `m:ss`, using Arabic-Indic digits in
/// Arabic locale.
String kgFormatDuration(BuildContext context, int seconds) {
  final safe = seconds < 0 ? 0 : seconds;
  final m = safe ~/ 60;
  final s = safe % 60;
  if (_arabic(context)) {
    final sStr = s < 10
        ? '${arabicDigits(0)}${arabicDigits(s)}'
        : arabicDigits(s);
    return '${arabicDigits(m)}:$sStr';
  }
  return '$m:${s.toString().padLeft(2, '0')}';
}

/// Opens a letter video in the app's existing [VideoPlayerScreen] (paused on
/// the poster frame until tapped; stops cleanly at the end; no autoplay/loop).
void openKgLetterVideo(
  BuildContext context, {
  required Uri videoUri,
  required String title,
  Uri? posterUri,
}) {
  Navigator.of(context).push(
    AppRoutes.video(
      videoUri.toString(),
      title,
      thumbnailUrl: posterUri?.toString(),
    ),
  );
}

/// Opens the sheets in the browser, where the parent prints them.
Future<void> openKgWorksheets(
  BuildContext context,
  WidgetRef ref,
  Uri uri,
) async {
  final l10n = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  var opened = false;
  try {
    opened = await ref.read(kgHomeOpenUrlProvider)(uri);
  } catch (_) {
    opened = false;
  }
  if (!opened) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.kgHomeWorksheetsFailed)));
  }
}
