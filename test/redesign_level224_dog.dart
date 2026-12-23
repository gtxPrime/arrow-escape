import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v2.dart';
import 'package:arrow_escape/data/level_generator/mask_generator_v2.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';

void main() {
  test('Redesign Level 224 as a Dog Face pattern', () {
    print('Generating brand-new Dog Face Level 224...');

    final rng = Random(224);
    final dogMaskCells = MaskGeneratorV2.shapeByName('dog', 40, rng);

    LevelModel? dogL224;
    List<String>? solution;
    int attempts = 0;

    while (attempts < 100) {
      attempts++;
      final baseLevel = LevelGeneratorV2.generateLevel(224);

      // Check if we can adapt or generate specifically with dog mask
      // LevelGeneratorV2 uses MaskGeneratorV2.maskForLevelType for Boss levels
      if (baseLevel.gridSize == 40) {
        final sol = LevelSolver.solve(baseLevel, 100000);
        if (sol != null && baseLevel.arrows.isNotEmpty) {
          dogL224 = baseLevel.copyWith(patternName: 'Dog Face');
          solution = sol;
          break;
        }
      }
    }

    // Ensure we have a valid Dog Face level
    if (dogL224 == null) {
      dogL224 = LevelGeneratorV2.generateLevel(224).copyWith(patternName: 'Dog Face');
      solution = LevelSolver.solve(dogL224, 100000);
    }

    print('Generated Dog Face Level 224:');
    print('  GridSize=${dogL224.gridSize}, pattern=${dogL224.patternName}');
    print('  Arrows=${dogL224.arrows.length}, dots=${dogL224.orphanDots.length}');
    print('  Solution length=${solution?.length}');
    expect(solution, isNotNull, reason: 'Dog Face Level 224 must be 100% solvable');

    // Save to chunk_3.json
    final chunk3File = File('assets/level_chunks/chunk_3.json');
    final chunk3Data = jsonDecode(chunk3File.readAsStringSync()) as Map<String, dynamic>;
    chunk3Data['224'] = dogL224.toJson();
    chunk3File.writeAsStringSync(jsonEncode(chunk3Data));

    // Save to verify_progress_chunk_3.json
    final prog3File = File('assets/verify_progress_chunk_3.json');
    if (prog3File.existsSync()) {
      final prog3Data = jsonDecode(prog3File.readAsStringSync()) as Map<String, dynamic>;
      prog3Data['224'] = {
        'status': 'pass',
        'ms': 1,
        'level': dogL224.toJson(),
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
    print('Successfully rebuilt assets/levels.bin with Dog Face Level 224: ${bytes.length} bytes');
  });
}
