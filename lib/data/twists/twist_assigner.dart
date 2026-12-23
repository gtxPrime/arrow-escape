import 'dart:math';

import '../../core/constants.dart';
import '../../game/board_sim.dart';
import '../models/arrow.dart';
import '../models/level.dart';

/// Adds the level-1001+ twists to a level.
///
/// Every level holds each twist introduced so far; boss levels hold at least
/// two of each and god levels three. Intro levels only use the new twist.
/// Later levels get more twisted arrows, tighter countdowns, spinners with
/// more sides and faster clockwork.
///
/// Placement is deterministic per level number and always keeps the level
/// solvable: we first find a full solution, then only give an arrow a twist
/// that the solution can still satisfy, and finally replay the solution with
/// the twists applied.
class TwistAssigner {
  TwistAssigner._();

  /// Levels below this are never modified (1–1000 stay exactly as shipped).
  static const int firstTwistLevel = 1001;

  /// 0 at the first twist level, 1 at level 2000: how far the ramp has gone.
  static double rampFor(int levelNumber) =>
      ((levelNumber - firstTwistLevel) / 999.0).clamp(0.0, 1.0);

  /// Seconds between turns of clockwork arrows: faster on later levels.
  static int spinSecondsFor(int levelNumber) => levelNumber < 1500
      ? 4
      : levelNumber < 1800
          ? 3
          : 2;

  /// Twists that can appear on [levelNumber].
  static List<ArrowTwist> twistsFor(int levelNumber) => [
        for (final t in ArrowTwist.values)
          if (t != ArrowTwist.none && levelNumber >= t.introLevel) t
      ];

  /// The twist introduced on exactly this level, if any.
  static ArrowTwist? introducedOn(int levelNumber) {
    for (final t in ArrowTwist.values) {
      if (t != ArrowTwist.none && t.introLevel == levelNumber) return t;
    }
    return null;
  }

  /// How many of each available twist a level is guaranteed.
  static int minPerTwist(int levelNumber) {
    switch (AppConstants.levelTypeFor(levelNumber)) {
      case LevelType.god:
        return 3;
      case LevelType.boss:
        return 2;
      case LevelType.normal:
      case LevelType.tutorial:
        return 1;
    }
  }

  static LevelModel apply(LevelModel level) {
    final n = level.levelNumber;
    if (n < firstTwistLevel) return level;
    if (level.arrows.any((a) => a.twist != ArrowTwist.none)) return level;

    final intro = introducedOn(n);
    final quota = <ArrowTwist, int>{
      if (intro != null)
        intro: minPerTwist(n) + 2
      else
        for (final t in twistsFor(n)) t: minPerTwist(n)
    };

    // Most levels work first time. Boards built almost entirely from pairs
    // and shells have too few plain arrows, so turn one group at a time into
    // plain arrows until everything fits.
    LevelModel? board = level;
    LevelModel? best;
    while (board != null) {
      final placed = _place(board, quota, intro);
      if (placed != null) {
        if (placed.complete) return placed.level;
        best = placed.level;
      }
      board = _freeOneGroup(board);
    }
    return best ?? level;
  }

  static bool _isPlain(ArrowModel a) =>
      a.mechanic == SnakeMechanic.standard && a.colorGroup == null;

  /// Turns the first shell group or colour pair that can be dropped without
  /// making the board unsolvable into plain arrows. Null when none is left.
  static LevelModel? _freeOneGroup(LevelModel level) {
    final keys = <(bool, int)>{
      for (final a in level.arrows)
        if (a.mechanic == SnakeMechanic.shell && a.shellGroup != null)
          (true, a.shellGroup!)
        else if (a.colorGroup != null)
          (false, a.colorGroup!)
    };
    for (final (shell, group) in keys) {
      final freed = level.copyWith(arrows: [
        for (final a in level.arrows)
          if (shell
              ? a.mechanic == SnakeMechanic.shell && a.shellGroup == group
              : a.mechanic != SnakeMechanic.shell && a.colorGroup == group)
            ArrowModel(
              id: a.id,
              row: a.row,
              col: a.col,
              direction: a.direction,
              isPartOfPattern: a.isPartOfPattern,
              path: a.path,
            )
          else
            a
      ]);
      if (_solve(freed) != null) return freed;
    }
    return null;
  }

  static List<List<String>>? _solve(LevelModel level) =>
      BoardSim.fromLevel(level)
          .solve(preferredOrder: level.solutionOrder, budget: 3000);

  /// Sides spinner candidate [a] could leave through: never back along its
  /// own body, and never across a deflector dot (so its choice of side can't
  /// change any other arrow's route). Empty unless its own side qualifies.
  static List<ArrowDirection> _spinSides(LevelModel level, ArrowModel a) {
    final dots = {for (final d in level.orphanDots) d.key};
    final own = {for (final p in a.path) '${p[0]},${p[1]}'};
    bool open(ArrowDirection dir) {
      final d = dir.delta;
      int r = a.path[0][0] + d[0], c = a.path[0][1] + d[1];
      while (r >= 0 && c >= 0 && r < level.gridSize && c < level.gridSize) {
        final key = '$r,$c';
        if (dots.contains(key) || own.contains(key)) return false;
        r += d[0];
        c += d[1];
      }
      return true;
    }

    const clockwise = [
      ArrowDirection.up,
      ArrowDirection.right,
      ArrowDirection.down,
      ArrowDirection.left,
    ];
    if (!open(a.direction)) return const [];
    return [for (final d in clockwise) if (open(d)) d];
  }

  static ({LevelModel level, bool complete})? _place(
      LevelModel level, Map<ArrowTwist, int> quota, ArrowTwist? intro) {
    final n = level.levelNumber;
    final solution = _solve(level);
    if (solution == null) return null;
    final sim = BoardSim.fromLevel(level);
    final ramp = rampFor(n);

    final step = <String, int>{
      for (int k = 0; k < solution.length; k++)
        for (final id in solution[k]) id: k
    };
    final rng = Random(n * 7919 + 17);
    final free = [
      for (int i = 0; i < level.arrows.length; i++)
        if (_isPlain(level.arrows[i])) i
    ]..shuffle(rng);

    // Body adjacency for the ice rule.
    final occ = <int, int>{
      for (int i = 0; i < level.arrows.length; i++)
        for (final pt in level.arrows[i].path)
          pt[0] * level.gridSize + pt[1]: i
    };
    bool thaws(int i) {
      final s = step[level.arrows[i].id]!;
      for (final pt in level.arrows[i].path) {
        for (final (dr, dc) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
          final c = pt[1] + dc;
          if (c < 0 || c >= level.gridSize) continue;
          final o = occ[(pt[0] + dr) * level.gridSize + c];
          if (o != null && o != i && step[level.arrows[o].id]! < s) return true;
        }
      }
      return false;
    }

    final twisted = <int, ArrowModel>{};

    bool place(ArrowTwist twist) {
      int? pick;
      switch (twist) {
        case ArrowTwist.none:
          return false;
        case ArrowTwist.ice:
          pick = free.where(thaws).firstOrNull;
          break;
        case ArrowTwist.spinner:
        case ArrowTwist.clockwork:
          // Best: long enough to read, and with a blocked side so timing
          // matters. Then anything that can turn at all.
          final able = free
              .where((i) => _spinSides(level, level.arrows[i]).length >= 2);
          pick = able
                  .where((i) =>
                      level.arrows[i].path.length >= 3 &&
                      _spinSides(level, level.arrows[i])
                          .any((d) => sim.traceExit(i, -1, d).blocked))
                  .firstOrNull ??
              able.where((i) => level.arrows[i].path.length >= 3).firstOrNull ??
              able.firstOrNull;
          break;
        case ArrowTwist.countdown:
          // Small numbers feel urgent; otherwise take the earliest leaver.
          pick = free
                  .where((i) => step[level.arrows[i].id]!.clamp(3, 24) ==
                      step[level.arrows[i].id]!)
                  .firstOrNull ??
              (free.isEmpty
                  ? null
                  : free.reduce((a, b) => step[level.arrows[a].id]! <=
                          step[level.arrows[b].id]!
                      ? a
                      : b));
          break;
        case ArrowTwist.ghost:
          // Most interesting when it starts boxed in.
          pick = free.where((i) => sim.traceExit(i).blocked).firstOrNull ??
              free.firstOrNull;
          break;
      }
      if (pick == null) return false;
      free.remove(pick);

      final a = level.arrows[pick];
      final s = step[a.id]!;
      if (twist == ArrowTwist.spinner || twist == ArrowTwist.clockwork) {
        final sides = _spinSides(level, a);
        while (sides.length > 2 && rng.nextDouble() > 0.25 + 0.75 * ramp) {
          sides.remove((sides.toList()..remove(a.direction))[
              rng.nextInt(sides.length - 1)]);
        }
        final timed = twist == ArrowTwist.clockwork;
        // An escape-driven one must face its solution side on its turn.
        final start = timed
            ? rng.nextInt(sides.length)
            : (sides.indexOf(a.direction) - s) % sides.length;
        twisted[pick] = a.copyWith(
          twist: twist,
          twistValue: timed ? spinSecondsFor(n) : 0,
          spinDirs: sides,
          direction: sides[start],
        );
      } else {
        twisted[pick] = a.copyWith(
          twist: twist,
          twistValue:
              twist == ArrowTwist.countdown
                  ? s + 2 + (5 * (1 - ramp)).round() + rng.nextInt(3)
                  : 0,
        );
      }
      return true;
    }

    // Guaranteed twists first, hardest to place first.
    bool complete = true;
    for (final t in const [
      ArrowTwist.ice,
      ArrowTwist.spinner,
      ArrowTwist.clockwork,
      ArrowTwist.ghost,
      ArrowTwist.countdown,
    ]) {
      for (int k = 0; k < (quota[t] ?? 0); k++) {
        if (!place(t)) complete = false;
      }
    }

    // Then extras, growing with level number and denser on boss/god levels.
    if (intro == null) {
      final per = minPerTwist(n);
      final target = (level.arrows.length * (0.03 + 0.05 * per + 0.12 * ramp))
          .round()
          .clamp(3, 3 + 5 * per + (9 * ramp).round());
      final pool = [
        for (final k in quota.keys)
          for (int j = 0; j < (n - k.introLevel < 40 ? 3 : 2); j++) k
      ];
      for (int tries = 0; tries < 60 && twisted.length < target; tries++) {
        place(pool[rng.nextInt(pool.length)]);
      }
    }
    if (twisted.isEmpty) return null;

    final result = level.copyWith(arrows: [
      for (int i = 0; i < level.arrows.length; i++)
        twisted[i] ?? level.arrows[i]
    ]);
    return verify(result, solution) ? (level: result, complete: complete) : null;
  }

  /// Replays [solution] on [level] with all twist rules. Returns true if
  /// every move is legal and no countdown ever runs out.
  static bool verify(LevelModel level, List<List<String>> solution) {
    final sim = BoardSim.fromLevel(level);
    final counters = <String, int>{
      for (final a in level.arrows)
        if (a.twist == ArrowTwist.countdown) a.id: a.twistValue
    };
    for (final move in solution) {
      final first = sim.indexOf(move.first);
      if (first == null) return false;
      final legal = sim.moveFor(first);
      if (legal == null) return false;
      final ids = {for (final i in legal) level.arrows[i].id};
      if (ids.length != move.length || !ids.containsAll(move)) return false;
      sim.apply(legal);
      for (final id in move) {
        counters.remove(id);
      }
      for (final id in counters.keys.toList()) {
        final v = counters[id]! - 1;
        if (v <= 0) return false;
        counters[id] = v;
      }
    }
    return sim.isSolved;
  }
}
