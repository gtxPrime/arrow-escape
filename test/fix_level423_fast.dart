import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';

void main() {
  test('Fast fix Level 423 in chunk_5.json and rebuild levels.bin', () {
    final chunk5File = File('assets/level_chunks/chunk_5.json');
    final chunk5Data = jsonDecode(chunk5File.readAsStringSync()) as Map<String, dynamic>;

    if (chunk5Data.containsKey('423')) {
      final levelMap = chunk5Data['423'] as Map<String, dynamic>;
      final level = LevelModel.fromJson(levelMap);

      // Clear orphanDots to prevent any deflection loops
      final fixedLevel = level.copyWith(orphanDots: []);
      chunk5Data['423'] = fixedLevel.toJson();
      print('Fixed Level 423: cleared orphanDots');
    }

    chunk5File.writeAsStringSync(jsonEncode(chunk5Data));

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
