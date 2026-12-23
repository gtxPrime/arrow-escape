import 'dart:io';
import 'dart:ui' as ui;

import 'package:arrow_escape/ads/ad_manager.dart';
import 'package:arrow_escape/core/app_colors.dart';
import 'package:arrow_escape/data/repositories/level_repository.dart';
import 'package:arrow_escape/data/repositories/progress_repository.dart';
import 'package:arrow_escape/screens/game/game_screen.dart';
import 'package:arrow_escape/screens/level_select/level_select_screen.dart';
import 'package:arrow_escape/screens/main_menu/main_menu_screen.dart';
import 'package:arrow_escape/game/arrow_puzzle_game.dart';
import 'package:arrow_escape/game/board_sim.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Renders the real screens to PNGs in build/ui_shots for a quick visual
/// check, and fails on layout overflow. Needs internet for the Nunito font.
void main() {
  setUp(() {
    final m = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final dir = Directory('build/ui_shots')..createSync(recursive: true);
    m.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => dir.path);
    for (final c in [
      'xyz.luan/audioplayers',
      'xyz.luan/audioplayers.global/events',
      'xyz.luan/audioplayers.global',
      'de.ffuf.in_app_update/methods',
    ]) {
      m.setMockMethodCallHandler(MethodChannel(c), (_) async => null);
    }
  });

  Future<void> shoot(WidgetTester t, String name, Widget screen,
      {bool dark = true, Size size = const Size(393, 852), Object? args,
      int taps = 0}) async {
    // Audio opens one event channel per player; there is no audio here.
    final report = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!'${d.exception}'.contains('xyz.luan/audioplayers')) report?.call(d);
    };
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({
      'musicEnabled': false, 'soundEnabled': false, 'coins': 329, 'currentLevel': 1701, 'highestUnlockedLevel': 1701,
      'migratedToLevel501_v3': true, 'streakDays': 4, 'hasSeen40x40Warning': true,
      'hasSeenZoomHint': true, 'vibrationEnabled': false,
      'lastPlayedDate': DateTime.now().toIso8601String(),
      'seenTwists': ['ice', 'spinner', 'countdown', 'ghost', 'clockwork'],
      'themeMode': dark ? 'dark' : 'light',
    });
    AppColors.updateTheme(dark);
    late SharedPreferences prefs;
    final levels = LevelRepository();
    await t.runAsync(() async {
      prefs = await SharedPreferences.getInstance();
      HttpOverrides.global = null;
      await GoogleFonts.pendingFonts([
        for (final w in [FontWeight.w400, FontWeight.w600, FontWeight.w700, FontWeight.w800, FontWeight.w900])
          GoogleFonts.nunito(fontWeight: w)
      ]);
      for (final (family, asset) in [
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
        ('packages/lucide_icons_flutter/Lucide', 'packages/lucide_icons_flutter/assets/lucide.ttf'),
      ]) {
        final l = FontLoader(family)..addFont(rootBundle.load(asset));
        await l.load();
      }
      await levels.loadPregeneratedLevels();
      if (args is Map) await levels.getLevelAsync(args['level'] as int);
    });
    final key = GlobalKey();
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => ProgressRepository(prefs)),
        Provider.value(value: levels),
        Provider(create: (_) => AdManager()),
      ],
      child: RepaintBoundary(
        key: key,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
          onGenerateRoute: (_) => MaterialPageRoute(
              settings: RouteSettings(name: '/x', arguments: args),
              builder: (_) => screen),
        ),
      ),
    ));
    for (int i = 0; i < 12; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 120));
    }
    if (taps > 0) {
      // Tap through the level's own solution on the real board.
      final game = t
          .widget<GameWidget<ArrowPuzzleGame>>(
              find.byType(GameWidget<ArrowPuzzleGame>))
          .game!;
      final grid = game.gridComponent!;
      final origin = t.getTopLeft(find.byType(GameWidget<ArrowPuzzleGame>));
      final solution = BoardSim.fromLevel(game.level)
          .solve(preferredOrder: game.level.solutionOrder)!;
      final before = game.gameState.arrows.length;
      for (final move in solution.take(taps)) {
        // Turning arrows may need a moment to face their way out.
        for (int k = 0; k < 40 && game.gameState.isArrowBlocked(move.first); k++) {
          await t.pump(const Duration(milliseconds: 500));
        }
        final p = game.gameState.arrows
            .firstWhere((a) => a.id == move.first)
            .path[0];
        await t.tapAt(origin +
            grid.position.toOffset() +
            Offset((p[1] + .5) * grid.cellSize, (p[0] + .5) * grid.cellSize));
        await t.pump(const Duration(milliseconds: 60));
        await t.pump(const Duration(milliseconds: 60));
      }
      expect(game.gameState.livesLost, 0);
      expect(game.gameState.arrows.length, lessThan(before));
      await t.pump(const Duration(milliseconds: 100));
      if (taps >= solution.length) {
        for (int i = 0; i < 30; i++) {
          await t.runAsync(() => Future.delayed(const Duration(milliseconds: 5)));
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(find.text('Level Complete!'), findsOneWidget);
      }
    }
    await t.runAsync(() async {
      final b = key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('build/ui_shots/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 40));
    FlutterError.onError = report;
  }

  testWidgets('menu', (t) => shoot(t, 'menu', const MainMenuScreen()));
  testWidgets('menu light small', (t) => shoot(t, 'menu_light', const MainMenuScreen(),
      dark: false, size: const Size(360, 640)));
  testWidgets('levels', (t) => shoot(t, 'levels', const LevelSelectScreen()));
  testWidgets('game', (t) => shoot(t, 'game', const GameScreen(), args: {'level': 1702}));
  testWidgets('game light small', (t) => shoot(t, 'game_light', const GameScreen(),
      dark: false, size: const Size(360, 640), args: {'level': 1550}));
  testWidgets('spinners', (t) => shoot(t, 'spinners', const GameScreen(),
      size: const Size(1000, 1300), args: {'level': 1101}));
  testWidgets('combo', (t) => shoot(t, 'combo', const GameScreen(),
      args: {'level': 1101}, taps: 8));
  testWidgets('levels light small', (t) => shoot(t, 'levels_light',
      const LevelSelectScreen(), dark: false, size: const Size(360, 640)));
  testWidgets('complete', (t) => shoot(t, 'complete', const GameScreen(),
      args: {'level': 4}, taps: 999));
}
