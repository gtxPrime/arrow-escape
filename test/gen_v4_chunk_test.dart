// ignore_for_file: avoid_print
// Generates base levels for levels_v4.bin (1501..TO) into resumable JSON
// files, one per worker isolate.
//
//   flutter test test/gen_v4_chunk_test.dart --dart-define=TO=2000
//
// Re-running skips levels that are already saved.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v3.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/game/board_sim.dart';

const _from = int.fromEnvironment('FROM', defaultValue: 1501);
const _to = int.fromEnvironment('TO', defaultValue: 2000);
const _workers = int.fromEnvironment('WORKERS', defaultValue: 4);

bool _valid(LevelModel l) {
  if (l.patternName == 'fallback') return false;
  if (l.arrows.length < (l.gridSize ~/ 2).clamp(8, 999)) return false;
  return BoardSim.fromLevel(l)
          .solve(preferredOrder: l.solutionOrder, budget: 6000) !=
      null;
}

/// Worker: handles every level n where (n - from) % workers == w.
Future<List<int>> _work(List<int> args) async {
  final w = args[0], from = args[1], to = args[2], workers = args[3];
  final file = File('tool/v4_chunks/worker_$w.json');
  final cache = <String, dynamic>{};
  if (file.existsSync()) {
    cache.addAll(jsonDecode(file.readAsStringSync()) as Map<String, dynamic>);
  }
  final failed = <int>[];
  for (int n = from + w; n <= to; n += workers) {
    if (cache.containsKey('$n')) continue;
    final sw = Stopwatch()..start();
    final level = LevelGeneratorV3.generateLevel(n);
    final ok = _valid(level);
    print('[w$w] level $n arrows=${level.arrows.length} ok=$ok '
        '${sw.elapsedMilliseconds}ms');
    if (!ok) {
      failed.add(n);
      continue;
    }
    cache['$n'] = level.toJson();
    file.writeAsStringSync(jsonEncode(cache));
  }
  return failed;
}

void main() {
  test('generate v4 levels $_from-$_to', () async {
    Directory('tool/v4_chunks').createSync(recursive: true);
    final results = await Future.wait([
      for (int w = 0; w < _workers; w++)
        Isolate.run(() => _work([w, _from, _to, _workers]))
    ]);
    final failed = results.expand((r) => r).toList()..sort();
    print('ALL DONE, failed: $failed');
  }, timeout: const Timeout(Duration(hours: 4)));
}
