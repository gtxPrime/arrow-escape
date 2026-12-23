import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

import '../models/level.dart';
import '../../core/constants.dart';
import '../../core/audio_manager.dart';

class ProgressRepository extends ChangeNotifier {
  final SharedPreferences? _prefs;

  // ── State fields ────────────────────────────────────────────────────────────
  int _lives = AppConstants.maxLives;
  int _currentLevel = 1;
  int _highestUnlockedLevel = 1;
  int _totalScore = 0;
  int _coins = 0;

  // Streak
  int _streakDays = 0;
  DateTime? _lastPlayedDate;

  // Level results
  final Map<int, LevelResult> _levelResults = {};

  // Settings
  bool _soundEnabled = true;
  bool _musicEnabled = true;
  bool _vibrationEnabled = true;
  bool _effectsEnabled = true;
  ThemeMode _themeMode = ThemeMode.system;

  // 40x40 warning state
  bool _hasSeen40x40Warning = false;

  // Zoom hint state
  bool _hasSeenZoomHint = false;

  // Demo mode: every level is unlocked so new levels can be tested. Tied to
  // debug builds, so it can never ship. Hearts, timers and coins stay real.
  final bool _isDemoMode = kDebugMode;

  // Perfect (no-mistake) level streak
  int _perfectStreak = 0;
  int _bestPerfectStreak = 0;

  // Daily puzzle
  String? _dailyDoneDate; // yyyy-mm-dd of the last completed daily puzzle
  int _dailyStreak = 0;

  // Login streak that broke since the last session (offer to save it)
  int _pendingBrokenStreak = 0;

  // Twist intro dialogs already shown (ArrowTwist.name)
  final Set<String> _seenTwists = {};

  // ── Getters ──────────────────────────────────────────────────────────────────
  bool get isDemoMode => _isDemoMode;
  int get lives => _lives;
  int get maxLives => AppConstants.maxLives;
  int get currentLevel => _currentLevel;
  int get highestUnlockedLevel => _highestUnlockedLevel;
  int get totalScore => _totalScore;
  int get coins => _coins;
  int get streakDays => _streakDays;
  DateTime? get lastPlayedDate => _lastPlayedDate;
  bool get hasLives => _lives > 0;
  bool get livesAreFull => _lives >= AppConstants.maxLives;

  bool get soundEnabled => _soundEnabled;
  bool get musicEnabled => _musicEnabled;
  bool get vibrationEnabled => _vibrationEnabled;

  /// Sparks, board shake and combo glow.
  bool get effectsEnabled => _effectsEnabled;
  ThemeMode get themeMode => _themeMode;
  bool get hasSeen40x40Warning => _hasSeen40x40Warning;
  bool get hasSeenZoomHint => _hasSeenZoomHint;

  int get completedLevels => _levelResults.length;
  int get totalStars =>
      _levelResults.values.fold(0, (sum, r) => sum + r.stars);

  int getStarsForLevel(int level) => _levelResults[level]?.stars ?? 0;

  int get perfectStreak => _perfectStreak;
  int get bestPerfectStreak => _bestPerfectStreak;
  int get dailyStreak => _dailyStreak;
  bool get isDailyDoneToday => _dailyDoneDate == _dateKey(DateTime.now());
  int get pendingBrokenStreak => _pendingBrokenStreak;
  bool hasSeenTwist(String name) => _seenTwists.contains(name);

  static String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Today's daily puzzle level — the same for every player on a given date.
  /// Drawn from normal (non-boss, non-god) levels 15–300 so it suits most
  /// players regardless of progress.
  static int dailyLevelFor(DateTime date) {
    final pool = <int>[
      for (int l = 15; l <= 300; l++)
        if (AppConstants.levelTypeFor(l) == LevelType.normal) l
    ];
    final day = DateTime.utc(date.year, date.month, date.day)
        .difference(DateTime.utc(2024, 1, 1))
        .inDays;
    // Multiplicative hash so consecutive days aren't consecutive levels.
    final idx = ((day * 2654435761) & 0x7fffffff) % pool.length;
    return pool[idx];
  }

  /// A random already-unlocked level for Zen mode.
  int zenLevel() {
    final maxLevel = _highestUnlockedLevel.clamp(4, 2000);
    final rnd = DateTime.now().microsecondsSinceEpoch;
    return 4 + (rnd % (maxLevel - 3));
  }

  bool isLevelUnlocked(int level) {
    if (_isDemoMode) return true;
    return level <= _highestUnlockedLevel;
  }

  bool isLevelCompleted(int level) => _levelResults.containsKey(level);

  ProgressRepository([this._prefs]) {
    _load();
  }


  // ── Load / Save ──────────────────────────────────────────────────────────────

  void _load() {
    if (_prefs == null) return;
    try {
      _lives = _prefs!.getInt('lives') ?? AppConstants.maxLives;
      _currentLevel = _prefs!.getInt('currentLevel') ?? 1;
      _highestUnlockedLevel = _prefs!.getInt('highestUnlockedLevel') ?? 1;
      _totalScore = _prefs!.getInt('totalScore') ?? 0;
      _coins = _prefs!.getInt('coins') ?? 0;
      _streakDays = _prefs!.getInt('streakDays') ?? 0;

      _soundEnabled = _prefs!.getBool('soundEnabled') ?? true;
      _musicEnabled = _prefs!.getBool('musicEnabled') ?? true;
      _vibrationEnabled = _prefs!.getBool('vibrationEnabled') ?? true;
      _effectsEnabled = _prefs!.getBool('effectsEnabled') ?? true;
      _hasSeen40x40Warning = _prefs!.getBool('hasSeen40x40Warning') ?? false;
      _hasSeenZoomHint = _prefs!.getBool('hasSeenZoomHint') ?? false;
      _perfectStreak = _prefs!.getInt('perfectStreak') ?? 0;
      _bestPerfectStreak = _prefs!.getInt('bestPerfectStreak') ?? 0;
      _dailyDoneDate = _prefs!.getString('dailyDoneDate');
      _dailyStreak = _prefs!.getInt('dailyStreak') ?? 0;
      _seenTwists.addAll(_prefs!.getStringList('seenTwists') ?? const []);

      final themeStr = _prefs!.getString('themeMode') ?? 'system';
      _themeMode = ThemeMode.values.firstWhere(
        (e) => e.name == themeStr,
        orElse: () => ThemeMode.system,
      );

      // Synchronize to AudioManager
      AudioManager.instance.setSoundEnabled(_soundEnabled);
      AudioManager.instance.setMusicEnabled(_musicEnabled);

      final lastPlayedStr = _prefs!.getString('lastPlayedDate');
      if (lastPlayedStr != null) {
        _lastPlayedDate = DateTime.tryParse(lastPlayedStr);
      }

      final resultsJson = _prefs!.getString('levelResults');
      if (resultsJson != null) {
        final Map<String, dynamic> map = jsonDecode(resultsJson);
        for (final entry in map.entries) {
          final level = int.tryParse(entry.key);
          if (level != null) {
            _levelResults[level] =
                LevelResult.fromJson(entry.value as Map<String, dynamic>);
          }
        }
      }

      // ── Level 500+ One-Time Reset Migration ────────────────────────────────
      // If user had unlocked level 500+ (or reached 501+ during testing),
      // reset completed levels above 500 once so they play the fresh Level 501 tutorial!
      // This is guarded by 'migratedToLevel501_v3' so it only ever executes once!
      final bool hasMigrated501 = _prefs!.getBool('migratedToLevel501_v3') ?? false;
      if (!hasMigrated501) {
        if (_highestUnlockedLevel > 501) {
          _highestUnlockedLevel = 501;
          _prefs!.setInt('highestUnlockedLevel', 501);
        } else if (_highestUnlockedLevel == 500 && _levelResults.containsKey(500)) {
          _highestUnlockedLevel = 501;
          _prefs!.setInt('highestUnlockedLevel', 501);
        }

        if (_currentLevel > 501) {
          _currentLevel = 501;
          _prefs!.setInt('currentLevel', 501);
        } else if (_currentLevel == 500 && _levelResults.containsKey(500)) {
          _currentLevel = 501;
          _prefs!.setInt('currentLevel', 501);
        }

        // Clear any cached completion results for 501+ so they experience the new mechanics
        if (_levelResults.keys.any((lvl) => lvl >= 501)) {
          _levelResults.removeWhere((level, _) => level >= 501);
          final filteredResults = <String, dynamic>{};
          for (final entry in _levelResults.entries) {
            if (entry.key < 501) {
              filteredResults[entry.key.toString()] = entry.value.toJson();
            }
          }
          _prefs!.setString('levelResults', jsonEncode(filteredResults));
        }

        _prefs!.setBool('migratedToLevel501_v3', true);
      }

      // Check streak
      _updateStreak();
    } catch (e) {
      debugPrint('Error loading progress from SharedPreferences: $e');
    }
  }

  Future<void> _save() async {
    if (_prefs == null) return;
    try {
      await Future.wait([
        _prefs!.setInt('lives', _lives),
        _prefs!.setInt('currentLevel', _currentLevel),
        _prefs!.setInt('highestUnlockedLevel', _highestUnlockedLevel),
        _prefs!.setInt('totalScore', _totalScore),
        _prefs!.setInt('coins', _coins),
        _prefs!.setInt('streakDays', _streakDays),
        if (_lastPlayedDate != null)
          _prefs!.setString('lastPlayedDate', _lastPlayedDate!.toIso8601String()),
      ]);
    } catch (e) {
      debugPrint('Error saving progress: $e');
    }

    // Save level results
    if (_prefs != null) {
      final Map<String, dynamic> resultsMap = {};
      for (final entry in _levelResults.entries) {
        resultsMap[entry.key.toString()] = entry.value.toJson();
      }
      await _prefs?.setString('levelResults', jsonEncode(resultsMap));
    }
  }

  // ── Lives — restored only via rewarded ad or level restart ─────────────────

  /// Called by GameState when player makes a wrong move.
  /// NOTE: Lives are NOT decremented from here — GameState manages lives
  /// during gameplay. This method is for external persistence (e.g. continue).
  Future<void> restoreLives({int amount = AppConstants.maxLives}) async {
    _lives = (_lives + amount).clamp(0, AppConstants.maxLives);
    await _save();
    notifyListeners();
  }

  /// Reset lives to full — called when player restarts a level.
  Future<void> resetLivesToFull() async {
    _lives = AppConstants.maxLives;
    await _save();
    notifyListeners();
  }

  // ── Streak ───────────────────────────────────────────────────────────────────

  void _updateStreak() {
    if (_lastPlayedDate == null) return;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final lastPlayed = DateTime(
      _lastPlayedDate!.year,
      _lastPlayedDate!.month,
      _lastPlayedDate!.day,
    );
    final diff = today.difference(lastPlayed).inDays;
    if (diff > 1) {
      // Streak broken — remember it so the menu can offer to save it.
      if (_streakDays >= 2) _pendingBrokenStreak = _streakDays;
      _streakDays = 0;
      _save();
    }

    // Daily puzzle streak breaks if yesterday's daily was missed.
    if (_dailyDoneDate != null) {
      final last = DateTime.tryParse(_dailyDoneDate!);
      if (last != null && today.difference(last).inDays > 1) {
        _dailyStreak = 0;
        _prefs?.setInt('dailyStreak', 0);
      }
    }
  }

  /// Restores a streak that broke since the last session (after a rewarded
  /// ad). Today then counts as the next consecutive day.
  Future<void> restoreBrokenStreak() async {
    if (_pendingBrokenStreak <= 0) return;
    _streakDays = _pendingBrokenStreak;
    _pendingBrokenStreak = 0;
    final now = DateTime.now();
    _lastPlayedDate = DateTime(now.year, now.month, now.day)
        .subtract(const Duration(days: 1));
    await _save();
    notifyListeners();
  }

  void dismissBrokenStreak() {
    if (_pendingBrokenStreak == 0) return;
    _pendingBrokenStreak = 0;
    notifyListeners();
  }

  Future<void> recordDailyPlay() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    if (_lastPlayedDate != null) {
      final lastPlayed = DateTime(
        _lastPlayedDate!.year,
        _lastPlayedDate!.month,
        _lastPlayedDate!.day,
      );
      final diff = today.difference(lastPlayed).inDays;
      if (diff == 0) return; // Already recorded today
      if (diff == 1) {
        _streakDays++; // Consecutive day
      } else {
        _streakDays = 1; // Restart streak
      }
    } else {
      _streakDays = 1;
    }

    _lastPlayedDate = now;
    await _save();
    notifyListeners();
  }

  // ── Level Progress ────────────────────────────────────────────────────────────

  /// Records a finished campaign level and returns the coins awarded.
  ///
  /// Replaying an already-cleared level gives [AppConstants.replayCoins] and
  /// never moves the Play button backwards.
  Future<int> recordLevelComplete(LevelResult result) async {
    final existing = _levelResults[result.levelNumber];
    final isReplay = existing != null;
    if (existing == null || result.stars > existing.stars) {
      _levelResults[result.levelNumber] = result;
    }
    final coins = isReplay ? AppConstants.replayCoins : result.score;
    _totalScore += coins;
    _coins += coins;

    final next = (result.levelNumber + 1).clamp(1, 2000);
    if (next > _currentLevel) _currentLevel = next;
    if (_currentLevel > _highestUnlockedLevel) {
      _highestUnlockedLevel = _currentLevel;
    }

    _updatePerfectStreak(result.livesLost == 0);
    await _save();
    notifyListeners();
    return coins;
  }

  void _updatePerfectStreak(bool perfect) {
    _perfectStreak = perfect ? _perfectStreak + 1 : 0;
    if (_perfectStreak > _bestPerfectStreak) {
      _bestPerfectStreak = _perfectStreak;
    }
    _prefs?.setInt('perfectStreak', _perfectStreak);
    _prefs?.setInt('bestPerfectStreak', _bestPerfectStreak);
  }

  /// Called when the player runs out of hearts.
  void breakPerfectStreak() {
    if (_perfectStreak == 0) return;
    _updatePerfectStreak(false);
    notifyListeners();
  }

  /// Marks today's daily puzzle done. Returns coins awarded (0 if it was
  /// already done today).
  Future<int> recordDailyComplete() async {
    final now = DateTime.now();
    final today = _dateKey(now);
    if (_dailyDoneDate == today) return 0;
    final yesterday = _dateKey(now.subtract(const Duration(days: 1)));
    _dailyStreak = _dailyDoneDate == yesterday ? _dailyStreak + 1 : 1;
    _dailyDoneDate = today;
    final bonus = AppConstants.dailyPuzzleCoins + 20 * (_dailyStreak - 1).clamp(0, 10);
    _coins += bonus;
    await _prefs?.setString('dailyDoneDate', today);
    await _prefs?.setInt('dailyStreak', _dailyStreak);
    await _save();
    notifyListeners();
    return bonus;
  }

  /// Spends coins if the balance allows. Returns false otherwise.
  Future<bool> spendCoins(int amount) async {
    if (_coins < amount) return false;
    _coins -= amount;
    await _save();
    notifyListeners();
    return true;
  }

  Future<void> markTwistSeen(String name) async {
    if (!_seenTwists.add(name)) return;
    await _prefs?.setStringList('seenTwists', _seenTwists.toList());
  }

  Future<void> setCurrentLevel(int level) async {
    _currentLevel = level;
    await _save();
    notifyListeners();
  }

  Future<void> addCoins(int amount) async {
    _coins += amount;
    await _save();
    notifyListeners();
  }

  // ── Settings Setters ─────────────────────────────────────────────────────────

  Future<void> setSoundEnabled(bool value) async {
    _soundEnabled = value;
    AudioManager.instance.setSoundEnabled(value);
    await _prefs?.setBool('soundEnabled', value);
    notifyListeners();
  }

  Future<void> setMusicEnabled(bool value) async {
    _musicEnabled = value;
    AudioManager.instance.setMusicEnabled(value);
    await _prefs?.setBool('musicEnabled', value);
    notifyListeners();
  }

  Future<void> setEffectsEnabled(bool value) async {
    _effectsEnabled = value;
    await _prefs?.setBool('effectsEnabled', value);
    notifyListeners();
  }

  Future<void> setVibrationEnabled(bool value) async {
    _vibrationEnabled = value;
    await _prefs?.setBool('vibrationEnabled', value);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode value) async {
    _themeMode = value;
    await _prefs?.setString('themeMode', value.name);
    notifyListeners();
  }

  Future<void> setHasSeen40x40Warning(bool value) async {
    _hasSeen40x40Warning = value;
    await _prefs?.setBool('hasSeen40x40Warning', value);
    notifyListeners();
  }

  Future<void> setHasSeenZoomHint(bool value) async {
    _hasSeenZoomHint = value;
    await _prefs?.setBool('hasSeenZoomHint', value);
    notifyListeners();
  }

  // ── Star rating calculator ────────────────────────────────────────────────────
  static int calculateStars(int livesLost, int totalArrows, int movesUsed) {
    if (livesLost == 0) return 3;
    if (livesLost == 1) return 2;
    return 1;
  }
}
