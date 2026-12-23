import 'dart:async';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../../core/constants.dart';
import '../../data/models/level.dart';
import 'components/grid_component.dart';
import 'game_state.dart';

class ArrowPuzzleGame extends FlameGame {
  // ── State ─────────────────────────────────────────────────────────────────────
  final LevelModel level;
  final GameState gameState;
  GridComponent? gridComponent;

  // ── Callbacks to Flutter ──────────────────────────────────────────────────────
  final void Function() onLevelComplete;
  final void Function() onGameOver;
  final void Function() onLifeLost;

  ArrowPuzzleGame({
    required this.level,
    required this.gameState,
    required this.onLevelComplete,
    required this.onGameOver,
    required this.onLifeLost,
  });

  @override
  Color backgroundColor() => Colors.transparent;

  @override
  Future<void> onLoad() async {
    final (gridSize, gridX, gridY) = layoutFor(level, size);

    gridComponent = GridComponent(
      gameState: gameState,
      gridPixelSize: gridSize,
      position: Vector2(gridX, gridY),
    );

    add(gridComponent!);
  }

  @override
  void onGameResize(Vector2 size) {
    super.onGameResize(size);

    final (gridSize, gridX, gridY) = layoutFor(level, size);

    if (gridComponent != null) {
      gridComponent!.position = Vector2(gridX, gridY);
      gridComponent!.resize(gridSize);
    }
  }

  /// Board size and top-left corner. Every used cell must land inside
  /// [screenSize]: anything outside it is drawn but can't be tapped.
  static (double gridSize, double gridX, double gridY) layoutFor(
      LevelModel level, Vector2 screenSize) {
    final levelType = AppConstants.levelTypeFor(level.levelNumber);
    // Clamp scale to 1.0: values > 1.0 make gridPixelWidth > screenSize,
    // giving a negative gridX so edge cells fall outside the Flutter SizedBox
    // and their touch events get clipped. canvasScaleForType can still be set
    // > 1.0 for visual zoom by the InteractiveViewer, not the Flame layout.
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

    // Center the active bounding box [minC..maxC] and [minR..maxR] within the screen.
    // The active center along X is: (minC + (maxC + 1)) / 2 * cellSize.
    // Setting gridX = screenSize.x / 2 - activeCenterX ensures active mask columns
    // are centered with equal padding on left and right, preventing edge arrows from
    // being pushed outside GameWidget's hit test bounds.
    final gridX = screenSize.x / 2 - ((minC + maxC + 1) / 2.0) * cellSize;
    final gridY = screenSize.y / 2 - ((minR + maxR + 1) / 2.0) * cellSize;

    return (gridPixelWidth, gridX, gridY);
  }

  /// Reset board to initial state (restart level)
  void resetLevel() {
    gameState.resetLevel();
    gridComponent?.rebuild();
  }

  /// Rewind the last escape. Returns false if nothing could be undone.
  bool undo() {
    final ok = gameState.undo();
    if (ok) gridComponent?.rebuild();
    return ok;
  }
}
