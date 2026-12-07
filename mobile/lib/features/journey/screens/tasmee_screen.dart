/// «تسميع مع الوالد» + التسميع الذكي الأوفلاين (docs/TASMEE_WITH_PARENT.md):
/// manual parent-marked recitation alongside optional on-device TajweedFormer V4
/// checking for Al-Fatiha and Juz Amma. Audio is processed locally once the
/// encrypted model is downloaded on demand; no coins, stars or badges.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/analytics.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_colors.dart';
import '../../quran/models/surah_names.dart';
import '../../quran/providers/quran_providers.dart';
import '../../routine/providers/child_mode_providers.dart';
import '../data/tasmee_store.dart';
import '../providers/journey_providers.dart';
import '../services/tajweed_feedback_engine.dart';
import '../services/tajweed_recitation_engine.dart';
import '../../program/data/review_prompt.dart';

/// Longest passage offered whole; above it the parent picks a range.
const int kTasmeeWholeSurahMax = 20;
const int kTasmeeDefaultRange = 10;

const _arabicDigits = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
String _ar(int n) =>
    n.toString().split('').map((d) => _arabicDigits[int.parse(d)]).join();

/// How each kind of slip looks: a colour and an icon, so it never relies on
/// colour alone.
const Map<SlipType, (Color, IconData)> slipStyle = {
  SlipType.omit: (Color(0xFFD9534F), Icons.remove_circle_outline),
  SlipType.add: (Color(0xFFE0A100), Icons.add_circle_outline),
  SlipType.swap: (Color(0xFF6A5ACD), Icons.swap_horiz),
  SlipType.hesitate: (Color(0xFF6B7B78), Icons.more_horiz),
};

String slipLabel(AppLocalizations l10n, SlipType t) => switch (t) {
  SlipType.omit => l10n.tasmeeSlipOmit,
  SlipType.add => l10n.tasmeeSlipAdd,
  SlipType.swap => l10n.tasmeeSlipSwap,
  SlipType.hesitate => l10n.tasmeeSlipHesitate,
};

/// Opens a session for [surah]: whole when short, otherwise after the parent
/// picks the verses (first [kTasmeeDefaultRange] preselected).
///
/// A caller that already knows the passage («روضة البيت»: the ayat memorised
/// so far) gives [fromAyah] and [toAyah], and no range is asked for.
Future<void> startTasmee(
  BuildContext context,
  WidgetRef ref, {
  required int childId,
  required String childName,
  required int surah,
  int? fromAyah,
  int? toAyah,
  RecitationMode initialMode = RecitationMode.baraemKg,
  bool lockBaraemMode = false,
}) async {
  final data = await ref.read(quranDataProvider.future);
  final count = (data['$surah'] ?? const []).length;
  if (count == 0 || !context.mounted) return;
  var from = 1, to = count;
  if (fromAyah != null && toAyah != null) {
    from = fromAyah.clamp(1, count);
    to = toAyah.clamp(from, count);
  } else if (count > kTasmeeWholeSurahMax) {
    final picked = await showModalBottomSheet<(int, int)>(
      context: context,
      builder: (_) => _RangeSheet(count: count),
    );
    if (picked == null) return;
    (from, to) = picked;
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => TasmeeScreen(
        childId: childId,
        childName: childName,
        surah: surah,
        from: from,
        to: to,
        initialMode: lockBaraemMode ? RecitationMode.baraemKg : initialMode,
        lockBaraemMode: lockBaraemMode,
      ),
    ),
  );
}

class _RangeSheet extends StatefulWidget {
  const _RangeSheet({required this.count});
  final int count;

  @override
  State<_RangeSheet> createState() => _RangeSheetState();
}

class _RangeSheetState extends State<_RangeSheet> {
  late int _from = 1;
  late int _to = kTasmeeDefaultRange.clamp(1, widget.count);

  Widget _pick(
    String label,
    int value,
    ValueChanged<int> onChanged, {
    int min = 1,
  }) => Row(
    children: [
      Expanded(child: Text(label)),
      DropdownButton<int>(
        value: value,
        items: [
          for (var i = min; i <= widget.count; i++)
            DropdownMenuItem(value: i, child: Text('$i')),
        ],
        onChanged: (v) => v == null ? null : setState(() => onChanged(v)),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.tasmeeRangeTitle,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            _pick(l10n.tasmeeFrom, _from, (v) {
              _from = v;
              if (_to < v) _to = v;
            }),
            _pick(l10n.tasmeeTo, _to, (v) => _to = v, min: _from),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.of(context).pop((_from, _to)),
              child: Text(l10n.tasmeeStart),
            ),
          ],
        ),
      ),
    );
  }
}

class TasmeeScreen extends ConsumerStatefulWidget {
  const TasmeeScreen({
    super.key,
    required this.childId,
    required this.childName,
    required this.surah,
    required this.from,
    required this.to,
    this.initialMode = RecitationMode.baraemKg,
    this.lockBaraemMode = false,
  });

  final int childId;
  final String childName;
  final int surah;
  final int from;
  final int to;
  final RecitationMode initialMode;
  final bool lockBaraemMode;

  @override
  ConsumerState<TasmeeScreen> createState() => _TasmeeScreenState();
}

class _TasmeeScreenState extends ConsumerState<TasmeeScreen> {
  static const Set<String> _networkOrModelErrors = {
    'needs_connection',
    'network_not_permitted',
    'download_failed',
    'model_missing',
    'model_invalid',
    'signature_invalid',
    'checksum_mismatch',
    'model_unavailable',
    'model_incompatible',
  };

  /// `ayah:word` → the slip the parent marked there.
  final Map<String, SlipType> _marks = {};
  late RecitationMode _mode = widget.lockBaraemMode
      ? RecitationMode.baraemKg
      : widget.initialMode;

  RecitationMode _activeModeFor(bool inChildMode) =>
      (widget.lockBaraemMode || inChildMode) ? RecitationMode.baraemKg : _mode;
  bool _smartExpanded = false;
  RecitationSessionHandle? _session;
  StreamSubscription<RecitationChunk>? _chunkSub;
  StreamSubscription<RecitationStopReason>? _endSub;
  TasmeeFeedbackResult? _liveFeedback;
  List<TasmeeWordRef> _expectedWords = const [];
  bool _sessionStoppedWithFeedback = false;

  @override
  void initState() {
    super.initState();
    Analytics.tasmeeStarted(widget.surah, widget.to - widget.from + 1);
    final engine = ref.read(recitationEngineProvider);
    if (engine.isConfigured) {
      unawaited(engine.checkAvailability());
    }
  }

  @override
  void dispose() {
    unawaited(_stopSmartSession(cancel: true));
    super.dispose();
  }

  Future<void> _stopSmartSession({bool cancel = false}) async {
    final s = _session;
    _session = null;
    final cSub = _chunkSub;
    _chunkSub = null;
    final eSub = _endSub;
    _endSub = null;
    if (s != null) {
      try {
        if (cancel) {
          await s.cancel();
        } else {
          await s.finish();
        }
      } catch (_) {}
    }
    await cSub?.cancel();
    await eSub?.cancel();
  }

  Future<void> _toggleSmartExpanded() async {
    setState(() => _smartExpanded = !_smartExpanded);
    if (_smartExpanded) {
      await ref.read(recitationEngineProvider).checkAvailability();
    }
  }

  Future<void> _downloadModel() async {
    try {
      await ref.read(recitationEngineProvider).ensureModel();
    } catch (_) {}
  }

  Future<void> _startSmartListening() async {
    final engine = ref.read(recitationEngineProvider);
    TasmeeRefRepository? refs;
    try {
      refs = await ref.read(tasmeeRefRepositoryProvider.future);
    } catch (_) {
      refs = null;
    }
    final expectedWords =
        refs?.wordsForRange(widget.surah, widget.from, widget.to) ?? const [];
    final evalMode = _activeModeFor(ref.read(childModeProvider).active);

    await _stopSmartSession(cancel: true);
    try {
      final handle = await engine.startListening();
      if (!mounted) {
        await handle.cancel();
        return;
      }
      _session = handle;
      setState(() {
        _expectedWords = expectedWords;
        _sessionStoppedWithFeedback = false;
        _liveFeedback = expectedWords.isEmpty
            ? null
            : TasmeeFeedbackEvaluator.evaluate(
                mode: evalMode,
                expectedWords: expectedWords,
                decodedTokens: const [],
              );
      });

      _chunkSub = handle.chunks.listen((chunk) {
        if (!mounted) return;
        final currentMode = _activeModeFor(ref.read(childModeProvider).active);
        final res = expectedWords.isEmpty
            ? null
            : TasmeeFeedbackEvaluator.evaluate(
                mode: currentMode,
                expectedWords: expectedWords,
                decodedTokens: chunk.tokens,
                heads: chunk.heads,
                isFinal: chunk.isFinal,
              );
        setState(() {
          if (chunk.isFinal) {
            _sessionStoppedWithFeedback = true;
          }
          _liveFeedback = res;
        });
      });

      _endSub = handle.ended.listen((_) {
        if (mounted) {
          unawaited(_chunkSub?.cancel());
          _chunkSub = null;
          _session = null;
          setState(() {
            _sessionStoppedWithFeedback = true;
          });
        }
      });
    } catch (_) {}
  }

  Future<void> _stopSmartListening() async {
    await _stopSmartSession(cancel: false);
    if (mounted) {
      setState(() {
        _sessionStoppedWithFeedback = true;
      });
    }
  }

  Future<void> _mark(int ayah, int word, String text) async {
    final l10n = AppLocalizations.of(context);
    final key = '$ayah:$word';
    final current = _marks[key];
    final choice = await showModalBottomSheet<Object>(
      context: context,
      // Five rows and the word itself: on a short phone (or landscape) the
      // default 9/16-height sheet cannot hold them, so it scrolls.
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  text,
                  textDirection: TextDirection.rtl,
                  style: GoogleFonts.amiriQuran(fontSize: 26),
                ),
              ),
              for (final t in SlipType.values)
                ListTile(
                  key: ValueKey('slip-${t.name}'),
                  leading: Icon(slipStyle[t]!.$2, color: slipStyle[t]!.$1),
                  title: Text(slipLabel(l10n, t)),
                  selected: current == t,
                  onTap: () => Navigator.of(ctx).pop(t),
                ),
              if (current != null)
                ListTile(
                  key: const ValueKey('slip-clear'),
                  leading: const Icon(Icons.close),
                  title: Text(l10n.tasmeeSlipClear),
                  onTap: () => Navigator.of(ctx).pop(_clear),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    setState(() {
      if (choice is SlipType) {
        _marks[key] = choice;
      } else if (identical(choice, _clear)) {
        _marks.remove(key);
      }
    });
  }

  /// "Remove the mark" — a value of its own, since null means "dismissed".
  static const Object _clear = _Clear();

  Future<void> _finish() async {
    final l10n = AppLocalizations.of(context);
    final counts = {
      for (final t in SlipType.values)
        t: _marks.values.where((v) => v == t).length,
    };
    final ayat =
        (_marks.keys.map((k) => int.parse(k.split(':').first)).toSet().toList()
          ..sort());
    final save = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.tasmeeSummaryTitle),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: _marks.isEmpty
              ? [Text(l10n.tasmeeSummaryClean)]
              : [
                  Text(
                    l10n.tasmeeSummaryCounts(
                      counts[SlipType.omit]!,
                      counts[SlipType.add]!,
                      counts[SlipType.swap]!,
                      counts[SlipType.hesitate]!,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(l10n.tasmeeSummaryAyat(ayat.join('، '))),
                ],
        ),
        actions: [
          FilledButton(
            key: const ValueKey('tasmee-save'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(l10n.tasmeeSave),
          ),
        ],
      ),
    );
    if (save != true || !mounted) return;
    final session = TasmeeSession(
      at: DateTime.now(),
      from: widget.from,
      to: widget.to,
      marks: [
        for (final entry in _marks.entries)
          TasmeeMark(
            ayah: int.parse(entry.key.split(':').first),
            word: int.parse(entry.key.split(':').last),
            type: entry.value,
          ),
      ],
    );
    await ref
        .read(tasmeeProvider(widget.childId).notifier)
        .add(widget.surah, session);
    Analytics.tasmeeFinished(widget.surah, _marks.length);
    await ReviewPrompt.recordMoment();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final verses = ref
        .watch(quranDataProvider)
        .maybeWhen(
          data: (d) => d['${widget.surah}'] ?? const [],
          orElse: () => const [],
        );
    final shown = [
      for (final v in verses)
        if ((v['verse'] as num) >= widget.from &&
            (v['verse'] as num) <= widget.to)
          v,
    ];
    final engine = ref.watch(recitationEngineProvider);
    return ValueListenableBuilder<RecitationEngineState>(
      valueListenable: engine.state,
      builder: (context, engineState, _) {
        final compactActive =
            engineState.phase == RecitationEnginePhase.listening ||
            _liveFeedback != null;
        return Scaffold(
          appBar: AppBar(
            toolbarHeight: 46,
            title: Text(
              l10n.tasmeeTitle(surahNames[widget.surah - 1]),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            actions: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 12),
                child: Center(
                  child: FilledButton(
                    key: const ValueKey('tasmee-finish'),
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 6,
                      ),
                    ),
                    onPressed: shown.isEmpty ? null : _finish,
                    child: Text(
                      l10n.tasmeeFinish,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              _buildSmartTasmeeCard(l10n),
              if (!_smartExpanded && !compactActive)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 2),
                  child: Row(
                    children: [
                      Icon(
                        Icons.hearing_outlined,
                        color: c.textSecondary,
                        size: 16,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          l10n.tasmeeHint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: c.textSecondary, fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 16),
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final ayah = (shown[i]['verse'] as num).toInt();
                    final words = ayahWords('${shown[i]['text']}');
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Directionality(
                        textDirection: TextDirection.rtl,
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            for (var w = 0; w < words.length; w++)
                              _Word(
                                key: ValueKey('w-$ayah-$w'),
                                text: words[w],
                                slip: _marks['$ayah:$w'],
                                matchStatus:
                                    _liveFeedback?.wordStates['$ayah:$w'],
                                onTap: () => _mark(ayah, w, words[w]),
                              ),
                            Text(
                              ' ﴿${_ar(ayah)}﴾ ',
                              style: TextStyle(
                                fontSize: 18,
                                color: c.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSmartTasmeeCard(AppLocalizations l10n) {
    final c = context.colors;
    final engine = ref.watch(recitationEngineProvider);
    final inChildMode = ref.watch(childModeProvider.select((s) => s.active));
    final lockedBaraem = widget.lockBaraemMode || inChildMode;
    final activeMode = _activeModeFor(inChildMode);
    final baraemSelected = activeMode == RecitationMode.baraemKg;
    final itqanSelected = activeMode == RecitationMode.itqanTajweed;
    final modeLabel = baraemSelected
        ? l10n.a2uiSurahModeBaraem
        : l10n.a2uiSurahModeItqan;
    return ValueListenableBuilder<RecitationEngineState>(
      valueListenable: engine.state,
      builder: (context, state, _) {
        final isListening = state.phase == RecitationEnginePhase.listening;
        final compactActive = isListening || _liveFeedback != null;
        return Container(
          key: const ValueKey('tasmee-smart-card'),
          margin: const EdgeInsets.fromLTRB(16, 6, 16, 2),
          decoration: BoxDecoration(
            color: c.surfaceAlt,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: c.primary.withValues(alpha: .35)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                key: const ValueKey('tasmee-smart-toggle'),
                borderRadius: BorderRadius.circular(14),
                onTap: _toggleSmartExpanded,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        isListening
                            ? Icons.graphic_eq_rounded
                            : Icons.mic_none_rounded,
                        color: c.primary,
                        size: 19,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.tasmeeSmartTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.ink,
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: c.warningBg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          modeLabel,
                          style: TextStyle(
                            color: c.warningFg,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _smartExpanded
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        size: 20,
                        color: c.ink,
                      ),
                    ],
                  ),
                ),
              ),
              if (_smartExpanded)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (lockedBaraem)
                                  Semantics(
                                    selected: true,
                                    child: Container(
                                      key: const ValueKey('tasmee-mode-baraem'),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.primary,
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.check_rounded,
                                            size: 15,
                                            color: c.onPrimary,
                                          ),
                                          const SizedBox(width: 5),
                                          Flexible(
                                            child: Text(
                                              l10n.a2uiSurahModeBaraem,
                                              style: TextStyle(
                                                color: c.onPrimary,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                else ...[
                                  ChoiceChip(
                                    key: const ValueKey('tasmee-mode-baraem'),
                                    label: Text(l10n.a2uiSurahModeBaraem),
                                    selected: baraemSelected,
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    backgroundColor: c.surface,
                                    selectedColor: c.primary,
                                    checkmarkColor: c.onPrimary,
                                    side: BorderSide(
                                      color: c.primary.withValues(alpha: .35),
                                    ),
                                    labelStyle: TextStyle(
                                      color:
                                          baraemSelected ? c.onPrimary : c.ink,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                    onSelected: (_) => setState(
                                      () => _mode = RecitationMode.baraemKg,
                                    ),
                                  ),
                                  ChoiceChip(
                                    key: const ValueKey('tasmee-mode-itqan'),
                                    label: Text(l10n.a2uiSurahModeItqan),
                                    selected: itqanSelected,
                                    visualDensity: VisualDensity.compact,
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    backgroundColor: c.surface,
                                    selectedColor: c.primary,
                                    checkmarkColor: c.onPrimary,
                                    side: BorderSide(
                                      color: c.primary.withValues(alpha: .35),
                                    ),
                                    labelStyle: TextStyle(
                                      color:
                                          itqanSelected ? c.onPrimary : c.ink,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 12,
                                    ),
                                    onSelected: (_) => setState(
                                      () => _mode = RecitationMode.itqanTajweed,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (engine.isConfigured &&
                              state.phase !=
                                  RecitationEnginePhase.downloading &&
                              !isListening)
                            IconButton(
                              key: const ValueKey('tasmee-smart-sharing'),
                              tooltip: l10n.tasmeeSmartSharingBtn,
                              visualDensity: VisualDensity.compact,
                              constraints: const BoxConstraints(
                                minWidth: 34,
                                minHeight: 34,
                              ),
                              padding: EdgeInsets.zero,
                              onPressed: () =>
                                  unawaited(engine.openSharingSettings()),
                              icon: Icon(
                                Icons.privacy_tip_outlined,
                                size: 18,
                                color: c.ink,
                              ),
                            ),
                        ],
                      ),
                      if (!compactActive) ...[
                        const SizedBox(height: 3),
                        Text(
                          baraemSelected
                              ? l10n.tasmeeSmartBaraemDesc
                              : l10n.tasmeeSmartItqanDesc,
                          style: TextStyle(
                            color: c.ink,
                            fontSize: 11,
                            height: 1.25,
                          ),
                        ),
                      ],
                      const SizedBox(height: 5),
                      ..._buildSmartControls(l10n, engine, state),
                      if (_liveFeedback != null) ...[
                        const SizedBox(height: 5),
                        _buildLiveFeedbackPanel(
                          l10n,
                          _liveFeedback!,
                          isListening: isListening,
                        ),
                      ],
                      if (!compactActive) ...[
                        const SizedBox(height: 4),
                        Text(
                          l10n.tasmeeSmartDisclaimer,
                          key: const ValueKey('tasmee-smart-disclaimer'),
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 10,
                            height: 1.2,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _buildSmartControls(
    AppLocalizations l10n,
    RecitationEngine engine,
    RecitationEngineState state,
  ) {
    final c = context.colors;
    final repoAsync = ref.watch(tasmeeRefRepositoryProvider);
    final isSupported = repoAsync.maybeWhen(
      data: (repo) => repo.supportsSurah(widget.surah),
      orElse: () => true,
    );
    if (!isSupported && state.phase != RecitationEnginePhase.unconfigured) {
      return [
        Container(
          key: const ValueKey('tasmee-smart-unsupported'),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            l10n.tasmeeSmartSurahUnsupported,
            style: TextStyle(color: c.ink, fontSize: 12.5),
          ),
        ),
      ];
    }
    switch (state.phase) {
      case RecitationEnginePhase.unconfigured:
        return [
          Container(
            key: const ValueKey('tasmee-smart-unconfigured'),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: c.surface,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              l10n.tasmeeSmartKeyMissing,
              style: TextStyle(color: c.ink, fontSize: 12.5),
            ),
          ),
        ];
      case RecitationEnginePhase.notDownloaded:
      case RecitationEnginePhase.needsConnection:
        return [
          if (state.phase == RecitationEnginePhase.needsConnection)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                l10n.tasmeeSmartNeedsConn,
                style: TextStyle(color: c.ink, fontSize: 12),
              ),
            ),
          FilledButton.icon(
            key: const ValueKey('tasmee-smart-download'),
            style: FilledButton.styleFrom(
              backgroundColor: c.primary,
              foregroundColor: c.onPrimary,
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
            ),
            onPressed: _downloadModel,
            icon: const Icon(Icons.download_for_offline_outlined, size: 18),
            label: Text(l10n.tasmeeSmartDownloadBtn),
          ),
        ];
      case RecitationEnginePhase.downloading:
        return [
          LinearProgressIndicator(
            value: state.totalBytes > 0
                ? state.downloadedBytes / state.totalBytes
                : null,
            color: c.primary,
            backgroundColor: c.track,
          ),
          const SizedBox(height: 6),
          Text(
            l10n.tasmeeSmartDownloading(state.downloadPercent),
            style: TextStyle(color: c.ink, fontSize: 12.5),
          ),
        ];
      case RecitationEnginePhase.ready:
        return [
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('tasmee-smart-listen'),
                  style: FilledButton.styleFrom(
                    backgroundColor: c.primary,
                    foregroundColor: c.onPrimary,
                    visualDensity: VisualDensity.compact,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                  onPressed: _startSmartListening,
                  icon: const Icon(Icons.mic_rounded, size: 18),
                  label: Text(l10n.tasmeeSmartStartBtn),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                key: const ValueKey('tasmee-smart-delete'),
                tooltip: l10n.tasmeeSmartRemoveBtn,
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                padding: EdgeInsets.zero,
                onPressed: () => unawaited(engine.removeModel()),
                icon: Icon(Icons.delete_outline, size: 19, color: c.ink),
              ),
            ],
          ),
        ];
      case RecitationEnginePhase.listening:
        return [
          FilledButton.icon(
            key: const ValueKey('tasmee-smart-stop'),
            style: FilledButton.styleFrom(
              backgroundColor: c.primary,
              foregroundColor: c.onPrimary,
              visualDensity: VisualDensity.compact,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
            ),
            onPressed: _stopSmartListening,
            icon: const Icon(Icons.stop_circle_outlined, size: 18),
            label: Text(l10n.tasmeeSmartStopBtn),
          ),
        ];
      case RecitationEnginePhase.error:
        final code = state.errorCode ?? '';
        if (code == 'invalid_key') {
          return [
            Text(
              l10n.tasmeeSmartKeyMissing,
              key: const ValueKey('tasmee-smart-error-text'),
              style: TextStyle(color: c.ink, fontSize: 12.5),
            ),
          ];
        }
        final isNetworkOrModel = _networkOrModelErrors.contains(code);
        final isMicError =
            code == 'microphone_denied' || code == 'microphone_unavailable';
        final msg = isNetworkOrModel
            ? l10n.tasmeeSmartNeedsConn
            : isMicError
                ? l10n.tasmeeSmartMicError
                : l10n.tasmeeSmartEngineError;
        return [
          Text(
            msg,
            key: const ValueKey('tasmee-smart-error-text'),
            style: TextStyle(color: c.ink, fontSize: 12.5),
          ),
          const SizedBox(height: 6),
          OutlinedButton(
            key: const ValueKey('tasmee-smart-error-action'),
            style: OutlinedButton.styleFrom(foregroundColor: c.ink),
            onPressed: isNetworkOrModel
                ? _downloadModel
                : () => unawaited(engine.checkAvailability()),
            child: Text(
              isNetworkOrModel ? l10n.tasmeeSmartDownloadBtn : l10n.retry,
            ),
          ),
        ];
    }
  }

  String? _wordTextForKey(String? key) {
    if (key == null) return null;
    for (final w in _expectedWords) {
      if (w.key == key) return w.text;
    }
    return null;
  }

  String? _firstRetryWordText(TasmeeFeedbackResult res) {
    for (final w in _expectedWords) {
      if (res.wordStates[w.key] == WordMatchStatus.tryAgainGently) {
        return w.text;
      }
    }
    return null;
  }

  Widget _buildLiveFeedbackPanel(
    AppLocalizations l10n,
    TasmeeFeedbackResult res, {
    required bool isListening,
  }) {
    final c = context.colors;
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    final retryWord = res.hasGentleRetry ? _firstRetryWordText(res) : null;
    final currentWord = !res.hasGentleRetry && isListening
        ? _wordTextForKey(res.currentWordKey)
        : null;
    final stoppedCleanly =
        !res.hasGentleRetry &&
        (!isListening || _sessionStoppedWithFeedback) &&
        res.matchedCount > 0;

    final String headline;
    if (res.hasGentleRetry) {
      headline = retryWord != null
          ? l10n.tasmeeSmartRetryWord(retryWord)
          : l10n.tasmeeSmartEncourageRetry;
    } else if (stoppedCleanly && res.matchedCount >= res.totalWords) {
      headline = l10n.tasmeeSmartCompletedClean(res.totalWords);
    } else if (stoppedCleanly) {
      headline = l10n.tasmeeSmartPartialCleanStop(
        res.matchedCount,
        res.totalWords,
      );
    } else {
      headline = l10n.tasmeeSmartEncourageClean;
    }

    final progressLine = [
      if (res.totalWords > 0)
        l10n.tasmeeSmartProgressWords(res.matchedCount, res.totalWords),
      if (currentWord != null) l10n.tasmeeSmartCurrentWord(currentWord),
    ].join(' · ');

    return Container(
      key: const ValueKey('tasmee-smart-feedback'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: res.hasGentleRetry
            ? c.warningBg
            : c.primary.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            headline,
            style: TextStyle(
              color: res.hasGentleRetry ? c.warningFg : c.ink,
              fontWeight: FontWeight.w700,
              fontSize: 12,
              height: 1.35,
            ),
          ),
          if (progressLine.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              progressLine,
              key: const ValueKey('tasmee-smart-progress-summary'),
              style: TextStyle(
                color: res.hasGentleRetry ? c.warningFg : c.textSecondary,
                fontSize: 11,
              ),
            ),
          ],
          if (res.mode == RecitationMode.itqanTajweed &&
              res.cues.isNotEmpty) ...[
            const SizedBox(height: 4),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var idx = 0; idx < res.cues.length; idx++) ...[
                    if (idx > 0) const SizedBox(width: 6),
                    Chip(
                      visualDensity: VisualDensity.compact,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      backgroundColor: c.surface,
                      side: BorderSide(color: c.primary.withValues(alpha: .4)),
                      label: Text(
                        '${res.cues[idx].wordText}: ${isAr ? res.cues[idx].labelAr : res.cues[idx].labelEn}',
                        style: TextStyle(
                          fontSize: 11,
                          color: c.ink,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Clear {
  const _Clear();
}

class _Word extends StatelessWidget {
  const _Word({
    super.key,
    required this.text,
    required this.slip,
    this.matchStatus,
    required this.onTap,
  });

  final String text;
  final SlipType? slip;
  final WordMatchStatus? matchStatus;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = slip == null ? null : slipStyle[slip]!;
    final BoxDecoration? decoration;
    if (style != null) {
      decoration = BoxDecoration(
        color: style.$1.withValues(alpha: .12),
        border: Border(bottom: BorderSide(color: style.$1, width: 3)),
        borderRadius: BorderRadius.circular(6),
      );
    } else {
      decoration = switch (matchStatus) {
        WordMatchStatus.matched => BoxDecoration(
            color: c.primary.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(6),
          ),
        WordMatchStatus.current => BoxDecoration(
            color: c.warningBg,
            borderRadius: BorderRadius.circular(6),
          ),
        WordMatchStatus.tryAgainGently => BoxDecoration(
            color: c.accent.withValues(alpha: .18),
            border: Border(
              bottom: BorderSide(color: c.accentDeep, width: 2.5),
            ),
            borderRadius: BorderRadius.circular(6),
          ),
        WordMatchStatus.pending || null => null,
      };
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        decoration: decoration,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              text,
              style: GoogleFonts.amiriQuran(
                fontSize: 26,
                height: 1.9,
                color: c.ink,
              ),
            ),
            if (style != null) Icon(style.$2, size: 14, color: style.$1),
          ],
        ),
      ),
    );
  }
}
