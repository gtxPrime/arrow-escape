import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';

void main() {
  test('Inspect Level 224 bottom-left arrows and deadlocks', () {
    final chunk3File = File('assets/level_chunks/chunk_3.json');
    final chunk3Data = jsonDecode(chunk3File.readAsStringSync()) as Map<String, dynamic>;
    final levelMap = chunk3Data['224'] as Map<String, dynamic>;
    final level = LevelModel.fromJson(levelMap);

    print('Level 224: gridSize=${level.gridSize}, total arrows=${level.arrows.length}');

    // Print all arrows in bottom-left region (row >= gridSize - 10, col <= 10)
    final gs = level.gridSize;
    for (final a in level.arrows) {
      final head = a.path[0];
      if (head[0] >= gs - 12 && head[1] <= 12) {
        print('Bottom-left arrow: id=${a.id}, head=[${head[0]}, ${head[1]}], dir=${a.direction}, colorGroup=${a.colorGroup}');
      }
    }

    // Check all possible single-tap moves and see which ones lead to block/deadlock
    print('\nTesting moves from initial state:');
    for (final a in level.arrows) {
      final head = a.path[0];
      final d = a.direction.delta;
      final nr = head[0] + d[0];
      final nc = head[1] + d[1];
      if (nr < 0 || nr >= gs || nc < 0 || nc >= gs) {
        print('  Arrow ${a.id} at head=[${head[0]}, ${head[1]}], dir=${a.direction} can EXIT immediately (boundary arrow)! ColorGroup=${a.colorGroup}');
      }
    }
  });
}
