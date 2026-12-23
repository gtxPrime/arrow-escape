import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';
import 'package:arrow_escape/data/level_binary_codec_v3.dart';
import 'package:arrow_escape/core/constants.dart';
import 'package:flame/game.dart';

(double gridSize, double gridX, double gridY) calcLayout(LevelModel level, Vector2 screenSize) {
  final levelType = AppConstants.levelTypeFor(level.levelNumber);
  final scale = AppConstants.canvasScaleForType(levelType).clamp(0.1, 1.0);

  double activeCols = level.gridSize.toDouble();
  double activeRows = level.gridSize.toDouble();
  int minR = 0, maxR = level.gridSize - 1, minC = 0, maxC = level.gridSize - 1;

  if (level.mask.isNotEmpty) {
    int maskMinR = 999, maskMaxR = -1, maskMinC = 999, maskMaxC = -1;
    for (final cell in level.mask) {
      final parts = cell.split(',');
      final r = int.parse(parts[0]);
      final c = int.parse(parts[1]);
      if (r < maskMinR) maskMinR = r;
      if (r > maskMaxR) maskMaxR = r;
      if (c < maskMinC) maskMinC = c;
      if (c > maskMaxC) maskMaxC = c;
    }
    if (maskMinR <= maskMaxR && maskMinC <= maskMaxC) {
      minR = maskMinR;
      maxR = maskMaxR;
      minC = maskMinC;
      maxC = maskMaxC;
      activeRows = (maxR - minR + 1).toDouble();
      activeCols = (maxC - minC + 1).toDouble();
    }
  }

  final maxW = screenSize.x * scale;
  final maxH = screenSize.y * scale;

  final cellW = maxW / activeCols;
  final cellH = maxH / activeRows;
  final cellSize = cellW < cellH ? cellW : cellH;

  final gridPixelWidth = level.gridSize * cellSize;

  final gridX = screenSize.x / 2 - ((minC + maxC + 1) / 2.0) * cellSize;
  final gridY = screenSize.y / 2 - ((minR + maxR + 1) / 2.0) * cellSize;

  return (gridPixelWidth, gridX, gridY);
}

void main() {
  test('Verify all arrows in Level 234 and 465 are within screen bounds', () {
    final binFile = File('assets/levels.bin');
    final decoder = LevelBinaryDecoder.fromBytes(binFile.readAsBytesSync());

    final screens = [
      Vector2(360, 640),
      Vector2(390, 844),
      Vector2(412, 915),
      Vector2(768, 1024),
    ];

    for (final screen in screens) {
      for (final lvlNum in [234, 465]) {
        final level = decoder.decodeLevelByNumber(lvlNum)!;
        final (gridPixelSize, gridX, gridY) = calcLayout(level, screen);
        final cellSize = gridPixelSize / level.gridSize;

        for (final arrow in level.arrows) {
          for (final pt in arrow.path) {
            final cellLeft = gridX + pt[1] * cellSize;
            final cellRight = gridX + (pt[1] + 1) * cellSize;
            final cellTop = gridY + pt[0] * cellSize;
            final cellBottom = gridY + (pt[0] + 1) * cellSize;

            expect(cellLeft, greaterThanOrEqualTo(-0.01),
                reason: 'Level $lvlNum arrow ${arrow.id} cellLeft ($cellLeft) < 0 on screen $screen');
            expect(cellRight, lessThanOrEqualTo(screen.x + 0.01),
                reason: 'Level $lvlNum arrow ${arrow.id} cellRight ($cellRight) > screen.x (${screen.x}) on screen $screen');
            expect(cellTop, greaterThanOrEqualTo(-0.01),
                reason: 'Level $lvlNum arrow ${arrow.id} cellTop ($cellTop) < 0 on screen $screen');
            expect(cellBottom, lessThanOrEqualTo(screen.y + 0.01),
                reason: 'Level $lvlNum arrow ${arrow.id} cellBottom ($cellBottom) > screen.y (${screen.y}) on screen $screen');
          }
        }
      }
    }
  });

  test('Verify all 1500 levels have all arrows within screen bounds', () {
    final binFile = File('assets/levels.bin');
    final decoderV2 = LevelBinaryDecoder.fromBytes(binFile.readAsBytesSync());

    final binFileV3 = File('assets/levels_v3.bin');
    LevelBinaryDecoderV3? decoderV3;
    if (binFileV3.existsSync()) {
      decoderV3 = LevelBinaryDecoderV3.fromBytes(binFileV3.readAsBytesSync());
    }

    final screen = Vector2(390, 650);

    for (int lvl = 1; lvl <= 1500; lvl++) {
      LevelModel? level;
      if (lvl <= 500) {
        level = decoderV2.decodeLevelByNumber(lvl);
      } else if (decoderV3 != null) {
        level = decoderV3.decodeLevelByNumber(lvl);
      }
      if (level == null) continue;

      final (gridPixelSize, gridX, gridY) = calcLayout(level, screen);
      final cellSize = gridPixelSize / level.gridSize;

      for (final arrow in level.arrows) {
        for (final pt in arrow.path) {
          final cellLeft = gridX + pt[1] * cellSize;
          final cellRight = gridX + (pt[1] + 1) * cellSize;
          final cellTop = gridY + pt[0] * cellSize;
          final cellBottom = gridY + (pt[0] + 1) * cellSize;

          expect(cellLeft, greaterThanOrEqualTo(-0.01),
              reason: 'Level $lvl arrow ${arrow.id} cellLeft < 0');
          expect(cellRight, lessThanOrEqualTo(screen.x + 0.01),
              reason: 'Level $lvl arrow ${arrow.id} cellRight > screen.x');
          expect(cellTop, greaterThanOrEqualTo(-0.01),
              reason: 'Level $lvl arrow ${arrow.id} cellTop < 0');
          expect(cellBottom, lessThanOrEqualTo(screen.y + 0.01),
              reason: 'Level $lvl arrow ${arrow.id} cellBottom > screen.y');
        }
      }
    }
  });
}
