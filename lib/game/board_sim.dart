import 'dart:math';

import '../data/models/arrow.dart';
import '../data/models/level.dart';

/// Result of tracing an arrow's exit path.
class SimExit {
  final bool blocked;
  final List<int> consumedDots; // flat cell indices of orphan dots crossed
  const SimExit(this.blocked, this.consumedDots);
}

/// Pure, Flutter-free model of the board rules.
///
/// It mirrors [GameState]'s movement rules (colour pairs, shells, deflector
/// dots, and the level-1001+ twists) so it can be used for:
///   * placing twists so every level stays solvable,
///   * finding hint moves from the player's current position,
///   * offline verification tests.
///
/// Countdowns never change which moves are possible, so the solver ignores
/// them. Ice, ghosts and spinners do, so the solver models them. Spinners never
/// cross deflector dots, and a timed one can use any of its sides (the player
/// just waits for it).
class BoardSim {
  final int gridSize;
  final List<ArrowModel> arrows;

  /// Cell → arrow index + 1 (0 = empty).
  final List<int> _occ;

  /// Cell → orphan dot type index + 1 (0 = no dot).
  final List<int> _dots;

  final List<bool> _alive;
  final Map<int, int> _groupCleared;
  final Set<int> _frozen;
  final List<int> _partner;
  final List<List<int>> _neighbours;
  final Map<String, int> _indexOf;

  /// Zobrist-style state hash (for DFS de-duplication).
  int _hash;
  final List<int> _arrowKeys;
  final List<int> _dotKeys;
  final List<int> _frozenKeys;

  int _aliveCount;

  /// Moves applied so far: escape-driven spinners turn once per move.
  int _moves;

  BoardSim._(
    this.gridSize,
    this.arrows,
    this._occ,
    this._dots,
    this._alive,
    this._groupCleared,
    this._frozen,
    this._partner,
    this._neighbours,
    this._indexOf,
    this._hash,
    this._arrowKeys,
    this._dotKeys,
    this._frozenKeys,
    this._aliveCount, [
    this._moves = 0,
  ]);

  /// Builds a simulator for a fresh level.
  factory BoardSim.fromLevel(LevelModel level) {
    return BoardSim.fromState(
      gridSize: level.gridSize,
      arrows: level.arrows,
      orphanDots: {for (final d in level.orphanDots) d.key: d.type},
      groupCleared: const {},
      frozenIds: {
        for (final a in level.arrows)
          if (a.twist == ArrowTwist.ice) a.id
      },
    );
  }

  /// Builds a simulator from an in-progress game.
  factory BoardSim.fromState({
    required int gridSize,
    required List<ArrowModel> arrows,
    required Map<String, OrphanDotType> orphanDots,
    required Map<int, int> groupCleared,
    required Set<String> frozenIds,
  }) {
    final n = arrows.length;
    final cells = gridSize * gridSize;
    final occ = List<int>.filled(cells, 0);
    final indexOf = <String, int>{};
    for (int i = 0; i < n; i++) {
      indexOf[arrows[i].id] = i;
      for (final pt in arrows[i].path) {
        if (_inBounds(pt[0], pt[1], gridSize)) {
          occ[pt[0] * gridSize + pt[1]] = i + 1;
        }
      }
    }

    final dots = List<int>.filled(cells, 0);
    orphanDots.forEach((key, type) {
      final parts = key.split(',');
      final r = int.parse(parts[0]);
      final c = int.parse(parts[1]);
      if (_inBounds(r, c, gridSize)) dots[r * gridSize + c] = type.index + 1;
    });

    // Colour pairs (shells always move alone, matching GameState).
    final byGroup = <int, List<int>>{};
    for (int i = 0; i < n; i++) {
      final a = arrows[i];
      if (a.colorGroup != null && a.mechanic != SnakeMechanic.shell) {
        byGroup.putIfAbsent(a.colorGroup!, () => []).add(i);
      }
    }
    final partner = List<int>.filled(n, -1);
    for (final g in byGroup.values) {
      if (g.length == 2) {
        partner[g[0]] = g[1];
        partner[g[1]] = g[0];
      }
    }

    // Body adjacency (for ice thawing).
    final neighbours = List<List<int>>.generate(n, (_) => <int>[]);
    for (int i = 0; i < n; i++) {
      final set = <int>{};
      for (final pt in arrows[i].path) {
        for (final d in const [
          [1, 0],
          [-1, 0],
          [0, 1],
          [0, -1]
        ]) {
          final r = pt[0] + d[0], c = pt[1] + d[1];
          if (!_inBounds(r, c, gridSize)) continue;
          final o = occ[r * gridSize + c];
          if (o != 0 && o - 1 != i) set.add(o - 1);
        }
      }
      neighbours[i] = set.toList();
    }

    final rng = Random(0x5eed + gridSize * 31 + n);
    int rnd() => (rng.nextInt(1 << 30) << 30) ^ rng.nextInt(1 << 30);
    final arrowKeys = List<int>.generate(n, (_) => rnd());
    final dotKeys = List<int>.generate(cells, (_) => rnd());
    final frozenKeys = List<int>.generate(n, (_) => rnd());

    final frozen = <int>{};
    for (final id in frozenIds) {
      final i = indexOf[id];
      if (i != null) frozen.add(i);
    }

    int hash = 0;
    for (int i = 0; i < n; i++) {
      hash ^= arrowKeys[i];
    }
    for (int c = 0; c < cells; c++) {
      if (dots[c] != 0) hash ^= dotKeys[c];
    }
    for (final i in frozen) {
      hash ^= frozenKeys[i];
    }

    return BoardSim._(
      gridSize,
      arrows,
      occ,
      dots,
      List<bool>.filled(n, true),
      Map<int, int>.from(groupCleared),
      frozen,
      partner,
      neighbours,
      indexOf,
      hash,
      arrowKeys,
      dotKeys,
      frozenKeys,
      n,
    );
  }

  static bool _inBounds(int r, int c, int g) => r >= 0 && r < g && c >= 0 && c < g;

  BoardSim clone() => BoardSim._(
        gridSize,
        arrows,
        List<int>.from(_occ),
        List<int>.from(_dots),
        List<bool>.from(_alive),
        Map<int, int>.from(_groupCleared),
        Set<int>.from(_frozen),
        _partner,
        _neighbours,
        _indexOf,
        _hash,
        _arrowKeys,
        _dotKeys,
        _frozenKeys,
        _aliveCount,
        _moves,
      );

  int get remaining => _aliveCount;
  bool get isSolved => _aliveCount == 0;
  int get stateHash => _hash;
  int? indexOf(String id) => _indexOf[id];
  bool isFrozen(int i) => _frozen.contains(i);

  bool isLocked(int i) {
    final a = arrows[i];
    if (a.mechanic != SnakeMechanic.shell || a.requiredClears <= 0) {
      return false;
    }
    final g = a.shellGroup;
    if (g == null) return false;
    return (_groupCleared[g] ?? 0) < a.requiredClears;
  }

  /// The way arrow [i] points right now.
  ArrowDirection directionOf(int i) {
    final a = arrows[i];
    return a.twist == ArrowTwist.spinner
        ? a.spinTo(_moves)
        : a.direction;
  }

  /// First side of spinner [i] that is clear to leave through, or null.
  ArrowDirection? clearSpinSide(int i) {
    for (final d in arrows[i].spinDirs) {
      if (!traceExit(i, -1, d).blocked) return d;
    }
    return null;
  }

  /// Traces arrow [i]'s exit, ignoring arrow [ignore] (its colour partner).
  SimExit traceExit(int i, [int ignore = -1, ArrowDirection? towards]) {
    final a = arrows[i];
    final ghost = a.twist == ArrowTwist.ghost;
    var dir = towards ?? directionOf(i);
    final head = a.path[0];
    var d = dir.delta;
    int r = head[0] + d[0], c = head[1] + d[1];
    final consumed = <int>[];
    final visited = <int>{};
    while (_inBounds(r, c, gridSize)) {
      final cell = r * gridSize + c;
      if (!visited.add(cell)) return const SimExit(true, []);
      final dot = _dots[cell];
      if (dot != 0) {
        consumed.add(cell);
        final type = OrphanDotType.values[dot - 1];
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
          case OrphanDotType.neutral:
            break;
        }
      } else if (!ghost) {
        final o = _occ[cell];
        if (o != 0 && o - 1 != i && o - 1 != ignore) {
          return const SimExit(true, []);
        }
      }
      d = dir.delta;
      r += d[0];
      c += d[1];
    }
    return SimExit(false, consumed);
  }

  /// Indices that would leave the board if arrow [i] were tapped now,
  /// or null if the tap would fail (locked, frozen or blocked).
  List<int>? moveFor(int i) {
    if (!_alive[i] || isLocked(i) || _frozen.contains(i)) return null;
    final p = _partner[i];
    if (p >= 0 && _alive[p]) {
      if (_frozen.contains(p)) return null;
      if (traceExit(i, p).blocked || traceExit(p, i).blocked) return null;
      return [i, p];
    }
    if (arrows[i].isTimedSpinner) return clearSpinSide(i) == null ? null : [i];
    if (traceExit(i).blocked) return null;
    return [i];
  }

  /// Applies a move returned by [moveFor].
  void apply(List<int> move) {
    final p = move.length == 2 ? move[1] : -1;
    final exits = <SimExit>[
      if (!arrows[move[0]].isSpinner) traceExit(move[0], p),
      if (move.length == 2) traceExit(move[1], move[0]),
    ];
    for (final e in exits) {
      for (final cell in e.consumedDots) {
        if (_dots[cell] != 0) {
          _dots[cell] = 0;
          _hash ^= _dotKeys[cell];
        }
      }
    }
    for (final i in move) {
      _remove(i);
    }
    _moves++;
    for (final i in move) {
      for (final n in _neighbours[i]) {
        if (_frozen.remove(n)) _hash ^= _frozenKeys[n];
      }
    }
  }

  void _remove(int i) {
    if (!_alive[i]) return;
    _alive[i] = false;
    _aliveCount--;
    _hash ^= _arrowKeys[i];
    if (_frozen.remove(i)) _hash ^= _frozenKeys[i];
    for (final pt in arrows[i].path) {
      if (_inBounds(pt[0], pt[1], gridSize)) {
        final cell = pt[0] * gridSize + pt[1];
        if (_occ[cell] == i + 1) _occ[cell] = 0;
      }
    }
    final a = arrows[i];
    if (a.mechanic == SnakeMechanic.shell && a.shellGroup != null) {
      _groupCleared[a.shellGroup!] = (_groupCleared[a.shellGroup!] ?? 0) + 1;
    }
  }

  /// True when escape-driven spinner [i] has a clear side it isn't facing.
  bool canRescue(int i) =>
      _alive[i] &&
      arrows[i].isSpinner &&
      clearSpinSide(i) != null;

  /// All currently legal moves (each pair listed once), ordered by [rank].
  List<List<int>> legalMoves([List<int>? rank]) {
    final moves = <List<int>>[];
    final seen = <int>{};
    for (int i = 0; i < arrows.length; i++) {
      if (!_alive[i] || seen.contains(i)) continue;
      final m = moveFor(i);
      if (m != null) {
        moves.add(m);
        seen.addAll(m);
      }
    }
    // Nothing can move: the game turns a stuck spinner to a clear side.
    if (moves.isEmpty) {
      for (int i = 0; i < arrows.length; i++) {
        if (canRescue(i)) moves.add([i]);
      }
    }
    if (rank != null) {
      int key(List<int> m) => m.map((i) => rank[i]).reduce(min);
      moves.sort((a, b) => key(a).compareTo(key(b)));
    }
    return moves;
  }

  /// Finds a full solution from the current state.
  ///
  /// Moves are tried in [preferredOrder] first (usually the level's stored
  /// solution), which makes the common case a single greedy pass. Falls
  /// back to depth-first search with backtracking, capped by [budget]
  /// expanded states. Returns the list of moves (arrow ids per move), or
  /// null if none was found within the budget.
  List<List<String>>? solve({List<String>? preferredOrder, int budget = 4000}) {
    final rank = List<int>.filled(arrows.length, 1 << 20);
    if (preferredOrder != null) {
      for (int k = 0; k < preferredOrder.length; k++) {
        final i = _indexOf[preferredOrder[k]];
        if (i != null && rank[i] == 1 << 20) rank[i] = k;
      }
    }
    for (int i = 0; i < arrows.length; i++) {
      if (rank[i] == 1 << 20) rank[i] = (1 << 19) + i;
    }

    final seen = <int>{};
    int expanded = 0;
    final out = <List<int>>[];

    bool dfs(BoardSim s) {
      if (s.isSolved) return true;
      if (expanded++ > budget) return false;
      if (!seen.add(s.stateHash)) return false;
      final moves = s.legalMoves(rank);
      if (moves.isEmpty) return false;
      for (int k = 0; k < moves.length; k++) {
        // Cheap path: the last option mutates in place, earlier ones clone.
        final next = k == moves.length - 1 ? s : s.clone();
        next.apply(moves[k]);
        out.add(moves[k]);
        if (dfs(next)) return true;
        out.removeLast();
        if (expanded > budget) return false;
      }
      return false;
    }

    final ok = dfs(clone());
    if (!ok) return null;
    return [
      for (final m in out) [for (final i in m) arrows[i].id]
    ];
  }
}
