import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';
import 'package:arrow_escape/game/game_state.dart';

void main() {
  test('Diagnose Level 224 gameplay and moves', () {
    final binFile = File('assets/levels.bin');
    final bytes = binFile.readAsBytesSync();
    final decoder = LevelBinaryDecoder.fromBytes(bytes);
    final level224 = decoder.decodeLevelByNumber(224)!;

    print('=== LEVEL 224 FROM LEVELS.BIN ===');
    print('GridSize=${level224.gridSize}, pattern=${level224.patternName}, arrows=${level224.arrows.length}');

    // Test solution with DFS solver
    final solution = LevelSolver.solve(level224, 100000);
    print('DFS Solution length: ${solution?.length}');
    if (solution != null) {
      print('First 10 moves in solution: ${solution.sublist(0, solution.length > 10 ? 10 : solution.length)}');
    }

    // List all arrows at initial state and check which ones can move vs which ones are blocked
    final unblocked = <ArrowModel>[];
    final blocked = <ArrowModel>[];

    for (final arrow in level224.arrows) {
      final gs = level224.gridSize;
      final head = arrow.path[0];
      final d = arrow.direction.delta;
      final nr = head[0] + d[0];
      final nc = head[1] + d[1];

      // Check if exit ray is blocked by another arrow
      bool isBlocked = false;
      if (nr >= 0 && nr < gs && nc >= 0 && nc < gs) {
        for (final other in level224.arrows) {
          if (other.id == arrow.id) continue;
          for (final pt in other.path) {
            if (pt[0] == nr && pt[1] == nc) {
              isBlocked = true;
              break;
            }
          }
          if (isBlocked) break;
        }
      }

      if (isBlocked || arrow.colorGroup != null) {
        blocked.add(arrow);
      } else {
        unblocked.add(arrow);
      }
    }

    print('\nInitial State: ${unblocked.length} unblocked arrows ready to tap, ${blocked.length} blocked/color-locked arrows');
    for (final a in unblocked) {
      print('  READY TO TAP: id=${a.id}, head=${a.path[0]}, dir=${a.direction}');
    }
  });
}
