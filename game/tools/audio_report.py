#!/usr/bin/env python3
"""Measures every sound in game/assets/audio, since nobody can hear them here.

Prints one row per file: length, peak, RMS, loudness (K-weighted, ungated,
close to LUFS), crest factor, attack time, decay time, spectral centroid and
the share of energy in five bands. Then, per key, how different its
variations are from each other. Saves spectrogram sheets as PNG.

  python game/tools/audio_report.py [--out folder] [--legacy] [prefix ...]

--legacy also re-creates the old start-up synthesis (one noise burst plus one
sine sweep, 22 kHz) and measures it the same way, for the before/after table.
"""
import os
import subprocess
import sys
import tempfile

import numpy as np
import scipy.signal as sg
import soundfile as sf
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))
AUDIO = os.path.normpath(os.path.join(HERE, "..", "assets", "audio"))
BANDS = (("sub", 20, 80), ("bass", 80, 250), ("lowmid", 250, 1000), ("pres", 1000, 4000), ("air", 4000, 12000))


def load(path):
    if path.endswith(".ogg"):
        tmp = os.path.join(tempfile.gettempdir(), "audio_report_tmp.wav")
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", path, tmp], check=True)
        x, sr = sf.read(tmp)
        os.remove(tmp)
    else:
        x, sr = sf.read(path)
    return x, sr


def k_weight(x, sr):
    # ITU-R BS.1770 pre-filter: a high shelf and a high-pass, redone for sr.
    f0, g, q = 1681.97, 3.9998, 0.7072
    k = np.tan(np.pi * f0 / sr)
    vh = 10 ** (g / 20)
    vb = vh ** 0.4996
    a0 = 1 + k / q + k * k
    b = [(vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0]
    a = [1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
    x = sg.lfilter(b, a, x, axis=0)
    f0, q = 38.135, 0.5003
    k = np.tan(np.pi * f0 / sr)
    a0 = 1 + k / q + k * k
    return sg.lfilter([1, -2, 1], [1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0], x, axis=0)


def measure(x, sr):
    mono = x.mean(axis=1) if x.ndim == 2 else x
    peak = np.max(np.abs(x))
    rms = np.sqrt(np.mean(mono ** 2))
    kw = k_weight(x, sr)
    lufs = -0.691 + 10 * np.log10(np.sum(np.mean(kw ** 2, axis=0)) + 1e-12) if x.ndim == 2 else -0.691 + 10 * np.log10(np.mean(kw ** 2) + 1e-12)
    # Loudest 400 ms: what the ear takes as the level of a one-shot.
    win = min(len(mono), int(0.4 * sr))
    kwm = np.sum(kw ** 2, axis=1) if x.ndim == 2 else kw ** 2
    cs = np.concatenate([[0.0], np.cumsum(kwm)])
    lmax = -0.691 + 10 * np.log10(np.max(cs[win:] - cs[:-win]) / win + 1e-12)
    a = np.abs(mono)
    ipk = int(np.argmax(a))
    # Attack: from 2% of the peak to the first sample at half the peak. (The
    # absolute peak can sit anywhere in a burst or a clipped top.)
    start = np.nonzero(a > a[ipk] * 0.02)[0]
    half = np.nonzero(a >= a[ipk] * 0.5)[0]
    attack_ms = (half[0] - start[0]) * 1000.0 / sr if len(start) else 0.0
    # Decay: Schroeder integration, slope between -5 and -35 dB, as T60.
    e = np.cumsum((mono ** 2)[::-1])[::-1]
    edb = 10 * np.log10(e / e[0] + 1e-12)
    i5 = np.nonzero(edb < -5)[0]
    i35 = np.nonzero(edb < -35)[0]
    t60 = (i35[0] - i5[0]) / sr * 2.0 if len(i5) and len(i35) else float("nan")
    spec = np.abs(np.fft.rfft(mono)) ** 2
    f = np.fft.rfftfreq(len(mono), 1.0 / sr)
    tot = np.sum(spec[f >= 20]) + 1e-20
    cent = np.sum(f * spec) / (np.sum(spec) + 1e-20)
    bands = [100.0 * np.sum(spec[(f >= lo) & (f < hi)]) / tot for _, lo, hi in BANDS]
    phone = 100.0 * np.sum(spec[(f >= 150) & (f < 4000)]) / tot
    return {"dur": len(mono) / sr, "peak": 20 * np.log10(peak + 1e-12), "rms": 20 * np.log10(rms + 1e-12), "lufs": lufs, "lmax": lmax,
            "crest": 20 * np.log10(peak / (rms + 1e-12)), "attack": attack_ms, "t60": t60, "cent": cent, "bands": bands, "phone": phone}


def row(name, sr, ch, m):
    return "%-16s %5.0fk%s %5.2fs %6.1f %6.1f %6.1f %6.1f %5.1f %7.2f %5.2f %6.0f  %3.0f %3.0f %3.0f %3.0f %3.0f  %3.0f" % (
        name, sr / 1000.0, "s" if ch == 2 else "m", m["dur"], m["peak"], m["rms"], m["lufs"], m["lmax"], m["crest"], m["attack"], m["t60"], m["cent"],
        *m["bands"], m["phone"])


HEAD = "%-16s %7s %6s %6s %6s %6s %6s %5s %7s %5s %6s  %3s %3s %3s %3s %3s  %3s" % (
    "file", "rate", "len", "peak", "rms", "LUFS", "L400", "crest", "att ms", "T60", "centHz", "sub", "bas", "lmd", "prs", "air", "phn")


def spectrogram(x, sr, width=420, height=200, span=None):
    mono = x.mean(axis=1) if x.ndim == 2 else x
    # A little silence first, or the analysis window hides the first transient.
    mono = np.concatenate([np.zeros(int(0.02 * sr)), mono])
    if span is not None:
        mono = np.concatenate([mono, np.zeros(max(0, int(span * sr) - len(mono)))])[:int(span * sr)]
    nfft = 1024 if sr > 30000 else 512
    f, t, s = sg.spectrogram(mono, sr, nperseg=nfft, noverlap=nfft * 7 // 8, window="hann")
    sdb = 10 * np.log10(s + 1e-14)
    sdb -= sdb.max()
    # Log frequency axis, 30 Hz to 16 kHz.
    fy = np.exp(np.linspace(np.log(16000), np.log(30), height))
    rows = np.clip(np.searchsorted(f, fy), 0, len(f) - 1)
    cols = np.clip((np.linspace(0, len(t) - 1, width)).astype(int), 0, len(t) - 1)
    img = sdb[rows][:, cols]
    v = np.clip((img + 80.0) / 80.0, 0.0, 1.0)
    rgb = np.stack([np.clip(v * 2.0 - 0.5, 0, 1), np.clip(v * 2.0 - 1.0, 0, 1) ** 0.8, np.clip(1.2 - np.abs(v - 0.35) * 3.0, 0, 1) * (v < 0.7) + np.clip(v * 4 - 3, 0, 1)], axis=2)
    rgb *= (v[:, :, None] > 0.02)
    return Image.fromarray((rgb * 255).astype(np.uint8))


def sheet(items, path, span, title):
    """items: [(label, x, sr)]; one row per item: waveform strip + spectrogram."""
    w, h = 420, 200
    cols = min(3, len(items))
    rows_n = (len(items) + cols - 1) // cols
    im = Image.new("RGB", (cols * (w + 8) + 8, rows_n * (h + 70) + 30), (16, 18, 22))
    d = ImageDraw.Draw(im)
    d.text((8, 6), "%s   (x: 0 to %.2f s, y: 30 Hz to 16 kHz log, 80 dB range)" % (title, span), fill=(230, 230, 230))
    for k, (label, x, sr) in enumerate(items):
        ox = 8 + (k % cols) * (w + 8)
        oy = 26 + (k // cols) * (h + 70)
        im.paste(spectrogram(x, sr, w, h, span), (ox, oy + 62))
        mono = np.concatenate([np.zeros(int(0.02 * sr)), x.mean(axis=1) if x.ndim == 2 else x])
        m = int(span * sr)
        mono = np.concatenate([mono, np.zeros(max(0, m - len(mono)))])[:m]
        seg = mono[:(m // w) * w].reshape(w, -1)
        hi, lo = seg.max(axis=1), seg.min(axis=1)
        for i in range(w):
            d.line([(ox + i, oy + 38 - hi[i] * 22), (ox + i, oy + 38 - lo[i] * 22)], fill=(120, 200, 255))
        d.text((ox, oy), label, fill=(255, 220, 120))
        for fq in (100, 1000, 10000):
            y = oy + 62 + int(h * (np.log(16000 / fq) / np.log(16000 / 30)))
            d.line([(ox, y), (ox + 6, y)], fill=(255, 255, 255))
    im.save(path)


# --- The old start-up synthesis, kept only to measure against -------------------

def legacy():
    rate = 22050
    rng = np.random.default_rng(5)

    def layer(dur, noise_amp, lowpass, noise_decay, f0, f1, tone_amp, tone_decay, attack=0.002):
        n = int(dur * rate)
        t = np.arange(n) / rate
        nz = sg.lfilter([lowpass], [1.0, -(1.0 - lowpass)], rng.uniform(-1, 1, n))
        ph = 2 * np.pi * np.cumsum(f0 * (f1 / f0) ** (t / dur)) / rate
        return np.minimum(1.0, t / attack) * (nz * noise_amp * np.exp(-t * noise_decay) + np.sin(ph) * tone_amp * np.exp(-t * tone_decay))

    def mixl(a, b, off=0.0, gain=1.0):
        o = int(off * rate)
        out = np.zeros(max(len(a), len(b) + o))
        out[:len(a)] += a
        out[o:o + len(b)] += b * gain
        return out

    def store(d, gain):
        return np.clip(d * gain, -1, 1) * 32000.0 / 32768.0

    mg = layer(0.07, 0.9, 0.5, 50.0, 500, 200, 0.3, 60.0)
    return {
        "rifle": store(mixl(layer(0.16, 0.9, 0.55, 38.0, 900, 300, 0.25, 60.0), layer(0.12, 0.7, 0.5, 45.0, 800, 300, 0.2, 60.0), 0.09), 0.5),
        "mg": store(mixl(mixl(mg.copy(), mg, 0.07), mg, 0.14), 0.5),
        "sniper": store(mixl(layer(0.5, 1.0, 0.7, 22.0, 1400, 300, 0.3, 40.0), layer(0.5, 0.4, 0.08, 7.0, 200, 80, 0.2, 9.0)), 0.6),
        "autocannon": store(layer(0.22, 0.9, 0.3, 26.0, 260, 90, 0.7, 24.0), 0.6),
        "cannon": store(mixl(layer(0.8, 1.0, 0.25, 9.0, 130, 38, 1.0, 7.0), layer(0.1, 1.0, 0.8, 40.0, 2000, 500, 0.2, 50.0)), 0.8),
        "rocket": store(layer(0.8, 0.9, 0.2, 4.0, 300, 900, 0.08, 4.0, 0.08), 0.5),
        "boom_small": store(layer(0.7, 1.0, 0.16, 8.0, 110, 40, 0.9, 8.0), 0.75),
        "boom": store(mixl(layer(1.2, 1.0, 0.12, 5.0, 90, 30, 1.0, 5.0), layer(0.2, 0.8, 0.6, 25.0, 800, 200, 0.1, 30.0)), 0.9),
        "boom_big": store(mixl(layer(2.0, 1.0, 0.08, 2.8, 70, 24, 1.0, 3.0), layer(0.5, 0.9, 0.4, 9.0, 300, 80, 0.3, 10.0)), 1.0),
    }, rate


def difference(a, b, sr):
    """0 = the same sound, 1 = nothing in common: one minus the best
    correlation of the two waveforms over the first 300 ms at any lag."""
    m = int(0.3 * sr)
    a = (a.mean(axis=1) if a.ndim == 2 else a)[:m]
    b = (b.mean(axis=1) if b.ndim == 2 else b)[:m]
    c = sg.fftconvolve(a, b[::-1])
    return 1.0 - np.max(np.abs(c)) / (np.sqrt(np.sum(a ** 2) * np.sum(b ** 2)) + 1e-12)


def main():
    args = sys.argv[1:]
    out = os.path.join(tempfile.gettempdir(), "audio_report")
    if "--out" in args:
        out = args[args.index("--out") + 1]
        args = [a for k, a in enumerate(args) if a != "--out" and (k == 0 or args[k - 1] != "--out")]
    do_legacy = "--legacy" in args
    only = [a for a in args if not a.startswith("-")]
    os.makedirs(out, exist_ok=True)
    files = sorted(f for f in os.listdir(AUDIO) if f.endswith((".wav", ".ogg")))
    if only:
        files = [f for f in files if any(f.startswith(o) for o in only)]
    print(HEAD)
    groups = {}
    for fname in files:
        x, sr = load(os.path.join(AUDIO, fname))
        m = measure(x, sr)
        print(row(os.path.splitext(fname)[0], sr, x.ndim, m))
        stem = os.path.splitext(fname)[0]
        key = stem[:stem.rfind("_")] + stem[stem.rfind("_"):stem.rfind("_") + 2] if "_n" in stem or "_f" in stem else stem
        groups.setdefault(key, []).append((stem, x, sr, m))
    print()
    print("Per key: mean of the measurements, and how unlike its variations are (0 same .. 1 unrelated)")
    print("%-16s %2s %6s %6s %6s %7s %5s %6s  %3s %3s %3s %3s %3s  %3s  %s" % ("key", "n", "len", "L400", "crest", "att ms", "T60", "centHz", "sub", "bas", "lmd", "prs", "air", "phn", "variation"))
    for key, items in groups.items():
        ms = [i[3] for i in items]
        avg = lambda k: float(np.nanmean([m[k] for m in ms]))
        bands = np.mean([m["bands"] for m in ms], axis=0)
        diffs = [difference(items[a][1], items[b][1], items[a][2]) for a in range(len(items)) for b in range(a + 1, len(items))]
        print("%-16s %2d %5.2fs %6.1f %6.1f %7.2f %5.2f %6.0f  %3.0f %3.0f %3.0f %3.0f %3.0f  %3.0f  %s" % (
            key, len(items), avg("dur"), avg("lmax"), avg("crest"), avg("attack"), avg("t60"), avg("cent"), *bands, avg("phone"),
            ("%.2f" % np.mean(diffs)) if diffs else "-"))
        span = max(i[1].shape[0] / i[2] for i in items)
        if len(items) > 1 or span > 3.0:
            sheet([(i[0], i[1], i[2]) for i in items[:6]], os.path.join(out, key + ".png"), span, key)
    if do_legacy:
        old, rate = legacy()
        print()
        print("BEFORE: the old start-up synthesis (one file per key, pitch-shifted at random on playback)")
        print(HEAD)
        for key, x in old.items():
            print(row(key + " (old)", rate, 1, measure(x, rate)))
        sheet([(k + " (old)", x, rate) for k, x in list(old.items())[:6]], os.path.join(out, "legacy_guns.png"), 0.9, "old guns")
        sheet([(k + " (old)", x, rate) for k, x in list(old.items())[6:]], os.path.join(out, "legacy_booms.png"), 2.0, "old explosions")
    print()
    print("sheets in", out)


if __name__ == "__main__":
    main()
