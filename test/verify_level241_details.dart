import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';

void main() {
  test('Verify Level 241 details in levels.bin', () {
    final binFile = File('assets/levels.bin');
    final bytes = binFile.readAsBytesSync();
    final decoder = LevelBinaryDecoder.fromBytes(bytes);
    final l241 = decoder.decodeLevelByNumber(241)!;

    print('=== LEVEL 241 VERIFICATION ===');
    print('  Level Number: ${l241.levelNumber}');
    print('  Grid Size: ${l241.gridSize}');
    print('  Pattern Name: ${l241.patternName}');
    print('  Total Arrows: ${l241.arrows.length}');
    print('  Total Direction Dots: ${l241.orphanDots.length}');
    
    final solution = LevelSolver.solve(l241, 100000);
    print('  Solvable: ${solution != null}');
    print('  Solution Length: ${solution?.length} moves');

    expect(l241.arrows.length, greaterThan(100));
    expect(solution, isNotNull);
  });
}
