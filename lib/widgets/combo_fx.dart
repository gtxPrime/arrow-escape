import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/app_colors.dart';

/// Praise for reaching [combo], or null between milestones.
String? comboPraise(int combo) => switch (combo) {
      3 => 'Nice!',
      5 => 'Great!',
      8 => 'Amazing!',
      12 => 'Unstoppable!',
      16 => 'Legendary!',
      _ => combo > 16 && combo % 5 == 0 ? 'Legendary!' : null,
    };

/// Colours heat up with the combo.
Color comboColor(int combo) => switch (combo) {
      < 3 => const Color(0xFF4FC3F7),
      < 5 => const Color(0xFF4CD7A5),
      < 8 => const Color(0xFFFFB300),
      < 12 => const Color(0xFFFF6F3C),
      < 16 => const Color(0xFFF0477F),
      _ => const Color(0xFFA259FF),
    };

/// Combo counter that pops on every escape, with a bar that drains until the
/// combo ends.
class ComboMeter extends StatelessWidget {
  final int combo;
  final int bonus;
  final String? praise;
  final Duration window;
  const ComboMeter({
    super.key,
    required this.combo,
    required this.bonus,
    required this.window,
    this.praise,
  });

  @override
  Widget build(BuildContext context) {
    final color = comboColor(combo);
    final grow = (combo / 16).clamp(0.0, 1.0);
    TextStyle style(double size) => GoogleFonts.nunito(
          fontSize: size,
          fontWeight: FontWeight.w900,
          color: Colors.white,
          height: 1.1,
          shadows: const [Shadow(color: Colors.black45, blurRadius: 6)],
        );
    return TweenAnimationBuilder<double>(
      key: ValueKey(combo),
      tween: Tween(begin: 0.6, end: 1),
      duration: const Duration(milliseconds: 380),
      curve: Curves.elasticOut,
      builder: (_, s, child) => Transform.scale(scale: s, child: child),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (praise != null) // White is unreadable on the cream board, so light mode goes dark.
            Text(praise!,
                style: AppColors.isDark
                    ? style(26 + 10 * grow)
                    : style(26 + 10 * grow).copyWith(
                        color: AppColors.textPrimary, shadows: const [])),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(20),
              boxShadow: [
                BoxShadow(
                    color: color.withValues(alpha: 0.35 + 0.3 * grow),
                    blurRadius: 12 + 16 * grow),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(bonus > 0 ? 'Combo x$combo  +$bonus' : 'Combo x$combo',
                    style: style(15 + 5 * grow)),
                const SizedBox(height: 4),
                SizedBox(
                  width: 96,
                  height: 4,
                  child: TweenAnimationBuilder<double>(
                    key: ValueKey('bar$combo'),
                    tween: Tween(begin: 1, end: 0),
                    duration: window,
                    builder: (_, v, __) => ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: v,
                        color: Colors.white,
                        backgroundColor: Colors.white24,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Soft coloured glow around the board that builds up with the combo.
class ComboGlow extends StatelessWidget {
  final int combo;
  const ComboGlow({super.key, required this.combo});

  @override
  Widget build(BuildContext context) {
    final heat = combo < 3 ? 0.0 : (combo / 14).clamp(0.25, 1.0);
    final color = comboColor(combo);
    return IgnorePointer(
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOut,
        decoration: BoxDecoration(
          gradient: RadialGradient(
            radius: 0.95,
            stops: const [0.55, 1],
            colors: [
              color.withValues(alpha: 0),
              color.withValues(alpha: 0.42 * heat),
            ],
          ),
        ),
      ),
    );
  }
}
