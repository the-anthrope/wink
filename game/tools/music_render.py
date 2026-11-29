#!/usr/bin/env python3
"""Renders the battle score: tempo-locked stems that loop in sync, and the
stingers that mark key moments. All of it is synthesised here; nothing is
sampled or borrowed.

The score is one 64-second piece (32 bars of 4/4 at 120 bpm, D minor over a
D pedal) split into layers that the game's music director fades in and out
with the tension of the battle (game/battle/music_director.gd):

  mus_bed    dark string pad, a low drone and air: always under the battle
  mus_pulse  a ticking clock, a heartbeat and a muted bass: something is coming
  mus_drive  war drums and a low string ostinato: the fight
  mus_high   high strings, low brass swells and cymbal swells: the climax
  mus_rise   an endless rising (Shepard) glissando: time running out
  mus_clock  the clock at double time (sixteenths): the last half minute

Every stem has exactly the same length, so they stay locked when played
together (Godot's AudioStreamSynchronized). Everything that rings past the
end of the loop is folded back onto its start, so the loop has no seam.

Stingers (one-shots, in key with the score, their hit on a beat):
  stg_wave stg_attack stg_objective stg_victory stg_defeat

Run:  python game/tools/music_render.py            (everything)
      python game/tools/music_render.py stg_wave    (only names starting so)
      python game/tools/music_render.py --preview   (also writes a full mix
                                                     to build/audio-review/)
Needs numpy, scipy, soundfile, and ffmpeg on PATH. Reproducible: every random
stream is seeded from its name.
"""
import os
import subprocess
import sys
import zlib

import numpy as np
import scipy.signal as sg
import soundfile as sf

SR = 44100
BPM = 120.0
BEAT = 60.0 / BPM
BAR = BEAT * 4
BARS = 32
LOOP = BAR * BARS
N = int(round(LOOP * SR))
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.normpath(os.path.join(HERE, "..", "assets", "audio"))
ONLY = [a for a in sys.argv[1:] if not a.startswith("-")]
PREVIEW = "--preview" in sys.argv
# Vorbis quality for the stems: about 96-110 kbit/s stereo.
STEM_Q = 3
STING_Q = 4


def rng_for(name):
    return np.random.default_rng(zlib.crc32(name.encode()))


def secs(t):
    return max(1, int(round(t * SR)))


def db(x):
    return 10.0 ** (x / 20.0)


def hz(m):
    return 440.0 * 2.0 ** ((m - 69) / 12.0)


def tv(n):
    return np.arange(n) / SR


def norm(x, peak=1.0):
    return x * (peak / (np.max(np.abs(x)) + 1e-12))


def lp(x, f, order=2):
    return sg.sosfilt(sg.butter(order, min(f, SR * 0.45), "low", fs=SR, output="sos"), x, axis=0)


def hp(x, f, order=2):
    return sg.sosfilt(sg.butter(order, f, "high", fs=SR, output="sos"), x, axis=0)


def bp(x, lo, hi, order=2):
    return sg.sosfilt(sg.butter(order, [lo, min(hi, SR * 0.45)], "band", fs=SR, output="sos"), x, axis=0)


def peak_eq(x, f, gain_db, q=1.0):
    """RBJ peaking EQ."""
    a = 10 ** (gain_db / 40)
    w = 2 * np.pi * f / SR
    al = np.sin(w) / (2 * q)
    b = [1 + al * a, -2 * np.cos(w), 1 - al * a]
    d = [1 + al / a, -2 * np.cos(w), 1 - al / a]
    return sg.lfilter(np.array(b) / d[0], np.array(d) / d[0], x, axis=0)


def shelf(x, f, gain_db, kind="low"):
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


def tv_lowpass(x, cut, q=0.707, block=64):
    """A resonant low-pass whose cutoff moves (cut: one value per sample).
    Biquad coefficients are updated every block; the filter state carries
    over, so the sweep is smooth."""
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


def saw(freq, n, phase=0.0):
    """Band-limited sawtooth (PolyBLEP). freq: Hz, a number or one per sample."""
    f = np.full(n, float(freq)) if np.isscalar(freq) else np.asarray(freq, dtype=float)
    dt = f / SR
    ph = (phase + np.cumsum(dt) - dt[0]) % 1.0
    y = 2.0 * ph - 1.0
    m = ph < dt
    t = ph[m] / dt[m]
    y[m] -= t + t - t * t - 1.0
    m = ph > 1.0 - dt
    t = (ph[m] - 1.0) / dt[m]
    y[m] -= t * t + t + t + 1.0
    return y


def sine(freq, n, phase=0.0):
    f = np.full(n, float(freq)) if np.isscalar(freq) else np.asarray(freq, dtype=float)
    return np.sin(2 * np.pi * (np.cumsum(f) / SR) + phase)


def adsr(n, a, d, s, r, curve=2.0):
    """Attack, decay to sustain level s, release over the last r seconds."""
    t = tv(n)
    dur = n / SR
    e = np.where(t < a, (t / max(a, 1e-4)) ** (1 / curve), s + (1 - s) * np.exp(-(t - a) / max(d, 1e-4)))
    rel = np.clip((dur - t) / max(r, 1e-4), 0.0, 1.0) ** curve
    return e * rel


def pan2(x, p):
    """Mono to stereo, p from -1 (left) to 1 (right), equal power."""
    a = (p + 1) * np.pi / 4
    return np.stack([x * np.cos(a), x * np.sin(a)], axis=1)


def wobble(rng, n, rate, depth):
    m = lp(rng.standard_normal(n + 2000), rate, 2)[2000:]
    return 1.0 + depth * m / (np.max(np.abs(m)) + 1e-12)


def place(dst, src, at, gain=1.0, loop=True):
    """Adds src (stereo) into dst at time at; past the end it wraps (loop)
    or is cut (one-shot)."""
    n = len(dst)
    i = int(round(at * SR))
    if src.ndim == 1:
        src = pan2(src, 0.0)
    if loop:
        idx = (i + np.arange(len(src))) % n
        np.add.at(dst, idx, src * gain)
    else:
        m = max(0, min(len(src), n - i))
        if m > 0 and i >= 0:
            dst[i:i + m] += src[:m] * gain


def wrap(x, n):
    out = np.zeros((n,) + x.shape[1:])
    for i in range(0, len(x), n):
        seg = x[i:i + n]
        out[:len(seg)] += seg
    return out


# --- Space ---------------------------------------------------------------------

def hall_ir(rng, t60=2.8, pre=0.022, bright=0.55, er=True, width=1.0, lf=1.0):
    """A hall: frequency-dependent exponential decay, a few early
    reflections, decorrelated left and right. lf scales how long the two
    lowest bands ring (below 1: a tighter bottom, so rhythm stays clear)."""
    n = secs(t60 * 1.3 + pre)
    t = tv(n)
    ir = np.zeros((n, 2))
    edges = [30, 120, 300, 700, 1600, 3500, 7000, 16000]
    for b in range(len(edges) - 1):
        k = b / (len(edges) - 2)
        tb = t60 * (1.15 - (1.0 - bright) * 1.1 * k) * (lf if b < 2 else 1.0)
        nz = bp(rng.standard_normal((n, 2)), edges[b], edges[b + 1], 2)
        env = 10.0 ** (-3.0 * np.maximum(t - pre, 0) / max(tb, 0.15)) * (t >= pre) * np.minimum(1.0, np.maximum(t - pre, 0) / 0.03)
        ir += nz * env[:, None] * db(-2.5 * b)
    if er:
        for _ in range(12):
            at = pre + rng.uniform(0.004, 0.07)
            i = secs(at)
            g = rng.uniform(0.2, 0.6) * (pre / at) ** 0.5
            ir[i, 0] += g * rng.choice([-1, 1])
            ir[min(n - 1, i + secs(rng.uniform(0.0005, 0.004))), 1] += g * rng.choice([-1, 1])
    mid = ir.mean(axis=1, keepdims=True)
    ir = mid + (ir - mid) * width
    return ir / np.sqrt(np.sum(ir ** 2) / 2)


def reverb(x, ir, wet, loop=True, n_out=None, ret_hp=0.0):
    """Convolves x (stereo) with ir (stereo, true stereo per side) and adds
    the result at level wet to the dry signal; ret_hp high-passes the return
    (rhythmic layers keep their low end dry and tight). Looped material
    folds its tail onto its start."""
    if x.ndim == 1:
        x = pan2(x, 0.0)
    mono_in = x
    y = np.stack([sg.fftconvolve(mono_in[:, 0], ir[:, 0]) * 0.8 + sg.fftconvolve(mono_in[:, 1], ir[:, 0]) * 0.2,
                  sg.fftconvolve(mono_in[:, 1], ir[:, 1]) * 0.8 + sg.fftconvolve(mono_in[:, 0], ir[:, 1]) * 0.2], axis=1)
    if loop:
        y = wrap(y, len(x))
        if ret_hp > 0:
            y = loop_filter(y, lambda z: hp(z, ret_hp, 2))
        return x + wet * y
    if ret_hp > 0:
        y = hp(y, ret_hp, 2)
    out = np.zeros((n_out or len(y), 2))
    out[:len(x)] += x
    out[:len(y)] += wet * y[:len(out)]
    return out


FOLD = secs(0.06)


def fold(x):
    """A continuous sound rendered FOLD samples longer than the loop, its
    overhang cross-faded over its start: the end runs straight on into the
    start, so an oscillator that does not complete whole cycles over the
    loop still has no seam."""
    out = x[:N].copy()
    th = np.linspace(0.0, np.pi / 2, FOLD)
    w_in, w_out = np.sin(th), np.cos(th)
    if x.ndim == 2:
        w_in, w_out = w_in[:, None], w_out[:, None]
    out[:FOLD] = x[:FOLD] * w_in + x[N:N + FOLD] * w_out
    return out


def loop_filter(x, fn):
    """Runs a stateful filter over a loop twice round and keeps the second
    lap, so the filter has no start-up at the seam."""
    return fn(np.concatenate([x, x]))[len(x):]


def soft(x, drive=1.0):
    return np.tanh(x * drive) / np.tanh(drive)


# --- Harmony -------------------------------------------------------------------
# 32 bars, D minor over a D pedal. Each entry: (first bar, bars, chord tones
# as MIDI notes, root for the bass and brass).
D2, A2 = 38, 45
CHORDS = [
    (0, 4, [62, 65, 69], 38),          # Dm
    (4, 4, [62, 65, 70], 34),          # Bb/D
    (8, 4, [62, 67, 70], 31),          # Gm/D
    (12, 2, [62, 64, 69], 33),         # Asus4
    (14, 2, [61, 64, 69], 33),         # A
    (16, 4, [62, 65, 69], 38),         # Dm
    (20, 4, [63, 67, 70], 39),         # Eb/D (the dark Phrygian step)
    (24, 2, [62, 67, 70], 31),         # Gm
    (26, 2, [62, 65, 70], 34),         # Bb
    (28, 2, [62, 64, 69], 33),         # Asus4
    (30, 2, [61, 64, 67, 69], 33),     # A7
]


def chord_at(bar):
    for c in CHORDS:
        if c[0] <= bar < c[0] + c[1]:
            return c
    return CHORDS[0]


# --- Instruments -----------------------------------------------------------------

def ensemble(rng, f, n, voices=7, detune=12.0, vib=0.0, vib_rate=5.5, spread=1.0, drift=0.0, stagger=0.0):
    """A section: several detuned band-limited saws, each player with his
    own vibrato (rate, depth and when it starts all differ, and it wanders),
    spread across the stereo field; stagger > 0 starts each player up to
    that many seconds late, so the attack is not one machine."""
    out = np.zeros((n, 2))
    t = tv(n)
    for v in range(voices):
        c = detune * ((v / max(1, voices - 1)) * 2 - 1) + rng.uniform(-2, 2)
        fr = f * 2 ** (c / 1200.0) * np.ones(n)
        if vib > 0:
            r = vib_rate * rng.uniform(0.82, 1.18)
            depth = vib * rng.uniform(0.6, 1.3) * wobble(rng, n, 0.4, 0.35)
            onset = rng.uniform(0.2, 0.8)
            fr = fr * (1 + (depth / 1200.0) * np.log(2) * np.sin(2 * np.pi * r * t + rng.uniform(0, 6.3)) * np.minimum(1, t / onset))
        if drift > 0:
            fr = fr * wobble(rng, n, 0.7, drift / 1200.0 * np.log(2))
        x = saw(fr, n, rng.uniform(0, 1))
        if stagger > 0:
            d = secs(rng.uniform(0.0, stagger))
            x = np.concatenate([np.zeros(d), x[:n - d]])
        p = spread * ((v / max(1, voices - 1)) * 2 - 1) if voices > 1 else 0.0
        out += pan2(x, p)
    return out / voices


def pad_note(rng, m, dur, att=1.4, rel=1.6, cut=1100.0, voices=7):
    n = secs(dur + rel)
    x = ensemble(rng, hz(m), n, voices, 14.0, vib=4.0, vib_rate=4.6, drift=3.0)
    env = adsr(n, att, 2.0, 0.85, rel, 1.5)
    cutv = cut * (0.8 + 0.25 * np.minimum(1, tv(n) / att)) * wobble(rng, n, 0.25, 0.12)
    y = np.stack([tv_lowpass(x[:, c], cutv, 0.6, 256) for c in range(2)], axis=1)
    return y * env[:, None]


def string_note(rng, m, dur, att=0.35, rel=0.9, cut=5200.0, trem=0.0, voices=8, vib=11.0, accent=0.0):
    """Bowed strings: players with their own vibrato and bow timing, a body
    (formants), bow noise, and at the start the bite of the bow (a scratch
    and a slight scoop into pitch); accent > 0 leans on the attack."""
    n = secs(dur + rel)
    t = tv(n)
    scoop = 1.0 - 0.006 * np.exp(-t / 0.03)
    x = ensemble(rng, hz(m) * scoop, n, voices, 9.0, vib=vib, vib_rate=5.6, drift=2.0, spread=0.8, stagger=0.025)
    x = lp(x, cut, 2)
    x = hp(x, 180.0, 2)
    for f, g, q in ((420, 3.0, 1.2), (1100, 2.0, 1.4), (2900, 3.5, 1.6)):
        x = peak_eq(x, f, g, q)
    bow = bp(rng.standard_normal((n, 2)), 2500, 9000, 2) * 0.05
    x = x + bow * wobble(rng, n, 6.0, 0.5)[:, None]
    env = adsr(n, att, 1.5, 0.9, rel, 1.8)
    if accent > 0:
        env = env * (1.0 + accent * np.exp(-t / 0.12))
    if trem > 0:
        r = trem * wobble(rng, n, 1.0, 0.08)
        ph = np.cumsum(r) / SR
        env = env * (0.55 + 0.45 * np.abs(np.sin(np.pi * ph)) ** 0.6)
    x = x * env[:, None]
    # The bite of the bow: its own quick envelope (5 ms up, 30 ms down), not
    # swallowed by a slow swell; legato bed notes have none.
    if accent > 0 or att < 0.5:
        bite = bp(rng.standard_normal((n, 2)), 1500, 7000, 2) * (np.minimum(1, t / 0.005) * np.exp(-t / 0.03))[:, None]
        x = x + bite * (0.12 + accent * 0.25)
    return x


def spiccato(rng, m, dur=0.16, bright=1.0):
    """A short off-the-string note: fast attack, quick decay, filter closing."""
    n = secs(dur + 0.08)
    t = tv(n)
    x = ensemble(rng, hz(m), n, 5, 8.0, spread=0.3)
    env = np.minimum(1, t / 0.006) * np.exp(-t / (dur * 0.45))
    cut = (900 + 2600 * bright * np.exp(-t / 0.04)) * np.ones(n)
    y = np.stack([tv_lowpass(x[:, c], cut, 0.9, 64) for c in range(2)], axis=1)
    scratch = bp(rng.standard_normal(n), 1500, 6000, 2) * np.exp(-t / 0.012) * 0.25
    return (y + scratch[:, None]) * env[:, None]


def brass_braam(rng, root, dur=3.6, bright=2400.0, octave_up=True):
    """The modern low brass swell (an intentional synthesiser voice): detuned
    saws on root, fifth and octave, the filter opening as it swells."""
    n = secs(dur + 0.8)
    t = tv(n)
    f = hz(root)
    scoop = 1.0 - 0.025 * np.exp(-t / 0.08)
    x = ensemble(rng, f * scoop, n, 6, 10.0, spread=0.3) * 1.0
    x += ensemble(rng, f * 1.5 * scoop, n, 4, 10.0, spread=0.5) * 0.55
    if octave_up:
        x += ensemble(rng, f * 2.0 * scoop, n, 4, 12.0, spread=0.7) * 0.45
    x += pan2(sine(f / 2, n), 0) * 0.1
    env = np.minimum(1, t / 0.12) ** 1.5 * (0.6 + 0.4 * np.exp(-t / 0.9)) * np.clip((dur + 0.8 - t) / 1.6, 0, 1) ** 1.5
    cut = 180 + bright * np.minimum(1, t / 0.35) ** 1.2 * (0.55 + 0.45 * np.exp(-t / 1.2))
    y = np.stack([tv_lowpass(x[:, c], cut, 1.1, 64) for c in range(2)], axis=1)
    y = soft(y * 1.8, 1.0)
    return y * env[:, None]


def pulse_osc(freq, n, width=0.35, phase=0.0):
    """A band-limited pulse wave (two saws a width apart)."""
    return saw(freq, n, phase) - saw(freq, n, (phase + width) % 1.0)


def horn_note(rng, m, dur, att=0.06, cut=1500.0, accent=0.6, vary=True):
    """Horns: a buzzing lip (pulse waves, not the strings' saws), a formant
    near 600 Hz, and a brightness that follows the breath: a brassy blat in
    the first 30-80 ms that settles into a round tone."""
    if vary:
        att = float(np.clip(att * rng.uniform(0.75, 1.25), 0.035, 0.075))
        cut = cut * rng.uniform(0.9, 1.1)
    n = secs(dur + 0.5)
    t = tv(n)
    f = hz(m)
    out = np.zeros((n, 2))
    for k in range(4):
        fr = f * 2 ** (rng.uniform(-6, 6) / 1200.0) * (1 + 0.003 * np.sin(2 * np.pi * rng.uniform(4.5, 5.5) * t + rng.uniform(0, 6)) * np.minimum(1, t / 0.5))
        d = secs(rng.uniform(0.0, 0.015))
        v = pulse_osc(fr, n, rng.uniform(0.3, 0.42), rng.uniform(0, 1))
        v = np.concatenate([np.zeros(d), v[:n - d]])
        out += pan2(v, rng.uniform(-0.4, 0.4))
    out /= 4
    env = adsr(n, att, 0.8, 0.8, 0.45, 1.5)
    blat = accent * np.exp(-np.maximum(t - att, 0) / 0.06) * (t > att * 0.5)
    bright = (env ** 1.5) * (1.0 + 1.6 * blat)
    cutv = 350 + cut * bright
    y = np.stack([tv_lowpass(out[:, c], cutv, 1.0, 64) for c in range(2)], axis=1)
    y = peak_eq(y, 620.0, 4.0, 1.1)
    return soft(y * 1.6, 1.0) * env[:, None]


def membrane(rng, f0, decay=0.9, strike=1.0, glide=0.35, modes=None):
    """A large struck drum: membrane modes whose pitch falls as the skin
    relaxes after the strike, the stick, and the shell's bark (the part
    that carries on a phone)."""
    n = secs(decay * 2.2)
    t = tv(n)
    modes = modes or [(1.0, 0.55, 1.0), (1.59, 0.55, 0.6), (2.14, 0.4, 0.45), (2.3, 0.3, 0.4), (2.65, 0.25, 0.3), (2.92, 0.18, 0.25), (3.5, 0.1, 0.2)]
    bend = 1.0 + glide * np.exp(-t / 0.035)
    x = np.zeros(n)
    for ratio, amp, dk in modes:
        f = f0 * ratio * rng.uniform(0.99, 1.01) * bend
        x += amp * np.sin(2 * np.pi * np.cumsum(f) / SR + rng.uniform(0, 6.3)) * 10 ** (-3 * t / (decay * dk))
    slap = bp(rng.standard_normal(n), 600, 5000, 2) * np.exp(-t / 0.006) * 0.9 * strike
    stick = bp(rng.standard_normal(n), 2000, 6000, 2) * np.exp(-t / 0.0025) * 0.6 * strike
    thump = lp(rng.standard_normal(n), 180, 2) * np.exp(-t / 0.05) * 1.2
    bark = bp(rng.standard_normal(n), 180, 900, 2) * np.minimum(1, t / 0.002) * np.exp(-t / 0.08)
    y = x * np.minimum(1, t / 0.0015) * 0.8 + slap + stick + norm(thump) * 0.2 + norm(bark) * 0.8 * strike
    return soft(y * 0.9, 1.2)


def taiko(rng, f0=52.0, size=1.0, players=3, spread=0.2):
    """An ensemble hit: several drums a few milliseconds apart, close to the
    centre (the attack and body stay centred; the hall gives the width)."""
    n = secs(2.4 * size)
    out = np.zeros((n, 2))
    for p in range(players):
        d = membrane(rng, f0 * rng.uniform(0.95, 1.05), 0.75 * size * rng.uniform(0.9, 1.1), 1.0, 0.4)
        off = secs(rng.uniform(0.0, 0.012)) if p else 0
        m = min(len(d), n - off)
        out[off:off + m] += pan2(d[:m], rng.uniform(-spread, spread))
    return out / players ** 0.5


def tom(rng, f0, dur=0.5):
    d = membrane(rng, f0, dur, 0.8, 0.25, [(1.0, 0.8, 1.0), (1.5, 0.5, 0.5), (1.98, 0.3, 0.35), (2.44, 0.2, 0.3)])
    return d


def rim(rng):
    """A tight frame-drum or rim click for ghost notes."""
    n = secs(0.12)
    t = tv(n)
    x = bp(rng.standard_normal(n), 900, 7000, 2) * np.exp(-t / 0.012)
    x += 0.5 * np.sin(2 * np.pi * rng.uniform(380, 460) * t) * np.exp(-t / 0.03)
    return x


def tick(rng, tock=False, body=False):
    """A clock: a dry click with two small resonances. body: the countdown
    clock's version, with a short wooden body in the 2.5-4 kHz band a phone
    speaker carries and less above 8 kHz (round-4 review: it lived at 9.6 kHz)."""
    n = secs(0.09)
    t = tv(n)
    exc = rng.standard_normal(n) * np.exp(-t / 0.0007)
    fs = (1750, 2950, 5200) if tock else (2600, 4100, 6900)
    x = np.zeros(n)
    for k, f in enumerate(fs):
        f *= rng.uniform(0.98, 1.02)
        w = 2 * np.pi * f / SR
        r = np.exp(-1.0 / (SR * (0.012 if k == 0 else 0.006)))
        x += sg.lfilter([1 - r], [1, -2 * r * np.cos(w), r * r], exc) * (1.0, 0.6, 0.3)[k]
    x += hp(exc, 3000, 2) * 0.25
    if body:
        f = (2700.0 if tock else 3400.0) * rng.uniform(0.98, 1.02)
        w = 2 * np.pi * f / SR
        r = np.exp(-1.0 / (SR * 0.022))
        x += sg.lfilter([1 - r], [1, -2 * r * np.cos(w), r * r], exc) * 2.4
        x = shelf(x, 8000.0, -5.0, "high")
    return norm(x)


def heartbeat(rng):
    """Lub-dub, felt more than heard, with enough skin to carry on a phone."""
    out = np.zeros(secs(0.7))
    for at, g, f in ((0.0, 1.0, 52.0), (0.19, 0.7, 60.0)):
        n = secs(0.35)
        t = tv(n)
        body = np.sin(2 * np.pi * np.cumsum(f * (1 + 0.35 * np.exp(-t / 0.02))) / SR) * np.minimum(1, t / 0.008) * np.exp(-t / 0.075)
        skin = bp(rng.standard_normal(n), 120, 420, 2) * np.minimum(1, t / 0.004) * np.exp(-t / 0.03)
        x = 0.65 * body + 1.1 * norm(skin)
        i = secs(at)
        out[i:i + n] += x[:len(out) - i] * g
    return out


def muted_bass(rng, m, dur=0.22):
    """A palm-muted synth bass: saw through a quickly closing low-pass."""
    n = secs(dur + 0.05)
    t = tv(n)
    x = saw(hz(m), n) * 0.7 + saw(hz(m) * 1.003, n, 0.3) * 0.5 + saw(hz(m) * 2.0, n, 0.6) * 0.2
    cut = 220 + 1500 * np.exp(-t / 0.03)
    y = tv_lowpass(x, cut, 1.4, 32)
    env = np.minimum(1, t / 0.004) * np.exp(-t / (dur * 0.6))
    return soft(y * env * 1.5, 1.0)


def cymbal_swell(rng, dur):
    """A reversed cymbal: bright noise rising to the downbeat."""
    n = secs(dur)
    t = tv(n)
    x = hp(rng.standard_normal((n, 2)), 3500, 2)
    x = bp(x, 3500, 15000, 1)
    shimmer = sum(np.sin(2 * np.pi * f * t + rng.uniform(0, 6)) for f in rng.uniform(3000, 9000, 14)) / 14
    env = (t / dur) ** 3.2
    return (x + 0.3 * shimmer[:, None]) * env[:, None]


def hit_low(rng):
    """A cinematic impact: the drums with a little sub under them, centred,
    weighted to the low mids so it carries on small speakers."""
    n = secs(2.4)
    t = tv(n)
    sub = np.sin(2 * np.pi * np.cumsum(42 + 45 * np.exp(-t / 0.05)) / SR) * np.exp(-t / 0.6) * np.minimum(1, t / 0.002)
    x = pan2(sub, 0) * 0.18
    tk = taiko(rng, 60.0, 1.0, 4, 0.1)[:n]
    x[:len(tk)] += tk * 0.9
    body = bp(rng.standard_normal(n), 250, 800, 2) * (np.minimum(1, t / 0.003) * np.exp(-t / 0.12))
    x += pan2(norm(body), 0) * 0.35
    noise = bp(rng.standard_normal((n, 2)), 300, 4000, 1) * np.exp(-t / 0.2)[:, None] * 0.1
    return x + noise


def shepard(rng, n, period=8.0, centre=420.0, width=1.15, comps=8):
    """An endless rising glissando: octave-spaced partials that glide up one
    octave every period, faded in at the bottom and out at the top."""
    t = tv(n)
    out = np.zeros((n, 2))
    lo = centre / 2 ** (comps / 2)
    for k in range(comps):
        pos = (k + t / period) % comps          # octaves above lo
        f = lo * 2 ** pos
        # Silent at both ends of its climb, so the wrap is inaudible.
        amp = np.sin(np.pi * pos / comps) ** (2.0 / width)
        ph = 2 * np.pi * np.cumsum(f) / SR
        tone = np.sin(ph) + 0.25 * np.sin(2 * ph + 0.5) + 0.08 * np.sin(3 * ph)
        out += pan2(tone * amp, 0.6 * np.sin(k * 1.7))
    return out / comps * 2.0


def shepard_noise(rng, n, period=8.0, comps=6):
    """The same endless rise made of air: noise bands climbing."""
    out = np.zeros((n, 2))
    base = rng.standard_normal((n, 2))
    lo = 150.0
    blk = secs(0.25)
    for k in range(comps):
        y = np.zeros((n, 2))
        for i in range(0, n, blk):
            tt = (i + blk / 2) / SR
            pos = (k + tt / period) % comps
            f = lo * 2 ** pos
            a = max(0, i - blk // 2)
            b = min(n, i + blk + blk // 2)
            seg = bp(base[a:b], f / 1.25, f * 1.25, 2) * np.hanning(b - a)[:, None]
            amp = np.sin(np.pi * pos / comps) ** 2
            y[a:b] += seg * amp
        out += y
    return out / comps


# --- The stems ---------------------------------------------------------------------

def bar_t(bar, beat=0.0):
    return bar * BAR + beat * BEAT


def stem_bed():
    rng = rng_for("mus_bed")
    out = np.zeros((N, 2))
    dry = np.zeros((N, 2))
    # The pad follows the harmony, each chord swelling in over the last.
    for first, bars, tones, root in CHORDS:
        dur = bars * BAR
        for k, m in enumerate(tones):
            v = pad_note(rng, m - 12 if k == 0 else m, dur + 0.3, att=1.6, rel=1.8, cut=1500.0 + 200 * k)
            place(out, v, bar_t(first) - 0.15, 0.22 if k else 0.26)
        # The cellos double the chord's root, close and fairly dry: the bed's
        # definition in the low mids.
        v = string_note(rng, root + 12 if root < 36 else root, dur + 0.2, att=1.2, rel=1.5, cut=1400.0, voices=6, vib=6.0)
        place(dry, v, bar_t(first) - 0.1, 0.2)
    # Drone: the low D, always there, swelling with the phrases.
    t = tv(N)
    swell = 0.75 + 0.25 * np.sin(2 * np.pi * t / (BAR * 8) - 1.2)
    f1 = round(hz(26) * LOOP) / LOOP
    drone = (np.sin(2 * np.pi * f1 * t) + 0.45 * np.sin(2 * np.pi * 2 * f1 * t + 0.3) + 0.18 * np.sin(2 * np.pi * 3 * f1 * t + 1.1)) * swell
    dry += pan2(drone, 0) * 0.032
    # A bowed low D an octave up, rough enough to be heard on a phone
    # (rendered past the loop and folded, so it has no seam).
    cello = fold(ensemble(rng, hz(38), N + FOLD, 5, 7.0, vib=5.0, vib_rate=4.8, spread=0.3))
    cello = loop_filter(cello, lambda x: lp(x, 650, 2))
    dry += cello * (0.09 * swell)[:, None]
    # Air: a faint, slowly moving breath of high noise.
    air = loop_filter(rng.standard_normal((N, 2)), lambda x: bp(x, 2500, 9000, 2))
    out += air * (0.012 * (0.6 + 0.4 * np.sin(2 * np.pi * t / (BAR * 16))))[:, None]
    ir = hall_ir(rng, 3.4, 0.03, 0.45, lf=0.6)
    return reverb(out, ir, 0.33, ret_hp=150.0) + reverb(dry, ir, 0.18, ret_hp=200.0)


def stem_pulse():
    rng = rng_for("mus_pulse")
    out = np.zeros((N, 2))
    dry = np.zeros((N, 2))
    # The clock: every eighth, tick and tock, the downbeats a little stronger.
    for b in range(BARS):
        for e in range(8):
            tk = tick(rng, tock=bool(e % 2))
            g = (0.5 if e % 2 else 0.62) * (1.15 if e == 0 else 1.0) * rng.uniform(0.9, 1.05)
            place(dry, pan2(tk, -0.25 if e % 2 == 0 else 0.25), bar_t(b, e * 0.5) + rng.uniform(-0.002, 0.002), g * 0.85)
    # The heart: lub-dub on beats one and three, a slow 60.
    for b in range(BARS):
        for beat in (0, 2):
            place(out, pan2(heartbeat(rng), 0.0), bar_t(b, beat), 0.3)
    # The muted bass on the eighths, following the chord root; the pattern
    # leans on the off-beats and climbs at the end of each phrase.
    pattern = [0, 0, 12, 0, 0, 0, 12, 7]
    for b in range(BARS):
        root = chord_at(b)[3]
        while root < 31:
            root += 12
        for e in range(8):
            m = root + pattern[e]
            if b % 4 == 3 and e >= 6:
                m = root + ((4, 7) if root % 12 == 9 else (3, 5))[e - 6]
            v = muted_bass(rng, m, 0.24)
            place(out, pan2(v, 0.0), bar_t(b, e * 0.5), 0.21 * (1.0 if e % 2 else 0.85))
    ir = hall_ir(rng, 0.8, 0.015, 0.6, lf=0.7)
    return reverb(out, ir, 0.25, ret_hp=200.0) + reverb(dry, ir, 0.12)


# Four related two-bar drum patterns on the sixteenth grid: [big drums],
# [mid toms]. The arrangement varies them, takes half a bar out every eight
# bars to breathe, and fills into every fourth bar.
DRUMS = {
    "A": ([0, 6, 8, 16, 19, 24, 27, 30], [12, 14, 28, 29, 31]),
    "B": ([0, 3, 8, 11, 16, 22, 24], [6, 14, 26, 28, 30]),
    "C": ([0, 8, 10, 16, 24, 26], [4, 12, 20, 28, 29, 30, 31]),
    "D": ([0, 4, 8, 12, 16, 20, 24, 26, 28, 30], [2, 6, 10, 14, 18, 22]),
}
DRUM_SONG = ["A", "B", "A", "C", "B", "A", "B", "D", "A", "C", "A", "C", "B", "D", "B", "D"]


def stem_drive():
    rng = rng_for("mus_drive")
    drums = np.zeros((N, 2))
    strings = np.zeros((N, 2))
    for g, name in enumerate(DRUM_SONG):
        b = g * 2
        big, mid = DRUMS[name]
        breath = g % 4 == 3      # bars 7, 15, 23, 31: the second half drops out
        for s in big:
            if breath and s >= 24:
                continue
            acc = 1.0 if s % 16 in (0, 8) else 0.72
            place(drums, taiko(rng, 62.0 * rng.uniform(0.97, 1.03), 0.75, 3), bar_t(b) + s * BEAT / 4, 0.6 * acc)
        for s in mid:
            if breath and s >= 24:
                continue
            place(drums, pan2(tom(rng, 120.0 * rng.uniform(0.96, 1.04), 0.4), rng.uniform(-0.25, 0.25)), bar_t(b) + s * BEAT / 4, 0.36)
        # Ghost notes on the off sixteenths keep it moving.
        for s in range(32):
            if s % 4 in (1, 3) and rng.random() < 0.75 and not (breath and s >= 24):
                place(drums, pan2(rim(rng), rng.uniform(-0.4, 0.4)), bar_t(b) + s * BEAT / 4, 0.11 * rng.uniform(0.6, 1.0))
        # A fill into every fourth bar, and a pickup out of each breath.
        if g % 2 == 1 and not breath:
            for s in range(24, 32):
                place(drums, pan2(tom(rng, (160.0 - (s - 24) * 9) * rng.uniform(0.97, 1.03), 0.35), (s - 28) / 8.0), bar_t(b) + s * BEAT / 4, 0.24 + 0.03 * (s - 24))
        if breath and (g // 4) % 2 == 1:
            for s in (28, 29, 30, 31):
                place(drums, pan2(tom(rng, 140.0 * rng.uniform(0.97, 1.03), 0.3), 0.0), bar_t(b) + s * BEAT / 4, 0.3)
    # Low strings: sixteenth-note ostinato on the pedal, colouring with the chord.
    figure = [0, 0, 0, 3, 0, 0, 2, 0, 0, 0, 3, 0, 5, 3, 2, 0]
    for b in range(BARS):
        tones = chord_at(b)[2]
        third = tones[1] - 62
        breath = b % 8 == 7
        for s in range(16):
            if breath and s >= 8:
                continue
            step = figure[s]
            m = 50 + {0: 0, 2: 2, 3: third, 5: 7}[step]
            if chord_at(b)[3] == 39:
                # Over the dark Eb chord: Eb for E, Bb for A.
                m = {2: 51, 5: 58}.get(step, m)
            acc = 1.0 if s % 4 == 0 else 0.72
            v = spiccato(rng, m, 0.15, 0.8 + 0.4 * (s % 4 == 0))
            place(strings, v, bar_t(b) + s * BEAT / 4, 0.46 * acc)
            if s % 2 == 0:
                place(strings, spiccato(rng, m - 12, 0.18, 0.7), bar_t(b) + s * BEAT / 4, 0.26 * acc)
    ir = hall_ir(rng, 1.1, 0.02, 0.5, lf=0.6)
    drums = shelf(reverb(drums, ir, 0.4, ret_hp=200.0), 90.0, -6.0, "low")
    strings = reverb(strings, ir, 0.3, ret_hp=220.0)
    return drums + strings


# The high layer's motif: a two-bar rhythmic statement on the chord's top
# voice, re-bowed every two bars so the layer can enter on any second bar:
# long-short, a step up, back, then held (beats, length, step in chord tones).
MOTIF = [(0.0, 1.5, 0), (1.5, 0.5, 0), (2.0, 1.0, 1), (3.0, 1.0, 0), (4.0, 3.6, 0)]
MOTIF_B = [(0.0, 1.5, 0), (1.5, 0.5, 1), (2.0, 1.0, 0), (3.5, 0.5, 1), (4.0, 3.2, 1)]
# The top voice over each pair of bars (MIDI), rising through the second half.
TOPS = [69, 69, 70, 70, 74, 74, 76, 73, 77, 77, 79, 79, 79, 77, 76, 73]


def chord_tone_above(m, tones):
    """The next chord tone above m (any octave)."""
    pcs = sorted({t % 12 for t in tones})
    for k in range(1, 13):
        if (m + k) % 12 in pcs:
            return m + k
    return m + 12


def stem_high():
    rng = rng_for("mus_high")
    out = np.zeros((N, 2))
    braams = np.zeros((N, 2))
    for g in range(16):
        b = g * 2
        top = TOPS[g]
        tones = chord_at(b)[2]
        trem = 13.0 if b >= 16 else 0.0
        for at, length, step in (MOTIF if g % 2 == 0 else MOTIF_B):
            m = top if step == 0 else chord_tone_above(top, tones)
            v = string_note(rng, m, length * BEAT, att=0.03 if at > 0 else 0.06, rel=0.5 if length < 3 else 0.9, cut=6500.0,
                            trem=trem if length >= 3 else 0.0, voices=8, accent=0.8 if at in (0.0, 2.0) else 0.4)
            place(out, v, bar_t(b, at), 0.36)
            v = string_note(rng, m - 12, length * BEAT, att=0.04, rel=0.6, cut=5000.0, trem=trem if length >= 3 else 0.0, voices=6, accent=0.5)
            place(out, v, bar_t(b, at), 0.22)
    # Low brass swells on every chord change; the horns answer the motif.
    for first, bars, tones, root in CHORDS:
        r = root
        while r < 33:
            r += 12
        place(braams, brass_braam(rng, r - 12 if r > 40 else r, min(6.0, bars * BAR * 0.85)), bar_t(first), 0.17)
        place(out, horn_note(rng, tones[1], BAR * 0.9, 0.05, 1600.0, 0.8), bar_t(first, 4), 0.2)
        place(out, horn_note(rng, tones[2] - 12, BAR * 0.9, 0.05, 1400.0, 0.8), bar_t(first, 4), 0.15)
    # Cymbal swells into the section starts.
    for to in (8, 16, 24, 32):
        place(out, cymbal_swell(rng, BAR * 1.0), bar_t(to) - BAR * 1.0, 0.09)
    # Snare roll building through the last two bars of each half.
    for half in (14, 30):
        for k in range(32):
            at = bar_t(half) + k * BEAT / 4
            place(out, pan2(rim(rng), rng.uniform(-0.2, 0.2)), at, 0.03 + 0.07 * (k / 31) ** 2)
    ir = hall_ir(rng, 1.9, 0.025, 0.55, lf=0.6)
    return reverb(out, ir, 0.4, ret_hp=200.0) + reverb(braams, ir, 0.3, ret_hp=220.0)


def stem_rise():
    rng = rng_for("mus_rise")
    a = fold(shepard(rng, N + FOLD, 8.0))
    b = fold(shepard_noise(rng, N + FOLD, 8.0))
    t = tv(N)
    # It throbs on the eighths.
    throb = 0.8 + 0.2 * np.cos(2 * np.pi * t / BEAT * 2.0)
    x = (a * 0.6 + b * 1.6) * throb[:, None]
    x = loop_filter(x, lambda y: lp(hp(y, 150, 2), 6000, 2))
    ir = hall_ir(rng, 1.8, 0.03, 0.5, lf=0.6)
    return reverb(x, ir, 0.45, ret_hp=150.0)


def stem_clock():
    """The clock at double time, sixteenths, for a countdown's last half
    minute: the subdivision changes, not only the level."""
    rng = rng_for("mus_clock")
    ticks = np.zeros((N, 2))
    for k in range(BARS * 16):
        tk = tick(rng, tock=bool(k % 2), body=True)
        g = (0.55 if k % 4 == 0 else 0.32) * rng.uniform(0.9, 1.05)
        place(ticks, pan2(tk, 0.3 if k % 2 else -0.3), k * BEAT / 4 + rng.uniform(-0.0015, 0.0015), g)
    ir = hall_ir(rng, 0.7, 0.015, 0.6, lf=0.6)
    return reverb(ticks, ir, 0.1)


STEMS = [("mus_bed", stem_bed, 0.0), ("mus_pulse", stem_pulse, 0.0), ("mus_drive", stem_drive, 0.0),
         ("mus_high", stem_high, -1.5), ("mus_rise", stem_rise, -5.0), ("mus_clock", stem_clock, -2.0)]


# --- Stingers ------------------------------------------------------------------------
# Each returns (stereo, the time of its main hit in seconds). The game starts
# a stinger so its hit lands on a beat of the score.

def sting_wave():
    """Enemy wave inbound: a riser into a centred low hit and a braam."""
    rng = rng_for("stg_wave")
    hit = 1.0
    out = np.zeros((secs(4.6), 2))
    place(out, cymbal_swell(rng, hit), 0.0, 0.16, loop=False)
    rise = shepard_noise(rng, secs(hit), 2.0, 5) * np.linspace(0, 1, secs(hit))[:, None] ** 2
    place(out, rise, 0.0, 0.45, loop=False)
    place(out, hit_low(rng), hit, 0.8, loop=False)
    place(out, brass_braam(rng, 38, 2.2, 2800.0), hit, 0.4, loop=False)
    place(out, horn_note(rng, 62, 1.0, 0.04, 1800.0, 1.0), hit, 0.22, loop=False)
    place(out, horn_note(rng, 57, 1.0, 0.04, 1600.0, 1.0), hit, 0.18, loop=False)
    ir = hall_ir(rng, 2.2, 0.025, 0.5, lf=0.6)
    return reverb(out, ir, 0.35, loop=False, ret_hp=180.0), hit


def sting_attack():
    """Under attack: two urgent stabs a half step apart, drums, a short
    tremolo cluster."""
    rng = rng_for("stg_attack")
    hit = 0.0
    out = np.zeros((secs(2.6), 2))
    for r, at in ((50, 0.0), (51, BEAT * 0.5)):
        place(out, horn_note(rng, r + 12, 0.3, 0.03, 2200.0, 1.2), at, 0.35, loop=False)
        place(out, horn_note(rng, r, 0.3, 0.03, 1800.0, 1.2), at, 0.3, loop=False)
        place(out, taiko(rng, 66.0, 0.7, 3, 0.1), at, 0.55, loop=False)
    place(out, string_note(rng, 74, 0.65, att=0.03, rel=0.35, trem=16.0, voices=6, accent=0.8), 0.5, 0.2, loop=False)
    place(out, string_note(rng, 75, 0.65, att=0.03, rel=0.35, trem=16.0, voices=6, accent=0.8), 0.5, 0.14, loop=False)
    ir = hall_ir(rng, 1.6, 0.02, 0.55, lf=0.6)
    return reverb(out, ir, 0.35, loop=False, ret_hp=180.0), hit


def sting_objective():
    """Objective complete: a lift that fits whatever the score is playing:
    open fifths on D and A (no third to clash with the minor harmony), the
    motif's opening in the horns."""
    rng = rng_for("stg_objective")
    hit = 0.0
    out = np.zeros((secs(5.0), 2))
    for m, g in ((50, 0.2), (57, 0.17), (62, 0.18), (69, 0.15), (74, 0.11)):
        place(out, string_note(rng, m, 2.2, att=0.2, rel=1.4, cut=5200.0, voices=6), 0.0, g, loop=False)
    for at, length, m in ((0.0, 0.75, 69), (0.75, 0.25, 69), (1.0, 1.6, 74)):
        place(out, horn_note(rng, m, length, 0.05, 1900.0, 0.7), at, 0.24, loop=False)
        place(out, horn_note(rng, m - 12, length, 0.05, 1600.0, 0.7), at, 0.17, loop=False)
    place(out, taiko(rng, 56.0, 1.0, 3, 0.1), 0.0, 0.45, loop=False)
    sw = cymbal_swell(rng, 0.6)
    place(out, sw[::-1] * np.exp(-tv(len(sw)) / 0.4)[:, None], 0.0, 0.1, loop=False)
    ir = hall_ir(rng, 2.6, 0.03, 0.6, lf=0.6)
    return reverb(out, ir, 0.45, loop=False, ret_hp=160.0), hit


def sting_victory():
    """Victory: the horns take the battle motif up, then the brass carry it
    into a held D major."""
    rng = rng_for("stg_victory")
    hit = 0.0
    out = np.zeros((secs(9.0), 2))
    # The motif first, as the high strings play it in battle, over Bb and C.
    for at, length, m in ((0.0, 0.75, 70), (0.75, 0.25, 70), (1.0, 0.5, 74), (1.5, 0.5, 72), (2.0, 4.5, 74)):
        place(out, horn_note(rng, m, length, 0.04, 2200.0, 0.9), at, 0.24, loop=False)
        place(out, string_note(rng, m + 12, length + 0.2, att=0.03, rel=1.2, cut=6500.0, voices=6, accent=0.6), at, 0.12, loop=False)
    seq = [(0.0, 1.0, [58, 62, 65], 34), (1.0, 1.0, [60, 64, 67], 36), (2.0, 4.5, [62, 66, 69, 74], 38)]
    for at, dur, tones, root in seq:
        place(out, brass_braam(rng, root, dur + 0.4, 3200.0), at, 0.28, loop=False)
        for m in tones:
            place(out, horn_note(rng, m, dur, 0.05, 2000.0, 0.6), at, 0.1, loop=False)
            place(out, string_note(rng, m + 12, dur + 0.3, att=0.1, rel=1.6, cut=6500.0, voices=6), at, 0.09, loop=False)
        place(out, taiko(rng, 58.0, 1.0, 4, 0.1), at, 0.55, loop=False)
    for k in range(16):
        place(out, pan2(tom(rng, 80.0 + k * 3, 0.3), 0), 1.0 + k * BEAT / 8, 0.12 + 0.02 * k, loop=False)
    place(out, hit_low(rng), 2.0, 0.6, loop=False)
    place(out, cymbal_swell(rng, 1.0), 1.0, 0.14, loop=False)
    ir = hall_ir(rng, 3.0, 0.03, 0.6, lf=0.6)
    return reverb(out, ir, 0.45, loop=False, ret_hp=160.0), hit


def sting_defeat():
    """Defeat: the line falls away over a low minor chord and a far drum."""
    rng = rng_for("stg_defeat")
    hit = 0.0
    out = np.zeros((secs(10.0), 2))
    for m, g in ((38, 0.18), (50, 0.18), (53, 0.15), (57, 0.13)):
        place(out, string_note(rng, m, 6.0, att=0.8, rel=2.6, cut=2400.0, voices=6, vib=7.0), 0.0, g, loop=False)
    for k, m in enumerate((74, 72, 70, 69, 65, 62)):
        place(out, string_note(rng, m, 1.1, att=0.15, rel=0.9, cut=4800.0, voices=6, accent=0.4), 0.6 + k * 0.9, 0.16, loop=False)
    place(out, taiko(rng, 48.0, 1.3, 3, 0.1), 0.0, 0.5, loop=False)
    place(out, taiko(rng, 44.0, 1.5, 3, 0.1), 3.0, 0.3, loop=False)
    place(out, brass_braam(rng, 26 + 12, 4.0, 900.0, False), 0.0, 0.21, loop=False)
    ir = hall_ir(rng, 2.8, 0.03, 0.45, lf=0.6)
    return reverb(out, ir, 0.5, loop=False, ret_hp=160.0), hit


STINGERS = [("stg_wave", sting_wave), ("stg_attack", sting_attack), ("stg_objective", sting_objective),
            ("stg_victory", sting_victory), ("stg_defeat", sting_defeat)]


# --- Output ------------------------------------------------------------------------------

def finish(x, fade_end=0.0):
    """Mastering per stinger: the same tone as the stems (deep end held
    back for phone speakers, presence lifted)."""
    x = shelf(shelf(hp(x, 35.0, 2), 120.0, -7.0, "low"), 2200.0, 3.5, "high")
    if fade_end > 0:
        f = secs(fade_end)
        x[-f:] *= np.linspace(1, 0, f)[:, None] ** 2
    return x


def write_ogg(name, x, q):
    os.makedirs(OUT, exist_ok=True)
    wav = os.path.join(OUT, name + ".tmp.wav")
    sf.write(wav, np.clip(x, -1, 1), SR, subtype="PCM_16")
    dst = os.path.join(OUT, name + ".ogg")
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav, "-c:a", "libvorbis", "-q:a", str(q), dst], check=True)
    os.remove(wav)
    print("  %-14s %5.1f s  %6.0f kB" % (name, len(x) / SR, os.path.getsize(dst) / 1024))
    return dst


def want(name):
    return not ONLY or any(name.startswith(o) for o in ONLY)


def main():
    stems = {}
    need_stems = any(want(n) for n, _, _ in STEMS) or PREVIEW
    if need_stems:
        for name, fn, trim in STEMS:
            print("rendering", name)
            # Tone: the score has to carry on a phone's speaker, so the
            # deep end is held back and the presence lifted a little.
            x = loop_filter(fn(), lambda y: shelf(shelf(hp(y, 32.0, 2), 110.0, -4.0, "low"), 2200.0, 3.5, "high"))
            stems[name] = x * db(trim)
        # One gain for all of them, so their balance is kept: the full mix
        # peaks at -1.5 dBFS.
        full = sum(stems.values())
        g = db(-1.5) / (np.max(np.abs(full)) + 1e-12)
        for name, _, _ in STEMS:
            stems[name] *= g
            if want(name):
                # The clock is sparse clicks: a lower Vorbis quality holds it.
                write_ogg(name, stems[name], 1 if name == "mus_clock" else STEM_Q)
        if PREVIEW:
            prev = os.path.normpath(os.path.join(HERE, "..", "..", "build", "audio-review"))
            os.makedirs(prev, exist_ok=True)
            sf.write(os.path.join(prev, "score_full_mix.wav"), np.clip(full * g, -1, 1), SR, subtype="PCM_16")
    for name, fn in STINGERS:
        if not want(name):
            continue
        print("rendering", name)
        x, hit = fn()
        x = finish(x, 0.8)
        # Trim the silent end.
        loud = np.nonzero(np.max(np.abs(x), axis=1) > db(-60) * np.max(np.abs(x)))[0]
        x = x[:loud[-1] + secs(0.05)]
        x = norm(x, db(-1.5))
        write_ogg(name, x, STING_Q)


if __name__ == "__main__":
    main()
