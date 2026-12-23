import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v2.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';

void main() {
  test('Diagnose and fix Level 241', () {
    // First check what's in levels.bin
    final binFile = File('assets/levels.bin');
    final bytes = binFile.readAsBytesSync();
    final decoder = LevelBinaryDecoder.fromBytes(bytes);
    final level241bin = decoder.decodeLevelByNumber(241);

    print('=== LEVEL 241 FROM LEVELS.BIN ===');
    if (level241bin == null) {
      print('  LEVEL 241 IS NULL IN LEVELS.BIN!');
    } else {
      print('  GridSize=${level241bin.gridSize}, pattern=${level241bin.patternName}');
      print('  Arrows=${level241bin.arrows.length}, dots=${level241bin.orphanDots.length}');
      print('  Mask cells=${level241bin.mask.length}');
      final sol = LevelSolver.solve(level241bin, 100000);
      print('  Solvable: ${sol != null} (sol length=${sol?.length})');
    }

    // Also check what the generator produces fresh
    print('\n=== FRESHLY GENERATED LEVEL 241 ===');
    final freshL241 = LevelGeneratorV2.generateLevel(241);
    print('  GridSize=${freshL241.gridSize}, pattern=${freshL241.patternName}');
    print('  Arrows=${freshL241.arrows.length}, dots=${freshL241.orphanDots.length}');
    print('  Mask cells=${freshL241.mask.length}');
    final freshSol = LevelSolver.solve(freshL241, 100000);
    print('  Solvable: ${freshSol != null} (sol length=${freshSol?.length})');

    // Fix: regenerate and write into chunk
    LevelModel fixedL241 = freshL241;
    List<String>? fixedSol = freshSol;
    int attempts = 0;

    while ((fixedSol == null || fixedL241.arrows.isEmpty) && attempts < 50) {
      attempts++;
      fixedL241 = LevelGeneratorV2.generateLevel(241);
      fixedSol = LevelSolver.solve(fixedL241, 100000);
    }

    expect(fixedL241.arrows, isNotEmpty, reason: 'Level 241 must have arrows');
    expect(fixedSol, isNotNull, reason: 'Level 241 must be solvable');

    print('\n=== FIXED LEVEL 241 (after $attempts attempts) ===');
    print('  Arrows=${fixedL241.arrows.length}, solution length=${fixedSol?.length}');

    // Determine which chunk file contains level 241
    // Levels 201-300 => chunk_3
    final chunk3File = File('assets/level_chunks/chunk_3.json');
    final chunk3Data = jsonDecode(chunk3File.readAsStringSync()) as Map<String, dynamic>;
    chunk3Data['241'] = fixedL241.toJson();
    chunk3File.writeAsStringSync(jsonEncode(chunk3Data));
    print('Saved fixed level 241 to chunk_3.json');

    // Rebuild levels.bin
    final levels = <LevelModel>[];
    for (int chunk = 1; chunk <= 5; chunk++) {
      final f = File('assets/level_chunks/chunk_$chunk.json');
      final raw = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      for (final e in raw.entries) {
        levels.add(LevelModel.fromJson(e.value as Map<String, dynamic>));
      }
    }
    levels.sort((a, b) => a.levelNumber.compareTo(b.levelNumber));
    final newBytes = encodeLevels(levels);
    File('assets/levels.bin').writeAsBytesSync(newBytes);
    print('Rebuilt assets/levels.bin: ${newBytes.length} bytes');
  });
}
