import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';
import '../models/level.dart';
import '../level_generator/level_generator_v2.dart';
import '../level_generator/level_generator_v3.dart';
import '../level_binary_codec.dart';
import '../level_binary_codec_v3.dart';
import '../twists/twist_assigner.dart';

// Top-level functions required by compute() to run in a background isolate.
LevelModel _generateLevelIsolateV2(int levelNumber) =>
    LevelGeneratorV2.generateLevel(levelNumber);

LevelModel _generateLevelIsolateV3(int levelNumber) =>
    LevelGeneratorV3.generateLevel(levelNumber);

/// Caches generated levels and provides access by level number.
///
/// Level loading priority:
///   1. In-memory cache     (instant)
///   2. levels.bin    (O(1) seek — pregenerated levels 1–500)
///   3. levels_v3.bin (O(1) seek — pregenerated Shell Arrow levels 501–1500)
///   4. SharedPreferences disk cache
///   5. On-the-fly generation (fallback)
class LevelRepository {
  final SharedPreferences? _prefs;
  final Map<int, LevelModel> _cache = {};
  final Set<int> _generating = {};

  LevelBinaryDecoder?   _binaryDecoderV2;
  LevelBinaryDecoderV3? _binaryDecoderV3;
  LevelBinaryDecoderV3? _binaryDecoderV4; // levels 1501–2000 (same format)

  bool _binaryLoadedV2 = false;
  bool _binaryLoadedV3 = false;
  bool _binaryLoadedV4 = false;

  /// First level stored in levels_v4.bin.
  static const int v4FirstLevel = 1501;

  LevelRepository([this._prefs]);

  // ── Asset loading ─────────────────────────────────────────────────────────────

  /// Load V2 binary asset (levels 1–500). Must be called once at app start.
  Future<void> loadPregeneratedLevels() async {
    if (_binaryLoadedV2) return;
    try {
      final byteData = await rootBundle.load('assets/levels.bin');
      final bytes = byteData.buffer
          .asUint8List(byteData.offsetInBytes, byteData.lengthInBytes);
      _binaryDecoderV2 = LevelBinaryDecoder.fromBytes(bytes);
      _binaryLoadedV2 = true;

      // Wipe old cache entries so updated pregenerated levels take effect.
      _cache.clear();
      if (_prefs != null) {
        for (int i = 1; i <= 500; i++) {
          _prefs!.remove('cached_level_$i');
        }
      }

      debugPrint(
          'Loaded levels.bin (${(bytes.length / 1024).toStringAsFixed(0)} KB, '
          '${_binaryDecoderV2!.levelCount} levels)');
    } catch (e) {
      debugPrint('Error loading levels.bin: $e');
    }

    // Also try to load the V3/V4 binaries alongside (non-fatal if absent).
    await _tryLoadV3Binary();
    await _tryLoadV4Binary();
  }

  /// Load levels_v4.bin (levels 1501+, twist era). Optional.
  Future<void> _tryLoadV4Binary() async {
    if (_binaryLoadedV4) return;
    try {
      final byteData = await rootBundle.load('assets/levels_v4.bin');
      final bytes = byteData.buffer
          .asUint8List(byteData.offsetInBytes, byteData.lengthInBytes);
      _binaryDecoderV4 =
          LevelBinaryDecoderV3.fromBytes(bytes, firstLevel: v4FirstLevel);
      _binaryLoadedV4 = true;
      debugPrint('Loaded levels_v4.bin (${_binaryDecoderV4!.levelCount} levels)');
    } catch (e) {
      debugPrint('levels_v4.bin not found, 1501+ will generate on-the-fly: $e');
    }
  }

  /// Load V3 binary asset (levels 501–1500). Called automatically from
  /// [loadPregeneratedLevels] and also lazily on first access of level > 500.
  Future<void> _tryLoadV3Binary() async {
    if (_binaryLoadedV3) return;
    try {
      final byteData = await rootBundle.load('assets/levels_v3.bin');
      final bytes = byteData.buffer
          .asUint8List(byteData.offsetInBytes, byteData.lengthInBytes);
      _binaryDecoderV3 = LevelBinaryDecoderV3.fromBytes(bytes);
      _binaryLoadedV3 = true;
      debugPrint(
          'Loaded levels_v3.bin (${(bytes.length / 1024).toStringAsFixed(0)} KB, '
          '${_binaryDecoderV3!.levelCount} Shell-Arrow levels)');
    } catch (e) {
      // V3 binary is optional — V3 generator will be used as fallback.
      debugPrint('levels_v3.bin not found, V3 will generate on-the-fly: $e');
    }
  }

  // ── Synchronous level access ──────────────────────────────────────────────────

  /// Applies post-load passes (level 1001+ twists). Idempotent.
  LevelModel _finalize(LevelModel level) => TwistAssigner.apply(level);

  /// Decodes [levelNumber] from the bundled binaries, or null.
  LevelModel? _decodeBinary(int levelNumber) {
    try {
      if (levelNumber <= 500 && _binaryDecoderV2 != null) {
        return _binaryDecoderV2!.decodeLevelByNumber(levelNumber);
      }
      if (levelNumber >= v4FirstLevel) {
        return _binaryDecoderV4?.decodeLevelByNumber(levelNumber);
      }
      if (levelNumber > 500 && _binaryDecoderV3 != null) {
        return _binaryDecoderV3!.decodeLevelByNumber(levelNumber);
      }
    } catch (e) {
      debugPrint('Error decoding binary level $levelNumber: $e');
    }
    return null;
  }

  LevelModel? _readDisk(int levelNumber) {
    if (_prefs == null) return null;
    final jsonStr = _prefs!.getString('cached_level_$levelNumber');
    if (jsonStr == null) return null;
    try {
      return LevelModel.fromJson(jsonDecode(jsonStr));
    } catch (e) {
      debugPrint('Error decoding disk-cached level $levelNumber: $e');
      return null;
    }
  }

  /// Get a level synchronously. Always returns immediately.
  LevelModel getLevel(int levelNumber) {
    // 1. In-memory cache (already finalized).
    final cached = _cache[levelNumber];
    if (cached != null) return cached;

    // 2. Bundled binaries.
    final decoded = _decodeBinary(levelNumber);
    if (decoded != null) {
      return _cache[levelNumber] = _finalize(decoded);
    }

    // 3. SharedPreferences disk cache.
    final disk = _readDisk(levelNumber);
    if (disk != null) return _cache[levelNumber] = _finalize(disk);

    // 4. On-the-fly generation (fallback).
    final level = levelNumber <= 500
        ? LevelGeneratorV2.generateLevel(levelNumber)
        : LevelGeneratorV3.generateLevel(levelNumber);
    _saveToDisk(levelNumber, level);
    return _cache[levelNumber] = _finalize(level);
  }

  // ── Background pre-generation ─────────────────────────────────────────────────

  /// Asynchronously warm up [levelNumber] in a background isolate.
  Future<void> preGenerateAsync(int levelNumber) async {
    if (_cache.containsKey(levelNumber)) return;
    if (_generating.contains(levelNumber)) return;
    _generating.add(levelNumber);

    try {
      // Binary decode is O(1) — no isolate needed for decoding. The twist
      // pass for 1001+ runs a solver, so do that off the UI thread.
      final decoded = _decodeBinary(levelNumber) ?? _readDisk(levelNumber);
      if (decoded != null) {
        _cache[levelNumber] = levelNumber >= TwistAssigner.firstTwistLevel
            ? await compute(TwistAssigner.apply, decoded)
            : decoded;
        return;
      }

      // Background isolate generation.
      final level = levelNumber <= 500
          ? await compute(_generateLevelIsolateV2, levelNumber)
          : await compute(_generateLevelIsolateV3, levelNumber);
      _saveToDisk(levelNumber, level);
      _cache[levelNumber] = levelNumber >= TwistAssigner.firstTwistLevel
          ? await compute(TwistAssigner.apply, level)
          : level;
    } catch (_) {
      // Silently ignore — getLevel() will regenerate if needed.
    } finally {
      _generating.remove(levelNumber);
    }
  }

  /// Asynchronously warm up a range of levels.
  Future<void> preGenerateRangeAsync(int from, int count) async {
    for (int i = from; i < from + count; i++) {
      if (i > totalLevels) break;
      unawaited(preGenerateAsync(i));
    }
  }

  /// Async get — returns immediately if cached, otherwise loads in the
  /// background (binary decode + twist pass, or generation).
  Future<LevelModel> getLevelAsync(int levelNumber) async {
    final cached = _cache[levelNumber];
    if (cached != null) return cached;

    if (!_generating.contains(levelNumber)) {
      await preGenerateAsync(levelNumber);
    }
    while (!_cache.containsKey(levelNumber)) {
      if (!_generating.contains(levelNumber)) {
        // Background work failed — fall back to the synchronous path.
        return getLevel(levelNumber);
      }
      await Future.delayed(const Duration(milliseconds: 16));
    }
    return _cache[levelNumber]!;
  }

  // ── Cache utilities ───────────────────────────────────────────────────────────

  /// True if [levelNumber] is instantly available (no generation or
  /// solver pass needed).
  bool isCached(int levelNumber) {
    if (_cache.containsKey(levelNumber)) return true;
    if (levelNumber >= TwistAssigner.firstTwistLevel) return false;
    if (levelNumber <= 500 && _binaryDecoderV2 != null) {
      final idx = levelNumber - 1;
      return idx >= 0 && idx < _binaryDecoderV2!.levelCount;
    }
    if (levelNumber > 500 && _binaryDecoderV3 != null) {
      final idx = levelNumber - 501;
      return idx >= 0 && idx < _binaryDecoderV3!.levelCount;
    }
    if (_prefs != null && _prefs!.containsKey('cached_level_$levelNumber')) {
      return true;
    }
    return false;
  }

  /// Trim in-memory cache, keeping levels around [currentLevel].
  void trimCache(int currentLevel) {
    final keys = _cache.keys.toList();
    for (final key in keys) {
      if (key < currentLevel - 5 || key > currentLevel + 10) {
        _cache.remove(key);
      }
    }
  }

  void _saveToDisk(int levelNumber, LevelModel level) {
    if (_prefs == null) return;
    try {
      _prefs!.setString('cached_level_$levelNumber', jsonEncode(level.toJson()));
    } catch (e) {
      debugPrint('Error saving level to disk: $e');
    }
  }

  /// Total level count (V2 + V3 + V4).
  static int get totalLevels => 2000;
}
