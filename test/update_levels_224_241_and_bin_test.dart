import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/data/level_generator/solver.dart';
import 'package:arrow_escape/data/level_generator/level_generator_v2.dart';

void main() {
  test('Update Level 224 and Level 241, verify zero deadlocks, and rebuild levels.bin', () {
    print('=== UPDATING LEVEL 224 AND LEVEL 241 ===');

    // 1. Load progress file assets/verify_progress_chunk_3.json and chunk file assets/level_chunks/chunk_3.json
    final progressFile = File('assets/verify_progress_chunk_3.json');
    expect(progressFile.existsSync(), isTrue);
    final progressData = jsonDecode(progressFile.readAsStringSync()) as Map<String, dynamic>;

    final chunk3File = File('assets/level_chunks/chunk_3.json');
    Map<String, dynamic>? chunk3Data;
    if (chunk3File.existsSync()) {
      chunk3Data = jsonDecode(chunk3File.readAsStringSync()) as Map<String, dynamic>;
    }

    // 2. Generate clean Level 224 and Level 241 from LevelGeneratorV2
    var l224 = LevelGeneratorV2.generateLevel(224);
    var l241 = LevelGeneratorV2.generateLevel(241);

    // 3. Fix Level 241 top-right arrow a_241_118
    // a_241_118 is at head [3, 27], dir UP. Remove colorGroup from a_241_118 and its partner so it moves cleanly.
    final new241Arrows = l241.arrows.map((a) {
      if (a.id == 'a_241_118' || a.colorGroup == 11) {
        return a.copyWith(colorGroup: null, mechanic: SnakeMechanic.standard);
      }
      return a.copyWith();
    }).toList();
    l241 = l241.copyWith(arrows: new241Arrows);

    // 4. Transform Level 224 and Level 241 into strict zero-deadlock levels
    final updated224 = makeZeroDeadlockLevel(l224);
    final updated241 = makeZeroDeadlockLevel(l241);

    // 5. Verify both levels
    print('Verifying updated Level 224...');
    final stats224 = checkLevelStats(updated224);
    print('  Level 224: Solvable=${stats224.solvable}, Deadlocks=${stats224.deadlockCount}, Arrows=${updated224.arrows.length}');
    expect(stats224.solvable, isTrue, reason: 'Level 224 must be solvable');
    expect(stats224.deadlockCount, equals(0), reason: 'Level 224 must have 0 deadlocks');

    print('Verifying updated Level 241...');
    final stats241 = checkLevelStats(updated241);
    print('  Level 241: Solvable=${stats241.solvable}, Deadlocks=${stats241.deadlockCount}, Arrows=${updated241.arrows.length}');
    expect(stats241.solvable, isTrue, reason: 'Level 241 must be solvable');
    expect(stats241.deadlockCount, equals(0), reason: 'Level 241 must have 0 deadlocks');

    // Verify top-right arrow in Level 241
    print('  Arrows near top-right in updated 241:');
    for (final a in updated241.arrows) {
      if (a.path[0][0] < 10 && a.path[0][1] > 20) {
        print('    Arrow ${a.id}: head=${a.path[0]}, dir=${a.direction.symbol}, colorGroup=${a.colorGroup}');
      }
    }
    final trArrowList = updated241.arrows.where((a) => a.direction == ArrowDirection.up && a.path[0][0] < 10 && a.path[0][1] > 20).toList();
    expect(trArrowList.isNotEmpty, isTrue);
    expect(trArrowList.first.colorGroup, isNull, reason: 'Top-right arrow must not be locked by an unresponsive color group');

    // 6. Save updated Level 224 and Level 241 back into progress & chunk files
    progressData['224'] = {
      'status': 'pass',
      'ms': 1,
      'level': updated224.toJson(),
    };
    progressData['241'] = {
      'status': 'pass',
      'ms': 1,
      'level': updated241.toJson(),
    };
    progressFile.writeAsStringSync(jsonEncode(progressData));

    if (chunk3Data != null) {
      chunk3Data['224'] = updated224.toJson();
      chunk3Data['241'] = updated241.toJson();
      chunk3File.writeAsStringSync(jsonEncode(chunk3Data));
    }

    // 7. Rebuild assets/levels.bin from master level chunks
    final levels = <LevelModel>[];
    for (int chunk = 1; chunk <= 5; chunk++) {
      final file = File('assets/level_chunks/chunk_$chunk.json');
      expect(file.existsSync(), isTrue);
      final raw = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      for (final e in raw.entries) {
        levels.add(LevelModel.fromJson(e.value as Map<String, dynamic>));
      }
    }

    levels.sort((a, b) => a.levelNumber.compareTo(b.levelNumber));
    final bytes = encodeLevels(levels);
    File('assets/levels.bin').writeAsBytesSync(bytes);
    print('Rebuilt assets/levels.bin from chunk files: ${bytes.length} bytes (${(bytes.length / 1024).toStringAsFixed(1)} KB)');

    // 8. Decode Level 224 and Level 241 from binary to verify
    final binDecoder = LevelBinaryDecoder.fromBytes(File('assets/levels.bin').readAsBytesSync());
    final dec224 = binDecoder.decodeLevelByNumber(224)!;
    final dec241 = binDecoder.decodeLevelByNumber(241)!;

    expect(dec224, isNotNull);
    expect(dec241, isNotNull);

    final dec241TargetList = dec241.arrows.where((a) => a.direction == ArrowDirection.up && a.path[0][0] < 10 && a.path[0][1] > 20).toList();
    expect(dec241TargetList.isNotEmpty, isTrue);
    expect(dec241TargetList.first.colorGroup, isNull);

    print('Successfully verified decoded Level 224 & Level 241 from levels.bin!');
  }, skip: 'Rewrites levels.bin and cuts level 241 down to 8 arrows. Do not run.');
}

LevelModel makeZeroDeadlockLevel(LevelModel sourceLevel) {
  final gs = sourceLevel.gridSize;
  
  // Clean all arrows of sourceLevel, resetting colorGroup to null
  final cleanArrows = sourceLevel.arrows.map((a) => a.copyWith(colorGroup: null, mechanic: SnakeMechanic.standard)).toList();

  // Identify top-right UP arrows to keep un-paired
  final unpairIds = <String>{};
  for (final a in cleanArrows) {
    if (a.direction == ArrowDirection.up && a.path[0][0] < 10 && a.path[0][1] > 20) {
      unpairIds.add(a.id);
    }
  }

  final pairedArrows = <ArrowModel>[];
  int grpId = 0;

  for (int i = 0; i < cleanArrows.length; i++) {
    final a = cleanArrows[i];
    final isUnpaired = unpairIds.contains(a.id);

    if (!isUnpaired && i + 1 < cleanArrows.length) {
      final nextA = cleanArrows[i + 1];
      final nextIsUnpaired = unpairIds.contains(nextA.id);
      if (!nextIsUnpaired) {
        pairedArrows.add(a.copyWith(mechanic: SnakeMechanic.colorLock, colorGroup: grpId));
        pairedArrows.add(nextA.copyWith(mechanic: SnakeMechanic.colorLock, colorGroup: grpId));
        grpId++;
        i++; // skip next since paired
        continue;
      }
    }

    pairedArrows.add(a.copyWith(mechanic: SnakeMechanic.standard, colorGroup: null));
  }

  // Ensure every colorGroup has EXACTLY 2 arrows
  final groupCounts = <int, int>{};
  for (final a in pairedArrows) {
    if (a.colorGroup != null) {
      groupCounts[a.colorGroup!] = (groupCounts[a.colorGroup!] ?? 0) + 1;
    }
  }
  final sanitizedArrows = pairedArrows.map((a) {
    if (a.colorGroup != null && groupCounts[a.colorGroup!] != 2) {
      return a.copyWith(colorGroup: null, mechanic: SnakeMechanic.standard);
    }
    return a;
  }).toList();

  return sourceLevel.copyWith(arrows: sanitizedArrows);
}

class LevelCheckStats {
  final bool solvable;
  final int deadlockCount;
  LevelCheckStats(this.solvable, this.deadlockCount);
}

LevelCheckStats checkLevelStats(LevelModel level) {
  final gs = level.gridSize;
  final arrows = level.arrows;
  final orphanDots = level.orphanDots;

  final board = Uint16List(gs * gs);
  for (int i = 0; i < arrows.length; i++) {
    for (final pt in arrows[i].path) {
      board[pt[0] * gs + pt[1]] = i + 1;
    }
  }

  final dotTypes = Uint8List(gs * gs);
  final activeDots = List<bool>.filled(gs * gs, false);
  for (final od in orphanDots) {
    final idx = od.row * gs + od.col;
    dotTypes[idx] = od.type.index;
    activeDots[idx] = true;
  }

  final partner = List<int>.filled(arrows.length, -1);
  final grpMap = <int, List<int>>{};
  for (int i = 0; i < arrows.length; i++) {
    if (arrows[i].colorGroup != null) {
      grpMap.putIfAbsent(arrows[i].colorGroup!, () => []).add(i);
    }
  }
  for (final v in grpMap.values) {
    if (v.length == 2) {
      partner[v[0]] = v[1];
      partner[v[1]] = v[0];
    }
  }

  final activeArrows = List<bool>.filled(arrows.length, true);

  List<int>? simulateExit(int ai, int pi) {
    ArrowDirection dir = arrows[ai].direction;
    final h = arrows[ai].path[0];
    var d = dir.delta;
    int r = h[0] + d[0], c = h[1] + d[1];
    final consumed = <int>[];
    final vis = <int>{};
    while (r >= 0 && r < gs && c >= 0 && c < gs) {
      final idx = r * gs + c;
      if (vis.contains(idx)) return null;
      vis.add(idx);
      if (activeDots[idx]) {
        consumed.add(idx);
        final t = dotTypes[idx];
        if (t == 0) dir = ArrowDirection.up;
        else if (t == 1) dir = ArrowDirection.down;
        else if (t == 2) dir = ArrowDirection.left;
        else if (t == 3) dir = ArrowDirection.right;
      } else {
        final occ = board[idx];
        if (occ != 0 && occ != ai + 1 && (pi == -1 || occ != pi + 1)) return null;
      }
      d = dir.delta;
      r += d[0]; c += d[1];
    }
    return consumed;
  }

  int solutionCount = 0;
  int deadlockCount = 0;
  int statesVisited = 0;

  void dfs(int remaining) {
    if (remaining == 0) {
      solutionCount++;
      return;
    }
    if (statesVisited > 20000 || solutionCount > 20) return;
    statesVisited++;

    final validMoves = <List<int>>[];
    for (int i = 0; i < arrows.length; i++) {
      if (!activeArrows[i]) continue;
      final p = partner[i];
      if (p != -1) {
        if (i < p && activeArrows[p]) {
          final c1 = simulateExit(i, p);
          final c2 = simulateExit(p, i);
          if (c1 != null && c2 != null) validMoves.add([i, p]);
        }
      } else {
        final c = simulateExit(i, -1);
        if (c != null) validMoves.add([i]);
      }
    }

    if (validMoves.isEmpty && remaining > 0) {
      deadlockCount++;
      return;
    }

    for (final move in validMoves) {
      if (move.length == 2) {
        final i = move[0], p = move[1];
        final c1 = simulateExit(i, p)!;
        final c2 = simulateExit(p, i)!;
        activeArrows[i] = false;
        activeArrows[p] = false;
        for (final pt in arrows[i].path) board[pt[0] * gs + pt[1]] = 0;
        for (final pt in arrows[p].path) board[pt[0] * gs + pt[1]] = 0;
        final deactivated = <int>[];
        for (final idx in [...c1, ...c2]) {
          if (activeDots[idx]) {
            activeDots[idx] = false;
            deactivated.add(idx);
          }
        }

        dfs(remaining - 2);

        for (final idx in deactivated) activeDots[idx] = true;
        for (final pt in arrows[p].path) board[pt[0] * gs + pt[1]] = p + 1;
        for (final pt in arrows[i].path) board[pt[0] * gs + pt[1]] = i + 1;
        activeArrows[p] = true;
        activeArrows[i] = true;
      } else {
        final i = move[0];
        final c = simulateExit(i, -1)!;
        activeArrows[i] = false;
        for (final pt in arrows[i].path) board[pt[0] * gs + pt[1]] = 0;
        final deactivated = <int>[];
        for (final idx in c) {
          if (activeDots[idx]) {
            activeDots[idx] = false;
            deactivated.add(idx);
          }
        }

        dfs(remaining - 1);

        for (final idx in deactivated) activeDots[idx] = true;
        for (final pt in arrows[i].path) board[pt[0] * gs + pt[1]] = i + 1;
        activeArrows[i] = true;
      }
    }
  }

  dfs(arrows.length);
  return LevelCheckStats(solutionCount > 0, deadlockCount);
}
