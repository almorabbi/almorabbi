/// Optional human-recorded audio, word cards, and Day-1 letter video widgets
/// for «روضة البيت» day cards (MOBILE_API §13.4).
///
/// Strict screen-minimal principles:
/// - Missing assets show nothing at all: no «اسمع» button without audio, no
///   image box or placeholder without an image, no video tile without a video.
/// - Zero autoplay, zero auto-loop, zero auto-next, zero points or rewards.
/// - Letter video appears ONLY on Day 1 («شاهدوا معًا») and opens the app's
///   existing [VideoPlayerScreen] on tap only.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/design_tokens.dart';
import '../data/kg_home_models.dart';
import '../providers/kg_home_media_player.dart';
import 'kg_home_widgets.dart';
import 'kg_paper_diorama.dart';

/// Renders the optional letter audio, word cards (image + audio when present,
/// plain text when absent), and Day-1-only letter video inside an Arabic
/// segment of a day card.
class KgArabicMediaSection extends ConsumerWidget {
  const KgArabicMediaSection({
    super.key,
    required this.words,
    required this.dayNumber,
    this.videoTitle,
  });

  final KgWeekWords words;
  final int dayNumber;
  final String? videoTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final soundUri = kgMediaUri(ref, words.letterSoundAudio);
    final nameUri = kgMediaUri(ref, words.letterNameAudio);
    final video = dayNumber == 1 ? words.letterVideo : null;
    final videoUri = video == null ? null : kgMediaUri(ref, video.file);
    final posterUri = video == null ? null : kgMediaUri(ref, video.poster);
    final cards = words.displayCards;

    final showLetterRow = words.stage == 'letter' && words.letter != null;
    final showWords = cards.isNotEmpty;
    final showVideo = video != null && videoUri != null;

    if (!showLetterRow && !showWords && !showVideo) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: Dt.s12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showVideo) ...[
            KgLetterVideoTile(
              videoUri: videoUri,
              posterUri: posterUri,
              durationSeconds: video.durationSeconds,
              title: videoTitle ?? words.letterName ?? words.letter ?? '',
            ),
            const SizedBox(height: Dt.s12),
          ],
          if (showLetterRow) ...[
            _LetterAudioRow(
              letter: words.letter!,
              sound: words.sound,
              letterName: words.letterName,
              soundUri: soundUri,
              nameUri: nameUri,
            ),
            if (showWords) const SizedBox(height: Dt.s12),
          ],
          if (showWords) _WordCardsWrap(cards: cards),
        ],
      ),
    );
  }
}

class _LetterAudioRow extends ConsumerWidget {
  const _LetterAudioRow({
    required this.letter,
    required this.sound,
    required this.letterName,
    required this.soundUri,
    required this.nameUri,
  });

  final String letter;
  final String? sound;
  final String? letterName;
  final Uri? soundUri;
  final Uri? nameUri;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    return KgPaperCard(
      key: const ValueKey('kg_letter_audio_row'),
      fill: c.isDark ? c.surface : c.paperIvory,
      borderColor: c.primary.withValues(alpha: .35),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      margin: EdgeInsets.zero,
      radius: 16,
      shadowOffset: const Offset(2.5, 3.5),
      child: Wrap(
        spacing: Dt.s8,
        runSpacing: Dt.s8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            sound ?? letter,
            textDirection: TextDirection.rtl,
            style: TextStyle(
              color: c.isDark ? c.primary : c.primaryDeep,
              fontSize: 30,
              fontWeight: FontWeight.w800,
              height: 1.5,
            ),
          ),
          if (letterName != null)
            Text(
              letterName!,
              textDirection: TextDirection.rtl,
              style: TextStyle(
                color: c.isDark ? c.ink : kPaperInk,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                height: 1.5,
              ),
            ),
          if (soundUri != null)
            _KgListenButton(
              buttonKey: const ValueKey('kg_listen_letter_sound'),
              uri: soundUri!,
              label: l10n.kgHomeListen,
              semanticLabel: l10n.kgHomeListenLetterSound,
            ),
          if (nameUri != null)
            _KgListenButton(
              buttonKey: const ValueKey('kg_listen_letter_name'),
              uri: nameUri!,
              label: l10n.kgHomeListenLetterName,
              semanticLabel: l10n.kgHomeListenLetterName,
            ),
        ],
      ),
    );
  }
}

class _WordCardsWrap extends ConsumerWidget {
  const _WordCardsWrap({required this.cards});
  final List<KgWordCard> cards;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Directionality(
      key: const ValueKey('kg_day_word_cards'),
      textDirection: TextDirection.rtl,
      child: Wrap(
        spacing: Dt.s8,
        runSpacing: Dt.s8,
        children: [
          for (var i = 0; i < cards.length; i++)
            _KgWordCardTile(index: i, card: cards[i]),
        ],
      ),
    );
  }
}

class _KgWordCardTile extends ConsumerWidget {
  const _KgWordCardTile({required this.index, required this.card});

  final int index;
  final KgWordCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final imageUri = card.pointToBody ? null : kgMediaUri(ref, card.image);
    final audioUri = kgMediaUri(ref, card.audio);

    return ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 92, maxWidth: 168),
      child: KgPaperCard(
        key: ValueKey('kg_word_card_$index'),
        fill: c.isDark ? c.surface : c.paperIvory,
        borderColor: c.primary.withValues(alpha: .32),
        radius: 15,
        shadowOffset: const Offset(2.5, 3.5),
        padding: EdgeInsets.all(imageUri != null || card.pointToBody ? 8 : 10),
        margin: EdgeInsets.zero,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (imageUri != null) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.network(
                  imageUri.toString(),
                  key: ValueKey('kg_word_image_$index'),
                  width: 96,
                  height: 96,
                  fit: BoxFit.cover,
                  // Degrade cleanly to text-only if the image fails to load.
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
              const SizedBox(height: 6),
            ] else if (card.pointToBody) ...[
              Container(
                key: ValueKey('kg_word_point_to_body_$index'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: .12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: Icon(
                        Icons.touch_app_outlined,
                        size: 16,
                        color: c.isDark ? c.primary : c.primaryDeep,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        l10n.kgHomePointToBody(card.word),
                        textDirection: TextDirection.rtl,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: c.isDark ? c.primary : c.primaryDeep,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
            ],
            Text(
              card.word,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.isDark ? c.ink : kPaperInk,
                fontSize: 20,
                fontWeight: FontWeight.w800,
                height: 1.8,
              ),
            ),
            if (audioUri != null) ...[
              const SizedBox(height: 6),
              _KgListenButton(
                buttonKey: ValueKey('kg_listen_word_$index'),
                uri: audioUri,
                label: l10n.kgHomeListen,
                semanticLabel: l10n.kgHomeListenWord(card.word),
                compact: true,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Compact «اسمع» / «إيقاف» button for a single human-recorded audio clip.
class _KgListenButton extends ConsumerWidget {
  const _KgListenButton({
    required this.buttonKey,
    required this.uri,
    required this.label,
    required this.semanticLabel,
    this.compact = false,
  });

  final Key buttonKey;
  final Uri uri;
  final String label;
  final String semanticLabel;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final audioState = ref.watch(kgHomeAudioProvider);
    final playing = audioState.isPlaying(uri);
    final loading = audioState.isLoading(uri);

    Future<void> onTap() async {
      final messenger = ScaffoldMessenger.of(context);
      final ok = await ref.read(kgHomeAudioProvider.notifier).toggle(uri);
      if (!ok) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(l10n.kgHomeAudioError)));
      }
    }

    return Semantics(
      button: true,
      excludeSemantics: true,
      onTap: onTap,
      label: playing ? l10n.kgHomeStopAudio : semanticLabel,
      child: OutlinedButton.icon(
        key: buttonKey,
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          tapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: compact ? VisualDensity.compact : VisualDensity.standard,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 12,
            vertical: compact ? 8 : 10,
          ),
          minimumSize: const Size(Dt.minTouch, Dt.minTouch),
        ),
        icon: loading
            ? const SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(
                playing ? Icons.stop_rounded : Icons.volume_up_outlined,
                size: 18,
              ),
        label: Text(playing ? l10n.kgHomeStopAudio : label),
      ),
    );
  }
}

/// Single Day-1-only letter video tile («شاهدوا معًا»).
///
/// Opens the existing [VideoPlayerScreen] only when tapped; zero autoplay,
/// zero loop, zero next video.
class KgLetterVideoTile extends StatelessWidget {
  const KgLetterVideoTile({
    super.key,
    required this.videoUri,
    required this.title,
    this.posterUri,
    this.durationSeconds,
  });

  final Uri videoUri;
  final String title;
  final Uri? posterUri;
  final int? durationSeconds;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;

    return Material(
      key: const ValueKey('kg_letter_video_tile'),
      color: c.surfaceAlt,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: c.primary.withValues(alpha: .35)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => openKgLetterVideo(
          context,
          videoUri: videoUri,
          title: title.isEmpty ? l10n.kgHomeWatchTogether : title,
          posterUri: posterUri,
        ),
        child: Padding(
          padding: const EdgeInsets.all(Dt.s12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _PosterBox(posterUri: posterUri),
              const SizedBox(width: Dt.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          l10n.kgHomeWatchTogether,
                          style: TextStyle(
                            color: c.isDark ? c.primary : c.primaryDeep,
                            fontWeight: FontWeight.w800,
                            fontSize: 15,
                            height: 1.4,
                          ),
                        ),
                        if (durationSeconds != null)
                          KgPill(
                            kgFormatDuration(context, durationSeconds!),
                            icon: Icons.schedule,
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      l10n.kgHomeLetterVideoHint,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 12.5,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: Dt.s8),
              ExcludeSemantics(
                child: Icon(
                  Icons.play_circle_filled_rounded,
                  size: 32,
                  color: c.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PosterBox extends StatelessWidget {
  const _PosterBox({required this.posterUri});
  final Uri? posterUri;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget fallback() => Container(
      width: 64,
      height: 64,
      decoration: BoxDecoration(
        color: c.primary.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(Icons.ondemand_video_rounded, color: c.primary, size: 30),
    );

    if (posterUri == null) return fallback();
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.network(
        posterUri.toString(),
        key: const ValueKey('kg_letter_video_poster'),
        width: 64,
        height: 64,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback(),
      ),
    );
  }
}
