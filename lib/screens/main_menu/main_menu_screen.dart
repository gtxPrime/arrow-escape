import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/app_colors.dart';
import '../../core/constants.dart';
import '../../data/repositories/progress_repository.dart';
import '../../data/repositories/level_repository.dart';
import '../../data/models/level.dart';
import '../../widgets/maze_background.dart';
import '../../ads/ad_manager.dart';
import '../../core/audio_manager.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';

class MainMenuScreen extends StatefulWidget {
  const MainMenuScreen({super.key});

  @override
  State<MainMenuScreen> createState() => _MainMenuScreenState();
}

class _MainMenuScreenState extends State<MainMenuScreen> {
  bool _isNavigating = false; // prevents double-tap and shows instant feedback
  late final ScrollController _timelineScrollController;

  int _lastTickIndex = -1;

  @override
  void initState() {
    super.initState();
    _timelineScrollController = ScrollController();
    _timelineScrollController.addListener(_onScroll);
    // Record daily play + pre-warm current level in background after first frame
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _offerStreakSaveThenRecord();
      _preWarmLevels();
      _scrollToCurrentLevel(animate: false);
      _checkPlayStoreUpdate();
    });
  }

  /// If the login streak broke since last time, offer a rewarded ad to keep
  /// it before today's visit is recorded (which would start a new streak).
  Future<void> _offerStreakSaveThenRecord() async {
    final progress = context.read<ProgressRepository>();
    final ads = context.read<AdManager>();
    final broken = progress.pendingBrokenStreak;
    if (broken >= 2 && ads.adsEnabled) {
      final watch = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.background,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          title: Row(children: [
            Icon(LucideIcons.flame, color: AppColors.streakFire),
            const SizedBox(width: 8),
            Text('Save your streak?',
                style: GoogleFonts.nunito(
                    fontWeight: FontWeight.w900, color: AppColors.textPrimary)),
          ]),
          content: Text(
            'You missed a day and your $broken-day streak ended. Watch a short video to keep it going.',
            style: GoogleFonts.nunito(color: AppColors.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text('Let it go',
                  style: GoogleFonts.nunito(color: AppColors.textSecondary)),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(LucideIcons.clapperboard, size: 18),
              label: Text('Watch & Save',
                  style: GoogleFonts.nunito(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (watch == true &&
          await ads.showRewardedWithLoader(context) == RewardResult.rewarded) {
        await progress.restoreBrokenStreak();
      } else {
        progress.dismissBrokenStreak();
      }
    } else {
      progress.dismissBrokenStreak();
    }
    if (mounted) await context.read<ProgressRepository>().recordDailyPlay();
  }

  Future<void> _openGame(int level, {String mode = 'campaign'}) async {
    if (_isNavigating) return;
    AudioManager.instance.playClick();
    setState(() => _isNavigating = true);
    await Navigator.pushNamed(context, '/game',
        arguments: {'level': level, 'mode': mode});
    if (mounted) setState(() => _isNavigating = false);
  }

  Widget _buildModeButtons(ProgressRepository progress) {
    final dailyDone = progress.isDailyDoneToday;
    final zenUnlocked = progress.highestUnlockedLevel > 4;
    Widget tile({
      required IconData icon,
      required String title,
      required String subtitle,
      required Color color,
      required bool enabled,
      required VoidCallback onTap,
    }) =>
        Expanded(
          child: Opacity(
            opacity: enabled ? 1 : 0.5,
            child: GestureDetector(
              onTap: enabled ? onTap : null,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                      color: color.withValues(alpha: 0.35), width: 1.5),
                ),
                child: Row(
                  children: [
                    Icon(icon, color: color, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: GoogleFonts.nunito(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.textPrimary)),
                          Text(subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.nunito(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: AppColors.textSecondary)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Row(
        children: [
          tile(
            icon: dailyDone ? LucideIcons.calendarCheck : LucideIcons.calendar,
            title: 'Daily',
            subtitle: dailyDone
                ? 'Done${progress.dailyStreak >= 2 ? ' · 🔥${progress.dailyStreak}' : ''}'
                : '+${AppConstants.dailyPuzzleCoins} coins',
            color: AppColors.accentOrange,
            enabled: !dailyDone,
            onTap: () => _openGame(
                ProgressRepository.dailyLevelFor(DateTime.now()),
                mode: 'daily'),
          ),
          const SizedBox(width: 12),
          tile(
            icon: LucideIcons.leaf,
            title: 'Zen',
            subtitle: zenUnlocked ? 'Relaxed play' : 'Unlocks at level 5',
            color: AppColors.accentGreen,
            enabled: zenUnlocked,
            onTap: () => _openGame(progress.zenLevel(), mode: 'zen'),
          ),
        ],
      ),
    );
  }

  Widget _buildProgressCard(ProgressRepository progress) {
    final total = LevelRepository.totalLevels;
    final done = progress.completedLevels;
    Widget stat(IconData icon, Color color, String value, String label) =>
        Expanded(
          child: Column(children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, color: color, size: 18),
              const SizedBox(width: 5),
              Text(value,
                  style: GoogleFonts.nunito(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textPrimary)),
            ]),
            Text(label,
                style: GoogleFonts.nunito(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary)),
          ]),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 14),
        decoration: BoxDecoration(
          color: AppColors.surface.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(18),
        ),
        child: Column(children: [
          Row(children: [
            stat(LucideIcons.flame, AppColors.streakFire,
                '${progress.streakDays}', 'Day streak'),
            stat(Icons.star_rounded, AppColors.starYellow,
                '${progress.totalStars}', 'Stars'),
            stat(LucideIcons.trophy, AppColors.accentGreen, '$done',
                'Levels done'),
          ]),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: (done / total).clamp(0.0, 1.0),
              minHeight: 6,
              backgroundColor: AppColors.surfaceLight.withValues(alpha: 0.5),
              color: AppColors.accentGold,
            ),
          ),
        ]),
      ),
    );
  }

  void _onScroll() {
    if (!mounted) return;
    final progress = context.read<ProgressRepository>();
    if (!progress.vibrationEnabled) return;

    const itemWidth = 60.0;
    // Tick index is offset divided by itemWidth
    final index = (_timelineScrollController.offset / itemWidth).round();
    if (index != _lastTickIndex) {
      _lastTickIndex = index;
      HapticFeedback.selectionClick();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToCurrentLevel(animate: false);
    });
  }

  @override
  void dispose() {
    _timelineScrollController.dispose();
    super.dispose();
  }

  void _scrollToCurrentLevel({bool animate = true}) {
    if (!_timelineScrollController.hasClients) return;
    final currentLevel = context.read<ProgressRepository>().currentLevel;
    const itemWidth = 60.0;
    final targetOffset = (currentLevel - 1) * itemWidth;
    final clampedOffset = targetOffset.clamp(
      0.0,
      _timelineScrollController.position.maxScrollExtent,
    );

    if (animate) {
      _timelineScrollController.animateTo(
        clampedOffset,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    } else {
      _timelineScrollController.jumpTo(clampedOffset);
    }
  }

  /// Pre-generate the current level and next 3 in background isolates so that
  /// tapping Play opens the game screen instantly with no UI-thread jank.
  void _preWarmLevels() {
    final progress = context.read<ProgressRepository>();
    final levelRepo = context.read<LevelRepository>();
    final currentLevel = progress.currentLevel;
    // Pre-warm current + next 3 levels in background isolates (non-blocking)
    for (int i = 0; i < 4; i++) {
      levelRepo.preGenerateAsync(currentLevel + i);
    }
  }

  Future<void> _checkPlayStoreUpdate() async {
    if (kIsWeb || !Platform.isAndroid) return;

    try {
      final info = await InAppUpdate.checkForUpdate();
      if (info.updateAvailability == UpdateAvailability.updateAvailable) {
        if (info.immediateUpdateAllowed) {
          await InAppUpdate.performImmediateUpdate();
        } else if (info.flexibleUpdateAllowed) {
          await InAppUpdate.startFlexibleUpdate();
          await InAppUpdate.completeFlexibleUpdate();
        }
      }
    } catch (e) {
      debugPrint('Play Store update check failed: $e');
    }
  }

  String _getDifficultyLabel(int levelNum) {
    final type = AppConstants.levelTypeFor(levelNum);
    if (type == LevelType.god) return 'Super Hard';
    if (type == LevelType.boss) return 'Hard';
    if (levelNum >= 1001) return 'Twisted';
    final difficulty = Difficulty.forLevel(levelNum);
    return difficulty.label;
  }

  @override
  Widget build(BuildContext context) {
    final progress = context.watch<ProgressRepository>();

    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: AppColors.bgGradient),
        child: Stack(
          children: [
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: BlendedMazeBackground(height: 380),
            ),
            SafeArea(
              child: Column(
                children: [
                  // ── Top Bar ───────────────────────────────────────────────────
                  Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 12),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        // Coins counter (replaced water drops with coins icon)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 7),
                          decoration: BoxDecoration(
                            color: AppColors.surface,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                                color:
                                    AppColors.coinGold.withValues(alpha: 0.45),
                                width: 1.5),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                LucideIcons.coins,
                                color: AppColors.coinGold,
                                size: 20,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${progress.coins}',
                                style: GoogleFonts.nunito(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w900,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),

                        Row(
                          children: [
                            // Level Select grid icon
                            GestureDetector(
                              onTap: () {
                                AudioManager.instance.playClick();
                                Navigator.pushNamed(context, '/levels');
                              },
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceLight,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  LucideIcons.layoutGrid,
                                  color: AppColors.textPrimary,
                                  size: 22,
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),

                            // Settings icon
                            GestureDetector(
                              onTap: () {
                                AudioManager.instance.playClick();
                                Navigator.pushNamed(context, '/settings');
                              },
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceLight,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(
                                  Icons.settings_outlined,
                                  color: AppColors.textPrimary,
                                  size: 22,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),

                  const Spacer(flex: 2),

                  // ── Center Title "ARROW ESCAPE" ──
                  Text(
                    AppConstants.appName,
                    style: GoogleFonts.nunito(
                      fontSize: 40,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textPrimary,
                      letterSpacing: 2,
                      shadows: [
                        Shadow(
                          color: AppColors.accentGold.withValues(alpha: 0.15),
                          offset: const Offset(0, 2),
                          blurRadius: 4,
                        ),
                      ],
                    ),
                  ).animate().scale(
                      begin: const Offset(0.9, 0.9),
                      end: const Offset(1.0, 1.0),
                      duration: 500.ms,
                      curve: Curves.elasticOut),

                  const Spacer(flex: 2),

                  // ── Level Slider / Timeline ───────────────────────────────────
                  _buildLevelTimeline(progress),

                  const SizedBox(height: 36),

                  // ── Big Play Button ───────────────────────────────────────────
                  _buildBigPlayButton(context, progress),

                  const SizedBox(height: 16),

                  // ── Daily Puzzle + Zen ─────────────────────────────────────────
                  _buildModeButtons(progress),

                  const SizedBox(height: 12),

                  // ── Progress summary ───────────────────────────────────────────
                  _buildProgressCard(progress),

                  const Spacer(flex: 3),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLevelTimeline(ProgressRepository progress) {
    final currentLevel = progress.currentLevel;
    final totalLevels = LevelRepository.totalLevels;
    const itemWidth = 60.0;

    return SizedBox(
      height: 80,
      child: ShaderMask(
        shaderCallback: (Rect bounds) {
          return const LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [
              Colors.transparent,
              Colors.black,
              Colors.black,
              Colors.transparent,
            ],
            stops: [
              0.0,
              0.15,
              0.85,
              1.0,
            ],
          ).createShader(bounds);
        },
        blendMode: BlendMode.dstIn,
        child: ListView.builder(
          controller: _timelineScrollController,
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: totalLevels,
          padding: EdgeInsets.symmetric(
            horizontal: MediaQuery.of(context).size.width / 2 - itemWidth / 2,
          ),
          itemBuilder: (context, index) {
            final lvl = index + 1;
            final isCurrent = lvl == currentLevel;
            final isUnlocked = progress.isLevelUnlocked(lvl);
            final type = AppConstants.levelTypeFor(lvl);

            Color bubbleColor;
            Color textColor;
            double size = isCurrent ? 48.0 : 38.0;
            final isDark = AppColors.isDark;

            if (!isUnlocked) {
              bubbleColor = isDark
                  ? const Color(0xFF262B50)
                  : const Color(0xFFD3CFC9); // Dark green-gray vs Grey
              textColor = isDark
                  ? const Color(0xFF6B74A8)
                  : const Color(0xFF8B7365).withValues(alpha: 0.5);
            } else if (type == LevelType.god) {
              bubbleColor = const Color(0xFFB33939); // Red for God levels
              textColor = Colors.white;
            } else if (type == LevelType.boss) {
              bubbleColor = const Color(0xFF8E44AD); // Purple for Boss levels
              textColor = Colors.white;
            } else {
              bubbleColor = isCurrent
                  ? (isDark ? const Color(0xFF7C8CFF) : const Color(0xFFC08255))
                  : (isDark
                      ? const Color(0xFF353C6B)
                      : const Color(0xFFE6DCC8));
              textColor = isCurrent
                  ? Colors.white
                  : (isDark
                      ? const Color(0xFFF1F3FF)
                      : const Color(0xFF8B7365));
            }

            return Container(
              width: itemWidth,
              alignment: Alignment.center,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Connecting line behind bubbles
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          height: 4,
                          color: lvl == 1
                              ? Colors.transparent
                              : (isDark
                                  ? const Color(0xFF262B50)
                                  : const Color(0xFFE5DEC9)),
                        ),
                      ),
                      SizedBox(width: size),
                      Expanded(
                        child: Container(
                          height: 4,
                          color: lvl == totalLevels
                              ? Colors.transparent
                              : (isDark
                                  ? const Color(0xFF262B50)
                                  : const Color(0xFFE5DEC9)),
                        ),
                      ),
                    ],
                  ),

                  // Bubble
                  GestureDetector(
                    onTap: () {
                      AudioManager.instance.playClick();
                      if (progress.vibrationEnabled) {
                        HapticFeedback.selectionClick();
                      }
                      if (isUnlocked) {
                        progress.setCurrentLevel(lvl);
                        // Auto scroll to center the selected bubble
                        WidgetsBinding.instance.addPostFrameCallback((_) {
                          _scrollToCurrentLevel();
                        });
                      } else {
                        ScaffoldMessenger.of(context).clearSnackBars();
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Level $lvl is locked!',
                              style: GoogleFonts.nunito(
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                            backgroundColor: const Color(0xFFC0392B),
                            behavior: SnackBarBehavior.floating,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            duration: const Duration(seconds: 1),
                          ),
                        );
                      }
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      curve: Curves.easeInOut,
                      width: size,
                      height: size,
                      decoration: BoxDecoration(
                        color: bubbleColor,
                        shape: BoxShape.circle,
                        border: isCurrent
                            ? Border.all(color: Colors.white, width: 3)
                            : null,
                        boxShadow: isCurrent
                            ? [
                                BoxShadow(
                                  color: bubbleColor.withValues(alpha: 0.4),
                                  blurRadius: 12,
                                  spreadRadius: 3,
                                )
                              ]
                            : null,
                      ),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 3.0),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$lvl',
                              style: GoogleFonts.nunito(
                                fontSize: isCurrent
                                    ? (lvl >= 100 ? 14 : 18)
                                    : (lvl >= 100 ? 11 : 14),
                                fontWeight: isCurrent
                                    ? FontWeight.w900
                                    : FontWeight.w700,
                                color: textColor,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildBigPlayButton(
      BuildContext context, ProgressRepository progress) {
    final diffLabel = _getDifficultyLabel(progress.currentLevel);
    final difficulty = Difficulty.forLevel(progress.currentLevel);

    final levelType = AppConstants.levelTypeFor(progress.currentLevel);

    final Color baseColor;
    if (levelType == LevelType.god) {
      baseColor = const Color(0xFFB33939); // Red for God levels
    } else if (levelType == LevelType.boss) {
      baseColor = const Color(0xFF8E44AD); // Purple for Boss levels
    } else {
      switch (difficulty) {
        case Difficulty.tutorial:
        case Difficulty.easy:
          baseColor = AppColors.easy;
          break;
        case Difficulty.medium:
          baseColor = AppColors.medium;
          break;
        case Difficulty.hard:
          baseColor = AppColors.hard;
          break;
        case Difficulty.expert:
          baseColor = AppColors.expert;
          break;
        case Difficulty.master:
        case Difficulty.legend:
        case Difficulty.mythic:
          baseColor = AppColors.master;
          break;
      }
    }

    final Color darkerColor =
        Color.lerp(baseColor, Colors.black, 0.25) ?? baseColor;
    final Color color1 =
        _isNavigating ? Color.lerp(baseColor, Colors.black, 0.45)! : baseColor;
    final Color color2 = _isNavigating
        ? Color.lerp(darkerColor, Colors.black, 0.45)!
        : darkerColor;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: GestureDetector(
        onTap: _isNavigating ? null : () => _openGame(progress.currentLevel),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 500),
          curve: Curves.fastOutSlowIn,
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 24),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [color1, color2],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: color2.withValues(alpha: _isNavigating ? 0.15 : 0.35),
                blurRadius: 16,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_isNavigating)
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: Colors.white,
                  ),
                )
              else
                const Icon(
                  LucideIcons.play,
                  color: Colors.white,
                  size: 26,
                ),
              const SizedBox(width: 14),
              Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _isNavigating ? 'Loading…' : 'Play Now',
                    style: GoogleFonts.nunito(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: Colors.white,
                      letterSpacing: 1.0,
                    ),
                  ),
                  Text(
                    'Level ${progress.currentLevel} • $diffLabel',
                    style: GoogleFonts.nunito(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ).animate(onPlay: (controller) => controller.repeat(reverse: true)).scale(
            begin: const Offset(1.0, 1.0),
            end: const Offset(1.02, 1.02),
            duration: 1.2.seconds,
            curve: Curves.easeInOut,
          ),
    );
  }
}
