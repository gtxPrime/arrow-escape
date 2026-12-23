import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';

void main() {
  test('Remove infinite loop dot from Level 423 and rebuild levels.bin', () {
    final chunk5File = File('assets/level_chunks/chunk_5.json');
    final chunk5Data = jsonDecode(chunk5File.readAsStringSync()) as Map<String, dynamic>;

    if (chunk5Data.containsKey('423')) {
      final levelMap = chunk5Data['423'] as Map<String, dynamic>;
      final level = LevelModel.fromJson(levelMap);

      // Filter out orphan dots at [6,6]
      final fixedDots = level.orphanDots.where((d) => !(d.row == 6 && d.col == 6)).toList();
      final fixedLevel = level.copyWith(orphanDots: fixedDots);
      chunk5Data['423'] = fixedLevel.toJson();
      print('Fixed Level 423: removed dot at [6,6]');
    }

    chunk5File.writeAsStringSync(jsonEncode(chunk5Data));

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
