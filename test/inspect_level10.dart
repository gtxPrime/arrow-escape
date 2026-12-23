import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v2.dart';

void main() {
  test('Inspect Level 10 solvability', () {
    final file = File('assets/levels.bin');
    final bytes = file.readAsBytesSync();
    final decoder = LevelBinaryDecoder.fromBytes(bytes);
    final l10Bin = decoder.decodeLevelByNumber(10)!;

    print('Level 10 from bin: pattern=${l10Bin.patternName}, gridSize=${l10Bin.gridSize}, arrows=${l10Bin.arrows.length}');
    final solBin = LevelSolver.solve(l10Bin, 500000);
    print('Level 10 from bin solution: ${solBin != null ? "FOUND (len ${solBin.length})" : "NULL"}');

    final l10Gen = LevelGeneratorV2.generateLevel(10);
    print('Level 10 from GenV2: pattern=${l10Gen.patternName}, gridSize=${l10Gen.gridSize}, arrows=${l10Gen.arrows.length}');
    final solGen = LevelSolver.solve(l10Gen, 500000);
    print('Level 10 from GenV2 solution: ${solGen != null ? "FOUND (len ${solGen.length})" : "NULL"}');
  });
}
