import 'dart:async';

import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/widgets.dart';

/// Background music that repeats without a gap.
///
/// Android pauses briefly whenever a player restarts its file, so this uses
/// two players: near the end of a pass the other one starts the next pass.
/// The files already fade out and in over that overlap (see
/// tool/make_audio.py), so the join is a soft swell, not a cut.
class MusicPlayer with WidgetsBindingObserver {
  /// [cache] is only passed by tests.
  MusicPlayer({AudioCache? cache}) : _cache = cache;
  final AudioCache? _cache;

  static const Duration _poll = Duration(milliseconds: 200);
  static const int _fadeSteps = 10;

  List<AudioPlayer>? _players;
  int _active = 0;
  int _session = 0; // bumped on every play/stop, so stale work gives up
  bool _handedOver = false;
  bool _backgrounded = false;
  Duration? _length;
  Duration _overlap = Duration.zero;
  String? _file;
  double _volume = 0;

  bool get isPlaying => _file != null;

  Future<List<AudioPlayer>> _setup() async {
    final ready = _players;
    if (ready != null) return ready;
    final list = [AudioPlayer(), AudioPlayer()];
    _players = list;
    final mix = AudioContextConfig(
      focus: AudioContextConfigFocus.mixWithOthers,
    ).build();
    for (int i = 0; i < 2; i++) {
      final p = list[i];
      p.audioCache = _cache ?? FlameAudio.audioCache;
      p.positionUpdater = TimerPositionUpdater(
          interval: _poll, getPosition: p.getCurrentPosition);
      await p.setAudioContext(mix);
      await p.setReleaseMode(ReleaseMode.stop);
      p.onPositionChanged.listen((pos) => _onPosition(i, pos));
      // Safety net: if the overlap was ever missed, carry on right away.
      p.onPlayerComplete.listen((_) {
        if (i == _active && !_handedOver) _next();
      });
    }
    WidgetsBinding.instance.addObserver(this);
    return list;
  }

  Future<void> play(String file,
      {required Duration overlap, required double volume}) async {
    final session = ++_session;
    _handedOver = true; // no new pass of the old track while it fades
    final players = await _setup();
    await _fadeOut(players, session);
    if (session != _session) return;
    for (final p in players) {
      await p.stop();
    }
    if (session != _session) return;
    _file = file;
    _overlap = overlap;
    _volume = volume;
    await _start(_active);
  }

  Future<void> stop() async {
    _session++;
    _file = null;
    for (final p in _players ?? const <AudioPlayer>[]) {
      await p.stop();
    }
  }

  Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(this);
    await stop();
    for (final p in _players ?? const <AudioPlayer>[]) {
      await p.dispose();
    }
    _players = null;
  }

  /// Short fade so changing tracks doesn't cut the old one off.
  Future<void> _fadeOut(List<AudioPlayer> players, int session) async {
    if (_file == null) return;
    for (int i = _fadeSteps - 1; i >= 0; i--) {
      if (session != _session) return;
      for (final p in players) {
        await p.setVolume(_volume * i / _fadeSteps);
      }
      await Future.delayed(const Duration(milliseconds: 35));
    }
  }

  Future<void> _start(int index) async {
    final file = _file;
    if (file == null) return;
    final session = _session;
    _active = index;
    _handedOver = false;
    _length = null;
    final p = _players![index];
    await p.setVolume(_volume);
    await p.setSource(AssetSource(file));
    if (session != _session || _backgrounded) return;
    await p.resume();
    final length = await p.getDuration();
    if (session == _session) _length = length;
  }

  void _onPosition(int index, Duration pos) {
    final length = _length;
    if (index != _active || _handedOver || length == null) return;
    if (pos >= length - _overlap) _next();
  }

  void _next() {
    if (_file == null) return;
    _handedOver = true;
    _start(1 - _active);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final players = _players;
    if (players == null) return;
    _backgrounded = state != AppLifecycleState.resumed;
    if (_file == null) return;
    if (_backgrounded) {
      for (final p in players) {
        if (p.state == PlayerState.playing) p.pause();
      }
    } else {
      final paused = [
        for (final p in players)
          if (p.state == PlayerState.paused) p
      ];
      for (final p in paused) {
        p.resume();
      }
      if (paused.isEmpty &&
          players.every((p) => p.state != PlayerState.playing)) {
        _start(_active);
      }
    }
  }
}
