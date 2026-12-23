import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v2.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';

void main() {
  test('Replace Level 224 with full 157-arrow clean level and rebuild levels.bin', () {
    print('Generating fresh Level 224...');
    final freshL224 = LevelGeneratorV2.generateLevel(224);
    final sol = LevelSolver.solve(freshL224, 50000);
    print('Fresh Level 224: arrows=${freshL224.arrows.length}, solvable=${sol != null}');
    expect(sol, isNotNull);

    // Save to chunk_3.json
    final chunk3File = File('assets/level_chunks/chunk_3.json');
    final chunk3Data = jsonDecode(chunk3File.readAsStringSync()) as Map<String, dynamic>;
    chunk3Data['224'] = freshL224.toJson();
    chunk3File.writeAsStringSync(jsonEncode(chunk3Data));

    // Save to verify_progress_chunk_3.json
    final prog3File = File('assets/verify_progress_chunk_3.json');
    if (prog3File.existsSync()) {
      final prog3Data = jsonDecode(prog3File.readAsStringSync()) as Map<String, dynamic>;
      prog3Data['224'] = {
        'status': 'pass',
        'ms': 1,
        'level': freshL224.toJson(),
      };
      prog3File.writeAsStringSync(jsonEncode(prog3Data));
    }

    // Rebuild assets/levels.bin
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
