"""Makes the effect textures in this folder. Run: python make_fx.py

Everything here is generated, nothing is downloaded:
  smoke.png    4x4 atlas of lit smoke puffs, 256 px each.
               RG = surface normal (x right, y up), B = cavity shade, A = density.
  fireball.png 8x8 flipbook of a ground explosion, 128 px frames, left to right,
               top to bottom. R = heat, G = baked shade (lit from the upper left),
               B = soot, A = density.
  flame.png    4x4 looping flipbook of a tongue of flame, 64 x 128 px frames.
               R = heat, A = density.
  flash.png    2x2 muzzle flashes, 128 px: three side views pointing up and one
               seen from the front. R = heat, A = density.
  crater.png   2x1 blast marks, 256 px. R = soot, G = thrown soil, B = bowl
               shade, A = cover.
Needs numpy, scipy and Pillow.
"""
import os
import sys

import numpy as np
from PIL import Image
from scipy.ndimage import gaussian_filter, zoom

HERE = os.path.dirname(os.path.abspath(__file__))
_rng = np.random.default_rng(20261128)
_P = np.concatenate([_rng.permutation(256), _rng.permutation(256)]).astype(np.int64)
_P[256:] = _P[:256]
_G = _rng.normal(size=(256, 3))
_G /= np.linalg.norm(_G, axis=1, keepdims=True)


def _fade(t):
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


def perlin(x, y, z):
    xi = np.floor(x).astype(np.int64)
    yi = np.floor(y).astype(np.int64)
    zi = np.floor(z).astype(np.int64)
    xf = x - xi
    yf = y - yi
    zf = z - zi
    u = _fade(xf)
    v = _fade(yf)
    w = _fade(zf)

    def g(dx, dy, dz):
        h = _P[_P[_P[(xi + dx) & 255] + ((yi + dy) & 255)] + ((zi + dz) & 255)]
        gr = _G[h]
        return gr[..., 0] * (xf - dx) + gr[..., 1] * (yf - dy) + gr[..., 2] * (zf - dz)

    x00 = g(0, 0, 0) + u * (g(1, 0, 0) - g(0, 0, 0))
    x10 = g(0, 1, 0) + u * (g(1, 1, 0) - g(0, 1, 0))
    x01 = g(0, 0, 1) + u * (g(1, 0, 1) - g(0, 0, 1))
    x11 = g(0, 1, 1) + u * (g(1, 1, 1) - g(0, 1, 1))
    y0 = x00 + v * (x10 - x00)
    y1 = x01 + v * (x11 - x01)
    return (y0 + w * (y1 - y0)) * 1.6


def fbm(x, y, z, octaves=5, lac=2.03, gain=0.5):
    total = np.zeros_like(x)
    amp = 1.0
    norm = 0.0
    f = 1.0
    for o in range(octaves):
        total += amp * perlin(x * f + o * 17.3, y * f - o * 9.1, z * f + o * 5.7)
        norm += amp
        amp *= gain
        f *= lac
    return total / norm


def billow(x, y, z, octaves=5):
    """Rounded, cauliflower-like lumps: the look of rolling smoke."""
    total = np.zeros_like(x)
    amp = 1.0
    norm = 0.0
    f = 1.0
    for o in range(octaves):
        n = perlin(x * f + o * 31.1, y * f + o * 7.7, z * f - o * 13.3)
        total += amp * (1.0 - np.abs(n))
        norm += amp
        amp *= 0.52
        f *= 2.1
    return total / norm


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def to_u8(a):
    return np.clip(np.round(a * 255.0), 0, 255).astype(np.uint8)


def save(name, rgba):
    Image.fromarray(to_u8(rgba), "RGBA").save(os.path.join(HERE, name), optimize=True)
    print("wrote", name, rgba.shape)


def normals_from_height(h, strength):
    """h: rows top to bottom. Returns nx (right), ny (up), nz."""
    gy, gx = np.gradient(h)
    nx = -gx * strength
    ny = gy * strength  # rows grow downwards, so up is minus the row gradient
    nz = np.ones_like(h)
    ln = np.sqrt(nx * nx + ny * ny + nz * nz)
    return nx / ln, ny / ln, nz / ln


# --- Smoke puffs -------------------------------------------------------------

def smoke_cell(k, res=256):
    """A puff as seen from the front: a cauliflower of balls, big ones with
    smaller ones bulging out of them. Its visible surface gives the normals;
    the creases between lumps give the cavity shade; the rim thins to wisps."""
    r = np.random.default_rng(1000 + k)
    yy, xx = np.mgrid[0:res, 0:res]
    x = (xx + 0.5) / res * 2.0 - 1.0
    y = 1.0 - (yy + 0.5) / res * 2.0
    balls = []
    main_c = np.array([r.uniform(-0.04, 0.04), r.uniform(-0.06, 0.02), 0.0])
    main_r = r.uniform(0.5, 0.56)
    balls.append((main_c, main_r))
    # Lumps on the main ball, then smaller lumps on those.
    for gen, count, size in ((1, r.integers(7, 11), (0.2, 0.32)), (2, r.integers(12, 18), (0.1, 0.17))):
        parents = list(balls)
        for _ in range(count):
            pc, pr = parents[r.integers(0, len(parents))]
            d = r.normal(size=3)
            d[2] = abs(d[2]) * 0.7 + 0.15  # mostly on the side facing the viewer
            d /= np.linalg.norm(d)
            rad = r.uniform(*size)
            c = pc + d * pr * r.uniform(0.55, 0.85)
            # Keep the whole puff inside the cell.
            reach = np.hypot(c[0], c[1]) + rad
            if reach > 0.86:
                c[:2] *= (0.86 - rad) / max(np.hypot(c[0], c[1]), 1e-3)
            balls.append((c, rad))
    off = r.uniform(0, 100, 3)
    wob = fbm(x * 2.6 + off[0], y * 2.6 + off[1], np.full_like(x, off[2]), 4)
    wob2 = fbm(x * 7.0 + off[2], y * 7.0 + off[0], np.full_like(x, off[1]), 3)
    # Smooth union of the visible surfaces, so lumps merge into each other.
    k_s = 14.0
    acc = np.zeros_like(x)
    inside = np.full_like(x, -1.0)
    for c, rad in balls:
        rr = rad * (1.0 + 0.22 * wob + 0.08 * wob2)
        d2 = (x - c[0]) ** 2 + (y - c[1]) ** 2
        z = c[2] + np.sqrt(np.clip(rr * rr - d2, 0.0, None))
        acc += np.where(d2 < rr * rr, np.exp(k_s * z), 0.0)
        inside = np.maximum(inside, (rr - np.sqrt(d2)) / rr)
    hgt = np.where(acc > 0, np.log(np.maximum(acc, 1e-30)) / k_s, -1.0)
    fine = fbm(x * 9.0 + off[1], y * 9.0 + off[2], np.full_like(x, off[0]), 4)
    hgt = np.where(acc > 0, hgt + fine * 0.03, hgt)
    # Density: thickest in the middle, varying inside, thinning gradually
    # to torn wisps at the rim, never a hard outline.
    wisp = fbm(x * 4.0 + off[2], y * 4.0 + off[0], np.full_like(x, off[1] + 3.0), 4)
    inner = billow(x * 3.0 + off[0], y * 3.0 + off[1], np.full_like(x, off[2] + 7.0), 4)
    alpha = smoothstep(-0.15, 0.85, inside + wisp * 0.35)
    alpha *= 0.62 + 0.38 * smoothstep(0.35, 0.8, inner)
    alpha *= 0.85 + 0.15 * smoothstep(-0.3, 0.3, fine)
    alpha = gaussian_filter(alpha, 1.5)
    hs = gaussian_filter(np.maximum(hgt, -0.3), 4.0)
    nx, ny, nz = normals_from_height(hs, res * 0.22)
    cav = np.clip(0.66 + (hs - gaussian_filter(hs, 14.0)) * 2.2, 0.0, 1.0)
    edge = smoothstep(0.95, 0.85, np.sqrt(x * x + y * y))
    alpha *= edge
    return np.stack([nx * 0.5 + 0.5, ny * 0.5 + 0.5, cav, alpha], axis=-1)


def make_smoke():
    res = 256
    atlas = np.zeros((res * 4, res * 4, 4))
    for k in range(16):
        cell = smoke_cell(k, res)
        cy, cx = divmod(k, 4)
        atlas[cy * res:(cy + 1) * res, cx * res:(cx + 1) * res] = cell
        sys.stdout.write(".")
        sys.stdout.flush()
    print()
    save("smoke.png", atlas)
    return atlas


# --- Fireball flipbook -------------------------------------------------------

def make_fireball(res=128, frames=64):
    """A ground burst seen from the side: lumps of burning gas roll outward
    and up from a white-hot core, each cooling from yellow through orange to
    dark red as it travels, their folds darker than their crowns, until only
    lit, lumpy smoke is left."""
    atlas = np.zeros((res * 8, res * 8, 4))
    yy, xx = np.mgrid[0:res, 0:res]
    x = (xx + 0.5) / res * 2.0 - 1.0
    y = 1.0 - (yy + 0.5) / res * 2.0
    r = np.random.default_rng(404)
    lumps = []
    for i in range(22):
        d = r.normal(size=3)
        d[1] = abs(d[1]) * 0.9 - 0.12   # a ground burst throws up and out, not down
        d[2] = abs(d[2]) * 0.6 + 0.1
        d /= np.linalg.norm(d)
        lumps.append((d, r.uniform(0.32, 0.6), r.uniform(0.2, 0.34), r.uniform(-0.25, 0.25)))
    light = np.array([-0.55, 0.62, 0.56])
    light /= np.linalg.norm(light)
    for f in range(frames):
        t = f / (frames - 1)
        g = 1.0 - (1.0 - t) ** 3.0
        rise = 0.16 * t
        wob = fbm(x * 3.0 + 4.0, y * 3.0 - t * 1.5, np.full_like(x, 2.0 + t * 1.2), 4)
        wob2 = fbm(x * 8.0 - 2.0, y * 8.0 - t * 2.5, np.full_like(x, 9.0 + t), 3)
        acc = np.zeros_like(x)
        best = np.full_like(x, -9.0)
        heat_at = np.zeros_like(x)
        inside = np.full_like(x, -1.0)
        k_s = 12.0
        balls = [(np.array([0.0, -0.08 + rise, 0.0]), 0.2 + 0.3 * g, 1.0)]
        for d, speed, rad, hv in lumps:
            c = d * speed * g + np.array([0.0, rise - 0.08, 0.0])
            rr0 = rad * (0.45 + 0.7 * g)
            # Lumps that went further out cool sooner.
            hot = np.clip(1.25 + hv - t * 1.9 - speed * g * 0.8, 0.0, 1.0)
            balls.append((c, rr0, hot))
        for c, rad, hot in balls:
            rr = rad * (1.0 + 0.25 * wob + 0.08 * wob2)
            d2 = (x - c[0]) ** 2 + (y - c[1]) ** 2
            inb = d2 < rr * rr
            z = c[2] + np.sqrt(np.clip(rr * rr - d2, 0.0, None))
            acc += np.where(inb, np.exp(k_s * z), 0.0)
            depth_in = np.clip(1.0 - np.sqrt(d2) / np.maximum(rr, 1e-3), 0.0, 1.0)
            front = inb & (z > best)
            heat_at = np.where(front, hot * (0.35 + 0.65 * depth_in ** 0.6), heat_at)
            best = np.where(front, z, best)
            inside = np.maximum(inside, (rr - np.sqrt(d2)) / np.maximum(rr, 1e-3))
        hgt = np.where(acc > 0, np.log(np.maximum(acc, 1e-30)) / k_s, -0.6)
        dens = smoothstep(-0.02, 0.3 + 0.2 * t, inside + wob2 * 0.12 * (0.3 + t))
        dens = np.clip(dens * (1.0 - 0.25 * t * smoothstep(0.2, 0.6, -wob)), 0.0, 1.0)
        dens *= smoothstep(0.99, 0.88, np.maximum(np.abs(x), np.abs(y)))
        hs = gaussian_filter(np.maximum(hgt, -0.3), 1.2)
        nx, ny, nz = normals_from_height(hs, res * 0.3)
        lam = nx * light[0] + ny * light[1] + nz * light[2]
        cav = (hs - gaussian_filter(hs, 6.0)) * 3.0
        shade = np.clip(lam * 0.6 + 0.4 + cav, 0.0, 1.0)
        # Heat breaks up into glowing folds as it cools; it never reaches the rim.
        pockets = fbm(x * 4.0 + 11.0, y * 4.0 - t * 2.0, np.full_like(x, t * 1.4 + 2.0), 4)
        heat = heat_at * smoothstep(-0.5, 0.2, pockets + (1.0 - t) * 0.8 - 0.3)
        heat *= smoothstep(0.0, 0.35, inside)
        heat = np.clip(heat * (0.85 + 0.3 * wob2) + smoothstep(0.1, 0.0, t) * smoothstep(0.0, 0.5, inside) * 0.5, 0.0, 1.0)
        soot = np.clip(t * 1.2 - heat, 0.0, 1.0)
        cell = np.stack([heat * dens, shade, soot, dens], axis=-1)
        cy_, cx_ = divmod(f, 8)
        atlas[cy_ * res:(cy_ + 1) * res, cx_ * res:(cx_ + 1) * res] = cell
    save("fireball.png", atlas)
    return atlas


# --- Flame tongues -----------------------------------------------------------

def make_flame(w=64, h=128, frames=16):
    atlas = np.zeros((h * 4, w * 4, 4))
    yy, xx = np.mgrid[0:h, 0:w]
    u = (xx + 0.5) / w * 2.0 - 1.0   # -1 .. 1 across
    v = 1.0 - (yy + 0.5) / h         # 0 bottom .. 1 top
    for f in range(frames):
        ph = f / frames * 2.0 * np.pi
        # Loop in time by walking a circle through the noise.
        cz = np.cos(ph) * 0.9
        cw = np.sin(ph) * 0.9
        n = fbm(u * 1.6 + cw, v * 2.4 - f / frames * 2.4 * 0 + cz, np.full_like(u, cw * 1.3 + 4.0), 4)
        n2 = fbm(u * 3.5 + 5.0 + cz, v * 5.0 - 2.0 * ph / (2 * np.pi), np.full_like(u, cz * 2.0 - 3.0), 3)
        sway = (n * 0.35 + n2 * 0.1) * v ** 1.2
        uu = u - sway
        # Broad and rounded at the root, splitting into licks above.
        width = (0.9 * (1.0 - v) ** 0.45 + 0.05) * (0.85 + 0.35 * n2) * smoothstep(-0.25, 0.3, v)
        body = smoothstep(width, width * 0.2, np.abs(uu))
        body *= smoothstep(0.0, 0.3, v) * smoothstep(1.0, 0.55 + 0.25 * n, v)
        body *= smoothstep(-0.3, 0.2, n2 + (1.0 - v) * 0.7)
        heat = body * np.clip((1.0 - v) ** 0.9 * 0.85 * (1.0 - np.abs(uu) / (width + 1e-3) * 0.7) * smoothstep(0.0, 0.35, v) + n2 * 0.12, 0.0, 1.0)
        cell = np.stack([heat, np.zeros_like(u), np.zeros_like(u), np.clip(body * 1.2, 0.0, 1.0)], axis=-1)
        cy_, cx_ = divmod(f, 4)
        atlas[cy_ * h:(cy_ + 1) * h, cx_ * w:(cx_ + 1) * w] = cell
    save("flame.png", atlas)


# --- Muzzle flashes ----------------------------------------------------------

def make_flash(res=128):
    atlas = np.zeros((res * 2, res * 2, 4))
    yy, xx = np.mgrid[0:res, 0:res]
    u = (xx + 0.5) / res * 2.0 - 1.0
    v = 1.0 - (yy + 0.5) / res  # 0 at the muzzle (bottom) .. 1 at the tip
    for k in range(3):
        r = np.random.default_rng(50 + k)
        # A bright plug at the muzzle, a cone of flame, and petals out to the side.
        n = fbm(u * 3.0 + k * 10, v * 4.0, np.full_like(u, k * 3.3), 3)
        cone_w = 0.14 + 0.32 * v ** 0.7
        cone = smoothstep(cone_w, cone_w * 0.3, np.abs(u)) * smoothstep(1.0, 0.5 + 0.2 * n, v) * smoothstep(0.0, 0.04, v)
        petals = np.zeros_like(u)
        for s in (-1, 1):
            a = r.uniform(0.5, 0.9)
            length = r.uniform(0.45, 0.7)
            px = s * (v * np.tan(a))
            d = np.abs(u - px * 0.9)
            along = v / np.cos(a)
            petals = np.maximum(petals, smoothstep(0.12, 0.0, d) * smoothstep(length, length * 0.3, along) * smoothstep(0.0, 0.05, v))
        plug = np.exp(-(u ** 2) / 0.02 - (v - 0.08) ** 2 / 0.012)
        dens = np.clip(np.maximum(cone, petals * 0.85) * (0.75 + 0.5 * n) + plug, 0.0, 1.0)
        heat = np.clip(plug * 1.2 + cone * (1.0 - v) * 0.9 + petals * 0.55, 0.0, 1.0) * dens
        cy_, cx_ = divmod(k, 2)
        atlas[cy_ * res:(cy_ + 1) * res, cx_ * res:(cx_ + 1) * res] = np.stack([heat, np.zeros_like(u), np.zeros_like(u), dens], axis=-1)
    # Front view: a star.
    x = u
    y = (1.0 - (yy + 0.5) / res) * 2.0 - 1.0
    rr = np.sqrt(x * x + y * y)
    ang = np.arctan2(y, x)
    rays = np.abs(np.cos(ang * 2.5 + 0.3)) ** 6 * 0.7 + np.abs(np.cos(ang * 4.0)) ** 10 * 0.4
    n = fbm(np.cos(ang) * 2.0, np.sin(ang) * 2.0, rr * 2.0, 3)
    star = smoothstep(0.25 + rays * 0.7 + n * 0.12, 0.0, rr)
    core = np.exp(-rr * rr / 0.03)
    dens = np.clip(star + core, 0.0, 1.0)
    heat = np.clip(core * 1.1 + star * 0.6, 0.0, 1.0) * dens
    atlas[res:, res:] = np.stack([heat, np.zeros_like(u), np.zeros_like(u), dens], axis=-1)
    save("flash.png", atlas)


# --- Blast marks -------------------------------------------------------------

def make_crater(res=256):
    atlas = np.zeros((res, res * 2, 4))
    yy, xx = np.mgrid[0:res, 0:res]
    x = (xx + 0.5) / res * 2.0 - 1.0
    y = (yy + 0.5) / res * 2.0 - 1.0
    rr = np.sqrt(x * x + y * y)
    ang = np.arctan2(y, x)
    for k in range(2):
        r = np.random.default_rng(70 + k)
        n = fbm(x * 3.0 + k * 9, y * 3.0, np.full_like(x, k * 2.0), 5)
        fine = fbm(x * 11.0 + k, y * 11.0, np.full_like(x, 5.0 + k), 3)
        # Rays of thrown soil, uneven in length.
        ray_n = fbm(np.cos(ang) * 2.2 + k * 4, np.sin(ang) * 2.2, np.full_like(x, 1.0 + k), 4)
        rays = np.clip(0.5 + ray_n * 1.4, 0.0, 1.0) ** 2
        reach = 0.45 + 0.5 * rays
        thrown = smoothstep(reach, reach * 0.4, rr) * smoothstep(0.12, 0.32, rr) * (0.55 + 0.6 * fine)
        clods = smoothstep(0.55, 0.75, fbm(x * 18.0 + k * 3, y * 18.0, np.full_like(x, 9.0), 2) + 0.4 * rays) * smoothstep(0.95, 0.5, rr)
        thrown = np.clip(thrown + clods * 0.7, 0.0, 1.0)
        bowl_r = 0.3 + 0.05 * n
        bowl = smoothstep(bowl_r, 0.0, rr)
        soot = np.clip(smoothstep(0.62 + 0.15 * n, 0.05, rr) * (0.7 + 0.5 * fine), 0.0, 1.0)
        # Bowl shade: dark on the upper left inner wall, a lit rim beyond.
        rim = smoothstep(bowl_r - 0.08, bowl_r, rr) * smoothstep(bowl_r + 0.12, bowl_r, rr)
        side = (x * -0.6 + y * -0.6)
        shade = np.clip(0.5 - bowl * 0.25 + bowl * side * 0.35 + rim * (0.25 - side * 0.2), 0.0, 1.0)
        cover = np.clip(np.maximum(soot * 0.95, thrown) + bowl, 0.0, 1.0) * smoothstep(1.0, 0.8, rr)
        atlas[:, k * res:(k + 1) * res] = np.stack([soot, thrown, shade, cover], axis=-1)
    save("crater.png", atlas)


def preview(atlas, path):
    """Lights a normal-mapped atlas so it can be checked by eye."""
    nx = atlas[..., 0] * 2 - 1
    ny = atlas[..., 1] * 2 - 1
    nz = np.sqrt(np.clip(1 - nx * nx - ny * ny, 0, 1))
    L = np.array([-0.5, 0.6, 0.62])
    L /= np.linalg.norm(L)
    dif = np.clip(nx * L[0] + ny * L[1] + nz * L[2], 0, 1)
    col = (0.35 + 0.65 * dif) * (0.6 + 0.4 * atlas[..., 2])
    a = atlas[..., 3]
    bg = 0.35
    img = col * a + bg * (1 - a)
    Image.fromarray(to_u8(np.stack([img, img, img], -1)), "RGB").save(path)


if __name__ == "__main__":
    want = sys.argv[1:] or ["smoke", "fireball", "flame", "flash", "crater"]
    if "smoke" in want:
        a = make_smoke()
        if os.environ.get("FX_PREVIEW"):
            preview(a, os.environ["FX_PREVIEW"])
    if "fireball" in want:
        make_fireball()
    if "flame" in want:
        make_flame()
    if "flash" in want:
        make_flash()
    if "crater" in want:
        make_crater()
