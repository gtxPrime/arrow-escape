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
import 'package:arrow_escape/data/models/arrow.dart';
import 'package:arrow_escape/game/board_sim.dart';
import 'package:arrow_escape/game/twist_art.dart';
import 'package:flame/game.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Captures real game screens into build/store/raw for
/// tool/make_store_images.py. Copy into test/ to run it.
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
      int taps = 0, int at = 1204}) async {
    // Audio opens one event channel per player; there is no audio here.
    final report = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!'${d.exception}'.contains('xyz.luan/audioplayers')) report?.call(d);
    };
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({
      'musicEnabled': false, 'soundEnabled': false, 'coins': 329, 'currentLevel': at, 'highestUnlockedLevel': at,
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
      File('build/store/raw/$name.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
    });
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 40));
    FlutterError.onError = report;
  }


  void g(String name, int level, {int taps = 0, bool dark = true}) =>
      testWidgets(name, (t) => shoot(t, name, const GameScreen(),
          dark: dark, args: {'level': level}, taps: taps));
  testWidgets('menu', (t) => shoot(t, 'menu', const MainMenuScreen()));
  g('complete', 4, taps: 999);
  g('start', 87);
  g('combo', 192, taps: 12);
  g('hero', 378);
  g('shape_a', 98);
  g('shape_b', 143);
  g('shape_c', 94);
  g('twist2', 1702);
  g('boss', 357);
  g('god', 248);
  g('light', 196, dark: false);
  g('dark', 196);
  // Colourful later boards for the bright store images.
  g('b_ice', 1012);
  g('b_spin', 1112);
  g('b_count', 1212);
  g('b_clock', 1312);
  g('b_ghost', 1412);
  g('b_god', 1704);
  g('b_boss', 1897);
  g('b_combo', 1802, taps: 12);
  g('b_combo2', 1622, taps: 12);
  g('b_late', 1950);
  // Light theme, used by the store images.
  testWidgets('l_menu', (t) => shoot(t, 'l_menu', const MainMenuScreen(), dark: false, at: 1202));
  void l(String name, int level, {int taps = 0}) =>
      g('l_$name', level, taps: taps, dark: false);
  l('complete', 4, taps: 999);
  l('bear', 196);
  l('star', 143);
  l('bfly', 378);
  l('round', 248);
  l('fish', 87);
  l('heart', 94);
  l('shape98', 98);
  l('combo', 192, taps: 12);
  l('ice', 1012);
  l('spin', 1112);
  l('clock', 1312);
  l('ghost', 1412);
  l('god', 1704);
  l('all', 1702);
  testWidgets('l_stickers', (t) async {
    // The game's own twist drawing code, painted large on a clear background.
    await t.runAsync(() async {
      HttpOverrides.global = null;
      await GoogleFonts.pendingFonts([GoogleFonts.nunito(fontWeight: FontWeight.w900)]);
      const u = 40.0, k = 6.0;
      const looks = {
        ArrowTwist.ice: (Color(0xFF9FDCF7), [Offset(4, 1), Offset(3, 1), Offset(2, 1), Offset(2, 2), Offset(1, 2), Offset(0, 2)], 0.0),
        ArrowTwist.spinner: (Color(0xFF3C4636), [Offset(3, 0), Offset(3, 1), Offset(2, 1), Offset(1, 1), Offset(1, 2), Offset(0, 2)], -1.5707963),
        ArrowTwist.countdown: (Color(0xFF3C4636), [Offset(4, 2), Offset(3, 2), Offset(2, 2), Offset(2, 1), Offset(1, 1), Offset(0, 1)], 0.0),
        ArrowTwist.clockwork: (Color(0xFF3C4636), [Offset(3, 2), Offset(3, 1), Offset(2, 1), Offset(1, 1), Offset(0, 1), Offset(0, 2)], 1.5707963),
        ArrowTwist.ghost: (Color(0xFF8B66FF), [Offset(4, 1), Offset(3, 1), Offset(3, 2), Offset(2, 2), Offset(1, 2), Offset(1, 1)], 0.0),
      };
      for (final e in looks.entries) {
        final rec = ui.PictureRecorder();
        final c = Canvas(rec)..scale(k)..translate(u, u * .8);
        final pts = [for (final o in e.value.$2) o * u];
        final body = Path()..moveTo(pts.first.dx, pts.first.dy);
        for (final p in pts.skip(1)) {
          body.lineTo(p.dx, p.dy);
        }
        TwistArt.paintArrow(c, twist: e.key, body: body,
            caret: TwistArt.caretAt(pts.first, e.value.$3, u * 1.25),
            pts: pts, baseColor: e.value.$1, sw: u * .26, cellSize: u,
            background: Colors.transparent, frozen: true, spinLeft: .7,
            countdown: 3, countdownMax: 5, showBadge: false);
        c.save();
        final at = TwistArt.badgeAnchor(pts);
        TwistArt.paintBadge(c, at, u * .52, e.key,
            value: e.key == ArrowTwist.countdown ? 3 : null, fraction: .7);
        c.restore();
        final img = await rec.endRecording().toImage((u * 6 * k).round(), (u * 3.7 * k).round());
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        File('build/store/raw/s_${e.key.name}.png').writeAsBytesSync(png!.buffer.asUint8List());
      }
    });
  });
}
