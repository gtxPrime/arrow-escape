"""Builds the Play Store images in store_listing/ from real light-theme captures
in build/store/raw (see tool/store_capture_test.dart).  Run from the project root.

Only colours from the app's light theme (lib/core/app_colors.dart) are used."""
import math, random, sys
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

RAW, OUT = 'build/store/raw/', 'store_listing/'
W, H = 1920, 1080
CREAM, CREAM2 = (242, 239, 234), (226, 223, 218)
MIST, MIST2 = (225, 230, 219), (203, 212, 197)
SAGE, MOSS, GREEN, FOREST = (168, 181, 162), (130, 144, 121), (94, 107, 86), (60, 70, 54)
WHITE = (255, 255, 255)
GOLD, RED, FLAME = (224, 161, 0), (214, 69, 69), (217, 113, 28)
ICE, TEAL, PINK, GHOST = (47, 143, 203), (0, 168, 150), (224, 64, 138), (139, 102, 255)


def font(size, weight='Black'):
    return ImageFont.truetype(f'assets/fonts/Nunito-{weight}.ttf', size)


def backdrop(a, b, seed, size=(W, H)):
    """Soft vertical fade with faint maze arrows, like the app's menu."""
    w, h = size
    im = Image.new('RGB', (1, 2))
    im.putdata([a, b])
    im = im.resize(size, Image.BICUBIC).convert('RGBA')
    u, rnd = w // 16, random.Random(seed)
    deco = Image.new('RGBA', (w * 2, h * 2), GREEN + (0,))
    d = ImageDraw.Draw(deco)
    for _ in range(15):
        x, y = rnd.randrange(-1, 17) * u * 2, rnd.randrange(-1, h // u + 1) * u * 2
        flat, sw, pts = rnd.random() < .5, w // 80, [(x, y)]
        for _ in range(rnd.randint(1, 3)):
            v = rnd.choice([-1, 1]) * rnd.randint(1, 2) * u * 2
            x, y = (x + v, y) if flat else (x, y + v)
            pts.append((x, y))
            flat = not flat
        c = GREEN + (30,)
        d.line(pts, fill=c, width=sw, joint='curve')
        (px, py), (x, y) = pts[-2:]
        n = max(abs(x - px), abs(y - py))
        dx, dy = (x - px) / n, (y - py) / n
        s = u * .42
        d.line([(x - dx * s - dy * s, y - dy * s + dx * s), (x, y), (x - dx * s + dy * s, y - dy * s - dx * s)], fill=c, width=sw, joint='curve')
    deco = deco.resize(size, Image.LANCZOS)
    # Fade the lines out behind the headline so the words stay clean.
    quiet = Image.new('L', size, 255)
    ImageDraw.Draw(quiet).rounded_rectangle((-w * .1, h * .17, w * .47, h * .83), h // 8, fill=0)
    quiet = quiet.filter(ImageFilter.GaussianBlur(w // 28))
    deco.putalpha(ImageChops.multiply(deco.getchannel('A'), quiet))
    im.alpha_composite(deco)
    return im


def put(im, art, x, y, blur=26, dy=18, op=.22):
    """Pastes art with its top-left at x, y over a soft green shadow."""
    x, y = round(x), round(y)
    m = Image.new('L', im.size, 0)
    m.paste(art.getchannel('A').point(lambda v: int(v * op)), (x, y + dy))
    s = Image.new('RGBA', im.size, FOREST + (0,))
    s.putalpha(m.filter(ImageFilter.GaussianBlur(blur)))
    im.alpha_composite(s)
    layer = Image.new('RGBA', im.size, (0, 0, 0, 0))
    layer.paste(art, (x, y))
    im.alpha_composite(layer)


def rounded(size, r, k=3):
    m = Image.new('L', (size[0] * k, size[1] * k), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, size[0] * k - 1, size[1] * k - 1), r * k, fill=255)
    return m.resize(size, Image.LANCZOS)


def phone(im, name, height, cx, top):
    s = Image.open(f'{RAW}l_{name}.png').convert('RGB')
    s = s.resize((round(s.width * height / s.height), height), Image.LANCZOS)
    b, r = max(5, round(height * .011)), round(height * .05)
    body = Image.new('RGBA', (s.width + 2 * b, height + 2 * b), FOREST + (255,))
    body.putalpha(rounded(body.size, r + b))
    body.paste(s, (b, b), rounded(s.size, r))
    put(im, body, cx - body.width / 2, top)


def twist(kind, width):
    a = Image.open(f'{RAW}s_{kind}.png').convert('RGBA')
    a = a.crop(a.getchannel('A').point(lambda v: 255 if v > 8 else 0).getbbox())
    return a.resize((width, round(a.height * width / a.width)), Image.LANCZOS)


K = 3  # doodles are drawn this much larger, then shrunk smooth


def smooth(pts, closed=False, n=3):
    for _ in range(n):
        out, m = [], len(pts)
        for i in range(m if closed else m - 1):
            (a, b), (c, d) = pts[i], pts[(i + 1) % m]
            out += [(a * .75 + c * .25, b * .75 + d * .25), (a * .25 + c * .75, b * .25 + d * .75)]
        pts = out if closed else [pts[0]] + out + [pts[-1]]
    return pts


def stamp(im, art, cx, cy, angle=0, shade=True):
    if angle:
        art = art.rotate(angle, Image.BICUBIC, expand=True)
    if shade:
        put(im, art, cx - art.width / 2, cy - art.height / 2, 10, 8, .22)
    else:
        layer = Image.new('RGBA', im.size, (0, 0, 0, 0))
        layer.paste(art, (round(cx - art.width / 2), round(cy - art.height / 2)))
        im.alpha_composite(layer)


def splat(im, cx, cy, r, color, seed, drips=3, op=255):
    """A paint splash: gooey blob, flung drops and a few drips."""
    rnd, s = random.Random(seed), int(r * 4)
    m = Image.new('L', (s, s), 0)
    d, c = ImageDraw.Draw(m), s / 2

    def dot(x, y, q):
        d.ellipse((x - q, y - q, x + q, y + q), fill=255)
    dot(c, c, r * .72)
    n = 15
    for i in range(n):
        a = 2 * math.pi * (i + rnd.uniform(-.3, .3)) / n
        far = r * rnd.uniform(.85, 1.35)
        q = r * rnd.uniform(.07, .15)
        d.line((c, c, c + math.cos(a) * far, c + math.sin(a) * far), fill=255, width=int(q * 1.5))
        dot(c + math.cos(a) * far, c + math.sin(a) * far, q)
        if rnd.random() < .6:
            far *= rnd.uniform(1.18, 1.4)
            dot(c + math.cos(a) * far, c + math.sin(a) * far, q * rnd.uniform(.35, .75))
    for i in range(drips):
        x, w = c + r * rnd.uniform(-.55, .55), r * rnd.uniform(.05, .09)
        y = c + r * rnd.uniform(1.05, 1.65)
        d.line((x, c, x, y), fill=255, width=int(w * 2))
        dot(x, y, w * 1.35)
    g = max(2, r / 22)
    m = m.filter(ImageFilter.GaussianBlur(g)).point(lambda v: max(0, min(255, (v - 105) * 6)))
    art = Image.new('RGBA', (s, s), color + (0,))
    art.putalpha(m.point(lambda v: v * op // 255))
    stamp(im, art, cx, cy, 0, False)


def grow(m, r):
    return m.filter(ImageFilter.GaussianBlur(r * .72)).point(lambda v: max(0, min(255, (v - 24) * 22)))


def tag(t, size, fill, seed=0, drop=SAGE, drip=True):
    """Bubble graffiti: bouncing fat letters, ink outline, shine and drips."""
    rnd, f = random.Random(seed), font(size)
    pad = int(size * .42)
    w = round(f.getlength(t)) + pad * 2 + size // 3
    h = round(size * 1.15) + pad * 2
    face, shine = Image.new('L', (w, h), 0), Image.new('L', (w, h), 0)
    x = pad
    for i, ch in enumerate(t):
        adv = f.getlength(ch)
        if ch != ' ':
            g = Image.new('L', (int(adv) + pad * 2, h), 0)
            ImageDraw.Draw(g).text((pad, pad * .75), ch, font=f, fill=255, stroke_width=max(2, size // 34), stroke_fill=255)
            g = g.rotate(rnd.uniform(-7, 7), Image.BICUBIC, center=(pad + adv / 2, h / 2))
            at = (round(x - pad), round(rnd.uniform(-.05, .05) * size))
            full = Image.new('L', (w, h), 0)
            full.paste(g, at)
            face = ImageChops.lighter(face, full)
        x += adv
    # Shine: a sliver along the top-left inside edge of every letter.
    e = max(2, size // 22)
    inner = face.filter(ImageFilter.GaussianBlur(e * .8)).point(lambda v: max(0, min(255, (v - 200) * 6)))
    moved = ImageChops.offset(inner, e, e)
    shine = ImageChops.subtract(inner, moved)
    cut = Image.new('L', (w, h), 0)
    ImageDraw.Draw(cut).rectangle((0, 0, w, h * .47), fill=255)
    shine = ImageChops.multiply(shine, cut)
    ink = grow(face, size / 9)
    if drip:
        d, box = ImageDraw.Draw(ink), face.getbbox()
        for _ in range(max(2, len(t) // 3)):
            dx, q = rnd.uniform(box[0] + size * .3, box[2] - size * .3), size * rnd.uniform(.022, .036)
            y0, y1 = box[3] - size * .1, box[3] + size * rnd.uniform(.16, .3)
            if ink.getpixel((int(dx), int(y0))) > 200:
                d.line((dx, y0, dx, y1), fill=255, width=int(q * 2))
                d.ellipse((dx - q * 1.4, y1 - q * 1.4, dx + q * 1.4, y1 + q * 1.4), fill=255)
    off = max(5, size // 13)
    art = Image.new('RGBA', (w + off, h + off), (0, 0, 0, 0))

    def lay(m, c, at):
        q = Image.new('RGBA', m.size, c + (0,))
        q.putalpha(m)
        art.alpha_composite(q, at)
    lay(ink, drop, (off, off))
    lay(ink, FOREST, (0, 0))
    lay(face, fill, (0, 0))
    lay(shine, WHITE, (0, 0))
    return art.crop(art.getbbox())


def graffiti(im, x, y, lines, angle=4, gap=.17):
    """Stacks tag() lines: (text, size, fill, indent)."""
    for i, (t, size, fill, dx) in enumerate(lines):
        a = tag(t, size, fill, seed=len(t) * 7 + i)
        r = a.rotate(angle, Image.BICUBIC, expand=True)
        put(im, r, x + dx, y, 14, 10, .16)
        y += a.height - round(size * gap)
    return y


def pop(im, cx, cy, t, size, fill, angle=0, seed=1, ink=WHITE):
    """Comic burst sign."""
    f, rnd = font(size), random.Random(seed)
    rx, ry = f.getlength(t) * .5 + size * .95, size * 1.35
    w, h = round(rx * 2 + 40), round(ry * 2 + 40)

    def star(scale, dx=0, dy=0):
        r, n = random.Random(seed), 15
        out = []
        for i in range(n * 2):
            a, q = math.pi * i / n, scale * (r.uniform(.92, 1.06) if i % 2 == 0 else r.uniform(.68, .76))
            out.append(((w / 2 + math.cos(a) * rx * q + dx) * K, (h / 2 + math.sin(a) * ry * q + dy) * K))
        return out
    a = Image.new('RGBA', (w * K, h * K), (0, 0, 0, 0))
    d = ImageDraw.Draw(a)
    for pts, c, sw in ((star(1, 7, 9), FOREST, 6), (star(1), WHITE, 6)):
        d.polygon(pts, fill=c)
        d.line(pts + pts[:2], fill=FOREST, width=sw * K, joint='curve')
    d.polygon(star(.86), fill=fill)
    a = a.resize((w, h), Image.LANCZOS)
    word = tag(t, size, ink, seed, FOREST, False)
    a.alpha_composite(word, ((w - word.width) // 2, (h - word.height) // 2))
    stamp(im, a, cx, cy, angle)


def bubble(im, cx, cy, t, size, angle=0, flip=False, ink=FOREST):
    """Speech bubble with a tail to the lower left (or right when flipped)."""
    f = font(size)
    bw, bh = round(f.getlength(t) + size * 1.3), round(size * 1.75)
    a = Image.new('RGBA', ((bw + 20) * K, (bh + 60) * K), (0, 0, 0, 0))
    d = ImageDraw.Draw(a)
    tx = bw * (.72 if flip else .28)
    lean = 30 if flip else -30
    tail = [(tx - 20, bh - 8), (tx + lean, bh + 42), (tx + 24, bh - 8)]
    box = (10 * K, 8 * K, (bw + 6) * K, bh * K)
    d.rounded_rectangle(box, bh * K // 2, fill=WHITE, outline=FOREST, width=6 * K)
    d.polygon([(x * K, y * K) for x, y in tail], fill=WHITE)
    d.line([(tail[0][0] * K, tail[0][1] * K + 6), (tail[1][0] * K, tail[1][1] * K), (tail[2][0] * K, tail[2][1] * K + 6)], fill=FOREST, width=6 * K, joint='curve')
    a = a.resize((bw + 20, bh + 60), Image.LANCZOS)
    ImageDraw.Draw(a).text((bw / 2 + 8, bh / 2 + 4), t, font=f, fill=ink, anchor='mm')
    stamp(im, a, cx, cy, angle)


def doodle(im, kind, cx, cy, u, color=FOREST, angle=0, fill=None):
    """Marker-pen doodles about [u] pixels wide."""
    n = 200 * K
    a = Image.new('RGBA', (n, n), (0, 0, 0, 0))
    d = ImageDraw.Draw(a)
    sw = max(9, round(1500 / u)) * K

    def P(pts):
        return [(x * K, y * K) for x, y in pts]

    def line(pts, curve=True, closed=False):
        if closed and fill:
            d.polygon(P(smooth(pts, True) if curve else pts), fill=fill)
        q = P(smooth(pts, closed) if curve else pts)
        if closed:
            q = q + q[:2]
        d.line(q, fill=color, width=sw, joint='curve')
        for x, y in (q[0], q[-1]):
            d.ellipse((x - sw / 2, y - sw / 2, x + sw / 2, y + sw / 2), fill=color)
    if kind == 'star':
        line([(100 + math.sin(math.pi * i / 5) * (78 if i % 2 == 0 else 34), 104 - math.cos(math.pi * i / 5) * (78 if i % 2 == 0 else 34)) for i in range(10)], False, True)
    elif kind == 'crown':
        line([(24, 150), (18, 62), (62, 102), (100, 36), (138, 102), (182, 62), (176, 150)], False, True)
        for x, y in ((18, 48), (100, 22), (182, 48)):
            d.ellipse(((x - 11) * K, (y - 11) * K, (x + 11) * K, (y + 11) * K), fill=color)
    elif kind == 'bolt':
        line([(118, 14), (44, 112), (92, 112), (72, 186), (156, 80), (104, 80)], False, True)
    elif kind == 'heart':
        line([(100 + 5.2 * 16 * math.sin(t / 20 * math.pi) ** 3, 92 - 5.2 * (13 * math.cos(t / 20 * math.pi) - 5 * math.cos(t / 10 * math.pi) - 2 * math.cos(t * .15 * math.pi) - math.cos(t / 5 * math.pi))) for t in range(40)], False, True)
    elif kind == 'spiral':
        line([(100 + math.cos(t * .5) * (6 + t * 2.9), 100 + math.sin(t * .5) * (6 + t * 2.9)) for t in range(28)])
    elif kind == 'zig':
        line([(12 + i * 29, 80 if i % 2 else 120) for i in range(7)], False)
    elif kind == 'wave':
        line([(10 + i * 18, 100 + (26 if i % 2 else -26)) for i in range(11)])
    elif kind == 'loop':  # curly arrow
        line([(14, 150), (60, 170), (112, 130), (104, 74), (66, 72), (62, 118), (112, 136), (180, 70)])
        line([(140, 62), (184, 66), (176, 112)], False)
    elif kind == 'rays':
        for t in (-60, -30, 0, 30, 60):
            q = math.radians(t - 90)
            line([(100 + math.cos(q) * 84, 176 + math.sin(q) * 84), (100 + math.cos(q) * 150, 176 + math.sin(q) * 150)], False)
    elif kind == 'swoosh':
        for y, x0, x1 in ((58, 50, 186), (100, 14, 170), (142, 66, 186)):
            line([(x0, y), (x1, y)], False)
    elif kind == 'x':
        line([(40, 40), (160, 160)], False)
        line([(160, 40), (40, 160)], False)
    elif kind == 'o':
        line([(100 + math.cos(i * .7) * 66, 100 + math.sin(i * .7) * 62) for i in range(9)], True, True)
    a = a.resize((round(u),) * 2, Image.LANCZOS)
    stamp(im, a, cx, cy, angle, False)


def note(im, x, y, t, size=50, angle=2, fill=WHITE, ink=FOREST):
    """A strip of paper tape with a caption."""
    f = font(size, 'ExtraBold')
    w, h = round(f.getlength(t) + size * 1.1), round(size * 1.6)
    a = Image.new('RGBA', (w * K, h * K), (0, 0, 0, 0))
    e = 7 * K
    pts = [(0, 0)] + [(w * K, 0)] + [(w * K - (e if i % 2 else 0), h * K * i / 8) for i in range(1, 8)] + [(w * K, h * K), (0, h * K)] + [((e if i % 2 else 0), h * K * i / 8) for i in range(7, 0, -1)]
    ImageDraw.Draw(a).polygon(pts, fill=fill)
    a = a.resize((w, h), Image.LANCZOS)
    ImageDraw.Draw(a).text((w / 2, h / 2), t, font=f, fill=ink, anchor='mm')
    a = a.rotate(angle, Image.BICUBIC, expand=True)
    put(im, a, x, y, 8, 6, .2)


def save(im, name):
    im.convert('RGB').save(OUT + name, optimize=True)
    print(name, im.size)


def s1():
    im = backdrop(CREAM, CREAM2, 1)
    splat(im, 330, 420, 300, MIST2, 3)
    splat(im, 1730, 330, 210, GOLD, 5)
    splat(im, 1010, 880, 170, SAGE, 8, 2)
    phone(im, 'star', 940, 1640, 220)
    phone(im, 'bear', 1180, 1230, 90)
    graffiti(im, 60, 130, [('TAP!', 250, GOLD, 40), ('ESCAPE!', 190, SAGE, 0)])
    note(im, 110, 730, 'Every arrow has a way out', 48, 3)
    pop(im, 1620, 160, 'POP!', 96, RED, 8, 4)
    for k, x, y, u, c, a, f in [('crown', 1230, 66, 124, FOREST, 6, GOLD), ('loop', 830, 930, 170, FOREST, 0, None), ('star', 760, 130, 90, FOREST, 14, WHITE), ('bolt', 850, 700, 110, FOREST, 10, GOLD), ('spiral', 90, 950, 110, MOSS, 0, None), ('swoosh', 440, 960, 150, MOSS, 5, None), ('heart', 1840, 960, 110, FOREST, -12, RED), ('x', 1840, 560, 56, MOSS, 0, None)]:
        doodle(im, k, x, y, u, c, a, f)
    save(im, 'landscape_1.png')


def s2():
    im = backdrop(MIST, MIST2, 2)
    splat(im, 170, 180, 190, GOLD, 11)
    splat(im, 1780, 860, 230, SAGE, 13)
    splat(im, 120, 900, 170, SAGE, 17)
    a = tag('5 NEW ARROWS!', 146, GOLD, 5, WHITE)
    stamp(im, a, 960, 132, 2)
    for i, (kind, name, line, sign, c) in enumerate([
            ('ice', 'Ice', 'Free a neighbour to thaw it', 'BRRR!', ICE),
            ('spinner', 'Twisting', 'Turns with every escape', 'WHIRL!', TEAL),
            ('countdown', 'Countdown', 'Free it before zero', '3..2..1!', FLAME),
            ('clockwork', 'Clockwork', 'Keeps turning on a timer', 'TICK!', PINK),
            ('ghost', 'Ghost', 'Glides through the others', 'BOO!', GHOST)]):
        w, h, gap = 540, 352, 56
        row, col = divmod(i, 3)
        x = (W - (3 if row == 0 else 2) * (w + gap) + gap) // 2 + col * (w + gap)
        y = 268 + row * (h + 48)
        t = Image.new('RGBA', (w, h), WHITE + (255,))
        t.putalpha(rounded((w, h), 40))
        d = ImageDraw.Draw(t)
        d.rounded_rectangle((2, 2, w - 3, h - 3), 40, outline=FOREST, width=6)
        q = twist(kind, 215 if kind == 'spinner' else 290)
        t.alpha_composite(q, (40, 122 - q.height // 2 + 6))
        d.text((w / 2, 252), name, font=font(56), fill=FOREST, anchor='mm')
        d.text((w / 2, 308), line, font=font(34, 'ExtraBold'), fill=GREEN, anchor='mm')
        stamp(im, t, x + w / 2, y + h / 2, [1.6, -1.2, 1.4, -1.5, 1.3][i])
        pop(im, x + w - 92, y + 52, sign, 46, c, [8, -7, 6, 9, -8][i], i + 3)
    for k, x, y, u, c, a, f in [('star', 1720, 130, 100, FOREST, 12, WHITE), ('zig', 250, 640, 0, MOSS, 0, None), ('spiral', 190, 760, 130, FOREST, 0, None), ('bolt', 1730, 760, 130, FOREST, 8, GOLD), ('loop', 200, 960, 150, FOREST, 0, None), ('heart', 1790, 950, 100, FOREST, 14, RED)]:
        if u:
            doodle(im, k, x, y, u, c, a, f)
    save(im, 'landscape_2.png')


def solo(name, seed, tone, lines, cap, shot, arts, signs, paints, bits):
    im = backdrop(*tone, seed)
    for i, (x, y, r, c) in enumerate(paints):
        splat(im, x, y, r, c, seed * 10 + i)
    phone(im, shot, 1330, 1480, 70)
    graffiti(im, 60, 90, lines)
    note(im, 110, 645, cap, 44, 3)
    for kind, x, y, w, a in arts:
        sticker(im, kind, x, y, w, a)
    for t, x, y, size, c, a in signs:
        pop(im, x, y, t, size, c, a, len(t) + seed)
    for k, x, y, u, c, a, f in bits:
        doodle(im, k, x, y, u, c, a, f)
    save(im, name)


def sticker(im, kind, cx, cy, width, angle):
    a = twist(kind, width)
    p = width // 8
    art = Image.new('RGBA', (a.width + 2 * p, a.height + 2 * p), (0, 0, 0, 0))
    art.paste(a, (p, p))
    m = art.getchannel('A').point(lambda v: 255 if v > 60 else 0)
    out = Image.new('RGBA', art.size, FOREST + (0,))
    out.putalpha(grow(m, width / 11))
    w = Image.new('RGBA', art.size, WHITE + (0,))
    w.putalpha(grow(m, width / 19))
    out.alpha_composite(w)
    out.alpha_composite(art)
    stamp(im, out, cx, cy, angle)


def s3():
    solo('landscape_3.png', 3, (CREAM, CREAM2), [('FREEZE!', 205, (159, 220, 247), 0), ('BOO!', 260, (201, 184, 255), 60)],
         'Meet the Ice and Ghost arrows', 'ghost',
         [('ice', 330, 890, 400, 6), ('ghost', 850, 880, 400, -6)],
         [('BRRR!', 1130, 190, 70, ICE, -8), ('WOOO!', 1720, 830, 70, GHOST, 8)],
         [(1180, 760, 210, (201, 184, 255)), (280, 300, 270, MIST2), (1800, 260, 170, SAGE)],
         [('star', 960, 480, 90, FOREST, 12, GOLD), ('wave', 590, 1010, 130, MOSS, 0, None), ('spiral', 1120, 470, 110, FOREST, 0, None), ('heart', 1840, 480, 90, FOREST, 12, RED), ('x', 90, 1010, 50, MOSS, 0, None)])


def s4():
    solo('landscape_4.png', 4, (MIST, MIST2), [('TWIST!', 212, (142, 220, 205), 0), ('TURN!', 235, (246, 170, 205), 60)],
         'Arrows that never sit still', 'spin',
         [('spinner', 330, 880, 320, 0), ('clockwork', 830, 885, 370, 5)],
         [('WHIRL!', 1140, 330, 62, TEAL, -8), ('TICK!', 1740, 830, 76, PINK, 8)],
         [(1170, 780, 210, GOLD), (300, 330, 280, SAGE), (1800, 270, 170, CREAM)],
         [('spiral', 970, 500, 130, FOREST, 0, None), ('loop', 580, 1000, 140, FOREST, 0, None), ('star', 1830, 480, 90, FOREST, -12, WHITE), ('bolt', 1120, 520, 110, FOREST, 10, GOLD), ('zig', 100, 1000, 100, MOSS, 0, None)])


def s5():
    im = backdrop(CREAM, CREAM2, 5)
    splat(im, 340, 380, 290, MIST2, 51)
    splat(im, 1760, 860, 230, RED, 53)
    splat(im, 960, 890, 150, GOLD, 57, 2)
    phone(im, 'bfly', 920, 1650, 240)
    phone(im, 'round', 1160, 1230, 110)
    graffiti(im, 60, 120, [('BOSS', 235, (197, 139, 224), 30), ('BATTLE!', 190, (236, 120, 110), 0)])
    note(im, 110, 730, 'Beat Boss and God levels', 48, 3)
    pop(im, 1650, 160, 'BOOM!', 90, FLAME, 8, 6)
    bubble(im, 930, 780, 'Tick tock...', 48, -4, True)
    for k, x, y, u, c, a, f in [('crown', 1230, 80, 150, FOREST, -5, GOLD), ('bolt', 830, 130, 130, FOREST, 8, GOLD), ('bolt', 1850, 500, 110, FOREST, -8, WHITE), ('heart', 170, 960, 100, FOREST, 10, RED), ('heart', 285, 975, 100, FOREST, 0, RED), ('heart', 400, 960, 100, FOREST, -10, RED), ('star', 640, 960, 90, FOREST, 8, WHITE)]:
        doodle(im, k, x, y, u, c, a, f)
    save(im, 'landscape_5.png')


def s6():
    im = backdrop(MIST, MIST2, 6)
    splat(im, 340, 400, 290, CREAM, 61)
    splat(im, 1190, 720, 240, (255, 176, 200), 63)
    splat(im, 1790, 300, 190, GOLD, 67)
    phone(im, 'combo', 1330, 1480, 70)
    graffiti(im, 60, 120, [('COMBO', 215, GOLD, 30), ('CRAZY!', 205, (246, 150, 185), 20)])
    note(im, 110, 740, 'Tap fast. Hear the notes climb!', 46, 3)
    pop(im, 1080, 560, 'WHAM!', 72, FLAME, -8, 8)
    pop(im, 1735, 830, 'x12!', 104, RED, 9, 12)
    bubble(im, 1120, 880, 'Bonus coins!', 50, 5, True)
    for k, x, y, u, c, a, f in [('star', 1060, 330, 110, FOREST, 12, GOLD), ('star', 1840, 540, 90, FOREST, -10, WHITE), ('bolt', 700, 950, 130, FOREST, 8, GOLD), ('swoosh', 190, 950, 150, FOREST, 5, None), ('spiral', 440, 965, 110, MOSS, 0, None), ('spiral', 1130, 130, 100, FOREST, 0, None)]:
        doodle(im, k, x, y, u, c, a, f)
    save(im, 'landscape_6.png')


def s7():
    im = backdrop(CREAM, CREAM2, 7)
    splat(im, 320, 420, 300, SAGE, 71)
    splat(im, 1790, 250, 190, GOLD, 73)
    splat(im, 860, 920, 140, (159, 220, 247), 77, 2)
    phone(im, 'heart', 880, 1040, 260)
    phone(im, 'clock', 880, 1670, 260)
    phone(im, 'shape98', 1100, 1355, 110)
    graffiti(im, 50, 120, [('2,000', 270, GOLD, 10), ('LEVELS!', 190, WHITE, 0)])
    note(im, 100, 770, 'All of them can be solved', 46, 3)
    pop(im, 1650, 150, 'WOW!', 94, TEAL, 8, 9)
    for k, x, y, u, c, a, f in [('crown', 1355, 80, 150, FOREST, 4, GOLD), ('star', 860, 110, 100, FOREST, 12, WHITE), ('loop', 700, 960, 160, FOREST, 0, None), ('heart', 130, 970, 100, FOREST, 10, RED), ('zig', 330, 975, 130, MOSS, 0, None), ('star', 1868, 960, 80, FOREST, 0, GOLD)]:
        doodle(im, k, x, y, u, c, a, f)
    save(im, 'landscape_7.png')


def s8():
    im = backdrop(MIST, MIST2, 8)
    splat(im, 330, 400, 300, CREAM, 81)
    splat(im, 1170, 780, 230, GOLD, 83)
    splat(im, 1790, 290, 180, SAGE, 87)
    phone(im, 'menu', 1130, 1470, 80)
    graffiti(im, 60, 120, [('PLAY', 245, GOLD, 30), ('DAILY!', 235, SAGE, 0)])
    note(im, 110, 750, 'A fresh puzzle every day', 48, 3)
    pop(im, 1140, 230, 'YAY!', 96, RED, -8, 5)
    pop(im, 1755, 520, '+200!', 70, GOLD, 8, 7)
    bubble(im, 1050, 660, 'Zen mode? Ahhh...', 46, 4, True)
    for k, x, y, u, c, a, f in [('star', 960, 440, 100, FOREST, 12, WHITE), ('heart', 1830, 930, 110, FOREST, 12, RED), ('spiral', 180, 965, 110, FOREST, 0, None), ('wave', 420, 970, 150, MOSS, 0, None), ('loop', 700, 955, 160, FOREST, 0, None), ('star', 1850, 760, 80, FOREST, -8, GOLD)]:
        doodle(im, k, x, y, u, c, a, f)
    save(im, 'landscape_8.png')


def feature():
    im = backdrop(CREAM, CREAM2, 9, (1024, 500))
    splat(im, 190, 210, 150, MIST2, 91)
    splat(im, 940, 130, 90, GOLD, 93)
    splat(im, 560, 420, 75, SAGE, 97, 2)
    phone(im, 'bear', 560, 745, 50)
    graffiti(im, 24, 40, [('ARROW', 116, GOLD, 10), ('ESCAPE', 112, SAGE, 0)])
    note(im, 60, 385, '2,000 arrow puzzles', 32, 3)
    pop(im, 920, 110, 'POP!', 46, RED, 8, 4)
    for kind, x, y, w, a in [('ghost', 945, 270, 140, 5), ('countdown', 945, 415, 140, -5), ('ice', 545, 330, 120, 8)]:
        sticker(im, kind, x, y, w, a)
    for k, x, y, u, c, a, f in [('crown', 745, 37, 70, FOREST, 5, GOLD), ('star', 570, 55, 50, FOREST, 12, WHITE), ('bolt', 555, 430, 60, FOREST, 8, GOLD), ('spiral', 470, 455, 50, MOSS, 0, None)]:
        doodle(im, k, x, y, u, c, a, f)
    save(im, 'feature_graphic.png')


if __name__ == '__main__':
    jobs = {'1': s1, '2': s2, '3': s3, '4': s4, '5': s5, '6': s6, '7': s7, '8': s8, 'f': feature}
    for k in sys.argv[1:] or jobs:
        jobs[k]()
