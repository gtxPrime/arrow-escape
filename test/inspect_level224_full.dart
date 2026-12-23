import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v2.dart';

void main() {
  test('Inspect Level 224 full arrow list and solvability', () {
    final chunk3File = File('assets/level_chunks/chunk_3.json');
    final chunk3Data = jsonDecode(chunk3File.readAsStringSync()) as Map<String, dynamic>;
    final levelMap = chunk3Data['224'] as Map<String, dynamic>;
    final level = LevelModel.fromJson(levelMap);

    print('=== LEVEL 224 IN CHUNK_3.JSON ===');
    print('GridSize=${level.gridSize}, pattern=${level.patternName}, arrows=${level.arrows.length}, dots=${level.orphanDots.length}');

    for (final a in level.arrows) {
      print('  Arrow id=${a.id}, head=${a.path[0]}, tail=${a.path.last}, dir=${a.direction}, colorGroup=${a.colorGroup}');
    }

    final sol = LevelSolver.solve(level, 50000);
    print('Chunk_3 Level 224 solution: ${sol != null ? "SOLVABLE (len ${sol.length})" : "UNSOLVABLE/DEADLOCK"}');

    // Generate a fresh zero-deadlock Level 224 from LevelGeneratorV2
    final freshL224 = LevelGeneratorV2.generateLevel(224);
    print('\n=== FRESH LEVEL 224 FROM GENERATOR V2 ===');
    print('GridSize=${freshL224.gridSize}, pattern=${freshL224.patternName}, arrows=${freshL224.arrows.length}');
    final freshSol = LevelSolver.solve(freshL224, 50000);
    print('Fresh Level 224 solution: ${freshSol != null ? "SOLVABLE (len ${freshSol.length})" : "UNSOLVABLE/DEADLOCK"}');
  });
}
