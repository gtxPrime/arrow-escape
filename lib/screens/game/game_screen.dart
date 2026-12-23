import 'dart:async';
import 'package:flutter/material.dart';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:flame/game.dart' hide Matrix4;
import 'package:provider/provider.dart';
import '../../widgets/unified_banner_ad.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:confetti/confetti.dart';

import '../../core/app_colors.dart';
import '../../core/constants.dart';
import '../../data/models/arrow.dart';
import '../../data/models/level.dart';
import '../../data/repositories/progress_repository.dart';
import '../../data/repositories/level_repository.dart';
import '../../ads/ad_manager.dart';
import '../../game/arrow_puzzle_game.dart';
import '../../game/game_state.dart';
import '../../widgets/lives_bar.dart';
import '../../widgets/wavy_progress_bar.dart';
import '../../widgets/arrow_line.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../core/audio_manager.dart';
import '../../game/twist_art.dart';
import '../../widgets/combo_fx.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  late LevelModel _level;
  late ArrowPuzzleGame _game;
  GameState? _gameState;
  late ConfettiController _confettiController;
  bool _showingGameOver = false;
  bool _showingComplete = false;
  bool _showingDeadlock = false;
  bool _inspectingDeadlock = false;
  int _lives = AppConstants.maxLives;
  int? _loadedLevelNum;
  bool _isLoadingLevel = false; // true while level is being generated async

  // Timer fields
  Timer? _levelTimer;
  int _timeRemaining = 0;
  int _totalTime = 0;
  bool _isTimeoutState = false;
  bool _isGamePaused = false;
  bool _isAppBackgrounded = false;

  late final TransformationController _transformationController;

  // Mode: 'campaign' (default), 'daily' or 'zen'.
  String _mode = 'campaign';
  bool get _isDaily => _mode == 'daily';
  bool get _isZen => _mode == 'zen';
  bool get _isCampaign => _mode == 'campaign';

  // Revives used in this attempt (reset on restart).
  int _revivesUsed = 0;

  // Combo: quick consecutive escapes earn bonus coins.
  int _combo = 0;
  int _comboCoins = 0;
  DateTime? _lastExitAt;
  int _coinChain = 0; // escapes close enough together to earn coins
  int _comboBonus = 0;
  String? _comboPraise;
  bool _comboVisible = false;
  int _comboToken = 0;

  Timer? _hintTimer;
  bool _busy = false; // a hint/undo/ad flow is in progress

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _confettiController =
        ConfettiController(duration: const Duration(seconds: 4));
    _transformationController = TransformationController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args =
        ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
    final levelNum = args?['level'] as int? ?? 1;
    _mode = args?['mode'] as String? ?? 'campaign';
    if (_loadedLevelNum != levelNum) {
      _loadedLevelNum = levelNum;
      _loadLevelAsync(levelNum);
    }
  }

  Future<void> _loadLevelAsync(int levelNum) async {
    final levelRepo = context.read<LevelRepository>();

    // If level is already cached, load it instantly with no spinner.
    if (levelRepo.isCached(levelNum)) {
      _level = levelRepo.getLevel(levelNum);
      _initGame();
      // Pre-warm next levels off the UI thread
      levelRepo.preGenerateRangeAsync(levelNum + 1, 5);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showTutorialDialogIfNeeded(levelNum);
      });
      return;
    }

    // Level not cached — show loading overlay and generate in background isolate
    if (mounted) setState(() => _isLoadingLevel = true);

    try {
      final level = await levelRepo.getLevelAsync(levelNum);
      if (!mounted) return;
      _level = level;
      _initGame();
      setState(() => _isLoadingLevel = false);

      // Pre-warm next levels off the UI thread
      levelRepo.preGenerateRangeAsync(levelNum + 1, 5);

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _showTutorialDialogIfNeeded(levelNum);
      });
    } catch (_) {
      // Fallback: generate synchronously if async fails
      if (!mounted) return;
      _level = levelRepo.getLevel(levelNum);
      _initGame();
      if (mounted) setState(() => _isLoadingLevel = false);
    }
  }

  void _initGame() {
    _lives = AppConstants.maxLives;
    _showingGameOver = false;
    _showingDeadlock = false;
    _inspectingDeadlock = false;
    _transformationController.value = Matrix4.identity();
    _revivesUsed = 0;
    _resetCombo();
    _gameState?.removeListener(_onGameStateChanged);
    _gameState = GameState(
      level: _level,
      onLevelComplete: _onLevelComplete,
      onGameOver: _onGameOver,
      onLifeLost: _onLifeLost,
      onDeadlock: _onDeadlock,
      onShellsUnlocked: (ids) => _game.gridComponent?.pulseShells(ids),
      onArrowExited: _onArrowExited,
      onTwistEvent: _onTwistEvent,
      noLives: _isZen,
    );
    _gameState!.addListener(_onGameStateChanged);

    _game = ArrowPuzzleGame(
      level: _level,
      gameState: _gameState!,
      onLevelComplete: _onLevelComplete,
      onGameOver: _onGameOver,
      onLifeLost: _onLifeLost,
    );

    _resetTimerForLevel();
    AudioManager.instance.playMusic(
        AppConstants.levelTypeFor(_level.levelNumber).isSpecial && !_isZen
            ? MusicTrack.boss
            : MusicTrack.game);
  }

  void _onGameStateChanged() {
    if (!mounted) return;
    setState(() {
      _lives = _gameState!.lives;
    });
  }

  void _onLifeLost() {
    if (!mounted) return;
    _endCombo();
    _game.gridComponent?.fx.shake(0.7);
    setState(() => _lives = _gameState!.lives);
    if (context.read<ProgressRepository>().vibrationEnabled) {
      HapticFeedback.heavyImpact();
    }
  }

  void _onLevelComplete() {
    if (!mounted || _showingComplete) return;
    _levelTimer?.cancel();
    _hintTimer?.cancel();
    setState(() => _showingComplete = true);
    final grid = _game.gridComponent;
    grid?.fx.celebrate(grid.gridPixelSize, grid.cellSize);
    if (context.read<ProgressRepository>().vibrationEnabled) {
      HapticFeedback.heavyImpact();
    }
    _finishLevel();
  }

  Future<void> _finishLevel() async {
    final progress = context.read<ProgressRepository>();
    final adManager = context.read<AdManager>();
    final stars = ProgressRepository.calculateStars(
        _gameState!.livesLost, _level.totalArrows, _gameState!.movesUsed);
    final score =
        AppConstants.baseScore + (_lives * AppConstants.bonusPerRemainingLife);

    int coins;
    if (_isDaily) {
      coins = await progress.recordDailyComplete();
    } else if (_isZen) {
      coins = AppConstants.zenCoins;
      await progress.addCoins(coins);
    } else {
      coins = await progress.recordLevelComplete(LevelResult(
        levelNumber: _level.levelNumber,
        stars: stars,
        score: score,
        movesUsed: _gameState!.movesUsed,
        livesLost: _gameState!.livesLost,
        completed: true,
        completedAt: DateTime.now(),
      ));
    }
    if (_comboCoins > 0) await progress.addCoins(_comboCoins);
    adManager.onLevelComplete(_level.levelNumber);

    // Long enough to see the board burst before the dialog covers it.
    await Future.delayed(const Duration(milliseconds: 650));
    if (!mounted) return;
    _confettiController.play();
    if (progress.vibrationEnabled) {
      Future.forEach(List.generate(6, (i) => i * 150), (delay) async {
        await Future.delayed(Duration(milliseconds: delay == 0 ? 0 : 150));
        if (mounted && _showingComplete) HapticFeedback.lightImpact();
      });
    }
    _playRewardSounds(_isZen ? 0 : stars);
    _showLevelCompleteDialog(stars, coins, _comboCoins);
  }

  /// A rising note as each star lands, then ticks while the coins count up.
  Future<void> _playRewardSounds(int stars) async {
    final audio = AudioManager.instance;
    await Future.delayed(const Duration(milliseconds: 260));
    for (int i = 0; i < 3; i++) {
      if (!mounted || !_showingComplete) return;
      if (i < stars) audio.playNote(4 + i * 3, volume: 0.7);
      await Future.delayed(const Duration(milliseconds: 220));
    }
    for (int i = 0; i < 6; i++) {
      if (!mounted || !_showingComplete) return;
      audio.playCoin();
      await Future.delayed(const Duration(milliseconds: 110));
    }
  }

  void _onGameOver() {
    if (!mounted || _showingGameOver) return;
    setState(() => _showingGameOver = true);
    _hintTimer?.cancel();
    if (_isCampaign) context.read<ProgressRepository>().breakPerfectStreak();
    if (context.read<ProgressRepository>().vibrationEnabled) {
      HapticFeedback.vibrate();
    }
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) _showGameOverDialog();
    });
  }

  void _onDeadlock() {
    if (!mounted || _showingDeadlock || _showingGameOver || _showingComplete)
      return;
    _levelTimer?.cancel();
    setState(() {
      _showingDeadlock = true;
      _inspectingDeadlock = false;
    });
    if (context.read<ProgressRepository>().vibrationEnabled) {
      HapticFeedback.vibrate();
    }
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) _showDeadlockDialog();
    });
  }

  // ── Combo, twists, hints, undo ──────────────────────────────────────────────

  void _resetCombo() {
    _combo = 0;
    _comboCoins = 0;
    _lastExitAt = null;
    _coinChain = 0;
    _comboPraise = null;
    _comboVisible = false;
    _comboToken++;
  }

  /// How long the combo waits for the next escape. Bonus coins still need the
  /// quicker [AppConstants.comboWindowSeconds].
  static const Duration _comboWindow = Duration(milliseconds: 2500);

  void _endCombo() {
    if (!mounted) return;
    _comboToken++;
    _lastExitAt = null;
    _combo = 0;
    _coinChain = 0;
    _game.gridComponent?.fx.combo = 0;
    setState(() => _comboVisible = false);
  }

  void _onArrowExited(int arrowsInMove) {
    if (!mounted) return;
    final now = DateTime.now();
    final last = _lastExitAt;
    _lastExitAt = now;
    final gap = last == null ? null : now.difference(last);
    _combo = gap != null && gap < _comboWindow ? _combo + 1 : 1;
    final paid = gap != null &&
        gap.inMilliseconds < AppConstants.comboWindowSeconds * 1000;
    _coinChain = paid ? _coinChain + 1 : 0;
    _comboBonus = AppConstants.comboCoinsPerStep * _coinChain.clamp(0, 6);
    _comboCoins += _comboBonus;
    _game.gridComponent?.fx.combo = _combo;

    final audio = AudioManager.instance;
    audio.playNote(_combo - 1);
    final praise = comboPraise(_combo);
    if (praise != null) audio.playStreak();
    if (context.read<ProgressRepository>().vibrationEnabled) {
      if (praise != null) {
        HapticFeedback.heavyImpact();
      } else if (_combo >= 4) {
        HapticFeedback.mediumImpact();
      } else {
        HapticFeedback.lightImpact();
      }
    }

    final token = ++_comboToken;
    setState(() {
      _comboVisible = _combo >= 2;
      // Praise stays up for the escape after it, so it can be read.
      _comboPraise = praise ?? (_combo >= 2 ? comboPraise(_combo - 1) : null);
    });
    Future.delayed(_comboWindow, () {
      if (mounted && token == _comboToken) _endCombo();
    });
  }

  void _onTwistEvent(TwistEvent event) {
    _game.gridComponent?.playTwistEvent(event);
    final vibrate = context.read<ProgressRepository>().vibrationEnabled;
    switch (event.type) {
      case TwistEventType.thawed:
        if (vibrate) HapticFeedback.selectionClick();
        break;
      case TwistEventType.countdownExpired:
        if (vibrate) HapticFeedback.heavyImpact();
        _toast(_isZen
            ? 'A countdown ran out!'
            : 'A countdown ran out. You lost a heart!');
        break;
    }
  }

  void _toast(String text, {Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(text,
            style: GoogleFonts.nunito(
                fontWeight: FontWeight.w800, color: Colors.white)),
        backgroundColor: color ?? AppColors.primary,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        duration: const Duration(seconds: 2),
      ));
  }

  /// Pays for a power-up with coins, or with a rewarded ad when the balance
  /// is too low. Returns true when paid.
  Future<bool> _payForPowerUp(int cost) async {
    final progress = context.read<ProgressRepository>();
    if (await progress.spendCoins(cost)) return true;
    if (!mounted) return false;
    final adManager = context.read<AdManager>();
    if (!adManager.adsEnabled) {
      _toast('Not enough coins (need $cost).', color: const Color(0xFFC0392B));
      return false;
    }
    setState(() => _isGamePaused = true);
    final result = await adManager.showRewardedWithLoader(context);
    if (mounted) setState(() => _isGamePaused = false);
    return result == RewardResult.rewarded;
  }

  Future<void> _useHint() async {
    final gs = _gameState;
    if (gs == null || _busy || _showingComplete || _showingGameOver) return;
    if (gs.arrows.any((a) => a.state == ArrowState.sliding)) return;
    _busy = true;
    try {
      // Find the hint first so nobody pays for "no safe move".
      final preview = gs.requestHint();
      gs.clearHint();
      if (preview == null) {
        _toast('No safe move from here. Try Undo or Restart.',
            color: AppColors.accentOrange);
        return;
      }
      if (!await _payForPowerUp(AppConstants.hintCost)) return;
      if (!mounted) return;
      gs.requestHint();
      _hintTimer?.cancel();
      _hintTimer = Timer(const Duration(seconds: 6), () => gs.clearHint());
    } finally {
      _busy = false;
    }
  }

  Future<void> _useUndo({bool fromDeadlock = false}) async {
    final gs = _gameState;
    if (gs == null || _busy || !gs.canUndo) return;
    _busy = true;
    try {
      if (!await _payForPowerUp(AppConstants.undoCost)) {
        if (fromDeadlock && mounted) _showDeadlockDialog();
        return;
      }
      if (!mounted) return;
      _game.undo();
      gs.clearDeadlock();
      setState(() {
        _showingDeadlock = false;
        _inspectingDeadlock = false;
      });
      if (_totalTime > 0 && _timeRemaining > 0) _startLevelTimer();
    } finally {
      _busy = false;
    }
  }

  // ── Deadlock ────────────────────────────────────────────────────────────────

  Future<void> _showDeadlockDialog() async {
    final action = await showDialog<_DeadlockAction>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _DeadlockDialog(
        level: _level,
        canUndo: _gameState?.canUndo ?? false,
        undoCost: AppConstants.undoCost,
      ),
    );
    if (!mounted) return;
    switch (action) {
      case _DeadlockAction.undo:
        await _useUndo(fromDeadlock: true);
        break;
      case _DeadlockAction.restart:
        await _handleRestart();
        break;
      case _DeadlockAction.inspect:
        setState(() => _inspectingDeadlock = true);
        break;
      case _DeadlockAction.menu:
      case null:
        _goToMenu();
        break;
    }
  }

  Future<void> _handleRestart() async {
    if (!mounted) return;
    _hintTimer?.cancel();
    setState(() {
      _showingGameOver = false;
      _showingComplete = false;
      _showingDeadlock = false;
      _inspectingDeadlock = false;
      _game.resetLevel();
      _lives = AppConstants.maxLives;
      _revivesUsed = 0;
      _resetCombo();
      _resetTimerForLevel();
    });
  }

  Future<void> _showSettingsDialog() async {
    setState(() => _isGamePaused = true);
    final restart = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => const _GameSettingsDialog(),
    );
    if (!mounted) return;
    setState(() => _isGamePaused = false);
    if (restart == true) await _handleRestart();
  }

  // ── Navigation ──────────────────────────────────────────────────────────────

  bool get _isFinalLevel => _level.levelNumber >= LevelRepository.totalLevels;

  /// Goes to the next puzzle for the current mode, after a paced
  /// interstitial (the only place interstitials ever show).
  Future<void> _goNext() async {
    await context
        .read<AdManager>()
        .maybeShowInterstitial(levelNumber: _level.levelNumber);
    if (!mounted) return;
    if (_isDaily || (_isCampaign && _isFinalLevel)) {
      _goToMenu();
      return;
    }
    final next = _isZen
        ? context.read<ProgressRepository>().zenLevel()
        : _level.levelNumber + 1;
    Navigator.pushReplacementNamed(context, '/game',
        arguments: {'level': next, 'mode': _mode});
  }

  /// Returns to the existing main menu instead of stacking a new one.
  void _goToMenu() {
    final nav = Navigator.of(context);
    bool foundMenu = false;
    nav.popUntil((route) {
      if (route.settings.name == '/menu') foundMenu = true;
      return route.settings.name == '/menu' || route.isFirst;
    });
    if (!foundMenu) nav.pushReplacementNamed('/menu');
  }

  // ── Level complete ──────────────────────────────────────────────────────────

  Future<void> _showLevelCompleteDialog(int stars, int coins, int comboCoins,
      {bool canDouble = true}) async {
    final adManager = context.read<AdManager>();
    final progress = context.read<ProgressRepository>();
    final action = await showDialog<_CompleteAction>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Stack(
        children: [
          _LevelCompleteDialog(
            level: _level,
            stars: stars,
            coins: coins,
            comboCoins: comboCoins,
            mode: _mode,
            isFinalLevel: _isFinalLevel,
            perfectStreak: _isCampaign ? progress.perfectStreak : 0,
            dailyStreak: _isDaily ? progress.dailyStreak : 0,
            showDouble: canDouble && adManager.adsEnabled && coins > 0,
          ),
          ..._confettiWidgets(),
        ],
      ),
    );
    if (!mounted) return;
    switch (action) {
      case _CompleteAction.doubleCoins:
        final result = await adManager.showRewardedWithLoader(context);
        if (!mounted) return;
        if (result == RewardResult.rewarded) {
          await progress.addCoins(coins);
          _toast('+$coins bonus coins!', color: AppColors.accentGold);
          await _goNext();
        } else {
          _showLevelCompleteDialog(stars, coins, comboCoins);
        }
        break;
      case _CompleteAction.next:
        await _goNext();
        break;
      case _CompleteAction.menu:
      case null:
        _goToMenu();
        break;
    }
  }

  List<Widget> _confettiWidgets() {
    const colors = [
      Colors.red,
      Colors.blue,
      Colors.green,
      Colors.yellow,
      Colors.pink,
      Colors.purple,
      Colors.orange,
      Colors.teal,
      Colors.cyan,
    ];
    return [
      Align(
        alignment: Alignment.topCenter,
        child: ConfettiWidget(
          confettiController: _confettiController,
          blastDirectionality: BlastDirectionality.explosive,
          emissionFrequency: 0.08,
          numberOfParticles: 10,
          maxBlastForce: 70,
          minBlastForce: 35,
          gravity: 0.18,
          shouldLoop: false,
          colors: colors,
        ),
      ),
      Align(
        alignment: Alignment.bottomLeft,
        child: ConfettiWidget(
          confettiController: _confettiController,
          blastDirection: -pi / 4,
          emissionFrequency: 0.04,
          numberOfParticles: 4,
          maxBlastForce: 80,
          minBlastForce: 40,
          gravity: 0.15,
          shouldLoop: false,
          colors: colors,
        ),
      ),
      Align(
        alignment: Alignment.bottomRight,
        child: ConfettiWidget(
          confettiController: _confettiController,
          blastDirection: -3 * pi / 4,
          emissionFrequency: 0.04,
          numberOfParticles: 4,
          maxBlastForce: 80,
          minBlastForce: 40,
          gravity: 0.15,
          shouldLoop: false,
          colors: colors,
        ),
      ),
    ];
  }

  // ── Game over ───────────────────────────────────────────────────────────────

  bool get _hasTimer {
    if (_isZen) return false;
    final levelType = AppConstants.levelTypeFor(_level.levelNumber);
    return (levelType == LevelType.god && _level.levelNumber > 100) ||
        (levelType == LevelType.boss && _level.levelNumber > 200);
  }

  Future<void> _showGameOverDialog() async {
    int continueTime = 0;
    if (_hasTimer && _gameState != null) {
      final remainingArrows =
          _gameState!.arrows.where((a) => a.state != ArrowState.sliding).length;
      continueTime =
          _calculateContinueDuration(_level.levelNumber, remainingArrows);
    }
    final adManager = context.read<AdManager>();
    final progress = context.read<ProgressRepository>();
    final revivesLeft = AppConstants.maxRevivesPerAttempt - _revivesUsed;

    final action = await showDialog<_GameOverAction>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _GameOverDialog(
        level: _level,
        isTimeout: _isTimeoutState,
        continueTime: continueTime,
        revivesLeft: revivesLeft,
        showAdContinue: adManager.adsEnabled,
        coins: progress.coins,
        coinCost: AppConstants.reviveCoinCost,
      ),
    );
    if (!mounted) return;

    switch (action) {
      case _GameOverAction.continueAd:
        final result = await adManager.showRewardedWithLoader(context);
        if (!mounted) return;
        if (result == RewardResult.rewarded) {
          _applyRevive(continueTime);
        } else {
          _showGameOverDialog();
        }
        break;
      case _GameOverAction.continueCoins:
        if (await progress.spendCoins(AppConstants.reviveCoinCost)) {
          _applyRevive(continueTime);
        } else {
          _toast('Not enough coins.', color: const Color(0xFFC0392B));
          _showGameOverDialog();
        }
        break;
      case _GameOverAction.restart:
        await _handleRestart();
        break;
      case _GameOverAction.menu:
      case null:
        _goToMenu();
        break;
    }
  }

  void _applyRevive(int continueTime) {
    if (!mounted) return;
    _revivesUsed++;
    setState(() {
      _showingGameOver = false;
      if (_isTimeoutState) {
        _timeRemaining = continueTime;
        _isTimeoutState = false;
        _gameState!.resumeFromTimeout();
        _startLevelTimer();
      } else {
        _gameState!.restoreLife();
        _lives = _gameState!.lives;
      }
    });
  }

  @override
  void dispose() {
    _transformationController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _levelTimer?.cancel();
    _hintTimer?.cancel();
    _gameState?.removeListener(_onGameStateChanged);
    // After this frame: confetti in an open dialog still uses it until then.
    final confetti = _confettiController;
    WidgetsBinding.instance.addPostFrameCallback((_) => confetti.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _isAppBackgrounded = true;
    } else if (state == AppLifecycleState.resumed) {
      _isAppBackgrounded = false;
      // The level may still be loading (no _level yet).
      if (!_isLevelReady || _isLoadingLevel) return;
      // Returning from a full-screen ad is not "returning from background".
      final ads = context.read<AdManager>();
      if (ads.isShowingFullscreen || ads.justClosedFullscreen) return;
      // Auto-pause and show settings dialog if returned to an active timed level
      if (_hasTimer &&
          !_showingComplete &&
          !_showingGameOver &&
          !_showingDeadlock &&
          !_isGamePaused) {
        _showSettingsDialog();
      }
    }
  }

  int _calculateLevelTimerDuration(int levelNum, int totalArrows) {
    final type = AppConstants.levelTypeFor(levelNum);
    if (type == LevelType.god && levelNum > 100) {
      final baseSeconds =
          (45.0 - (levelNum - 100) * (20.0 / 400.0)).clamp(25.0, 45.0);
      final secondsPerArrow =
          (2.5 - (levelNum - 100) * (1.0 / 400.0)).clamp(1.5, 2.5);
      return (baseSeconds + secondsPerArrow * totalArrows).round();
    } else if (type == LevelType.boss && levelNum > 200) {
      final baseSeconds =
          (40.0 - (levelNum - 200) * (20.0 / 300.0)).clamp(20.0, 40.0);
      final secondsPerArrow =
          (2.2 - (levelNum - 200) * (0.8 / 300.0)).clamp(1.4, 2.2);
      return (baseSeconds + secondsPerArrow * totalArrows).round();
    }
    return 0;
  }

  int _calculateContinueDuration(int levelNum, int remainingArrows) {
    final type = AppConstants.levelTypeFor(levelNum);
    if (type == LevelType.god) {
      final secondsPerArrow =
          (2.2 - (levelNum - 100) * (0.7 / 400.0)).clamp(1.5, 2.2);
      return (20.0 + secondsPerArrow * remainingArrows).round();
    } else if (type == LevelType.boss) {
      final secondsPerArrow =
          (2.0 - (levelNum - 200) * (0.6 / 300.0)).clamp(1.4, 2.0);
      return (15.0 + secondsPerArrow * remainingArrows).round();
    }
    return 45;
  }

  void _resetTimerForLevel() {
    _levelTimer?.cancel();
    _isTimeoutState = false;

    if (_hasTimer) {
      _totalTime = _calculateLevelTimerDuration(
          _level.levelNumber, _level.arrows.length);
      _timeRemaining = _totalTime;
      _startLevelTimer();
    } else {
      _totalTime = 0;
      _timeRemaining = 0;
    }
  }

  void _startLevelTimer() {
    _levelTimer?.cancel();
    _levelTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      // Pause if game state is not active, completed, gameover, paused or backgrounded
      if (_showingComplete ||
          _showingGameOver ||
          _isLoadingLevel ||
          !_isLevelReady ||
          _isGamePaused ||
          _showingDeadlock ||
          _isAppBackgrounded ||
          context.read<AdManager>().isShowingFullscreen) {
        return;
      }

      setState(() {
        if (_timeRemaining > 0) {
          _timeRemaining--;
          if (_timeRemaining == 0) {
            timer.cancel();
            _onTimeOut();
          }
        }
      });
    });
  }

  void _onTimeOut() {
    if (!mounted || _showingGameOver) return;
    setState(() {
      _isTimeoutState = true;
    });
    _gameState?.forceGameOver();
  }

  @override
  Widget build(BuildContext context) {
    // Show a premium loading screen while the level is being generated
    // in the background isolate — no freeze, no blank screen.
    if (_isLoadingLevel || !_isLevelReady) {
      final args =
          ModalRoute.of(context)?.settings.arguments as Map<String, dynamic>?;
      final levelNum = args?['level'] as int? ?? 1;
      return _LevelLoadingScreen(levelNumber: levelNum);
    }

    // Timed spinners wait while a dialog or ad covers the board.
    _gameState!.clockPaused = _isGamePaused ||
        _showingDeadlock ||
        _inspectingDeadlock ||
        _isAppBackgrounded;

    final effects = context.watch<ProgressRepository>().effectsEnabled &&
        !MediaQuery.disableAnimationsOf(context);
    _game.gridComponent?.fx.enabled = effects;

    final levelType = AppConstants.levelTypeFor(_level.levelNumber);

    // Calculate level progress
    final totalArrows = _level.arrows.length;
    final activeArrows =
        _gameState?.arrows.where((a) => a.state != ArrowState.sliding).length ??
            totalArrows;
    final clearedArrows = totalArrows - activeArrows;
    final progressVal =
        totalArrows > 0 ? (clearedArrows / totalArrows).clamp(0.0, 1.0) : 0.0;

    return Scaffold(
      body: Container(
        // Flat colour, so the board's edge fades blend in exactly.
        color: AppColors.background,
        child: SafeArea(
          child: Column(
            children: [
              // ── Top Bar ─────────────────────────────────────────────────
              _TopBar(
                level: _level,
                levelType: levelType,
                lives: _lives,
                progress: progressVal,
                mode: _mode,
                perfectStreak: _isCampaign
                    ? context.watch<ProgressRepository>().perfectStreak
                    : 0,
                onBack: () {
                  if (Navigator.canPop(context)) {
                    Navigator.pop(context);
                  } else {
                    Navigator.pushReplacementNamed(context, '/menu');
                  }
                },
                onSettings: _showSettingsDialog,
              ),

              if (_totalTime > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _TimerDisplay(
                    timeRemaining: _timeRemaining,
                    totalTime: _totalTime,
                    levelType: levelType,
                  ),
                ),

              // ── Game Canvas ──────────────────────────────────────────────
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    // Measure the real screen area BEFORE entering InteractiveViewer.
                    // InteractiveViewer gives unbounded constraints to its children,
                    // so LayoutBuilder must be OUTSIDE to get finite values.
                    // Use the full available rect — Flame's _calcLayout already
                    // handles non-square grids by fitting activeCols × activeRows.
                    final boardW = constraints.maxWidth;
                    final boardH = constraints.maxHeight;
                    final fadeH = boardH * 0.10;
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        // Canvas — fills the Expanded bounds, clipped hard
                        Positioned.fill(
                          child: ClipRect(
                            child: InteractiveViewer(
                              transformationController:
                                  _transformationController,
                              minScale: 0.8,
                              maxScale: 4.0,
                              boundaryMargin: const EdgeInsets.all(180),
                              clipBehavior: Clip.none,
                              child: Center(
                                child: SizedBox(
                                  width: boardW,
                                  height: boardH,
                                  child: GameWidget(game: _game),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (effects)
                          Positioned.fill(
                              child:
                                  ComboGlow(combo: _comboVisible ? _combo : 0)),
                        // Top fade — fixed overlay, non-interactive
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            child: Container(
                              height: fadeH,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    AppColors.background,
                                    AppColors.background.withValues(alpha: 0),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        // Bottom fade — fixed overlay, non-interactive
                        Positioned(
                          bottom: 0,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            child: Container(
                              height: fadeH,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  colors: [
                                    AppColors.background,
                                    AppColors.background.withValues(alpha: 0),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        // Combo popup
                        Positioned(
                          top: 0,
                          child: IgnorePointer(
                            child: AnimatedOpacity(
                              opacity: _comboVisible ? 1 : 0,
                              duration: const Duration(milliseconds: 180),
                              child: _combo < 2
                                  ? const SizedBox.shrink()
                                  : ComboMeter(
                                      combo: _combo,
                                      bonus: _comboBonus,
                                      praise: _comboPraise,
                                      window: _comboWindow,
                                    ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),

              // ── Power-ups + twist legend ─────────────────────────────────
              _ActionBar(
                gameState: _gameState!,
                coins: context.watch<ProgressRepository>().coins,
                onHint: _useHint,
                onUndo: () => _useUndo(),
                onTwistInfo: _showTwistIntro,
              ),

              // Gap so taps near the bottom of the board can't hit the ad.
              const SizedBox(height: 10),

              // ── Banner Ad (anchored adaptive) ────────────────────────────
              const Center(
                child: UnifiedBannerAd(
                  admobUnitId: AppConstants.admobBannerUnitId,
                  unityPlacementId: AppConstants.unityBannerAdId,
                ),
              ),
            ],
          ),
        ),
      ),
      floatingActionButton: _inspectingDeadlock
          ? FloatingActionButton.extended(
              onPressed: () {
                AudioManager.instance.playClick();
                setState(() {
                  _inspectingDeadlock = false;
                });
                _showDeadlockDialog();
              },
              backgroundColor: AppColors.primary,
              icon: const Icon(LucideIcons.menu, color: Colors.white),
              label: Text(
                'Deadlock Options',
                style: GoogleFonts.nunito(
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
            )
          : null,
    );
  }

  bool get _isLevelReady => _gameState != null;

  void _showTutorialDialogIfNeeded(int levelNum) {
    if (levelNum == 1) {
      _showTutorialDialog(
        title: 'How to Play',
        description:
            'Arrows slide in the direction they point. Tap an arrow to make it escape the grid! Arrows cannot pass through other arrows, so plan their escape order carefully.',
        icon: LucideIcons.playCircle,
        iconColor: const Color(0xFF4CAF50),
        animationWidget: _buildNormalArrowAnimation(),
        stepText: '1/3',
      );
    } else if (levelNum == 2) {
      _showTutorialDialog(
        title: 'Color Paired Arrows',
        description:
            'Arrows with matching colors are paired together! Tap on either arrow in the pair, and both will slide out together simultaneously. Make sure both exit paths are clear!',
        icon: LucideIcons.coins,
        iconColor: const Color(0xFFFF2D55),
        animationWidget: _buildColorLockAnimation(),
        stepText: '2/3',
      );
    } else if (levelNum == 3) {
      _showTutorialDialog(
        title: 'Deflector Dots',
        description:
            'Gold deflector dots change the direction of exiting arrows! Trace the exit path through the deflector dots to make sure the arrow escapes successfully.',
        icon: LucideIcons.rotateCw,
        iconColor: const Color(0xFFFFAA00),
        animationWidget: _buildDeflectorAnimation(),
        stepText: '3/3',
      );
    } else if (levelNum == 501) {
      _showTutorialDialog(
        title: 'Shell Arrows & Locks',
        description:
            'Hollow outline arrows belong to colored shell groups! Locked arrows have a number box in their center indicating how many group arrows must exit first.\n\nClear the free group arrows to open the lock and set it free!',
        icon: LucideIcons.lock,
        iconColor: AppColors.getGroupColor(20),
        animationWidget: _buildShellTutorialAnimation(),
        stepText: 'SHELL',
      );
    }

    // First time a level-1001+ twist appears: explain it (one dialog each).
    _showUnseenTwistIntros();

    // Check for one-time 40x40 grid warning dialog
    final progressRepo = context.read<ProgressRepository>();
    if (_level.gridSize >= 40 && !progressRepo.hasSeen40x40Warning) {
      progressRepo.setHasSeen40x40Warning(true);
      _show40x40WarningDialog();
    }

    // If the arrows are very small, show a snackbar warning to zoom in/out (one-time only)
    if (_level.gridSize >= 25 && !progressRepo.hasSeenZoomHint) {
      progressRepo.setHasSeenZoomHint(true);
      Future.delayed(const Duration(milliseconds: 1500), () {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Row(
              children: [
                const Icon(Icons.zoom_in, color: Colors.white, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Pinch to zoom in or out to see small arrows easily!',
                    style: GoogleFonts.nunito(
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
            backgroundColor: AppColors.primary,
            behavior: SnackBarBehavior.floating,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            duration: const Duration(seconds: 4),
          ),
        );
      });
    }
  }

  Future<void> _showUnseenTwistIntros() async {
    final progress = context.read<ProgressRepository>();
    final present = <ArrowTwist>{
      for (final a in _level.arrows)
        if (a.twist != ArrowTwist.none) a.twist
    };
    for (final t in ArrowTwist.values) {
      if (!present.contains(t) || progress.hasSeenTwist(t.name)) continue;
      await progress.markTwistSeen(t.name);
      if (!mounted) return;
      await _showTwistIntro(t, isNew: true);
      if (!mounted) return;
    }
  }

  /// Explains a twist with a live preview of how the arrow looks.
  Future<void> _showTwistIntro(ArrowTwist twist, {bool isNew = false}) async {
    final wasPaused = _isGamePaused;
    setState(() => _isGamePaused = true);
    await showDialog<void>(
      context: context,
      barrierDismissible: !isNew,
      builder: (ctx) => _TwistIntroDialog(twist: twist, isNew: isNew),
    );
    if (mounted) setState(() => _isGamePaused = wasPaused);
  }

  void _show40x40WarningDialog() {
    setState(() => _isGamePaused = true);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return Dialog(
          backgroundColor: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.surfaceLight, width: 3),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.15),
                  blurRadius: 32,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.accentOrange.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(LucideIcons.alertTriangle,
                      color: AppColors.accentOrange, size: 28),
                ),
                const SizedBox(height: 16),
                Text(
                  'Massive Grid Alert!',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.nunito(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'You are about to play a massive 40×40 level! On grids of this size, deadlocks (where all remaining arrows are blocked) are very common.\n\nBe extremely careful about your tap order. If you get stuck, look out for the Deadlock dialog to restart!',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.nunito(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 24),
                GestureDetector(
                  onTap: () {
                    AudioManager.instance.playClick();
                    Navigator.pop(context);
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.25),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        'Got It!',
                        style: GoogleFonts.nunito(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ).then((_) {
      if (mounted) {
        setState(() => _isGamePaused = false);
      }
    });
  }

  void _showTutorialDialog({
    required String title,
    required String description,
    required IconData icon,
    required Color iconColor,
    required Widget animationWidget,
    required String stepText,
  }) {
    setState(() => _isGamePaused = true);
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return Dialog(
          backgroundColor: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(
                  color: iconColor.withValues(alpha: 0.25), width: 2),
              boxShadow: [
                BoxShadow(
                  color: iconColor.withValues(alpha: 0.15),
                  blurRadius: 36,
                  spreadRadius: 4,
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Tutorial Step Badge
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                        color: iconColor.withValues(alpha: 0.3), width: 1),
                  ),
                  child: Text(
                    'TUTORIAL STEP $stepText',
                    style: GoogleFonts.nunito(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: iconColor,
                      letterSpacing: 1.5,
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // Pulsing Icon
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: iconColor.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, color: iconColor, size: 28),
                ).animate(onPlay: (c) => c.repeat(reverse: true)).scale(
                    begin: const Offset(0.92, 0.92),
                    end: const Offset(1.08, 1.08),
                    duration: 1000.ms,
                    curve: Curves.easeInOut),
                const SizedBox(height: 16),

                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.nunito(
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: GoogleFonts.nunito(
                    fontSize: 14,
                    color: AppColors.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),
                animationWidget,
                const SizedBox(height: 24),
                GestureDetector(
                  onTap: () {
                    AudioManager.instance.playClick();
                    Navigator.pop(context);
                  },
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    decoration: BoxDecoration(
                      gradient: AppColors.primaryGradient,
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: AppColors.primary.withValues(alpha: 0.25),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Center(
                      child: Text(
                        'Start Tutorial',
                        style: GoogleFonts.nunito(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          )
              .animate()
              .scale(
                  begin: const Offset(0.9, 0.9),
                  end: const Offset(1.0, 1.0),
                  duration: 320.ms,
                  curve: Curves.easeOutBack)
              .fade(duration: 250.ms),
        );
      },
    ).then((_) {
      if (mounted) {
        setState(() => _isGamePaused = false);
      }
    });
  }

  Widget _buildNormalArrowAnimation() {
    return Container(
      height: 100,
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.surfaceLight, width: 1),
      ),
      child: Center(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.primary, width: 1.5),
              ),
              child: Icon(Icons.arrow_forward_rounded,
                  color: AppColors.primary, size: 20),
            )
                .animate(onPlay: (c) => c.repeat())
                .scale(
                    begin: const Offset(0.9, 0.9),
                    end: const Offset(1.03, 1.03),
                    duration: 800.ms,
                    curve: Curves.easeInOut)
                .slideX(begin: 0, end: 1.5, delay: 1000.ms, duration: 600.ms)
                .fadeOut(delay: 1000.ms, duration: 200.ms),
            Positioned(
              right: 80,
              bottom: 15,
              child: Icon(
                Icons.touch_app_rounded,
                color: AppColors.textPrimary.withValues(alpha: 0.8),
                size: 24,
              )
                  .animate(onPlay: (c) => c.repeat())
                  .hide()
                  .fadeIn(delay: 400.ms, duration: 200.ms)
                  .scale(
                      begin: const Offset(1.2, 1.2),
                      end: const Offset(0.9, 0.9),
                      delay: 400.ms,
                      duration: 400.ms,
                      curve: Curves.easeOutBack)
                  .fadeOut(delay: 800.ms, duration: 200.ms),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildColorLockAnimation() {
    // Color-pair tutorial: show two arrows in DIFFERENT colors so players
    // understand that "matching colors = paired". Arrow 1 exits upward
    // (coral/red), Arrow 2 exits rightward (cyan/teal) — both at the same time.
    final Color color1 = AppColors.getGroupColor(0); // group 0 pair color
    final Color color2 = AppColors.getGroupColor(1); // group 1 pair color
    return Container(
      height: 110,
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.surfaceLight, width: 1),
      ),
      child: Center(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // ── Arrow 1 (color1, exits UP) ──────────────────────────────
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: color1.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: color1, width: 2),
                      ),
                      child: Icon(Icons.arrow_upward_rounded,
                          color: color1, size: 20),
                    )
                        .animate(onPlay: (c) => c.repeat())
                        .scale(
                            begin: const Offset(0.9, 0.9),
                            end: const Offset(1.05, 1.05),
                            duration: 700.ms,
                            curve: Curves.easeInOut)
                        .slideY(
                            begin: 0,
                            end: -1.4,
                            delay: 900.ms,
                            duration: 550.ms)
                        .fadeOut(delay: 1000.ms, duration: 200.ms),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: color1.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('PAIR',
                          style: TextStyle(
                              fontSize: 9,
                              color: color1,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1)),
                    ),
                  ],
                ),

                const SizedBox(width: 36),

                // ── A small link indicator ───────────────────────────────────
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.link_rounded,
                        color: Color(0xFF888888), size: 18),
                  ],
                ),

                const SizedBox(width: 36),

                // ── Arrow 2 (color2, exits RIGHT) ────────────────────────────
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: color2.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: color2, width: 2),
                      ),
                      child: Icon(Icons.arrow_forward_rounded,
                          color: color2, size: 20),
                    )
                        .animate(onPlay: (c) => c.repeat())
                        .scale(
                            begin: const Offset(0.9, 0.9),
                            end: const Offset(1.05, 1.05),
                            duration: 700.ms,
                            curve: Curves.easeInOut)
                        .slideX(
                            begin: 0, end: 1.4, delay: 900.ms, duration: 550.ms)
                        .fadeOut(delay: 1000.ms, duration: 200.ms),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: color2.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('PAIR',
                          style: TextStyle(
                              fontSize: 9,
                              color: color2,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1)),
                    ),
                  ],
                ),
              ],
            ),
            // Tap hint — appears briefly then fades
            Positioned(
              bottom: 10,
              child: Icon(
                Icons.touch_app_rounded,
                color: AppColors.textPrimary.withValues(alpha: 0.7),
                size: 22,
              )
                  .animate(onPlay: (c) => c.repeat())
                  .hide()
                  .fadeIn(delay: 300.ms, duration: 200.ms)
                  .scale(
                      begin: const Offset(1.2, 1.2),
                      end: const Offset(0.9, 0.9),
                      delay: 300.ms,
                      duration: 400.ms,
                      curve: Curves.easeOutBack)
                  .fadeOut(delay: 750.ms, duration: 200.ms),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeflectorAnimation() {
    return Container(
      height: 100,
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.surfaceLight, width: 1),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: const Color(0xFFFFAA00),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFFFFAA00).withValues(alpha: 0.3),
                  blurRadius: 8,
                ),
              ],
            ),
            child: const Center(
              child: Icon(
                Icons.arrow_upward_rounded,
                color: Colors.white,
                size: 16,
              ),
            ),
          )
              .animate(onPlay: (c) => c.repeat())
              .scale(
                  begin: const Offset(1, 1),
                  end: const Offset(1.15, 1.15),
                  delay: 600.ms,
                  duration: 200.ms,
                  curve: Curves.easeOutBack)
              .then(duration: 200.ms)
              .scale(
                  begin: const Offset(1.15, 1.15),
                  end: const Offset(1, 1),
                  duration: 200.ms),
          Positioned(
            child: Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: AppColors.accent,
                shape: BoxShape.circle,
              ),
            ).animate(onPlay: (c) => c.repeat()).custom(
                  duration: 1.2.seconds,
                  builder: (context, val, child) {
                    double dx = 0;
                    double dy = 0;
                    if (val < 0.5) {
                      dx = 60 * (1 - val * 2);
                      dy = 0;
                    } else {
                      dx = 0;
                      dy = -60 * ((val - 0.5) * 2);
                    }
                    return Transform.translate(
                      offset: Offset(dx, dy),
                      child: child,
                    );
                  },
                ),
          ),
        ],
      ),
    );
  }

  Widget _buildShellTutorialAnimation() {
    final Color shellColor = AppColors.getGroupColor(20);
    return Container(
      height: 120,
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.surfaceLight, width: 1),
      ),
      child: Center(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // ── Arrow 1: Free Shell Arrow (exits UP first) ───────────────
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: shellColor, width: 2.5),
                        boxShadow: [
                          BoxShadow(
                            color: shellColor.withValues(alpha: 0.25),
                            blurRadius: 6,
                          ),
                        ],
                      ),
                      child: Icon(Icons.arrow_upward_rounded,
                          color: shellColor, size: 22),
                    )
                        .animate(onPlay: (c) => c.repeat())
                        .scale(
                            begin: const Offset(0.9, 0.9),
                            end: const Offset(1.05, 1.05),
                            duration: 600.ms,
                            curve: Curves.easeInOut)
                        .slideY(
                            begin: 0,
                            end: -1.5,
                            delay: 800.ms,
                            duration: 500.ms)
                        .fadeOut(delay: 900.ms, duration: 200.ms),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: shellColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('1. FREE SHELL',
                          style: TextStyle(
                              fontSize: 9,
                              color: shellColor,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5)),
                    ),
                  ],
                ),

                const SizedBox(width: 32),

                // ── Arrow icon / Flow Indicator ─────────────────────────────
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  color: AppColors.textSecondary.withValues(alpha: 0.5),
                  size: 14,
                ),

                const SizedBox(width: 32),

                // ── Arrow 2: Locked Shell Arrow (Badge in center, unlocks) ──
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Stack(
                      alignment: Alignment.center,
                      children: [
                        // Hollow Outline Arrow body
                        Container(
                          width: 50,
                          height: 36,
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: shellColor, width: 2.5),
                            boxShadow: [
                              BoxShadow(
                                color: shellColor.withValues(alpha: 0.25),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 3),
                          child: Icon(Icons.arrow_forward_rounded,
                              color: shellColor, size: 18),
                        ),
                        // Padlock Token in the CENTER of the arrow
                        SizedBox(
                          width: 26,
                          height: 26,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              // Top Shackle
                              Positioned(
                                top: 1,
                                child: Container(
                                  width: 12,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    border: Border.all(
                                        color: shellColor, width: 1.8),
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(6),
                                    ),
                                  ),
                                ),
                              ),
                              // Bottom Body
                              Positioned(
                                bottom: 1,
                                child: Container(
                                  width: 20,
                                  height: 15,
                                  decoration: BoxDecoration(
                                    color: shellColor,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                        color: Colors.white, width: 1.2),
                                    boxShadow: [
                                      BoxShadow(
                                        color:
                                            Colors.black.withValues(alpha: 0.2),
                                        blurRadius: 2,
                                        offset: const Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                  child: const Center(
                                    child: Text(
                                      '1',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w900,
                                        height: 1.0,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                            .animate(onPlay: (c) => c.repeat())
                            .scale(
                                begin: const Offset(1, 1),
                                end: const Offset(1.2, 1.2),
                                delay: 800.ms,
                                duration: 250.ms,
                                curve: Curves.easeOutBack)
                            .fadeOut(delay: 1100.ms, duration: 200.ms),
                      ],
                    )
                        .animate(onPlay: (c) => c.repeat())
                        .slideX(
                            begin: 0,
                            end: 1.5,
                            delay: 1400.ms,
                            duration: 500.ms)
                        .fadeOut(delay: 1500.ms, duration: 200.ms),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: shellColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text('2. UNLOCKS',
                          style: TextStyle(
                              fontSize: 9,
                              color: shellColor,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.5)),
                    ),
                  ],
                ),
              ],
            ),

            // Animated Tap indicator
            Positioned(
              bottom: 8,
              left: 72,
              child: Icon(
                Icons.touch_app_rounded,
                color: AppColors.textPrimary.withValues(alpha: 0.8),
                size: 22,
              )
                  .animate(onPlay: (c) => c.repeat())
                  .hide()
                  .fadeIn(delay: 200.ms, duration: 200.ms)
                  .scale(
                      begin: const Offset(1.2, 1.2),
                      end: const Offset(0.9, 0.9),
                      delay: 200.ms,
                      duration: 350.ms,
                      curve: Curves.easeOutBack)
                  .fadeOut(delay: 600.ms, duration: 200.ms),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Timer Display ────────────────────────────────────────────────────────────

class _TimerDisplay extends StatelessWidget {
  final int timeRemaining;
  final int totalTime;
  final LevelType levelType;

  const _TimerDisplay({
    required this.timeRemaining,
    required this.totalTime,
    required this.levelType,
  });

  String _formatTime(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final isLowTime = timeRemaining <= 15 || timeRemaining <= totalTime * 0.15;
    final progress = (timeRemaining / totalTime).clamp(0.0, 1.0);

    final color = isLowTime
        ? const Color(0xFFCC2200) // Vibrant red/orange warning
        : (levelType == LevelType.god ? AppColors.god : AppColors.boss);

    Widget content = Container(
      width: 140,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isLowTime ? const Color(0xFFCC2200) : AppColors.surfaceLight,
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: color.withValues(alpha: isLowTime ? 0.3 : 0.1),
            blurRadius: isLowTime ? 8 : 4,
            spreadRadius: isLowTime ? 1 : 0,
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                LucideIcons.hourglass,
                color: color,
                size: 16,
              ),
              const SizedBox(width: 6),
              Text(
                _formatTime(timeRemaining),
                style: GoogleFonts.nunito(
                  fontSize: 14,
                  fontWeight: FontWeight.w900,
                  color: color,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: SizedBox(
              height: 3,
              child: LinearProgressIndicator(
                value: progress,
                backgroundColor: AppColors.surfaceLight.withValues(alpha: 0.3),
                valueColor: AlwaysStoppedAnimation<Color>(color),
              ),
            ),
          ),
        ],
      ),
    );

    if (isLowTime) {
      content = content
          .animate(
            onPlay: (controller) => controller.repeat(reverse: true),
          )
          .scaleXY(
              begin: 0.96,
              end: 1.04,
              duration: 400.ms,
              curve: Curves.easeInOut);
    }

    return content;
  }
}

// ── Top Bar ─────────────────────────────────────────────────────────────────

class _TopBar extends StatelessWidget {
  final LevelModel level;
  final LevelType levelType;
  final int lives;
  final double progress;
  final VoidCallback onBack;
  final VoidCallback onSettings;
  final String mode;
  final int perfectStreak;

  const _TopBar({
    required this.level,
    required this.levelType,
    required this.lives,
    required this.progress,
    required this.onBack,
    required this.onSettings,
    this.mode = 'campaign',
    this.perfectStreak = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 115,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Left Side (Back Button aligned left)
          Align(
            alignment: Alignment.centerLeft,
            child: GestureDetector(
              onTap: () {
                AudioManager.instance.playClick();
                onBack();
              },
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(LucideIcons.arrowLeft,
                    color: AppColors.textPrimary, size: 18),
              ),
            ),
          ),

          // Center Side (Level Label, Progress Bar & Lives, perfectly centered)
          Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (levelType.isSpecial)
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: (levelType == LevelType.god
                                ? AppColors.god
                                : AppColors.boss)
                            .withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            levelType == LevelType.god
                                ? LucideIcons.flame
                                : LucideIcons.zap,
                            color: levelType == LevelType.god
                                ? AppColors.god
                                : AppColors.boss,
                            size: 10,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            levelType.label.toUpperCase(),
                            style: GoogleFonts.nunito(
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              color: levelType == LevelType.god
                                  ? AppColors.god
                                  : AppColors.boss,
                              letterSpacing: 1.0,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (mode != 'campaign')
                  Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      mode == 'daily' ? 'DAILY PUZZLE' : 'ZEN · NO HEARTS',
                      style: GoogleFonts.nunito(
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        color: AppColors.primary,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    perfectStreak >= 2
                        ? 'Level ${level.levelNumber}  🔥$perfectStreak'
                        : 'Level ${level.levelNumber}',
                    style: GoogleFonts.nunito(
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(height: 5),
                // Level progress bar with horizontal wavy liquid animation (width adjusted to 130, height to 10.0)
                WavyProgressBar(
                  progress: progress,
                  width: 130,
                  height: 10.0,
                ),
                const SizedBox(height: 6),
                // Lives bar centered below the progress bar (none in Zen)
                if (mode != 'zen')
                  LivesBar(lives: lives, maxLives: AppConstants.maxLives),
              ],
            ),
          ),

          // Right Side (Settings Button aligned right)
          Align(
            alignment: Alignment.centerRight,
            child: GestureDetector(
              onTap: () {
                AudioManager.instance.playClick();
                onSettings();
              },
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.surfaceLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(LucideIcons.settings,
                    color: AppColors.textPrimary, size: 18),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Dialog results ────────────────────────────────────────────────────────────

enum _CompleteAction { next, doubleCoins, menu }

enum _GameOverAction { continueAd, continueCoins, restart, menu }

enum _DeadlockAction { undo, restart, inspect, menu }

Widget _dialogShell({required Widget child}) => Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(26),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: AppColors.surfaceLight, width: 3),
          boxShadow: [
            BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.15),
                blurRadius: 32),
          ],
        ),
        child: child,
      ),
    );

Widget _menuTextButton(
        BuildContext context, String label, VoidCallback onTap) =>
    TextButton(
      onPressed: () {
        AudioManager.instance.playClick();
        onTap();
      },
      child: Text(label,
          style: GoogleFonts.nunito(color: AppColors.textSecondary)),
    );

// ── Level Complete Dialog ─────────────────────────────────────────────────────

class _LevelCompleteDialog extends StatelessWidget {
  final LevelModel level;
  final int stars;
  final int coins;
  final int comboCoins;
  final String mode;
  final bool isFinalLevel;
  final int perfectStreak;
  final int dailyStreak;
  final bool showDouble;

  const _LevelCompleteDialog({
    required this.level,
    required this.stars,
    required this.coins,
    required this.comboCoins,
    required this.mode,
    required this.isFinalLevel,
    required this.perfectStreak,
    required this.dailyStreak,
    required this.showDouble,
  });

  @override
  Widget build(BuildContext context) {
    final isDaily = mode == 'daily';
    final isZen = mode == 'zen';
    final showFinal = mode == 'campaign' && isFinalLevel;

    return _dialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isDaily ? LucideIcons.calendarCheck : LucideIcons.partyPopper,
            color: AppColors.primary,
            size: 52,
          ).animate().scale(
              begin: const Offset(0, 0),
              end: const Offset(1, 1),
              duration: 400.ms,
              curve: Curves.elasticOut),
          const SizedBox(height: 12),
          Text(
              isDaily
                  ? 'Daily Puzzle Solved!'
                  : isZen
                      ? 'Nicely Done!'
                      : 'Level Complete!',
              textAlign: TextAlign.center,
              style: GoogleFonts.nunito(
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary)),
          const SizedBox(height: 16),

          if (!isZen)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                  3,
                  (i) => Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Icon(
                          i < stars
                              ? Icons.star_rounded
                              : Icons.star_border_rounded,
                          color: i < stars
                              ? const Color(0xFFE2B93C)
                              : AppColors.surfaceLight,
                          size: 38,
                        ),
                      )
                          .animate(delay: Duration(milliseconds: 260 + i * 220))
                          .scale(
                              begin: const Offset(0, 0),
                              end: const Offset(1, 1),
                              curve: Curves.elasticOut)),
            ),
          const SizedBox(height: 16),

          // Coins earned
          Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 24),
            decoration: BoxDecoration(
              color: AppColors.accentGold.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                  color: AppColors.accentGold.withValues(alpha: 0.3)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.coins,
                        color: Color(0xFFE2B93C), size: 22),
                    const SizedBox(width: 8),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: const Duration(milliseconds: 1600),
                      // Counts up once the stars have landed.
                      curve: const Interval(0.55, 1, curve: Curves.easeOut),
                      builder: (_, t, __) => Text(
                          '+${((coins + comboCoins) * t).round()}',
                          style: GoogleFonts.nunito(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: AppColors.accentGold)),
                    ),
                  ],
                ),
                if (comboCoins > 0)
                  Text('includes +$comboCoins combo bonus',
                      style: GoogleFonts.nunito(
                          fontSize: 12, color: AppColors.textSecondary)),
              ],
            ),
          ),

          if (perfectStreak >= 2 || dailyStreak >= 2) ...[
            const SizedBox(height: 10),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(LucideIcons.flame, color: AppColors.streakFire, size: 18),
                const SizedBox(width: 6),
                Text(
                  dailyStreak >= 2
                      ? '$dailyStreak-day daily streak'
                      : 'No-mistake streak: $perfectStreak',
                  style: GoogleFonts.nunito(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary),
                ),
              ],
            ),
          ],
          const SizedBox(height: 22),

          if (showFinal) ...[
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.accentGold.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                    color: AppColors.accentGold.withValues(alpha: 0.4),
                    width: 1.5),
              ),
              child: Column(
                children: [
                  Icon(LucideIcons.trophy,
                          color: AppColors.accentGold, size: 32)
                      .animate(onPlay: (c) => c.repeat())
                      .scale(
                          begin: const Offset(0.9, 0.9),
                          end: const Offset(1.1, 1.1),
                          duration: 1.seconds,
                          curve: Curves.easeInOut),
                  const SizedBox(height: 10),
                  Text('You Finished Every Level!',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.nunito(
                          fontSize: 16,
                          fontWeight: FontWeight.w900,
                          color: AppColors.accentGold)),
                  const SizedBox(height: 6),
                  Text(
                    'All ${LevelRepository.totalLevels} levels cleared. Try the Daily Puzzle and Zen mode while new levels are on the way!',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.nunito(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                        height: 1.3),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
          ] else ...[
            _DialogButton(
              label: isDaily ? 'Done' : 'Next Level',
              icon: isDaily ? Icons.check_rounded : Icons.play_arrow_rounded,
              gradient: AppColors.primaryGradient,
              onTap: () => Navigator.pop(context, _CompleteAction.next),
            ),
            const SizedBox(height: 10),
          ],

          if (showDouble) ...[
            _DialogButton(
              label: 'Watch Ad: Double Coins',
              icon: LucideIcons.clapperboard,
              gradient: AppColors.secondaryGradient,
              textColor: AppColors.textPrimary,
              iconColor: AppColors.textPrimary,
              onTap: () => Navigator.pop(context, _CompleteAction.doubleCoins),
            ),
            const SizedBox(height: 10),
          ],

          _menuTextButton(context, 'Back to Menu',
              () => Navigator.pop(context, _CompleteAction.menu)),
        ],
      ),
    );
  }
}

// ── Game Over Dialog ──────────────────────────────────────────────────────────

class _GameOverDialog extends StatelessWidget {
  final LevelModel level;
  final bool isTimeout;
  final int continueTime;
  final int revivesLeft;
  final bool showAdContinue;
  final int coins;
  final int coinCost;

  const _GameOverDialog({
    required this.level,
    this.isTimeout = false,
    this.continueTime = 0,
    required this.revivesLeft,
    required this.showAdContinue,
    required this.coins,
    required this.coinCost,
  });

  @override
  Widget build(BuildContext context) {
    final canRevive = revivesLeft > 0;
    final reward = isTimeout ? '+$continueTime seconds' : '1 more heart';

    return _dialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            isTimeout ? LucideIcons.hourglass : LucideIcons.heartOff,
            color: AppColors.heartRed,
            size: 52,
          ).animate().shake(duration: 500.ms),
          const SizedBox(height: 12),
          Text(isTimeout ? 'Out of Time!' : 'Out of Lives!',
              style: GoogleFonts.nunito(
                  fontSize: 26,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary)),
          const SizedBox(height: 10),
          Text(
            canRevive
                ? 'Continue with $reward ($revivesLeft ${revivesLeft == 1 ? 'continue' : 'continues'} left).'
                : 'No continues left for this attempt.',
            textAlign: TextAlign.center,
            style: GoogleFonts.nunito(
                fontSize: 13, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 22),
          if (canRevive && showAdContinue) ...[
            _DialogButton(
              label: 'Watch Ad: $reward',
              icon: LucideIcons.clapperboard,
              gradient: AppColors.successGradient,
              onTap: () => Navigator.pop(context, _GameOverAction.continueAd),
            ),
            const SizedBox(height: 10),
          ],
          if (canRevive) ...[
            Opacity(
              opacity: coins >= coinCost ? 1 : 0.45,
              child: _DialogButton(
                label: 'Use $coinCost coins (you have $coins)',
                icon: LucideIcons.coins,
                gradient: AppColors.secondaryGradient,
                textColor: AppColors.textPrimary,
                iconColor: AppColors.accentGold,
                onTap: () {
                  if (coins >= coinCost) {
                    Navigator.pop(context, _GameOverAction.continueCoins);
                  }
                },
              ),
            ),
            const SizedBox(height: 10),
          ],
          _DialogButton(
            label: 'Restart Level',
            icon: Icons.refresh_rounded,
            gradient: canRevive
                ? AppColors.secondaryGradient
                : AppColors.primaryGradient,
            textColor: canRevive ? AppColors.textPrimary : Colors.white,
            iconColor: canRevive ? AppColors.textPrimary : Colors.white,
            onTap: () => Navigator.pop(context, _GameOverAction.restart),
          ),
          const SizedBox(height: 6),
          _menuTextButton(context, 'Main Menu',
              () => Navigator.pop(context, _GameOverAction.menu)),
        ],
      ),
    );
  }
}

// ── Deadlock Dialog ───────────────────────────────────────────────────────────

class _DeadlockDialog extends StatelessWidget {
  final LevelModel level;
  final bool canUndo;
  final int undoCost;

  const _DeadlockDialog({
    required this.level,
    required this.canUndo,
    required this.undoCost,
  });

  @override
  Widget build(BuildContext context) {
    return _dialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.alertTriangle,
                  color: AppColors.accentOrange, size: 52)
              .animate()
              .shake(duration: 600.ms),
          const SizedBox(height: 12),
          Text('Deadlock Reached!',
              textAlign: TextAlign.center,
              style: GoogleFonts.nunito(
                  fontSize: 24,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary)),
          const SizedBox(height: 14),
          Text(
            canUndo
                ? 'No arrow can escape any more. Undo your last move and try a different order, or restart.'
                : 'All remaining arrows are blocked. Trace the paths and see which arrows must escape first!',
            textAlign: TextAlign.center,
            style: GoogleFonts.nunito(
                fontSize: 14, color: AppColors.textSecondary, height: 1.4),
          ),
          const SizedBox(height: 24),
          if (canUndo) ...[
            _DialogButton(
              label: 'Undo Last Move ($undoCost coins or ad)',
              icon: LucideIcons.undo2,
              gradient: AppColors.successGradient,
              onTap: () => Navigator.pop(context, _DeadlockAction.undo),
            ),
            const SizedBox(height: 10),
          ],
          _DialogButton(
            label: 'Restart Level',
            icon: Icons.refresh_rounded,
            gradient: AppColors.primaryGradient,
            onTap: () => Navigator.pop(context, _DeadlockAction.restart),
          ),
          const SizedBox(height: 10),
          _DialogButton(
            label: 'Inspect Board',
            icon: LucideIcons.eye,
            gradient: AppColors.secondaryGradient,
            textColor: AppColors.textPrimary,
            iconColor: AppColors.textPrimary,
            onTap: () => Navigator.pop(context, _DeadlockAction.inspect),
          ),
          const SizedBox(height: 6),
          _menuTextButton(context, 'Back to Menu',
              () => Navigator.pop(context, _DeadlockAction.menu)),
        ],
      ),
    );
  }
}

// ── Power-up bar + twist legend ───────────────────────────────────────────────

class _ActionBar extends StatelessWidget {
  final GameState gameState;
  final int coins;
  final VoidCallback onHint;
  final VoidCallback onUndo;
  final void Function(ArrowTwist) onTwistInfo;

  const _ActionBar({
    required this.gameState,
    required this.coins,
    required this.onHint,
    required this.onUndo,
    required this.onTwistInfo,
  });

  @override
  Widget build(BuildContext context) {
    final twists = [
      for (final t in ArrowTwist.values)
        if (gameState.activeTwists.contains(t)) t
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          _PowerButton(
            icon: LucideIcons.lightbulb,
            label: 'Hint',
            cost: AppConstants.hintCost,
            affordable: coins >= AppConstants.hintCost,
            enabled: !gameState.isComplete && !gameState.isGameOver,
            onTap: onHint,
          ),
          const SizedBox(width: 8),
          _PowerButton(
            icon: LucideIcons.undo2,
            label: 'Undo',
            cost: AppConstants.undoCost,
            affordable: coins >= AppConstants.undoCost,
            enabled: gameState.canUndo,
            onTap: onUndo,
          ),
          const SizedBox(width: 6),
          // Legend: one chip per twist on the board. Tap for the rules.
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Row(children: [
                for (final t in twists)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: GestureDetector(
                      onTap: () {
                        AudioManager.instance.playClick();
                        onTwistInfo(t);
                      },
                      child: Tooltip(
                        message: t.title,
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceLight,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                                color: TwistArt.accentFor(t)
                                    .withValues(alpha: 0.5),
                                width: 1.5),
                          ),
                          child: SizedBox(
                            width: 28,
                            height: 28,
                            child: CustomPaint(painter: TwistBadgePainter(t)),
                          ),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ],
      ),
    );
  }
}

class _PowerButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final int cost;
  final bool affordable;
  final bool enabled;
  final VoidCallback onTap;

  const _PowerButton({
    required this.icon,
    required this.label,
    required this.cost,
    required this.affordable,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.4,
      child: GestureDetector(
        onTap: enabled
            ? () {
                AudioManager.instance.playClick();
                onTap();
              }
            : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: AppColors.surfaceLight,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: AppColors.textPrimary),
              const SizedBox(width: 5),
              Text(label,
                  style: GoogleFonts.nunito(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary)),
              const SizedBox(width: 6),
              // Price: coins when affordable, otherwise "watch an ad".
              if (affordable) ...[
                const Icon(LucideIcons.coins,
                    size: 13, color: Color(0xFFE2B93C)),
                const SizedBox(width: 2),
                Text('$cost',
                    style: GoogleFonts.nunito(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: AppColors.accentGold)),
              ] else
                Icon(LucideIcons.clapperboard,
                    size: 14, color: AppColors.textSecondary),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Twist intro dialog ────────────────────────────────────────────────────────

class _TwistIntroDialog extends StatefulWidget {
  final ArrowTwist twist;
  final bool isNew;
  const _TwistIntroDialog({required this.twist, required this.isNew});

  @override
  State<_TwistIntroDialog> createState() => _TwistIntroDialogState();
}

class _TwistIntroDialogState extends State<_TwistIntroDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl =
        AnimationController(vsync: this, duration: const Duration(seconds: 4))
          ..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String get _beforeLabel {
    switch (widget.twist) {
      case ArrowTwist.ice:
        return 'Frozen';
      case ArrowTwist.spinner:
        return 'Turns on every escape';
      case ArrowTwist.clockwork:
        return 'Turns every few seconds';
      case ArrowTwist.countdown:
        return 'Counting down';
      case ArrowTwist.ghost:
        return 'Ghost';
      case ArrowTwist.none:
        return '';
    }
  }

  String get _afterLabel {
    switch (widget.twist) {
      case ArrowTwist.ice:
        return 'Thawed: plays normally';
      case ArrowTwist.countdown:
        return 'Almost out: hurry!';
      case ArrowTwist.ghost:
        return 'Passes through arrows';
      case ArrowTwist.spinner:
      case ArrowTwist.clockwork:
      case ArrowTwist.none:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.twist;
    final accent = TwistArt.accentFor(t);
    return _dialogShell(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.isNew)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: accent.withValues(alpha: 0.3)),
              ),
              child: Text('NEW TWIST',
                  style: GoogleFonts.nunito(
                      fontSize: 11,
                      fontWeight: FontWeight.w900,
                      color: accent,
                      letterSpacing: 1.5)),
            ),
          const SizedBox(height: 14),
          SizedBox(
            width: 56,
            height: 56,
            child: CustomPaint(painter: TwistBadgePainter(t, value: 5)),
          ),
          const SizedBox(height: 10),
          Text(t.title,
              style: GoogleFonts.nunito(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary)),
          const SizedBox(height: 14),
          // Live previews: how it looks now, and after its rule kicks in.
          AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) {
              final time = _ctrl.value * 4;
              Widget preview(bool alt, String label) => Column(
                    children: [
                      SizedBox(
                        height: 46,
                        width: double.infinity,
                        child: CustomPaint(
                          painter: TwistArrowPreviewPainter(
                            twist: t,
                            baseColor: AppColors.arrowUp,
                            background: AppColors.background,
                            time: time,
                            altState: alt,
                          ),
                        ),
                      ),
                      Text(label,
                          style: GoogleFonts.nunito(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.textSecondary)),
                    ],
                  );
              return Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(children: [
                  preview(false, _beforeLabel),
                  if (_afterLabel.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    preview(true, _afterLabel),
                  ],
                ]),
              );
            },
          ),
          const SizedBox(height: 14),
          Text(t.description,
              textAlign: TextAlign.center,
              style: GoogleFonts.nunito(
                  fontSize: 14, color: AppColors.textSecondary, height: 1.4)),
          const SizedBox(height: 20),
          _DialogButton(
            label: 'Got It!',
            icon: Icons.check_rounded,
            gradient: AppColors.primaryGradient,
            onTap: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}

class _DialogButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Gradient gradient;
  final VoidCallback onTap;
  final Color textColor;
  final Color iconColor;

  const _DialogButton({
    required this.label,
    required this.icon,
    required this.gradient,
    required this.onTap,
    this.textColor = Colors.white,
    this.iconColor = Colors.white,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        AudioManager.instance.playClick();
        onTap();
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
        decoration: BoxDecoration(
          gradient: gradient,
          borderRadius: BorderRadius.circular(14),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: iconColor, size: 20),
              const SizedBox(width: 8),
              Text(label,
                  style: GoogleFonts.nunito(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: textColor)),
            ],
          ),
        ),
      ),
    );
  }
}

class _GameSettingsDialog extends StatelessWidget {
  const _GameSettingsDialog();

  @override
  Widget build(BuildContext context) {
    final progress = context.watch<ProgressRepository>();

    return Dialog(
      backgroundColor: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.surfaceLight, width: 3),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.15),
              blurRadius: 32,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Settings',
              style: GoogleFonts.nunito(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 20),

            // Sound Toggle
            _DialogSettingsTile(
              icon: LucideIcons.volume2,
              label: 'Sound Effects',
              value: progress.soundEnabled,
              onChanged: (val) => progress.setSoundEnabled(val),
            ),

            // Music Toggle
            _DialogSettingsTile(
              icon: LucideIcons.music,
              label: 'Background Music',
              value: progress.musicEnabled,
              onChanged: (val) => progress.setMusicEnabled(val),
            ),

            // Vibration Toggle
            _DialogSettingsTile(
              icon: LucideIcons.vibrate,
              label: 'Vibration',
              value: progress.vibrationEnabled,
              onChanged: (val) => progress.setVibrationEnabled(val),
            ),

            const SizedBox(height: 16),
            Divider(color: AppColors.surfaceLight, height: 1),
            const SizedBox(height: 20),

            // Restart Button
            _DialogButton(
              label: 'Restart Level',
              icon: LucideIcons.rotateCcw,
              gradient: AppColors.primaryGradient,
              onTap: () => Navigator.pop(context, true),
            ),
            const SizedBox(height: 10),

            // Close / Resume Button
            TextButton(
              onPressed: () {
                AudioManager.instance.playClick();
                Navigator.pop(context);
              },
              child: Text(
                'Resume Game',
                style: GoogleFonts.nunito(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DialogSettingsTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  const _DialogSettingsTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, color: AppColors.textSecondary, size: 20),
          const SizedBox(width: 12),
          Text(
            label,
            style: GoogleFonts.nunito(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
          const Spacer(),
          Switch(
            value: value,
            onChanged: (val) {
              AudioManager.instance.playClick();
              onChanged(val);
            },
            activeThumbColor: AppColors.primary,
          ),
        ],
      ),
    );
  }
}

// ── Themed level loading screens ─────────────────────────────────────────────

// Loading message banks per level type
const _bossLoadingMessages = [
  'Cooking devil sauce…',
  'Summoning the beast…',
  'Sharpening the claws…',
  'Brewing chaos in a cauldron…',
  'Waking the dungeon keeper…',
  'Forging traps from darkness…',
  'Stirring the dark arts…',
  'Luring the monster out…',
  'Preparing your punishment…',
  'Cranking up the difficulty…',
];

const _godLoadingMessages = [
  'Consulting the ancient scrolls…',
  'Aligning the stars…',
  'Channelling cosmic energy…',
  'Weaving reality into knots…',
  'Asking the oracle for a riddle…',
  'Distilling the essence of madness…',
  'Folding space and time…',
  'Summoning the elder puzzle gods…',
  'Rewriting the laws of physics…',
  'Manifesting pure enlightenment…',
];

const _normalLoadingMessages = [
  'Generating puzzle…',
  'Placing arrows…',
  'Shuffling the grid…',
  'Building your challenge…',
  'Crafting the layout…',
];

/// Typewriter widget — types out one character at a time, then pauses,
/// then cycles to the next message in the list.
class _TypewriterMessages extends StatefulWidget {
  final List<String> messages;
  final Color color;
  final double fontSize;

  const _TypewriterMessages({
    required this.messages,
    required this.color,
    this.fontSize = 14,
  });

  @override
  State<_TypewriterMessages> createState() => _TypewriterMessagesState();
}

class _TypewriterMessagesState extends State<_TypewriterMessages> {
  int _msgIndex = 0;
  int _charCount = 0;
  bool _deleting = false;
  static const _typeSpeed = Duration(milliseconds: 55);
  static const _deleteSpeed = Duration(milliseconds: 25);
  static const _pauseAfterType = Duration(milliseconds: 1800);
  static const _pauseAfterDelete = Duration(milliseconds: 300);

  @override
  void initState() {
    super.initState();
    _tick();
  }

  void _tick() async {
    if (!mounted) return;
    final msg = widget.messages[_msgIndex];

    if (!_deleting) {
      if (_charCount < msg.length) {
        await Future.delayed(_typeSpeed);
        if (!mounted) return;
        setState(() => _charCount++);
        _tick();
      } else {
        // Fully typed — pause then start deleting
        await Future.delayed(_pauseAfterType);
        if (!mounted) return;
        setState(() => _deleting = true);
        _tick();
      }
    } else {
      if (_charCount > 0) {
        await Future.delayed(_deleteSpeed);
        if (!mounted) return;
        setState(() => _charCount--);
        _tick();
      } else {
        // Fully deleted — pause then move to next message
        await Future.delayed(_pauseAfterDelete);
        if (!mounted) return;
        setState(() {
          _deleting = false;
          _msgIndex = (_msgIndex + 1) % widget.messages.length;
        });
        _tick();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final msg = widget.messages[_msgIndex];
    final display = msg.substring(0, _charCount.clamp(0, msg.length));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          display,
          style: GoogleFonts.nunito(
            fontSize: widget.fontSize,
            fontWeight: FontWeight.w700,
            color: widget.color,
            letterSpacing: 0.5,
          ),
        ),
        // Blinking cursor
        _BlinkingCursor(color: widget.color),
      ],
    );
  }
}

class _BlinkingCursor extends StatefulWidget {
  final Color color;
  const _BlinkingCursor({required this.color});

  @override
  State<_BlinkingCursor> createState() => _BlinkingCursorState();
}

class _BlinkingCursorState extends State<_BlinkingCursor>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 530),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (_, __) => Opacity(
        opacity: _ctrl.value > 0.5 ? 1.0 : 0.0,
        child: Container(
          margin: const EdgeInsets.only(left: 2),
          width: 2,
          height: 16,
          color: widget.color,
        ),
      ),
    );
  }
}

/// Bouncing colored dots.
class _BouncingDots extends StatefulWidget {
  final Color? color;
  const _BouncingDots({this.color});

  @override
  State<_BouncingDots> createState() => _BouncingDotsState();
}

class _BouncingDotsState extends State<_BouncingDots>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(3, (i) {
        return AnimatedBuilder(
          animation: _ctrl,
          builder: (_, __) {
            final phase = (_ctrl.value + i * 0.33) % 1.0;
            final t = (1 - (phase * 2 - 1).abs()).clamp(0.0, 1.0);
            return Transform.translate(
              offset: Offset(0, -8.0 * t),
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 5),
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: (widget.color ?? AppColors.primary)
                      .withValues(alpha: 0.5 + 0.5 * t),
                  shape: BoxShape.circle,
                ),
              ),
            );
          },
        );
      }),
    );
  }
}

// ── Normal level loading screen ───────────────────────────────────────────────
class _LevelLoadingScreen extends StatefulWidget {
  final int levelNumber;
  const _LevelLoadingScreen({required this.levelNumber});

  @override
  State<_LevelLoadingScreen> createState() => _LevelLoadingScreenState();
}

class _LevelLoadingScreenState extends State<_LevelLoadingScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _pulse;

  LevelType get _levelType => AppConstants.levelTypeFor(widget.levelNumber);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _pulse = CurvedAnimation(parent: _controller, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final type = _levelType;
    if (type == LevelType.boss)
      return _BossLoadingScreen(levelNumber: widget.levelNumber);
    if (type == LevelType.god)
      return _GodLoadingScreen(levelNumber: widget.levelNumber);
    return _buildNormalScreen();
  }

  Widget _buildNormalScreen() {
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(gradient: AppColors.bgGradient),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedBuilder(
                animation: _pulse,
                builder: (_, __) => Transform.scale(
                  scale: 0.88 + 0.12 * _pulse.value,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ArrowLine(
                          direction: ArrowDirection.left,
                          color: AppColors.arrowLeft,
                          size: 48,
                          strokeWidth: 5.5),
                      const SizedBox(width: 8),
                      ArrowLine(
                          direction: ArrowDirection.up,
                          color: AppColors.arrowUp,
                          size: 48,
                          strokeWidth: 5.5),
                      const SizedBox(width: 8),
                      ArrowLine(
                          direction: ArrowDirection.right,
                          color: AppColors.arrowRight,
                          size: 48,
                          strokeWidth: 5.5),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                'Level ${widget.levelNumber}',
                style: GoogleFonts.nunito(
                  fontSize: 28,
                  fontWeight: FontWeight.w900,
                  color: AppColors.textPrimary,
                  letterSpacing: 3,
                ),
              ),
              const SizedBox(height: 16),
              _TypewriterMessages(
                messages: _normalLoadingMessages,
                color: AppColors.textSecondary,
              ),
              const SizedBox(height: 32),
              _BouncingDots(),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Boss level loading screen ─────────────────────────────────────────────────
class _BossLoadingScreen extends StatefulWidget {
  final int levelNumber;
  const _BossLoadingScreen({required this.levelNumber});
  @override
  State<_BossLoadingScreen> createState() => _BossLoadingScreenState();
}

class _BossLoadingScreenState extends State<_BossLoadingScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _flame;
  static const _bossRed = Color(0xFFCC2200);
  static const _bossGlow = Color(0xFFFF4422);

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900))
      ..repeat(reverse: true);
    _flame = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF1A0500), Color(0xFF2D0A00), Color(0xFF0D0D0D)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Skull icon pulsing
              AnimatedBuilder(
                animation: _flame,
                builder: (_, __) => Transform.scale(
                  scale: 0.9 + 0.15 * _flame.value,
                  child: Icon(
                    LucideIcons.skull,
                    size: 72 + 8 * _flame.value,
                    color: Color.lerp(_bossRed, _bossGlow, _flame.value),
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // BOSS badge
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                decoration: BoxDecoration(
                  color: _bossRed.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _bossRed, width: 1.5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.swords, color: _bossGlow, size: 16),
                    const SizedBox(width: 8),
                    Text(
                      'Boss',
                      style: GoogleFonts.nunito(
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        color: _bossGlow,
                        letterSpacing: 4,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(LucideIcons.swords, color: _bossGlow, size: 16),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Level number — blood red
              AnimatedBuilder(
                animation: _flame,
                builder: (_, __) => Text(
                  'Level ${widget.levelNumber}',
                  style: GoogleFonts.nunito(
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    color: Color.lerp(_bossRed, _bossGlow, _flame.value),
                    letterSpacing: 3,
                    shadows: [
                      Shadow(
                          color: _bossGlow.withValues(
                              alpha: 0.6 + 0.4 * _flame.value),
                          blurRadius: 20)
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Typewriter evil messages
              _TypewriterMessages(
                messages: _bossLoadingMessages,
                color: _bossGlow.withValues(alpha: 0.85),
                fontSize: 15,
              ),
              const SizedBox(height: 36),
              _BouncingDots(color: _bossRed),
            ],
          ),
        ),
      ),
    );
  }
}

// ── God level loading screen ──────────────────────────────────────────────────
class _GodLoadingScreen extends StatefulWidget {
  final int levelNumber;
  const _GodLoadingScreen({required this.levelNumber});
  @override
  State<_GodLoadingScreen> createState() => _GodLoadingScreenState();
}

class _GodLoadingScreenState extends State<_GodLoadingScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _glow;
  static const _godPurple = Color(0xFF7B2FBE);
  static const _godGlow = Color(0xFFD78EFF);
  static const _godGold = Color(0xFFFFD700);

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 1600))
      ..repeat(reverse: true);
    _glow = CurvedAnimation(parent: _ctrl, curve: Curves.easeInOut);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF0D0020), Color(0xFF1A0040), Color(0xFF050510)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // Sparks / Star icon pulsing
              AnimatedBuilder(
                animation: _glow,
                builder: (_, __) => Stack(
                  alignment: Alignment.center,
                  children: [
                    // Outer glow
                    Container(
                      width: 100 + 12 * _glow.value,
                      height: 100 + 12 * _glow.value,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: _godPurple.withValues(
                                alpha: 0.3 + 0.3 * _glow.value),
                            blurRadius: 40 + 20 * _glow.value,
                            spreadRadius: 10,
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      LucideIcons.sparkles,
                      size: 72 + 8 * _glow.value,
                      color: Color.lerp(_godPurple, _godGlow, _glow.value),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // GOD badge
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                decoration: BoxDecoration(
                  color: _godPurple.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                      color: _godGlow.withValues(alpha: 0.6), width: 1.5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.sparkles, color: _godGold, size: 16),
                    const SizedBox(width: 8),
                    Text(
                      'God Mode',
                      style: GoogleFonts.nunito(
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        color: _godGold,
                        letterSpacing: 4,
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Icon(LucideIcons.sparkles, color: _godGold, size: 16),
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // Level number — cosmic purple
              AnimatedBuilder(
                animation: _glow,
                builder: (_, __) => Text(
                  'Level ${widget.levelNumber}',
                  style: GoogleFonts.nunito(
                    fontSize: 32,
                    fontWeight: FontWeight.w900,
                    color: Color.lerp(_godPurple, _godGlow, _glow.value),
                    letterSpacing: 3,
                    shadows: [
                      Shadow(
                          color: _godGlow.withValues(
                              alpha: 0.5 + 0.4 * _glow.value),
                          blurRadius: 24)
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 20),

              // Typewriter cosmic messages
              _TypewriterMessages(
                messages: _godLoadingMessages,
                color: _godGlow.withValues(alpha: 0.85),
                fontSize: 15,
              ),
              const SizedBox(height: 36),
              _BouncingDots(color: _godPurple),
            ],
          ),
        ),
      ),
    );
  }
}
