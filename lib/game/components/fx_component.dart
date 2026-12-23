import 'dart:math';

import 'package:flame/components.dart';
import 'package:flutter/material.dart';

/// All board effects in one component: sparks, rings and the board shake.
///
/// Everything fades or drifts smoothly. Nothing strobes, so it stays safe
/// for photosensitive players. [enabled] turns the whole layer off.
class FxComponent extends Component {
  FxComponent() : super(priority: 100);

  static const int _maxParticles = 260;

  static const List<Color> party = [
    Color(0xFFFFD54F),
    Color(0xFFFF7AA8),
    Color(0xFF6EE7F9),
    Color(0xFF9CF27B),
    Color(0xFFB79BFF),
    Color(0xFFFFA45C),
  ];

  bool enabled = true;

  /// Current combo: bursts grow with it. Set by the screen.
  int combo = 0;

  final Random _rng = Random();
  final List<_Particle> _particles = [];
  final List<_Ring> _rings = [];
  final Paint _paint = Paint();
  final Paint _ringPaint = Paint()..style = PaintingStyle.stroke;

  double _shake = 0; // 1 = strongest
  double _time = 0;

  /// 0–1: how heated the current combo is.
  double get heat => (combo / 12).clamp(0.0, 1.0);

  void shake(double amount) {
    if (enabled) _shake = max(_shake, amount.clamp(0.0, 1.0));
  }

  /// Offset to draw the board at while it shakes.
  Offset shakeOffset(double cell) {
    if (_shake <= 0) return Offset.zero;
    final a = _shake * _shake * cell * 0.45;
    return Offset(sin(_time * 71) * a, cos(_time * 57) * a);
  }

  /// An arrow left from [at], heading [angle].
  void exitBurst(Offset at, double angle, Color color, double cell) {
    if (!enabled) return;
    ring(at, color, cell * (0.9 + heat));
    final count = 10 + (18 * heat).round();
    for (int i = 0; i < count; i++) {
      // Mostly blown backwards, like thrust.
      final a = angle + pi + (_rng.nextDouble() - 0.5) * 2.4;
      _spawn(at, a, cell * (3 + _rng.nextDouble() * (5 + 5 * heat)), cell,
          combo >= 4 && i.isEven ? party[_rng.nextInt(party.length)] : color);
    }
    if (combo >= 5) shake(0.25 + 0.35 * heat);
  }

  /// A few sparks left behind by a sliding arrowhead.
  void trail(Offset at, Color color, double cell) {
    if (!enabled) return;
    _spawn(at, _rng.nextDouble() * 2 * pi, cell * _rng.nextDouble() * 1.4, cell,
        combo >= 4 ? party[_rng.nextInt(party.length)] : color,
        life: 0.35);
  }

  /// Round pop: thawing ice, opening locks.
  void pop(Offset at, Color color, double cell, {int count = 14}) {
    if (!enabled) return;
    ring(at, color, cell * 1.3);
    for (int i = 0; i < count; i++) {
      _spawn(at, i * 2 * pi / count, cell * (3 + _rng.nextDouble() * 4), cell,
          color);
    }
  }

  void ring(Offset at, Color color, double radius) {
    if (!enabled) return;
    if (_rings.length > 24) _rings.removeAt(0);
    _rings.add(_Ring(at, color, radius));
  }

  /// Board cleared: fountains across the whole board.
  void celebrate(double size, double cell) {
    if (!enabled) return;
    shake(0.8);
    for (int k = 0; k < 7; k++) {
      final at = Offset(size * (0.15 + 0.7 * _rng.nextDouble()),
          size * (0.2 + 0.6 * _rng.nextDouble()));
      final color = party[k % party.length];
      ring(at, color, size * 0.16);
      for (int i = 0; i < 26; i++) {
        _spawn(at, _rng.nextDouble() * 2 * pi,
            size * (0.10 + 0.35 * _rng.nextDouble()), cell, color,
            life: 0.9);
      }
    }
  }

  void _spawn(Offset at, double angle, double speed, double cell, Color color,
      {double life = 0.55}) {
    if (_particles.length >= _maxParticles) {
      _particles.removeAt(0);
    }
    _particles.add(_Particle(
      at,
      Offset(cos(angle), sin(angle)) * speed,
      life * (0.7 + 0.6 * _rng.nextDouble()),
      cell * (0.07 + 0.10 * _rng.nextDouble()),
      color,
      _rng.nextBool(),
      _rng.nextDouble() * pi,
    ));
  }

  @override
  void update(double dt) {
    _time += dt;
    if (_shake > 0) _shake = max(0, _shake - dt * 3.2);
    for (final p in _particles) {
      p.age += dt;
      p.at += p.velocity * dt;
      p.velocity *= max(0, 1 - 3.0 * dt);
      p.angle += dt * 6;
    }
    _particles.removeWhere((p) => p.age >= p.life);
    for (final r in _rings) {
      r.age += dt;
    }
    _rings.removeWhere((r) => r.age >= _Ring.life);
  }

  @override
  void render(Canvas canvas) {
    for (final r in _rings) {
      final t = r.age / _Ring.life;
      _ringPaint
        ..color = r.color.withValues(alpha: 0.7 * (1 - t))
        ..strokeWidth = max(1, r.radius * 0.16 * (1 - t));
      canvas.drawCircle(
          r.at, r.radius * Curves.easeOutCubic.transform(t), _ringPaint);
    }
    for (final p in _particles) {
      final left = 1 - p.age / p.life;
      _paint.color = p.color.withValues(alpha: left);
      final s = p.size * (0.4 + 0.6 * left);
      if (p.square) {
        canvas.save();
        canvas.translate(p.at.dx, p.at.dy);
        canvas.rotate(p.angle);
        canvas.drawRect(
            Rect.fromCenter(center: Offset.zero, width: s * 2, height: s * 1.3),
            _paint);
        canvas.restore();
      } else {
        canvas.drawCircle(p.at, s, _paint);
      }
    }
  }
}

class _Particle {
  Offset at;
  Offset velocity;
  final double life;
  final double size;
  final Color color;
  final bool square;
  double angle;
  double age = 0;
  _Particle(this.at, this.velocity, this.life, this.size, this.color,
      this.square, this.angle);
}

class _Ring {
  static const double life = 0.45;
  final Offset at;
  final Color color;
  final double radius;
  double age = 0;
  _Ring(this.at, this.color, this.radius);
}
