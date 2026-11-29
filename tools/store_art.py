#!/usr/bin/env python3
"""Builds every store graphic for Google Play and Steam.

Input: the in-game pictures tools/store_capture.sh takes into
build/store_raw/ (key art renders without the interface, and screenshots
with the desktop, phone and tablet interfaces).

Output:
  store/art/play/     the Play icon, feature graphic, phone and tablet screenshots
  store/art/steam/    the Steam capsules, library art, page background
  store/screenshots/steam/   the Steam screenshots

The logo is drawn here with the game's own brand code (game/tools/brand_render.py:
the emblem with its rangefinder ring, the Saira Stencil One title, the amber
rule), so the store art matches the splash and the app icon.

Run:  bash tools/store_capture.sh   (once, needs the GPU)
      python -I tools/store_art.py  (needs Pillow and NumPy)
"""
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
sys.dont_write_bytecode = True  # leave no __pycache__ in game/tools
sys.path.insert(0, os.path.join(ROOT, "game", "tools"))
import brand_render as br  # noqa: E402  (the game's brand drawing code)

RAW = os.path.join(ROOT, "build", "store_raw")
PLAY = os.path.join(ROOT, "store", "art", "play")
STEAM = os.path.join(ROOT, "store", "art", "steam")
STEAM_SHOTS = os.path.join(ROOT, "store", "screenshots", "steam")
FONTS = os.path.join(ROOT, "game", "assets", "fonts")
TITLE_FONT = os.path.join(FONTS, "SairaStencilOne-Regular.ttf")
TAG_FONT = os.path.join(FONTS, "BarlowSemiCondensed-SemiBold.ttf")
TITLE = "WAR WITHIN US"
TAGLINE = "MONEY  ·  POWER  ·  SUPPLY"
AMBER = br.AMBER
INK = br.INK

made = []  # (path, store slot) for the summary


# --- Pictures in and out ----------------------------------------------------------

def raw(name):
    path = os.path.join(RAW, name + ".png")
    if not os.path.exists(path):
        sys.exit("missing %s: run tools/store_capture.sh first" % path)
    return Image.open(path).convert("RGB")


def save(img, folder, name, slot, alpha=False):
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, name)
    img = img.convert("RGBA" if alpha else "RGB")
    img.save(path, optimize=True)
    made.append((path, slot))
    return path


def cover(img, w, h, fx=0.5, fy=0.5, zoom=1.0):
    """Scales img to cover w x h (times zoom) and crops it there; fx, fy
    say where the crop sits, 0 at the left/top edge and 1 at the other."""
    s = max(w / img.width, h / img.height) * zoom
    big = img.resize((max(w, round(img.width * s)), max(h, round(img.height * s))), Image.LANCZOS)
    x = round((big.width - w) * fx)
    y = round((big.height - h) * fy)
    return big.crop((x, y, x + w, y + h))


# --- Grading the key art ----------------------------------------------------------

def grade(img, bloom=0.5, contrast=0.18, vignette=0.45, warm=1.0, lift=0.0, sat=0.88):
    """A film grade for key art: highlights bloom, an S-curve, cool shadows
    and warm highlights, the sunlit grass toned down a little, a vignette."""
    a = np.asarray(img.convert("RGB"), np.float32) / 255.0
    grey = (a * np.array([0.3, 0.59, 0.11], np.float32)).sum(axis=2, keepdims=True)
    # Yellow-green (the grass in the evening sun) loses more colour than the rest.
    grassy = np.clip((a[..., 1:2] - a[..., 2:3]) * 3.0, 0, 1) * np.clip((a[..., 1:2] - a[..., 0:1]) * 6.0 + 0.6, 0, 1)
    a = grey + (a - grey) * (sat - 0.1 * grassy)
    h, w = a.shape[:2]
    if bloom > 0:
        lum = a.max(axis=2)
        bright = np.clip((lum - 0.62) / 0.38, 0, 1)[..., None] * a
        bi = Image.fromarray((bright * 255).astype(np.uint8))
        b = np.asarray(bi.filter(ImageFilter.GaussianBlur(max(w, h) * 0.012)), np.float32) / 255.0
        b2 = np.asarray(bi.filter(ImageFilter.GaussianBlur(max(w, h) * 0.035)), np.float32) / 255.0
        glow = b * 0.6 + b2 * 0.6
        a = 1.0 - (1.0 - a) * (1.0 - np.clip(glow * bloom, 0, 1))
    # S-curve.
    a = np.clip(a, 0, 1)
    s = a * a * (3 - 2 * a)
    a = a + (s - a) * contrast * 2.0
    # Split tone: cool shadows, warm highlights.
    lum = (a * np.array([0.3, 0.59, 0.11], np.float32)).sum(axis=2, keepdims=True)
    shadow = np.clip(1.0 - lum * 2.0, 0, 1)
    high = np.clip(lum * 2.0 - 1.0, 0, 1)
    a = a + shadow * np.array([-0.012, 0.004, 0.03], np.float32) * warm + high * np.array([0.035, 0.012, -0.03], np.float32) * warm
    a = a + lift
    # Vignette.
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    r = np.sqrt(((x / w - 0.5) / 0.75) ** 2 + ((y / h - 0.5) / 0.75) ** 2)
    a = a * np.clip(1.0 - vignette * r ** 2.2, 0, 1)[..., None]
    return Image.fromarray((np.clip(a, 0, 1) * 255).astype(np.uint8))


def scrim(img, box, strength=0.75, feather=0.35, color=(8, 9, 8)):
    """Darkens an elliptical area round box (x0, y0, x1, y1) so a logo
    reads on busy art; feather is the soft edge as a share of its size."""
    w, h = img.size
    x0, y0, x1, y1 = box
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    rx, ry = (x1 - x0) / 2, (y1 - y0) / 2
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt(((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2)
    m = np.clip((1.0 + feather - d) / feather, 0, 1) * strength
    a = np.asarray(img.convert("RGB"), np.float32)
    c = np.array(color, np.float32)
    a = a * (1 - m[..., None]) + c * m[..., None]
    return Image.fromarray(a.clip(0, 255).astype(np.uint8))


def soften(img, box, radius, feather=0.45):
    """Throws the art out of focus inside an ellipse round box, feathered
    out, so no spark or puff of smoke behind the logo reads as part of it."""
    w, h = img.size
    x0, y0, x1, y1 = box
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    rx, ry = (x1 - x0) / 2, (y1 - y0) / 2
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt(((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2)
    m = np.clip((1.0 + feather - d) / feather, 0, 1)[..., None]
    a = np.asarray(img.convert("RGB"), np.float32)
    b = np.asarray(img.convert("RGB").filter(ImageFilter.GaussianBlur(radius)), np.float32)
    return Image.fromarray((a * (1 - m) + b * m).clip(0, 255).astype(np.uint8))


def logo_backing(img, cx, cy, lw, lh, dark=0.45, spread=0.6, blur=0.03):
    """Soft focus and a dark pool behind a logo of lw x lh centred on (cx, cy)."""
    box = (cx - lw * spread, cy - lh * spread, cx + lw * spread, cy + lh * spread)
    img = soften(img, box, max(1.5, lh * blur))
    return scrim(img, box, dark, 0.7)


def side_shade(img, side="left", reach=0.55, strength=0.8, color=(8, 9, 8)):
    """A gradient from one edge (left, right, top, bottom) into the picture."""
    w, h = img.size
    if side in ("left", "right"):
        t = np.linspace(0, 1, w, dtype=np.float32)[None, :].repeat(h, 0)
    else:
        t = np.linspace(0, 1, h, dtype=np.float32)[:, None].repeat(w, 1)
    if side in ("right", "bottom"):
        t = 1 - t
    m = np.clip(1 - t / reach, 0, 1) ** 1.6 * strength
    a = np.asarray(img.convert("RGB"), np.float32)
    a = a * (1 - m[..., None]) + np.array(color, np.float32) * m[..., None]
    return Image.fromarray(a.clip(0, 255).astype(np.uint8))


# --- The logo ------------------------------------------------------------------------

def _title(size_px, k):
    """The title as an RGBA layer: weathered cream stencil letters with a
    drop shadow and a faint amber glow, as on the splash. size_px is the
    font size; k scales the wear marks."""
    font = ImageFont.truetype(TITLE_FONT, size_px)
    sp = size_px * 0.08
    probe = ImageDraw.Draw(Image.new("L", (8, 8)))
    tw = br.spaced_width(probe, TITLE, font, sp)
    pad = int(size_px * 0.7)
    W, H = int(tw + pad * 2), int(size_px * 1.0 + pad * 2)
    base = pad + size_px * 0.78
    mask = Image.new("L", (W, H), 0)
    br.spaced_text(ImageDraw.Draw(mask), pad, base, TITLE, font, 255, sp)
    # Weathering: thin scratches and speckle take a little off the letters.
    wear = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wear)
    rng = np.random.default_rng(41)
    for _ in range(int(700 * tw / 1100)):
        x0 = rng.uniform(pad, pad + tw)
        y0 = rng.uniform(base - size_px, base)
        ln = rng.uniform(4, 22) * k
        a = rng.uniform(-0.5, 0.5)
        wd.line([(x0, y0), (x0 + math.cos(a) * ln, y0 + math.sin(a) * ln)], fill=int(rng.uniform(60, 150)), width=max(1, int(k / 2)))
    cells = max(40, int(W / max(1.0, 2.2 * k)))
    speck = (br.fbm(W, H, cells, 2, np.random.default_rng(5)) > 0.66).astype(np.float32) * 110
    wear_a = np.clip(np.asarray(wear, np.float32) + speck, 0, 255)
    letters = np.asarray(mask, np.float32) * (1.0 - wear_a / 255.0 * 0.3)
    lmask = Image.fromarray(letters.clip(0, 255).astype(np.uint8), "L")
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    layer.alpha_composite(br.glow((W, H), mask, AMBER, size_px * 0.35, 0.3))
    shm = Image.new("L", (W, H), 0)
    br.spaced_text(ImageDraw.Draw(shm), pad, base + size_px * 0.05, TITLE, font, 255, sp)
    sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    sh.putalpha(shm.filter(ImageFilter.GaussianBlur(size_px * 0.05)).point(lambda v: int(v * 0.9)))
    layer.alpha_composite(sh)
    layer.alpha_composite(br.gradient_fill((W, H), lmask, (248, 244, 232), (198, 188, 168), base - size_px * 0.78, base))
    return layer, (pad, base, tw)


def _rule_and_tag(draw, cx, y, half, k, tag_px, tag=True, tag_alpha=210):
    """The amber rule with diamond ends and fading hairlines, and the tagline under it."""
    for i in range(60):
        t = i / 59.0
        a = int(130 * (1 - t) ** 1.5)
        x0 = cx + half + t * half * 2.4
        draw.line([(x0, y + 2 * k), (x0 + 6 * k, y + 2 * k)], fill=AMBER + (a,), width=max(1, int(k)))
        x1 = cx - half - t * half * 2.4
        draw.line([(x1, y + 2 * k), (x1 - 6 * k, y + 2 * k)], fill=AMBER + (a,), width=max(1, int(k)))
    draw.rectangle([cx - half, y, cx + half, y + 4 * k], fill=AMBER + (255,))
    for sx in (-1, 1):
        px = cx + sx * (half + 8 * k)
        draw.polygon([(px, y - 5 * k), (px + 7 * k, y + 2 * k), (px, y + 9 * k), (px - 7 * k, y + 2 * k)], fill=AMBER + (255,))
    if tag:
        lf = ImageFont.truetype(TAG_FONT, int(tag_px))
        sp = tag_px * 0.3
        w2 = br.spaced_width(draw, TAGLINE, lf, sp)
        br.spaced_text(draw, cx - w2 / 2, y + 4 * k + tag_px * 1.45, TAGLINE, lf, INK + (tag_alpha,), sp)


def _emblem(im, cx, cy, s, ring=True, halo=True, weight=2.2):
    """The game's emblem (brand_render.emblem) with its rangefinder ring
    drawn heavier, so the ring still reads at capsule sizes."""
    if ring:
        rl = Image.new("RGBA", im.size, (0, 0, 0, 0))
        rd = ImageDraw.Draw(rl)
        r = s * 1.42
        lw = max(1, int(s * 0.016 * weight))
        for k in range(4):
            a0 = k * 90 + 9
            rd.arc([cx - r, cy - r, cx + r, cy + r], a0 - 90, a0 + 72 - 90, fill=AMBER + (200,), width=lw)
        for deg in range(0, 360, 6):
            if deg % 90 == 0:
                continue
            a = math.radians(deg)
            major = deg % 30 == 0
            l0 = r + s * 0.03
            l1 = r + s * (0.11 if major else 0.06)
            rd.line([(cx + math.cos(a) * l0, cy + math.sin(a) * l0), (cx + math.cos(a) * l1, cy + math.sin(a) * l1)],
                    fill=AMBER + (190 if major else 100,), width=max(1, int(lw * (0.8 if major else 0.6))))
        for deg in (0, 90, 180, 270):
            a = math.radians(deg)
            tip = (cx + math.cos(a) * (r - s * 0.02), cy + math.sin(a) * (r - s * 0.02))
            back = r + s * 0.15
            side = s * 0.06
            px, py = -math.sin(a), math.cos(a)
            base = (cx + math.cos(a) * back, cy + math.sin(a) * back)
            rd.polygon([tip, (base[0] + px * side, base[1] + py * side), (base[0] - px * side, base[1] - py * side)], fill=AMBER + (235,))
        im.alpha_composite(rl)
    br.emblem(im, cx, cy, s, ring=False, halo=halo)


def _trim(img, margin):
    box = img.getchannel("A").point(lambda v: 255 if v > 6 else 0).getbbox()
    if box is None:
        return img
    x0, y0, x1, y1 = box
    return img.crop((max(0, x0 - margin), max(0, y0 - margin), min(img.width, x1 + margin), min(img.height, y1 + margin)))


def logo(width, kind="stack", tagline=True, ring=True, halo=True, emblem_scale=1.0):
    """The game's logo as a transparent RGBA picture `width` pixels wide.

    kind "stack": the emblem in its rangefinder ring over the title, the
    amber rule and the tagline (for upright and square spaces).
    kind "wide": the emblem to the left of the title, the rule and tagline
    under the title (for wide, short spaces).
    kind "title": the title with the rule and tagline only.
    """
    K = 3  # drawn three times larger, then scaled down
    W = width * K
    if kind == "wide":
        fs = int(W * 0.105)
    elif kind == "title":
        fs = int(W * 0.128)
    else:
        fs = int(W * 0.122)
    k = fs / 60.0
    title, (tpad, tbase, tw) = _title(fs, k)
    cap = fs * 0.72
    canvas = Image.new("RGBA", (int(W * 1.6), int(W * 1.6)), (0, 0, 0, 0))
    d = ImageDraw.Draw(canvas)
    cw, ch = canvas.size
    if kind == "wide":
        s = cap * (0.95 if ring else 1.05)
        ex = s * (1.62 if ring else 1.0)
        gap = s * (0.55 if ring else 0.5)
        total = ex * 2 + gap + tw
        left = (cw - total) / 2
        cy = ch * 0.4
        _emblem(canvas, left + ex, cy, s, ring=ring, halo=halo)
        tx = left + ex * 2 + gap
        base = cy + cap * 0.18
        canvas.alpha_composite(title, (int(tx - tpad), int(base - tbase)))
        if tagline:
            _rule_and_tag(d, tx + tw / 2, base + fs * 0.32, tw * 0.17, k, fs * 0.24)
    else:
        cx = cw / 2
        top = ch * 0.2
        if kind == "stack":
            s = tw * 0.12 * emblem_scale
            cy = top + s * 1.6
            _emblem(canvas, cx, cy, s, ring=ring, halo=halo)
            base = cy + s * (1.62 if ring else 1.1) + cap * 1.25
        else:
            base = top + cap
        canvas.alpha_composite(title, (int(cx - tw / 2 - tpad), int(base - tbase)))
        if tagline:
            _rule_and_tag(d, cx, base + fs * 0.34, tw * 0.13, k, fs * 0.24)
    out = _trim(canvas, int(fs * 0.12))
    scale = width / out.width
    return out.resize((width, max(1, round(out.height * scale))), Image.LANCZOS)


def place(img, lg, cx, cy):
    """Composites the logo centred on (cx, cy)."""
    base = img.convert("RGBA")
    base.alpha_composite(lg, (int(round(cx - lg.width / 2)), int(round(cy - lg.height / 2))))
    return base.convert("RGB")


# --- Google Play ----------------------------------------------------------------------

def play_icon():
    """512 x 512, full bleed: Play rounds the corners itself and wants no
    transparency at the edges. The emblem on the dark olive tile of the
    app icon, with a touch of the splash's contour lines and glow."""
    K = 4
    S = 512 * K
    y, x = np.mgrid[0:S, 0:S].astype(np.float32) / S
    col = np.zeros((S, S, 3), np.float32)
    top, bot = np.array([44, 51, 41], np.float32), np.array([13, 15, 13], np.float32)
    col[:] = top + (bot - top) * y[..., None]
    col += np.exp(-(((x - 0.5) / 0.38) ** 2 + ((y - 0.5) / 0.36) ** 2))[..., None] * np.array([46, 34, 10], np.float32)
    land = br.fbm(S, S, 3, 4, np.random.default_rng(7))
    f = land * 16.0
    gy, gx = np.gradient(f)
    slope = np.sqrt(gx * gx + gy * gy) + 1e-4
    line = np.clip(1.0 - (np.abs(f - np.round(f)) / slope) / (1.1 * K), 0, 1)
    col += line[..., None] * np.array([30, 34, 26], np.float32) * 0.6
    r = np.sqrt((x - 0.5) ** 2 + (y - 0.5) ** 2)
    col *= np.clip(1.0 - r ** 2 * 1.1, 0.4, 1.0)[..., None]
    tile = Image.fromarray(col.clip(0, 255).astype(np.uint8)).convert("RGBA")
    _emblem(tile, S / 2, S / 2 + S * 0.01, S * 0.29, ring=True, halo=True, weight=1.6)
    # The emblem's bevel lines are drawn straight into the picture with their
    # own alpha; laid on the shield's steel they read as meant, and the icon
    # is fully opaque, as Play wants.
    flat = Image.new("RGBA", tile.size, (98, 105, 102, 255))
    flat.alpha_composite(tile)
    icon = flat.resize((512, 512), Image.LANCZOS)
    return save(icon, PLAY, "play_icon_512.png", "Play: app icon 512x512, 32-bit PNG", alpha=True)


def wide_capsule(ka, W, H, logo_w, logo_cx, fx=0.68, fy=0.56, zoom=1.0, emblem_scale=0.9, tagline=True):
    """Key art filling a wide capsule, darkened from the left, the logo on
    the dark side and the battle on the right."""
    art = grade(cover(ka, W, H, fx, fy, zoom), vignette=0.35)
    art = side_shade(art, "left", reach=0.66, strength=0.9)
    lg = logo(logo_w, "stack", tagline=tagline, emblem_scale=emblem_scale)
    if lg.height > H * 0.9:
        s = H * 0.9 / lg.height
        lg = lg.resize((round(lg.width * s), round(lg.height * s)), Image.LANCZOS)
    art = logo_backing(art, logo_cx, H / 2, lg.width, lg.height, 0.42, spread=0.52, blur=0.018)
    return place(art, lg, logo_cx, H / 2)


def play_feature(ka):
    out = wide_capsule(ka, 1024, 500, 500, 290, fx=0.66, fy=0.55)
    return save(out, PLAY, "play_feature_1024x500.png", "Play: feature graphic 1024x500, 24-bit PNG")


# --- Steam -------------------------------------------------------------------------

def steam_header(ka):
    out = wide_capsule(ka, 920, 430, 480, 270, fx=0.7, fy=0.58, zoom=1.05, emblem_scale=0.85)
    return save(out, STEAM, "header_capsule_920x430.png", "Steam: header capsule 920x430")


def steam_small(ka):
    W, H = 462, 174
    art = grade(cover(ka, W, H, 0.7, 0.6, 1.1), vignette=0.3)
    art = side_shade(art, "left", reach=1.0, strength=0.88)
    lg = logo(436, "wide", tagline=False, ring=False)
    art = scrim(art, (231 - lg.width * 0.55, 87 - lg.height * 0.6, 231 + lg.width * 0.55, 87 + lg.height * 0.6), 0.35, 0.6)
    out = place(art, lg, 231, 87)
    return save(out, STEAM, "small_capsule_462x174.png", "Steam: small capsule 462x174")


def steam_main(ka):
    out = wide_capsule(ka, 1232, 706, 610, 355, fx=0.62, fy=0.55)
    return save(out, STEAM, "main_capsule_1232x706.png", "Steam: main capsule 1232x706")


def steam_vertical(kv):
    W, H = 748, 896
    art = grade(cover(kv, W, H, 0.5, 0.62), vignette=0.4)
    art = side_shade(art, "top", reach=0.7, strength=0.9)
    lg = logo(620, "stack")
    art = logo_backing(art, W / 2, 205, lg.width, lg.height, 0.45)
    out = place(art, lg, W / 2, 205)
    return save(out, STEAM, "vertical_capsule_748x896.png", "Steam: vertical capsule 748x896")


def steam_library(kv):
    W, H = 600, 900
    art = grade(cover(kv, W, H, 0.5, 0.7), vignette=0.4)
    art = side_shade(art, "top", reach=0.66, strength=0.9)
    lg = logo(530, "stack")
    art = logo_backing(art, W / 2, 200, lg.width, lg.height, 0.45)
    out = place(art, lg, W / 2, 200)
    return save(out, STEAM, "library_capsule_600x900.png", "Steam: library capsule 600x900")


def steam_hero(kw):
    W, H = 3840, 1240
    art = grade(cover(kw, W, H, 0.5, 0.5), vignette=0.3, bloom=0.45)
    return save(art, STEAM, "library_hero_3840x1240.png", "Steam: library hero 3840x1240 (no text)")


def steam_logo():
    W, H = 1280, 720
    lg = logo(1180, "stack", tagline=False, halo=False)
    if lg.height > H - 40:
        s = (H - 40) / lg.height
        lg = lg.resize((round(lg.width * s), H - 40), Image.LANCZOS)
    canvas = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    canvas.alpha_composite(lg, ((W - lg.width) // 2, (H - lg.height) // 2))
    return save(canvas, STEAM, "library_logo_1280x720.png", "Steam: library logo, transparent PNG", alpha=True)


def steam_background(kb):
    """Quiet, so the page's text reads over it: less colour, darker, and
    fading to near black at the edges and the foot, where the page runs on."""
    W, H = 1438, 810
    art = grade(cover(kb, W, H, 0.5, 0.45), vignette=0.0, bloom=0.3, contrast=0.12)
    a = np.asarray(art, np.float32)
    lum = a.mean(axis=2, keepdims=True)
    a = (a * 0.65 + lum * 0.35) * 0.72
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    edge = np.clip(np.minimum(x, W - 1 - x) / (W * 0.22), 0, 1) * np.clip((H - 1 - y) / (H * 0.45), 0, 1)
    edge = edge * edge * (3 - 2 * edge)
    a = a * (0.12 + 0.88 * edge[..., None]) + np.array([10, 12, 12], np.float32) * (1 - edge[..., None])
    return save(Image.fromarray(a.clip(0, 255).astype(np.uint8)), STEAM, "page_background_1438x810.png",
                "Steam: store page background 1438x810")


# --- Screenshots -------------------------------------------------------------------

STEAM_SET = [("d_radio", "The bridge assault, the enemy commander on the radio"), ("d_push", "Armoured push"),
             ("d_keep", "Assault on the Keep"), ("d_base", "Base building"), ("d_research", "Research"),
             ("d_campaign", "Campaign"), ("d_briefing", "Mission briefing"), ("d_menu", "Main menu")]
PHONE_SET = [("p_radio", "The bridge assault, the enemy commander on the radio"), ("p_push", "Armoured push"),
             ("p_base", "Base building"), ("p_research", "Research"), ("p_keep", "Assault on the Keep"),
             ("p_campaign", "Campaign")]
TABLET_SET = [("t_radio", "The bridge assault, the enemy commander on the radio"), ("t_push", "Armoured push"),
              ("t_base", "Base building"), ("t_campaign", "Campaign")]


def screenshots():
    # Old screenshots go first, so a renamed or dropped one does not linger.
    for folder, prefix in ((STEAM_SHOTS, "steam_"), (PLAY, "phone_"), (PLAY, "tablet10_")):
        if os.path.isdir(folder):
            for f in os.listdir(folder):
                if f.startswith(prefix) and f.endswith(".png"):
                    os.remove(os.path.join(folder, f))
    for k, (name, what) in enumerate(STEAM_SET):
        save(cover(raw(name), 1920, 1080), STEAM_SHOTS, "steam_%02d_%s.png" % (k + 1, name[2:]),
             "Steam: screenshot 1920x1080 (%s)" % what)
    for k, (name, what) in enumerate(PHONE_SET):
        save(cover(raw(name), 1920, 1080), PLAY, "phone_%02d_%s.png" % (k + 1, name[2:]),
             "Play: phone screenshot 1920x1080 (%s)" % what)
    for k, (name, what) in enumerate(TABLET_SET):
        save(cover(raw(name), 2560, 1600), PLAY, "tablet10_%02d_%s.png" % (k + 1, name[2:]),
             "Play: 10-inch tablet screenshot 2560x1600 (%s)" % what)


# --- Checks ----------------------------------------------------------------------

SIZES = {
    "play_icon_512.png": (512, 512, "RGBA"), "play_feature_1024x500.png": (1024, 500, "RGB"),
    "header_capsule_920x430.png": (920, 430, "RGB"), "small_capsule_462x174.png": (462, 174, "RGB"),
    "main_capsule_1232x706.png": (1232, 706, "RGB"), "vertical_capsule_748x896.png": (748, 896, "RGB"),
    "library_capsule_600x900.png": (600, 900, "RGB"), "library_hero_3840x1240.png": (3840, 1240, "RGB"),
    "library_logo_1280x720.png": (1280, 720, "RGBA"), "page_background_1438x810.png": (1438, 810, "RGB"),
}


def check():
    bad = 0
    for path, slot in made:
        im = Image.open(path)
        mb = os.path.getsize(path) / 1e6
        want = SIZES.get(os.path.basename(path))
        problems = []
        if want and (im.width, im.height, im.mode) != want:
            problems.append("want %dx%d %s" % want)
        if mb >= 8.0:
            problems.append("over 8 MB")
        if os.path.basename(path).startswith("play_icon"):
            if mb >= 1.0:
                problems.append("icon over 1 MB")
            if im.getchannel("A").getextrema()[0] < 255:
                problems.append("icon not fully opaque")
        if "screenshot" in slot and im.mode != "RGB":
            problems.append("screenshot has alpha")
        if "Play" in slot and "screenshot" in slot and max(im.size) > 2 * min(im.size):
            problems.append("long side over twice the short side")
        bad += bool(problems)
        print("%-58s %4dx%-4d %-4s %5.2f MB  %s%s" % (os.path.relpath(path, ROOT), im.width, im.height, im.mode, mb, slot,
                                                   ("   <-- " + ", ".join(problems)) if problems else ""))
    print("%d files, %d with problems" % (len(made), bad))
    return bad


def main():
    ka = raw("ka_push")
    kw = raw("ka_wide")
    kv = raw("ka_vert")
    kb = raw("ka_bridge")
    play_icon()
    play_feature(ka)
    steam_header(ka)
    steam_small(ka)
    steam_main(ka)
    steam_vertical(kv)
    steam_library(kv)
    steam_hero(kw)
    steam_logo()
    steam_background(kb)
    screenshots()
    sys.exit(1 if check() else 0)


if __name__ == "__main__":
    main()
