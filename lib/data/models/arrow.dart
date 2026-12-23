import 'dart:math';

// ─── Direction Enum ───────────────────────────────────────────────────────────

enum ArrowDirection {
  up,
  down,
  left,
  right;

  /// Returns the [row, col] delta for movement
  List<int> get delta {
    switch (this) {
      case ArrowDirection.up:    return [-1, 0];
      case ArrowDirection.down:  return [1, 0];
      case ArrowDirection.left:  return [0, -1];
      case ArrowDirection.right: return [0, 1];
    }
  }

  /// Unicode arrow character for display / debugging
  String get symbol {
    switch (this) {
      case ArrowDirection.up:    return '↑';
      case ArrowDirection.down:  return '↓';
      case ArrowDirection.left:  return '←';
      case ArrowDirection.right: return '→';
    }
  }

  /// Rotation angle in radians (base asset points RIGHT = 0 rad)
  double get rotationRadians {
    switch (this) {
      case ArrowDirection.right: return 0;
      case ArrowDirection.down:  return pi / 2;
      case ArrowDirection.left:  return pi;
      case ArrowDirection.up:    return -pi / 2;
    }
  }

  ArrowDirection get opposite {
    switch (this) {
      case ArrowDirection.up:    return ArrowDirection.down;
      case ArrowDirection.down:  return ArrowDirection.up;
      case ArrowDirection.left:  return ArrowDirection.right;
      case ArrowDirection.right: return ArrowDirection.left;
    }
  }

  /// 90° clockwise turn — used by red orphan dots
  ArrowDirection get turnRight {
    switch (this) {
      case ArrowDirection.up:    return ArrowDirection.right;
      case ArrowDirection.right: return ArrowDirection.down;
      case ArrowDirection.down:  return ArrowDirection.left;
      case ArrowDirection.left:  return ArrowDirection.up;
    }
  }

  /// 90° counter-clockwise turn — used by blue orphan dots
  ArrowDirection get turnLeft {
    switch (this) {
      case ArrowDirection.up:    return ArrowDirection.left;
      case ArrowDirection.left:  return ArrowDirection.down;
      case ArrowDirection.down:  return ArrowDirection.right;
      case ArrowDirection.right: return ArrowDirection.up;
    }
  }

  static ArrowDirection random() {
    final rng = Random();
    return ArrowDirection.values[rng.nextInt(4)];
  }
}

// ─── Snake Mechanic Enum ──────────────────────────────────────────────────────

enum SnakeMechanic {
  /// No extra rule — base pull-through mechanic.
  standard,

  /// Color paired arrows that exit together.
  colorLock,

  /// Shell arrows: outline-only, come in color groups, may be individually
  /// locked until a required number of arrows have been cleared.
  shell,
}

// ─── Twist Enum (levels 1001+) ────────────────────────────────────────────────

/// Extra per-arrow rules layered on top of the base mechanic from level 1001.
/// Levels 1–1000 are never changed.
/// Only ever applied to plain [SnakeMechanic.standard] arrows without a
/// colour pair, so they never interact with colour locks or shells.
enum ArrowTwist {
  none,

  /// Frozen until any arrow touching its body escapes. Tapping a frozen arrow
  /// costs nothing.
  ice,

  /// Its head turns between 2–4 sides each time an arrow escapes. It leaves
  /// the way it points.
  spinner,

  /// Must escape within N successful moves. When the counter runs out you
  /// lose a heart and it resets.
  countdown,

  /// Phases through other arrows (still follows deflector dots).
  ghost,

  /// Like [spinner], but turns every [ArrowModel.twistValue] seconds.
  clockwork;

  String get title {
    switch (this) {
      case ArrowTwist.none:
        return 'Arrow';
      case ArrowTwist.ice:
        return 'Frozen Arrow';
      case ArrowTwist.spinner:
        return 'Twisting Arrow';
      case ArrowTwist.countdown:
        return 'Countdown Arrow';
      case ArrowTwist.ghost:
        return 'Ghost Arrow';
      case ArrowTwist.clockwork:
        return 'Clockwork Arrow';
    }
  }

  String get description {
    switch (this) {
      case ArrowTwist.none:
        return '';
      case ArrowTwist.ice:
        return 'Icy blue with a snowflake badge. It stays frozen until an arrow touching it escapes. Tapping it while frozen costs no heart.';
      case ArrowTwist.spinner:
        return 'Its head turns each time another arrow escapes, and it leaves the way it points. Clear other arrows until it faces an open path.';
      case ArrowTwist.countdown:
        return 'Carries a number. Every escape lowers it by one. Free it before it reaches zero, or you lose a heart and the count starts again.';
      case ArrowTwist.ghost:
        return 'See-through purple with a ghost badge. It glides straight through other arrows, but deflector dots still turn it.';
      case ArrowTwist.clockwork:
        return 'Its head keeps turning on a timer, and it leaves the way it points. Watch the clock and tap when it faces an open path.';
    }
  }

  /// First level where this twist can appear.
  int get introLevel {
    switch (this) {
      case ArrowTwist.none:
        return 0;
      case ArrowTwist.ice:
        return 1001;
      case ArrowTwist.spinner:
        return 1101;
      case ArrowTwist.countdown:
        return 1201;
      case ArrowTwist.ghost:
        return 1401;
      case ArrowTwist.clockwork:
        return 1301;
    }
  }
}

// ─── Arrow State Enum ─────────────────────────────────────────────────────────

enum ArrowState {
  idle,       // Waiting for tap
  sliding,    // Currently animating
  blocked,    // Hit a wall — showing error
  exited,     // Successfully left grid
  locked,     // Shell arrow locked — waiting for requiredClears threshold
}

// ─── Arrow Model ─────────────────────────────────────────────────────────────

class ArrowModel {
  final String id;
  int row;
  int col;
  ArrowDirection direction;
  ArrowState state;
  bool isPartOfPattern; // Whether this arrow is part of the target shape

  /// path[0] = head (has the arrowhead), path[last] = tail.
  /// Each consecutive pair is orthogonally adjacent (differs by exactly 1 row or col).
  /// headDirection (direction) must point AWAY from path[1].
  final List<List<int>> path;

  /// The mechanic applied to this snake.
  final SnakeMechanic mechanic;

  /// Shared color group ID for colorLock/colorKey pairing.
  /// Null for standard/shell snakes.
  final int? colorGroup;

  // ── Shell-specific fields ──────────────────────────────────────────────────

  /// Shell color group ID. Only set when [mechanic] == [SnakeMechanic.shell].
  /// Uses a separate namespace from [colorGroup] (which is for colorLock).
  final int? shellGroup;

  /// How many total arrows must be cleared before this shell unlocks.
  /// 0 = not locked (can be tapped immediately, even if mechanic == shell).
  /// Only meaningful when [mechanic] == [SnakeMechanic.shell].
  final int requiredClears;

  // ── Twist fields (levels 1001+) ────────────────────────────────────────────

  /// Extra rule for this arrow. See [ArrowTwist].
  final ArrowTwist twist;

  /// For [ArrowTwist.countdown]: the starting counter value.
  /// For [ArrowTwist.clockwork]: seconds between turns.
  final int twistValue;

  /// For spinners and clockwork: the sides it cycles through, in turning order.
  final List<ArrowDirection> spinDirs;

  bool get isTimedSpinner => twist == ArrowTwist.clockwork;

  /// Either kind of turning arrow.
  bool get isSpinner => twist == ArrowTwist.spinner || isTimedSpinner;

  /// The side a spinner turns to next ([step] 1) or came from ([step] -1).
  ArrowDirection spinTo(int step) => spinDirs.isEmpty
      ? direction
      : spinDirs[(spinDirs.indexOf(direction) + step) % spinDirs.length];

  ArrowModel({
    required this.id,
    required this.row,
    required this.col,
    required this.direction,
    this.state = ArrowState.idle,
    this.isPartOfPattern = false,
    this.mechanic = SnakeMechanic.standard,
    this.colorGroup,
    this.shellGroup,
    this.requiredClears = 0,
    this.twist = ArrowTwist.none,
    this.twistValue = 0,
    this.spinDirs = const [],
    List<List<int>>? path,
  }) : this.path = path ?? [[row, col]];

  ArrowModel copyWith({
    String? id,
    int? row,
    int? col,
    ArrowDirection? direction,
    ArrowState? state,
    bool? isPartOfPattern,
    SnakeMechanic? mechanic,
    int? colorGroup,
    int? shellGroup,
    int? requiredClears,
    ArrowTwist? twist,
    int? twistValue,
    List<ArrowDirection>? spinDirs,
    List<List<int>>? path,
  }) {
    return ArrowModel(
      id: id ?? this.id,
      row: row ?? this.row,
      col: col ?? this.col,
      direction: direction ?? this.direction,
      state: state ?? this.state,
      isPartOfPattern: isPartOfPattern ?? this.isPartOfPattern,
      mechanic: mechanic ?? this.mechanic,
      colorGroup: colorGroup ?? this.colorGroup,
      shellGroup: shellGroup ?? this.shellGroup,
      requiredClears: requiredClears ?? this.requiredClears,
      twist: twist ?? this.twist,
      twistValue: twistValue ?? this.twistValue,
      spinDirs: spinDirs ?? this.spinDirs,
      path: path ?? this.path,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'row': row,
    'col': col,
    'direction': direction.index,
    'state': state.index,
    'isPartOfPattern': isPartOfPattern,
    'mechanic': mechanic.index,
    'colorGroup': colorGroup,
    'shellGroup': shellGroup,
    'requiredClears': requiredClears,
    'twist': twist.index,
    'twistValue': twistValue,
    'spinDirs': [for (final d in spinDirs) d.index],
    'path': path,
  };

  factory ArrowModel.fromJson(Map<String, dynamic> json) => ArrowModel(
    id: json['id'] as String,
    row: json['row'] as int,
    col: json['col'] as int,
    direction: ArrowDirection.values[json['direction'] as int],
    state: ArrowState.values[json['state'] as int],
    isPartOfPattern: json['isPartOfPattern'] as bool? ?? false,
    mechanic: json['mechanic'] != null
        ? SnakeMechanic.values[(json['mechanic'] as int)
            .clamp(0, SnakeMechanic.values.length - 1)]
        : SnakeMechanic.standard,
    colorGroup: json['colorGroup'] as int?,
    shellGroup: json['shellGroup'] as int?,
    requiredClears: json['requiredClears'] as int? ?? 0,
    twist: ArrowTwist.values[((json['twist'] as int?) ?? 0)
        .clamp(0, ArrowTwist.values.length - 1)],
    twistValue: json['twistValue'] as int? ?? 0,
    spinDirs: [
      for (final d in (json['spinDirs'] as List<dynamic>? ?? const []))
        ArrowDirection.values[d as int]
    ],
    path: (json['path'] as List<dynamic>?)
        ?.map((e) => (e as List<dynamic>).map((x) => x as int).toList())
        .toList(),
  );

  @override
  String toString() => 'Arrow($id @ [$row,$col] ${direction.symbol} '
      '[${mechanic.name}'
      '${colorGroup != null ? ' grp$colorGroup' : ''}'
      '${shellGroup != null ? ' shell$shellGroup' : ''}'
      '${requiredClears > 0 ? ' req$requiredClears' : ''}'
      '${twist != ArrowTwist.none ? ' ${twist.name}$twistValue' : ''}], '
      'path: $path)';
}
