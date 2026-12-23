import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/app_colors.dart';
import '../../core/constants.dart';
import '../../data/repositories/progress_repository.dart';
import '../../data/repositories/level_repository.dart';
import '../../core/audio_manager.dart';

class LevelSelectScreen extends StatefulWidget {
  const LevelSelectScreen({super.key});

  @override
  State<LevelSelectScreen> createState() => _LevelSelectScreenState();
}

class _LevelSelectScreenState extends State<LevelSelectScreen> {
  static const int _columns = 5;
  static const double _gap = 10, _side = 16, _aspect = 0.85;

  ScrollController? _scroll;

  /// Scroll position that shows [level]'s row with one row above it.
  double _offsetFor(int level) {
    final width = MediaQuery.sizeOf(context).width;
    final cell = (width - 2 * _side - (_columns - 1) * _gap) / _columns;
    final row = (level - 1) ~/ _columns;
    return ((row - 1) * (cell / _aspect + _gap)).clamp(0.0, double.infinity);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Open at the player's current level instead of level 1.
    _scroll ??= ScrollController(
        initialScrollOffset:
            _offsetFor(context.read<ProgressRepository>().currentLevel));
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  Widget _rangeChips(int total) => SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: _side),
          children: [
            for (int from = 1; from <= total; from += 250)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: _Pill(
                  label: '$from+',
                  onTap: () {
                    AudioManager.instance.playClick();
                    _scroll!.jumpTo(_offsetFor(from + _columns)
                        .clamp(0.0, _scroll!.position.maxScrollExtent));
                  },
                ),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final progress = context.watch<ProgressRepository>();
    final totalVisible = LevelRepository.totalLevels; // 2000 levels

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: AppColors.bgGradient),
        child: SafeArea(
          child: Column(
            children: [
              // Header
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                child: Row(
                  children: [
                    GestureDetector(
                      onTap: () {
                        AudioManager.instance.playClick();
                        Navigator.pop(context);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceLight,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(Icons.arrow_back_ios_new_rounded,
                            color: AppColors.textPrimary, size: 18),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('Select Level',
                        style: GoogleFonts.nunito(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary)),
                  ],
                ),
              ),

              _rangeChips(totalVisible),
              if (progress.isDemoMode) const _DemoBar(),
              const SizedBox(height: 6),

              // Grid
              Expanded(
                child: GridView.builder(
                  controller: _scroll,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 5,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 0.85,
                  ),
                  itemCount: totalVisible,
                  itemBuilder: (context, index) {
                    final levelNum = index + 1;
                    final isUnlocked = progress.isLevelUnlocked(levelNum);
                    final stars = progress.getStarsForLevel(levelNum);
                    final levelType = AppConstants.levelTypeFor(levelNum);

                    return _LevelCell(
                      levelNumber: levelNum,
                      isUnlocked: isUnlocked,
                      stars: stars,
                      levelType: levelType,
                      onTap: isUnlocked
                          ? () {
                              AudioManager.instance.playClick();
                              Navigator.pushReplacementNamed(
                                context,
                                '/game',
                                arguments: {'level': levelNum},
                              );
                            }
                          : null,
                    )
                        .animate(
                            delay: Duration(milliseconds: (index % 20) * 20))
                        .fadeIn(duration: 200.ms)
                        .scale(
                            begin: const Offset(0.7, 0.7),
                            end: const Offset(1, 1));
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String label;
  final bool accent;
  final VoidCallback onTap;
  const _Pill({required this.label, required this.onTap, this.accent = false});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
              color: accent ? AppColors.accentGold : AppColors.surfaceLight,
              width: 1.5),
        ),
        child: Text(label,
            style: GoogleFonts.nunito(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary)),
      ),
    );
  }
}

/// Debug builds only: jump straight to a twist or to any level number.
class _DemoBar extends StatelessWidget {
  const _DemoBar();

  static const Map<String, int> _shortcuts = {
    'Ice': 1001,
    'Twisting': 1101,
    'Countdown': 1201,
    'Clockwork': 1301,
    'Ghost': 1401,
    'Mixed': 1501,
    'Hardest': 1998,
  };

  void _open(BuildContext context, int level) {
    AudioManager.instance.playClick();
    Navigator.pushReplacementNamed(context, '/game',
        arguments: {'level': level});
  }

  Future<void> _askLevel(BuildContext context) async {
    final last = LevelRepository.totalLevels;
    String text = '';
    final level = await showDialog<int>(
      context: context,
      builder: (ctx) {
        void submit() {
          final n = int.tryParse(text.trim());
          if (n != null && n >= 1 && n <= last) Navigator.pop(ctx, n);
        }

        return AlertDialog(
          title: const Text('Go to level'),
          content: TextField(
            autofocus: true,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(hintText: '1–$last'),
            onChanged: (v) => text = v,
            onSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            TextButton(onPressed: submit, child: const Text('Open')),
          ],
        );
      },
    );
    if (level != null && context.mounted) _open(context, level);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.only(top: 8),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          for (final e in _shortcuts.entries)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _Pill(
                label: '${e.key} ${e.value}',
                accent: true,
                onTap: () => _open(context, e.value),
              ),
            ),
          _Pill(
            label: 'Go to level…',
            accent: true,
            onTap: () => _askLevel(context),
          ),
        ],
      ),
    );
  }
}

class _LevelCell extends StatelessWidget {
  final int levelNumber;
  final bool isUnlocked;
  final int stars;
  final LevelType levelType;
  final VoidCallback? onTap;

  const _LevelCell({
    required this.levelNumber,
    required this.isUnlocked,
    required this.stars,
    required this.levelType,
    required this.onTap,
  });

  Color get _borderColor {
    if (!isUnlocked) return AppColors.surfaceLight;
    switch (levelType) {
      case LevelType.god:
        return AppColors.god;
      case LevelType.boss:
        return AppColors.boss;
      case LevelType.tutorial:
        return AppColors.accentGreen; // Green
      case LevelType.normal:
        return AppColors.primary.withValues(alpha: 0.4);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: isUnlocked ? AppColors.surface : AppColors.background,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _borderColor, width: 1.5),
          boxShadow: isUnlocked && levelType.isSpecial
              ? [
                  BoxShadow(
                    color: _borderColor.withValues(alpha: 0.35),
                    blurRadius: 10,
                  )
                ]
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Level type badge
            if (levelType == LevelType.god)
              Icon(LucideIcons.flame, color: AppColors.god, size: 12)
            else if (levelType == LevelType.boss)
              Icon(LucideIcons.zap, color: AppColors.boss, size: 12)
            else if (levelType == LevelType.tutorial)
              Icon(LucideIcons.bookOpen,
                  color: AppColors.accentGreen, size: 12),

            if (!isUnlocked)
              Icon(Icons.lock_outline_rounded,
                  color: AppColors.textMuted, size: 20)
            else
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('$levelNumber',
                      style: GoogleFonts.nunito(
                        fontSize: levelNumber >= 100 ? 13 : 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      )),
                ),
              ),

            // Stars
            if (isUnlocked && stars > 0) ...[
              const SizedBox(height: 4),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                    3,
                    (i) => Text(
                          i < stars ? '⭐' : '·',
                          style: TextStyle(
                            fontSize: i < stars ? 8 : 10,
                            color: i < stars
                                ? AppColors.starYellow
                                : AppColors.textMuted,
                          ),
                        )),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
