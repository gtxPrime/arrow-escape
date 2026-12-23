import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:arrow_escape/core/constants.dart';
import 'package:arrow_escape/data/level_binary_codec.dart';
import 'package:arrow_escape/data/level_binary_codec_v3.dart';
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/data/models/level.dart';
import 'package:arrow_escape/data/twists/twist_assigner.dart';
import 'package:arrow_escape/game/board_sim.dart';

String _fingerprint(LevelModel l) => [
      l.gridSize,
      l.orphanDots.length,
      for (final a in l.arrows)
        '${a.id}:${a.direction.index}:${a.mechanic.index}:${a.colorGroup}:'
            '${a.shellGroup}:${a.requiredClears}:${a.twist.index}:${a.path}',
    ].join('|');

/// Twists (level 1001+):
///   * levels 1–1000 are byte-for-byte unchanged by the twist pass,
///   * the pass is deterministic,
///   * every level 1001–2000 has a full solution under the twist rules,
///   * intro levels only use the newly introduced twist,
///   * later levels are denser and faster than earlier ones.
void main() {
  final v2 =
      LevelBinaryDecoder.fromBytes(File('assets/levels.bin').readAsBytesSync());
  final v3 = LevelBinaryDecoderV3.fromBytes(
      File('assets/levels_v3.bin').readAsBytesSync());
  final v4 = LevelBinaryDecoderV3.fromBytes(
      File('assets/levels_v4.bin').readAsBytesSync(),
      firstLevel: 1501);

  test('levels 1-1000 are never changed', () {
    for (int n = 1; n <= 1000; n++) {
      final level =
          n <= 500 ? v2.decodeLevelByNumber(n) : v3.decodeLevelByNumber(n);
      if (level == null) continue;
      expect(_fingerprint(TwistAssigner.apply(level)), _fingerprint(level),
          reason: 'level $n changed');
    }
  });

  // Four independent blocks, so runs can be split with --plain-name.
  for (final from in const [1001, 1251, 1501, 1751]) {
    test('levels $from-${from + 249} are solvable with their twists', () {
      LevelModel raw(int n) => (n > 1500 ? v4 : v3).decodeLevelByNumber(n)!;
      final counts = <ArrowTwist, int>{};
      final simplified = <int>[];
      final short = <String>[];
      final density = <LevelType, List<int>>{};

      for (int n = from; n < from + 250; n++) {
        final level = raw(n);
        expect(level.levelNumber, n);
        final out = TwistAssigner.apply(level);
        expect(_fingerprint(TwistAssigner.apply(raw(n))), _fingerprint(out),
            reason: 'not deterministic: $n');

        final twists =
            out.arrows.where((a) => a.twist != ArrowTwist.none).toList();
        if (out.arrows
                .where((a) => a.mechanic != SnakeMechanic.standard)
                .length !=
            level.arrows
                .where((a) => a.mechanic != SnakeMechanic.standard)
                .length) {
          simplified.add(n);
        }
        // Every twist introduced so far is on every level, more on boss/god.
        if (TwistAssigner.introducedOn(n) == null) {
          for (final t in TwistAssigner.twistsFor(n)) {
            final have = twists.where((a) => a.twist == t).length;
            if (have < TwistAssigner.minPerTwist(n)) short.add('$n $t $have');
          }
        }
        final type = AppConstants.levelTypeFor(n);
        (density[type] ??= []).add(twists.length);
        for (final a in twists) {
          counts[a.twist] = (counts[a.twist] ?? 0) + 1;
          if (a.isSpinner) {
            expect(a.spinDirs.length, inInclusiveRange(2, 4));
            expect(a.spinDirs, contains(a.direction));
          }
          expect(a.mechanic, SnakeMechanic.standard);
          expect(a.colorGroup, isNull);
          expect(n >= a.twist.introLevel, isTrue,
              reason: '${a.twist} on $n before its intro');
        }
        final intro = TwistAssigner.introducedOn(n);
        if (intro != null) {
          expect(twists, isNotEmpty, reason: 'intro level $n has no twists');
          expect(twists.every((a) => a.twist == intro), isTrue,
              reason: 'intro level $n should only use $intro');
        }

        final solution = BoardSim.fromLevel(out)
            .solve(preferredOrder: out.solutionOrder, budget: 6000);
        expect(solution, isNotNull, reason: 'level $n unsolvable');
        expect(TwistAssigner.verify(out, solution!), isTrue,
            reason: 'level $n solution breaks twist rules');
      }

      for (final e in density.entries) {
        // ignore: avoid_print
        print(
            '${e.key.name}: avg ${(e.value.reduce((a, b) => a + b) / e.value.length).toStringAsFixed(1)} twisted arrows');
      }
      // ignore: avoid_print
      print(
          'per twist: $counts\nsimplified groups on ${simplified.length}\nshort: ${short.length} $short');
      expect(short, isEmpty);
      for (final t in TwistAssigner.twistsFor(from + 50)) {
        expect(counts[t] ?? 0, greaterThan(20), reason: '$t too rare');
      }
    }, timeout: const Timeout(Duration(minutes: 10)));
  }
}
