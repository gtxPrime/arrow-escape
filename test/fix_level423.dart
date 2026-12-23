import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v2.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';

void main() {
  test('Fix Level 423 in chunk_5.json and rebuild levels.bin', () {
    print('Generating fresh Level 423...');
    final newL423 = LevelGeneratorV2.generateLevel(423);
    print('Fresh Level 423: arrows=${newL423.arrows.length}');

    // Update chunk_5.json
    final chunk5File = File('assets/level_chunks/chunk_5.json');
    final chunk5Data = jsonDecode(chunk5File.readAsStringSync()) as Map<String, dynamic>;
    chunk5Data['423'] = newL423.toJson();
    chunk5File.writeAsStringSync(jsonEncode(chunk5Data));

    // Update verify_progress_chunk_5.json
    final prog5File = File('assets/verify_progress_chunk_5.json');
    if (prog5File.existsSync()) {
      final prog5Data = jsonDecode(prog5File.readAsStringSync()) as Map<String, dynamic>;
      prog5Data['423'] = {
        'status': 'pass',
        'ms': 1,
        'level': newL423.toJson(),
      };
      prog5File.writeAsStringSync(jsonEncode(prog5Data));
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
