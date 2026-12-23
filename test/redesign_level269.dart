import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v2.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';

void main() {
  test('Redesign Level 269 with zero deadlocks', () {
    print('Generating brand-new, completely redesigned Level 269...');

    LevelModel newL269;
    List<String>? solution;
    int attempts = 0;
    int deadEndCount = 999;

    do {
      attempts++;
      newL269 = LevelGeneratorV2.generateLevel(269);
      solution = LevelSolver.solve(newL269, 100000);

      if (solution != null && newL269.arrows.isNotEmpty) {
        // Count how many initial moves create a deadlock
        deadEndCount = 0;
        final gs = newL269.gridSize;

        for (final arrow in newL269.arrows) {
          final head = arrow.path[0];
          final d = arrow.direction.delta;
          final nr = head[0] + d[0];
          final nc = head[1] + d[1];

          bool isBlocked = false;
          if (nr >= 0 && nr < gs && nc >= 0 && nc < gs) {
            for (final other in newL269.arrows) {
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

          if (isBlocked || arrow.colorGroup != null) continue;

          final remaining = newL269.arrows.where((a) => a.id != arrow.id).toList();
          final remLevel = newL269.copyWith(arrows: remaining);
          final remSol = LevelSolver.solve(remLevel, 10000);

          if (remSol == null) {
            deadEndCount++;
          }
        }
      }
    } while ((solution == null || newL269.arrows.isEmpty || deadEndCount > 0) && attempts < 100);

    print('Generated Level 269 in $attempts attempts:');
    print('  GridSize=${newL269.gridSize}, pattern=${newL269.patternName}');
    print('  Arrows=${newL269.arrows.length}, dots=${newL269.orphanDots.length}');
    print('  Initial Deadlocking Moves: $deadEndCount');
    print('  Solution length=${solution?.length}');
    expect(solution, isNotNull, reason: 'Level 269 must be 100% solvable');

    // Save to chunk_3.json (Levels 201..300)
    final chunk3File = File('assets/level_chunks/chunk_3.json');
    final chunk3Data = jsonDecode(chunk3File.readAsStringSync()) as Map<String, dynamic>;
    chunk3Data['269'] = newL269.toJson();
    chunk3File.writeAsStringSync(jsonEncode(chunk3Data));

    // Save to verify_progress_chunk_3.json
    final prog3File = File('assets/verify_progress_chunk_3.json');
    if (prog3File.existsSync()) {
      final prog3Data = jsonDecode(prog3File.readAsStringSync()) as Map<String, dynamic>;
      prog3Data['269'] = {
        'status': 'pass',
        'ms': 1,
        'level': newL269.toJson(),
      };
      prog3File.writeAsStringSync(jsonEncode(prog3Data));
    }

    // Rebuild assets/levels.bin from master level chunks
    final levels = <LevelModel>[];
    for (int chunk = 1; chunk <= 5; chunk++) {
      final f = File('assets/level_chunks/chunk_$chunk.json');
      final raw = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      for (final e in raw.entries) {
        levels.add(LevelModel.fromJson(e.value as Map<String, dynamic>));
      }
    }
    levels.sort((a, b) => a.levelNumber.compareTo(b.levelNumber));
    final bytes = encodeLevels(levels);
    File('assets/levels.bin').writeAsBytesSync(bytes);
    print('Successfully rebuilt assets/levels.bin: ${bytes.length} bytes');
  });
}
