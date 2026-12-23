import 'package:flutter/foundation.dart';
import '../data/models/arrow.dart';
import '../data/models/level.dart';
import '../core/constants.dart';
import '../core/audio_manager.dart';
import 'board_sim.dart';

/// Twist-related events the UI can react to (effects, haptics, toasts).
enum TwistEventType { thawed, countdownExpired }

class TwistEvent {
  final TwistEventType type;
  final String arrowId;
  const TwistEvent(this.type, this.arrowId);
}

/// Manages the current game state: lives, moves, arrows remaining.
class GameState extends ChangeNotifier {
  // ── Level ─────────────────────────────────────────────────────────────────────
  late LevelModel _currentLevel;
  late List<ArrowModel> _arrows;
  int _lives = AppConstants.maxLives;
  int _movesUsed = 0;
  int _livesLost = 0;
  bool _isComplete = false;
  bool _isGameOver = false;
  bool _isDeadlocked = false;

  /// Board cleared while the game was over (e.g. last arrow finished sliding
  /// after the timer hit zero). Completes as soon as the player continues.
  bool _pendingComplete = false;

  // Per-shell-group cleared count (unlocks shell arrows within the same group).
  final Map<int, int> _groupClearedCounts = {};

  // Live orphan dot map (dots are removed when consumed by an exiting arrow)
  late Map<String, OrphanDotType> _orphanDots;

  // Track consumed orphan dots per arrow ID during exit animation
  final Map<String, List<OrphanDot>> _consumedDotsByArrow = {};

  // Track which shell arrows were just unlocked (for animation trigger)
  final Set<String> _newlyUnlockedShells = {};

  // ── Twist runtime state (levels 1001+) ───────────────────────────────────────
  final Set<String> _frozen = {};

  /// Seconds since the timed spinners last turned (they all share one beat).
  double _spinClock = 0;
  late final int _spinPeriod;
  static const double _spinGrace = 0.25;

  /// Set by the screen while a dialog or ad is up, so spinners wait too.
  bool clockPaused = false;
  final Map<String, int> _countdown = {};
  late final Map<String, Set<String>> _neighbours;

  // ── Undo ──────────────────────────────────────────────────────────────────────
  final List<_Snapshot> _undoStack = [];
  static const int _maxUndo = 30;

  // ── Hint ──────────────────────────────────────────────────────────────────────
  String? _hintArrowId;
  int _hintToken = 0;

  // ── Callbacks ─────────────────────────────────────────────────────────────────
  final void Function() onLevelComplete;
  final void Function() onGameOver;
  final void Function() onLifeLost;
  final void Function() onDeadlock;
  final void Function(Set<String> unlockedIds)? onShellsUnlocked;
  final void Function(int arrowsInMove)? onArrowExited;
  final void Function(TwistEvent event)? onTwistEvent;

  /// When true, mistakes never cost a heart (Zen mode).
  final bool noLives;

  GameState({
    required LevelModel level,
    required this.onLevelComplete,
    required this.onGameOver,
    required this.onLifeLost,
    required this.onDeadlock,
    this.onShellsUnlocked,
    this.onArrowExited,
    this.onTwistEvent,
    this.noLives = false,
  }) {
    _currentLevel = level;
    _spinPeriod = level.arrows
        .firstWhere((a) => a.isTimedSpinner, orElse: () => level.arrows.first)
        .twistValue
        .clamp(1, 60);
    _neighbours = _computeNeighbours(level);
    _loadInitial();
  }

  void _loadInitial() {
    _arrows = _currentLevel.arrows.map((a) {
      if (a.mechanic == SnakeMechanic.shell && a.requiredClears > 0) {
        return a.copyWith(state: ArrowState.locked);
      }
      return a.copyWith(state: ArrowState.idle);
    }).toList();
    _orphanDots = {for (final od in _currentLevel.orphanDots) od.key: od.type};
    _frozen
      ..clear()
      ..addAll(_arrows.where((a) => a.twist == ArrowTwist.ice).map((a) => a.id));
    _spinClock = 0;
    _countdown
      ..clear()
      ..addEntries(_arrows
          .where((a) => a.twist == ArrowTwist.countdown)
          .map((a) => MapEntry(a.id, a.twistValue)));
  }

  static Map<String, Set<String>> _computeNeighbours(LevelModel level) {
    final owner = <String, String>{};
    for (final a in level.arrows) {
      for (final pt in a.path) {
        owner['${pt[0]},${pt[1]}'] = a.id;
      }
    }
    final out = <String, Set<String>>{};
    for (final a in level.arrows) {
      final set = <String>{};
      for (final pt in a.path) {
        for (final d in const [
          [1, 0],
          [-1, 0],
          [0, 1],
          [0, -1]
        ]) {
          final o = owner['${pt[0] + d[0]},${pt[1] + d[1]}'];
          if (o != null && o != a.id) set.add(o);
        }
      }
      out[a.id] = set;
    }
    return out;
  }

  // ── Getters ───────────────────────────────────────────────────────────────────
  List<ArrowModel> get arrows => _arrows;
  int get lives => _lives;
  int get movesUsed => _movesUsed;
  int get livesLost => _livesLost;
  bool get isComplete => _isComplete;
  bool get isGameOver => _isGameOver;
  bool get isDeadlocked => _isDeadlocked;
  int groupClearedCount(int shellGroup) => _groupClearedCounts[shellGroup] ?? 0;
  int get arrowsRemaining => _arrows.length;
  LevelModel get level => _currentLevel;
  Map<String, OrphanDotType> get orphanDots => _orphanDots;
  Set<String> get newlyUnlockedShells => Set.unmodifiable(_newlyUnlockedShells);

  bool isFrozen(String id) => _frozen.contains(id);
  int? countdownLeft(String id) => _countdown[id];

  /// Twists present among the arrows still on the board.
  Set<ArrowTwist> get activeTwists => {
        for (final a in _arrows)
          if (a.twist != ArrowTwist.none &&
              (a.twist != ArrowTwist.ice || _frozen.contains(a.id)))
            a.twist
      };

  String? get hintArrowId => _hintArrowId;
  int get hintToken => _hintToken;

  bool get canUndo =>
      _undoStack.isNotEmpty &&
      !_isComplete &&
      !_arrows.any((a) => a.state == ArrowState.sliding);

  bool get _anySliding => _arrows.any((a) => a.state == ArrowState.sliding);

  /// Called by the ArrowComponent when its exit animation completes.
  void handleArrowExitCompleted(String arrowId) {
    final idx = _arrows.indexWhere((a) => a.id == arrowId);
    if (idx == -1) return; // Stale callback (e.g. after undo/reset).
    final exited = _arrows.removeAt(idx);
    _consumedDotsByArrow.remove(arrowId);

    if (exited.mechanic == SnakeMechanic.shell && exited.shellGroup != null) {
      final grp = exited.shellGroup!;
      _groupClearedCounts[grp] = (_groupClearedCounts[grp] ?? 0) + 1;
    }

    _newlyUnlockedShells.clear();
    _checkShellUnlocks();

    if (_arrows.isEmpty) {
      if (_isGameOver) {
        _pendingComplete = true;
      } else {
        _complete();
      }
    } else {
      if (_newlyUnlockedShells.isNotEmpty) {
        onShellsUnlocked?.call(Set.from(_newlyUnlockedShells));
      }
      if (!_isGameOver && !_anySliding) _rescueSpinner();
      if (!_isGameOver && checkDeadlock()) {
        _isDeadlocked = true;
        onDeadlock();
      }
    }
    notifyListeners();
  }

  void _complete() {
    if (_isComplete) return;
    _isComplete = true;
    _undoStack.clear();
    AudioManager.instance.playLevelComplete();
    onLevelComplete();
  }

  void _checkShellUnlocks() {
    for (int i = 0; i < _arrows.length; i++) {
      final a = _arrows[i];
      if (a.mechanic == SnakeMechanic.shell &&
          a.state == ArrowState.locked &&
          a.shellGroup != null) {
        final groupCleared = _groupClearedCounts[a.shellGroup!] ?? 0;
        if (a.requiredClears <= groupCleared) {
          _arrows[i] = a.copyWith(state: ArrowState.idle);
          _newlyUnlockedShells.add(a.id);
        }
      }
    }
  }

  /// Builds a rules simulator for the current board (sliding arrows are
  /// already leaving, so they are left out).
  BoardSim _simFromState() => BoardSim.fromState(
        gridSize: _currentLevel.gridSize,
        arrows: _arrows.where((a) => a.state != ArrowState.sliding).toList(),
        orphanDots: _orphanDots,
        groupCleared: _groupClearedCounts,
        frozenIds: _frozen,
      );

  /// Returns true if no arrow (or pair) can currently leave the board.
  bool checkDeadlock() {
    if (_arrows.isEmpty) return false;
    if (_anySliding) return false;
    return _simFromState().legalMoves().isEmpty;
  }

  /// Returns true if tapping this arrow now would fail.
  bool isArrowBlocked(String arrowId) {
    final index = _arrows.indexWhere((a) => a.id == arrowId);
    if (index == -1) return true;
    final arrow = _arrows[index];
    if (arrow.state == ArrowState.locked) return true;
    if (_frozen.contains(arrow.id)) return true;
    final partner = _partnerOf(arrow);
    if (partner != null) {
      return _computeExitInfo(arrow, partner.id).blocked ||
          _computeExitInfo(partner, arrow.id).blocked;
    }
    return _computeExitInfo(arrow).blocked;
  }

  /// Colour-pair partner still on the board, or null. Shells always move
  /// alone; a colour arrow whose partner is gone moves alone too.
  ArrowModel? _partnerOf(ArrowModel arrow) {
    if (arrow.mechanic == SnakeMechanic.shell) return null;
    final grp = arrow.colorGroup;
    if (grp == null) return null;
    final group = _arrows
        .where((a) => a.colorGroup == grp && a.mechanic != SnakeMechanic.shell)
        .toList();
    if (group.length != 2) return null;
    return group.firstWhere((a) => a.id != arrow.id);
  }

  List<OrphanDot> getConsumedDotsForArrow(String arrowId) {
    return _consumedDotsByArrow[arrowId] ?? [];
  }

  void _recordConsumedDots(String arrowId, List<String> consumedKeys) {
    final dots = <OrphanDot>[];
    for (final key in consumedKeys) {
      final type = _orphanDots[key];
      final parts = key.split(',');
      dots.add(OrphanDot(
        row: int.parse(parts[0]),
        col: int.parse(parts[1]),
        type: type ?? OrphanDotType.neutral,
      ));
    }
    _consumedDotsByArrow[arrowId] = dots;
  }

  // ── Tap Handler ───────────────────────────────────────────────────────────────

  TapResult tapArrow(String arrowId) {
    if (_isComplete || _isGameOver) return TapResult.ignored;

    final index = _arrows.indexWhere((a) => a.id == arrowId);
    if (index == -1) return TapResult.ignored;
    final arrow = _arrows[index];

    if (arrow.state == ArrowState.locked) return TapResult.locked;
    if (arrow.state != ArrowState.idle) return TapResult.ignored;

    // Frozen arrows don't move and don't cost a heart.
    if (_frozen.contains(arrow.id)) return TapResult.frozen;

    final partner = _partnerOf(arrow);
    if (partner != null && partner.state != ArrowState.idle) {
      return TapResult.ignored;
    }

    _movesUsed++;

    if (partner != null) {
      final e1 = _computeExitInfo(arrow, partner.id);
      final e2 = _computeExitInfo(partner, arrow.id);
      if (e1.blocked || e2.blocked) {
        return _handleBlocked([arrow, partner]);
      }
      _pushUndo();
      _recordConsumedDots(arrow.id, e1.consumed);
      _recordConsumedDots(partner.id, e2.consumed);
      for (final k in {...e1.consumed, ...e2.consumed}) {
        _orphanDots.remove(k);
      }
      _startExit([arrow, partner]);
      return TapResult.exited;
    }

    var exitInfo = _computeExitInfo(arrow);
    // A tap just after a timed turn still counts for the side it was facing.
    if (exitInfo.blocked && arrow.isTimedSpinner && _spinClock < _spinGrace) {
      final before = arrow.copyWith(direction: arrow.spinTo(-1));
      final info = _computeExitInfo(before);
      if (!info.blocked) {
        _arrows[index] = before;
        exitInfo = info;
      }
    }
    if (exitInfo.blocked) return _handleBlocked([arrow]);

    _pushUndo();
    _recordConsumedDots(arrowId, exitInfo.consumed);
    for (final k in exitInfo.consumed) {
      _orphanDots.remove(k);
    }
    _startExit([_arrows[index]]);
    return TapResult.exited;
  }

  /// Advances the timed spinners. Called every frame by the board.
  void tick(double dt) {
    if (clockPaused || _isComplete || _isGameOver) return;
    _spinClock += dt;
    if (_spinClock < _spinPeriod) return;
    _spinClock = 0;
    _turnSpinners(timed: true);
  }

  /// 0–1: how long until the timed spinners turn again.
  double get spinTimeLeft =>
      (1 - _spinClock / _spinPeriod).clamp(0.0, 1.0);

  void _turnSpinners({required bool timed}) {
    for (int i = 0; i < _arrows.length; i++) {
      final a = _arrows[i];
      if (!a.isSpinner ||
          a.isTimedSpinner != timed ||
          a.state == ArrowState.sliding) {
        continue;
      }
      _arrows[i] = a.copyWith(direction: a.spinTo(1));
    }
  }

  /// When nothing can move, turns one stuck spinner to a clear side so the
  /// player is never stranded by a turn. Returns true if it turned one.
  bool _rescueSpinner() {
    final sim = _simFromState();
    for (int i = 0; i < sim.arrows.length; i++) {
      if (sim.moveFor(i) != null) return false;
    }
    for (int i = 0; i < sim.arrows.length; i++) {
      if (!sim.canRescue(i)) continue;
      final at = _arrows.indexWhere((a) => a.id == sim.arrows[i].id);
      _arrows[at] = _arrows[at].copyWith(direction: sim.clearSpinSide(i));
      return true;
    }
    return false;
  }

  void _startExit(List<ArrowModel> movers) {
    final ids = {for (final m in movers) m.id};
    for (final m in movers) {
      final i = _arrows.indexWhere((a) => a.id == m.id);
      if (i != -1) _arrows[i] = _arrows[i].copyWith(state: ArrowState.sliding);
      _countdown.remove(m.id);
    }

    // Thaw frozen neighbours of the arrows that just left.
    for (final id in ids) {
      for (final n in _neighbours[id] ?? const <String>{}) {
        if (_frozen.remove(n)) {
          AudioManager.instance.playThaw();
          onTwistEvent?.call(TwistEvent(TwistEventType.thawed, n));
        }
      }
    }

    _turnSpinners(timed: false);

    // Tick countdowns on everything still waiting.
    bool lifeLost = false;
    for (final id in _countdown.keys.toList()) {
      final v = _countdown[id]! - 1;
      if (v <= 0) {
        final initial =
            _arrows.firstWhere((a) => a.id == id, orElse: () => movers.first);
        _countdown[id] = initial.twistValue > 0 ? initial.twistValue : 5;
        onTwistEvent?.call(TwistEvent(TwistEventType.countdownExpired, id));
        if (!noLives) lifeLost = true;
      } else {
        _countdown[id] = v;
      }
    }

    _hintArrowId = null;
    AudioManager.instance.playArrowExit();
    onArrowExited?.call(movers.length);

    if (lifeLost) {
      _loseLife();
    }
    notifyListeners();
  }

  TapResult _handleBlocked(List<ArrowModel> movers) {
    final ids = {for (final m in movers) m.id};
    for (int i = 0; i < _arrows.length; i++) {
      if (ids.contains(_arrows[i].id)) {
        _arrows[i] = _arrows[i].copyWith(state: ArrowState.blocked);
      }
    }

    Future.delayed(AppConstants.arrowShakeDuration, () {
      bool changed = false;
      for (int i = 0; i < _arrows.length; i++) {
        if (ids.contains(_arrows[i].id) &&
            _arrows[i].state == ArrowState.blocked) {
          _arrows[i] = _arrows[i].copyWith(state: ArrowState.idle);
          changed = true;
        }
      }
      if (changed) notifyListeners();
    });

    if (noLives) {
      AudioManager.instance.playArrowBlock();
    } else {
      _loseLife();
    }
    notifyListeners();
    return TapResult.blocked;
  }

  void _loseLife() {
    if (_isGameOver) return;
    _lives--;
    _livesLost++;
    onLifeLost();
    if (_lives <= 0) {
      _lives = 0;
      _isGameOver = true;
      AudioManager.instance.playGameOver();
      onGameOver();
    } else {
      AudioManager.instance.playLifeLost();
    }
  }

  /// Checks whether the arrow's exit path is clear (possibly with deflections
  /// through orphan dots). Ghost arrows ignore other arrows.
  _ExitInfo _computeExitInfo(ArrowModel arrow, [String? ignoreId]) {
    ArrowDirection currentDir = arrow.direction;
    final ghost = arrow.twist == ArrowTwist.ghost;
    final head = arrow.path[0];
    final gridSize = _currentLevel.gridSize;
    var d = currentDir.delta;
    int nr = head[0] + d[0];
    int nc = head[1] + d[1];
    final consumed = <String>[];
    final visited = <String>{};

    while (nr >= 0 && nr < gridSize && nc >= 0 && nc < gridSize) {
      final key = '$nr,$nc';
      if (!visited.add(key)) return const _ExitInfo(true);

      final dotType = _orphanDots[key];
      if (dotType != null) {
        consumed.add(key);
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
          case OrphanDotType.neutral:
            break;
        }
      } else if (!ghost) {
        for (final other in _arrows) {
          if (other.id == arrow.id) continue;
          if (ignoreId != null && other.id == ignoreId) continue;
          if (other.state == ArrowState.sliding) continue;
          for (final pt in other.path) {
            if (pt[0] == nr && pt[1] == nc) return const _ExitInfo(true);
          }
        }
      }

      d = currentDir.delta;
      nr += d[0];
      nc += d[1];
    }
    return _ExitInfo(false, consumed);
  }

  // ── Undo ──────────────────────────────────────────────────────────────────────

  void _pushUndo() {
    // Arrows already sliding out are committed: leave them out of the
    // snapshot and count any shells among them as cleared.
    final groupCleared = Map.of(_groupClearedCounts);
    for (final a in _arrows) {
      if (a.state == ArrowState.sliding &&
          a.mechanic == SnakeMechanic.shell &&
          a.shellGroup != null) {
        groupCleared[a.shellGroup!] = (groupCleared[a.shellGroup!] ?? 0) + 1;
      }
    }
    _undoStack.add(_Snapshot(
      arrows: _arrows
          .where((a) => a.state != ArrowState.sliding)
          .map((a) => a.copyWith(
              state: a.state == ArrowState.locked
                  ? ArrowState.locked
                  : ArrowState.idle))
          .toList(),
      orphanDots: Map.of(_orphanDots),
      groupCleared: groupCleared,
      frozen: Set.of(_frozen),
      countdown: Map.of(_countdown),
      movesUsed: _movesUsed,
    ));
    if (_undoStack.length > _maxUndo) _undoStack.removeAt(0);
  }

  /// Rewinds the last successful exit. Hearts are not refunded. Returns
  /// false if there is nothing to undo (or an arrow is still sliding).
  bool undo() {
    if (!canUndo) return false;
    final s = _undoStack.removeLast();
    _arrows = s.arrows;
    _orphanDots = s.orphanDots;
    _groupClearedCounts
      ..clear()
      ..addAll(s.groupCleared);
    _frozen
      ..clear()
      ..addAll(s.frozen);
    _countdown
      ..clear()
      ..addAll(s.countdown);
    _movesUsed = s.movesUsed;
    _consumedDotsByArrow.clear();
    _newlyUnlockedShells.clear();
    _checkShellUnlocks();
    _isDeadlocked = false;
    _pendingComplete = false;
    _hintArrowId = null;
    notifyListeners();
    return true;
  }

  // ── Hint ──────────────────────────────────────────────────────────────────────

  /// Finds a move that still leads to a full solution and highlights it.
  /// Returns the arrow id, or null if none was found (stuck position).
  String? requestHint() {
    if (_isComplete || _anySliding) return null;
    final sim = _simFromState();
    final solution = sim.solve(
      preferredOrder: _currentLevel.solutionOrder,
      budget: 2500,
    );
    String? id;
    if (solution != null && solution.isNotEmpty) {
      id = solution.first.first;
    }
    _hintArrowId = id;
    _hintToken++;
    notifyListeners();
    return id;
  }

  void clearHint() {
    if (_hintArrowId == null) return;
    _hintArrowId = null;
    notifyListeners();
  }

  // ── Reset ─────────────────────────────────────────────────────────────────────

  void resetLevel() {
    _loadInitial();
    _consumedDotsByArrow.clear();
    _newlyUnlockedShells.clear();
    _undoStack.clear();
    _lives = AppConstants.maxLives;
    _movesUsed = 0;
    _livesLost = 0;
    _isComplete = false;
    _isGameOver = false;
    _isDeadlocked = false;
    _pendingComplete = false;
    _hintArrowId = null;
    _groupClearedCounts.clear();
    notifyListeners();
  }

  void restoreLife() {
    if (_lives < AppConstants.maxLives) {
      _lives++;
      if (_isGameOver && _lives > 0) {
        _isGameOver = false;
        _flushPendingComplete();
      }
      notifyListeners();
    }
  }

  void forceGameOver() {
    if (_isGameOver) return;
    _isGameOver = true;
    onGameOver();
    notifyListeners();
  }

  void resumeFromTimeout() {
    _isGameOver = false;
    _flushPendingComplete();
    notifyListeners();
  }

  /// Clears the deadlock flag after the player rewinds out of it.
  void clearDeadlock() {
    _isDeadlocked = false;
  }

  void _flushPendingComplete() {
    if (_pendingComplete && _arrows.isEmpty) {
      _pendingComplete = false;
      _complete();
    }
  }
}

enum TapResult { exited, blocked, locked, frozen, ignored }

/// Exit path analysis result for one arrow.
class _ExitInfo {
  final bool blocked;
  final List<String> consumed; // orphan dot keys consumed along this path
  const _ExitInfo(this.blocked, [this.consumed = const []]);
}

class _Snapshot {
  final List<ArrowModel> arrows;
  final Map<String, OrphanDotType> orphanDots;
  final Map<int, int> groupCleared;
  final Set<String> frozen;
  final Map<String, int> countdown;
  final int movesUsed;

  _Snapshot({
    required this.arrows,
    required this.orphanDots,
    required this.groupCleared,
    required this.frozen,
    required this.countdown,
    required this.movesUsed,
  });
}
