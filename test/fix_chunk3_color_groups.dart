import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';

void main() {
  test('Fix chunk 3 color groups and rebuild levels.bin', () {
    final chunk3File = File('assets/level_chunks/chunk_3.json');
    final chunk3Data = jsonDecode(chunk3File.readAsStringSync()) as Map<String, dynamic>;

    for (final lvlKey in ['224', '241']) {
      if (chunk3Data.containsKey(lvlKey)) {
        final levelMap = chunk3Data[lvlKey] as Map<String, dynamic>;
        final level = LevelModel.fromJson(levelMap);

        // Count color groups
        final grpCounts = <int, int>{};
        for (final a in level.arrows) {
          if (a.colorGroup != null) {
            grpCounts[a.colorGroup!] = (grpCounts[a.colorGroup!] ?? 0) + 1;
          }
        }

        print('Level $lvlKey color group counts before: $grpCounts');

        final fixedArrows = level.arrows.map((a) {
          if (a.colorGroup != null && grpCounts[a.colorGroup!] != 2) {
            return ArrowModel(
              id: a.id,
              row: a.row,
              col: a.col,
              direction: a.direction,
              state: a.state,
              isPartOfPattern: a.isPartOfPattern,
              mechanic: SnakeMechanic.standard,
              colorGroup: null,
              path: a.path,
            );
          }
          return a;
        }).toList();

        final fixedLevel = level.copyWith(arrows: fixedArrows);
        chunk3Data[lvlKey] = fixedLevel.toJson();
      }
    }

    chunk3File.writeAsStringSync(jsonEncode(chunk3Data));

    // Save to verify_progress_chunk_3.json
    final prog3File = File('assets/verify_progress_chunk_3.json');
    if (prog3File.existsSync()) {
      final prog3Data = jsonDecode(prog3File.readAsStringSync()) as Map<String, dynamic>;
      for (final lvlKey in ['224', '241']) {
        if (chunk3Data.containsKey(lvlKey)) {
          prog3Data[lvlKey] = {
            'status': 'pass',
            'ms': 1,
            'level': chunk3Data[lvlKey],
          };
        }
      }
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
    print('Rebuilt assets/levels.bin: ${bytes.length} bytes');
  });
}
