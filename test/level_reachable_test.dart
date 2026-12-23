import 'dart:io';
import 'dart:math';

import 'package:arrow_escape/core/audio_manager.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';
import 'package:arrow_escape/data/level_binary_codec_v3.dart';
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/game/arrow_puzzle_game.dart';
import 'package:arrow_escape/game/board_sim.dart';
import 'package:arrow_escape/game/game_state.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A player was stuck on level 241: an arrow in the last column was drawn
/// outside the touch area. These tests keep every arrow on every level
/// tappable and every level finishable.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  AudioManager.instance.setSoundEnabled(false);
  final v2 =
      LevelBinaryDecoder.fromBytes(File('assets/levels.bin').readAsBytesSync());
  final v3 = LevelBinaryDecoderV3.fromBytes(
      File('assets/levels_v3.bin').readAsBytesSync());
  final v4 = LevelBinaryDecoderV3.fromBytes(
      File('assets/levels_v4.bin').readAsBytesSync(),
      firstLevel: 1501);
  final cache = <int, LevelModel>{};
  LevelModel load(int n) => cache[n] ??= (n <= 500
      ? v2.decodeLevelByNumber(n)
      : (n <= 1500 ? v3 : v4).decodeLevelByNumber(n))!;

  // Board area on small, normal, tall and tablet screens.
  final screens = [
    Vector2(320, 380),
    Vector2(360, 560),
    Vector2(412, 720),
    Vector2(800, 1000),
  ];

  test('every arrow of all 2000 levels is inside the touch area', () {
    for (int n = 1; n <= 2000; n++) {
      final level = load(n);
      for (final s in screens) {
        final (size, x, y) = ArrowPuzzleGame.layoutFor(level, s);
        final cell = size / level.gridSize;
        for (final a in level.arrows) {
          for (final p in a.path) {
            final left = x + p[1] * cell, top = y + p[0] * cell;
            if (left < -0.01 ||
                top < -0.01 ||
                left + cell > s.x + 0.01 ||
                top + cell > s.y + 0.01) {
              fail('level $n ${a.id} cell $p is off a ${s.x}x${s.y} board');
            }
          }
        }
      }
    }
  });

  test('no level is thin, empty or malformed', () {
    // Short on purpose: the first steps, and the lesson on locked shells.
    const lessons = {1, 2, 3, 501};
    for (int n = 1; n <= 2000; n++) {
      final l = load(n);
      final used = <String>{};
      for (final a in l.arrows) {
        expect(a.path.length, greaterThan(1), reason: 'level $n ${a.id}');
        for (int i = 0; i < a.path.length; i++) {
          final p = a.path[i];
          final cell = '${p[0]},${p[1]}';
          expect(used.add(cell), isTrue, reason: 'level $n overlap at $cell');
          expect(l.mask.isEmpty || l.mask.contains(cell), isTrue,
              reason: 'level $n ${a.id} outside the shape at $cell');
          if (i == 0) continue;
          final q = a.path[i - 1];
          expect((p[0] - q[0]).abs() + (p[1] - q[1]).abs(), 1,
              reason: 'level $n ${a.id} is broken');
        }
      }
      final pairs = <int, int>{};
      for (final a in l.arrows) {
        final g = a.colorGroup;
        if (g != null && a.mechanic != SnakeMechanic.shell) {
          pairs[g] = (pairs[g] ?? 0) + 1;
        }
      }
      expect(pairs.values.every((v) => v == 2), isTrue,
          reason: 'level $n has a colour arrow without its partner');
      if (lessons.contains(n)) continue;
      final cells = l.mask.isEmpty ? l.gridSize * l.gridSize : l.mask.length;
      expect(used.length / cells, greaterThan(0.75),
          reason: 'level $n is too empty: ${l.arrows.length} arrows');
    }
  });

  test('levels 1-1000 can be finished', () {
    for (int n = 1; n <= 1000; n++) {
      final l = load(n);
      expect(
          BoardSim.fromLevel(l)
              .solve(preferredOrder: l.solutionOrder, budget: 6000),
          isNotNull,
          reason: 'level $n');
    }
  });

  test('level 241 is the full board and plays through in any order', () {
    final level = load(241);
    expect(level.arrows.length, 137);
    for (int seed = 0; seed < 25; seed++) {
      final rnd = Random(seed);
      bool done = false;
      final gs = GameState(
          level: level,
          onLevelComplete: () => done = true,
          onGameOver: () => fail('game over'),
          onLifeLost: () => fail('lost a heart'),
          onDeadlock: () => fail('dead end with seed $seed'));
      while (!done) {
        final free =
            gs.arrows.where((a) => !gs.isArrowBlocked(a.id)).toList();
        expect(free, isNotEmpty, reason: 'stuck, seed $seed');
        final before = gs.arrows.map((a) => a.id).toSet();
        expect(gs.tapArrow(free[rnd.nextInt(free.length)].id),
            TapResult.exited);
        for (final a in gs.arrows.toList()) {
          if (a.state == ArrowState.sliding) gs.handleArrowExitCompleted(a.id);
        }
        expect(gs.arrows.length, lessThan(before.length));
      }
    }
  });

  testWidgets('outermost arrows react to real taps', (tester) async {
    // 241 plus every early level with arrows in the first or last column.
    final levels = [
      for (int n = 1; n <= 500; n++)
        if (n == 241 ||
            load(n).arrows.any((a) => a.path
                .any((p) => p[1] == 0 || p[1] == load(n).gridSize - 1)))
          n
    ];
    const board = Size(360, 560);
    int taps = 0;
    for (final n in levels) {
      final level = load(n);
      final cells = [
        for (final a in level.arrows)
          for (final p in a.path) (a.id, p)
      ];
      int by(int i, (String, List<int>) a, (String, List<int>) b) =>
          a.$2[i] - b.$2[i];
      final targets = {
        for (final i in [0, 1]) ...[
          cells.reduce((a, b) => by(i, a, b) <= 0 ? a : b),
          cells.reduce((a, b) => by(i, a, b) >= 0 ? a : b),
        ]
      };
      for (final (id, p) in targets) {
        final gs = GameState(
            level: level,
            noLives: true,
            onLevelComplete: () {},
            onGameOver: () {},
            onLifeLost: () {},
            onDeadlock: () {});
        final game = ArrowPuzzleGame(
            level: level,
            gameState: gs,
            onLevelComplete: () {},
            onGameOver: () {},
            onLifeLost: () {});
        await tester.pumpWidget(MaterialApp(
            home: Center(
                child: SizedBox.fromSize(
                    size: board,
                    child: GameWidget(key: UniqueKey(), game: game)))));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        final (size, x, y) =
            ArrowPuzzleGame.layoutFor(level, Vector2(board.width, board.height));
        final cell = size / level.gridSize;
        await tester.tapAt(tester.getTopLeft(find.byType(SizedBox).first) +
            Offset(x + (p[1] + .5) * cell, y + (p[0] + .5) * cell));
        await tester.pump(const Duration(milliseconds: 50));
        expect(gs.movesUsed, 1, reason: 'level $n: tap on $id at $p ignored');
        taps++;
      }
    }
    // ignore: avoid_print
    print('$taps real taps over ${levels.length} levels');
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1)); // let tap timers end
  });
}
