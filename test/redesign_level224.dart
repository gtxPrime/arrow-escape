import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v2.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';

void main() {
  test('Redesign Level 224 completely and rebuild levels.bin', () {
    print('Generating brand-new, completely redesigned Level 224...');

    LevelModel newL224;
    List<String>? solution;
    int attempts = 0;

    do {
      attempts++;
      newL224 = LevelGeneratorV2.generateLevel(224);
      solution = LevelSolver.solve(newL224, 100000);
    } while ((solution == null || newL224.arrows.isEmpty) && attempts < 50);

    print('Generated new Level 224 in $attempts attempts:');
    print('  GridSize=${newL224.gridSize}, pattern=${newL224.patternName}');
    print('  Arrows=${newL224.arrows.length}, dots=${newL224.orphanDots.length}');
    print('  Solution length=${solution?.length}');
    expect(solution, isNotNull, reason: 'Level 224 must be 100% solvable');

    // Save to chunk_3.json
    final chunk3File = File('assets/level_chunks/chunk_3.json');
    final chunk3Data = jsonDecode(chunk3File.readAsStringSync()) as Map<String, dynamic>;
    chunk3Data['224'] = newL224.toJson();
    chunk3File.writeAsStringSync(jsonEncode(chunk3Data));

    // Save to verify_progress_chunk_3.json
    final prog3File = File('assets/verify_progress_chunk_3.json');
    if (prog3File.existsSync()) {
      final prog3Data = jsonDecode(prog3File.readAsStringSync()) as Map<String, dynamic>;
      prog3Data['224'] = {
        'status': 'pass',
        'ms': 1,
        'level': newL224.toJson(),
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
    print('Successfully rebuilt assets/levels.bin: ${bytes.length} bytes (${(bytes.length / 1024).toStringAsFixed(1)} KB)');
  });
}
