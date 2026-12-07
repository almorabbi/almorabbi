/// Tasbeeh counter — tactile «ورق مقصوص» rosary loop.
///
/// Fully local: no network, no permission, no content. The whole screen remains
/// one large tap target so a thumb finds it without looking, while the arched
/// 33-bead paper/wooden cord ([TasbeehBeadCord]) also responds to downward or
/// sideways finger flicks with silent haptic pulses (`sound: false`) and
/// Montessori spring physics ([PaperSprings]).
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/haptics.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/content_direction.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/design_tokens.dart';
import '../../../widgets/paper_engine/paper_surface.dart';
import '../data/hijri_date.dart' show arabicDigits;
import '../data/tasbeeh_store.dart';
import '../widgets/tactile_tools_widgets.dart';

/// The dhikr phrases offered above the counter. Arabic content, rendered with
/// the content's own direction rather than the chrome's.
const List<String> kTasbeehPhrases = <String>[
  'سُبْحَانَ اللَّهِ',
  'الْحَمْدُ لِلَّهِ',
  'اللَّهُ أَكْبَرُ',
  'لَا إِلَٰهَ إِلَّا اللَّهُ',
  'أَسْتَغْفِرُ اللَّهَ',
];

class TasbeehScreen extends ConsumerStatefulWidget {
  const TasbeehScreen({super.key});

  @override
  ConsumerState<TasbeehScreen> createState() => _TasbeehScreenState();
}

class _TasbeehScreenState extends ConsumerState<TasbeehScreen> {
  TasbeehStore? _store;
  TasbeehState _state = TasbeehState.initial;
  int _phrase = 0;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    final store = TasbeehStore(prefs);
    setState(() {
      _store = store;
      _state = store.load();
      _ready = true;
    });
  }

  void _persist() => _store?.save(_state);

  void _increment() {
    final wasComplete = _state.isComplete;
    setState(() => _state = _state.copyWith(count: _state.count + 1));
    // Haptics carry the count when the screen is not being watched: a silent
    // bead pulse per dhikr, and a heavier pulse the moment the target completes.
    if (!wasComplete && _state.isComplete) {
      Haptics.strong();
    } else {
      // Quiet on purpose: a sound per bead turns dhikr into a clicker.
      Haptics.beadClick(sound: false);
    }
    _persist();
  }

  void _reset() {
    setState(() => _state = _state.copyWith(count: 0));
    _persist();
  }

  void _setTarget(int? target) {
    setState(() {
      _state = target == null
          ? _state.copyWith(clearTarget: true)
          : _state.copyWith(target: target);
    });
    _persist();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final c = context.colors;
    final target = _state.target;
    final complete = _state.isComplete;

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.tasbeehTitle),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: l10n.tasbeehReset,
            onPressed: _ready ? _reset : null,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                // ── Target picker ───────────────────────────────────────────
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final t in kTasbeehTargets)
                        ChoiceChip(
                          materialTapTargetSize: MaterialTapTargetSize.padded,
                          label: Text(
                            t == null ? l10n.tasbeehFree : arabicDigits(t),
                          ),
                          selected: target == t,
                          onSelected: (_) => _setTarget(t),
                        ),
                    ],
                  ),
                ),

                // ── Phrase picker ───────────────────────────────────────────
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: ContentDirectionality(
                    languageCode: 'ar',
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < kTasbeehPhrases.length; i++) ...[
                            if (i > 0) const SizedBox(width: 8),
                            ChoiceChip(
                              materialTapTargetSize:
                                  MaterialTapTargetSize.padded,
                              label: Text(kTasbeehPhrases[i]),
                              selected: _phrase == i,
                              onSelected: (_) => setState(() => _phrase = i),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),

                // ── Tactile rosary stage ────────────────────────────────────
                Expanded(
                  child: FocusableActionDetector(
                    shortcuts: const <ShortcutActivator, Intent>{
                      SingleActivator(LogicalKeyboardKey.enter):
                          ActivateIntent(),
                      SingleActivator(LogicalKeyboardKey.space):
                          ActivateIntent(),
                    },
                    actions: <Type, Action<Intent>>{
                      ActivateIntent: CallbackAction<ActivateIntent>(
                        onInvoke: (_) {
                          _increment();
                          return null;
                        },
                      ),
                    },
                    child: Semantics(
                      button: true,
                      label: l10n.tasbeehTitle,
                      hint: l10n.tasbeehTapHint,
                      onTap: _increment,
                      child: GestureDetector(
                        key: const ValueKey('tasbeeh_stage_tap'),
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTap: _increment,
                        child: Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ContentDirectionality(
                                  languageCode: 'ar',
                                  child: Text(
                                    kTasbeehPhrases[_phrase],
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 24,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TasbeehBeadCord(
                                  count: _state.count,
                                  target: target,
                                  complete: complete,
                                  onAdvance: _increment,
                                  centerChild: PaperCutCard(
                                    tone: complete
                                        ? PaperTone.gold
                                        : PaperTone.emerald,
                                    borderRadius: 999,
                                    shadowOffset: const Offset(3, 4),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                      vertical: 18,
                                    ),
                                    child: Text(
                                      arabicDigits(_state.count),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 48,
                                        fontWeight: FontWeight.w800,
                                        color: complete
                                            ? c.corner.onGold
                                            : c.paperIvory,
                                      ),
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 12),
                              if (target != null)
                                SizedBox(
                                  width: 200,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: LinearProgressIndicator(
                                      value: (_state.count / target).clamp(0, 1),
                                      minHeight: 8,
                                      backgroundColor: Dt.track,
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 10),
                              Text(
                                complete
                                    ? l10n.tasbeehComplete
                                    : (target == null
                                        ? l10n.tasbeehTapHint
                                        : l10n.tasbeehProgress(
                                            arabicDigits(_state.count),
                                            arabicDigits(target),
                                          )),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: complete
                                      ? c.successText
                                      : AppTheme.textSecondary,
                                  fontWeight: complete
                                      ? FontWeight.w700
                                      : FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  ),
                ),
              ],
            ),
    );
  }
}
