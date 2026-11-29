#!/usr/bin/env python3
"""Renders every sound in the game to game/assets/audio/.

Everything is made here from first principles (no recordings): a gunshot is a
blast-wave pulse plus propellant-gas noise plus the gun's own mechanism, all
of it driven into saturation and then played into a synthesised outdoor
impulse response (ground bounce, scattered early echoes, slap-back from far
tree lines, a diffuse tail whose highs die first). Explosions add a low body,
a mid "roar", raining debris and a long rumble.

Each world sound is rendered in several variations and at two distances:
  <key>_n<i>  near: 44.1 kHz stereo, crisp and full
  <key>_f<i>  far:  22.05 kHz mono, no crack, no mechanism, mostly echo

Run:  python game/tools/audio_render.py            (everything)
      python game/tools/audio_render.py rifle boom (only keys starting so)
Needs numpy, scipy, soundfile, and ffmpeg on PATH for the .ogg files.
Results are reproducible: every random stream is seeded from the file name.
"""
import os
import subprocess
import sys
import zlib

import numpy as np
import scipy.signal as sg
import soundfile as sf
from scipy.ndimage import maximum_filter1d

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import audio_report as rep  # noqa: E402  (loudness measurement)

SR = 44100
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "assets", "audio"))
ONLY = [a for a in sys.argv[1:] if not a.startswith("-")]
WRITTEN = []


# --- Small tools -------------------------------------------------------------

CUR = [""]


def rng_for(name):
    CUR[0] = name
    return np.random.default_rng(zlib.crc32(name.encode()))


def secs(t):
    return max(1, int(round(t * SR)))


def db(x):
    return 10.0 ** (x / 20.0)


def lp(x, f, order=2):
    return sg.sosfilt(sg.butter(order, min(f, SR * 0.49), "low", fs=SR, output="sos"), x, axis=0)


def hp(x, f, order=2):
    return sg.sosfilt(sg.butter(order, f, "high", fs=SR, output="sos"), x, axis=0)


def bp(x, lo, hi, order=2):
    return sg.sosfilt(sg.butter(order, [lo, min(hi, SR * 0.49)], "band", fs=SR, output="sos"), x, axis=0)


def tvec(n):
    return np.arange(n) / SR


def decay(n, t60, attack=0.0):
    t = tvec(n)
    e = 10.0 ** (-3.0 * t / t60)
    if attack > 0.0:
        e *= np.minimum(1.0, t / attack)
    return e


def shaped_noise(rng, n, pts):
    """White noise given an exact spectrum: pts is [(Hz, dB), ...]."""
    spec = np.fft.rfft(rng.standard_normal(n))
    f = np.fft.rfftfreq(n, 1.0 / SR)
    fx = np.log(np.array([p[0] for p in pts], dtype=float))
    gx = np.array([p[1] for p in pts], dtype=float)
    g = np.interp(np.log(np.maximum(f, 1.0)), fx, gx, left=-80.0, right=-80.0)
    out = np.fft.irfft(spec * db(g), n)
    return out / (np.sqrt(np.mean(out ** 2)) + 1e-12)


def mix(parts, length=None):
    """parts: [(signal, start seconds, gain)]. Mono."""
    end = max(secs(at) + len(s) for s, at, _ in parts) if length is None else secs(length)
    out = np.zeros(end)
    for s, at, g in parts:
        i = int(round(at * SR))
        m = min(len(s), end - i)
        if m > 0:
            out[i:i + m] += s[:m] * g
    return out


def sat(x, drive):
    """Soft clipping, the way a microphone and preamp flatten a gunshot."""
    return np.tanh(x * drive) / np.tanh(drive)


def friedlander(tp, b=1.0):
    """The pressure of a blast wave: instant rise, fall through zero at tp,
    a shallow suction phase after."""
    n = secs(tp * 9.0)
    x = tvec(n) / tp
    return (1.0 - x) * np.exp(-b * x)


def nwave(dur):
    """The sonic boom of a supersonic round: a tiny N."""
    n = max(4, secs(dur))
    return np.linspace(1.0, -1.0, n)


def sweep(n, f0, f1, t60, curve=4.0):
    """A sine falling from f0 to f1, for the chest thump."""
    t = tvec(n)
    f = f1 + (f0 - f1) * np.exp(-t * curve / (n / SR))
    return np.sin(2.0 * np.pi * np.cumsum(f) / SR) * decay(n, t60)


def modal(rng, n, freqs, t60, amps=None, spread=0.5):
    """Struck metal: a set of inharmonic partials, each ringing down."""
    t = tvec(n)
    out = np.zeros(n)
    for k, f in enumerate(freqs):
        a = (amps[k] if amps is not None else 1.0 / (1.0 + 0.35 * k)) * rng.uniform(0.6, 1.0)
        d = t60 * rng.uniform(1.0 - spread, 1.0) / (1.0 + 0.25 * k)
        out += a * np.sin(2.0 * np.pi * f * t + rng.uniform(0, 6.28)) * 10.0 ** (-3.0 * t / d)
    out *= np.minimum(1.0, t / 0.0004)
    return out / (np.max(np.abs(out)) + 1e-12)


def click(rng, lo, hi, t60, n=None):
    """A short bright knock: mechanism, latch, stone on stone."""
    n = n or secs(t60 * 2.5)
    k = int(rng.integers(3, 6))
    fr = np.exp(rng.uniform(np.log(lo), np.log(hi), k))
    m = modal(rng, n, np.sort(fr), t60)
    nz = bp(rng.standard_normal(n), lo, hi) * decay(n, t60 * 0.4)
    return m + 0.6 * nz / (np.max(np.abs(nz)) + 1e-12)


def grains(rng, dur, rate, lo, hi, grain_ms=(1.0, 5.0), order=2):
    """Many small impacts: debris, grit, rubble, fire crackle.
    rate(t) gives impacts per second."""
    n = secs(dur)
    t = tvec(n)
    r = np.maximum(rate(t), 0.0) / SR
    hits = rng.random(n) < r
    train = np.where(hits, rng.lognormal(0.0, 0.7, n) * rng.choice([-1.0, 1.0], n), 0.0)
    out = np.zeros(n)
    # Three grain shapes so the pile is not one sound repeated.
    pick = rng.integers(0, 3, n)
    for k in range(3):
        g = secs(rng.uniform(*grain_ms) / 1000.0 * 4.0)
        kern = rng.standard_normal(g) * decay(g, rng.uniform(*grain_ms) / 1000.0)
        out += sg.fftconvolve(np.where(pick == k, train, 0.0), kern)[:n]
    return bp(out, lo, hi, order)


def lfo_noise(rng, n, rate_hz, depth):
    """A slow random wobble around 1, for turbulence."""
    m = lp(rng.standard_normal(n), rate_hz, 2)
    m /= np.max(np.abs(m)) + 1e-12
    return 1.0 + depth * m


def compress(x, thr_db=-18.0, ratio=3.0, hold_ms=2.0, rel_ms=70.0):
    """Instant attack, slow release: brings the tail up under the transient
    the way a recording chain does."""
    mono = np.max(np.abs(x), axis=1) if x.ndim == 2 else np.abs(x)
    pk = maximum_filter1d(mono, size=secs(hold_ms / 1000.0) * 2 + 1)
    a = np.exp(-1.0 / (rel_ms / 1000.0 * SR))
    env = np.maximum(pk, sg.lfilter([1.0 - a], [1.0, -a], pk))
    over = np.maximum(0.0, 20.0 * np.log10(env + 1e-9) - thr_db)
    g = db(-over * (1.0 - 1.0 / ratio))
    return x * (g[:, None] if x.ndim == 2 else g)


def shelf(x, f, gain_db, kind="low"):
    """A gentle tone control (RBJ shelf, slope 0.7)."""
    a = 10.0 ** (gain_db / 40.0)
    w = 2.0 * np.pi * f / SR
    al = np.sin(w) / 2.0 * np.sqrt((a + 1.0 / a) * (1.0 / 0.7 - 1.0) + 2.0)
    c = np.cos(w)
    q = 2.0 * np.sqrt(a) * al
    if kind == "low":
        b = [a * ((a + 1) - (a - 1) * c + q), 2 * a * ((a - 1) - (a + 1) * c), a * ((a + 1) - (a - 1) * c - q)]
        d = [(a + 1) + (a - 1) * c + q, -2 * ((a - 1) + (a + 1) * c), (a + 1) + (a - 1) * c - q]
    else:
        b = [a * ((a + 1) + (a - 1) * c + q), -2 * a * ((a - 1) + (a + 1) * c), a * ((a + 1) + (a - 1) * c - q)]
        d = [(a + 1) - (a - 1) * c + q, 2 * ((a - 1) - (a + 1) * c), (a + 1) - (a - 1) * c - q]
    return sg.lfilter(np.array(b) / d[0], np.array(d) / d[0], x, axis=0)


def tone_eq(x, name):
    """Final balance per sound, set by measurement (see audio_report.py)."""
    key = name[:name.rfind("_") + 2] if ("_n" in name or "_f" in name) else name
    for kind, f, g in EQ.get(key, ()):
        x = shelf(x, f, g, kind) if kind in ("low", "high") else (hp(x, f, int(g)) if kind == "hp" else lp(x, f, int(g)))
    return x


EQ = {"cannon_f": [("low", 110, -7.0)], "cannon_n": [("low", 90, -3.0), ("high", 2000, 4.0)], "boom_big_f": [("low", 100, -5.0)], "atgun_f": [("low", 100, -4.0)],
      "boom_veh_f": [("low", 100, -3.0)], "boom_f": [("low", 100, -3.0)], "collapse_f": [("low", 110, -5.0)], "collapse_n": [("low", 110, -3.0), ("high", 1500, 3.0)],
      "place_n": [("low", 160, -6.0), ("high", 900, 5.0)],
      # Presence for the close recordings, so a busy fight is cracks over rumble and not rumble alone.
      "boom_small_n": [("high", 2000, 4.0)], "boom_n": [("high", 2000, 3.5)], "boom_veh_n": [("high", 2000, 3.0)], "boom_big_n": [("high", 2000, 3.0)],
      "atgun_n": [("high", 2000, 3.0)], "autocannon_n": [("high", 1800, 3.0)], "rocket_n": [("high", 2000, 2.0)]}
MUSIC_EQ = [("low", 110, -7.0), ("high", 500, 3.0)]


def norm(x, peak_db=0.0):
    return x * (db(peak_db) / (np.max(np.abs(x)) + 1e-12))


# --- The open air ------------------------------------------------------------

def outdoor_ir(rng, t60=1.0, wet=0.3, hf=0.3, slaps=(), slap_lp=2500.0, er=14, er_start=0.035,
               build=0.03, tail_lp=9000.0, stereo=True, direct=1.0, ground=True, tilt=1.4, slap_gain=0.4, slap_len=1.0):
    """Impulse response of open ground with things on it.
    wet is the energy of everything after the direct sound, relative to it."""
    # Open ground has no walls. What made the old response sound like the
    # inside of a can was a crowd of reflections in the first fifty
    # milliseconds, a hard ground bounce a millisecond behind the shot (a
    # comb filter) and a dense tail starting at once: a small room. Here the
    # direct sound stands alone, a few soft dull returns come back from
    # things tens of metres off, and the tail is a late low roll.
    wet *= 0.4 if stereo else 0.1
    # Slap-back off far tree lines and slopes is what reads as "echo": close
    # by it is all but buried in the tail, and even far off it is a wash,
    # not a repeat.
    slap_gain *= 0.25 if stereo else 0.4
    slap_len *= 1.8
    tail_lp = min(tail_lp, 4200.0)
    build = max(build, 0.07)
    n = secs(max(t60 * 1.25, 0.3))
    ch = 2 if stereo else 1
    t = tvec(n)
    tail = np.zeros((n, ch))
    edges = [25, 110, 260, 600, 1400, 3200, 7000, 16000]
    for b in range(len(edges) - 1):
        k = b / (len(edges) - 2)
        tb = t60 * (1.1 + (hf - 1.1) * k ** 0.8)
        nz = bp(rng.standard_normal((n, ch)), edges[b], edges[b + 1], 2)
        # Swells in late, then falls off as distance does (a power law) and
        # not as a room does (a straight line in decibels).
        env = (1.0 - np.exp(-t / build)) ** 2 * (1.0 + t / 0.12) ** -1.5 * 10.0 ** (-3.0 * t / tb)
        # The bottom two bands are held down: a tail that is mostly bass is
        # the boom of a drum skin, and it answers loudest to the low sounds.
        tail += nz * env[:, None] * db(-tilt * b - (9.0, 4.0, 0.0, 0.0, 0.0, 0.0, 0.0)[b])
    tail = lp(tail, tail_lp, 1)
    # A few scattered returns, none sooner than 70 ms (twelve metres out and
    # back), each a dull smear.
    early = np.zeros((n, ch))
    count = int(rng.poisson(er * 0.2))
    first = max(er_start, 0.07)
    for _ in range(count):
        at = first + (rng.random() ** 0.7) * min(0.5, t60 * 0.6)
        i = secs(at)
        g = secs(rng.uniform(0.004, 0.012) * (1.0 + at * 8.0))
        if i + g >= n:
            continue
        grain = rng.standard_normal(g) * np.hanning(g)
        grain = lp(grain, max(700.0, 5000.0 * np.exp(-at / 0.2)), 1)
        grain /= np.sqrt(np.sum(grain ** 2)) + 1e-12
        amp = (first / at) ** 0.8 * rng.uniform(0.35, 1.0)
        pan = rng.uniform(0.15, 0.85)
        gains = [np.cos(pan * np.pi / 2), np.sin(pan * np.pi / 2)] if stereo else [0.8]
        for c in range(ch):
            early[i:i + g, c] += grain * amp * gains[c]
    # Slap-back from far tree lines and slopes: not a second shot but a dull,
    # spread-out answer, tens of milliseconds wide.
    slap = np.zeros((n, ch))
    for at, amp in slaps:
        at *= rng.uniform(0.85, 1.15)
        i = secs(at)
        g = secs(rng.uniform(0.035, 0.09) * (1.0 + at) * slap_len)
        if i + g >= n:
            continue
        tg = tvec(g)
        grain = rng.standard_normal(g) * np.minimum(1.0, tg / (0.006 * slap_len ** 2)) * np.exp(-tg / (g / SR * 0.3))
        grain = lp(grain, slap_lp * rng.uniform(0.8, 1.2), 3)
        grain /= np.sqrt(np.sum(grain ** 2)) + 1e-12
        pan = rng.uniform(0.1, 0.9)
        gains = [np.cos(pan * np.pi / 2), np.sin(pan * np.pi / 2)] if stereo else [0.8]
        for c in range(ch):
            slap[i:i + g, c] += grain * amp * gains[c]
    unit = lambda v: v / np.sqrt(np.sum(v ** 2) / ch + 1e-12)
    rest = unit(tail) + 0.35 * unit(early) + slap_gain * unit(slap)
    rest *= np.sqrt(wet) / np.sqrt(np.sum(rest ** 2) / ch + 1e-12)
    ir = rest
    ir[0, :] += direct
    return ir


def room_ir(rng, t60=0.25, size_ms=6.0, wet=0.8):
    """A small hard box: the inside of a gun emplacement."""
    n = secs(t60 * 1.3)
    t = tvec(n)
    ir = np.zeros(n)
    for _ in range(40):
        at = rng.uniform(size_ms * 0.4, size_ms * 6.0) / 1000.0
        ir[secs(at)] += rng.choice([-1.0, 1.0]) * (size_ms / 1000.0 / at) * rng.uniform(0.5, 1.0)
    ir += bp(rng.standard_normal(n), 150, 3500) * 10.0 ** (-3.0 * t / t60) * 0.08
    ir = lp(ir, 3800, 1)
    ir *= np.sqrt(wet) / np.sqrt(np.sum(ir ** 2))
    ir[0] += 1.0
    return ir


def space(dry, ir):
    if ir.ndim == 1:
        return sg.fftconvolve(dry, ir)
    return np.stack([sg.fftconvolve(dry, ir[:, c]) for c in range(ir.shape[1])], axis=1)


def master(x, thr=-16.0, ratio=3.0, rel=70.0, clip=1.6, fade=0.2, floor_db=-62.0, name=""):
    """Recording-chain finish: balance, level, squeeze, clip, trim the silence, fade."""
    x = hp(x, 28.0, 2)
    x = norm(tone_eq(x, name or CUR[0]))
    x = compress(x, thr, 1.0 + (ratio - 1.0) * 0.45, 2.0, rel)
    x = sat(norm(x), clip)
    mono = np.max(np.abs(x), axis=1) if x.ndim == 2 else np.abs(x)
    loud = np.nonzero(mono > db(floor_db))[0]
    end = min(len(x), (loud[-1] if len(loud) else len(x) - 1) + secs(0.02))
    x = x[:end]
    f = min(len(x) // 2, secs(fade))
    ramp = np.linspace(1.0, 0.0, f) ** 2
    if x.ndim == 2:
        x[-f:] *= ramp[:, None]
    else:
        x[-f:] *= ramp
    return norm(x, -1.0)


def far_air(x, cut=1500.0):
    """What distance does: the air eats the highs and the edge softens."""
    return lp(lp(x, cut, 1), cut * 2.6, 2)


def write(name, x, far=False, ogg=None):
    """near: 44.1 kHz as given. far: 22.05 kHz mono. Long sounds go to .ogg."""
    os.makedirs(OUT, exist_ok=True)
    sr = SR
    if far:
        if x.ndim == 2:
            x = x.mean(axis=1)
        x = norm(sg.resample_poly(x, 1, 2), -1.0)
        sr = SR // 2
    dur = len(x) / sr
    if ogg is None:
        ogg = dur > 2.05 and not far
    # Shaped dither is not worth it at these levels; plain rounding.
    path = os.path.join(OUT, name + ".wav")
    for ext in (".wav", ".ogg"):
        old = os.path.join(OUT, name + ext)
        if os.path.exists(old):
            os.remove(old)
    sf.write(path, x, sr, subtype="PCM_16")
    if ogg:
        q = ogg if isinstance(ogg, (int, float)) and not isinstance(ogg, bool) else 7
        dst = os.path.join(OUT, name + ".ogg")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", path, "-c:a", "libvorbis", "-q:a", str(q), dst], check=True)
        os.remove(path)
        path = dst
    WRITTEN.append((name, path, dur))
    return path


def want(key):
    return not ONLY or any(key.startswith(o) for o in ONLY)


# --- The open field ------------------------------------------------------------
#
# Round 0's review measured the old chain: the reverb was normalised on its
# own impulse response, not on the weapon played into it, so a long rifle or
# an autocannon came out with nearly as much reflected energy as direct
# sound; every source was a decaying band of noise (a drum skin) on top of
# the same coloured room. Here every event is built as a dry source (the
# pressure pulses, gas, mechanism, debris) and its reflections separately,
# and the two are mixed at a set direct-to-reverberant ratio measured on the
# real signals. The reflections are sparse returns from scattered things
# (trees, walls, slopes), growing denser and duller with time, not a room.

def field_ir(rng, length, first=0.035, d0=400.0, d1=5000.0, decay=0.2, bright=1.0, rumble=0.0, rumble_t=1.2, stereo=True, low=-1.0):
    """Reflections of open ground with things on it; no direct sound: a few
    distinct returns off the nearest things (a wall, a tree line), then a
    diffuse scatter that starts sparse and thickens, dulling as it goes.
    low: the level (dB) of its lowest band."""
    d0 = min(d0, 160.0)
    # Long enough for the slowest band and the rumble to die, then tapered:
    # a cut-off tail is a hard stop the ear catches.
    length = max(length, first + decay * 1.5 * 5.0, first + (rumble_t * 4.0 if rumble > 0 else 0.0))
    n = secs(length)
    t = tvec(n)
    ch = 2 if stereo else 1
    out = np.zeros((n, ch))
    after = np.maximum(t - first, 0.0)
    rate = (d0 + (d1 - d0) * np.minimum(1.0, after / max(length * 0.4, 0.05))) * (t >= first)
    # Low bands ring longer, highs die first (air and leaves eat them).
    for lo, hi, scale, g in ((45, 200, 1.5, low), (200, 700, 1.25, 0.0), (700, 2000, 1.0, -1.5), (2000, 5000, 0.7 * bright, -4.0), (5000, 12000, 0.45 * bright, -8.0)):
        env = (1.0 - np.exp(-after / 0.012)) * (1.0 + after / 0.05) ** -1.0 * np.exp(-t / (decay * scale))
        for c in range(ch):
            hits = rng.random(n) < rate / SR
            amp = np.where(hits, rng.rayleigh(1.0, n) * rng.choice([-1.0, 1.0], n), 0.0) * env
            out[:, c] += bp(amp, lo, hi, 2) * db(g)
    # The nearest few things answer one by one: short smeared returns,
    # dulled by distance, each from its own direction.
    diffuse = np.sqrt(np.mean(out ** 2))
    for _ in range(int(rng.integers(3, 7))):
        at = first + rng.uniform(0.005, 0.22)
        g = secs(rng.uniform(0.002, 0.006) * (1.0 + at * 6.0))
        i = secs(at)
        if i + g >= n:
            continue
        grain = lp(rng.standard_normal(g) * np.hanning(g), max(1500.0, 6000.0 * np.exp(-at / 0.25)), 1)
        grain *= diffuse * np.sqrt(n / g) * rng.uniform(0.25, 0.5) * (first / at) ** 0.7 / (np.sqrt(np.mean(grain ** 2)) + 1e-12) * 0.35
        pan = rng.uniform(0.1, 0.9)
        gains = [np.cos(pan * np.pi / 2), np.sin(pan * np.pi / 2)] if stereo else [0.8]
        for c in range(ch):
            out[i:i + g, c] += grain * gains[c]
    if rumble > 0.0:
        for c in range(ch):
            # The roll of a big report off hills and the ground: slow and
            # uneven, never a clean decay.
            r = lp(rng.standard_normal(n), 170.0, 2) * (1.0 - np.exp(-after / 0.09)) * np.exp(-t / rumble_t) * lfo_noise(rng, n, 3.5, 0.85) * (t >= first)
            out[:, c] += r * rumble * np.sqrt(np.mean(out[:, c] ** 2) / (np.mean(r ** 2) + 1e-20)) * 2.0
    tail = secs(length * 0.3)
    out[-tail:] *= np.cos(np.linspace(0.0, np.pi / 2, tail))[:, None] ** 2
    return out if stereo else out[:, 0]


def env_mix(dry, ir, dr_db):
    """The dry source, centred, plus its reflections at dr_db (dry energy over
    reflected energy, measured on the convolved signal itself)."""
    wet = space(dry, ir)
    ch = wet.shape[1] if wet.ndim == 2 else 1
    g = np.sqrt(np.sum(dry ** 2) / (np.sum(wet ** 2) / ch * db(dr_db) ** 2 + 1e-20))
    out = wet * g
    if out.ndim == 2:
        out[:len(dry)] += dry[:, None]
    else:
        out[:len(dry)] += dry
    return out


def far_eq(x, air=5000.0):
    """Distance: air takes the top off gradually, the ground at a grazing
    angle takes a little of the low mids; the attack stays."""
    x = lp(x, air, 1)
    x = shelf(x, air * 0.5, -5.0, "high")
    return peak(x, 450.0, -4.0, 0.8)


def peak(x, f, gain_db, q=1.0):
    a = 10 ** (gain_db / 40)
    w = 2 * np.pi * f / SR
    al = np.sin(w) / (2 * q)
    b = [1 + al * a, -2 * np.cos(w), 1 - al * a]
    d = [1 + al / a, -2 * np.cos(w), 1 - al / a]
    return sg.lfilter(np.array(b) / d[0], np.array(d) / d[0], x, axis=0)


def tv_lowpass(x, cut, q=0.707, block=64):
    """A low-pass whose cutoff moves (one value per sample); the state carries
    across blocks, so a sweep is smooth (no overlapping windows)."""
    n = len(x)
    out = np.empty_like(x)
    zi = np.zeros(2)
    for i in range(0, n, block):
        c = float(np.clip(cut[min(i + block // 2, n - 1)], 20.0, SR * 0.45))
        w = 2 * np.pi * c / SR
        al = np.sin(w) / (2 * q)
        cw = np.cos(w)
        b = np.array([(1 - cw) / 2, 1 - cw, (1 - cw) / 2]) / (1 + al)
        a = np.array([1.0, -2 * cw / (1 + al), (1 - al) / (1 + al)])
        out[i:i + block], zi = sg.lfilter(b, a, x[i:i + block], zi=zi)
    return out


def burst_env(n, rise, tau, power=2.5):
    """Fast rise, then a power-law fall: most of it gone at once, a little
    lingering; not the clean exponential of a struck skin."""
    t = tvec(n)
    return (1.0 - np.exp(-t / max(rise, 1e-5))) * (1.0 + t / tau) ** -power


def fade_out(n, share=0.4):
    """1, then a smooth fall to 0 over the last share of n samples."""
    f = np.ones(n)
    k = max(1, int(n * share))
    f[-k:] = np.cos(np.linspace(0.0, np.pi / 2, k)) ** 2
    return f


def put(dst, src, at, gain=1.0):
    i = int(round(at * SR))
    m = min(len(src), len(dst) - i)
    if m > 0 and i >= 0:
        dst[i:i + m] += src[:m] * gain


def mech(rng, lo, hi, t):
    """A mechanism noise (bolt, belt, breech): mostly a short band of noise,
    a faint ring under it."""
    n = secs(t * 7)
    tt = tvec(n)
    nz = bp(rng.standard_normal(n), lo, hi, 2) * np.exp(-tt / t)
    m = modal(rng, n, np.sort(np.exp(rng.uniform(np.log(lo), np.log(hi), 3))), t * 2.5)
    return norm(norm(nz) + 0.25 * m)


def limit(x, ceiling_db=-1.0, release_ms=12.0, look_ms=1.0):
    """A look-ahead peak limiter: only the tips of the transients are held."""
    c = db(ceiling_db)
    mono = np.max(np.abs(x), axis=1) if x.ndim == 2 else np.abs(x)
    need = np.minimum(1.0, c / np.maximum(mono, 1e-9))
    la = secs(look_ms / 1000.0)
    g = -maximum_filter1d(-need, size=2 * la + 1)
    g = np.concatenate([g[la:], np.ones(la)])
    a = np.exp(-1.0 / (release_ms / 1000.0 * SR))
    gr = 1.0 - g
    sm = np.maximum(gr, sg.lfilter([1.0 - a], [1.0, -a], gr))
    g = 1.0 - sm
    return x * (g[:, None] if x.ndim == 2 else g), float(-20 * np.log10(np.min(g) + 1e-9))


def l400(x):
    """Loudness of the loudest 400 ms (K-weighted), as the game hears the
    file: a mono file plays on both speakers."""
    st = x if x.ndim == 2 else np.stack([x, x], axis=1)
    kw = rep.k_weight(st, SR)
    p = np.sum(kw ** 2, axis=1)
    win = min(len(p), secs(0.4))
    cs = np.concatenate([[0.0], np.cumsum(p)])
    return -0.691 + 10 * np.log10(np.max(cs[win:] - cs[:-win]) / win + 1e-12)


def trim(x, floor_db=-66.0, fade=0.03):
    x = hp(x, 25.0, 2)
    mono = np.max(np.abs(x), axis=1) if x.ndim == 2 else np.abs(x)
    loud = np.nonzero(mono > np.max(mono) * db(floor_db))[0]
    x = x[:(loud[-1] if len(loud) else len(x) - 1) + secs(0.02)]
    f = min(len(x) // 2, secs(fade))
    ramp = np.linspace(1.0, 0.0, f) ** 2
    x[-f:] *= ramp[:, None] if x.ndim == 2 else ramp
    return x


## Event loudness of every world sound's close take (L400, LUFS), set so the
## hierarchy holds before the game's own distance and mix: a rifle shot is
## the reference; the far takes match their close takes at the same level.
LOUD_REF = -27.0
LOUD = {"rifle": 0.0, "mg": 2.0, "bunker": 3.5, "sniper": 3.5, "autocannon": 5.5, "launcher": 4.0, "rocket": 6.0, "atgun": 7.5,
        "cannon": 8.5, "hit_dirt": -8.0, "hit_wall": -7.0, "hit_metal": -6.0, "hit_shell": -1.0, "boom_small": 6.0, "boom": 8.5,
        "boom_small_m": 6.0, "boom_small_w": 6.0, "boom_m": 8.5, "boom_w": 8.5,
        "boom_veh": 9.5, "boom_big": 11.0, "collapse": 3.0, "clang": 2.0}
LIMITED = []


def write_cal(name, key, x, far):
    """Calibrated write: the take is set to its key's loudness, its peaks held
    under -1 dBFS by the limiter (the amount is logged)."""
    if far:
        x = x.mean(axis=1) if x.ndim == 2 else x
        x = sg.resample_poly(x, 1, 2)
        lx = l400(sg.resample_poly(x, 2, 1))
    else:
        lx = l400(x)
    x = x * db(LOUD_REF + LOUD[key] - lx)
    x, gr = limit(x, -1.0, 15.0 if key.startswith("boom") or key in ("cannon", "atgun", "collapse") else 8.0)
    LIMITED.append((name, gr))
    os.makedirs(OUT, exist_ok=True)
    sr = SR // 2 if far else SR
    for ext in (".wav", ".ogg"):
        old = os.path.join(OUT, name + ext)
        if os.path.exists(old):
            os.remove(old)
    path = os.path.join(OUT, name + ".wav")
    sf.write(path, x, sr, subtype="PCM_16")
    if not far and len(x) / sr > 2.05:
        # Long close takes go to Vorbis, which keeps the download small.
        dst = os.path.join(OUT, name + ".ogg")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", path, "-c:a", "libvorbis", "-q:a", "4", dst], check=True)
        os.remove(path)
        path = dst
    WRITTEN.append((name, path, len(x) / sr))


# --- Guns ---------------------------------------------------------------------
# A round is: the supersonic crack (rifles, heavy rounds), the muzzle blast
# (a sharp pressure pulse and the slower push of the gas cloud behind it,
# deterministic, no resonance), the propellant gas tearing out (broadband
# noise with a fast power-law fall and a ragged turbulent texture) and, close
# up, the mechanism. Each weapon differs in pulse widths, gas colour and
# length, cadence and mechanism, so it can be told by ear.

G_RIFLE = [(200, -26), (600, -13), (1500, -3), (2800, 0), (5000, -1), (9000, -6), (16000, -18)]
G_SNIPER = [(150, -22), (500, -11), (1200, -3), (2500, 0), (4500, 0), (9000, -5), (16000, -16)]
G_MG = [(150, -20), (500, -8), (1200, -1), (2200, 0), (4500, -3), (9000, -10), (15000, -22)]
G_HMG = [(100, -16), (300, -6), (700, 0), (1500, 0), (3000, -4), (6000, -12), (12000, -24)]
G_AC = [(80, -22), (250, -11), (700, -1), (1500, 0), (3000, -3), (7000, -12), (12000, -24)]
G_AT = [(100, -15), (400, -7), (1000, -1), (2200, 0), (4000, -3), (8000, -10), (14000, -22)]
G_TANK = [(50, -14), (130, -5), (350, -3), (900, 0), (2200, -5), (6000, -15), (12000, -28)]
MOTOR = [(200, -26), (500, -13), (900, -4), (1800, 0), (3500, -1), (7000, -7), (14000, -20)]
ROAR = [(50, -11), (130, -4), (350, -3), (900, 0), (2200, -5), (6000, -14), (12000, -26)]
DIRT = [(300, -18), (900, -6), (2000, 0), (4000, -1), (8000, -8), (14000, -20)]

# tp, tp2: pulse widths (s); body: the gas push against the sharp pulse;
# gas: (level, spectrum, rise, power-law time); crack: (level, N-wave length);
# mech: [(time, dB, band, decay)]; rounds and gap: per event; env/far:
# (length, first return, decay, density from, to, direct-to-reverberant dB,
# rumble, rumble time); air: what distance leaves of the top.
GUNS = {
    "rifle": dict(tp=0.00035, tp2=0.0017, body=0.5, gas=(0.95, G_RIFLE, 0.0002, 0.012, 1.5), crack=(0.0, 0.0, 0.0),
                  mech=[(0.03, -34.0, (2500, 7500), 0.004)], rounds=1, gap=0.0, n=6,
                  env=(0.5, 0.03, 0.15, 500, 6000, 11.0, 0.0, 0.0), far=(1.1, 0.04, 0.32, 400, 5000, 6.0, 0.0, 0.0), air=7000),
    "sniper": dict(tp=0.0006, tp2=0.003, body=0.6, gas=(0.95, G_SNIPER, 0.0003, 0.016, 1.45), crack=(0.0, 0.0, 0.0),
                   mech=[], rounds=1, gap=0.0, n=4,
                   env=(0.9, 0.035, 0.26, 400, 5000, 10.5, 0.0, 0.0), far=(1.6, 0.045, 0.45, 350, 4500, 5.5, 0.12, 0.9), air=6000),
    "mg": dict(tp=0.00045, tp2=0.0022, body=0.55, gas=(0.85, G_MG, 0.0002, 0.011, 1.5), crack=(0.0, 0.0, 0.0),
               mech=[(0.034, -30.0, (1200, 4500), 0.006)], rounds=3, gap=0.088, n=6,
               env=(0.55, 0.03, 0.17, 500, 6000, 10.5, 0.0, 0.0), far=(1.2, 0.04, 0.36, 400, 5000, 6.0, 0.0, 0.0), air=6500),
    "bunker": dict(tp=0.0007, tp2=0.0036, body=0.75, gas=(0.85, G_HMG, 0.0003, 0.016, 1.5), crack=(0.0, 0.0, 0.0),
                   mech=[(0.05, -28.0, (600, 2600), 0.012)], rounds=2, gap=0.145, n=5,
                   env=(0.65, 0.03, 0.2, 450, 5500, 10.0, 0.0, 0.0), far=(1.3, 0.04, 0.4, 400, 5000, 5.5, 0.1, 0.6), air=5500),
    # The breech fracture is what tells the autocannon from the bunker gun, so
    # it lives in the core (core_mech) and carries to the far take; the slow
    # pressure pulse (body) is 2.5 dB down (round-4 review).
    "autocannon": dict(tp=0.0011, tp2=0.0052, body=0.6, gas=(0.8, G_AC, 0.0004, 0.024, 1.5), crack=(0.0, 0.0, 0.0),
                       core_mech=[(0.004, -13.5, (1500, 3500), 0.009)],
                       mech=[(0.07, -26.0, (500, 2000), 0.02), (0.085, -24.0, (1800, 4000), 0.008)], rounds=2, gap=0.18, n=5,
                       env=(0.8, 0.035, 0.24, 400, 5000, 9.5, 0.1, 0.6), far=(1.5, 0.045, 0.45, 350, 4500, 5.0, 0.2, 0.8), air=5000),
    "atgun": dict(tp=0.0018, tp2=0.008, body=0.7, gas=(1.05, G_AT, 0.0004, 0.028, 1.5), crack=(0.0, 0.0, 0.0),
                  mech=[], rounds=1, gap=0.0, n=4,
                  env=(1.1, 0.04, 0.3, 350, 4500, 10.0, 0.15, 0.8), far=(2.0, 0.05, 0.55, 300, 4000, 6.0, 0.35, 1.0), air=4500),
    # Round-5 review: the slow pressure pulse 3 dB down (body 0.72), drier
    # close and far (D/R 10 / 6), and no fixed late mechanism (a repetition cue).
    "cannon": dict(tp=0.003, tp2=0.015, body=0.72, gas=(0.8, G_TANK, 0.0008, 0.05, 1.5), crack=(0.0, 0.0, 0.0),
                   mech=[], rounds=1, gap=0.0, n=5,
                   env=(1.8, 0.045, 0.45, 300, 4000, 10.0, 0.35, 1.1), far=(2.8, 0.06, 0.75, 250, 3500, 6.0, 0.6, 1.4), air=3500),
}


def gun_round(rng, p, s=1.0):
    """One round, dry and mono: (core, extras). The far take uses the core
    only (no crack, no mechanism), so close and far are the same shot."""
    j = lambda a=0.06: rng.uniform(1.0 - a, 1.0 + a)
    tp = p["tp"] * s * j(0.1)
    tp2 = p["tp2"] * s * j(0.1)
    g, spec, rise, tau, power = p["gas"]
    n = secs(max(0.12, tp2 * 14, tau * 12))
    core = np.zeros(n)
    # Heavy, fast rounds: the bow wave's crack arrives first, high-passed and
    # well ahead of the blast (a crack a millisecond ahead would comb-filter
    # the whole shot, the "can").
    clvl, cdur, clead = p["crack"]
    lead = clead * j(0.25) if clvl > 0 else 0.0
    put(core, friedlander(tp), lead)
    put(core, friedlander(tp2, 0.7), lead + 0.0002, p["body"] * j(0.12))
    # Every round's gas is coloured a little differently.
    spec = [(f, gdb + rng.uniform(-2.5, 2.5)) for f, gdb in spec]
    gas = shaped_noise(rng, n, spec) * burst_env(n, rise, tau * j(0.15), power) * lfo_noise(rng, n, 350.0, 0.45) * fade_out(n)
    put(core, gas, lead, g * 0.5 * j(0.15))
    # A weapon-defining part of the mechanism rides in the core, so the far
    # take keeps it (the rest of the mechanism does not carry).
    for at, lvl, band, dk in p.get("core_mech", []):
        put(core, mech(rng, band[0], band[1], dk * j()), at * j(0.04), db(lvl) * j(0.1))
    # The microphone overloads a little on the blast.
    core = sat(core, 1.3)
    extras = np.zeros(n + secs(1.3))
    if clvl > 0:
        put(extras, hp(nwave(cdur * j(0.15)), 2500.0, 2), 0.0, clvl * j(0.15))
    for at, lvl, band, dk in p["mech"]:
        put(extras, mech(rng, band[0], band[1], dk * j()), at * j(0.04), db(lvl) * j(0.1))
    return core, extras


def gun_event(rng, p):
    """The rounds of one shot event (a burst for automatic weapons), dry."""
    rounds = p["rounds"]
    at = 0.0
    core = np.zeros(secs(rounds * max(p["gap"], 0.05) + 1.6))
    extras = np.zeros_like(core)
    for r in range(rounds):
        c, e = gun_round(rng, p, 1.0 + rng.uniform(-0.03, 0.03))
        lvl = db(rng.uniform(-0.8, 0.8))
        put(core, c, at, lvl)
        put(extras, e, at, lvl)
        at += p["gap"] + rng.uniform(-0.003, 0.003)
    return core, extras


def render_event(rng, key, core, extras, env, far_env, air, far_keep=0.0, floor_db=-66.0):
    """Close and far takes of one dry event. far_keep: how much of the
    extras (debris, fracture: what tells one blast from another) the far
    take keeps, dulled; guns keep none (mechanism and crack do not carry)."""
    m = max(len(core), len(extras))
    core = np.concatenate([core, np.zeros(m - len(core))])
    extras = np.concatenate([extras, np.zeros(m - len(extras))])
    ln, first, dk, d0, d1, dr, rum, rum_t = env
    near = trim(env_mix(core + extras, field_ir(rng, ln, first, d0, d1, dk, 1.0, rum, rum_t), dr), floor_db)
    ln, first, dk, d0, d1, dr, rum, rum_t = far_env
    src = core + (lp(extras, 3500.0, 1) * far_keep if far_keep > 0 else 0.0)
    # Far off, the deep tail is held back too: a phone cannot play it and it
    # only blurs the next event.
    far = trim(env_mix(shelf(far_eq(src, air), 90.0, -4.0, "low"), field_ir(rng, ln, first, d0, d1, dk, 0.8, rum * 0.7, rum_t, stereo=False, low=-6.0), dr), floor_db)
    return near, far


def extend(x, t):
    """x padded with silence to at least t seconds."""
    return np.concatenate([x, np.zeros(max(0, secs(t) - len(x)))])


def render_guns():
    for key, p in GUNS.items():
        if not want(key):
            continue
        for v in range(1, p["n"] + 1):
            rng = rng_for("%s_%d" % (key, v))
            core, extras = gun_event(rng, p)
            near, far = render_event(rng, key, core, extras, p["env"], p["far"], p["air"], floor_db=-60.0)
            write_cal("%s_n%d" % (key, v), key, near, False)
            write_cal("%s_f%d" % (key, v), key, far, True)


def rocket_event(rng, big):
    """Ignition and backblast, then the motor tearing away: a torn turbulent
    hiss whose top falls as it leaves (distance and Doppler)."""
    j = lambda a=0.08: rng.uniform(1.0 - a, 1.0 + a)
    dur = (0.9 if big else 0.5) * j()
    n = secs(dur + 0.2)
    t = tvec(n)
    core = np.zeros(n)
    put(core, friedlander((0.0022 if big else 0.0014) * j()), 0.0)
    put(core, friedlander((0.012 if big else 0.0075) * j(), 0.6), 0.0002, 0.7)
    blast = shaped_noise(rng, n, G_AT) * burst_env(n, 0.0015, (0.05 if big else 0.03) * j(), 2.0) * lfo_noise(rng, n, 220.0, 0.4) * fade_out(n)
    put(core, blast, 0.0, 0.6)
    core = sat(core, 1.3)
    nz = hp(shaped_noise(rng, n, MOTOR), 380.0, 2)
    cut = (1500.0 if big else 2000.0) + (6500.0 if big else 7000.0) / (1.0 + t / (0.18 if big else 0.1))
    motor = tv_lowpass(nz, cut, 0.8)
    env = np.minimum(1.0, t / 0.018) / (1.0 + t / (0.3 if big else 0.18)) * np.clip((dur - t) / 0.15, 0.0, 1.0)
    motor *= env * lfo_noise(rng, n, 70.0, 0.5) * lfo_noise(rng, n, 11.0, 0.3)
    put(core, norm(motor), 0.012, 0.45 if big else 0.4)
    if big:
        crackle = grains(rng, dur, lambda tt: 900.0 * np.clip((dur - tt) / dur, 0.0, 1.0), 700, 4000, (0.3, 1.5))
        put(core, norm(crackle) * np.minimum(1.0, tvec(len(crackle)) / 0.05), 0.02, 0.18)
    else:
        bark = bp(rng.standard_normal(secs(0.12)), 1000, 3000, 2) * burst_env(secs(0.12), 0.002, 0.03, 1.8)
        put(core, norm(bark), 0.002, 0.35)
    extras = np.zeros(n)
    # Close: the hiss of the exhaust, and the tube or rail as it lets go.
    hiss = hp(rng.standard_normal(n), 4000, 2) * burst_env(n, 0.003, 0.05, 1.5)
    put(extras, norm(hiss), 0.0, 0.08)
    put(extras, mech(rng, 500, 2400, 0.01), 0.0, db(-18.0))
    return core, extras


def render_rockets():
    table = (("rocket", True, 5, (1.2, 0.04, 0.32, 350, 4500, 10.0, 0.15, 0.8), (2.2, 0.05, 0.6, 300, 4000, 6.0, 0.3, 1.0), 5000),
             ("launcher", False, 4, (0.9, 0.035, 0.25, 400, 5000, 11.0, 0.0, 0.0), (1.8, 0.045, 0.5, 350, 4500, 7.0, 0.1, 0.7), 5500))
    for key, big, count, env, far_env, air in table:
        if not want(key):
            continue
        for v in range(1, count + 1):
            rng = rng_for("%s_%d" % (key, v))
            core, extras = rocket_event(rng, big)
            near, far = render_event(rng, key, core, extras, env, far_env, air)
            write_cal("%s_n%d" % (key, v), key, near, False)
            write_cal("%s_f%d" % (key, v), key, far, True)


# --- Explosions ----------------------------------------------------------------

def boom_core(rng, size):
    """A detonation, dry: the blast (sharp pulse, then the long push of the
    expanding gas), the fireball's roar (ragged, quickly falling), and close
    up, the brisance crack and what it throws: (core, extras)."""
    L = lambda a, b: a + (b - a) * size
    j = lambda a=0.08: rng.uniform(1.0 - a, 1.0 + a)
    n = secs(L(0.7, 1.8))
    core = np.zeros(n)
    put(core, friedlander(L(0.0016, 0.0055) * j()), 0.0)
    put(core, friedlander(L(0.009, 0.032) * j(), 0.6), 0.0003, L(0.8, 0.95))
    roar = shaped_noise(rng, n, ROAR) * burst_env(n, L(0.002, 0.006), L(0.035, 0.11) * j(), 1.7) * lfo_noise(rng, n, 80.0, 0.5) * fade_out(n)
    put(core, roar, 0.001, L(0.55, 0.7))
    core = sat(core, 1.5)
    extras = np.zeros(n + secs(2.0))
    crack = hp(rng.standard_normal(secs(0.012)), 1200, 2) * burst_env(secs(0.012), 0.0002, 0.0015, 2.0)
    put(extras, norm(crack), 0.0, 0.35)
    return core, extras


def debris(rng, dur, rate, lo, hi, grain_ms, peak_t, gaps=0.0):
    """Things thrown out landing: a rain of small hits, thickest at peak_t,
    with gaps when gaps > 0 (it comes in bursts)."""
    def r(tt):
        v = rate * (tt / peak_t) * np.exp(1.0 - tt / peak_t)
        if gaps > 0:
            # Bursts: a slow random gate, off for the share gaps of the time.
            m = lfo_noise(rng, len(tt), 6.0, 1.0)
            v = v * (m > np.quantile(m, gaps))
        return v
    g = norm(grains(rng, dur, r, lo, hi, grain_ms))
    # It thins out to nothing; it never stops dead.
    return g * fade_out(len(g), 0.35)


def band_power(x, lo, hi):
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    return float(np.sum(np.abs(X[(f >= lo) & (f <= hi)]) ** 2)) + 1e-20


def material_layer(rng, kind, size):
    """What an explosive round struck, as heard in the burst: "m" steel (torn
    plate, fragments pinging off a hull), "w" masonry (cracks, then chips and
    grit in clusters). Mostly 1.2-4.5 kHz, so it survives the far take."""
    L = lambda a, b: a + (b - a) * size
    out = np.zeros(secs(L(0.55, 0.95)))
    if kind == "m":
        tear = modal(rng, secs(0.3), np.sort(np.exp(rng.uniform(np.log(900), np.log(4200), 7))), rng.uniform(0.05, 0.1))
        put(out, tear, 0.003, 1.0)
        put(out, norm(bp(rng.standard_normal(secs(0.12)), 1200, 4000, 2) * burst_env(secs(0.12), 0.001, 0.018)), 0.002, 0.9)
        for _ in range(int(rng.integers(3, 6))):
            ping = modal(rng, secs(0.08), np.sort(rng.uniform(1800, 4500, 3)), rng.uniform(0.02, 0.04))
            put(out, ping, rng.uniform(0.02, L(0.15, 0.3)), rng.uniform(0.2, 0.45))
    else:
        for _ in range(int(rng.integers(3, 6))):
            c = hp(rng.standard_normal(secs(0.012)), 1200, 2) * burst_env(secs(0.012), 0.0002, rng.uniform(0.001, 0.0025), 2.0)
            put(out, norm(c), rng.uniform(0.0, 0.05), rng.uniform(0.4, 0.9))
        put(out, debris(rng, L(0.4, 0.8), 800.0, 1200, 4500, (0.6, 2.5), L(0.05, 0.1), 0.3), 0.01, 0.8)
        put(out, debris(rng, L(0.4, 0.8), 40.0, 400, 1500, (3.0, 8.0), L(0.1, 0.2)), 0.03, 0.35)
    return out


## Material versions of the shell and rocket bursts (round-6 review): the same
## detonation as the earth version (same seed), less earth thrown up, and the
## struck material in its place, in both the close and the far take, so the
## material is heard as far as the burst is. key_m: armour, key_w: a building.
MATERIALS = (("m", -8.5), ("w", -8.5))   ## material, its loudness (L400) under the detonation's


def render_booms():
    table = (("boom_small", 0.15, 6), ("boom", 0.45, 5), ("boom_big", 1.0, 4), ("boom_veh", 0.55, 4))
    for key, size, count in (("boom_small", 0.15, 6), ("boom", 0.45, 5)):
        for mat, under_db in MATERIALS:
            mkey = "%s_%s" % (key, mat)
            if not want(mkey):
                continue
            L = lambda a, b: a + (b - a) * size
            for v in range(1, count + 1):
                rng = rng_for("%s_%d" % (key, v))
                s = size * rng.uniform(0.9, 1.1)
                core, extras = boom_core(rng, s)
                # A third of the earth (the round struck something else).
                put(extras, debris(rng, L(0.35, 0.8), L(500.0, 700.0), 800, 5500, (0.5, 2.5), L(0.06, 0.15)), 0.02, L(0.13, 0.15) * 0.35)
                put(extras, debris(rng, L(0.4, 0.9), L(18.0, 30.0), 200, 900, (4.0, 10.0), L(0.12, 0.25)), 0.03, 0.1 * 0.35)
                layer = material_layer(rng_for("%s_%d" % (mkey, v)), mat, size)
                # Set under_db below the detonation by loudness (review: 8-12 dB);
                # in the 1.2-4 kHz band that leaves it about 7-10 dB under.
                g = db(under_db - (l400(layer) - l400(core)))
                extras = extend(extras, len(layer) / SR)
                put(extras, layer, 0.001, g)
                env = (L(1.0, 2.6), L(0.035, 0.05), L(0.28, 0.6), 400, L(5000, 3500), L(12.0, 9.0), L(0.15, 0.55), L(0.6, 1.4))
                far_env = (L(2.2, 4.2), L(0.045, 0.06), L(0.55, 0.95), 350, 3500, L(6.0, 4.0), L(0.4, 0.9), L(1.1, 2.0))
                near, far = render_event(rng, mkey, core, extras, env, far_env, L(4200, 3000), 0.55)
                if v == 1:
                    print("%s: material layer L400 %.1f dB, 1.2-4 kHz %.1f dB vs detonation core" % (mkey, l400(layer * g) - l400(core),
                          10.0 * np.log10(band_power(layer * g, 1200, 4000) / band_power(core, 1200, 4000))))
                write_cal("%s_n%d" % (mkey, v), mkey, near, False)
                write_cal("%s_f%d" % (mkey, v), mkey, far, True)
    for key, size, count in table:
        if not want(key):
            continue
        L = lambda a, b: a + (b - a) * size
        for v in range(1, count + 1):
            rng = rng_for("%s_%d" % (key, v))
            s = size * rng.uniform(0.9, 1.1) if size < 1.0 else 1.0
            core, extras = boom_core(rng, s)
            if key == "boom_veh":
                core = extend(core, 2.6)
                extras = extend(extras, 2.8)
                # Torn plate: short inharmonic rings under a tearing noise,
                # mostly gone in a tenth of a second; fragments falling for a
                # second; the fire catching underneath, well down.
                tear = modal(rng, secs(0.4), np.sort(np.exp(rng.uniform(np.log(500), np.log(3500), 8))), rng.uniform(0.06, 0.14))
                put(extras, tear, 0.004, 0.08)
                put(extras, norm(bp(rng.standard_normal(secs(0.15)), 1000, 4000, 2) * burst_env(secs(0.15), 0.001, 0.02)), 0.003, 0.15)
                put(extras, debris(rng, 1.2, 60.0, 1200, 6500, (0.4, 2.0), 0.25), 0.05, 0.06)
                nf = secs(2.4)
                tf = tvec(nf)
                fire = shaped_noise(rng, nf, ROAR) * (1.0 - np.exp(-tf / 0.15)) * np.exp(-tf / 1.0) * lfo_noise(rng, nf, 9.0, 0.6) * fade_out(nf, 0.4)
                put(core, hp(fire, 150, 2), 0.06, 0.12)
                put(extras, debris(rng, 2.4, 40.0, 1500, 7000, (0.3, 1.2), 0.6), 0.2, 0.03)
            elif key == "boom_big":
                # Masonry breaking up, then the rubble coming down in bursts.
                put(extras, debris(rng, 0.5, 900.0, 300, 3000, (1.0, 4.0), 0.06), 0.005, 0.18)
                put(extras, debris(rng, 2.2, 300.0, 500, 3500, (1.5, 6.0), 0.5, 0.45), 0.15, 0.12)
                put(extras, debris(rng, 2.0, 25.0, 150, 700, (6.0, 16.0), 0.5), 0.2, 0.12)
            else:
                # Earth thrown up and pattering down; a few clods.
                put(extras, debris(rng, L(0.35, 0.8), L(500.0, 700.0), 800, 5500, (0.5, 2.5), L(0.06, 0.15)), 0.02, L(0.13, 0.15))
                put(extras, debris(rng, L(0.4, 0.9), L(18.0, 30.0), 200, 900, (4.0, 10.0), L(0.12, 0.25)), 0.03, 0.1)
            env = (L(1.0, 2.6), L(0.035, 0.05), L(0.28, 0.6), 400, L(5000, 3500), L(12.0, 9.0), L(0.15, 0.55), L(0.6, 1.4))
            far_env = (L(2.2, 4.2), L(0.045, 0.06), L(0.55, 0.95), 350, 3500, L(6.0, 4.0), L(0.4, 0.9), L(1.1, 2.0))
            near, far = render_event(rng, key, core, extras, env, far_env, L(4200, 3000), 0.55)
            write_cal("%s_n%d" % (key, v), key, near, False)
            write_cal("%s_f%d" % (key, v), key, far, True)
    if want("collapse"):
        for v in range(1, 5):
            rng = rng_for("collapse_%d" % v)
            # A slab landing: one hard crunch with cracks in it, then the
            # rubble that was on it coming down in bursts, chunks tumbling.
            dur = rng.uniform(1.4, 2.2)
            n = secs(dur)
            core = np.zeros(n)
            put(core, friedlander(rng.uniform(0.005, 0.008), 0.6), 0.0, 0.6)
            crunch = shaped_noise(rng, n, [(80, -12), (200, -3), (500, 0), (1200, -1), (3000, -7), (8000, -20)]) * burst_env(n, 0.003, rng.uniform(0.03, 0.05), 2.0) * lfo_noise(rng, n, 60.0, 0.6)
            put(core, crunch, 0.0, 0.7)
            core = sat(core, 1.4)
            extras = np.zeros(n)
            for _ in range(int(rng.integers(3, 7))):
                c = hp(rng.standard_normal(secs(0.01)), 1000, 2) * burst_env(secs(0.01), 0.0002, rng.uniform(0.0008, 0.002), 2.0)
                put(extras, norm(c), rng.uniform(0.0, 0.08), rng.uniform(0.15, 0.35))
            put(extras, debris(rng, dur, 380.0, 500, 3000, (1.5, 6.0), 0.18, 0.5), 0.02, 0.35)
            put(extras, debris(rng, dur, 20.0, 150, 800, (8.0, 20.0), 0.3), 0.05, 0.35)
            put(extras, debris(rng, dur, 900.0, 2500, 8000, (0.3, 1.0), 0.25), 0.02, 0.05)
            env = (0.9, 0.035, 0.25, 400, 4500, 13.0, 0.1, 0.6)
            far_env = (1.8, 0.045, 0.5, 350, 4000, 7.0, 0.25, 0.9)
            near, far = render_event(rng, "collapse", core, extras, env, far_env, 3500, 0.6)
            write_cal("collapse_n%d" % v, "collapse", near, False)
            write_cal("collapse_f%d" % v, "collapse", far, True)


# --- Impacts and small things ---------------------------------------------------

def impact_out(rng, core, extras, dr=16.0):
    return trim(env_mix(core + extras, field_ir(rng, 0.3, 0.025, 600, 6000, 0.08), dr), -60.0, 0.02)


def render_small():
    if want("hit_dirt"):
        for v in range(1, 6):
            rng = rng_for("hit_dirt_%d" % v)
            n = secs(0.25)
            core = np.zeros(n)
            put(core, friedlander(rng.uniform(0.0004, 0.0008)), 0.0, 0.5)
            put(core, shaped_noise(rng, n, DIRT) * burst_env(n, 0.0002, rng.uniform(0.002, 0.004), 2.5), 0.0, 0.7)
            extras = np.zeros(n)
            put(extras, debris(rng, 0.2, 1800.0, 1500, 7500, (0.3, 1.2), rng.uniform(0.012, 0.025)), 0.002, 0.35)
            put(extras, debris(rng, 0.2, 60.0, 300, 1500, (2.0, 5.0), 0.03), 0.004, 0.2)
            write_cal("hit_dirt_n%d" % v, "hit_dirt", impact_out(rng, sat(core, 1.3), extras), False)
    if want("hit_wall"):
        for v in range(1, 6):
            rng = rng_for("hit_wall_%d" % v)
            n = secs(0.3)
            core = np.zeros(n)
            put(core, norm(bp(rng.standard_normal(n), 1200, 6000, 2) * burst_env(n, 0.0001, rng.uniform(0.0008, 0.0015), 2.5)), 0.0, 0.8)
            put(core, norm(bp(rng.standard_normal(n), 600, 3200, 1) * burst_env(n, 0.0003, rng.uniform(0.005, 0.008), 2.2)), 0.0, 0.7)
            extras = np.zeros(n)
            put(extras, debris(rng, 0.25, 700.0, 1200, 4500, (0.6, 2.0), rng.uniform(0.02, 0.04)), 0.003, 0.35)
            put(extras, debris(rng, 0.3, 200.0, 2000, 6000, (0.3, 1.0), 0.08), 0.03, 0.06)
            write_cal("hit_wall_n%d" % v, "hit_wall", impact_out(rng, sat(core, 1.3), extras), False)
    if want("hit_metal"):
        for v in range(1, 7):
            rng = rng_for("hit_metal_%d" % v)
            n = secs(0.35)
            t = tvec(n)
            core = np.zeros(n)
            put(core, norm(hp(rng.standard_normal(n), 2000, 2) * burst_env(n, 0.0001, 0.0008, 2.5)), 0.0, 0.8)
            put(core, norm(bp(rng.standard_normal(n), 700, 2200, 2) * burst_env(n, 0.0003, 0.004, 2.2)), 0.0, 0.38)
            # A heavy plate: short, damped rings, not a bell.
            fr = np.sort(np.exp(rng.uniform(np.log(900), np.log(5000), 5)))
            put(core, modal(rng, n, fr, rng.uniform(0.03, 0.07)), 0.0, 0.3)
            extras = np.zeros(n)
            if v == 6:
                # The odd round skips off and whines away, quietly.
                f0 = rng.uniform(2600.0, 3600.0)
                f = f0 * np.exp(-t * rng.uniform(1.5, 2.5)) * wobble_f(rng, n)
                whine = np.sin(2 * np.pi * np.cumsum(f) / SR) * np.minimum(1.0, t / 0.008) * np.exp(-t / 0.1)
                put(extras, whine, 0.006, 0.12)
            write_cal("hit_metal_n%d" % v, "hit_metal", impact_out(rng, sat(core, 1.2), extras, 17.0), False)
    if want("hit_shell"):
        for v in range(1, 6):
            rng = rng_for("hit_shell_%d" % v)
            # A cannon round's small charge going off on impact: a sharp pop,
            # a short flash of roar, earth and splinters.
            n = secs(0.5)
            core = np.zeros(n)
            put(core, friedlander(rng.uniform(0.001, 0.0014)), 0.0)
            # The slower second pulse 4 dB down (round-5 review: the pop was
            # mostly sub-bass pressure), the roar's colour varied per take.
            put(core, friedlander(rng.uniform(0.005, 0.007), 0.6), 0.0002, 0.38)
            roar = [(f, g + rng.uniform(-2.0, 2.0)) for f, g in ROAR]
            put(core, shaped_noise(rng, n, roar) * burst_env(n, 0.0008, rng.uniform(0.008, 0.014), 2.3) * lfo_noise(rng, n, 150.0, 0.4), 0.0, 0.5)
            core = sat(core, 1.4)
            extras = np.zeros(n)
            # Splinters and fracture 2.7 dB up, their timing varied.
            put(extras, debris(rng, 0.22, 900.0, 1000, 6500, (0.4, 1.8), 0.03), rng.uniform(0.002, 0.007), 0.34)
            near = trim(env_mix(core + extras, field_ir(rng, 0.35, 0.03, 500, 5000, 0.1), 14.0), -56.0, 0.03)
            write_cal("hit_shell_n%d" % v, "hit_shell", near, False)
    render_small_old()


def wobble_f(rng, n):
    return 1.0 + 0.012 * (lfo_noise(rng, n, 30.0, 1.0) - 1.0)


def render_small_old():
    if want("fall"):
        for v in range(1, 6):
            rng = rng_for("fall_n%d" % v)
            n = secs(0.3)
            thud = norm(lp(rng.standard_normal(n), rng.uniform(260, 380), 2) * decay(n, rng.uniform(0.05, 0.08), 0.004))
            mid = norm(bp(rng.standard_normal(n), 250, 1100, 2) * decay(n, 0.04, 0.003))
            kit = click(rng, 1400, 5000, 0.006)
            rustle = norm(grains(rng, 0.3, lambda tt: 400.0 * np.exp(-tt / 0.05), 1800, 6000, (0.4, 1.5)))
            x = mix([(thud, 0.0, 1.0), (mid, 0.0, 0.55), (kit, rng.uniform(0.01, 0.04), 0.12), (rustle, 0.0, 0.12)])
            write("fall_n%d" % v, master(sat(x, 1.5), -12.0, 2.0, 40.0, 1.3, 0.08))
    if want("clang"):
        for v in range(1, 5):
            rng = rng_for("clang_%d" % v)
            n = secs(0.6)
            core = np.zeros(n)
            put(core, friedlander(rng.uniform(0.003, 0.005), 0.6), 0.0, 0.5)
            put(core, shaped_noise(rng, n, [(120, -10), (300, -3), (800, 0), (2000, -2), (5000, -10), (10000, -22)]) * burst_env(n, 0.0005, rng.uniform(0.01, 0.018), 2.0), 0.0, 0.6)
            fr = np.sort(np.exp(rng.uniform(np.log(350), np.log(2600), 7)))
            put(core, modal(rng, n, fr, rng.uniform(0.12, 0.22)), 0.0, 0.16)
            core = sat(core, 1.4)
            extras = np.zeros(n)
            put(extras, debris(rng, 0.4, 120.0, 900, 5000, (0.6, 2.5), 0.06), 0.01, 0.12)
            put(extras, norm(bp(rng.standard_normal(secs(0.1)), 400, 2500, 2) * burst_env(secs(0.1), 0.0005, 0.006)), rng.uniform(0.09, 0.16), 0.25)
            write_cal("clang_n%d" % v, "clang", trim(env_mix(core + extras, field_ir(rng, 0.6, 0.03, 400, 5000, 0.15), 12.0), -58.0, 0.03), False)
    if want("place"):
        for v in range(1, 4):
            rng = rng_for("place_n%d" % v)
            n = secs(0.5)
            t = tvec(n)
            thunk = sweep(n, 105, 52, 0.14, 5.0)
            knock = norm(bp(rng.standard_normal(n), 120, 1400, 1) * decay(n, 0.04, 0.0006))
            hiss = norm(bp(rng.standard_normal(n), 1800, 6500, 2) * np.minimum(1.0, t / 0.03) * np.exp(-t / 0.06))
            latch = click(rng, 900, 4000, 0.012)
            dust = norm(grains(rng, 0.5, lambda tt: 500.0 * np.exp(-tt / 0.1), 700, 4000, (0.8, 3.0)))
            x = mix([(thunk, 0.0, 0.18), (knock, 0.0, 1.0), (hiss, 0.05, 0.12), (latch, rng.uniform(0.13, 0.16), 0.25), (dust, 0.01, 0.15)])
            write("place_n%d" % v, master(space(sat(x, 2.0), outdoor_ir(rng, t60=0.5, wet=0.15, slaps=())), -14.0, 3.0, 60.0, 1.6, 0.12))


# --- Interface -------------------------------------------------------------------

def tone(freq, dur, attack=0.004, t60=None, shape="sine", fm=0.0):
    n = secs(dur)
    t = tvec(n)
    ph = 2 * np.pi * freq * t
    if shape == "sine":
        x = np.sin(ph + fm * np.sin(ph * 2.0))
    elif shape == "soft":
        # Odd harmonics rolled off: a muted square, like a panel indicator.
        x = np.sin(ph) + 0.28 * np.sin(3 * ph) + 0.1 * np.sin(5 * ph)
    else:
        x = sg.sawtooth(ph)
    env = np.minimum(1.0, t / attack)
    env *= 10.0 ** (-3.0 * t / t60) if t60 else np.minimum(1.0, (dur - t) / min(0.012, dur * 0.4))
    return x * env


def squelch(rng, dur, lo=900, hi=3200):
    """The tail of a radio transmission closing."""
    n = secs(dur)
    return norm(bp(rng.standard_normal(n), lo, hi, 2) * decay(n, dur * 0.7, 0.002))


def comms(x, lo=380, hi=3600):
    """Through a headset: band-limited and slightly driven."""
    return sat(norm(bp(x, lo, hi, 2)), 1.4)


def ui_room(rng, x, wet=0.05, t60=0.35):
    ir = outdoor_ir(rng, t60=t60, wet=wet, er=10, er_start=0.012, slaps=(), ground=False, hf=0.5)
    y = space(x, ir)
    return y


def ui_write(name, x, peak_db=-3.0):
    x = hp(x, 60.0, 2)
    mono = np.max(np.abs(x), axis=1) if x.ndim == 2 else np.abs(x)
    loud = np.nonzero(mono > db(-60.0) * np.max(mono))[0]
    x = x[:loud[-1] + secs(0.01)]
    f = min(len(x) // 3, secs(0.03))
    ramp = np.linspace(1.0, 0.0, f)
    x[-f:] *= ramp[:, None] if x.ndim == 2 else ramp
    write(name, norm(x, peak_db), ogg=False)


def render_ui():
    if not want("ui"):
        return
    rng = rng_for("ui")
    # click: a fingertip on glass. A tick and the ghost of a tone.
    x = mix([(click(rng, 2200, 6000, 0.003), 0.0, 0.6), (tone(1250, 0.05, 0.001, 0.03), 0.0, 0.5), (tone(310, 0.04, 0.001, 0.02), 0.0, 0.35)])
    ui_write("click", ui_room(rng, lp(x, 7000), 0.02, 0.15))
    # select: radio keyed, one soft pip.
    x = mix([(click(rng, 1800, 5000, 0.003), 0.0, 0.35), (comms(tone(1175, 0.075, 0.004, 0.07, "soft")), 0.004, 0.8), (squelch(rng, 0.03), 0.06, 0.07)])
    ui_write("select", ui_room(rng, x, 0.04, 0.25))
    # order: "roger": two rising pips and the channel closing.
    x = mix([(comms(tone(880, 0.05, 0.003, None, "soft")), 0.0, 0.7), (comms(tone(1320, 0.07, 0.003, 0.09, "soft")), 0.058, 0.8), (squelch(rng, 0.07), 0.12, 0.16),
             (click(rng, 1500, 4500, 0.003), 0.19, 0.2)])
    ui_write("order", ui_room(rng, x, 0.04, 0.25))
    # error: two short dull buzzes, low, no sting.
    b = lp(tone(155, 0.07, 0.004, None, "saw") + 0.5 * tone(233, 0.07, 0.004, None, "saw"), 1100, 2)
    x = mix([(b, 0.0, 0.8), (b, 0.11, 0.8), (click(rng, 600, 2000, 0.004), 0.0, 0.2)])
    ui_write("error", ui_room(rng, sat(norm(x), 1.5), 0.03, 0.2))
    # done: construction complete. Three rising notes, the last one left to ring.
    notes = [(587.33, 0.0, 0.16), (880.0, 0.1, 0.18), (1174.66, 0.2, 0.7)]
    x = mix([(tone(f, 0.9, 0.006, d, "sine", 0.25) + 0.3 * tone(f * 2.0, 0.9, 0.004, d * 0.5), at, 0.6) for f, at, d in notes] + [(click(rng, 2000, 6000, 0.003), 0.0, 0.15)])
    ui_write("done", ui_room(rng, lp(x, 6000), 0.2, 0.9))
    # ready: a unit reports in. Two-tone radio chirp and squelch.
    x = mix([(squelch(rng, 0.025), 0.0, 0.12), (comms(tone(740, 0.06, 0.003, None, "soft")), 0.02, 0.75), (comms(tone(988, 0.09, 0.003, 0.12, "soft")), 0.085, 0.8),
             (squelch(rng, 0.09), 0.17, 0.2), (click(rng, 1500, 4500, 0.003), 0.26, 0.2)])
    ui_write("ready", ui_room(rng, x, 0.05, 0.3))
    # coin: payout. A small bright double tick, like a counter advancing.
    x = mix([(click(rng, 3000, 8000, 0.002), 0.0, 0.3), (tone(2093, 0.12, 0.002, 0.08) + 0.4 * tone(3136, 0.12, 0.002, 0.05), 0.0, 0.5),
             (click(rng, 3000, 8000, 0.002), 0.07, 0.25), (tone(2637, 0.3, 0.002, 0.2) + 0.35 * tone(3951, 0.3, 0.002, 0.1), 0.07, 0.5)])
    ui_write("coin", ui_room(rng, x, 0.1, 0.5), -6.0)
    # alert: under attack. Three urgent pulses that fall in pitch, band-limited.
    parts = []
    for k in range(3):
        n = secs(0.11)
        t = tvec(n)
        f = 830.0 * (1.0 - 0.12 * t / 0.11)
        ph = 2 * np.pi * np.cumsum(f) / SR
        p = (sg.sawtooth(ph) + sg.sawtooth(ph * 1.5 + 0.3) * 0.6) * np.minimum(1.0, t / 0.004) * np.minimum(1.0, (0.11 - t) / 0.02)
        parts.append((comms(p, 450, 3000), k * 0.17, 0.8))
    parts.append((squelch(rng, 0.08), 0.46, 0.12))
    ui_write("alert", ui_room(rng, mix(parts), 0.06, 0.4))
    # intel: a burst of data, then a confirming tone.
    parts = []
    scale = [1174.66, 1318.5, 1568.0, 1760.0, 2093.0, 2349.3]
    for k in range(7):
        parts.append((comms(tone(float(rng.choice(scale)), 0.03, 0.002, None, "soft"), 600, 4500), k * 0.034, 0.5))
    parts.append((comms(tone(1760.0, 0.16, 0.004, 0.16, "soft"), 600, 4500), 0.26, 0.7))
    parts.append((squelch(rng, 0.05, 1500, 4500), 0.24, 0.08))
    ui_write("intel", ui_room(rng, mix(parts), 0.08, 0.4))

    def brass(freq, dur, attack=0.05, bright=1800.0):
        n = secs(dur)
        t = tvec(n)
        x = np.zeros(n)
        for det in (-0.006, 0.0, 0.005):
            x += sg.sawtooth(2 * np.pi * freq * (1 + det) * t * (1.0 + 0.0015 * np.sin(2 * np.pi * 5.2 * t)))
        env = np.minimum(1.0, t / attack) * np.minimum(1.0, (dur - t) / 0.12)
        # The filter opens with the note, as lips do.
        y = np.zeros(n)
        blocks = 12
        e = np.linspace(0, n, blocks + 1).astype(int)
        for k in range(blocks):
            cut = 500.0 + bright * min(1.0, (k + 1) / 4.0) * (1.0 - 0.3 * k / blocks)
            a = max(0, e[k] - 200)
            seg = lp(x[a:e[k + 1]], cut, 2)
            y[e[k]:e[k + 1]] = seg[e[k] - a:]
        return y * env

    def drum(rng, f0=78.0, t60=0.5):
        n = secs(t60 * 1.4)
        return sweep(n, f0, f0 * 0.55, t60, 6.0) + 0.3 * norm(lp(rng.standard_normal(n), 400, 2) * decay(n, 0.08, 0.002))

    # win: two pick-up notes into a major chord that opens and holds.
    parts = [(drum(rng), 0.0, 0.9), (brass(293.66, 0.2), 0.0, 0.5), (brass(293.66, 0.16), 0.22, 0.5), (drum(rng, 70.0, 0.9), 0.42, 1.0)]
    for f, g in ((146.83, 0.5), (293.66, 0.5), (369.99, 0.4), (440.0, 0.45), (587.33, 0.4)):
        parts.append((brass(f, 1.7, 0.07, 2400.0), 0.42, g))
    x = mix(parts)
    ui_write("win", space(sat(norm(x), 1.3), outdoor_ir(rng, t60=1.8, wet=0.5, er=12, er_start=0.02, slaps=(), ground=False, hf=0.45)), -2.0)
    # lose: a minor chord that sags, over a far-off thud.
    parts = [(drum(rng, 60.0, 1.4), 0.0, 1.0)]
    for f, g in ((73.42, 0.6), (146.83, 0.5), (174.61, 0.45), (220.0, 0.4)):
        n = secs(2.4)
        t = tvec(n)
        bend = 1.0 - 0.035 * (t / 2.4) ** 2
        x = np.zeros(n)
        for det in (-0.006, 0.0, 0.005):
            x += sg.sawtooth(2 * np.pi * np.cumsum(f * (1 + det) * bend) / SR)
        x = lp(x, 900.0, 2) * np.minimum(1.0, t / 0.15) * np.exp(-t / 1.1)
        parts.append((x, 0.05, g))
    x = mix(parts)
    ui_write("lose", space(sat(norm(x), 1.3), outdoor_ir(rng, t60=2.2, wet=0.6, er=12, er_start=0.02, slaps=(), ground=False, hf=0.35)), -2.0)


# --- Music and ambience (seamless loops) -------------------------------------------

def wrap(x, n):
    """Folds anything past n back onto the start, so the loop has no seam."""
    out = np.zeros((n,) + x.shape[1:])
    for i in range(0, len(x), n):
        seg = x[i:i + n]
        out[:len(seg)] += seg
    return out


def place_loop(dst, src, at, gain=1.0, pan=0.5):
    n = len(dst)
    i = int(at * SR) % n
    if src.ndim == 1:
        src = np.stack([src * np.cos(pan * np.pi / 2), src * np.sin(pan * np.pi / 2)], axis=1) * 1.3
    idx = (i + np.arange(len(src))) % n
    np.add.at(dst, idx, src * gain)


def render_music():
    if want("music"):
        rng = rng_for("music")
        beat = 1.0  # 60 bpm
        bars = 16
        total = bars * 4 * beat
        n = secs(total)
        t = tvec(n)
        out = np.zeros((n, 2))
        # Every modulation completes a whole number of turns over the loop.
        cyc = lambda k, ph=0.0: np.sin(2 * np.pi * k * t / total + ph)
        # Four chords, sixteen seconds each: Dm(add9), Bb/D, Gm/D, Asus/D.
        chords = [[73.42, 110.0, 146.83, 174.61, 220.0, 329.63], [73.42, 116.54, 146.83, 174.61, 233.08, 293.66],
                  [73.42, 98.0, 146.83, 196.0, 233.08, 293.66], [73.42, 110.0, 146.83, 220.0, 293.66, 329.63]]
        seg = n // 4
        for ci, ch in enumerate(chords):
            # Each chord swells in and out over its own quarter and a bit of the next.
            centre = (ci + 0.5) * seg
            dist = np.abs(((np.arange(n) - centre + n / 2) % n) - n / 2)
            env = np.clip(1.0 - dist / (seg * 0.62), 0.0, 1.0)
            env = env * env * (3.0 - 2.0 * env)
            for f in ch:
                fq = round(f * total) / total
                for c in range(2):
                    v = np.zeros(n)
                    for det in (-0.004, -0.0015, 0.002, 0.0045):
                        fd = round(fq * (1 + det) * total) / total
                        v += sg.sawtooth(2 * np.pi * fd * t + rng.uniform(0, 6.28))
                    out[:, c] += v * env * (0.5 if f > 250 else 0.8) / len(ch)
        # Dark strings: closed filter that breathes.
        a = lp(out, 700.0, 2)
        b = lp(out, 2200.0, 2) - a
        out = hp(a + b * (0.5 + 0.35 * cyc(3)[:, None]), 110.0, 1)
        out = norm(out) * 0.5
        # The floor: a low D that swells slowly.
        fq = round(36.71 * total) / total
        drone = (np.sin(2 * np.pi * fq * t) + 0.5 * np.sin(2 * np.pi * 2 * fq * t + 0.4) + 0.2 * np.sin(2 * np.pi * 3 * fq * t)) * (0.7 + 0.3 * cyc(2, 1.0))
        out += drone[:, None] * 0.035
        wet = np.zeros((n, 2))
        # A slow two-beat pulse, felt more than heard; drops out for the third chord.
        hit = sweep(secs(0.6), 92.0, 50.0, 0.4, 6.0) + 0.5 * norm(lp(rng.standard_normal(secs(0.6)), 300, 2) * decay(secs(0.6), 0.07, 0.002))
        for bar in range(bars):
            if 8 <= bar < 11:
                continue
            place_loop(wet, hit, bar * 4.0, 0.2)
            place_loop(wet, hit, bar * 4.0 + 0.5, 0.12)
            if bar % 4 == 3:
                place_loop(wet, hit, bar * 4.0 + 3.0, 0.14)
                place_loop(wet, hit, bar * 4.0 + 3.5, 0.1)
        # A clock: muted ticks on the half-beats, coming and going.
        for k in range(int(total * 2)):
            g = 0.5 + 0.5 * np.sin(2 * np.pi * 2 * (k / 2.0) / total - 1.2)
            if g < 0.35:
                continue
            tick = click(rng, 2500, 6000, 0.004) * (0.05 if k % 2 else 0.09) * g
            place_loop(wet, tick, k * 0.5, 1.0, 0.3 + 0.4 * (k % 2))
        # A single high line, three long notes, far back.
        for f, at, d in ((587.33, 20.0, 7.0), (659.26, 36.0, 6.0), (440.0, 52.0, 8.0)):
            m = secs(d)
            tt = tvec(m)
            v = np.sin(2 * np.pi * f * tt)
            v = (v + 0.3 * np.sin(2 * np.pi * 2 * f * tt)) * np.sin(np.pi * tt / d) ** 2 * (1.0 + 0.15 * np.sin(2 * np.pi * 4.6 * tt))
            place_loop(wet, v, at, 0.05, 0.6)
        ir = outdoor_ir(rng, t60=3.2, wet=1.2, er=10, er_start=0.03, slaps=(), ground=False, hf=0.4)
        rev = wrap(np.stack([sg.fftconvolve(wet[:, c], ir[:, c]) for c in range(2)], axis=1), n)
        pad_rev = wrap(np.stack([sg.fftconvolve(out[:, c], ir[:, c]) for c in range(2)], axis=1), n)
        # The high-pass has a start-up transient; run it twice round and keep the second lap.
        x = np.concatenate([0.6 * out + 0.4 * pad_rev + rev] * 2)
        for kind, f, g in MUSIC_EQ:
            x = shelf(x, f, g, kind)
        x = hp(x, 34.0, 2)[n:]
        write("music", norm(sat(norm(x), 1.2), -3.0), ogg=5)
    if want("ambience"):
        rng = rng_for("ambience")
        total = 48.0
        n = secs(total)
        t = tvec(n)
        cyc = lambda k, ph=0.0: np.sin(2 * np.pi * k * t / total + ph)
        # Wind: periodic noise (made in the frequency domain, so it loops by
        # construction) with gusts that also complete whole cycles.
        out = np.zeros((n, 2))
        for c in range(2):
            low = shaped_noise(rng, n, [(40, -30), (120, -6), (350, 0), (900, -8), (2500, -22), (8000, -44)])
            high = shaped_noise(rng, n, [(500, -40), (1500, -8), (2600, 0), (4500, -10), (9000, -30)])
            gust = 0.55 + 0.25 * cyc(3, 0.5 + c) + 0.14 * cyc(7, 2.0) + 0.06 * cyc(17, 1.0 + c)
            whistle = np.clip(0.5 * cyc(5, 3.0) + 0.35 * cyc(11, 0.3 + c), 0.0, 1.0) ** 2
            out[:, c] = low * gust + high * 0.1 * whistle * gust
        out = norm(out) * 0.5
        # Far-off war: thumps and bursts beyond the horizon.
        events = [(3.0, "boom", 0.3), (9.5, "mg", 0.2), (14.0, "boom", 0.7), (15.2, "boom", 0.55), (22.0, "rifle", 0.35), (23.1, "rifle", 0.8),
                  (29.0, "boom", 0.25), (33.5, "mg", 0.65), (38.0, "boom", 0.6), (43.0, "rifle", 0.2)]
        for at, kind, pan in events:
            if kind == "boom":
                dry = far_air(boom_core(rng, rng.uniform(0.2, 0.7))[0], 500.0)
                g = 0.3
            elif kind == "mg":
                dry = far_air(mix([(gun_event(rng, GUNS["mg"])[0], k * 0.3, 1.0) for k in range(int(rng.integers(2, 4)))]), 900.0)
                g = 0.14
            else:
                dry = far_air(mix([(gun_event(rng, GUNS["rifle"])[0], k * 0.14 + rng.uniform(0.0, 0.03), 1.0) for k in range(int(rng.integers(1, 4)))]), 1100.0)
                g = 0.12
            ir = outdoor_ir(rng, t60=3.0, wet=6.0, stereo=False, build=0.12, tail_lp=1200.0, er=24, slaps=((0.4, 0.4), (0.9, 0.3), (1.5, 0.2)), slap_lp=500)
            place_loop(out, norm(space(dry, ir)), at, g, pan)
        x = hp(np.concatenate([out, out]), 35.0, 2)[n:]
        write("ambience", norm(x, -6.0), ogg=4)


def main():
    render_guns()
    render_rockets()
    render_booms()
    render_small()
    render_ui()
    render_music()
    if LIMITED:
        per = {}
        for name, gr in LIMITED:
            k = name[:name.rfind("_") + 2]
            per[k] = max(per.get(k, 0.0), gr)
        print("limiter, most held per key: " + ", ".join("%s %.1f" % kv for kv in sorted(per.items(), key=lambda kv: -kv[1])))
    total = sum(os.path.getsize(os.path.join(OUT, f)) for f in os.listdir(OUT) if f.endswith((".wav", ".ogg")))
    print("wrote %d files this run; folder holds %.1f MB of audio" % (len(WRITTEN), total / 1e6))


if __name__ == "__main__":
    main()
