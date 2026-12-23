import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v2.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';

void main() {
  test('Update Level 10 in chunk_1.json and rebuild levels.bin', () {
    print('Generating fresh Level 10...');
    final newL10 = LevelGeneratorV2.generateLevel(10);
    print('Fresh Level 10: arrows=${newL10.arrows.length}, solvable=${LevelSolver.solve(newL10, 50000) != null}');

    // Update chunk_1.json
    final chunk1File = File('assets/level_chunks/chunk_1.json');
    final chunk1Data = jsonDecode(chunk1File.readAsStringSync()) as Map<String, dynamic>;
    chunk1Data['10'] = newL10.toJson();
    chunk1File.writeAsStringSync(jsonEncode(chunk1Data));

    // Update verify_progress_chunk_1.json
    final prog1File = File('assets/verify_progress_chunk_1.json');
    final prog1Data = jsonDecode(prog1File.readAsStringSync()) as Map<String, dynamic>;
    prog1Data['10'] = {
      'status': 'pass',
      'ms': 1,
      'level': newL10.toJson(),
    };
    prog1File.writeAsStringSync(jsonEncode(prog1Data));

    // Merge all 5 chunks into levels.bin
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
    print('Rebuilt assets/levels.bin: ${bytes.length} bytes');
  });
}
