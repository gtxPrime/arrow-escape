import 'dart:math';

import 'package:flame/components.dart';
import 'package:flame/effects.dart';
import 'package:flame/events.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/constants.dart';
import '../../core/app_colors.dart';
import '../../data/models/arrow.dart';
import '../../data/models/level.dart';
import '../game_state.dart';
import '../twist_art.dart';
import 'fx_component.dart';
import 'grid_component.dart';

/// Renders a multi-cell arrow that winds through the grid.
///
/// path[0] = HEAD (carries the arrowhead triangle, exits first)
/// path[last] = TAIL (exits last — the "rope pulled through" effect)
///
/// Tapping anywhere on the body initiates a head-first sliding exit:
/// the arrowhead pulls out in the arrow's direction, the body follows
/// segment by segment, and the tail disappears last.
///
/// LONG PRESS: holding for 300 ms shows a dashed glowing preview of the
/// arrow's exit path through any deflection dots to the board edge.
class ArrowComponent extends PositionComponent with TapCallbacks, HasPaint {
  ArrowModel arrowModel;
  double cellSize;
  final GameState gameState;
  final LevelType levelType;

  bool _isAnimating = false;

  // ── Animation clock & twist effects ────────────────────────────────────────
  double _time = 0.0;
  TwistEventType? _fxType;
  double _fxTime = 0.0;
  static const double _kFxDuration = 0.7;
  bool _isBlockedAnimating = false;
  double _blockDuration = 0.0;
  double _blockTime = 0.0;
  double _maxBlockSlide = 0.0;
  double _slideOffset = 0.0;

  // ── Spinner head turn ──────────────────────────────────────────────────────
  double _turnFrom = 0.0;
  double _turnT = 1.0; // 0 → 1 while the head swings to its new side
  static const double _kTurnDuration = 0.22;

  /// Where the head points right now, easing through a turn.
  double get _headAngle {
    final to = arrowModel.direction.rotationRadians;
    if (_turnT >= 1) return to;
    var delta = (to - _turnFrom) % (2 * pi); // always swings clockwise
    if (delta > pi * 1.75) delta -= 2 * pi;
    return _turnFrom + delta * Curves.easeOutBack.transform(_turnT);
  }

  // ── Shell unlock pulse animation ──────────────────────────────────────────────
  bool _isUnlockPulsing = false;
  double _unlockPulseTime = 0.0;
  static const double _kUnlockPulseDuration = 0.55;

  // ── Long-press preview ─────────────────────────────────────────────────────────────
  static const double _kLongPressThreshold = 0.30; // 300 ms
  double _longPressAccum = 0.0;
  bool _isTouchDown = false;
  bool _isPreviewMode = false;
  List<Offset>? _previewPath; // pixel coords from head-step-1 → off-screen
  double _previewPhase = 0.0; // marching-ants animation phase (0–1)

  // ── Exit state ──────────────────────────────────────────────────────────────────
  bool _isExiting = false;
  double _exitProgress = 0.0;
  double _exitDuration = 0.35;

  /// Pre-built deflected exit track (farthest → head), null = straight exit
  List<Offset>? _deflectedExtension;

  // ── Caching for static paths and coordinates ─────────────────────────────
  List<Offset>? _cachedPathPx;
  List<Offset>? _cachedTrack;
  List<double>? _cachedDist;
  double? _cachedHeadDist;
  double? _cachedTailDist;
  Path? _cachedBodyPath;
  Path? _cachedCaretPath;

  void _invalidateCache() {
    _cachedPathPx = null;
    _cachedTrack = null;
    _cachedDist = null;
    _cachedHeadDist = null;
    _cachedTailDist = null;
    _cachedBodyPath = null;
    _cachedCaretPath = null;
  }

  bool _arePathsEqual(List<List<int>> a, List<List<int>> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i][0] != b[i][0] || a[i][1] != b[i][1]) return false;
    }
    return true;
  }

  // Group colors for colorLock / colorKey pairs are retrieved dynamically from AppColors.getGroupColor


  ArrowComponent({
    required this.arrowModel,
    required this.cellSize,
    required this.gameState,
    this.levelType = LevelType.normal,
  }) : super(size: Vector2.all(cellSize * gameState.level.gridSize));

  void updateCellSize(double newSize) {
    cellSize = newSize;
    size = Vector2.all(newSize * gameState.level.gridSize);
    _invalidateCache();
  }

  // ── Hit test: tap anywhere along the arrow body ───────────────────────────

  @override
  bool containsLocalPoint(Vector2 point) {
    if (_isExiting) return false;
    final margin = cellSize * 0.25;
    for (final pt in arrowModel.path) {
      final cellLeft = pt[1] * cellSize - margin;
      final cellRight = (pt[1] + 1) * cellSize + margin;
      final cellTop = pt[0] * cellSize - margin;
      final cellBottom = (pt[0] + 1) * cellSize + margin;
      if (point.x >= cellLeft && point.x <= cellRight &&
          point.y >= cellTop && point.y <= cellBottom) {
        return true;
      }
    }
    return false;
  }

  @override
  void onTapDown(TapDownEvent event) {
    _isTouchDown = true;
    _longPressAccum = 0.0;
  }

  @override
  void onTapUp(TapUpEvent event) {
    final wasPreview = _isPreviewMode;
    _isTouchDown = false;
    _longPressAccum = 0.0;
    _isPreviewMode = false;
    _previewPath = null;
    if (wasPreview) return; // long-press released — don’t trigger a move
    if (_isAnimating) return;
    _triggerMove();
  }

  @override
  void onTapCancel(TapCancelEvent event) {
    _isTouchDown = false;
    _longPressAccum = 0.0;
    _isPreviewMode = false;
    _previewPath = null;
  }

  void _triggerMove() {
    if (_isAnimating) return;
    _isAnimating = true;

    final result = gameState.tapArrow(arrowModel.id);
    // A late tap can put a timed spinner back on its previous side.
    for (final a in gameState.arrows) {
      if (a.id == arrowModel.id) arrowModel.direction = a.direction;
    }
    switch (result) {
      case TapResult.exited:
        _startExitAnimation();
        break;
      case TapResult.blocked:
        _playBlockAnimation();
        break;
      case TapResult.locked:
      case TapResult.frozen:
        _playLockedAnimation();
        break;
      case TapResult.ignored:
        _isAnimating = false;
        break;
    }
  }

  FxComponent? get _fx {
    final p = parent;
    return p is GridComponent ? p.fx : null;
  }

  Offset? _headPx; // last drawn head position while exiting
  double _trailClock = 0;

  // ── Exit: head-first pull-through ────────────────────────────────────────

  void _startExitAnimation() {
    final fx = _fx;
    // Long combos also feel faster.
    _exitDuration = (0.4 + arrowModel.path.length * 0.08) *
        (1 - 0.3 * (fx?.heat ?? 0));
    final head = arrowModel.path[0];
    fx?.exitBurst(
        Offset((head[1] + 0.5) * cellSize, (head[0] + 0.5) * cellSize),
        arrowModel.direction.rotationRadians,
        _color(),
        cellSize);
    _exitProgress = 0.0;
    _isExiting = true;
    _deflectedExtension = _buildDeflectedExtension();
    _invalidateCache();
  }

  /// Pre-computes the full exit track for arrows that pass through orphan dots.
  /// Returns a list of Offsets from FARTHEST point → first-step-from-head,
  /// or null if the exit is a plain straight line.
  List<Offset>? _buildDeflectedExtension() {
    final orphanDots = Map<String, OrphanDotType>.from(gameState.orphanDots);
    for (final dot in gameState.getConsumedDotsForArrow(arrowModel.id)) {
      orphanDots[dot.key] = dot.type;
    }
    if (orphanDots.isEmpty) return null;

    ArrowDirection currentDir = arrowModel.direction;
    final head = arrowModel.path[0];
    final gridSize = gameState.level.gridSize;
    final pts = <Offset>[];
    var d = currentDir.delta;
    int nr = head[0] + d[0];
    int nc = head[1] + d[1];
    final visited = <String>{};
    bool hasDeflection = false;

    while (nr >= 0 && nr < gridSize && nc >= 0 && nc < gridSize) {
      final key = '$nr,$nc';
      if (visited.contains(key)) break;
      visited.add(key);
      pts.add(Offset((nc + 0.5) * cellSize, (nr + 0.5) * cellSize));

      if (orphanDots.containsKey(key)) {
        final dotType = orphanDots[key]!;
        if (dotType == OrphanDotType.up) {
          hasDeflection = true;
          currentDir = ArrowDirection.up;
        } else if (dotType == OrphanDotType.down) {
          hasDeflection = true;
          currentDir = ArrowDirection.down;
        } else if (dotType == OrphanDotType.left) {
          hasDeflection = true;
          currentDir = ArrowDirection.left;
        } else if (dotType == OrphanDotType.right) {
          hasDeflection = true;
          currentDir = ArrowDirection.right;
        }
      }

      d = currentDir.delta;
      nr += d[0];
      nc += d[1];
    }

    if (!hasDeflection) return null;

    // Pad a few off-screen cells in the final direction so the tail fully exits
    for (int i = 0; i <= 5; i++) {
      pts.add(Offset(
          (nc + d[1] * i + 0.5) * cellSize, (nr + d[0] * i + 0.5) * cellSize));
    }

    return pts.reversed.toList(); // farthest → closest to head
  }

  // ── Block: direction-aware shake ──────────────────────────────────────────

  List<Offset> _buildBlockedExtension() {
    ArrowDirection currentDir = arrowModel.direction;
    final head = arrowModel.path[0];
    final gridSize = gameState.level.gridSize;
    final pts = <Offset>[];
    var d = currentDir.delta;
    int nr = head[0] + d[0];
    int nc = head[1] + d[1];
    final visited = <String>{};

    while (nr >= 0 && nr < gridSize && nc >= 0 && nc < gridSize) {
      final key = '$nr,$nc';
      if (visited.contains(key)) break;
      visited.add(key);

      // Check if blocked by another arrow
      bool occupied = false;
      for (final other in gameState.arrows) {
        if (other.id == arrowModel.id) continue;
        if (other.state == ArrowState.sliding) continue;
        for (final pt in other.path) {
          if (pt[0] == nr && pt[1] == nc) {
            occupied = true;
            break;
          }
        }
        if (occupied) break;
      }

      if (occupied) {
        break;
      }

      pts.add(Offset((nc + 0.5) * cellSize, (nr + 0.5) * cellSize));

      if (gameState.orphanDots.containsKey(key)) {
        final dotType = gameState.orphanDots[key]!;
        if (dotType == OrphanDotType.up) {
          currentDir = ArrowDirection.up;
        } else if (dotType == OrphanDotType.down) {
          currentDir = ArrowDirection.down;
        } else if (dotType == OrphanDotType.left) {
          currentDir = ArrowDirection.left;
        } else if (dotType == OrphanDotType.right) {
          currentDir = ArrowDirection.right;
        }
      }

      d = currentDir.delta;
      nr += d[0];
      nc += d[1];
    }

    // Always add overshoot in final direction
    final lastPoint = pts.isNotEmpty
        ? pts.last
        : Offset((head[1] + 0.5) * cellSize, (head[0] + 0.5) * cellSize);
    final overshootPoint =
        lastPoint + Offset(d[1] * cellSize * 0.25, d[0] * cellSize * 0.25);
    pts.add(overshootPoint);

    return pts.reversed.toList();
  }

  void _playBlockAnimation() {
    _invalidateCache();

    if (_cachedPathPx == null) {
      _cachedPathPx = arrowModel.path
          .map((pt) =>
              Offset((pt[1] + 0.5) * cellSize, (pt[0] + 0.5) * cellSize))
          .toList();
    }
    final pathPx = _cachedPathPx!;
    final blockedExt = _buildBlockedExtension();
    final track = <Offset>[...blockedExt, ...pathPx];
    final dist = <double>[0.0];
    for (int i = 1; i < track.length; i++) {
      dist.add(dist[i - 1] + (track[i] - track[i - 1]).distance);
    }

    _cachedTrack = track;
    _cachedDist = dist;
    _cachedHeadDist = dist[blockedExt.length];
    _cachedTailDist = dist[blockedExt.length + arrowModel.path.length - 1];

    _maxBlockSlide = _cachedHeadDist!;
    _blockDuration = 0.12 + (blockedExt.length - 1) * 0.06;
    _blockTime = 0.0;
    _isBlockedAnimating = true;
  }

  // ── ColorLock: lateral rattle ─────────────────────────────────────────────

  void _playLockedAnimation() {
    final ox = position.x, oy = position.y;
    add(SequenceEffect([
      MoveEffect.to(Vector2(ox + 4, oy), EffectController(duration: 0.06)),
      MoveEffect.to(Vector2(ox - 4, oy), EffectController(duration: 0.06)),
      MoveEffect.to(Vector2(ox + 3, oy), EffectController(duration: 0.05)),
      MoveEffect.to(Vector2(ox - 3, oy), EffectController(duration: 0.05)),
      MoveEffect.to(Vector2(ox, oy), EffectController(duration: 0.04)),
    ], onComplete: () => _isAnimating = false));
  }

  // ── Twist effects — called externally by GridComponent ─────────────────────
  void triggerTwistEffect(TwistEventType type) {
    _fxType = type;
    _fxTime = 0.0;
    _invalidateCache();
  }

  /// Shards / rings radiating from the badge after a twist event.
  void _drawFx(Canvas canvas, List<Offset> pts, double sw) {
    final type = _fxType;
    if (type == null || pts.isEmpty) return;
    final t = (_fxTime / _kFxDuration).clamp(0.0, 1.0);
    final c = TwistArt.badgeAnchor(pts);
    final alpha = 1.0 - t;
    final Color color;
    switch (type) {
      case TwistEventType.thawed:
        color = TwistArt.iceFill;
        break;
      case TwistEventType.countdownExpired:
        color = TwistArt.countdownUrgent;
        break;
    }
    if (type == TwistEventType.countdownExpired) {
      canvas.drawCircle(
        c,
        cellSize * (0.4 + t * 1.6),
        Paint()
          ..color = color.withValues(alpha: alpha * 0.8)
          ..style = PaintingStyle.stroke
          ..strokeWidth = sw * 0.5,
      );
      return;
    }
    final shard = Paint()
      ..color = color.withValues(alpha: alpha)
      ..style = PaintingStyle.fill;
    for (int i = 0; i < 8; i++) {
      final a = i * pi / 4 + 0.3;
      final dist = cellSize * (0.3 + t * 1.1);
      final p = c + Offset(cos(a), sin(a)) * dist;
      final s = sw * (0.55 - 0.3 * t);
      final path = Path()
        ..moveTo(p.dx, p.dy - s)
        ..lineTo(p.dx + s * 0.6, p.dy)
        ..lineTo(p.dx, p.dy + s)
        ..lineTo(p.dx - s * 0.6, p.dy)
        ..close();
      canvas.drawPath(path, shard);
    }
  }

  /// Pulsing ring at the head of the hinted arrow.
  void _drawHintRing(Canvas canvas, List<Offset> pts, double sw) {
    final pulse = 0.5 + 0.5 * sin(_time * 6);
    canvas.drawCircle(
      pts.first,
      cellSize * (0.55 + 0.2 * pulse),
      Paint()
        ..color = const Color(0xFFFFB300).withValues(alpha: 0.9)
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw * 0.45,
    );
  }

  // ── Shell unlock pulse — called externally by GridComponent ─────────────────
  void triggerUnlockPulse() {
    _isUnlockPulsing = true;
    _unlockPulseTime = 0.0;
  }

  // ── Update ────────────────────────────────────────────────────────────────

  @override
  void update(double dt) {
    super.update(dt);
    _time += dt;
    if (_turnT < 1) _turnT = min(1.0, _turnT + dt / _kTurnDuration);
    if (_fxType != null) {
      _fxTime += dt;
      if (_fxTime >= _kFxDuration) _fxType = null;
    }

    // ── Shell unlock pulse ──────────────────────────────────────────────────
    if (_isUnlockPulsing) {
      _unlockPulseTime += dt;
      if (_unlockPulseTime >= _kUnlockPulseDuration) {
        _isUnlockPulsing = false;
      }
    }

    // ── Long-press accumulator ──────────────────────────────────────────────
    if (_isTouchDown && !_isAnimating && !_isExiting) {
      _longPressAccum += dt;
      if (!_isPreviewMode && _longPressAccum >= _kLongPressThreshold) {
        _isPreviewMode = true;
        _previewPath = _buildPreviewPath();
      }
    }
    if (_isPreviewMode) {
      _previewPhase = (_previewPhase + dt * 1.4) % 1.0; // march speed
    }

    if (_isExiting) {
      _exitProgress += dt / _exitDuration;
      _trailClock += dt;
      final head = _headPx;
      if (head != null && _trailClock > 0.025 && size.toRect().contains(head)) {
        _trailClock = 0;
        _fx?.trail(head, _color(), cellSize);
      }
      if (_exitProgress >= 1.0) {
        removeFromParent();
        gameState.handleArrowExitCompleted(arrowModel.id);
        return;
      }
    }

    if (_isBlockedAnimating) {
      _blockTime += dt;
      final half = _blockDuration / 2;
      if (_blockTime < half) {
        final t = _blockTime / half;
        _slideOffset = Curves.easeOut.transform(t) * _maxBlockSlide;
      } else if (_blockTime < _blockDuration) {
        final t = (_blockTime - half) / half;
        _slideOffset = (1.0 - Curves.easeIn.transform(t)) * _maxBlockSlide;
      } else {
        _slideOffset = 0.0;
        _isBlockedAnimating = false;
        _isAnimating = false;
        _invalidateCache();
      }
    }

    if (_isExiting || _isBlockedAnimating) {
      return; // Skip syncing if animating exit or block
    }

    // Sync model from game state (picks up mechanic/state changes)
    ArrowModel? updated;
    final list = gameState.arrows;
    for (int i = 0; i < list.length; i++) {
      if (list[i].id == arrowModel.id) {
        updated = list[i];
        break;
      }
    }

    if (updated != null) {
      if (updated.state == ArrowState.sliding && !_isExiting && !_isAnimating) {
        _isAnimating = true;
        _startExitAnimation();
      } else if (updated.state == ArrowState.blocked && !_isAnimating) {
        _isAnimating = true;
        _playBlockAnimation();
      }
      if (updated.state != arrowModel.state ||
          updated.direction != arrowModel.direction ||
          !_arePathsEqual(updated.path, arrowModel.path)) {
        _invalidateCache();
      }
      final before = arrowModel;
      arrowModel = updated;
      if (updated.direction != before.direction) {
        _turnFrom = before.direction.rotationRadians;
        _turnT = 0;
        if (_isPreviewMode) _previewPath = _buildPreviewPath();
      }
    }
  }

  // ═══════════════════════════════════════════════════════════════════════════
  //  RENDER
  // ═══════════════════════════════════════════════════════════════════════════

  @override
  void render(Canvas canvas) {
    if (arrowModel.path.isEmpty) return;

    // ── 1. Resolve pathPx ─────────────────────────────────────────────────────
    if (_cachedPathPx == null) {
      _cachedPathPx = arrowModel.path
          .map((pt) =>
              Offset((pt[1] + 0.5) * cellSize, (pt[0] + 0.5) * cellSize))
          .toList();
    }
    final pathPx = _cachedPathPx!;

    final List<Offset> pts;
    final bool isAnimatingNow = _isExiting || _isBlockedAnimating;

    if (isAnimatingNow) {
      // ── 2. Build or retrieve the extended track for exit animation ───
      if (_cachedTrack == null) {
        final delta = arrowModel.direction.delta;
        final headPx = pathPx.first;

        final track = <Offset>[];
        final int extCount;
        if (_deflectedExtension != null) {
          track.addAll(_deflectedExtension!);
          extCount = _deflectedExtension!.length;
        } else {
          extCount = gameState.level.gridSize + 2;
          for (int i = extCount; i >= 1; i--) {
            track.add(headPx +
                Offset(delta[1] * i * cellSize, delta[0] * i * cellSize));
          }
        }
        track.addAll(pathPx);
        _cachedTrack = track;

        // ── 3. Cumulative distances along the track ─────────────────────────────────────
        final dist = <double>[0.0];
        for (int i = 1; i < track.length; i++) {
          dist.add(dist[i - 1] + (track[i] - track[i - 1]).distance);
        }
        _cachedDist = dist;
        _cachedHeadDist = dist[extCount];
        _cachedTailDist = dist[extCount + arrowModel.path.length - 1];
      }

      final track = _cachedTrack!;
      final dist = _cachedDist!;
      final headDist = _cachedHeadDist!;
      final tailDist = _cachedTailDist!;

      // ── 4. Compute animated head/tail positions ─────────────────────────────────────
      final double animHead, animTail;
      if (_isExiting) {
        final traveled = (_exitProgress * tailDist).clamp(0.0, tailDist);
        animHead = (headDist - traveled).clamp(0.0, headDist);
        animTail = (tailDist - traveled).clamp(0.0, tailDist);
      } else {
        final traveled = _slideOffset.clamp(0.0, tailDist);
        animHead = (headDist - traveled).clamp(0.0, headDist);
        animTail = (tailDist - traveled).clamp(0.0, tailDist);
      }

      pts = _slice(track, dist, animHead, animTail);
      if (_isExiting && pts.isNotEmpty) _headPx = pts.first;

      // Draw consumed orphan dots that the arrow head hasn't reached yet
      if (_isExiting) {
        final consumedDots = gameState.getConsumedDotsForArrow(arrowModel.id);
        for (final dot in consumedDots) {
          final dotPx =
              Offset((dot.col + 0.5) * cellSize, (dot.row + 0.5) * cellSize);
          double? dotDist;
          for (int i = 0; i < track.length; i++) {
            if ((track[i] - dotPx).distanceSquared < 0.01) {
              dotDist = dist[i];
              break;
            }
          }
          if (dotDist != null && animHead > dotDist) {
            _drawOrphanDot(canvas, dotPx, dot.type, cellSize);
          }
        }
      }
    } else {
      // Bypass track calculations entirely if stationary
      pts = pathPx;
    }

    if (pts.isEmpty) return;

    // ── 5. Resolve color and stroke width ─────────────────────────────────────────────
    final mainColor = _color();
    final sw = cellSize * 0.2; // Slightly sleek & clean arrow body thickness

    canvas.save();

    final isShell = arrowModel.mechanic == SnakeMechanic.shell;

    // ── 6. Draw body ──────────────────────────────────────────────────────
    final Path bodyPath;
    if (isAnimatingNow) {
      bodyPath = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 1; i < pts.length; i++)
        bodyPath.lineTo(pts[i].dx, pts[i].dy);
    } else {
      if (_cachedBodyPath == null) {
        final path = Path()..moveTo(pts.first.dx, pts.first.dy);
        for (int i = 1; i < pts.length; i++) path.lineTo(pts[i].dx, pts[i].dy);
        _cachedBodyPath = path;
      }
      bodyPath = _cachedBodyPath!;
    }

    // ── 6a. Hint glow (under everything) ──────────────────────────────────
    final isHinted = gameState.hintArrowId == arrowModel.id && !_isExiting;
    if (isHinted) {
      final pulse = 0.5 + 0.5 * sin(_time * 6);
      canvas.drawPath(
        bodyPath,
        Paint()
          ..color = const Color(0xFFFFD54F).withValues(alpha: 0.45 + 0.35 * pulse)
          ..style = PaintingStyle.stroke
          ..strokeWidth = sw * (2.6 + pulse)
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      );
    }

    // ── 6b. Twisted arrows (levels 1001+) ─────────────────────────────────
    final twist = arrowModel.twist;
    final isBlockedNow =
        arrowModel.state == ArrowState.blocked || _isBlockedAnimating;
    if (twist != ArrowTwist.none && !isShell && !isBlockedNow) {
      final caret = isAnimatingNow
          ? _buildCaretPath(pts, sw)
          : arrowModel.isSpinner
              ? TwistArt.caretAt(pts.first, _headAngle, cellSize)
              : (_cachedCaretPath ??= _buildCaretPath(pts, sw));
      final drew = TwistArt.paintArrow(
        canvas,
        twist: twist,
        body: bodyPath,
        caret: caret,
        pts: pts,
        baseColor: mainColor,
        sw: sw,
        cellSize: cellSize,
        background: AppColors.background,
        frozen: gameState.isFrozen(arrowModel.id),
        spinLeft: gameState.spinTimeLeft,
        countdown: gameState.countdownLeft(arrowModel.id),
        countdownMax: arrowModel.twistValue,
        time: _time,
        showBadge: !_isExiting,
      );
      if (drew) {
        _drawFx(canvas, pts, sw);
        if (isHinted) _drawHintRing(canvas, pts, sw);
        if (_isPreviewMode) {
          final preview = _previewPath;
          if (preview != null && preview.length >= 2) {
            _drawPreviewPath(
                canvas, preview, gameState.isArrowBlocked(arrowModel.id));
          }
        }
        canvas.restore();
        return;
      }
    }

    if (isShell) {
      // ── Shell arrow: hollow tube body with parallel outline walls ──────────
      // Outer stroke (outer tube walls)
      final outerPaint = Paint()
        ..color = mainColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw * 1.35
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(bodyPath, outerPaint);

      // Hollow core (theme-dynamic background to create true double-outline shell)
      final hollowCore = Paint()
        ..color = AppColors.background
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw * 0.65
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(bodyPath, hollowCore);

      // Subtle inner neon core glow (theme aware)
      final innerGlow = Paint()
        ..color = mainColor.withValues(alpha: AppColors.isDark ? 0.20 : 0.12)
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw * 0.65
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(bodyPath, innerGlow);
    } else {
      // ── Standard arrow: solid filled body ────────────────────────────────
      final bodyPaint = Paint()
        ..color = mainColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = sw
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      canvas.drawPath(bodyPath, bodyPaint);
    }

    // ── 7. Draw arrowhead at the head end (pts.first) ──────────────────────────────
    _drawHead(canvas, pts, mainColor, sw);

    // Keep the twist badge visible while a twisted arrow flashes red. A thawed
    // ice arrow is a plain arrow again, so it has no badge.
    final thawed =
        twist == ArrowTwist.ice && !gameState.isFrozen(arrowModel.id);
    if (twist != ArrowTwist.none && !thawed && !isShell && !_isExiting) {
      TwistArt.paintBadge(
        canvas,
        TwistArt.badgeAnchor(pts),
        TwistArt.badgeRadius(cellSize),
        twist,
        value: gameState.countdownLeft(arrowModel.id),
        fraction: (gameState.countdownLeft(arrowModel.id) ?? 1) /
            max(1, arrowModel.twistValue),
        time: _time,
      );
    }
    _drawFx(canvas, pts, sw);
    if (isHinted) _drawHintRing(canvas, pts, sw);

    // ── 8. Long-press preview overlay ────────────────────────────────────────────
    if (_isPreviewMode) {
      final preview = _previewPath;
      if (preview != null && preview.length >= 2) {
        final isBlocked = gameState.isArrowBlocked(arrowModel.id);
        _drawPreviewPath(canvas, preview, isBlocked);
      }
    }

    canvas.restore();
  }

  // ── Arrowhead ─────────────────────────────────────────────────────────────

  void _drawHead(Canvas canvas, List<Offset> pts, Color mainColor, double sw) {
    final Path caretPath;
    final bool isAnimatingNow = _isExiting || _isBlockedAnimating;
    final bool isShell = arrowModel.mechanic == SnakeMechanic.shell;
    final bool isLocked = arrowModel.state == ArrowState.locked;

    if (isAnimatingNow) {
      caretPath = _buildCaretPath(pts, sw);
    } else {
      if (_cachedCaretPath == null) {
        _cachedCaretPath = _buildCaretPath(pts, sw);
      }
      caretPath = _cachedCaretPath!;
    }

    if (isShell) {
      // ── Shell arrow: hollow arrowhead with outer stroke and theme-dynamic core ────
      // 1. Theme-dynamic interior cutout fill
      canvas.drawPath(
        caretPath,
        Paint()
          ..color = AppColors.background
          ..style = PaintingStyle.fill,
      );
      // 2. Translucent glow inside head
      canvas.drawPath(
        caretPath,
        Paint()
          ..color = mainColor.withValues(alpha: AppColors.isDark ? 0.20 : 0.12)
          ..style = PaintingStyle.fill,
      );
      // 3. Crisp outer outline
      canvas.drawPath(
        caretPath,
        Paint()
          ..color = mainColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = sw * 0.65
          ..strokeJoin = StrokeJoin.round,
      );

      // ── Lock number box in the CENTER of the arrow when locked ──
      if (isLocked && pts.isNotEmpty) {
        final int grp = arrowModel.shellGroup ?? 0;
        final int cleared = gameState.groupClearedCount(grp);
        final int remaining = (arrowModel.requiredClears - cleared).clamp(1, 99);
        final Offset arrowCenter = pts.length > 2
            ? pts[pts.length ~/ 2]
            : (pts.first + pts.last) / 2;
        _drawLockIcon(canvas, arrowCenter, mainColor, sw, remaining);
      }

      // ── Unlock pulse ring ──────────────────────────────────────────────
      if (_isUnlockPulsing && pts.isNotEmpty) {
        final t = (_unlockPulseTime / _kUnlockPulseDuration).clamp(0.0, 1.0);
        final radius = sw * (1.2 + t * 2.0);
        final alpha = (1.0 - t);
        canvas.drawCircle(
          pts.first,
          radius,
          Paint()
            ..color = mainColor.withValues(alpha: alpha * 0.7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = sw * 0.3,
        );
      }

      // ── Shell group ring indicator at tail ────────────────────────────
      if (pts.isNotEmpty) {
        final tailPx = pts.last;
        canvas.drawCircle(
          tailPx,
          sw * 0.70,
          Paint()
            ..color = mainColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = sw * 0.35,
        );
        canvas.drawCircle(
          tailPx,
          sw * 0.40,
          Paint()
            ..color = AppColors.background
            ..style = PaintingStyle.fill,
        );
      }
    } else {
      // ── Standard / colorLock arrow: filled arrowhead ───────────────────
      canvas.drawPath(
        caretPath,
        Paint()
          ..color = mainColor
          ..style = PaintingStyle.fill,
      );

      // ── Color Lock Partner Ring Indicator at Tail Node ─────────────────
      if (arrowModel.mechanic == SnakeMechanic.colorLock && pts.isNotEmpty) {
        final tailPx = pts.last;
        canvas.drawCircle(
          tailPx,
          sw * 0.70,
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.fill,
        );
        canvas.drawCircle(
          tailPx,
          sw * 0.45,
          Paint()
            ..color = mainColor
            ..style = PaintingStyle.fill,
        );
      }
    }
  }

  /// Draws an aesthetic, theme-dynamic Padlock Icon with a prominent arched handle.
  void _drawLockIcon(
      Canvas canvas, Offset center, Color color, double sw, int remaining) {
    // ── Dimensions ────────────────────────────────────────────────────────────
    final double bodyW = (cellSize * 0.58).clamp(16.0, 32.0);
    final double bodyH = bodyW * 0.78;
    final double bodyY = center.dy + bodyH * 0.22;
    final double bodyTop = bodyY - bodyH / 2;
    final double bodyR = bodyH * 0.26;

    final double shackleW = bodyW * 0.58;
    final double shackleR = shackleW / 2;
    final double shackleArchH = bodyH * 0.65; // Tall, clearly visible handle arch
    final double shacklePeakY = bodyTop - shackleArchH;
    final double shackleStroke = (cellSize * 0.075).clamp(2.4, 4.0);

    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(center.dx, bodyY),
        width: bodyW,
        height: bodyH,
      ),
      Radius.circular(bodyR),
    );

    // ── 1. Shackle Path (Tall Arched Lock Handle) ─────────────────────────────
    final Path shacklePath = Path()
      ..moveTo(center.dx - shackleR, bodyTop + 3.0)
      ..lineTo(center.dx - shackleR, shacklePeakY + shackleR)
      ..arcToPoint(
        Offset(center.dx + shackleR, shacklePeakY + shackleR),
        radius: Radius.circular(shackleR),
        clockwise: true,
      )
      ..lineTo(center.dx + shackleR, bodyTop + 3.0);

    // ── 2. Background Cutouts (prevent hollow shaft lines from showing through) ─
    // Shackle background cutout
    canvas.drawPath(
      shacklePath,
      Paint()
        ..color = AppColors.background
        ..style = PaintingStyle.stroke
        ..strokeWidth = shackleStroke + (cellSize * 0.04).clamp(2.0, 3.5)
        ..strokeCap = StrokeCap.round,
    );
    // Body background cutout
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(center.dx, bodyY),
          width: bodyW + (cellSize * 0.05).clamp(2.0, 3.5),
          height: bodyH + (cellSize * 0.05).clamp(2.0, 3.5),
        ),
        Radius.circular(bodyR + 2.0),
      ),
      Paint()
        ..color = AppColors.background
        ..style = PaintingStyle.fill,
    );

    // ── 3. Subtle ambient shadow (theme aware) ────────────────────────────────
    final shadowColor = AppColors.isDark
        ? Colors.black.withValues(alpha: 0.35)
        : Colors.black.withValues(alpha: 0.12);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(center.dx, bodyY + 1.2),
          width: bodyW,
          height: bodyH,
        ),
        Radius.circular(bodyR),
      ),
      Paint()
        ..color = shadowColor
        ..style = PaintingStyle.fill,
    );

    // ── 4. Draw Shackle Handle Arch (Theme-Dynamic Group Color) ──────────────
    // Base arched handle in dynamic group color
    canvas.drawPath(
      shacklePath,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = shackleStroke
        ..strokeCap = StrokeCap.round,
    );
    // Subtle crisp highlight along the arch for premium polish
    canvas.drawPath(
      shacklePath,
      Paint()
        ..color = Colors.white.withValues(alpha: AppColors.isDark ? 0.40 : 0.30)
        ..style = PaintingStyle.stroke
        ..strokeWidth = shackleStroke * 0.38
        ..strokeCap = StrokeCap.round,
    );

    // ── 5. Draw Lock Body (Theme-Dynamic Group Color Fill + Crisp White Border) ──
    canvas.drawRRect(
      bodyRect,
      Paint()
        ..color = color
        ..style = PaintingStyle.fill,
    );

    canvas.drawRRect(
      bodyRect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.92)
        ..style = PaintingStyle.stroke
        ..strokeWidth = (cellSize * 0.045).clamp(1.4, 2.4),
    );

    // ── 6. Remaining Count Number (Bold Nunito centered in lock body) ──────────
    final String text = '$remaining';
    final double fontSize = (bodyH * 0.64).clamp(10.0, 20.0);

    final textPainter = TextPainter(
      text: TextSpan(
        text: text,
        style: GoogleFonts.nunito(
          color: Colors.white,
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          height: 1.0,
          shadows: [
            Shadow(
              color: Colors.black.withValues(alpha: 0.30),
              blurRadius: 2,
              offset: const Offset(0, 0.8),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();

    final textOffset = Offset(
      center.dx - textPainter.width / 2,
      bodyY - textPainter.height / 2,
    );
    textPainter.paint(canvas, textOffset);
  }

  Path _buildCaretPath(List<Offset> pts, double sw) {
    final prev = pts.length > 1 ? pts[1] : pts.first;
    final dv = pts.first - prev;
    final len = dv.distance;

    final d = arrowModel.direction.delta;
    final dx = len > 0.01 ? dv.dx / len : d[1].toDouble();
    final dy = len > 0.01 ? dv.dy / len : d[0].toDouble();

    // The head tip position
    final tip = pts.first + Offset(dx * cellSize * 0.46, dy * cellSize * 0.46);

    final hd = cellSize * 0.44; // depth
    final hw = cellSize * 0.34; // half-width

    final base = tip - Offset(dx * hd, dy * hd);
    final px = -dy, py = dx; // perpendicular

    return Path()
      ..moveTo(base.dx + px * hw, base.dy + py * hw)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(base.dx - px * hw, base.dy - py * hw)
      ..close();
  }

  // ── Long-press preview path builder & renderer ──────────────────────────────

  /// Computes the pixel-space exit path from the arrow head outward,
  /// following direction-changing orphan dots, until the arrow would
  /// leave the grid. Returns a list of [Offset]s from the first cell
  /// AFTER the head to an off-screen point (so the line appears to
  /// vanish at the edge).
  List<Offset>? _buildPreviewPath() {
    final orphanDots = gameState.orphanDots;
    ArrowDirection currentDir = arrowModel.direction;
    final head = arrowModel.path[0];
    final gridSize = gameState.level.gridSize;
    final pts = <Offset>[];

    // Start directly from the center of the arrow head
    final headPx =
        Offset((head[1] + 0.5) * cellSize, (head[0] + 0.5) * cellSize);
    pts.add(headPx);

    var d = currentDir.delta;
    int nr = head[0] + d[0];
    int nc = head[1] + d[1];
    final visited = <String>{};

    while (nr >= 0 && nr < gridSize && nc >= 0 && nc < gridSize) {
      final key = '$nr,$nc';
      if (visited.contains(key)) break;
      visited.add(key);
      pts.add(Offset((nc + 0.5) * cellSize, (nr + 0.5) * cellSize));

      if (orphanDots.containsKey(key)) {
        final dotType = orphanDots[key]!;
        switch (dotType) {
          case OrphanDotType.up:
            currentDir = ArrowDirection.up;
            break;
          case OrphanDotType.down:
            currentDir = ArrowDirection.down;
            break;
          case OrphanDotType.left:
            currentDir = ArrowDirection.left;
            break;
          case OrphanDotType.right:
            currentDir = ArrowDirection.right;
            break;
          default:
            break;
        }
      }

      d = currentDir.delta;
      nr += d[0];
      nc += d[1];
    }

    // Add 2 off-screen points so the line fades cleanly past the border.
    for (int i = 1; i <= 2; i++) {
      pts.add(Offset(
          (nc + d[1] * i + 0.5) * cellSize, (nr + d[0] * i + 0.5) * cellSize));
    }

    return pts.isEmpty ? null : pts;
  }

  /// Draws the preview line as a solid glowing shadow path.
  void _drawPreviewPath(Canvas canvas, List<Offset> preview, bool isBlocked) {
    if (preview.length < 2) return;

    // Build a continuous path
    final rawPath = Path()..moveTo(preview.first.dx, preview.first.dy);
    for (int i = 1; i < preview.length; i++) {
      rawPath.lineTo(preview[i].dx, preview[i].dy);
    }

    final Color shadowColor = isBlocked
        ? const Color(0xFFFF3B30) // Shade of red for blocked shadow
        : const Color(0xFF34C759); // Shade of green for clear shadow

    final Color coreColor = isBlocked
        ? const Color(0xFFE53935) // Shade of red for blocked core line
        : const Color(0xFF2E7D32); // Shade of green for clear core line

    // --- Soft glowing shadow layer (wide, blurred) ---
    canvas.drawPath(
      rawPath,
      Paint()
        ..color = shadowColor.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = cellSize * 0.45 // Broader shadow (previously 0.32)
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6.0),
    );

    // --- Core guideline layer (narrow, solid) ---
    canvas.drawPath(
      rawPath,
      Paint()
        ..color = coreColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = cellSize * 0.08
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  // ── Color resolution ──────────────────────────────────────────────────────────────

  Color _color() {
    if (arrowModel.state == ArrowState.blocked || _isBlockedAnimating) {
      return const Color(0xFFCC2200); // Vibrant red error color on block
    }
    // Shell arrows use their shellGroup to determine color (offset by 20
    // to avoid clashing with colorLock group colors at the same indices).
    if (arrowModel.mechanic == SnakeMechanic.shell &&
        arrowModel.shellGroup != null) {
      return AppColors.getGroupColor(arrowModel.shellGroup! + 20);
    }
    if (arrowModel.colorGroup != null) {
      return AppColors.getGroupColor(arrowModel.colorGroup!);
    }
    return AppColors.arrowUp;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  //  PATH INTERPOLATION
  // ═══════════════════════════════════════════════════════════════════════════

  /// Extract the visible portion of the track between [from] and [to] distance.
  /// Returns Offsets in "head→tail" order (from = head end, to = tail end).
  List<Offset> _slice(
      List<Offset> track, List<double> dist, double from, double to) {
    if (from >= to) {
      if (from == to && track.isNotEmpty) {
        return [_lerp(track, dist, from)];
      }
      return [];
    }
    final pts = <Offset>[_lerp(track, dist, from)];
    for (int i = 0; i < dist.length; i++) {
      if (dist[i] > from && dist[i] < to) pts.add(track[i]);
    }
    pts.add(_lerp(track, dist, to));
    return pts;
  }

  Offset _lerp(List<Offset> track, List<double> dist, double s) {
    if (s <= dist.first) return track.first;
    if (s >= dist.last) return track.last;
    for (int i = 0; i < dist.length - 1; i++) {
      if (s >= dist[i] && s <= dist[i + 1]) {
        final t = (s - dist[i]) / (dist[i + 1] - dist[i]);
        return Offset.lerp(track[i], track[i + 1], t)!;
      }
    }
    return track.last;
  }

  static void _drawOrphanDot(
      Canvas canvas, Offset center, OrphanDotType type, double cs) {
    if (type == OrphanDotType.neutral)
      return; // Neutral empty dots can be left empty

    const Color baseColor = Color(0xFFFFAA00); // Gold/orange redirect plate

    // Solid dot body (plate) - enlarged to be highly visible
    canvas.drawCircle(
      center,
      cs * 0.36, // Much larger plate (72% of cell size!)
      Paint()
        ..color = baseColor
        ..style = PaintingStyle.fill,
    );

    // Darker outline for contrast
    canvas.drawCircle(
      center,
      cs * 0.36,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = cs * 0.045,
    );

    // Drawing the arrow in the middle of the gold plate
    if (type != OrphanDotType.neutral) {
      final ArrowDirection dir;
      switch (type) {
        case OrphanDotType.up:
          dir = ArrowDirection.up;
          break;
        case OrphanDotType.down:
          dir = ArrowDirection.down;
          break;
        case OrphanDotType.left:
          dir = ArrowDirection.left;
          break;
        case OrphanDotType.right:
          dir = ArrowDirection.right;
          break;
        default:
          return;
      }

      final double angle = dir.rotationRadians; // Right is 0 rad

      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(angle);

      final linePaint = Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = cs * 0.075 // Thick lines
        ..strokeCap = StrokeCap.round;

      // Draw the arrow shaft in the middle
      canvas.drawLine(Offset(-cs * 0.22, 0), Offset(cs * 0.06, 0), linePaint);

      // Draw a large centered arrowhead pointing right
      final arrowheadPath = Path()
        ..moveTo(cs * 0.28, 0) // Tip of the arrow
        ..lineTo(cs * 0.04, -cs * 0.18) // Back corner top
        ..lineTo(cs * 0.10, 0) // Recess center point
        ..lineTo(cs * 0.04, cs * 0.18) // Back corner bottom
        ..close();

      canvas.drawPath(
        arrowheadPath,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.fill,
      );

      canvas.restore();
    } else {
      // Draw a small solid white dot in the center of neutral dots for a clean focal point
      canvas.drawCircle(
        center,
        cs * 0.075,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.85)
          ..style = PaintingStyle.fill,
      );
    }
  }
}
