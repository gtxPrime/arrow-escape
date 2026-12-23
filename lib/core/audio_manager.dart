import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/foundation.dart';

import 'music_player.dart';

/// Background loops. Boss and god levels get their own.
enum MusicTrack {
  menu('menu_theme.ogg', 5710),
  game('game_theme.ogg', 5000),
  boss('boss_theme.ogg', 4290);

  final String file;

  /// How long the end of one pass overlaps the start of the next, as printed
  /// by tool/make_audio.py.
  final int overlapMs;
  const MusicTrack(this.file, this.overlapMs);
}

/// Centralized audio manager for all game sounds and music.
class AudioManager {
  AudioManager._();
  static final AudioManager instance = AudioManager._();

  bool _soundEnabled = true;
  bool _musicEnabled = true;

  bool get soundEnabled => _soundEnabled;
  bool get musicEnabled => _musicEnabled;

  final List<String> _exitSounds = [
    'swoosh_18.mp3',
  ];
  int _exitSoundIndex = 0;

  static const List<String> _effects = [
    'block.ogg',
    'life_lost.ogg',
    'thaw.ogg',
    'level_complete.ogg',
    'game_over.ogg',
    'streak.ogg',
  ];

  static const int _noteCount = 12;

  /// Quiet enough to sit well under the sound effects.
  static const double _musicVolume = 0.18;

  final MusicPlayer _music = MusicPlayer();

  /// Low-latency players for the rising combo notes, one per note.
  final List<AudioPlayer> _notes = [];
  AudioPlayer? _coin;

  late AudioPool _clickPool;
  bool _clickPoolInitialized = false;
  final List<AudioPool> _exitPools = [];
  bool _exitPoolsInitialized = false;

  Future<void> initialize() async {
    try {
      // Precache the audio files during splash screen load
      await FlameAudio.audioCache.loadAll([
        'click.ogg',
        for (final t in MusicTrack.values) t.file,
        ..._effects,
        ..._exitSounds,
      ]);
      // Pre-warm a pool of players for the click sound to ensure zero latency
      _clickPool = await FlameAudio.createPool(
        'click.ogg',
        minPlayers: 3,
        maxPlayers: 5,
      );
      _clickPoolInitialized = true;

      // Pre-warm a pool of players for each arrow exit sound effect
      for (final sound in _exitSounds) {
        final pool = await FlameAudio.createPool(
          sound,
          minPlayers: 2,
          maxPlayers: 4,
        );
        _exitPools.add(pool);
      }
      _exitPoolsInitialized = true;

      for (int i = 0; i < _noteCount; i++) {
        _notes.add(await _quickPlayer('note_$i.ogg'));
      }
      _coin = await _quickPlayer('coin.ogg');
    } catch (e) {
      debugPrint('Error initializing FlameAudio: $e');
    }
  }

  Future<AudioPlayer> _quickPlayer(String file) async {
    final p = AudioPlayer()..audioCache = FlameAudio.audioCache;
    p.positionUpdater = null;
    await p.setAudioContext(AudioContextConfig(
      focus: AudioContextConfigFocus.mixWithOthers,
    ).build());
    await p.setPlayerMode(PlayerMode.lowLatency);
    await p.setReleaseMode(ReleaseMode.stop);
    await p.setSource(AssetSource(file));
    return p;
  }

  Future<void> _replay(AudioPlayer? p, double volume) async {
    if (!_soundEnabled || p == null) return;
    try {
      await p.stop();
      await p.setVolume(volume);
      await p.resume();
    } catch (e) {
      debugPrint('Error playing note: $e');
    }
  }

  // ── Music ─────────────────────────────────────────────────────────────────────

  MusicTrack _track = MusicTrack.menu;

  /// Switches to [track] (no restart if it is already playing).
  Future<void> playMusic(MusicTrack track) async {
    final same = track == _track;
    _track = track;
    if (!_musicEnabled) return;
    try {
      if (same && _music.isPlaying) return;
      await _music.play(track.file,
          overlap: Duration(milliseconds: track.overlapMs),
          volume: _musicVolume);
    } catch (e) {
      debugPrint('Error playing background music: $e');
    }
  }

  Future<void> stopMusic() async {
    try {
      await _music.stop();
    } catch (e) {
      debugPrint('Error stopping background music: $e');
    }
  }

  // ── SFX ───────────────────────────────────────────────────────────────────────

  Future<void> playClick() async {
    if (!_soundEnabled) return;
    try {
      if (_clickPoolInitialized) {
        await _clickPool.start(volume: 0.8);
      } else {
        await FlameAudio.play('click.ogg', volume: 0.8);
      }
    } catch (e) {
      debugPrint('Error playing click sound: $e');
    }
  }

  Future<void> playArrowTap() async {
    await playClick();
  }

  Future<void> playArrowExit() async {
    if (!_soundEnabled) return;
    try {
      final poolIndex = _exitSoundIndex;
      _exitSoundIndex = (_exitSoundIndex + 1) % _exitSounds.length;

      if (_exitPoolsInitialized && poolIndex < _exitPools.length) {
        await _exitPools[poolIndex].start(volume: 0.8);
      } else {
        await FlameAudio.play(_exitSounds[poolIndex], volume: 0.8);
      }
    } catch (e) {
      debugPrint('Error playing arrow exit sound: $e');
    }
  }

  Future<void> _playEffect(String file, double volume) async {
    if (!_soundEnabled) return;
    try {
      await FlameAudio.play(file, volume: volume);
    } catch (e) {
      debugPrint('Error playing $file: $e');
    }
  }

  /// One step of the rising scale: higher with every arrow in the combo.
  Future<void> playNote(int step, {double volume = 0.6}) => _notes.isEmpty
      ? Future.value()
      : _replay(_notes[step.clamp(0, _notes.length - 1)], volume);

  Future<void> playCoin() => _replay(_coin, 0.4);

  Future<void> playStreak() => _playEffect('streak.ogg', 0.6);

  Future<void> playArrowBlock() => _playEffect('block.ogg', 0.7);

  Future<void> playThaw() => _playEffect('thaw.ogg', 0.6);

  Future<void> playLevelComplete() => _playEffect('level_complete.ogg', 0.8);

  Future<void> playLifeLost() => _playEffect('life_lost.ogg', 0.7);

  Future<void> playGameOver() => _playEffect('game_over.ogg', 0.7);

  // ── Settings ──────────────────────────────────────────────────────────────────

  void setSoundEnabled(bool value) {
    _soundEnabled = value;
  }

  void setMusicEnabled(bool value) {
    _musicEnabled = value;
    if (!value) {
      stopMusic();
    } else {
      playMusic(_track);
    }
  }

  void dispose() {
    try {
      _music.dispose();
    } catch (e) {
      debugPrint('Error disposing FlameAudio bgm: $e');
    }
  }
}
