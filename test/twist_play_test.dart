import 'dart:io';

import 'package:arrow_escape/core/audio_manager.dart';
import 'package:arrow_escape/data/level_binary_codec_v3.dart';
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/twists/twist_assigner.dart';
import 'package:arrow_escape/game/board_sim.dart';
import 'package:arrow_escape/game/game_state.dart';
import 'package:flutter_test/flutter_test.dart';

/// Plays whole levels through the real [GameState] (not just the simulator).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  AudioManager.instance.setSoundEnabled(false);
  final v4 = LevelBinaryDecoderV3.fromBytes(
      File('assets/levels_v4.bin').readAsBytesSync(),
      firstLevel: 1501);

  final v3 = LevelBinaryDecoderV3.fromBytes(
      File('assets/levels_v3.bin').readAsBytesSync());
  LevelModel raw(int n) => (n > 1500 ? v4 : v3).decodeLevelByNumber(n)!;

  GameState start(LevelModel l, void Function() onDone) => GameState(
      level: l,
      onLevelComplete: onDone,
      onGameOver: () => fail('game over'),
      onLifeLost: () => fail('lost a heart'),
      onDeadlock: () => fail('deadlock'));

  test('solutions play through the real game without losing a heart', () {
    for (int n = 1001; n <= 2000; n += 9) {
      final level = TwistAssigner.apply(raw(n));
      final solution = BoardSim.fromLevel(level)
          .solve(preferredOrder: level.solutionOrder, budget: 6000)!;
      bool done = false;
      final gs = start(level, () => done = true);
      for (final move in solution) {
        // Wait for a timed spinner to face a clear side.
        for (int k = 0; k < 5 && gs.isArrowBlocked(move.first); k++) {
          gs.tick(TwistAssigner.spinSecondsFor(n).toDouble());
          gs.tick(0.3);
        }
        expect(gs.tapArrow(move.first), TapResult.exited,
            reason: 'level $n, ${move.first}');
        for (final id in move) {
          gs.handleArrowExitCompleted(id);
        }
      }
      expect(done, isTrue, reason: 'level $n not finished');
    }
  });

  test('undo restores which way spinners face', () {
    final level = TwistAssigner.apply(raw(1101));
    final gs = start(level, () {});
    Map<String, ArrowDirection> faces() => {
          for (final a in gs.arrows)
            if (a.twist == ArrowTwist.spinner) a.id: a.direction
        };
    final before = faces();
    final plain = gs.arrows.firstWhere((a) =>
        a.twist == ArrowTwist.none &&
        a.colorGroup == null &&
        a.state == ArrowState.idle &&
        !gs.isArrowBlocked(a.id));
    expect(gs.tapArrow(plain.id), TapResult.exited);
    gs.handleArrowExitCompleted(plain.id);
    expect(faces(), isNot(before));
    expect(gs.undo(), isTrue);
    expect(faces(), before);
  });
}
