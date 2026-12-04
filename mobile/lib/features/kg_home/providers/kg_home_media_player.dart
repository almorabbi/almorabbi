/// On-tap audio playback for «روضة البيت» human-recorded letter and word clips.
///
/// Reuses `just_audio` (already in `pubspec.yaml` for lessons, Qur'an and
/// Ramadan audio). Strict rules:
/// - Plays ONLY when the parent taps «اسمع» (zero autoplay).
/// - `LoopMode.off` always (zero auto-loop, stops cleanly at clip end).
/// - Injectable via [kgHomeAudioBackendProvider] so widget tests run cleanly
///   without platform channels and can assert exact URLs played.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';

/// Minimal playback backend so tests can inject a fake without native plugins.
abstract class KgAudioBackend {
  Future<void> play(Uri uri, {required void Function() onCompleted});
  Future<void> stop();
  Future<void> dispose();
}

/// Real playback backed by `just_audio` (`LoopMode.off`, stops at end).
class JustAudioKgBackend implements KgAudioBackend {
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _sub;

  @override
  Future<void> play(Uri uri, {required void Function() onCompleted}) async {
    await stop();
    final player = _player ??= AudioPlayer();
    await player.setLoopMode(LoopMode.off);
    _sub = player.playerStateStream.listen((state) {
      if (state.processingState == ProcessingState.completed) {
        unawaited(_sub?.cancel());
        _sub = null;
        onCompleted();
      }
    });
    await player.setUrl(uri.toString());
    await player.play();
  }

  @override
  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    final p = _player;
    if (p != null) {
      try {
        await p.stop();
      } catch (_) {
        // Ignore platform stop errors during teardown.
      }
    }
  }

  @override
  Future<void> dispose() async {
    await stop();
    final p = _player;
    _player = null;
    if (p != null) {
      try {
        await p.dispose();
      } catch (_) {
        // Ignore platform dispose errors during teardown.
      }
    }
  }
}

/// Overridable audio backend for tests.
final kgHomeAudioBackendProvider = Provider<KgAudioBackend>(
  (ref) => JustAudioKgBackend(),
);

class KgAudioState {
  const KgAudioState({this.activeUrl, this.loadingUrl});

  final String? activeUrl;
  final String? loadingUrl;

  bool isPlaying(Uri uri) => activeUrl == uri.toString();
  bool isLoading(Uri uri) => loadingUrl == uri.toString();
}

class KgAudioController extends StateNotifier<KgAudioState> {
  KgAudioController(this._backend) : super(const KgAudioState());

  final KgAudioBackend _backend;
  bool _disposed = false;
  int _seq = 0;

  /// Toggles playback for [uri]: tapping while playing stops it; tapping a new
  /// clip stops any previous one and plays [uri] once. Returns `false` if
  /// playback failed so the caller can show a calm error notice.
  Future<bool> toggle(Uri uri) async {
    final url = uri.toString();
    final ticket = ++_seq;
    if (state.activeUrl == url || state.loadingUrl == url) {
      state = const KgAudioState();
      await _backend.stop();
      return true;
    }
    state = KgAudioState(loadingUrl: url);
    try {
      await _backend.play(
        uri,
        onCompleted: () {
          if (!_disposed && _seq == ticket) {
            state = const KgAudioState();
          }
        },
      );
      if (!_disposed && _seq == ticket) {
        state = KgAudioState(activeUrl: url);
      }
      return true;
    } catch (_) {
      if (!_disposed && _seq == ticket) {
        state = const KgAudioState();
      }
      return false;
    }
  }

  Future<void> stop() async {
    _seq++;
    if (!_disposed) state = const KgAudioState();
    await _backend.stop();
  }

  @override
  void dispose() {
    _disposed = true;
    _seq++;
    unawaited(_backend.dispose());
    super.dispose();
  }
}

/// Scoped to the active day screen; disposes and stops audio on leave.
final kgHomeAudioProvider =
    StateNotifierProvider.autoDispose<KgAudioController, KgAudioState>(
      (ref) => KgAudioController(ref.watch(kgHomeAudioBackendProvider)),
    );
