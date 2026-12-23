"""Synthesises the game's original music loops and sound effects.

Run from the project root:  python tool/make_audio.py
Needs numpy and ffmpeg. Everything is generated, so nothing needs a licence.
Android pauses for a moment whenever it restarts a file, so a perfectly cut
loop still hiccups. Each track therefore ends with TAIL extra bars of soft pads
that fade out while the app starts the next pass, whose opening fades in. There
is no beat in the overlap, so a few milliseconds of jitter cannot be heard.
"""
import subprocess
import sys
import numpy as np

SR = 44100
OUT = "assets/audio/"
rng = np.random.default_rng(7)


def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def env(n, a, d, hold=0.0):
    """Attack / hold / exponential decay, faded to zero at the end."""
    t = np.arange(n) / SR
    e = np.minimum(1, t / max(a, 1e-4)) * np.exp(-np.maximum(0, t - a - hold) / d)
    f = min(n, int(0.02 * SR))
    e[-f:] *= np.linspace(1, 0, f)
    return e


def keys(m, dur, v=1.0):  # soft electric piano
    n = int((dur + 1.2) * SR); t = np.arange(n) / SR; f = hz(m)
    mod = np.sin(2 * np.pi * f * t) * 0.9 * np.exp(-t / 0.35)
    bell = np.sin(2 * np.pi * f * 4 * t) * 0.08 * np.exp(-t / 0.12)
    trem = 1 + 0.12 * np.sin(2 * np.pi * 4.6 * t)
    return v * (np.sin(2 * np.pi * f * t + mod) + bell) * trem * env(n, 0.012, 0.75, dur * 0.35)


def pad(m, dur, v=1.0):
    n = int((dur + 1.5) * SR); t = np.arange(n) / SR; f = hz(m); x = np.zeros(n)
    for det in (-0.12, 0.0, 0.11):
        g = hz(m + det)
        for h, a in ((1, 1), (2, .32), (3, .14), (4, .05)):
            x += a * np.sin(2 * np.pi * g * h * t + rng.uniform(0, 6.28))
    e = np.minimum(1, t / 0.9) * np.minimum(1, np.maximum(0, (dur + 1.5 - t) / 1.5))
    return v * x / 3 * e


def mallet(m, v=1.0):  # kalimba / marimba
    n = int(1.6 * SR); t = np.arange(n) / SR; f = hz(m)
    x = np.sin(2 * np.pi * f * t) * np.exp(-t / 0.42)
    x += 0.28 * np.sin(2 * np.pi * f * 3.93 * t) * np.exp(-t / 0.07)
    x += 0.10 * np.sin(2 * np.pi * f * 2 * t) * np.exp(-t / 0.25)
    return v * x * env(n, 0.003, 5)


def bass(m, dur, v=1.0, bite=0.25):
    n = int((dur + 0.15) * SR); t = np.arange(n) / SR; f = hz(m)
    x = np.sin(2 * np.pi * f * t) + bite * np.sin(4 * np.pi * f * t) * np.exp(-t / .2)
    return v * np.tanh(1.3 * x) * env(n, 0.008, 0.5, dur * 0.6)


def kick(v=1.0):
    n = int(0.32 * SR); t = np.arange(n) / SR
    return v * np.sin(2 * np.pi * (48 * t + 70 * 0.035 * (1 - np.exp(-t / 0.035)))) * env(n, 0.002, 0.10)


def noise(n, lo, hi):
    X = np.fft.rfft(rng.standard_normal(n)); f = np.fft.rfftfreq(n, 1 / SR)
    X *= 1 / (1 + (lo / np.maximum(f, 1)) ** 4) / (1 + (f / hi) ** 4)
    x = np.fft.irfft(X, n); return x / np.max(np.abs(x))


def hat(v=1.0, d=0.03):
    n = int(0.12 * SR); return v * noise(n, 6000, 12000) * env(n, 0.001, d)


def snap(v=1.0):
    n = int(0.22 * SR); t = np.arange(n) / SR
    return v * (0.7 * noise(n, 900, 5000) * np.exp(-t / 0.05) + 0.4 * np.sin(2 * np.pi * 190 * t) * np.exp(-t / 0.04)) * env(n, 0.001, 1)


TAIL = 2  # bars


class Loop:
    def __init__(s, bpm, bars):
        s.beat = 60 / bpm; s.bars = bars
        s.n = int(round((bars + TAIL + 1) * 4 * s.beat * SR))  # + a spare bar, cut off
        s.dry = np.zeros((s.n, 2)); s.wet = np.zeros((s.n, 2))

    def add(s, x, beat, gain=1.0, pan=0.0, send=0.2):
        i = (int(round(beat * s.beat * SR)) + np.arange(len(x))) % s.n
        lr = np.array([np.cos((pan + 1) * np.pi / 4), np.sin((pan + 1) * np.pi / 4)]) * 1.414
        y = x[:, None] * lr * gain
        np.add.at(s.dry, i, y); np.add.at(s.wet, i, y * send)

    def finish(s, chords, gain, secs, lp, rms):
        for b in range(TAIL):  # pads only: this part overlaps the next pass
            for k, m in enumerate(chords[b][0]):
                s.add(pad(m, 4 * s.beat), (s.bars + b) * 4, gain * 1.6, (k - 1.5) * .4, .5)
        ov = int(round(TAIL * 4 * s.beat * SR)); end = int(round((s.bars + TAIL) * 4 * s.beat * SR))
        x = master(s.render(secs, lp)[:end], rms)
        ramp = np.sin(np.linspace(0, np.pi / 2, ov))[:, None]
        x[:ov] *= ramp; x[-ov:] *= ramp[::-1]
        print(f"overlap {ov / SR:.2f}s")
        return x

    def render(s, secs=1.8, lp=9000):
        n = min(s.n, int(secs * 2.5 * SR)); t = np.arange(n) / SR
        out = s.dry.copy(); f = np.fft.rfftfreq(s.n, 1 / SR)
        for ch in range(2):
            ir = np.zeros(s.n); ir[:n] = rng.standard_normal(n) * np.exp(-t / (secs / 3))
            ir /= np.sqrt(np.sum(ir ** 2))
            H = np.fft.rfft(ir) / (1 + (f / 3800) ** 2) / (1 + (180 / np.maximum(f, 1)) ** 2)
            out[:, ch] += np.fft.irfft(np.fft.rfft(s.wet[:, ch]) * H, s.n)
            X = np.fft.rfft(out[:, ch]) / (1 + (f / lp) ** 4) / (1 + (30 / np.maximum(f, 1)) ** 4)
            out[:, ch] = np.fft.irfft(X, s.n)
        return out


def master(x, rms_db, peak=0.89):
    x = x * 10 ** (rms_db / 20) / np.sqrt(np.mean(x ** 2))
    return np.tanh(x / peak) * peak


def save(name, x, q=4):
    if x.ndim == 1: x = np.stack([x, x], 1)
    pcm = (np.clip(x, -1, 1) * 32767).astype("<i2").tobytes()
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "s16le", "-ar", str(SR), "-ac", "2",
                    "-i", "-", "-c:a", "libvorbis", "-q:a", str(q), OUT + name], input=pcm, check=True)
    print(f"{name}: {len(x)/SR:.1f}s rms {20*np.log10(np.sqrt(np.mean(x**2))+1e-9):.1f}dB peak {np.max(np.abs(x)):.2f}")


def menu():
    L = Loop(84, 16)
    ch = [([53, 60, 64, 69], 41), ([50, 57, 60, 65], 38), ([46, 58, 62, 65], 34), ([48, 58, 62, 67], 36)]
    ch = ch + [([53, 60, 64, 69], 41), ([57, 60, 64, 67], 45), ([46, 58, 62, 69], 34), ([48, 55, 64, 67], 36)]
    tune = [(0, 81), (1.5, 79), (2, 77), (4, 76), (5.5, 77), (6, 72), (8, 74), (9.5, 77), (10, 81), (12, 79), (14, 76),
            (16, 84), (17.5, 81), (18, 79), (20, 79), (21.5, 76), (22, 72), (24, 74), (25, 77), (26, 74), (28, 72), (30, 67)]
    for rep in range(2):
        for b, (c, r) in enumerate(ch):
            at = (rep * 8 + b) * 4
            for k, m in enumerate(c):
                L.add(pad(m, 4 * L.beat), at, .10, (k - 1.5) * .4, .5)
                L.add(keys(m + 12, 1.2, .5), at + [0, .5, 1, 1.5][k], .14, (k - 1.5) * .3, .4)
                L.add(keys(m + 12, 1.0, .4), at + [2.5, 3, 2, 3.5][k], .11, (1.5 - k) * .3, .4)
            L.add(bass(r, 2 * L.beat), at, .30, 0, .05); L.add(bass(r, L.beat), at + 2.5, .20, 0, .05)
        for t, m in tune:
            if rep == 1 and t % 4 == 1.5: continue
            L.add(mallet(m, .9), rep * 32 + t, .24, .15, .55)
            if rep: L.add(mallet(m - 12, .5), rep * 32 + t + .5, .14, -.4, .6)
    for b in range(64):
        L.add(hat(.5, .02), b + .5, .035, .3, .2)
    save("menu_theme.ogg", L.finish(ch, .10, 2.6, 8000, -20))


def game():
    L = Loop(96, 24)
    A = [([57, 60, 64, 71], 45), ([50, 60, 65, 69], 38), ([55, 59, 65, 69], 43), ([48, 59, 64, 67], 36)]
    B = [([53, 57, 60, 64], 41), ([52, 59, 62, 67], 40), ([50, 57, 60, 65], 38), ([55, 60, 62, 65], 43)]
    form = [A, A, B, A, B, A]
    tunes = {0: [(2, 76), (2.5, 79), (3.5, 76), (6, 77), (7, 74), (10, 74), (10.5, 71), (12, 72)],
             2: [(0, 81), (1.5, 79), (2, 76), (4, 79), (6, 74), (8, 77), (9.5, 76), (10, 72), (12, 74), (14, 71)],
             3: [(1, 72), (2, 76), (3, 79), (5, 77), (6, 74), (9, 74), (10, 71), (12, 67), (13, 72)],
             4: [(0, 81), (1, 84), (2, 81), (4, 79), (5.5, 76), (8, 77), (9, 81), (10, 77), (12, 74), (13.5, 79)]}
    for s, prog in enumerate(form):
        for b, (c, r) in enumerate(prog):
            at = (s * 4 + b) * 4
            for k, m in enumerate(c):
                L.add(keys(m, 1.6, .8), at + k * .03, .15, (k - 1.5) * .35, .3)
                L.add(keys(m, .7, .6), at + 2.5 + k * .02, .11, (k - 1.5) * .35, .3)
                if s >= 2: L.add(pad(m + 12, 4 * L.beat), at, .035, (1.5 - k) * .5, .6)
            for t, d, v in ((0, 1.2, .34), (1.5, .4, .20), (2.5, 1.0, .28)):
                L.add(bass(r, d * L.beat), at + t, v, 0, .03)
            if s == 0 and b < 2: continue
            for t in (0, 2.5): L.add(kick(), at + t, .34, 0, .02)
            for t in (1, 3): L.add(snap(), at + t, .085, .05, .25)
            for t in range(8):
                L.add(hat(.8 if t % 2 else .5), at + t * .5 + (.06 if t % 2 else 0), .045, .25, .1)
        for t, m in tunes.get(s, []):
            L.add(mallet(m, .8), s * 16 + t, .20, -.2 + .05 * (m % 7), .5)
    save("game_theme.ogg", L.finish(A, .06, 1.8, 7500, -20))


def boss():
    L = Loop(112, 24)
    P = [([50, 57, 62, 65], 38), ([50, 58, 62, 65], 34), ([50, 55, 58, 62], 43), ([49, 57, 61, 64], 45)]
    tune = {2: [(0, 74), (1.5, 77), (3, 76), (4, 74), (7, 72), (8, 70), (9.5, 74), (11, 79), (12, 76), (14, 73)],
            3: [(0, 81), (1.5, 77), (3, 74), (4, 77), (6, 74), (8, 79), (9.5, 77), (11, 74), (12, 76), (13, 73), (14, 69)]}
    for s in range(6):
        for b, (c, r) in enumerate(P):
            at = (s * 4 + b) * 4
            for k, m in enumerate(c): L.add(pad(m, 4 * L.beat), at, .085, (k - 1.5) * .5, .45)
            for t in range(8):
                L.add(bass(r + (12 if t in (3, 6) else 0), .38 * L.beat, 1, .5), at + t * .5, .23, 0, .02)
            seq = [0, 1, 2, 3, 2, 1, 3, 2]
            if s != 0:
                for t in range(16):
                    L.add(mallet(c[seq[t % 8]] + 12 + (12 if s == 5 else 0), .7 if t % 4 else 1), at + t * .25, .085, .5 * np.sin(t), .35)
            for t in ((0, 2) if s in (0, 4) else (0, 1.5, 2, 3.5)): L.add(kick(), at + t, .36, 0, .02)
            if s not in (0, 4):
                for t in (1, 3): L.add(snap(), at + t, .12, 0, .3)
            for t in range(8): L.add(hat(.7 if t % 2 else .45), at + t * .5, .05, -.25, .1)
        for t, m in tune.get(s % 4 if s < 4 else s - 2, []):
            L.add(keys(m, .6), s * 16 + t, .15, .1, .45)
    save("boss_theme.ogg", L.finish(P, .085, 1.6, 9000, -20))


def sfx():
    def mix(parts, secs):
        x = np.zeros(int(secs * SR))
        for at, y in parts:
            i = int(at * SR); y = y[:len(x) - i]; x[i:i + len(y)] += y
        x[-800:] *= np.linspace(1, 0, 800)
        return x / np.max(np.abs(x))
    save("block.ogg", .55 * mix([(0, kick(1)), (0, mallet(48, .5)), (.0, snap(.25))], .3))
    save("life_lost.ogg", .6 * mix([(0, mallet(69)), (.11, mallet(65)), (.22, mallet(60)), (.22, kick(.5))], .9))
    save("thaw.ogg", .45 * mix([(0, mallet(91, .7)), (.05, mallet(96, .8)), (.11, mallet(103, .6)), (0, hat(.25, .05))], .7))
    save("level_complete.ogg", .7 * mix([(k * .09, mallet(m)) for k, m in enumerate((72, 76, 79, 84))] +
         [(.42, mallet(m, .7)) for m in (72, 79, 84, 88)] + [(.42, keys(60, .8, .5))], 1.9))
    save("game_over.ogg", .6 * mix([(k * .2, keys(m, .5)) for k, m in enumerate((67, 63, 60))] + [(.6, keys(48, .7, .7))], 1.9))


def juice():
    """Rising combo notes (C pentatonic, fits every track), a streak shimmer and a coin."""
    def mix(parts, secs):
        x = np.zeros(int(secs * SR))
        for at, y in parts:
            i = int(at * SR); y = y[:len(x) - i]; x[i:i + len(y)] += y
        x[-900:] *= np.linspace(1, 0, 900)
        return x / np.max(np.abs(x))
    scale = [72, 74, 76, 79, 81, 84, 86, 88, 91, 93, 96, 98]
    for k, m in enumerate(scale):
        save(f"note_{k}.ogg", .55 * mix([(0, mallet(m)), (0, kick(.35)), (.045, mallet(m + 12, .3 + .03 * k)),
                                         (0, hat(.10 + .012 * k, .03))], .55))
    save("streak.ogg", .55 * mix([(j * .045, mallet(m, .5 + .05 * j)) for j, m in enumerate((72, 76, 79, 84, 88, 91, 96))] +
                                 [(.30, hat(.35, .09)), (0, kick(.8))], 1.0))
    save("coin.ogg", .4 * mix([(0, mallet(95, .7)), (.055, mallet(100))], .4))


for f in (menu, game, boss, sfx, juice):
    if len(sys.argv) < 2 or f.__name__ in sys.argv[1:]:
        f()
