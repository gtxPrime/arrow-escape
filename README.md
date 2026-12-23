<div align="center">

<img src="assets/images/logo.png" alt="Arrow Escape logo" width="120" height="120" />

# Arrow Escape

**Tap an arrow, send it off the board, find the right order. A 2,000-level puzzle game built with Flutter and Flame.**

<p>
  <a href="https://github.com/gtxPrime/arrow-escape/stargazers"><img src="https://img.shields.io/github/stars/gtxPrime/arrow-escape?style=for-the-badge&color=yellow" alt="Stars" /></a>
  <a href="https://github.com/gtxPrime/arrow-escape/network/members"><img src="https://img.shields.io/github/forks/gtxPrime/arrow-escape?style=for-the-badge&color=orange" alt="Forks" /></a>
  <a href="https://github.com/gtxPrime/arrow-escape/issues"><img src="https://img.shields.io/github/issues/gtxPrime/arrow-escape?style=for-the-badge&color=blue" alt="Issues" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT_%2B_Attribution-brightgreen?style=for-the-badge" alt="License: MIT with attribution" /></a>
  <img src="https://img.shields.io/badge/Platform-Android-3DDC84?logo=android&logoColor=white&style=for-the-badge" alt="Platform: Android" />
</p>

<a href="https://play.google.com/store/apps/details?id=com.arrowx.escape"><b>Get it on Google Play</b></a> · <a href="https://github.com/gtxPrime/arrow-escape/releases/latest"><b>GitHub releases</b></a>

<img src="store_listing/feature_graphic.png" alt="Arrow Escape banner" width="100%" />

</div>

## Contents

- [About](#about)
- [What's new](#whats-new)
- [Screenshots](#screenshots)
- [How to play](#how-to-play)
- [Arrow types](#arrow-types)
- [Levels](#levels)
- [Formulas](#formulas)
- [How levels are made](#how-levels-are-made)
- [Build it yourself](#build-it-yourself)
- [Tests and tools](#tests-and-tools)
- [License and credit](#license-and-credit)

## About

Every arrow has a way out, but only if nothing is in front of it. Clear one path, open the next, and empty the board before you run out of hearts.

- **2,000 levels**, all shipped inside the app and all solvable
- **Five twist arrows** from level 1001: Ice, Twisting, Countdown, Clockwork and Ghost
- **Boss and God levels** with filled shapes and, later on, a timer
- **Combos** with rising notes, sparks and bonus coins
- **Daily Puzzle**, the same for everyone on a given date, and **Zen mode** with no hearts to lose
- **Hints and undo**, paid with coins or a rewarded ad
- **Light and dark themes**, pinch to zoom, and switches for music, sound, vibration and visual effects

## What's new

### 1.3.10

- The Nunito font is bundled, so a first launch without internet looks right
- Combo praise ("Unstoppable!") is readable in the light theme

### Up to 1.3.9

- 500 new levels (1501–2000)
- Five twist arrows, each introduced on its own level
- Combo meter, sparks, board shake and a rising musical scale
- New music that loops without a gap, and new sound effects
- Refreshed dark theme and menus
- Level 241 restored to its full 137 arrows, with every arrow reachable
- Daily Puzzle and Zen mode
- Undo, and hints that search from your current position, so they never lead into a dead end

## Screenshots

| | |
|---|---|
| ![Tap and escape](store_listing/landscape_1.png) | ![Five new arrows](store_listing/landscape_2.png) |
| ![Boss battles](store_listing/landscape_5.png) | ![Combos](store_listing/landscape_6.png) |

## How to play

1. Find an arrow with a clear path in front of its head.
2. Tap it. It slides out along its own body and off the board.
3. Clear every arrow to win.

Tapping a blocked arrow costs one of your three hearts. Tapping a locked or frozen arrow is free. If no arrow can move, the game says so and offers undo or restart.

## Arrow types

| Arrow | From level | Rule |
|---|---|---|
| Plain | 1 | Leaves when its path to the edge is clear |
| Colour pair | 16 (previewed in the tutorial) | Both arrows leave together, so both need a clear path |
| Shell | 501 | Outline arrows in groups. Locked ones open after enough of the group has left |
| ❄️ Ice | 1001 | Frozen until an arrow touching it escapes |
| 🌀 Twisting | 1101 | Turns to its next side every time an arrow escapes |
| 💣 Countdown | 1201 | Loses 1 per move. At zero you lose a heart and it resets |
| ⏰ Clockwork | 1301 | Turns on a timer, every 4, 3 or 2 seconds |
| 👻 Ghost | 1401 | Passes through other arrows, but still obeys direction dots |

**Direction dots** on the board bend an arrow's path up, down, left or right. A neutral dot does not. Each dot is used up by the arrow that crosses it.

## Levels

Levels 1–3 are the tutorial. After that, a seven-level cycle repeats:

```
Position:  1       2       3       4      5       6       7
Type:      Normal  Normal  Normal  BOSS   Normal  Normal  GOD
```

$$p = \big((n - 4) \bmod 7\big) + 1$$

Level $n$ is a Boss level when $p = 4$ and a God level when $p = 7$.

| File | Levels | Size | Contents |
|---|---|---|---|
| `assets/levels.bin` | 1–500 | 741 KB | Plain arrows, colour pairs, dots |
| `assets/levels_v3.bin` | 501–1500 | 2,269 KB | Adds shells |
| `assets/levels_v4.bin` | 1501–2000 | 1,123 KB | Same format, harder shells |

Twists are not stored in these files. They are added when a level loads, and the result is the same on every device.

## Formulas

These are taken from the code. $n$ is the level number, $A$ the number of arrows, and $\text{clamp}(x, a, b)$ keeps $x$ between $a$ and $b$.

### Grid size

| Level type | Side length |
|---|---|
| Tutorial (1–3) | $10$ |
| Normal, $n < 20$ | $\text{clamp}\big(15 + \text{round}((n - 4) \cdot \tfrac{9}{15}),\ 15,\ 24\big)$ |
| Normal, $n \ge 20$ | $\text{clamp}\big(25 + \text{round}((n - 20) \cdot \tfrac{10}{480}),\ 25,\ 35\big)$ |
| Boss or God, $c$-th of its type | $\text{clamp}\big(27 + \text{round}((c - 1) \cdot \tfrac{13}{19}),\ 27,\ 40\big)$ |

Four levels (213, 395, 437 and the shell lesson at 501) use their own sizes.

### Timers

God levels are timed after level 100 and Boss levels after level 200. Results are in seconds, rounded. Zen mode has no timer.

$$T_{\text{God}} = \text{clamp}\!\left(45 - \tfrac{20(n-100)}{400},\ 25,\ 45\right) + \text{clamp}\!\left(2.5 - \tfrac{n-100}{400},\ 1.5,\ 2.5\right) \cdot A$$

$$T_{\text{Boss}} = \text{clamp}\!\left(40 - \tfrac{20(n-200)}{300},\ 20,\ 40\right) + \text{clamp}\!\left(2.2 - \tfrac{0.8(n-200)}{300},\ 1.4,\ 2.2\right) \cdot A$$

Continuing after time runs out gives time for the $R$ arrows still on the board:

$$C_{\text{God}} = 20 + \text{clamp}\!\left(2.2 - \tfrac{0.7(n-100)}{400},\ 1.5,\ 2.2\right) \cdot R$$

$$C_{\text{Boss}} = 15 + \text{clamp}\!\left(2.0 - \tfrac{0.6(n-200)}{300},\ 1.4,\ 2.0\right) \cdot R$$

### Stars and coins

| Hearts lost | 0 | 1 | 2 or more |
|---|---|---|---|
| Stars | ★★★ | ★★ | ★ |

$$\text{First clear} = 100 + 50 \cdot \text{hearts left}$$

| Source | Coins |
|---|---|
| First clear | 150, 200 or 250 |
| Replaying a cleared level | 20 |
| Zen level | 25 |
| Daily Puzzle, on day $d$ of a streak | $200 + 20 \cdot \text{clamp}(d - 1,\ 0,\ 10)$ |

A rewarded ad can double the level coins, but not the combo bonus.

| Spending | Coins |
|---|---|
| Undo (up to 30 steps back, hearts are not refunded) | 40 |
| Hint | 60 |
| Continue after game over (at most 2 per attempt) | 150 |

### Combo

The combo grows by 1 for each move made within **2.5 s** of the last one. Coins need a quicker **1.6 s**. For the $k$-th quick escape in a row after the first:

$$\text{Bonus} = 5 \cdot \min(k,\ 6)$$

So a chain pays 5, 10, 15, 20, 25, then 30 for every further escape. Each combo step plays the next of 12 rising notes.

| Combo | 3 | 5 | 8 | 12 | 16 |
|---|---|---|---|---|---|
| Praise | Nice! | Great! | Amazing! | Unstoppable! | Legendary! |

### Daily Puzzle

The pool $P$ holds every Normal level from 15 to 300, and $D$ is the number of days since 1 January 2024:

$$\text{index} = \big((D \cdot 2654435761)\ \&\ \text{0x7fffffff}\big) \bmod |P|$$

### Twists

How far the difficulty has ramped up:

$$r = \text{clamp}\!\left(\frac{n - 1001}{999},\ 0,\ 1\right)$$

Each level holds at least $m$ of every twist met so far, where $m$ is 1 on Normal, 2 on Boss and 3 on God levels. The level that introduces a twist uses only that twist, with $m + 2$ of them. On other levels, extras are added up to:

$$\text{Target} = \text{clamp}\big(\text{round}(A \cdot (0.03 + 0.05m + 0.12r)),\ 3,\ 3 + 5m + \text{round}(9r)\big)$$

A very crowded board may end up with fewer if no safe place is left.

| Setting | Value |
|---|---|
| Countdown start, for an arrow leaving at step $s$ of the solution (counted from 0) | $s + 2 + \text{round}(5(1 - r)) + \text{random}\{0, 1, 2\}$ |
| Chance to keep each side beyond two on a turning arrow | $0.25 + 0.75r$ |
| Clockwork turn time | 4 s below level 1500, 3 s below 1800, then 2 s |
| Random seed | $7919n + 17$ |

### Shell locks

In a group of $N$ shells with $K$ locked, the first $N - K$ start open. The shell at position $i$, counting from 0 in solution order, opens after $i$ shells from its group have left:

$$\text{required}(i) = \begin{cases} 0 & i < N - K \\ i & i \ge N - K \end{cases}$$

For example, with $N = 10$ and $K = 3$, the locked shells open after 7, 8 and 9 clears.

| Levels | Groups | Group size | Most locked per group |
|---|---|---|---|
| 502–560 | 1–2 | 2–4 | 1 |
| 561–630 | 1–2 | 3–5 | 1 |
| 631–700 | 2–3 | 3–5 | 2 |
| 701–780 | 2–3 | 4–6 | 2 |
| 781–860 | 2–4 | 4–7 | 3 |
| 861–950 | 3–4 | 5–7 | 3 |
| 951–1050 | 3–5 | 5–8 | 4 |
| 1051–1150 | 4–5 | 6–9 | 4 |
| 1151–1300 | 4–6 | 6–9 | 5 |
| 1301–2000 | 5–6 | 7–10 | 5 |

These are the generator's targets. It relaxes them when a board would not be solvable.

### Ads

A full-screen ad can only show after tapping **Next Level**, and only when all of these are true:

- the level is 8 or higher
- at least 3 levels were finished since the last one
- at least 180 s have passed since the app opened
- at least 100 s have passed since any full-screen ad

A failed ad load is retried after $\min(300,\ 15 \cdot 2^{a})$ seconds, where $a$ is the number of failed tries before it. Rewards are only given for rewarded ads watched to the end.

## How levels are made

```mermaid
graph TD
    A["Seed = 103n + 51"] --> B["Pick a board shape"]
    B --> C["Place arrows backwards from an empty board"]
    C --> D["Fill gaps with short arrows"]
    D --> E["Add direction dots"]
    E --> F["Link colour pairs"]
    F --> G{"Solvable?"}
    G -- "No" --> C
    G -- "Yes" --> H["Turn some arrows into shells (501+)"]
    H --> I["Save in a .bin file"]
    I --> J["Add twists when the level loads (1001+)"]
    J --> K["Replay the solution with every twist active"]
```

`lib/game/board_sim.dart` holds the rules as plain Dart, with no Flutter code. The solver, the hint button, twist placement and the tests all use it. It tries the stored solution first, then falls back to a depth-first search with a step limit.

A twist is only kept when the level's own solution still works with it. If every move is stuck because a Twisting arrow faces the wrong way, the game turns it to a clear side, so a turn alone can never strand you.

## Build it yourself

### Requirements

| Tool | Version |
|---|---|
| Flutter | A recent stable release |
| JDK | 17 |
| Android SDK | Set up through `flutter doctor` |

Android is the only platform set up in this repository.

### Setup

```bash
git clone https://github.com/gtxPrime/arrow-escape.git
cd arrow-escape
flutter pub get
```

**1. Ad IDs.** Copy the example file. It contains Google's public test IDs, so it works as it is:

```bash
cp lib/core/ad_secrets_example.dart lib/core/ad_secrets.dart
```

Then set your own AdMob app ID in `android/local.properties`. Don't skip this in a fork: without it, the build uses the original project's app ID.

```properties
admobAppId=ca-app-pub-XXXXXXXXXXXXXXXX~XXXXXXXXXX
```

**2. Firebase.** The app uses Crashlytics. Create a Firebase project, add an Android app, and put its `google-services.json` in `android/app/`. The build needs this file.

**3. Your own app ID.** To publish a fork, change `applicationId` in `android/app/build.gradle.kts`, and `packageId` and `appName` in `lib/core/constants.dart`.

**4. Signing (release only).** Create `android/key.properties`:

```properties
storeFile=/path/to/your.jks
storePassword=...
keyAlias=...
keyPassword=...
```

> [!WARNING]
> Never commit `ad_secrets.dart`, `google-services.json`, `key.properties` or your keystore. They are already in `.gitignore`.

### Run and build

| Goal | Command |
|---|---|
| Run on a device | `flutter run` |
| APK | `flutter build apk --release` |
| Smaller APKs per device type | `flutter build apk --split-per-abi --release` |
| Play Store bundle | `flutter build appbundle --release` |

Debug builds use Google's test ads and unlock every level.

### Main settings

Most numbers above live in `lib/core/constants.dart`: coin prices, combo timing, ad pacing, grid sizes and the level cycle. `enableAdMob` is on by default and `enableUnityAds` is off.

### Project layout

```
lib/
  ads/              Consent, banners, full-screen and rewarded ads
  core/             Constants, colours, audio, music looping
  data/
    level_generator/  Board shapes and level generators (V2, V3)
    twists/           Twist placement for levels 1001+
    repositories/     Level loading and saved progress
  game/             Flame board, rules, solver, twist art, effects
  screens/          Splash, menu, level select, game, settings
  widgets/          Shared UI
assets/             Levels, audio, fonts, logo
tool/               Scripts for the music, sounds and store images
store_listing/      Play Store text and images
test/               Tests and level-building scripts
```

### Built with

| Purpose | Package |
|---|---|
| Game engine and audio | `flame`, `flame_audio` |
| State | `provider` |
| Saved progress | `shared_preferences` |
| UI | `google_fonts` (Nunito), `flutter_animate`, `confetti`, `lucide_icons_flutter` |
| Ads | `google_mobile_ads`, `unity_ads_plugin` |
| Crash reports and updates | `firebase_crashlytics`, `in_app_update` |

## Tests and tools

```bash
flutter analyze lib
flutter test test/level_reachable_test.dart test/twist_levels_test.dart test/twist_play_test.dart test/music_player_test.dart test/font_bundle_test.dart
```

| Test | Checks |
|---|---|
| `level_reachable_test.dart` | Every arrow in all 2,000 levels can be tapped, boards are filled, and 1–1000 are solvable |
| `twist_levels_test.dart` | Twisted levels follow the twist rules and stay solvable |
| `twist_play_test.dart` | Twist rules during play |
| `music_player_test.dart` | Music hands over between loops |
| `font_bundle_test.dart` | Fonts load without internet |

> [!CAUTION]
> Don't run plain `flutter test`. Some older files in `test/` are level-building scripts that overwrite the level files in `assets/`.

| Tool | Makes |
|---|---|
| `tool/make_audio.py` | Music and most sound effects (needs `numpy` and `ffmpeg`) |
| `tool/make_store_images.py` | The images in `store_listing/` (needs `Pillow`) |
| `tool/store_capture_test.dart` | The game captures those images use. Copy it into `test/` to run it |

## License and credit

Arrow Escape uses the **MIT License with one extra condition: you must credit this project**. See [LICENSE](LICENSE) for the full terms.

You can use, change, publish and sell your own version. In return:

- **Keep** the copyright notice and the license text.
- **Show visible credit** with a working link to this repository. If you share code, put it in your README. If you share an app or website, put it somewhere users can find it, such as an About, Credits or Settings screen.
- **Don't hide or remove** the credit, or suggest that the original author endorses your version.

Copy and paste for a README:

```markdown
Based on [Arrow Escape](https://github.com/gtxPrime/arrow-escape) by [gtxPrime](https://github.com/gtxPrime)
```

Copy and paste for an app:

```
Based on Arrow Escape by gtxPrime
https://github.com/gtxPrime/arrow-escape
```

Third-party packages, fonts and sounds keep their own licenses. Nunito is under the SIL Open Font License.

## Star history

<div align="center">
  <a href="https://star-history.com/#gtxPrime/arrow-escape&Date">
    <img src="https://api.star-history.com/svg?repos=gtxPrime/arrow-escape&type=Date" alt="Star history chart" />
  </a>
</div>
