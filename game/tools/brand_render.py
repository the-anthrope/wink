#!/usr/bin/env python3
"""Draws the game's splash screen and app icons into game/assets/brand/.

Everything is drawn here (no outside art):

- the background: a dark field at night with a warm glow low on the
  horizon, drifting smoke, the contour lines of a map table, film grain and
  a vignette;
- the emblem: a bevelled steel shield edged in amber, a glowing star over
  two stencil-cut rank chevrons, inside a rangefinder ring;
- the title in the game's heading face, Oxanium ExtraBold (OFL), set a
  little tight, solid cream over a soft dark separation shadow (no glow,
  no wear: Codex's type guide); a rule and the subtitle in Chakra Petch
  under it, and thin corner brackets.

The splash leaves room under the tagline for the loading bar that
game/boot/loader.gd draws over this picture (at 83% of its height).

Run: python game/tools/brand_render.py   (needs Pillow and NumPy)
"""
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
GAME = os.path.normpath(os.path.join(HERE, ".."))
OUT = os.path.join(GAME, "assets", "brand")
TITLE_FONT = os.path.join(GAME, "assets", "fonts", "Oxanium-Variable.ttf")
LABEL_FONT = os.path.join(GAME, "assets", "fonts", "ChakraPetch-SemiBold.ttf")


def title_font(size):
    """Oxanium at ExtraBold (its only axis is weight)."""
    f = ImageFont.truetype(TITLE_FONT, size)
    f.set_variation_by_axes([800])
    return f

OLIVE = (38, 44, 34)
AMBER = (240, 176, 52)
AMBER_HI = (255, 206, 104)
AMBER_DK = (150, 92, 18)
INK = (236, 232, 220)
RNG = np.random.default_rng(2031)


# --- Helpers ---------------------------------------------------------------------

def noise(w, h, cells, rng=RNG):
    """Smooth value noise in 0..1: a coarse random grid blown up bicubically."""
    small = (rng.random((max(2, int(h / w * cells)) + 2, cells + 2)) * 255).astype(np.uint8)
    img = Image.fromarray(small, "L").resize((w, h), Image.BICUBIC)
    return np.asarray(img, dtype=np.float32) / 255.0


def fbm(w, h, base, octaves=4, rng=RNG):
    out = np.zeros((h, w), np.float32)
    amp, total = 1.0, 0.0
    cells = base
    for _ in range(octaves):
        out += noise(w, h, cells, rng) * amp
        total += amp
        amp *= 0.5
        cells *= 2
    return out / total


def gradient_fill(size, mask, top, bottom, y0=None, y1=None):
    """An RGBA image filled with a vertical gradient wherever mask is set."""
    w, h = size
    y0 = 0 if y0 is None else y0
    y1 = h if y1 is None else y1
    t = np.clip((np.arange(h, dtype=np.float32) - y0) / max(1.0, y1 - y0), 0, 1)[:, None]
    rgb = np.zeros((h, w, 3), np.float32)
    for c in range(3):
        rgb[..., c] = top[c] + (bottom[c] - top[c]) * t
    img = Image.fromarray(rgb.clip(0, 255).astype(np.uint8), "RGB").convert("RGBA")
    img.putalpha(mask)
    return img


def poly_mask(size, pts):
    m = Image.new("L", size, 0)
    ImageDraw.Draw(m).polygon(pts, fill=255)
    return m


def glow(size, mask, color, radius, strength=1.0):
    blurred = mask.filter(ImageFilter.GaussianBlur(radius))
    a = (np.asarray(blurred, np.float32) * strength).clip(0, 255).astype(np.uint8)
    img = Image.new("RGBA", size, color + (0,))
    img.putalpha(Image.fromarray(a, "L"))
    return img


def star(cx, cy, r_out, r_in, rot=-90.0):
    pts = []
    for k in range(10):
        r = r_out if k % 2 == 0 else r_in
        a = math.radians(rot + k * 36.0)
        pts.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return pts


def spaced_text(draw, x, y, text, font, fill, spacing, anchor="ls"):
    for ch in text:
        draw.text((x, y), ch, font=font, fill=fill, anchor=anchor)
        x += draw.textlength(ch, font=font) + spacing


def spaced_width(draw, text, font, spacing):
    return sum(draw.textlength(ch, font=font) for ch in text) + spacing * (len(text) - 1)


# --- The emblem ---------------------------------------------------------------------

def shield_points(cx, cy, s):
    w = s * 0.86
    outer = [(cx - w, cy - s * 0.78), (cx - w * 0.72, cy - s), (cx + w * 0.72, cy - s), (cx + w, cy - s * 0.78),
             (cx + w, cy + s * 0.22), (cx, cy + s), (cx - w, cy + s * 0.22)]
    i = s * 0.075
    inner = [(cx - w + i, cy - s * 0.78 + i * 0.4), (cx - w * 0.72 + i * 0.5, cy - s + i), (cx + w * 0.72 - i * 0.5, cy - s + i),
             (cx + w - i, cy - s * 0.78 + i * 0.4), (cx + w - i, cy + s * 0.22 - i * 0.25), (cx, cy + s - i * 1.45),
             (cx - w + i, cy + s * 0.22 - i * 0.25)]
    return outer, inner


def emblem(im, cx, cy, s, ring=True, halo=True):
    """Composites the emblem onto RGBA image im; s is the shield's half height."""
    size = im.size
    outer, inner = shield_points(cx, cy, s)
    if halo:
        hm = Image.new("L", size, 0)
        ImageDraw.Draw(hm).ellipse([cx - s * 1.5, cy - s * 1.4, cx + s * 1.5, cy + s * 1.5], fill=255)
        im.alpha_composite(glow(size, hm, AMBER, s * 0.6, 0.16))
    if ring:
        rl = Image.new("RGBA", size, (0, 0, 0, 0))
        rd = ImageDraw.Draw(rl)
        r = s * 1.42
        lw = max(1, int(s * 0.016))
        # The ring in four arcs with gaps at the cardinal points.
        for k in range(4):
            a0 = k * 90 + 9
            rd.arc([cx - r, cy - r, cx + r, cy + r], a0 - 90, a0 + 72 - 90, fill=AMBER + (170,), width=lw)
        for deg in range(0, 360, 6):
            a = math.radians(deg)
            major = deg % 30 == 0
            if deg % 90 == 0:
                continue
            l0 = r + s * 0.03
            l1 = r + s * (0.11 if major else 0.06)
            rd.line([(cx + math.cos(a) * l0, cy + math.sin(a) * l0), (cx + math.cos(a) * l1, cy + math.sin(a) * l1)],
                    fill=AMBER + (150 if major else 70,), width=lw)
        for deg in (0, 90, 180, 270):
            a = math.radians(deg)
            tip = (cx + math.cos(a) * (r - s * 0.02), cy + math.sin(a) * (r - s * 0.02))
            back = r + s * 0.13
            side = s * 0.05
            px, py = -math.sin(a), math.cos(a)
            base = (cx + math.cos(a) * back, cy + math.sin(a) * back)
            rd.polygon([tip, (base[0] + px * side, base[1] + py * side), (base[0] - px * side, base[1] - py * side)], fill=AMBER + (220,))
        im.alpha_composite(rl)
    # Shadow under the shield.
    sm = poly_mask(size, [(x, y + s * 0.06) for x, y in outer])
    shadow = Image.new("RGBA", size, (0, 0, 0, 0))
    shadow.putalpha(sm.filter(ImageFilter.GaussianBlur(s * 0.06)).point(lambda v: int(v * 0.7)))
    im.alpha_composite(shadow)
    # Amber rim, then the steel face lit from above and a darker lower half.
    om = poly_mask(size, outer)
    im.alpha_composite(gradient_fill(size, om, AMBER_HI, AMBER_DK, cy - s, cy + s))
    imask = poly_mask(size, inner)
    im.alpha_composite(gradient_fill(size, imask, (118, 126, 122), (46, 51, 50), cy - s, cy + s * 0.1))
    low = poly_mask(size, [inner[4], inner[5], inner[6], (inner[6][0], cy - s * 0.06), (inner[4][0], cy - s * 0.06)])
    low = Image.fromarray(np.minimum(np.asarray(low), np.asarray(imask)), "L")
    im.alpha_composite(gradient_fill(size, low, (52, 58, 57), (26, 30, 30), cy - s * 0.06, cy + s))
    # A sheen across the upper left and a bright bevel along the top edges.
    sheen = poly_mask(size, [inner[0], inner[1], (inner[1][0] + s * 0.55, inner[1][1]), (inner[0][0], cy - s * 0.2)])
    sheen = Image.fromarray((np.minimum(np.asarray(sheen), np.asarray(imask)) * 0.18).astype(np.uint8), "L")
    sl = Image.new("RGBA", size, (255, 255, 255, 0))
    sl.putalpha(sheen)
    im.alpha_composite(sl)
    d = ImageDraw.Draw(im)
    lw = max(1, int(s * 0.014))
    d.line([inner[0], inner[1], inner[2], inner[3]], fill=(255, 255, 255, 90), width=lw)
    d.line([inner[4], inner[5], inner[6]], fill=(0, 0, 0, 120), width=lw)
    # The star, glowing.
    st = star(cx, cy - s * 0.38, s * 0.33, s * 0.135)
    stm = poly_mask(size, st)
    im.alpha_composite(glow(size, stm, AMBER, s * 0.12, 0.9))
    im.alpha_composite(gradient_fill(size, stm, AMBER_HI, AMBER, cy - s * 0.72, cy - s * 0.05))
    # Two chevrons, cut like a stencil at the point.
    for k in range(2):
        y = cy + s * (0.12 + k * 0.25)
        t = s * 0.095
        cw = s * 0.52
        pts = [(cx - cw, y - s * 0.02), (cx, y + s * 0.2), (cx + cw, y - s * 0.02), (cx + cw, y + t), (cx, y + s * 0.2 + t * 1.1), (cx - cw, y + t)]
        cm = poly_mask(size, pts)
        cut = Image.new("L", size, 0)
        ImageDraw.Draw(cut).rectangle([cx - s * 0.018, y - s * 0.1, cx + s * 0.018, y + s * 0.45], fill=255)
        cm = Image.fromarray(np.where(np.asarray(cut) > 0, 0, np.asarray(cm)).astype(np.uint8), "L")
        top = AMBER_HI if k == 0 else AMBER
        bot = AMBER if k == 0 else AMBER_DK
        im.alpha_composite(gradient_fill(size, cm, top, bot, y - s * 0.03, y + s * 0.3))


# --- The splash ------------------------------------------------------------------------

def background(w, h):
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    u, v = x / w, y / h
    col = np.zeros((h, w, 3), np.float32)
    top, bot = np.array([12, 14, 13], np.float32), np.array([6, 7, 7], np.float32)
    col[:] = top + (bot - top) * v[..., None]
    # Smoke drifting across the field, lit warm from below by the horizon.
    smoke = fbm(w, h, 6, 5)
    horizon = np.exp(-(((u - 0.5) / 0.62) ** 2 + ((v - 0.74) / 0.2) ** 2))
    col += horizon[..., None] * np.array([110, 58, 14], np.float32) * (0.45 + 0.55 * smoke[..., None])
    col += np.exp(-(((u - 0.5) / 0.3) ** 2 + ((v - 0.34) / 0.32) ** 2))[..., None] * np.array([20, 26, 22], np.float32)
    col *= (0.78 + 0.44 * smoke)[..., None]
    # Contour lines of the ground, as on a map table, a constant width
    # however steep the slope.
    land = fbm(w, h, 3, 4, np.random.default_rng(7))
    f = land * 22.0
    gy, gx = np.gradient(f)
    slope = np.sqrt(gx * gx + gy * gy) + 1e-4
    dist = np.abs(f - np.round(f)) / slope
    line = np.clip(1.0 - dist / 1.1, 0, 1)
    index = np.abs(np.round(f) % 5) < 0.5
    strength = np.where(index, 0.55, 0.28)
    centre_fade = np.clip(np.sqrt(((u - 0.5) / 0.32) ** 2 + ((v - 0.5) / 0.42) ** 2), 0.25, 1.0)
    col += (line * strength * centre_fade)[..., None] * np.array([46, 52, 40], np.float32)
    # A faint survey grid.
    grid = ((x % 96 < 1.0) | (y % 96 < 1.0)).astype(np.float32)
    col += grid[..., None] * 7.0 * centre_fade[..., None]
    # Vignette and grain.
    r = np.sqrt(((u - 0.5) / 0.72) ** 2 + ((v - 0.5) / 0.68) ** 2)
    col *= np.clip(1.0 - r ** 2.4 * 0.85, 0.12, 1.0)[..., None]
    col += RNG.normal(0, 3.2, (h, w, 1)).astype(np.float32)
    return Image.fromarray(col.clip(0, 255).astype(np.uint8), "RGB").convert("RGBA")


def title_layer(size, k, cx, baseline):
    w, h = size
    layer = Image.new("RGBA", size, (0, 0, 0, 0))
    probe = ImageDraw.Draw(layer)
    text = "WAR WITHIN US"
    # Size the title to a share of the width.
    target = w * 0.58
    fs = 10
    while spaced_width(probe, text, title_font(fs), -fs * 0.015) < target:
        fs += 4
    font = title_font(fs)
    sp = -fs * 0.015
    tw = spaced_width(probe, text, font, sp)
    mask = Image.new("L", size, 0)
    spaced_text(ImageDraw.Draw(mask), cx - tw / 2, baseline, text, font, 255, sp)
    letters = np.asarray(mask, np.float32)
    lmask = Image.fromarray(letters.clip(0, 255).astype(np.uint8), "L")
    # The separation shadow, then the cream letters.
    sh = Image.new("RGBA", size, (0, 0, 0, 0))
    shm = Image.new("L", size, 0)
    spaced_text(ImageDraw.Draw(shm), cx - tw / 2, baseline + fs * 0.05, text, font, 255, sp)
    sh.putalpha(shm.filter(ImageFilter.GaussianBlur(fs * 0.04)).point(lambda v: int(v * 0.85)))
    layer.alpha_composite(sh)
    layer.alpha_composite(gradient_fill(size, lmask, (240, 237, 224), (226, 222, 208), baseline - fs * 0.78, baseline))
    return layer, tw, fs


def splash():
    W, H, K = 1920, 1080, 2
    bg = background(W, H)
    art = Image.new("RGBA", (W * K, H * K), (0, 0, 0, 0))
    cx = W * K / 2
    emblem(art, cx, H * K * 0.335, 128 * K)
    baseline = H * K * 0.69
    tl, tw, fs = title_layer(art.size, K, cx, baseline)
    art.alpha_composite(tl)
    d = ImageDraw.Draw(art)
    # The rule: an amber bar with diamond ends and hairlines fading out.
    ry = baseline + 34 * K
    half = 120 * K
    for i in range(60):
        t = i / 59.0
        a = int(120 * (1 - t) ** 1.5)
        x0 = cx + half + t * 300 * K
        d.line([(x0, ry + 2 * K), (x0 + 6 * K, ry + 2 * K)], fill=AMBER + (a,), width=K)
        d.line([(cx - half - t * 300 * K, ry + 2 * K), (cx - half - t * 300 * K - 6 * K, ry + 2 * K)], fill=AMBER + (a,), width=K)
    d.rectangle([cx - half, ry, cx + half, ry + 4 * K], fill=AMBER + (255,))
    for sx in (-1, 1):
        px = cx + sx * (half + 8 * K)
        d.polygon([(px, ry - 5 * K), (px + 7 * K, ry + 2 * K), (px, ry + 9 * K), (px - 7 * K, ry + 2 * K)], fill=AMBER + (255,))
    # The tagline.
    lf = ImageFont.truetype(LABEL_FONT, 23 * K)
    tag = "INSPIRED BY THE ART OF WAR  ~  SUN TZU"
    sp = 7 * K
    w2 = spaced_width(d, tag, lf, sp)
    spaced_text(d, cx - w2 / 2, ry + 52 * K, tag, lf, INK + (190,), sp)
    # Corner brackets, like the frame of a field display.
    m, L = 44 * K, 64 * K
    edge = (210, 200, 170, 90)
    for (x, y, sx, sy) in ((m, m, 1, 1), (W * K - m, m, -1, 1), (m, H * K - m, 1, -1), (W * K - m, H * K - m, -1, -1)):
        d.line([(x, y), (x + L * sx, y)], fill=edge, width=2 * K)
        d.line([(x, y), (x, y + L * sy)], fill=edge, width=2 * K)
    art = art.resize((W, H), Image.LANCZOS)
    bg.alpha_composite(art)
    bg.convert("RGB").save(os.path.join(OUT, "splash.png"), optimize=True)


# --- Icons ----------------------------------------------------------------------------

def icons():
    K = 4
    S2 = 512 * K
    # Full icon: the emblem on a dark tile with a little of the splash's glow.
    tile = Image.new("RGBA", (S2, S2), (0, 0, 0, 0))
    mask = Image.new("L", (S2, S2), 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, S2 - 1, S2 - 1], radius=S2 * 0.18, fill=255)
    tile.alpha_composite(gradient_fill((S2, S2), mask, (40, 46, 38), (14, 16, 14)))
    emblem(tile, S2 / 2, S2 / 2, S2 * 0.33, ring=False)
    full = tile.resize((512, 512), Image.LANCZOS)
    full.save(os.path.join(OUT, "icon.png"))
    full.resize((192, 192), Image.LANCZOS).save(os.path.join(OUT, "icon_192.png"))
    # Adaptive icon: the emblem alone inside the 66% safe circle, on its own background.
    fg = Image.new("RGBA", (432 * K, 432 * K), (0, 0, 0, 0))
    emblem(fg, 216 * K, 216 * K, 432 * K * 0.25, ring=False, halo=False)
    fg.resize((432, 432), Image.LANCZOS).save(os.path.join(OUT, "icon_fg_432.png"))
    Image.new("RGBA", (432, 432), OLIVE + (255,)).save(os.path.join(OUT, "icon_bg_432.png"))
    alpha = fg.split()[3]
    white = Image.new("RGBA", fg.size, (255, 255, 255, 255))
    white.putalpha(alpha)
    white.resize((432, 432), Image.LANCZOS).save(os.path.join(OUT, "icon_mono_432.png"))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    splash()
    icons()
    print("wrote", sorted(os.listdir(OUT)))
