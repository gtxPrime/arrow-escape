import 'dart:async';

import 'package:arrow_escape/core/music_player.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:audioplayers_platform_interface/audioplayers_platform_interface.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _length = Duration(milliseconds: 1500);

/// Pretend native player: keeps time and records when each pass starts.
class _FakePlatform extends AudioplayersPlatformInterface {
  final clock = Stopwatch()..start();
  final events = <String, StreamController<AudioEvent>>{};
  final startedAt = <String, Duration?>{};
  final starts = <(String, Duration)>[];
  final volume = <String, double>{};

  bool playing(String id) =>
      startedAt[id] != null && clock.elapsed - startedAt[id]! < _length;
  int get playingCount => startedAt.keys.where(playing).length;

  @override
  Future<void> create(String id) async =>
      events[id] = StreamController.broadcast();
  @override
  Stream<AudioEvent> getEventStream(String id) => events[id]!.stream;
  @override
  Future<void> setSourceUrl(String id, String url,
          {bool? isLocal, String? mimeType}) async =>
      events[id]!.add(const AudioEvent(
          eventType: AudioEventType.prepared, isPrepared: true));
  @override
  Future<void> resume(String id) async {
    startedAt[id] = clock.elapsed;
    starts.add((id, clock.elapsed));
  }

  @override
  Future<void> stop(String id) async => startedAt[id] = null;
  @override
  Future<void> pause(String id) async => startedAt[id] = null;
  @override
  Future<void> setVolume(String id, double v) async => volume[id] = v;
  @override
  Future<int?> getDuration(String id) async => _length.inMilliseconds;
  @override
  Future<int?> getCurrentPosition(String id) async =>
      playing(id) ? (clock.elapsed - startedAt[id]!).inMilliseconds : 0;
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

class _FakeGlobal extends GlobalAudioplayersPlatformInterface {
  @override
  Stream<GlobalAudioEvent> getGlobalEventStream() => const Stream.empty();
  @override
  dynamic noSuchMethod(Invocation i) => Future<void>.value();
}

class _Cache extends AudioCache {
  @override
  Future<String> loadPath(String fileName) async => fileName;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  test('passes overlap, never go silent, and stop cleanly', () async {
    final fake = _FakePlatform();
    AudioplayersPlatformInterface.instance = fake;
    GlobalAudioplayersPlatformInterface.instance = _FakeGlobal();
    final music = MusicPlayer(cache: _Cache());
    Future<void> wait(int ms) => Future.delayed(Duration(milliseconds: ms));

    await music.play('a.ogg',
        overlap: const Duration(milliseconds: 600), volume: 0.2);
    int silent = 0;
    for (int i = 0; i < 100; i++) {
      await wait(40);
      if (fake.playingCount == 0) silent++;
    }
    expect(silent, 0, reason: 'music went silent between passes');
    expect(fake.starts.length, greaterThanOrEqualTo(4));
    for (int i = 1; i < fake.starts.length; i++) {
      expect(fake.starts[i].$1, isNot(fake.starts[i - 1].$1));
      final gap = fake.starts[i].$2 - fake.starts[i - 1].$2;
      // Next pass due 900 ms in; polling adds at most one interval.
      expect(gap.inMilliseconds, inInclusiveRange(890, 1250));
    }

    // Background and back.
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await wait(100);
    expect(fake.playingCount, 0);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await wait(150);
    expect(fake.playingCount, greaterThan(0));

    // Changing track leaves exactly one pass running.
    await music.play('b.ogg',
        overlap: const Duration(milliseconds: 600), volume: 0.2);
    await wait(100);
    expect(fake.playingCount, 1);

    await music.stop();
    await wait(1200);
    expect(fake.playingCount, 0);
  });
}
