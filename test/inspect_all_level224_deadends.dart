import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';

void main() {
  test('Test tapping every arrow in Level 224 to find dead ends', () {
    final binFile = File('assets/levels.bin');
    final bytes = binFile.readAsBytesSync();
    final decoder = LevelBinaryDecoder.fromBytes(bytes);
    final level224 = decoder.decodeLevelByNumber(224)!;

    print('=== TESTING ALL 157 ARROWS IN LEVEL 224 ===');

    int deadEndsCount = 0;

    for (final arrow in level224.arrows) {
      final gs = level224.gridSize;
      final head = arrow.path[0];
      final d = arrow.direction.delta;
      final nr = head[0] + d[0];
      final nc = head[1] + d[1];

      // Check if exit ray is blocked by another arrow body
      bool isBlocked = false;
      if (nr >= 0 && nr < gs && nc >= 0 && nc < gs) {
        for (final other in level224.arrows) {
          if (other.id == arrow.id) continue;
          for (final pt in other.path) {
            if (pt[0] == nr && pt[1] == nc) {
              isBlocked = true;
              break;
            }
          }
          if (isBlocked) break;
        }
      }

      if (isBlocked || arrow.colorGroup != null) {
        // Cannot move / color-locked
        continue;
      }

      // If we remove this arrow from level224, can the rest of the level be solved?
      final remainingArrows = level224.arrows.where((a) => a.id != arrow.id).toList();
      final remainingLevel = level224.copyWith(arrows: remainingArrows);
      final remainingSol = LevelSolver.solve(remainingLevel, 10000);

      if (remainingSol == null) {
        deadEndsCount++;
        print('  DEAD END IF TAPPED FIRST: id=${arrow.id}, head=[${head[0]}, ${head[1]}], dir=${arrow.direction}, colorGroup=${arrow.colorGroup}');
      }
    }

    print('\nTotal initial moves that create DEAD ENDS: $deadEndsCount / ${level224.arrows.length}');
  });
}
