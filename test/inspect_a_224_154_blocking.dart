import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';

void main() {
  test('Inspect a_224_154 ray and blocking elements', () {
    final binFile = File('assets/levels.bin');
    final bytes = binFile.readAsBytesSync();
    final decoder = LevelBinaryDecoder.fromBytes(bytes);
    final level224 = decoder.decodeLevelByNumber(224)!;

    final target = level224.arrows.firstWhere((a) => a.id == 'a_224_154');
    print('Target arrow: id=${target.id}, head=${target.path[0]}, tail=${target.path.last}, dir=${target.direction}');

    final orphanMap = {for (final od in level224.orphanDots) od.key: od.type};

    // Trace ray from head [36, 10] pointing DOWN
    int r = 36;
    int c = 10;
    ArrowDirection dir = ArrowDirection.down;

    print('\nTracing ray from [36, 10] DOWN:');
    while (r >= 0 && r < 40 && c >= 0 && c < 40) {
      r += dir.delta[0];
      c += dir.delta[1];
      if (r < 0 || r >= 40 || c < 0 || c >= 40) {
        print('  Ray EXITED grid at [$r, $c]!');
        break;
      }

      final cellKey = '$r,$c';
      final dot = orphanMap[cellKey];

      // Check if any arrow body occupies cell [r, c]
      String occupiedBy = '';
      for (final a in level224.arrows) {
        if (a.id == target.id) continue;
        for (int i = 0; i < a.path.length; i++) {
          final pt = a.path[i];
          if (pt[0] == r && pt[1] == c) {
            occupiedBy += '${a.id} (part ${i == 0 ? "HEAD" : "BODY"}), ';
          }
        }
      }

      print('  Cell [$r, $c]: dot=${dot?.name ?? "none"}, occupiedBy=${occupiedBy.isEmpty ? "NONE" : occupiedBy}');

      if (dot != null) {
        if (dot == OrphanDotType.up) dir = ArrowDirection.up;
        else if (dot == OrphanDotType.down) dir = ArrowDirection.down;
        else if (dot == OrphanDotType.left) dir = ArrowDirection.left;
        else if (dot == OrphanDotType.right) dir = ArrowDirection.right;
      }
    }
  });
}
