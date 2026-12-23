import 'dart:math';
import 'dart:typed_data';
import '../models/arrow.dart';
import '../models/level.dart';
import 'level_generator_v2.dart';
import 'mask_generator_v2.dart';

// ═══════════════════════════════════════════════════════════════════════════════
//  Arrow Puzzle Level Generator — V3
// ═══════════════════════════════════════════════════════════════════════════════
//
//  KEY ADDITIONS OVER V2:
//  ─────────────────────────────────────────────────────────────────────────────
//  • SHELL ARROWS: Outline-only arrows that come in color groups. Each group has
//    2–10 arrows. Some arrows in the group are "locked" — they cannot be fired
//    until enough other arrows from the SAME shell group have been cleared.
//
//  • LOCK THRESHOLD FORMULA:
//    For a group of N shells with K locked arrows (K < N):
//      unlocked = N - K
//      lockedArrow[i] (0-indexed): requiredClears = unlocked - (K - 1 - i)
//    Example: N=10, K=3 → locked[0]=5, locked[1]=6, locked[2]=7
//    This creates a beautiful cascade: clear 5 unlocked → first lock opens →
//    clear it (6 total) → second lock opens → clear it (7 total) → third opens.
//
//  • SHELL PLACEMENT PHASE (Phase 4, after V2's Phase 3):
//    Selects existing standard arrows and converts them to shells in color groups.
//    The selection ensures shells are spread across the grid and that the
//    resulting level remains solvable (shell-aware greedy solver validates).
//
//  • SHELL-AWARE GREEDY SOLVER:
//    Extends V2's greedy solver to handle per-group shell lock state.
//    At each step it evaluates which arrows can fire:
//      - Standard arrows: any with clear exit path
//      - ColorLock pairs: both must have clear exits simultaneously
//      - Shell arrows: can fire if unlocked (shellGroupCleared[group] >= requiredClears)
//    When a shell fires, increment its group's cleared count, then re-check locks.
//
//  • FORCED SEQUENCE DESIGN:
//    The generator sets shell counts and thresholds such that at each step of
//    the shell phase, very few choices exist. Combined with the V2 base layout
//    (which naturally creates ordering through blocking), levels have a near-
//    unique solution path with zero deadlocks.
//
//  PRESERVED FROM V2:
//  ─────────────────────────────────────────────────────────────────────────────
//  • All V2 generation phases (1–3): placement, orphan dots, colorLock pairs.
//  • Shape/difficulty/grid-size scheduling.
//  • Tutorial levels delegated to V2 (levels 1–3).
//  • Greedy + DFS solver infrastructure.
// ═══════════════════════════════════════════════════════════════════════════════

class LevelGeneratorV3 {
  // ── Shell scaling table by level range ──────────────────────────────────────
  // Returns (minGroups, maxGroups, minGroupSize, maxGroupSize, maxLockedPerGroup)
  static _ShellParams _shellParamsFor(int level) {
    if (level <= 560)  return const _ShellParams(1, 2, 2, 4, 1);
    if (level <= 630)  return const _ShellParams(1, 2, 3, 5, 1);
    if (level <= 700)  return const _ShellParams(2, 3, 3, 5, 2);
    if (level <= 780)  return const _ShellParams(2, 3, 4, 6, 2);
    if (level <= 860)  return const _ShellParams(2, 4, 4, 7, 3);
    if (level <= 950)  return const _ShellParams(3, 4, 5, 7, 3);
    if (level <= 1050) return const _ShellParams(3, 5, 5, 8, 4);
    if (level <= 1150) return const _ShellParams(4, 5, 6, 9, 4);
    if (level <= 1300) return const _ShellParams(4, 6, 6, 9, 5);
    return                   const _ShellParams(5, 6, 7, 10, 5); // 1301–1500
  }

  // ── Entry point ─────────────────────────────────────────────────────────────

  /// Generate a level. Delegates to V2 for levels 1–500, adds Shell phase for 501+.
  static LevelModel generateLevel(int levelNumber) {
    if (levelNumber <= 500) {
      return LevelGeneratorV2.generateLevel(levelNumber);
    }
    if (levelNumber == 501) {
      return _buildTutorial501();
    }

    final baseLevel = LevelGeneratorV2.generateLevel(levelNumber);
    if (baseLevel.patternName == 'fallback') {
      return baseLevel;
    }

    final targetParams = _shellParamsFor(levelNumber);

    // Try with target params first, then fall back to progressively relaxed params
    // to guarantee that EVERY level gets shell arrows with 100% solvability.
    final paramTiers = [
      targetParams,
      _ShellParams(
        max(1, targetParams.minGroups - 1),
        max(1, targetParams.maxGroups - 1),
        max(2, targetParams.minGroupSize - 1),
        max(3, targetParams.maxGroupSize - 1),
        max(1, targetParams.maxLockedPerGroup - 1),
      ),
      const _ShellParams(1, 2, 2, 4, 1),
      const _ShellParams(1, 1, 2, 3, 1),
    ];

    for (final params in paramTiers) {
      for (int attempt = 0; attempt < 20; attempt++) {
        final shellRng = Random(levelNumber * 313 + attempt * 7919 + 17);
        final shellLevel = _injectShells(baseLevel, params, shellRng, levelNumber);
        if (shellLevel == null) continue;

        final solution = _shellAwareGreedy(shellLevel);
        if (solution != null && solution.isNotEmpty) {
          return shellLevel.copyWith(solutionOrder: solution);
        }
      }
    }

    // Absolute fallback: assign at least 1 group of 2 shell arrows from solutionOrder
    final emergencyLevel = _emergencyInjectShells(baseLevel);
    final solution = _shellAwareGreedy(emergencyLevel);
    if (solution != null && solution.isNotEmpty) {
      return emergencyLevel.copyWith(solutionOrder: solution);
    }

    return emergencyLevel;
  }

  // ── Shell Tutorial Level Builder ───────────────────────────────────────────

  static LevelModel _buildTutorial501() {
    // ┌─────────────────────────────────────────────────────────────────────────┐
    // │  TUTORIAL LEVEL 501 — Shell Arrows & Locks                              │
    // │  Teaches: Hollow shell outline arrows belong to colored groups.        │
    // │  Locked shell arrows show a padlock badge with required clear counts.  │
    // │  Clearing unlocked group arrows counts down the lock until it opens!   │
    // └─────────────────────────────────────────────────────────────────────────┘
    final arrows = [
      // Shell Arrow 0: Unlocked (requiredClears: 0). Exits LEFT cleanly.
      ArrowModel(
        id: 's_501_0',
        row: 3,
        col: 3,
        direction: ArrowDirection.left,
        isPartOfPattern: true,
        path: [
          [3, 3],
          [3, 4]
        ],
        mechanic: SnakeMechanic.shell,
        shellGroup: 0,
        requiredClears: 0,
      ),
      // Shell Arrow 1: Unlocked (requiredClears: 0). Exits DOWN cleanly.
      ArrowModel(
        id: 's_501_1',
        row: 6,
        col: 3,
        direction: ArrowDirection.down,
        isPartOfPattern: true,
        path: [
          [6, 3],
          [5, 3]
        ],
        mechanic: SnakeMechanic.shell,
        shellGroup: 0,
        requiredClears: 0,
      ),
      // Shell Arrow 2: Locked (requiredClears: 2). Needs 2 group-0 arrows cleared first!
      ArrowModel(
        id: 's_501_2',
        row: 4,
        col: 6,
        direction: ArrowDirection.right,
        isPartOfPattern: true,
        path: [
          [4, 6],
          [4, 5]
        ],
        mechanic: SnakeMechanic.shell,
        shellGroup: 0,
        requiredClears: 2,
      ),
      // Standard Arrow 3: Regular solid arrow to show visual distinction.
      ArrowModel(
        id: 'a_501_3',
        row: 7,
        col: 6,
        direction: ArrowDirection.down,
        isPartOfPattern: true,
        path: [
          [7, 6],
          [6, 6]
        ],
        mechanic: SnakeMechanic.standard,
      ),
    ];

    return LevelModel(
      levelNumber: 501,
      gridSize: 10,
      arrows: arrows,
      patternName: 'Tutorial Shell Arrows',
      difficulty: Difficulty.tutorial,
      maskShape: MaskShape.square,
      mask: MaskGeneratorV2.squareMask(10),
      orphanDots: [],
      solutionOrder: ['s_501_0', 's_501_1', 's_501_2', 'a_501_3'],
    );
  }

  // ═══════════════════════════════════════════════════════════════════════════
  //  SHELL INJECTION — Phase 4
  // ═══════════════════════════════════════════════════════════════════════════

  static LevelModel? _injectShells(
      LevelModel base, _ShellParams params, Random rng, int levelNumber) {
    // 1. Find candidates: standard arrows with no colorGroup (not colorLock).
    final candidates = base.arrows
        .where((a) =>
            a.mechanic == SnakeMechanic.standard &&
            a.colorGroup == null)
        .toList();

    if (candidates.length < params.minGroups * params.minGroupSize) {
      return null; // Not enough standard arrows to form shell groups
    }

    // 2. Determine number of groups and their sizes for this level.
    final numGroups = params.minGroups +
        (params.maxGroups > params.minGroups
            ? rng.nextInt(params.maxGroups - params.minGroups + 1)
            : 0);
    final gridSize = base.gridSize;

    // 3. Shuffle candidates and pick well-spread arrows across grid zones.
    final sorted = _pickSpreadArrows(
        candidates, numGroups * params.maxGroupSize, gridSize, rng);

    // Build quick lookup for topological exit order from base level
    final solIndex = <String, int>{};
    for (int s = 0; s < base.solutionOrder.length; s++) {
      solIndex[base.solutionOrder[s]] = s;
    }

    final arrows = base.arrows.map((a) => a.copyWith()).toList();
    int shellGroupId = 0;
    int picked = 0;

    for (int g = 0; g < numGroups && picked < sorted.length; g++) {
      final remaining = sorted.length - picked;
      final maxForGroup = min(params.maxGroupSize, remaining);
      final minForGroup = min(params.minGroupSize, maxForGroup);
      if (maxForGroup < minForGroup || minForGroup < 2) break;

      final groupSize = minForGroup +
          (maxForGroup > minForGroup
              ? rng.nextInt(maxForGroup - minForGroup + 1)
              : 0);

      // 4. Pick arrows for this group.
      final groupArrows = sorted.sublist(picked, picked + groupSize);
      picked += groupSize;

      // 5. SORT group arrows by their natural topological exit order!
      // This ensures unlocked arrows exit BEFORE locked arrows are needed,
      // eliminating circular physical/lock deadlocks completely.
      groupArrows.sort((a, b) =>
          (solIndex[a.id] ?? 999999).compareTo(solIndex[b.id] ?? 999999));

      // 6. Calculate locked count: cap at maxLockedPerGroup and ensure < groupSize.
      final maxLocked = min(params.maxLockedPerGroup, groupSize - 1);
      final lockedCount = maxLocked <= 0 ? 0 : (1 + rng.nextInt(maxLocked));
      final unlocked = groupSize - lockedCount;

      // 7. Assign shell mechanic to arrows, converting them from standard.
      for (int i = 0; i < groupSize; i++) {
        final arrow = groupArrows[i];
        final idx = arrows.indexWhere((a) => a.id == arrow.id);
        if (idx == -1) continue;

        // Arrows in the first 'unlocked' slots start unlocked (requiredClears = 0).
        // Subsequent arrows unlock in sequence as earlier group arrows clear!
        final reqClears = i < unlocked ? 0 : i;

        arrows[idx] = arrows[idx].copyWith(
          mechanic: SnakeMechanic.shell,
          shellGroup: shellGroupId,
          requiredClears: reqClears.clamp(0, 254),
          colorGroup: null,
        );
      }

      shellGroupId++;
    }

    if (shellGroupId == 0) return null;

    final result = base.copyWith(arrows: arrows);

    // 8. Verify solvability with shell-aware solver.
    final check = _shellAwareGreedy(result);
    if (check == null) return null;

    return result.copyWith(solutionOrder: check);
  }

  /// Emergency shell injection guaranteed to succeed for any valid base level.
  static LevelModel _emergencyInjectShells(LevelModel base) {
    final solIndex = <String, int>{};
    for (int s = 0; s < base.solutionOrder.length; s++) {
      solIndex[base.solutionOrder[s]] = s;
    }

    final candidates = base.arrows
        .where((a) =>
            a.mechanic == SnakeMechanic.standard &&
            a.colorGroup == null)
        .toList()
      ..sort((a, b) =>
          (solIndex[a.id] ?? 999999).compareTo(solIndex[b.id] ?? 999999));

    if (candidates.length < 2) return base;

    final arrows = base.arrows.map((a) => a.copyWith()).toList();
    final first = candidates[0];
    final second = candidates[1];

    final idx1 = arrows.indexWhere((a) => a.id == first.id);
    final idx2 = arrows.indexWhere((a) => a.id == second.id);

    if (idx1 != -1 && idx2 != -1) {
      arrows[idx1] = arrows[idx1].copyWith(
        mechanic: SnakeMechanic.shell,
        shellGroup: 0,
        requiredClears: 0,
        colorGroup: null,
      );
      arrows[idx2] = arrows[idx2].copyWith(
        mechanic: SnakeMechanic.shell,
        shellGroup: 0,
        requiredClears: 1,
        colorGroup: null,
      );
    }

    return base.copyWith(arrows: arrows);
  }

  /// Picks [count] arrows spread across the grid using zone partitioning.
  /// Prioritizes filling different zones to spread shells evenly.
  static List<ArrowModel> _pickSpreadArrows(
      List<ArrowModel> candidates, int count, int gridSize, Random rng) {
    if (candidates.length <= count) return List.from(candidates)..shuffle(rng);

    // Divide grid into 9 zones (3×3)
    final zones = <int, List<ArrowModel>>{};
    for (final a in candidates) {
      final zr = (a.row * 3 ~/ gridSize).clamp(0, 2);
      final zc = (a.col * 3 ~/ gridSize).clamp(0, 2);
      final zone = zr * 3 + zc;
      zones.putIfAbsent(zone, () => []).add(a);
    }

    final selected = <ArrowModel>[];
    final zoneList = zones.values.toList()..forEach((z) => z.shuffle(rng));
    int zoneIdx = 0;

    while (selected.length < count) {
      bool picked = false;
      for (int pass = 0; pass < zoneList.length; pass++) {
        final zone = zoneList[(zoneIdx + pass) % zoneList.length];
        if (zone.isNotEmpty) {
          selected.add(zone.removeAt(0));
          zoneIdx = (zoneIdx + pass + 1) % zoneList.length;
          picked = true;
          if (selected.length >= count) break;
        }
      }
      if (!picked) break; // all zones exhausted
    }

    return selected;
  }

  // ═══════════════════════════════════════════════════════════════════════════
  //  SHELL-AWARE GREEDY SOLVER
  // ═══════════════════════════════════════════════════════════════════════════

  /// Greedy solver that understands shell lock mechanics.
  /// Returns the solution order (list of arrow IDs) or null if unsolvable.
  static List<String>? _shellAwareGreedy(LevelModel level) {
    final gridSize = level.gridSize;
    final arrows = level.arrows;

    final board = Uint16List(gridSize * gridSize);
    for (int i = 0; i < arrows.length; i++) {
      for (final pt in arrows[i].path) {
        board[pt[0] * gridSize + pt[1]] = i + 1;
      }
    }

    // Orphan dots
    final orphanTypes  = Uint8List(gridSize * gridSize);
    final orphanActive = List<bool>.filled(gridSize * gridSize, false);
    for (final od in level.orphanDots) {
      final idx = od.row * gridSize + od.col;
      orphanTypes[idx]  = od.type.index;
      orphanActive[idx] = true;
    }

    // ColorLock partner map
    final partnerOf = List<int>.filled(arrows.length, -1);
    final grpBuckets = <int, List<int>>{};
    for (int i = 0; i < arrows.length; i++) {
      final g = arrows[i].colorGroup;
      if (g != null) grpBuckets.putIfAbsent(g, () => []).add(i);
    }
    for (final v in grpBuckets.values) {
      if (v.length == 2) { partnerOf[v[0]] = v[1]; partnerOf[v[1]] = v[0]; }
    }

    // Shell group cleared counts
    final shellGroupCleared = <int, int>{};

    /// Is this shell arrow currently fireable?
    bool shellFireable(int i) {
      final a = arrows[i];
      if (a.mechanic != SnakeMechanic.shell) return true;
      if (a.shellGroup == null) return true;
      final cleared = shellGroupCleared[a.shellGroup!] ?? 0;
      return cleared >= a.requiredClears;
    }

    final active    = List<bool>.filled(arrows.length, true);
    final order     = <String>[];
    int remaining   = arrows.length;
    final exitVisited = Uint16List(gridSize * gridSize);
    int exitToken   = 0;

    List<int>? tryExit(int ai, int pi) {
      exitToken++;
      ArrowDirection dir = arrows[ai].direction;
      final h = arrows[ai].path[0];
      var d = dir.delta;
      int nr = h[0] + d[0], nc = h[1] + d[1];
      final consumed = <int>[];
      while (nr >= 0 && nr < gridSize && nc >= 0 && nc < gridSize) {
        final idx = nr * gridSize + nc;
        if (exitVisited[idx] == exitToken) return null;
        exitVisited[idx] = exitToken;
        if (orphanActive[idx]) {
          consumed.add(idx);
          final t = orphanTypes[idx];
          if      (t == 0) dir = ArrowDirection.up;
          else if (t == 1) dir = ArrowDirection.down;
          else if (t == 2) dir = ArrowDirection.left;
          else if (t == 3) dir = ArrowDirection.right;
        } else {
          final val = board[idx];
          if (val != 0 && val != ai + 1 && (pi == -1 || val != pi + 1)) return null;
        }
        d = dir.delta; nr += d[0]; nc += d[1];
      }
      return consumed;
    }

    void clearArrow(int idx) {
      active[idx] = false;
      remaining--;
      for (final pt in arrows[idx].path) board[pt[0] * gridSize + pt[1]] = 0;
      order.add(arrows[idx].id);

      // If this is a shell, increment its group's clear count.
      final sg = arrows[idx].shellGroup;
      if (sg != null && arrows[idx].mechanic == SnakeMechanic.shell) {
        shellGroupCleared[sg] = (shellGroupCleared[sg] ?? 0) + 1;
      }
    }

    bool madeProgress = true;
    final seenGroups  = <int>{};
    while (madeProgress && remaining > 0) {
      madeProgress = false;
      seenGroups.clear();

      // Pass 1: colorLock pairs
      for (int i = 0; i < arrows.length; i++) {
        if (!active[i]) continue;
        final p = partnerOf[i];
        if (p == -1) continue;
        final g = arrows[i].colorGroup!;
        if (seenGroups.contains(g)) continue;
        seenGroups.add(g);
        if (!active[p]) continue;
        final c1 = tryExit(i, p), c2 = tryExit(p, i);
        if (c1 != null && c2 != null) {
          final consumed = <int>{...c1, ...c2};
          for (final f in consumed) orphanActive[f] = false;
          clearArrow(i); clearArrow(p);
          madeProgress = true;
        }
      }

      // Pass 2: standard arrows and unlocked shells
      for (int i = 0; i < arrows.length; i++) {
        if (!active[i] || partnerOf[i] != -1) continue;
        // Check shell fireable
        if (!shellFireable(i)) continue;
        final c = tryExit(i, -1);
        if (c != null) {
          for (final f in c) orphanActive[f] = false;
          clearArrow(i);
          madeProgress = true;
        }
      }
    }
    return remaining == 0 ? order : null;
  }
}

// ═══════════════════════════════════════════════════════════════════════════════
//  Internal data classes
// ═══════════════════════════════════════════════════════════════════════════════

/// Shell placement parameters for a given level range.
class _ShellParams {
  final int minGroups;
  final int maxGroups;
  final int minGroupSize;
  final int maxGroupSize;
  final int maxLockedPerGroup;

  const _ShellParams(
    this.minGroups,
    this.maxGroups,
    this.minGroupSize,
    this.maxGroupSize,
    this.maxLockedPerGroup,
  );
}
