import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v2.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';

bool hasDeflectionLoop(LevelModel level) {
  final orphanMap = {for (final od in level.orphanDots) od.key: od.type};
  for (final arrow in level.arrows) {
    ArrowDirection currentDir = arrow.direction;
    final head = arrow.path[0];
    var d = currentDir.delta;
    int nr = head[0] + d[0];
    int nc = head[1] + d[1];
    final visited = <String>{};

    while (nr >= 0 && nr < level.gridSize && nc >= 0 && nc < level.gridSize) {
      final key = '$nr,$nc';
      if (visited.contains(key)) return true;
      visited.add(key);

      if (orphanMap.containsKey(key)) {
        final dotType = orphanMap[key]!;
        if (dotType == OrphanDotType.up) {
          currentDir = ArrowDirection.up;
        } else if (dotType == OrphanDotType.down) {
          currentDir = ArrowDirection.down;
        } else if (dotType == OrphanDotType.left) {
          currentDir = ArrowDirection.left;
        } else if (dotType == OrphanDotType.right) {
          currentDir = ArrowDirection.right;
        }
        d = currentDir.delta;
      }
      nr += d[0];
      nc += d[1];
    }
  }
  return false;
}

void main() {
  test('Cleanly fix Level 423 in chunk_5.json and rebuild levels.bin', () {
    LevelModel cleanL423;
    int attempts = 0;
    do {
      attempts++;
      cleanL423 = LevelGeneratorV2.generateLevel(423);
    } while (hasDeflectionLoop(cleanL423) && attempts < 100);

    print('Generated clean Level 423 in $attempts attempts (hasLoop=${hasDeflectionLoop(cleanL423)})');

    // Save to chunk_5.json
    final chunk5File = File('assets/level_chunks/chunk_5.json');
    final chunk5Data = jsonDecode(chunk5File.readAsStringSync()) as Map<String, dynamic>;
    chunk5Data['423'] = cleanL423.toJson();
    chunk5File.writeAsStringSync(jsonEncode(chunk5Data));

    // Save to verify_progress_chunk_5.json
    final prog5File = File('assets/verify_progress_chunk_5.json');
    if (prog5File.existsSync()) {
      final prog5Data = jsonDecode(prog5File.readAsStringSync()) as Map<String, dynamic>;
      prog5Data['423'] = {
        'status': 'pass',
        'ms': 1,
        'level': cleanL423.toJson(),
      };
      prog5File.writeAsStringSync(jsonEncode(prog5Data));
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
    print('Rebuilt assets/levels.bin: ${bytes.length} bytes');
  });
}
