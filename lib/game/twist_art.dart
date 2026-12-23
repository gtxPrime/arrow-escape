import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../data/models/arrow.dart';

/// Drawing for the level-1001+ twist arrows.
///
/// Every twist gets BOTH a distinct body treatment and a badge with its own
/// shape, so they stay distinguishable at small cell sizes and for
/// colour-blind players. The same code paints the in-game arrows, the HUD
/// legend chips and the tutorial previews.
class TwistArt {
  TwistArt._();

  // Palette
  static const Color iceFill = Color(0xFF9FDCF7);
  static const Color iceEdge = Color(0xFF2F8FCB);
  static const Color iceCore = Color(0xFFF2FBFF);
  static const Color spinner = Color(0xFF00A896);
  static const Color spinTimed = Color(0xFFE0408A);
  static const Color countdownColor = Color(0xFFFF8A00);
  static const Color countdownUrgent = Color(0xFFE53935);
  static const Color ghostColor = Color(0xFF8B66FF);

  static Color accentFor(ArrowTwist t) {
    switch (t) {
      case ArrowTwist.ice:
        return iceEdge;
      case ArrowTwist.spinner:
        return spinner;
      case ArrowTwist.countdown:
        return countdownColor;
      case ArrowTwist.clockwork:
        return spinTimed;
      case ArrowTwist.ghost:
        return ghostColor;
      case ArrowTwist.none:
        return Colors.grey;
    }
  }

  static Paint _stroke(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static Paint _fill(Color c) => Paint()
    ..color = c
    ..style = PaintingStyle.fill;

  /// Paints the body + head of a twisted arrow.
  ///
  /// Returns false when the arrow should be drawn with the normal style
  /// (e.g. an ice arrow that has already thawed).
  static bool paintArrow(
    Canvas canvas, {
    required ArrowTwist twist,
    required Path body,
    required Path caret,
    required List<Offset> pts,
    required Color baseColor,
    required double sw,
    required double cellSize,
    required Color background,
    bool frozen = false,
    double spinLeft = 1,
    int? countdown,
    int countdownMax = 1,
    double time = 0,
    bool showBadge = true,
  }) {
    switch (twist) {
      case ArrowTwist.none:
        return false;

      case ArrowTwist.ice:
        if (!frozen) return false;
        canvas.drawPath(body, _stroke(iceEdge, sw * 1.7));
        canvas.drawPath(body, _stroke(iceFill, sw * 1.2));
        canvas.drawPath(body, _stroke(iceCore, sw * 0.32));
        canvas.drawPath(caret, _fill(iceFill));
        canvas.drawPath(caret, _stroke(iceEdge, sw * 0.45));
        // Frost sparkles along the body.
        for (int i = 1; i < pts.length; i += 2) {
          _sparkle(canvas, pts[i], sw * 0.55, iceCore);
        }
        break;

      case ArrowTwist.spinner:
      case ArrowTwist.clockwork:
        final c = accentFor(twist);
        canvas.drawPath(body, _stroke(c.withValues(alpha: 0.28), sw * 2.0));
        canvas.drawPath(body, _stroke(baseColor, sw));
        canvas.drawPath(body, _stroke(c, sw * 0.4));
        canvas.drawPath(caret, _fill(baseColor));
        canvas.drawPath(caret, _stroke(c, sw * 0.35));
        break;

      case ArrowTwist.countdown:
        final urgent = (countdown ?? 99) <= 2;
        final c = urgent ? countdownUrgent : countdownColor;
        final pulse = urgent ? 0.5 + 0.5 * sin(time * 9) : 0.0;
        canvas.drawPath(
            body, _stroke(c.withValues(alpha: 0.30 + 0.25 * pulse), sw * 2.0));
        canvas.drawPath(body, _stroke(baseColor, sw));
        // Striped hazard core.
        _dashed(canvas, body, _stroke(c, sw * 0.38), sw * 0.9, sw * 0.9);
        canvas.drawPath(caret, _fill(baseColor));
        canvas.drawPath(caret, _stroke(c, sw * 0.4));
        break;

      case ArrowTwist.ghost:
        final shimmer = 0.5 + 0.5 * sin(time * 3);
        canvas.drawPath(
          body,
          _stroke(ghostColor.withValues(alpha: 0.18 + 0.12 * shimmer), sw * 2.4)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3),
        );
        canvas.drawPath(body, _stroke(ghostColor.withValues(alpha: 0.55), sw));
        _dashed(canvas, body,
            _stroke(Colors.white.withValues(alpha: 0.9), sw * 0.3), sw * 0.7, sw * 0.8);
        canvas.drawPath(caret, _fill(ghostColor.withValues(alpha: 0.55)));
        canvas.drawPath(caret, _stroke(ghostColor, sw * 0.4));
        break;
    }

    if (showBadge && pts.isNotEmpty) {
      paintBadge(
        canvas,
        badgeAnchor(pts),
        badgeRadius(cellSize),
        twist,
        background: background,
        value: countdown,
        fraction: countdown == null
            ? spinLeft
            : (countdown / max(1, countdownMax)).clamp(0.0, 1.0),
        time: time,
      );
    }
    return true;
  }

  /// Where the badge sits: the middle of the body, or the tail when short.
  static Offset badgeAnchor(List<Offset> pts) {
    if (pts.length == 1) return pts.first;
    if (pts.length == 2) return pts.last; // keep the head visible
    return pts[pts.length ~/ 2];
  }

  static double badgeRadius(double cellSize) =>
      (cellSize * 0.40).clamp(5.5, 15.0);

  /// Circular badge with a twist-specific glyph.
  static void paintBadge(
    Canvas canvas,
    Offset c,
    double r,
    ArrowTwist twist, {
    Color background = Colors.white,
    int? value,
    double fraction = 1,
    double time = 0,
  }) {
    if (twist == ArrowTwist.none) return;
    final accent = twist == ArrowTwist.countdown && (value ?? 99) <= 2
        ? countdownUrgent
        : accentFor(twist);
    final scale = twist == ArrowTwist.countdown && (value ?? 99) <= 2
        ? 1.0 + 0.10 * sin(time * 9).abs()
        : 1.0;
    final rr = r * scale;

    // Disc
    canvas.drawCircle(c + Offset(0, rr * 0.10),
        rr * 1.04, _fill(Colors.black.withValues(alpha: 0.18)));
    canvas.drawCircle(c, rr, _fill(Colors.white));
    canvas.drawCircle(c, rr, _stroke(accent, max(1.2, rr * 0.18)));

    switch (twist) {
      case ArrowTwist.ice:
        _snowflake(canvas, c, rr * 0.62, accent, max(1.0, rr * 0.14));
        break;
      case ArrowTwist.spinner:
        _turnArrow(canvas, c, rr * 0.55, accent);
        break;
      case ArrowTwist.clockwork:
        _clock(canvas, c, rr * 0.66, accent, fraction);
        break;
      case ArrowTwist.countdown:
        // Remaining-time arc + number.
        final arcRect = Rect.fromCircle(center: c, radius: rr * 0.82);
        canvas.drawArc(arcRect, -pi / 2, 2 * pi * fraction, false,
            _stroke(accent.withValues(alpha: 0.35), max(1.0, rr * 0.16)));
        final tp = TextPainter(
          text: TextSpan(
            text: '${value ?? ''}',
            style: GoogleFonts.nunito(
              color: accent,
              fontSize: rr * ((value ?? 0) >= 10 ? 0.95 : 1.15),
              fontWeight: FontWeight.w900,
              height: 1.0,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
        break;
      case ArrowTwist.ghost:
        _ghost(canvas, c, rr * 0.62, accent);
        break;
      case ArrowTwist.none:
        break;
    }
  }

  // ── Glyphs ────────────────────────────────────────────────────────────────

  static void _sparkle(Canvas canvas, Offset c, double s, Color color) {
    final p = _stroke(color, s * 0.28);
    canvas.drawLine(c - Offset(s, 0), c + Offset(s, 0), p);
    canvas.drawLine(c - Offset(0, s), c + Offset(0, s), p);
  }

  static void _snowflake(Canvas canvas, Offset c, double s, Color color, double w) {
    final p = _stroke(color, w);
    for (int i = 0; i < 3; i++) {
      final a = i * pi / 3;
      final d = Offset(cos(a), sin(a)) * s;
      canvas.drawLine(c - d, c + d, p);
      // Little branches
      for (final sign in const [1.0, -1.0]) {
        final back = c + d * sign * 0.55;
        final perp = Offset(-d.dy, d.dx) * 0.28;
        canvas.drawLine(back, back + (d * sign) * 0.25 + perp, p);
        canvas.drawLine(back, back + (d * sign) * 0.25 - perp, p);
      }
    }
  }

  /// Arrowhead centred on [head], pointing along [angle] (0 = right).
  static Path caretAt(Offset head, double angle, double cell) {
    final d = Offset(cos(angle), sin(angle));
    final n = Offset(-d.dy, d.dx) * cell * 0.34;
    final base = head + d * cell * 0.02;
    final tip = head + d * cell * 0.46;
    return Path()
      ..moveTo(base.dx + n.dx, base.dy + n.dy)
      ..lineTo(tip.dx, tip.dy)
      ..lineTo(base.dx - n.dx, base.dy - n.dy)
      ..close();
  }

  /// Circular arrow: turns when something escapes.
  static void _turnArrow(Canvas canvas, Offset c, double s, Color color) {
    canvas.drawArc(Rect.fromCircle(center: c, radius: s), -pi * 0.35, pi * 1.5,
        false, _stroke(color, s * 0.32));
    final end = c + Offset(cos(-pi * 0.35), sin(-pi * 0.35)) * s;
    canvas.drawPath(caretAt(end, -pi * 0.75, s * 1.3), _fill(color));
  }

  /// Clock whose slice drains until the next turn.
  static void _clock(
      Canvas canvas, Offset c, double s, Color color, double left) {
    canvas.drawArc(Rect.fromCircle(center: c, radius: s), -pi / 2,
        -2 * pi * left, true, _fill(color.withValues(alpha: 0.35)));
    final hand = -pi / 2 - 2 * pi * left;
    canvas.drawLine(c, c + Offset(cos(hand), sin(hand)) * s,
        _stroke(color, max(1.0, s * 0.24)));
    canvas.drawCircle(c, s * 0.18, _fill(color));
  }

  static void _ghost(Canvas canvas, Offset c, double s, Color color) {
    final w = s * 1.5;
    final top = c.dy - s;
    final bottom = c.dy + s * 0.85;
    final left = c.dx - w / 2, right = c.dx + w / 2;
    final path = Path()
      ..moveTo(left, bottom)
      ..lineTo(left, c.dy - s * 0.1)
      ..arcToPoint(Offset(right, c.dy - s * 0.1),
          radius: Radius.circular(w / 2), clockwise: true)
      ..lineTo(right, bottom);
    // Wavy hem
    final waves = 3;
    final step = w / waves;
    for (int i = 0; i < waves; i++) {
      final x0 = right - i * step;
      path.quadraticBezierTo(
          x0 - step / 2, bottom - s * 0.35, x0 - step, bottom);
    }
    path.close();
    canvas.drawPath(path, _fill(color));
    final eyeR = s * 0.17;
    canvas.drawCircle(Offset(c.dx - s * 0.28, top + s * 0.85), eyeR, _fill(Colors.white));
    canvas.drawCircle(Offset(c.dx + s * 0.28, top + s * 0.85), eyeR, _fill(Colors.white));
  }

  static void _dashed(Canvas canvas, Path path, Paint paint, double dash, double gap) {
    for (final ui.PathMetric m in path.computeMetrics()) {
      double d = 0;
      while (d < m.length) {
        final end = min(d + dash, m.length);
        canvas.drawPath(m.extractPath(d, end), paint);
        d = end + gap;
      }
    }
  }
}

/// Flutter widget-side painter for a twist badge (HUD chips, dialogs).
class TwistBadgePainter extends CustomPainter {
  final ArrowTwist twist;
  final int? value;
  TwistBadgePainter(this.twist, {this.value});

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2 * 0.9;
    TwistArt.paintBadge(canvas, size.center(Offset.zero), r, twist,
        value: twist == ArrowTwist.countdown ? (value ?? 5) : null,
        fraction: 0.7);
  }

  @override
  bool shouldRepaint(covariant TwistBadgePainter old) =>
      old.twist != twist || old.value != value;
}

/// Paints a sample 4-cell arrow in a twist's style (tutorial preview).
class TwistArrowPreviewPainter extends CustomPainter {
  final ArrowTwist twist;
  final Color baseColor;
  final Color background;
  final double time;
  final bool altState; // thawed / urgent countdown

  TwistArrowPreviewPainter({
    required this.twist,
    required this.baseColor,
    required this.background,
    this.time = 0,
    this.altState = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final cell = min(size.width / 5.5, size.height / 1.6);
    final y = size.height / 2;
    final x0 = (size.width - cell * 4) / 2 + cell / 2;
    final pts = [for (int i = 3; i >= 0; i--) Offset(x0 + i * cell, y)];
    final sw = cell * 0.2;
    final body = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts.skip(1)) {
      body.lineTo(p.dx, p.dy);
    }
    // A spinner's head steps right → down → up in the preview.
    const sides = [0.0, pi / 2, -pi / 2];
    final turn = twist == ArrowTwist.spinner || twist == ArrowTwist.clockwork
        ? (time / 1.3).floor() % 3 : 0;
    final caret = TwistArt.caretAt(pts.first, sides[turn], cell);

    final drew = TwistArt.paintArrow(
      canvas,
      twist: twist,
      body: body,
      caret: caret,
      pts: pts,
      baseColor: baseColor,
      sw: sw,
      cellSize: cell,
      background: background,
      frozen: !altState,
      spinLeft: 1 - (time / 1.3) % 1,
      countdown: altState ? 2 : 6,
      countdownMax: 8,
      time: time,
    );
    if (!drew) {
      canvas.drawPath(
          body,
          Paint()
            ..color = baseColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = sw
            ..strokeCap = StrokeCap.round);
      canvas.drawPath(caret, Paint()..color = baseColor);
    }
  }

  @override
  bool shouldRepaint(covariant TwistArrowPreviewPainter old) =>
      old.time != time || old.altState != altState || old.twist != twist;
}
