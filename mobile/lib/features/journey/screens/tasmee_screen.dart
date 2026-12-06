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
import '../../../theme/app_theme.dart';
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
  static const Color _noorEmerald = Color(0xFF0F6B5C);
  static const Color _noorDeepTeal = Color(0xFF094A40);
  static const Color _noorCream = Color(0xFFFBF1DE);
  static const Color _noorGold = Color(0xFFF7C548);
  static const Color _noorCoral = Color(0xFFF4A492);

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
  String? _lastHeardTokensText;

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
        _lastHeardTokensText = null;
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
          _lastHeardTokensText = [
            for (final t in chunk.tokens)
              if (t.name != '|' && t.name != '<blk>') t.name,
          ].join(' ');
          _liveFeedback = res;
        });
      });

      _endSub = handle.ended.listen((_) {
        if (mounted) {
          unawaited(_chunkSub?.cancel());
          _chunkSub = null;
          _session = null;
        }
      });
    } catch (_) {}
  }

  Future<void> _stopSmartListening() async {
    await _stopSmartSession(cancel: false);
    if (mounted) setState(() {});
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
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.tasmeeTitle(surahNames[widget.surah - 1])),
      ),
      body: Column(
        children: [
          _buildSmartTasmeeCard(l10n),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                Icon(
                  Icons.hearing_outlined,
                  color: AppTheme.textSecondary,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.tasmeeHint,
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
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
                            matchStatus: _liveFeedback?.wordStates['$ayah:$w'],
                            onTap: () => _mark(ayah, w, words[w]),
                          ),
                        Text(
                          ' ﴿${_ar(ayah)}﴾ ',
                          style: TextStyle(
                            fontSize: 18,
                            color: AppTheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('tasmee-finish'),
                  onPressed: shown.isEmpty ? null : _finish,
                  child: Text(l10n.tasmeeFinish),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSmartTasmeeCard(AppLocalizations l10n) {
    final engine = ref.watch(recitationEngineProvider);
    final inChildMode = ref.watch(childModeProvider.select((s) => s.active));
    final lockedBaraem = widget.lockBaraemMode || inChildMode;
    final activeMode = _activeModeFor(inChildMode);
    final modeLabel = activeMode == RecitationMode.baraemKg
        ? l10n.tasmeeSmartModeBaraem
        : l10n.tasmeeSmartModeItqan;
    return ValueListenableBuilder<RecitationEngineState>(
      valueListenable: engine.state,
      builder: (context, state, _) {
        return Container(
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 4),
          decoration: BoxDecoration(
            color: _noorCream,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: _noorEmerald.withValues(alpha: .35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                key: const ValueKey('tasmee-smart-toggle'),
                borderRadius: BorderRadius.circular(14),
                onTap: _toggleSmartExpanded,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.mic_none_rounded,
                        color: _noorEmerald,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.tasmeeSmartTitle,
                          style: const TextStyle(
                            color: _noorDeepTeal,
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: _noorGold.withValues(alpha: .35),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          modeLabel,
                          style: const TextStyle(
                            color: _noorDeepTeal,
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
                        color: _noorDeepTeal,
                      ),
                    ],
                  ),
                ),
              ),
              if (_smartExpanded)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 280),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            ChoiceChip(
                              key: const ValueKey('tasmee-mode-baraem'),
                              label: Text(l10n.tasmeeSmartModeBaraem),
                              selected: activeMode == RecitationMode.baraemKg,
                              selectedColor: _noorGold.withValues(alpha: .45),
                              onSelected: lockedBaraem
                                  ? null
                                  : (_) => setState(
                                      () => _mode = RecitationMode.baraemKg,
                                    ),
                            ),
                            if (!lockedBaraem)
                              ChoiceChip(
                                key: const ValueKey('tasmee-mode-itqan'),
                                label: Text(l10n.tasmeeSmartModeItqan),
                                selected:
                                    activeMode == RecitationMode.itqanTajweed,
                                selectedColor:
                                    _noorEmerald.withValues(alpha: .22),
                                onSelected: (_) => setState(
                                  () => _mode = RecitationMode.itqanTajweed,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          activeMode == RecitationMode.baraemKg
                              ? l10n.tasmeeSmartBaraemDesc
                              : l10n.tasmeeSmartItqanDesc,
                          style: const TextStyle(
                            color: _noorDeepTeal,
                            fontSize: 12.5,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ..._buildSmartControls(l10n, engine, state),
                        if (engine.isConfigured &&
                            state.phase != RecitationEnginePhase.downloading &&
                            state.phase != RecitationEnginePhase.listening) ...[
                          const SizedBox(height: 4),
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: TextButton.icon(
                              key: const ValueKey('tasmee-smart-sharing'),
                              onPressed: () =>
                                  unawaited(engine.openSharingSettings()),
                              icon: const Icon(
                                Icons.privacy_tip_outlined,
                                size: 16,
                                color: _noorDeepTeal,
                              ),
                              label: Text(
                                l10n.tasmeeSmartSharingBtn,
                                style: const TextStyle(
                                  color: _noorDeepTeal,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (_liveFeedback != null) ...[
                          const SizedBox(height: 10),
                          _buildLiveFeedbackPanel(l10n, _liveFeedback!),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          l10n.tasmeeSmartDisclaimer,
                          key: const ValueKey('tasmee-smart-disclaimer'),
                          style: TextStyle(
                            color: _noorDeepTeal.withValues(alpha: .78),
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ),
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
            color: context.colors.surface.withValues(alpha: .9),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            l10n.tasmeeSmartSurahUnsupported,
            style: TextStyle(color: context.colors.ink, fontSize: 12.5),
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
              color: context.colors.surface.withValues(alpha: .9),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              l10n.tasmeeSmartKeyMissing,
              style: TextStyle(color: context.colors.ink, fontSize: 12.5),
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
                style: const TextStyle(color: _noorDeepTeal, fontSize: 12),
              ),
            ),
          FilledButton.icon(
            key: const ValueKey('tasmee-smart-download'),
            style: FilledButton.styleFrom(backgroundColor: _noorEmerald),
            onPressed: _downloadModel,
            icon: const Icon(Icons.download_for_offline_outlined),
            label: Text(l10n.tasmeeSmartDownloadBtn),
          ),
        ];
      case RecitationEnginePhase.downloading:
        return [
          LinearProgressIndicator(
            value: state.totalBytes > 0
                ? state.downloadedBytes / state.totalBytes
                : null,
            color: _noorEmerald,
            backgroundColor: _noorEmerald.withValues(alpha: .15),
          ),
          const SizedBox(height: 6),
          Text(
            l10n.tasmeeSmartDownloading(state.downloadPercent),
            style: const TextStyle(color: _noorDeepTeal, fontSize: 12.5),
          ),
        ];
      case RecitationEnginePhase.ready:
        return [
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('tasmee-smart-listen'),
                  style: FilledButton.styleFrom(backgroundColor: _noorEmerald),
                  onPressed: _startSmartListening,
                  icon: const Icon(Icons.mic_rounded),
                  label: Text(l10n.tasmeeSmartStartBtn),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                key: const ValueKey('tasmee-smart-delete'),
                tooltip: l10n.tasmeeSmartRemoveBtn,
                onPressed: () => unawaited(engine.removeModel()),
                icon: const Icon(Icons.delete_outline, color: _noorDeepTeal),
              ),
            ],
          ),
        ];
      case RecitationEnginePhase.listening:
        return [
          FilledButton.icon(
            key: const ValueKey('tasmee-smart-stop'),
            style: FilledButton.styleFrom(backgroundColor: _noorDeepTeal),
            onPressed: _stopSmartListening,
            icon: const Icon(Icons.stop_circle_outlined),
            label: Text(l10n.tasmeeSmartStopBtn),
          ),
        ];
      case RecitationEnginePhase.error:
        final friendly = state.errorCode == 'invalid_key'
            ? l10n.tasmeeSmartKeyMissing
            : l10n.tasmeeSmartNeedsConn;
        return [
          Text(
            friendly,
            style: const TextStyle(color: _noorDeepTeal, fontSize: 12.5),
          ),
          const SizedBox(height: 6),
          OutlinedButton(
            onPressed: _downloadModel,
            child: Text(l10n.tasmeeSmartDownloadBtn),
          ),
        ];
    }
  }

  Widget _buildLiveFeedbackPanel(
    AppLocalizations l10n,
    TasmeeFeedbackResult res,
  ) {
    final isAr = Localizations.localeOf(context).languageCode == 'ar';
    return Container(
      key: const ValueKey('tasmee-smart-feedback'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: res.hasGentleRetry
            ? _noorCoral.withValues(alpha: .22)
            : _noorEmerald.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            res.hasGentleRetry
                ? l10n.tasmeeSmartEncourageRetry
                : l10n.tasmeeSmartEncourageClean,
            style: const TextStyle(
              color: _noorDeepTeal,
              fontWeight: FontWeight.w700,
              fontSize: 12.5,
            ),
          ),
          if (_lastHeardTokensText != null &&
              _lastHeardTokensText!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              l10n.tasmeeSmartHeardLabel(_lastHeardTokensText!),
              style: TextStyle(
                color: _noorDeepTeal.withValues(alpha: .8),
                fontSize: 11.5,
              ),
            ),
          ],
          if (res.mode == RecitationMode.itqanTajweed &&
              res.cues.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final c in res.cues)
                  Chip(
                    backgroundColor: context.colors.surface,
                    side: BorderSide(color: _noorEmerald.withValues(alpha: .4)),
                    label: Text(
                      '${c.wordText}: ${isAr ? c.labelAr : c.labelEn}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: context.colors.ink,
                      ),
                    ),
                  ),
              ],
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
            color: const Color(0xFF0F6B5C).withValues(alpha: .12),
            borderRadius: BorderRadius.circular(6),
          ),
        WordMatchStatus.current => BoxDecoration(
            color: context.colors.warningBg,
            borderRadius: BorderRadius.circular(6),
          ),
        WordMatchStatus.tryAgainGently => BoxDecoration(
            color: const Color(0xFFF4A492).withValues(alpha: .24),
            border: const Border(
              bottom: BorderSide(color: Color(0xFFF4A492), width: 2.5),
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
                color: AppTheme.textPrimary,
              ),
            ),
            if (style != null) Icon(style.$2, size: 14, color: style.$1),
          ],
        ),
      ),
    );
  }
}
