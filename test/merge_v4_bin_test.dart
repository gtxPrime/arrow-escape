// ignore_for_file: avoid_print
// Merges tool/v4_chunks/worker_*.json into assets/levels_v4.bin (1501–2000).
//
//   flutter test test/merge_v4_bin_test.dart
//
// Any level missing from the chunks is generated here; if that layout is
// invalid, a layout from another seed is used and renumbered.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/level_binary_codec_v3.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v3.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/game/board_sim.dart';

const _from = 1501;
const _to = 2000;

bool _valid(LevelModel l) =>
    l.patternName != 'fallback' &&
    l.arrows.length >= (l.gridSize ~/ 2).clamp(8, 999) &&
    BoardSim.fromLevel(l).solve(preferredOrder: l.solutionOrder, budget: 6000) !=
        null;

void main() {
  test('merge v4 bin', () {
    final levels = <int, LevelModel>{};
    for (final f in Directory('tool/v4_chunks')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))) {
      final map = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      map.forEach((k, v) {
        levels[int.parse(k)] = LevelModel.fromJson(v as Map<String, dynamic>);
      });
    }

    for (int n = _from; n <= _to; n++) {
      if (levels.containsKey(n)) continue;
      final own = LevelGeneratorV3.generateLevel(n);
      if (_valid(own)) {
        levels[n] = own;
        print('level $n: generated during merge');
        continue;
      }
      for (int k = 1; k <= 6; k++) {
        final alt = LevelGeneratorV3.generateLevel(n + 1000 * k);
        if (!_valid(alt)) continue;
        // Re-key arrow ids/solution to the real level number.
        final ids = {
          for (int i = 0; i < alt.arrows.length; i++)
            alt.arrows[i].id: 'a_${n}_$i'
        };
        levels[n] = alt.copyWith(
          levelNumber: n,
          patternName: alt.patternName.replaceAll('${n + 1000 * k}', '$n'),
          arrows: [
            for (final a in alt.arrows) a.copyWith(id: ids[a.id])
          ],
          solutionOrder: [for (final id in alt.solutionOrder) ids[id] ?? id],
        );
        print('level $n: substituted seed ${n + 1000 * k}');
        break;
      }
      expect(levels.containsKey(n), isTrue, reason: 'could not build $n');
    }

    final ordered = [for (int n = _from; n <= _to; n++) levels[n]!];
    final bytes = encodeLevelsV3(ordered);
    File('assets/levels_v4.bin').writeAsBytesSync(bytes);
    print('wrote assets/levels_v4.bin: ${bytes.length ~/ 1024} KB, '
        '${ordered.length} levels');

    // Round-trip check.
    final dec = LevelBinaryDecoderV3.fromBytes(bytes, firstLevel: _from);
    expect(dec.levelCount, _to - _from + 1);
    for (final n in [_from, 1750, _to]) {
      final l = dec.decodeLevelByNumber(n)!;
      expect(l.levelNumber, n);
      expect(l.arrows.length, levels[n]!.arrows.length);
      expect(
          BoardSim.fromLevel(l)
              .solve(preferredOrder: l.solutionOrder, budget: 6000),
          isNotNull);
    }
  }, timeout: const Timeout(Duration(hours: 1)));
}
